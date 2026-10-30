# MacPulse

A tiny native macOS menu bar monitor for Apple Silicon. The menu bar always shows CPU and RAM:

`[cpu] 22%  [memorychip] 20GB`

Clicking it opens a detailed dashboard: P/E-core load, memory and swap, CPU / GPU / SoC-die
temperatures, memory and thermal pressure. CPU, GPU and SoC temperatures can also be added to
the menu bar from the dashboard (`[thermometer] 74°  [display] 61°  [grid] 63°`).

AppKit `NSStatusItem` + SwiftUI dashboard popover, no Dock icon, no windows, no dependencies, no root.

**Colours:** values use the native menu bar colour and turn **orange** (high) or **red** (critical)
only when needed: CPU ≥ 70 % / ≥ 90 %, memory pressure *warning* / *critical*, temperatures
≥ 85 °C / ≥ 95 °C. Hover the item for a plain-text tooltip. Each metric can be hidden from the
dashboard ("Show in menu bar"). On notched MacBooks macOS hides status items that don't fit, so
hide a few if the item disappears.

Why AppKit for the menu bar item: SwiftUI `MenuBarExtra` renders its label as a monochrome
template and drops colours. An attributed `NSStatusItem` title renders natively and sharply on
every display, and is cheaper (no SwiftUI scene re-render every update).

## Build & run

Requires only the Xcode **Command Line Tools** (`xcode-select --install`); Xcode itself is not needed.

```sh
./build.sh            # → build/MacPulse.app (Release, arm64, macOS 13+)
./build.sh --install  # also copies it to /Applications
open /Applications/MacPulse.app
```

**Launch at login:** click the menu bar item and tick *Launch at login*. Install to
`/Applications` first, because login items point at the app's location. If macOS asks, allow it in
System Settings › General › Login Items.

## What is measured, and how

| Metric | Source | Interval |
|---|---|---|
| CPU % (total, P-cores, E-cores) | `host_processor_info` tick deltas; P/E mapping from `IODeviceTree:/cpus` (`cluster-type`) | 2 s |
| Memory used / total | `host_statistics64`: app (anonymous − purgeable) + wired + compressed, the same as Activity Monitor's "Memory Used" | 2 s |
| Memory pressure | `kern.memorystatus_vm_pressure_level` | 2 s |
| CPU temperature | SMC `Tp*` (P-core) + `Te*` (E-core) die sensors: average, plus the hottest sensor | 10 s (5 s while the dashboard is open) |
| GPU temperature | SMC `Tg*` sensors | 10 s (5 s while the dashboard is open) |
| SoC die temperature | PMU `tdie*` sensors via IOHIDEventSystemClient | 10 s (5 s while the dashboard is open) |
| Thermal pressure | `com.apple.system.thermalpressurelevel` notification | event-driven |

Sampling follows what is visible. A metric hidden from the menu bar is not sampled while the
dashboard is closed. With the default menu bar (CPU + RAM), temperature sensors are read only
while the dashboard is open. Everything pauses during display sleep, system sleep and fast user switching.

### Temperature details and caveats

- **No fabricated values.** SMC keys are enumerated once at startup (~12 ms) and classified by the
  Apple Silicon naming families. No sensor value is hardcoded. Readings outside 15–125 °C are
  discarded. On an M4 Pro a power-gated (idle) P-cluster reports −4…5 °C, and those values must
  never be shown. If no plausible reading exists the UI shows **N/A** with the reason.
- `Tpx*`/`Tex*` keys are SMC-computed per-cluster aggregates, not physical sensors, so they are
  excluded from averages.
- **API stability:** the SMC protocol is undocumented, but it is reached only through public IOKit
  calls (`IOServiceOpen`, `IOConnectCallStructMethod`) and is read-only. The HID functions used for
  the SoC reading are private IOKit exports, resolved at runtime with `dlsym`. If a future macOS
  removes them, SoC shows N/A and nothing else breaks. Sensor names can change with new chips. The
  prefix families have been stable from M1 to M4.

## Project layout

```
Sources/
  MacPulseApp.swift      App entry, sleep/wake lifecycle
  SystemMonitor.swift    Sampling plan, background timers, main-actor publishing
  CPUReader.swift        CPU usage
  MemoryReader.swift     RAM usage, swap, pressure
  TemperatureReader.swift SMC + PMU temperature sensors
  SMC.swift              Read-only AppleSMC client
  ThermalMonitor.swift   macOS thermal pressure
  Preferences.swift      Menu bar visibility, launch at login
  StatusBarController.swift  Menu bar item (icons, severity colours) + popover
  DashboardView.swift    Dashboard (SwiftUI)
  MacPulse-Bridging.h    C layout of the SMC parameter block
```

## Troubleshooting

`build.sh` works around a broken Command Line Tools install. In that case a stale 2023
`usr/include/swift/module.modulemap` sits next to `bridging.modulemap`, and the compiler fails
with `redefinition of module 'SwiftBridging'`. The script hides the stale file through a compiler
VFS overlay and does not modify the system. The permanent fix is
`sudo rm /Library/Developer/CommandLineTools/usr/include/swift/module.modulemap`, or reinstalling
the Command Line Tools.
