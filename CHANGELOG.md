# Changelog

All notable changes to MacPulse are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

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

[Unreleased]: https://github.com/andrii-tretiak-ds/MacPulse/compare/v1.0.2...HEAD
[1.0.2]: https://github.com/andrii-tretiak-ds/MacPulse/compare/v1.0.1...v1.0.2
[1.0.1]: https://github.com/andrii-tretiak-ds/MacPulse/compare/v1.0.0...v1.0.1
[1.0.0]: https://github.com/andrii-tretiak-ds/MacPulse/releases/tag/v1.0.0
