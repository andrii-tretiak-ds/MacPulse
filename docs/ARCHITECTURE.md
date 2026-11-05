# Architecture

MacPulse is a single-process AppKit app with a SwiftUI dashboard. It has no packages, no Xcode
project and no helper tools: `build.sh` compiles everything in `Sources/` with `swiftc`.

```
                     ┌──────────────────────────── main actor ─────────────────────────────┐
 NSWorkspace /       │  AppDelegate ──► SystemMonitor ──► menuBarSummary ──► StatusBarController
 lock notifications ─┼─► (suspend)        │  ▲   @Published                       │  NSStatusItem
                     │                    │  │   cpu, memory, temperature,         │  NSPopover
                     │                    │  │   power, processes, thermal         ▼
                     │                    │  │                                DashboardView (SwiftUI)
                     └────────────────────┼──┼──────────────────────────────────────────────────┘
                                          ▼  │
                     ┌────────────── SamplingEngine (serial queue "MacPulse.sampling") ─────────┐
                     │  fast timer:        CPUReader, MemoryReader, ProcessReader*              │
                     │  temperature timer: TemperatureReader (SMC + PMU), PowerReader*          │
                     └───────────────────────────────────────────────────────────────────────────┘
                                                                     * only while the dashboard is open
```

## Files

| File | Role |
|---|---|
| `MacPulseApp.swift` | Entry point and `AppDelegate`. Pauses sampling on sleep, display sleep, screen lock and fast user switching |
| `SystemMonitor.swift` | Decides what to sample and how often (`SamplingEngine.Plan`), owns the background timers, publishes results on the main actor |
| `CPUReader.swift` | CPU tick deltas, P/E cluster discovery |
| `MemoryReader.swift` | Memory used, swap, pressure |
| `TemperatureReader.swift` | SMC sensor discovery and filtering, PMU die sensors |
| `SMC.swift`, `MacPulse-Bridging.h` | Minimal read-only AppleSMC client. The 80-byte parameter block is declared in C for a guaranteed layout |
| `PowerReader.swift` | System power and fans |
| `ProcessReader.swift` | Top processes by CPU and memory |
| `ThermalMonitor.swift` | macOS thermal pressure via `notify(3)` |
| `Severity.swift` | Thresholds and warning colours shared by the menu bar and the dashboard |
| `Preferences.swift` | Menu bar metrics, refresh interval, launch at login (`SMAppService`) |
| `StatusBarController.swift` | Menu bar item, popover, outside-click handling, visibility tracking |
| `DashboardView.swift` | Dashboard layout |
| `DashboardComponents.swift` | Section title, subtitle, status dot, usage bar, metric pill, flow layout |
| `Theme.swift` | Colours (`Palette`), type scale (`Typography`), geometry (`Metrics`) |
| `ProcessName.swift` | Shortens helper process names for display |

## Threading

- All readers are plain classes confined to one serial `DispatchQueue` (`MacPulse.sampling`, QoS
  utility). They keep state between samples (previous CPU ticks, previous process CPU times,
  cached SMC keys) and are never touched from another thread.
- Timers are `DispatchSourceTimer`s with generous leeway (200 ms per second of interval, 1 s for
  temperatures), so macOS can coalesce wake-ups.
- Results hop to the main actor. `SystemMonitor` assigns a `@Published` property only when the
  value actually changed, so unchanged samples don't invalidate SwiftUI.
- The project builds in Swift 6 language mode with strict concurrency checking.

## Sampling follows visibility

`SystemMonitor.updatePlan()` recomputes the plan whenever something relevant changes:

- **Dashboard open:** CPU, RAM and processes every 2 s. Temperatures, power and fans every 5 s.
- **Menu bar only:** CPU and RAM at the user's interval (2 or 5 s) if either is shown. Temperatures
  every 10 s, and only the families shown in the menu bar.
- **Item not visible:** the status item window's occlusion state is observed. In full-screen apps,
  with an auto-hidden menu bar or when the item is pushed behind the notch, all menu bar sampling
  stops.
- **Suspended:** sleep, display sleep, screen lock and an inactive session stop everything.

Restarting after a pause resets the CPU and process deltas, so no value is averaged across a pause.

