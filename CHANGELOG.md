# Changelog

All notable changes to MacPulse are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.1.0] - 2026-11-06

### Changed

- The dashboard looks like the dark macOS desktop widgets: a grey gradient, a hairline rim and
  rounded corners, in a borderless panel instead of a popover. The menu bar item stays highlighted
  while it is open, and Esc closes it.
- Calmer colours: section titles are grey with SF Symbol icons, and the only colours are lime,
  yellow and red, always meaning status. No blue anywhere.
- CPU, GPU and SoC temperatures sit on light tiles: name, average, hottest sensor.
- Top processes show an initial tile per app and the helper type in grey, e.g. `Chrome · Renderer`.
- The menu bar toggles, refresh interval, Launch at login and Quit moved to a Settings page (⌘,).
- The menu bar item shows SF Symbol icons before CPU, RAM and the temperatures instead of `·`
  separators.

### Added

- A status line at the top of the dashboard: `All systems normal`, or the most serious current
  problem, plus the Mac model and RAM.
- Menu bar refresh intervals of 1 s and 10 s next to 2 s and 5 s.

## [1.0.2] - 2026-11-05

### Fixed

- On an inactive display's menu bar, normal values now dim even while another value shows an orange
  or red warning (for example, the CPU % stayed bright when memory was under pressure).

## [1.0.1] - 2026-11-03

### Changed

- The dashboard opens instantly and fades out when it closes.

### Fixed

- The menu bar item now dims on an inactive display's menu bar like the system items; orange and
  red warnings dim too.

## [1.0.0] - 2026-11-02

First public release.

### Added

- Menu bar item showing any of CPU %, memory used, and CPU, GPU and SoC temperatures as plain text
  (`10% · 17 GB · 39°`), with orange / red warning colours and a fixed width.
- Dashboard: CPU with P/E-core load; memory with swap, usage bar and pressure; CPU, GPU and SoC
  temperatures with the hottest sensor and macOS thermal state; system power and fans; top three
  processes by CPU or memory.
- Menu bar settings in the dashboard: choice of metrics, 2 s / 5 s refresh, launch at login.
- Sampling that follows visibility and stops during sleep, screen lock, full-screen apps and notch
  overflow.

### Performance

- Dashboard without animations: an open dashboard uses under 1 % of one core, down from ~14 % with
  rolling-digit transitions.

[Unreleased]: https://github.com/andrii-tretiak-ds/MacPulse/compare/v1.1.0...HEAD
[1.1.0]: https://github.com/andrii-tretiak-ds/MacPulse/compare/v1.0.2...v1.1.0
[1.0.2]: https://github.com/andrii-tretiak-ds/MacPulse/compare/v1.0.1...v1.0.2
[1.0.1]: https://github.com/andrii-tretiak-ds/MacPulse/compare/v1.0.0...v1.0.1
[1.0.0]: https://github.com/andrii-tretiak-ds/MacPulse/releases/tag/v1.0.0
