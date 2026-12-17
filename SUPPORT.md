# Support and Troubleshooting

## Install Foreloop

Foreloop runs on Apple Silicon Macs (`arm64`) with macOS 14 or later.

1. Download the latest `Foreloop-vX.Y.Z.zip` and its matching `.sha256` file from [GitHub Releases](https://github.com/obileonardo/foreloop-oss/releases/latest).
2. Verify the download checksum in Terminal before extracting:

```sh
shasum -a 256 -c Foreloop-v0.1.13.zip.sha256
```

The expected output ends with `: OK`. If verification fails, discard the archive and download both files again from the same release.
3. Double-click the ZIP in Finder and drag `Foreloop.app` into `/Applications` (or `~/Applications`). If updating manually, finish active Shell and agent sessions and quit Foreloop before replacing the bundle.
4. Open Foreloop and check **Foreloop -> About Foreloop** to confirm the installed version.

## Project Preview

Open a local development server and enter its address and port. Save only images you want to keep on this Mac. Saved images can include sensitive information. Open latest works when the server is offline.

## In-App Updates

Signed release builds check GitHub Releases over HTTPS at launch and roughly every six active hours, or on demand via **Foreloop -> Check for Updates...**:
- **Install Update** verifies the SHA-256 digest, archive contents, Developer ID signature, matching signing team, and Apple notarization before swapping the app atomically while your active terminals keep running.
- Finish your work, then quit and reopen Foreloop to activate the updated bundle.
- **Rollback:** The updater keeps the previous bundle in a hidden `.Foreloop-update-...` folder beside `Foreloop.app`. To roll back, quit Foreloop and swap the previous bundle back into place.
- If `/Applications` is not writable by your user account, place `Foreloop.app` in `~/Applications/`.

## Local Storage and Privacy Defaults

- **Tasks and earlier versions (`Work`):** Automatic local task tracking and private version snapshots start enabled for registered project folders. Both can be turned off independently under **Settings -> Terminal**. Snapshots store eligible UTF-8 text files locally up to configured size limits and skip hidden, ignored, binary, and recognized sensitive files, though filters can miss custom secrets. Keep separate backups for critical work.
- **Session summaries:** Closing an agent pane defaults to **Ask every time** so you review any excerpt before saving or generating a summary. Automatic modes (Apple Intelligence on-device, or the closing agent's own signed-in plan) and **Off** are configurable in **Settings -> Terminal**.
- **Protected folders:** Foreloop skips `.ssh`, `.gnupg`, `Secrets.noindex`, and `OneDrive*` directories during project scans, handoffs, and recovery.

## First Session Checklist

1. Open **Shell**, run `pwd`, and try **Find** (`⌘F`) on the output.
2. Switch between layouts from the title bar or **Layout** menu and confirm your running shell stays intact.
3. Press `⌘K` to open the Command Palette, search for a layout or action, and press `Return` (or `Escape` to cancel).
4. Open **Explore Agents** to inspect which agent CLIs are installed on your `PATH`. Foreloop works as a standalone terminal in Shell without any AI provider accounts.

## Reporting Issues

- **Bugs and feature requests:** Search [existing issues](https://github.com/obileonardo/foreloop-oss/issues), then use the [Bug form](https://github.com/obileonardo/foreloop-oss/issues/new?template=bug_report.yml) or [Task form](https://github.com/obileonardo/foreloop-oss/issues/new?template=task.yml).
- **Security reports:** Follow [SECURITY.md](SECURITY.md) (GitHub Private Vulnerability Reporting or [foreloop@elvisobi.com](mailto:foreloop@elvisobi.com?subject=Foreloop%20security)) instead of posting publicly.
- **General enquiries:** Email [foreloop@elvisobi.com](mailto:foreloop@elvisobi.com).