## Menu bar item

The item is an `NSStatusItem` with an attributed title, not a SwiftUI `MenuBarExtra`.
`MenuBarExtra` renders its label as a monochrome template, which drops the warning colours, and it
re-renders a SwiftUI scene on every update.

- Text is `monospacedDigitSystemFont(12, .semibold)`. Normal values carry no colour, so the button
  uses its own title colour: it follows light and dark menu bars and dims on an inactive display like
  system items. Any explicit colour, even `labelColor`, would stay bright there. Warnings use
  `systemOrange` / `systemRed` through a dynamic colour that darkens in the non-vibrant appearance
  macOS uses to draw the copy of the item on an inactive display's menu bar. A coloured run also
  stops macOS from dimming the uncoloured runs of the same title, so while any value is a warning
  the normal ones get `Severity.menuBarNormal` (`labelColor` on the vibrant menu bar, the system's
  dimmed grey on an inactive one).
- Single-digit values are padded with a figure space (U+2007), so digits don't move between 9 and 10.
- The item gets a **fixed width**, computed once for the widest possible values (100 %, total RAM,
  100°) and recomputed only when the set of visible metrics changes. With a variable width every
  value change would re-layout the whole menu bar.
- The title is rebuilt only when the rounded summary (`MenuBarSummary`) changes. macOS
  re-snapshots a status item for every display on each change (~3–8 ms), which costs more than all
  sampling combined.

## Dashboard

- Shown in an `NSPopover` (`.transient`, `animates = false`, so it opens instantly) hosting `DashboardView` in an `NSHostingController`. The
  hosting controller is created on every open and released on close, so the SwiftUI hierarchy
  doesn't stay in memory while only the menu bar is used.
- The popover is forced to `darkAqua`. Its arrow is hidden (see [Private APIs](#private-apis)),
  matching the arrow-less menu bar panels of macOS 26+ such as Control Center and Wi‑Fi.
- An accessory (no Dock icon) app isn't always allowed to activate on macOS 14+, and then a
  transient popover never sees outside clicks. A global mouse-down monitor, which needs no
  permission, closes it reliably.
- Every close request goes through `popoverShouldClose`, which returns `false`, fades the popover
  window's alpha out over 0.18 s and then calls `close()` (which doesn't consult the delegate).
- **No animations.** SwiftUI inside a popover renders through Core Graphics on the CPU. Rolling-digit
  transitions (`.contentTransition(.numericText())`) blurred every frame on the CPU and kept an
  open dashboard at ~14 % of a core. Without animations it is under 1 %. Values update instantly. The
  only animations left are the cross-fade when switching the process list and the window fade on
  close, which Core Animation composites without re-rendering SwiftUI.
- Colours live in `Theme.swift`. `Palette.accent` is the main accent. Each section has one tint used
  only for its title and bar. Green, yellow and red are reserved for status and warnings.

## Private APIs

MacPulse uses only public frameworks, plus three undocumented mechanisms. Each one is optional, so if
it stops working the feature degrades and the app does not crash:

| What | Used for | If it disappears |
|---|---|---|
| AppleSMC user client (selector 2), reached through public `IOServiceOpen` / `IOConnectCallStructMethod`, read-only | CPU/GPU temperatures, power, fans | Those sections are hidden |
| `IOHIDEventSystemClient*` functions, resolved with `dlsym` | SoC die temperature | The SoC column is hidden |
| `NSPopover` key `shouldHideAnchor`, set only after a `responds(to:)` check | Hiding the popover arrow | The arrow is shown |

## Building

`build.sh` runs a single `swiftc` invocation:

```
-O -wmo -swift-version 6 -target arm64-apple-macos13.0 -parse-as-library
-import-objc-header Sources/MacPulse-Bridging.h -Xlinker -dead_strip
```

Then it strips local symbols and ad-hoc signs the bundle (`codesign --sign -`), which Apple Silicon
and `SMAppService` require. If the Command Line Tools contain a stale `swift/module.modulemap` that
redefines `SwiftBridging`, the script writes a VFS overlay to `build/vfs/overlay.yaml` that hides it
from the compiler without touching the system.
