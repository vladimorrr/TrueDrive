# Contributing to TrueDrive

Thanks for helping make TrueDrive better! Contributions of every size are welcome — bug reports, drive compatibility reports, docs fixes, and code.

## Ways to help

- **Report how your drive behaves.** The most valuable contribution for a drive tool is real-world coverage. Use the [drive report template](https://github.com/vladimorrr/TrueDrive/issues/new?template=drive_report.md) to tell us whether a drive reports health correctly or incorrectly.
- **Report bugs** with the [bug report template](https://github.com/vladimorrr/TrueDrive/issues/new?template=bug_report.md).
- **Suggest features** with the [feature request template](https://github.com/vladimorrr/TrueDrive/issues/new?template=feature_request.md). Check the Roadmap in the README first.
- **Send a pull request.** For anything larger than a small fix, please open an issue first so we can agree on the approach.

Security or data-safety problems: please **don't** open a public issue — see [SECURITY.md](SECURITY.md).

## Development setup

Requirements: macOS 13+, Xcode 15+ or the Command Line Tools with Swift 5.9+.

```sh
git clone https://github.com/vladimorrr/TrueDrive.git
cd TrueDrive
swift build
swift run TrueDrive          # launch the app
./scripts/test.sh              # run unit tests
swift run truedrive-cli list     # CLI (read-only)
```

To produce a distributable app and disk image:

```sh
./scripts/build-app.sh         # dist/TrueDrive.app (universal)
./scripts/make-dmg.sh          # dist/TrueDrive-<version>.dmg
```

## Project layout

| Path | Contents |
|---|---|
| `Sources/CDriveKit` | Small C shim over IOKit (NVMe SMART user client, ATA SMART interface). |
| `Sources/DriveCore` | Platform logic: drive discovery, HealthEngine, CapacityTester, Benchmark, SurfaceScanner. |
| `Sources/TrueDrive` | SwiftUI app. |
| `Sources/TrueDriveCLI` | Command-line tool. |
| `Tests/DriveCoreTests` | Unit tests. |
| `scripts/` | Build and packaging scripts. |
| `docs/` | Documentation and images. |

See [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md) for the architecture.

## Guidelines

- **Safety is the first requirement.** Code must never write to a drive outside TrueDrive's own temporary test files, and never to the system volume. Anything touching raw devices must be read-only. PRs that weaken these guarantees will not be merged.
- **No network access, no telemetry, no new runtime dependencies** without discussion. TrueDrive must keep working without Homebrew or any third-party tool installed.
- **No kernel extensions** and no system-wide installs.
- Keep `DriveCore` free of UI code so it stays testable and reusable by the CLI.
- Add or update unit tests for logic changes (scoring, verdicts, pattern generation, parsing).
- Follow the existing code style; prefer clear names and small functions over comments.
- Never include personal data (serial numbers, user names, local paths) in test fixtures, logs or screenshots.
- Update [CHANGELOG.md](CHANGELOG.md) under **Unreleased** for user-visible changes.

## Pull requests

1. Fork the repo and create a branch from `main`.
2. Make your change, with tests.
3. Run `swift build` and `./scripts/test.sh`.
4. Fill in the pull request template, including which drives/connections you tested on.

By contributing, you agree that your contributions are licensed under the project's [PolyForm Noncommercial License 1.0.0](LICENSE), and that the copyright holder may also license them to others.

## For maintainers

Suggested GitHub repository topics:

```
macos ssd smart nvme sd-card usb-flash-drive fake-usb disk-health crystaldiskinfo-alternative h2testw f3 disk-benchmark bad-sectors swiftui apple-silicon storage hard-drive mac-app
```


## Screenshots

The README screenshots are rendered from the real UI, offscreen:

```bash
B=dist/TrueDrive.app/Contents/MacOS/TrueDrive
$B --snapshot docs/images/screenshot-full.png --drive disk0
$B --snapshot docs/images/screenshot-compact.png --compact --drive disk0
$B --snapshot docs/images/screenshot-dark.png --dark --tool speed
```
