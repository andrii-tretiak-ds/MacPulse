# Contributing to MacPulse

Thanks for helping. Bug reports, sensor findings from other chips and pull requests are all welcome.

## Reporting a bug

Open an issue and include:

- Mac model and chip (e.g. *MacBook Pro 14", M3 Pro*) and macOS version.
- What you expected and what happened. Add a screenshot of the menu bar item or dashboard if it
  helps.
- For wrong or missing temperatures: what another tool shows for the same sensor, and whether the
  Mac was idle or under load.

## Sensor reports from other chips

MacPulse discovers sensors by naming families (`Tp*`, `Te*`, `Tg*`, `PMU tdie*`) instead of a
hardcoded list, and has been verified on an M4 Pro. Reports from M1, M2, M3 and newer chips are
especially valuable, both "it works" and "this column is missing".

## Development setup

You only need the Xcode Command Line Tools:

```sh
xcode-select --install
./build.sh            # build/MacPulse.app
./build.sh --install  # copy to /Applications and replace a running copy
open /Applications/MacPulse.app
```

There is no Xcode project and no Swift package. `build.sh` compiles `Sources/*.swift` directly. Read
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) first: it explains the sampling engine, threading and
the performance decisions.

## Guidelines

- **No new dependencies.** MacPulse is deliberately a single self-contained app.
- **No privileges or permission prompts.** Features that need root, Accessibility, Screen Recording
  or Full Disk Access are out of scope.
- **Never show invented numbers.** Discard implausible sensor values and hide what isn't available.
- **Keep it cheap.** Sample only what is visible, assign `@Published` values only when they
  change, and avoid animations in the dashboard (SwiftUI renders the popover on the CPU). If a
  change touches sampling or rendering, measure CPU before and after, for example with
  `ps -o time= -p $(pgrep -x MacPulse)` over 30 s, and mention the numbers in the PR.
- **Build without warnings.** The project uses Swift 6 language mode with strict concurrency.
- **Style:** follow the surrounding code. Keep types small, document *why* in comments, and keep the
  dashboard's colours and sizes in `Theme.swift`.

## Pull requests

1. Fork the repository and create a branch from `main`.
2. Make the change and run `./build.sh` (it must finish with no warnings).
3. Run the app and check the menu bar item and the dashboard with your change.
4. Update the docs (`README.md`, `docs/`) if behaviour or metrics change, and add a line to
   `CHANGELOG.md` under *Unreleased*.
5. Open the pull request with a short description and, for UI changes, a screenshot.

By contributing you agree that your contribution is licensed under the [MIT license](LICENSE).
