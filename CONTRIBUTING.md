# Contributing to Foreloop

Thank you for your interest in contributing to Foreloop. Contributions are welcome under the MIT License (`LICENSE`); no Contributor License Agreement is required. All participation is governed by our [Code of Conduct](CODE_OF_CONDUCT.md).

## Start with an Issue

Search existing issues before opening a new one:
- **Bugs:** Use the [Bug form](https://github.com/obileonardo/foreloop-oss/issues/new?template=bug_report.yml) and include reproduction steps, Foreloop version, macOS version, active layout, and Look. Remove personal paths, tokens, and unrelated terminal output from screenshots and logs.
- **Features or docs:** Use the [Task form](https://github.com/obileonardo/foreloop-oss/issues/new?template=task.yml) to describe the goal, scope, and verification plan.
- **Security issues:** Report privately per [SECURITY.md](SECURITY.md).

## Local Setup and Build

### Prerequisites
- macOS 14 or later on Apple Silicon (`arm64`; Intel Macs are not currently supported)
- Xcode / Swift toolchain supporting Swift 6.2+ (tested with Swift 6.4 in Xcode 27.1)
- Python 3 (for localization table validation)

SwiftPM downloads the prebuilt `libghostty-spm` XCFramework automatically; no Zig toolchain or Ghostty source build is required.

### Build and Test

```sh
git clone https://github.com/obileonardo/foreloop-oss.git
cd foreloop-oss/pilot

# Run the unit test suite (ForeloopCoreTests)
make test

# Validate localization tables and helper scripts
python3 scripts/check-localizations.py

# Build an isolated development bundle ("Foreloop Test") signed ad hoc
make bundle SIGN_IDENTITY=-
open build/ForeloopPilot.app
```

**Foreloop Test** uses a separate bundle identifier (`com.elvisobi.foreloop.pilot.test`), separate data folder (`~/Library/Application Support/Foreloop Test`), and a title-bar marker so development builds never touch an installed daily `Foreloop.app` or its data.

### Optional Native Probes
`make probe PROBE_FLAGS="--probe-find"` builds `Foreloop Test` and runs AppKit interaction probes against disposable fixtures. Native probes require an interactive macOS window session and an idle Mac.

## Pull Request Guidelines

- Keep pull requests focused and reviewable on their own.
- Include `Closes #<issue>` when resolving an issue, summarize user-visible changes, and list the exact checks you ran.
- Run `make test` and `python3 scripts/check-localizations.py` before opening a PR.
- Add or update unit tests in `pilot/Tests/ForeloopCoreTests/` for core logic changes and bug fixes.
- Update `README.md` if your change alters user-facing controls, shortcuts, build steps, or requirements.
- Use synthetic/disposable sample data in tests and screenshots; never commit credentials, local paths, `.foreloop/`, or personal configs.
- Keep prose free of em dashes (`U+2014`) to match repository style.
