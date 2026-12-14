# Foreloop Architecture

Foreloop is a native macOS application structured as a single Swift package (`pilot/Package.swift`) with three targets and one external dependency tree (`libghostty-spm` and `DisplayLink`).

## System Overview

```mermaid
flowchart TD
  UI["ForeloopPilot: App shell, Spaces, four layouts, Looks, Workspace pages"]
  TERM["Terminal engine: GhosttyTerminal (libghostty-spm) + ForeloopPTY"]
  CORE["ForeloopCore: Projects, context, memory, safety guards, approvals, updates"]
  CH["Channels orchestrator: SQLite tickets, worktrees, file-claim locks, inbox"]
  STORE["Local store: Application Support/Foreloop (SQLite + JSON) and .foreloop/ Markdown"]
  KC["macOS Keychain (via CLI keyring / signing)"]
  CLIS["Official agent CLIs: zsh, codex, agy, claude, gemini, vibe, grok, openclaw"]
  GIT["git + isolated worktrees"]
  UPD["GitHub Releases (HTTPS + SHA-256 + Gatekeeper)"]

  UI --> TERM
  UI --> CORE
  CORE --> CH
  CORE --> STORE
  CORE --> KC
  CORE --> UPD
  TERM --> CLIS
  CH --> GIT
```

## Targets and Boundaries

| Target | Path | Responsibility |
|---|---|---|
| `ForeloopCore` | `pilot/Sources/ForeloopCore/` | Pure Swift models and logic with zero SwiftUI/AppKit UI dependencies: project registry, context sync, handoff packets, secret redaction, SQLite `ChannelStore` and claim locks, skill discovery, MCP inventory and anonymous health checks, update signature/archive validation, localization keys, and layout geometry/contrast tokens. Covered by `ForeloopCoreTests`. |
| `ForeloopPTY` | `pilot/Sources/ForeloopPTY/` | Minimal C helper (`ForeloopPTY.c`) providing controlled PTY output capture over user-owned `0600` FIFOs without interfering with shell job control or window sizing. |
| `ForeloopPilot` | `pilot/Sources/ForeloopPilot/` | Native SwiftUI + AppKit application shell: `GhosttyTerminal` integration, Space lifecycle, four visual layouts (Workstation, One Silo, Severance, Roadster), Looks inspector, floating windows, Workspace pages (Terminal, Agents, Channels, Work, Activity), approvals inbox, and native verification probes (gated to non-daily Test builds). |

## Data Storage

- **Application data:** Stored under `~/Library/Application Support/Foreloop/` for daily builds and `~/Library/Application Support/Foreloop Test/` for development builds (`BuildVariant.swift`):
  - `Look.json`, `Terminal.json`, `Projects.json`, `Agents.json`, `ShellWorkspace.json`, `QuitRecovery.json`
  - `Channels.sqlite` (Channels, members, tickets, worktrees, file claims, run leases, inbox entries, discussions)
  - `SkillActivity.sqlite` (reported skill invocation counts)
  - `Versions/` (private local project checkpoints when enabled)
- **Project-local files:** Optional `.foreloop/memory/` Markdown summaries and handoff records inside registered project folders (with a managed `.gitignore` keeping private data out of Git by default).

## Channels Coordination on One Mac

Foreloop coordinates multiple local managed runs in SQLite using `BEGIN IMMEDIATE` write transactions:
- **Repository identity:** Linked Git worktrees share a repository slot limit keyed by canonical Git common directory.
- **Admission and locks:** Approving a run checks membership, worktree validity, manual file ownership, slot limits (up to two concurrent managed runs per repository, one per agent per Channel), and reserves the ticket and all declared relative edit paths atomically.
- **Leases and recovery:** Active runs carry a UUID and lease generation plus supervisor and child process identities (PID + start time). Stale leases reconcile process identity on restart before reassigning paths.
- **Review separation:** Managed runs execute in read-only scratch sandboxes and return structured diffs; applying any diff requires separate human approval and re-verifies file snapshots before writing.

## Usage Meter Data Path

1. Adapters query only official CLI commands (`codex`, `grok`, `agy`), documented status-line hooks (`claude`, `agy`), or local macOS VM statistics (Shell memory).
2. Each sample records its value, source, reset window, and timestamp.
3. The UI surfaces sample age explicitly and shows `Not available` where a CLI exposes no data rather than estimating or scraping web pages.

## Public HTTPS Update Pipeline

Signed public builds read `ForeloopUpdateChannel=public` and `ForeloopUpdateRepository=obileonardo/foreloop-oss` from `Contents/Info.plist`:
1. An ephemeral `URLSession` (zero cookies/credentials, strict redirect/host allowlist for `api.github.com`, `github.com`, `objects.githubusercontent.com`, and `release-assets.githubusercontent.com`) fetches the latest stable GitHub Release metadata.
2. When you click **Install Update**, Foreloop downloads the versioned `.zip` and `.sha256` assets, verifies the SHA-256 digest, inspects the ZIP entries to block path traversal or symlinks, extracts to an isolated staging directory, and verifies the Developer ID signature, matching signing team, and Gatekeeper/notarization status.
3. Only after every check succeeds does Foreloop swap `Foreloop.app` atomically while preserving the previous bundle for rollback and leaving running terminal sessions intact until you reopen.

## Related Documentation

- [CHANNELS.md](CHANNELS.md): Multi-agent delivery, model discovery, approval modes, and worktrees
- [LAYOUTS.md](LAYOUTS.md): Workstation, One Silo, Severance, Roadster, Looks, audio, and localization
- [SAFETY.md](SAFETY.md): Threat model, approval gates, redaction, and trust boundaries
- [DEVELOPMENT.md](DEVELOPMENT.md): Building, testing, localization checks, and release signing
