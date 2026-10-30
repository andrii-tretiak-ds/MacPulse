# MacPulse

A tiny native macOS menu bar monitor for Apple Silicon. The menu bar always shows CPU and RAM:

`[cpu] 22%  [memorychip] 20GB`

Clicking it opens a detailed dashboard: P/E-core load, memory and swap, CPU / GPU / SoC-die
temperatures, memory and thermal pressure, system power and fan speed, and the top processes by
CPU and memory. Clicking anywhere outside closes it. CPU, GPU and SoC temperatures can also be added to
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
| System power | SMC `PSTR` (matches the battery controller's `PowerTelemetryData.SystemLoad` average) | 5 s, dashboard only |
| Fans | SMC `FNum`, `F<n>Ac` (actual), `F<n>Mx` (max) | 5 s, dashboard only |
| Top processes | `proc_listallpids` + `proc_pid_rusage` (CPU time delta, physical footprint) | 2 s, dashboard only |

**Top processes are your own processes only.** macOS hides CPU/memory of other users' processes
(root daemons such as `fseventsd`, `WindowServer`) unless you are root; Activity Monitor uses a
privileged system helper for that. MacPulse deliberately runs without privileges.

Sampling follows what is visible. A metric hidden from the menu bar is not sampled while the
dashboard is closed. With the default menu bar (CPU + RAM), temperature sensors are read only
while the dashboard is open. Nothing is sampled or redrawn while the item cannot be seen (full-screen
app, auto-hidden menu bar, notch overflow) or during system sleep, display sleep, screen lock and
fast user switching.

## Measured resource use

M4 Pro, macOS 26, two displays, under heavy background load (a Docker VM using ~4.5 cores):

| | CPU | Memory |
|---|---|---|
| Menu bar refresh 2 s (default) | ~0.3–0.35 % | 13 MB, 27–30 MB after the dashboard was first opened |
| Menu bar refresh 5 s | **~0.13 %** | same |
| Screen locked / asleep | ~0.03 % | same |
| Dashboard open | 2–4 % | ~30 MB; macOS adds ~110 MB of graphics memory for ~1 s while any popover appears |

Almost all of the menu bar cost is macOS itself: on every label change it re-snapshots the status
item for each display (~3–8 ms). Sampling CPU+RAM costs 0.004 %, all temperatures every 10 s 0.05 %.
To reduce redraws, the CPU % label ignores ±1 point jitter (changes of 2+ points show at once,
smaller ones within 10 s) and the item has a fixed width.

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
  PowerReader.swift      System power, fans
  ProcessReader.swift    Top processes
  ThermalMonitor.swift   macOS thermal pressure
  Severity.swift         Thresholds and colours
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
