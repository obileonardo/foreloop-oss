# Development and Contributor Guide

This guide covers building Foreloop from source, navigating its SwiftPM modules, running targeted tests and localization checks, working safely alongside an installed daily app, and packaging signed/notarized releases.

---

## 1. Prerequisites

- **Hardware & OS:** Apple Silicon Mac (`arm64`) running **macOS 14.0** or later.
- **Toolchain:** Xcode / Swift toolchain supporting **Swift 6.2+** (CI runs **Swift 6.4** on `xcode-27` / Xcode 27.1).
- **Python 3:** Required for localization table verification (`pilot/scripts/check-localizations.py`).
- **No Zig or Ghostty source build needed:** `pilot/Package.swift` resolves `libghostty-spm` (`2.2.2026113001`) and `DisplayLink` (`3.0.1`) from pinned revisions in `pilot/Package.resolved`, downloading the SHA-256 verified `GhosttyKit.xcframework.zip`.

---

## 2. Module Layout

Foreloop is structured as a single SwiftPM package under `pilot/`:

| Target | Location | Responsibility |
|---|---|---|
| `ForeloopCore` | `pilot/Sources/ForeloopCore/` | Pure domain models, SQLite stores (`ChannelStore`, `ProjectWork`, `ProjectVersions`, `SkillActivity`), `SafetyGuards`, `ProjectFileAccess` (`O_NOFOLLOW`), `ClaudeOwnStatusLine`, `ChannelProvider`, `ChannelRunClaims`, usage/quota parsers, theme/palette math, and `PrivateUpdate` / `PrivateUpdateService`. Fully testable without AppKit or a window server. |
| `ForeloopPTY` | `pilot/Sources/ForeloopPTY/` | Minimal C helper (`ForeloopPTY.c` / `.h`) for POSIX PTY management and capture support. |
| `ForeloopPilot` | `pilot/Sources/ForeloopPilot/` | Native SwiftUI + AppKit desktop app: Ghostty surface bridge, 4 layouts (`Workstation`, `One Silo`, `Severance`, `Roadster`), Workspace pages (`Agents`, `Channels`, `Work`, `Activity`), `ProviderDiscovery`, `ManagedChannelRun`, `AgentHighlights.metal`, Settings, Looks, and audio cues. |
| `ForeloopCoreTests` | `pilot/Tests/ForeloopCoreTests/` | 409 fast, deterministic unit and integration tests using **Swift Testing** (`import Testing`). Runs in ~20 to 30 seconds with zero network or provider account requirements. |

---

## 3. Common Commands

All commands run from `pilot/` (or using `make -C pilot <target>`):

```sh
cd pilot

# Run all 409 Swift tests
make test

# Run a single test or matching filter
swift test --cache-path .build/spm-cache --scratch-path .build --filter PrivateUpdateTests

# Verify localization parity across en, es, fr, and zh-Hans (1,533 keys each)
python3 scripts/check-localizations.py

# Syntax-check shell and Python scripts
for script in scripts/*.sh; do sh -n "$script"; done
python3 -c "import ast, pathlib; [ast.parse(p.read_text(encoding='utf-8'), filename=str(p)) for p in sorted(pathlib.Path('scripts').rglob('*.py'))]"

# Build an isolated ad hoc development bundle ("Foreloop Test")
make bundle SIGN_IDENTITY=-
open build/ForeloopPilot.app

# Build and launch immediately (uses local Developer ID if available, otherwise ad hoc)
make run
```

---

## 4. `Foreloop Test` vs `daily` Bundle Isolation

`pilot/Makefile` defaults to `VARIANT=test`:
- **Bundle ID:** `com.elvisobi.foreloop.pilot.test`
- **App Name:** `Foreloop Test`
- **Data Directory:** `~/Library/Application Support/Foreloop Test/`

This ensures development builds never touch a real daily `Foreloop.app` installation (`com.elvisobi.foreloop.pilot`, `~/Library/Application Support/Foreloop/`).

Internal automation probes (`--probe-dir`, `--probe-background`, and layout/interaction probes) and test-only features (such as `Local Call`) are gated behind `!BuildVariant.isDaily` so they remain available in `Foreloop Test` while staying disabled in signed `daily` releases.

---

## 5. Code Conventions and Review Checklist

1. **Keep logic in `ForeloopCore`:** Put parsing, storage, safety checks, layout geometry math, and update verification in `ForeloopCore` with unit tests in `ForeloopCoreTests`.
2. **Test every fix:** Bug fixes and security hardenings should include a deterministic Swift Testing test that fails without the fix.
3. **Keep all 4 localization tables in sync:** Any user-visible string added via `InterfaceLanguage.text(...)` must be added to `en`, `es`, `fr`, and `zh-Hans` under `pilot/Localization/` and pass `python3 pilot/scripts/check-localizations.py`.
4. **No em dashes (`U+2014`):** Project style avoids literal em dashes in code comments, UI copy, docs, and commit messages.
5. **Respect safety invariants:**
   - Never log, print, or persist secrets/tokens; run untrusted text through `SafetyGuards.redactSecrets`.
   - Use POSIX `O_NOFOLLOW` descriptor reads (`ProjectFileAccess`) for project and config file I/O.
   - Keep external actions (Git push, file writes outside staging, CLI installs, shell execution) behind visible user approvals.
   - Keep `swift test` warning-free under Swift 6 strict concurrency.

---

## 6. Release Packaging, Signing, and Notarization

Maintainers producing official signed releases use `pilot/scripts/release.sh` via `pilot/Makefile`:

```sh
cd pilot

# 1. Local optimized, hardened-runtime, Developer ID signed build (no Apple upload)
make release-build TAG=v0.1.13 BUILD_NUMBER=80

# 2. Full signed + Apple-notarized + stapled + Gatekeeper-verified + SHA-256 release
make release TAG=v0.1.13 BUILD_NUMBER=80 NOTARY_PROFILE=foreloop
```

`release.sh` automatically:
1. Runs `make test` (all 409 tests).
2. Builds an optimized `release` bundle with `VARIANT=daily HARDENED=1`, embedding `LICENSE` and `THIRD_PARTY_NOTICES.md` into `Foreloop.app/Contents/Resources/` and keeping `ForeloopUpdateChannel=public` + `ForeloopUpdateRepository=obileonardo/foreloop-oss` from `pilot/scripts/Info.plist`.
3. Verifies Developer ID signature, hardened runtime, secure timestamp, and microphone-only entitlements (`pilot/scripts/Foreloop.entitlements`), rejecting `get-task-allow`.
4. Submits the archive via `xcrun notarytool` (`notarize` mode), staples the ticket, validates Gatekeeper (`spctl --assess`) on both the built bundle and a freshly quarantined download copy, and emits `Foreloop-<TAG>.zip.sha256`.
