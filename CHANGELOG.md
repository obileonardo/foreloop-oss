# Changelog

All notable public releases of Foreloop are documented here. Foreloop is pre-1.0 software; layouts, settings schemas, and internal tooling may evolve between minor releases.

## v0.1.9 (Initial Public Preview)

### Highlights
- **Ordered multi-agent Channel delivery and model selection:** Discover available models from installed Codex, Claude, and Antigravity CLIs (or pick saved/manual model IDs); mention members in **Channels -> Tasks** or **Discussion** and send 1 to 6 ordered requests where each step receives earlier replies without leaking terminal history; govern execution with **Balanced**, **Ask First**, and scoped **Autonomous** approval modes.
- **Native macOS terminal core:** Powered by `libghostty-spm` (`GhosttyTerminal`) with login shell (`zsh`), truecolor, tabs, vertical/horizontal splits, pane drag/swap, floating/dockable panes, pane zoom, scrollback search, command history, shell profiles, command output cards, and Quick Terminal.
- **Agent Spaces:** Switch between Shell, Codex, Antigravity, Claude Code, Gemini CLI, Mistral Vibe, Grok, OpenClaw, and custom CLIs without stopping running sessions. Includes paired side-by-side Spaces (`⌃⌘2`), Space Overview (`⌘⇧K`), Command Palette (`⌘K`), and optional Sessions sidebar.
- **Workspace pages:** Full-window Terminal, Agents, Channels, Work (Tasks and private Versions checkpoints), and cross-Space Activity views that keep running PTY sessions alive while switching pages.
- **Projects and collaboration:** Portable project registry, ordered context sets, context token-cost estimates, handoff preview packets, Markdown project memory, workspace search (`⌘⇧F`), Git worktree-isolated managed Channel runs with file-claim coordination, approvals inbox, linked discussion threads, and on-device voice drafts.
- **Meters, Skills, and MCP:** Plan usage and context meters from official CLI commands/hooks, Shell memory monitoring, daily usage history, local Skill Library discovery/linking, and MCP server inventory/health diagnostics.
- **Four visual layouts and three Looks:** Switch independently between **Workstation**, **One Silo**, **Severance**, and **Roadster** across **Midnight Glass**, **Paper Studio**, and **Mono Grid**, with live palette/typography/cursor editing, bundled JetBrains Mono, reset-to-defaults confirmations, retro UI cues with a persistent mute switch, and English, French, Spanish, and Simplified Chinese localization.
- **Security and open-source readiness:** Public HTTPS GitHub Releases updater with SHA-256, ZIP traversal, Developer ID, and Gatekeeper checks; generic protected folder exclusions; hardened Claude status-line resolution (`O_NOFOLLOW`, untrusted project `.claude/settings.json` skipped by default); daily-build gating for internal probe flags; MIT licence and bundled third-party notices.
