> **This repository has moved to [github.com/Andrii23LV/MacPulse](https://github.com/Andrii23LV/MacPulse).** New releases are published there.

# MacPulse

**A tiny, free, native system monitor for the macOS menu bar on Apple Silicon.**

CPU and memory at a glance in the menu bar, and one click opens a quiet dark dashboard with
P/E-core load, memory and swap, real CPU / GPU / SoC temperatures, power draw, fans and the
heaviest processes.

<p align="center">
  <img src="docs/images/dashboard.png" width="320" alt="MacPulse dashboard: status line, CPU, memory, temperature tiles, power, top processes and the Settings row">
</p>

Menu bar item:

```
[cpu] 10%  [memory chip] 17 GB
```

- **Native and light.** About 300 KB, written in Swift with AppKit and SwiftUI. It has no Dock icon
  and no dependencies, and it never runs as root. It uses ~0.1–0.3 % of one core with only the menu
  bar visible and under 1 % with the dashboard open (see [Resource use](#resource-use)).
- **Real sensors only.** Temperatures come from the SMC and the on-die PMU sensors. Implausible
  readings are discarded rather than shown, and a sensor this Mac doesn't have simply isn't shown.
- **Private by design.** MacPulse has no network code, sends no analytics and needs no
  permissions. Nothing leaves your Mac.
- **Free and open source** under the [MIT license](LICENSE).

## Contents

- [Requirements](#requirements)
- [Install](#install)
- [Using MacPulse](#using-macpulse)
- [What is measured](#what-is-measured)
- [Resource use](#resource-use)
- [Privacy and permissions](#privacy-and-permissions)
- [Build from source](#build-from-source)
- [Uninstall](#uninstall)
- [FAQ and troubleshooting](#faq-and-troubleshooting)
- [Documentation](#documentation)
- [Contributing](#contributing)

## Requirements

- A Mac with **Apple Silicon** (M1 or later). Temperature sensors are read with Apple Silicon
  naming conventions, and the app is built for `arm64` only.
- **macOS 13 Ventura or later.** Developed and tested on an M4 Pro with macOS 27. Older systems are
  supported by the build settings but have not been tested by the author, so
  [bug reports](../../issues) are welcome.

## Install

### Download (recommended)

1. Download `MacPulse-<version>-arm64.zip` from the [latest release](../../releases/latest).
2. Unzip it and move **MacPulse.app** to **/Applications**.
3. Open it. A menu bar item such as `[cpu] 10%  [memory chip] 17 GB` appears and there is no window or Dock icon.

**"MacPulse can't be opened" / "Apple could not verify…":** the release is ad-hoc signed, not
notarized by Apple, because notarization needs a paid developer account. Open it once in either of
these ways:

- **System Settings › Privacy & Security**, scroll down and click **Open Anyway** next to the
  MacPulse message, then confirm. On macOS 14 and earlier you can also right-click the app in
  Finder and choose **Open**.
- Or remove the download quarantine flag in Terminal:

  ```sh
  xattr -dr com.apple.quarantine /Applications/MacPulse.app
  ```

If you'd rather not trust a binary, [build it from source](#build-from-source) in about 30 seconds.

### Launch at login

Click the menu bar item and tick **Launch at login**. Install to `/Applications` first, because
the login item points at the app's location. If macOS asks, allow MacPulse in **System Settings ›
General › Login Items**.

## Using MacPulse

### Menu bar

The item shows the metrics you choose, each after its SF Symbol icon (one thermometer for all
temperatures), in the menu bar's own font colour:

| Metric | Example | Turns orange / red at |
|---|---|---|
| CPU usage | `10%` | ≥ 70 % / ≥ 90 % |
| Memory used | `17 GB` | memory pressure *warning* / *critical* |
| CPU, GPU, SoC temperature | `39°` | ≥ 85 °C / ≥ 95 °C |

CPU and RAM are shown by default. Hover the item for a plain-text tooltip that names every value.
The item has a fixed width, so it doesn't jump as numbers change. On notched MacBooks macOS hides
menu bar items that don't fit next to the notch, so if MacPulse disappears, turn a metric off.

### Dashboard

Click the item to open the dashboard and click anywhere outside it to close it.

| Section | What you see |
|---|---|
| **Status** | `All systems normal` with a lime dot, or the most serious current problem (high CPU load, memory pressure, running hot, thermal pressure) in yellow or red. On the right, the Mac model and its RAM |
| **CPU** | Total load, plus performance (P) and efficiency (E) cluster load |
| **Memory** | Used / total, swap in use, usage bar, macOS memory pressure (lime / yellow / red dot) |
| **Temperature** | CPU, GPU and SoC die averages with the hottest sensor of each, plus the macOS thermal state (Nominal, Fair, Serious, Critical) |
| **Power** | Whole-system power draw in watts and fan speed (`Fans off` when idle or fanless) |
| **Top processes** | Your three heaviest processes by CPU or by memory (switch with CPU / Memory), each with an initial tile. Helper processes are shortened, e.g. `Google Chrome Helper (Renderer)` → `Chrome · Renderer` |
| **Settings** | A second page: switches for CPU, RAM, CPU°, GPU° and SoC° in the menu bar (each with its current value), the menu bar refresh interval (1, 2, 5 or 10 s), Launch at login and Quit (⌘Q). ⌘, opens it, ⌘[ goes back |

Lime, yellow and red are the only colours, and they only mean status. Sections a Mac can't report, such as
a sensor that doesn't exist or no power reading, take no space.

## What is measured

| Metric | Source | Interval |
|---|---|---|
| CPU % (total, P-cores, E-cores) | `host_processor_info` tick deltas. P/E mapping from `IODeviceTree:/cpus` (`cluster-type`) | menu bar 1, 2, 5 or 10 s, dashboard 2 s |
| Memory used / total | `host_statistics64`: app (anonymous − purgeable) + wired + compressed, the same as Activity Monitor's "Memory Used" | same as CPU |
| Swap | `vm.swapusage` | same as CPU |
| Memory pressure | `kern.memorystatus_vm_pressure_level` | same as CPU |
| CPU temperature | SMC `Tp*` (P-core) and `Te*` (E-core) die sensors: average plus the hottest sensor | 10 s, or 5 s with the dashboard open |
| GPU temperature | SMC `Tg*` sensors | 10 s, or 5 s with the dashboard open |
| SoC die temperature | PMU `tdie*` sensors via `IOHIDEventSystemClient` | 10 s, or 5 s with the dashboard open |
| Thermal state | `com.apple.system.thermalpressurelevel` notification | event-driven |
| System power | SMC `PSTR` | 5 s, dashboard only |
| Fans | SMC `FNum`, `F<n>Ac` (actual), `F<n>Mx` (max) | 5 s, dashboard only |
| Top processes | `proc_listallpids` + `proc_pid_rusage` (CPU-time delta, physical footprint) | 2 s, dashboard only |

**MacPulse only samples what you can see.** A metric hidden from the menu bar isn't read while the
dashboard is closed. With the default menu bar (CPU + RAM) the temperature sensors are read only
while the dashboard is open. Nothing is sampled or redrawn while the item can't be seen (full-screen
app, auto-hidden menu bar, notch overflow), or during sleep, display sleep, screen lock and fast
user switching.

See [docs/METRICS.md](docs/METRICS.md) for the details: how temperatures are discovered and
filtered, why top processes are limited to your own, and what each number means.

## Resource use

Measured on an M4 Pro with macOS 27, two displays:

| State | CPU (share of one core) | Memory |
|---|---|---|
| Menu bar only, 2 s refresh (default) | ~0.1–0.3 % | ~45 MB |
| Menu bar only, 5 s refresh | lower: fewer menu bar redraws | same |
| Dashboard open | ~0.9 % | ~30–75 MB while open |
| Asleep, screen locked, item hidden | ~0 % (sampling stops) | same |

Most of the menu bar cost is macOS itself, which re-snapshots a status item on every change. So the
CPU label ignores ±1-point jitter (changes of 2+ points appear at once, smaller ones within 10 s),
and the item has a fixed width. The dashboard deliberately has no animations: SwiftUI renders the
dashboard on the CPU, and rolling-digit transitions alone used ~14 % of a core.

## Privacy and permissions

- **No network access.** The app contains no networking code, collects no analytics or telemetry
  and has no update checks.
- **No permission prompts.** It needs no Accessibility, Screen Recording, Full Disk Access or
  administrator password.
- **Read-only hardware access.** The SMC is only read, never written.
- **Stored settings:** only your menu bar choices, the refresh interval and the selected process
  tab, in the app's own `UserDefaults` domain (`app.macpulse.MacPulse`).

## Build from source

You only need the Xcode **Command Line Tools**; full Xcode isn't required.

```sh
xcode-select --install              # once, if you don't have the tools yet
git clone https://github.com/andrii-tretiak-ds/MacPulse.git
cd MacPulse
./build.sh                          # → build/MacPulse.app (Release, arm64, macOS 13+)
./build.sh --install                # also copies it to /Applications (quits a running copy)
open /Applications/MacPulse.app
```

The script compiles all sources with `swiftc` (Swift 6 language mode), strips the binary and
ad-hoc signs the app, which Apple Silicon and launch-at-login require.

## Uninstall

1. Click the menu bar item and untick **Launch at login**, then click **Quit**.
2. Delete `/Applications/MacPulse.app`.
3. Optional: remove its settings with `defaults delete app.macpulse.MacPulse`.

## FAQ and troubleshooting

**The menu bar item disappeared.** On a notched MacBook macOS hides items that don't fit. Turn off a
metric (or quit another menu bar app). MacPulse also pauses itself while hidden.

**Why are some processes missing from Top processes?** macOS hides CPU and memory usage of other
users' processes, such as root daemons and `WindowServer`, from non-privileged apps. Activity
Monitor uses a privileged helper for that. MacPulse deliberately runs without privileges, so it
lists your own processes. Hover **Top processes** to see how many were hidden.

**A temperature column is missing.** That sensor family doesn't exist on your chip, or all its
sensors returned implausible values, which happens while a cluster is power-gated. MacPulse never
shows invented numbers.

**Memory differs from Activity Monitor's "Memory Used".** It uses the same formula (app + wired +
compressed), but samples at a different moment. Small differences are normal.

**Does it work on Intel Macs?** No. Temperature sensors and CPU cluster detection are specific to
Apple Silicon, and the build targets `arm64`.

**Build fails with `redefinition of module 'SwiftBridging'`.** Some Command Line Tools installs
contain a stale `usr/include/swift/module.modulemap`. `build.sh` detects this and hides the file
with a compiler VFS overlay without changing your system. The permanent fix is
`sudo rm /Library/Developer/CommandLineTools/usr/include/swift/module.modulemap` or reinstalling
the Command Line Tools.

## Documentation

- [docs/METRICS.md](docs/METRICS.md): every metric, its source, and its caveats.
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): how the app is put together (sampling engine,
  threading, menu bar item, dashboard, performance decisions, private APIs).
- [CHANGELOG.md](CHANGELOG.md): release history.

## Contributing

Bug reports, sensor findings from other chips and pull requests are welcome. See
[CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE) © 2026 Andrii Tretiak
