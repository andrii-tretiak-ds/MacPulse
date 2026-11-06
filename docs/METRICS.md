# Metrics

What every number in MacPulse means, where it comes from, and its limits. All readings are taken
without root, entitlements or permission prompts.

## CPU

| Value | Source |
|---|---|
| Total % | `host_processor_info(PROCESSOR_CPU_LOAD_INFO)`: per-core user + system + nice ticks over total ticks, as the delta between two consecutive samples, averaged over all logical CPUs |
| P-cores % / E-cores % | The same deltas, averaged per cluster. Cluster membership is read once from the device tree (`IODeviceTree:/cpus`, property `cluster-type`: `P` or `E`) |

- The first sample after a pause (sleep, menu bar hidden) has no delta, so CPU shows `–` for one
  interval instead of an average spanning the pause.
- In the **menu bar** the value ignores ±1-point jitter. Changes of 2+ points appear immediately,
  smaller ones after at most 10 s. This avoids menu bar redraws, which cost far more than sampling.
  The dashboard always shows the exact value.
- Colours (menu bar only): orange from 70 %, red from 90 %.

## Memory

| Value | Source |
|---|---|
| Used | `host_statistics64(HOST_VM_INFO64)`: (internal pages − purgeable pages) + wired + compressor pages, multiplied by the page size. This matches Activity Monitor's **Memory Used** (App Memory + Wired + Compressed) |
| Total | `ProcessInfo.physicalMemory` |
| Swap | `sysctl vm.swapusage` (`xsu_used`) |
| Pressure | `sysctl kern.memorystatus_vm_pressure_level`: 1 normal, 2 warning, 4 critical |

- The dashboard bar shows used / total. The dot shows pressure: green normal, yellow warning, red
  critical.
- In the menu bar the GB value turns orange on *warning* and red on *critical* pressure. High usage
  alone is normal on macOS, so pressure, not usage, decides the colour.

## Temperatures

### CPU and GPU (SMC)

On first use, MacPulse enumerates every SMC key once (about 3,400 keys on an M4 Pro, ~12 ms) and
keeps the 4-byte `flt ` keys of three Apple Silicon naming families:

| Family | Meaning |
|---|---|
| `Tp**` | Performance-core die sensors |
| `Te**` | Efficiency-core die sensors |
| `Tg**` | GPU die sensors |

- Keys with `x` as the third character (`Tpx*`, `Tex*`) are excluded. They are SMC-computed
  per-cluster aggregates (for example `Tex1` = max of `Te04…Te06`), not physical sensors, and would
  double-count in the average.
- **CPU** is the average of all valid P and E sensors. **max** is the hottest single sensor.
- No key name or value is hardcoded. A new chip only needs to keep the same naming families. The
  families have been stable from M1 to M4.

### SoC die (PMU)

The SoC value averages the PMU on-die sensors (`PMU tdie1…n`), read through
`IOHIDEventSystemClient` (usage page `0xFF00`, usage `5`, temperature events). These functions are
private IOKit exports, resolved at runtime with `dlsym`. If a future macOS removes them, the SoC
column disappears and nothing else breaks.

### Plausibility filter

Readings outside **15–125 °C** are discarded. A power-gated (idle) cluster reports nonsense such as
−4, 0, 2 or 5 °C (observed on an M4 Pro), and those values must never be displayed. If a family has
no sensors on a Mac, or none of its sensors returns a plausible value, its column is hidden rather
than showing a made-up number. An idle GPU can therefore drop out briefly and come back under load.

### Thermal state

The status next to **Temperature** is macOS's own thermal pressure level
(`com.apple.system.thermalpressurelevel`, event-driven, no polling). The names follow
`ProcessInfo.ThermalState`:

| Pressure level | Shown as | Dot |
|---|---|---|
| nominal | Nominal | green |
| moderate | Fair | green |
| heavy | Serious | yellow |
| trapping, sleeping | Critical | red |

### Colours

Temperature values turn yellow (dashboard) / orange (menu bar) from **85 °C** and red from
**95 °C**. Apple Silicon throttles around 105 °C, and sustained 85+ °C means heavy load.

## Power and fans

| Value | Source |
|---|---|
| Power | SMC `PSTR`: whole-system power draw in watts. Cross-checked on an M4 Pro against the battery controller's independent `PowerTelemetryData.SystemLoad`, whose moving average it matches |
| Fans | SMC `FNum` (fan count), `F<n>Ac` (actual RPM), `F<n>Mx` (maximum RPM) |

- **Fans off** means the Mac has no fans or they are below 100 RPM (Apple Silicon fans stop at low
  load). Otherwise the fastest fan is shown, e.g. `Fans 2400 rpm`.
- Readings outside plausible ranges (0.1–1000 W, 0–20,000 RPM) are discarded.
- Power and fans are only read while the dashboard is open.

## Top processes

| Value | Source |
|---|---|
| CPU | `proc_pid_rusage(RUSAGE_INFO_V4)`: user + system time delta over wall time, as a share of **one core** (like Activity Monitor; 150 % means 1.5 cores) |
| Memory | `ri_phys_footprint`, the **Memory** column of Activity Monitor |
| Name | Executable name from `proc_pidpath`, falling back to `proc_name` |

- **Only your own processes.** macOS does not return usage of other users' processes (root daemons,
  `WindowServer`, `fseventsd`…) to unprivileged apps. Activity Monitor uses a privileged helper for
  that. MacPulse deliberately runs without privileges, and the tooltip on **Top processes** shows
  how many processes were hidden.
- Helper names are shortened for space: `<App> Helper (<Type>)` → `<App> · <Type>`, and a leading
  `Google ` is dropped, so `Google Chrome Helper (Renderer)` → `Chrome · Renderer`.
- A full scan of ~500 processes takes about 2 ms and only runs while the dashboard is open.

## Sampling plan

| State | CPU + RAM | Temperatures | Power, fans, processes |
|---|---|---|---|
| Dashboard open | every 2 s | every 5 s (CPU, GPU, SoC) | power and fans every 5 s, processes every 2 s |
| Menu bar only | every 1, 2, 5 or 10 s (your setting), if CPU or RAM is shown | every 10 s, only the families shown in the menu bar | off |
| Item hidden (full screen, notch overflow, auto-hidden menu bar) | off | off | off |
| Sleep, display sleep, screen locked, fast user switching | off | off | off |
