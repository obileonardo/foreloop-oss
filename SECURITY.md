# Security Policy

Foreloop hosts real local shells and AI agent CLIs with the permissions of your macOS account. Please report any suspected vulnerability involving command execution, file access, approval bypasses, credential handling, MCP/network probing, or release verification privately.

## Reporting a Vulnerability

Use **GitHub Private Vulnerability Reporting** on this repository's Security tab, or email Elvis Obi at [foreloop@elvisobi.com](mailto:foreloop@elvisobi.com?subject=Foreloop%20security) with **Foreloop security** in the subject line.

Please include:
- Foreloop version or commit SHA and your macOS version
- Affected feature or file path and expected vs observed impact
- Reproduction steps using a disposable project and synthetic values (never include real tokens or credentials)

Please do not open public GitHub issues or pull requests for unpatched security vulnerabilities. If a credential was accidentally exposed on your machine, revoke and rotate it with the provider first.

## Trust Boundaries

- **Terminal and hosted CLIs:** Commands entered directly in a terminal pane and tools invoked inside an interactive agent CLI run under that shell or provider's own permission controls. Foreloop-managed actions (Git pushes, proposed managed edits, CLI installs, safe Trash deletions, and unsafe multiline pastes) require explicit in-app approval.
- **Secrets:** Foreloop does not store provider API keys in plaintext repository files. Local redaction filters known token formats before writing logs, transcripts, handoff packets, or diagnostics, though pattern filtering cannot guarantee catching every custom secret format.
- **Claude status-line relay:** By default, Foreloop's status-line relay skips repo-tracked `.claude/settings.json` files and only runs local or user-level status-line commands (set `FORELOOP_TRUST_PROJECT_STATUSLINE=1` only when you explicitly trust a repository's shared `.claude/settings.json`).
- **Prebuilt terminal core:** Foreloop depends on [`libghostty-spm`](https://github.com/Lakr233/libghostty-spm), which distributes a SHA-256-pinned prebuilt `GhosttyKit.xcframework` binary wrapping upstream Ghostty. See `THIRD_PARTY_NOTICES.md` for exact revision and checksum details.
- **Release verification:** Official signed builds are notarized by Apple and distributed on [GitHub Releases](https://github.com/obileonardo/foreloop-oss/releases) with matching `.sha256` checksum files.
