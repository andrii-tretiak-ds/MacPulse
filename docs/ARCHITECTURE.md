# Architecture

MacPulse is a single-process AppKit app with a SwiftUI dashboard. It has no packages, no Xcode
project and no helper tools: `build.sh` compiles everything in `Sources/` with `swiftc`.

```
                     ┌──────────────────────────── main actor ─────────────────────────────┐
 NSWorkspace /       │  AppDelegate ──► SystemMonitor ──► menuBarSummary ──► StatusBarController
 lock notifications ─┼─► (suspend)        │  ▲   @Published                       │  NSStatusItem
                     │                    │  │   cpu, memory, temperature,         │  DashboardPanel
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
| `StatusBarController.swift` | Menu bar item, opening and closing the dashboard panel, outside-click handling, visibility tracking |
| `DashboardPanel.swift` | Borderless non-activating panel and the hosting view that reports the dashboard's size |
| `DashboardView.swift` | Dashboard layout: status line, sections, Settings row |
| `SettingsView.swift` | Settings page: menu bar metrics, refresh interval, launch at login, Quit |
| `MacModel.swift` | Mac marketing name and RAM for the status line (`IODeviceTree:/product`) |
| `DashboardComponents.swift` | Section title, subtitle, status dot, usage bar, switch, grey segmented control, process tile, settings groups |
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
- **Menu bar only:** CPU and RAM at the user's interval (1, 2, 5 or 10 s) if either is shown. Temperatures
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

- Each metric group starts with an SF Symbol (`cpu`, `memorychip`, one `thermometer.medium` for all
  temperatures) in an `NSTextAttachment`. Template symbols in an attachment are tinted with their
  run's text colour, so the icons follow the dimming rules below exactly like the text.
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

- Shown in `DashboardPanel`, a borderless, non-activating `NSPanel` at `.popUpMenu` level, 5 pt
  below the menu bar and centred under the item. It replaced `NSPopover`, whose Liquid Glass chrome
  draws its own light frame and corner radius. The SwiftUI content draws the whole shape, styled
  after the dark desktop widgets: a grey gradient, a hairline rim that is bright only along the top
  and bottom edges, and 22 pt continuous corners. The window adds only the system shadow
  (`invalidateShadow()` after each resize, because the shadow follows the drawn shape).
- Non-activating, like Spotlight: the panel becomes key (Esc closes it, ⌘Q quits) without
  activating the app, so the frontmost app keeps its menu bar. The status item stays highlighted
  while the panel is open, like system menu bar items.
- `DashboardHostingView` (an `NSHostingView` subclass) is created on every open and released on
  close, so the SwiftUI hierarchy doesn't stay in memory while only the menu bar is used. It reports
  each change of the content's intrinsic size, and the panel is resized with its top edge fixed.
- Clicks anywhere outside (other apps, the desktop, other menu bar items) are caught by a global
  mouse-down monitor, which needs no permission; a Space change closes the panel too. Closing fades
  the window's alpha out over 0.18 s; opening is instant.
- **No animations.** SwiftUI inside the panel renders through Core Graphics on the CPU. Rolling-digit
  transitions (`.contentTransition(.numericText())`) blurred every frame on the CPU and kept an
  open dashboard at ~14 % of a core. Without animations it is under 1 %. Values update instantly. The
  only animations left are the switch knob when toggled and the window fade on
  close, which Core Animation composites without re-rendering SwiftUI.
- Colours live in `Theme.swift`. Section titles are grey with an SF Symbol, values are white, and
  the only colours are lime, yellow and red, always meaning fine / high / critical (status dots,
  memory bar, switches that are on). There is no blue: switches and segmented controls are drawn by
  hand (`StatusSwitch`, `GreySegmented`) because the system ones use the accent colour.
- `DashboardView` and `SettingsView` share one panel; `DashboardView` swaps between them with a
  `@State` flag that resets on every opening, and the panel resizes to whichever page is shown.

## Private APIs

MacPulse uses only public frameworks, plus two undocumented mechanisms. Each one is optional, so if
it stops working the feature degrades and the app does not crash:

| What | Used for | If it disappears |
|---|---|---|
| AppleSMC user client (selector 2), reached through public `IOServiceOpen` / `IOConnectCallStructMethod`, read-only | CPU/GPU temperatures, power, fans | Those sections are hidden |
| `IOHIDEventSystemClient*` functions, resolved with `dlsym` | SoC die temperature | The SoC column is hidden |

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
