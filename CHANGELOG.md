# Changelog

All notable public releases of Foreloop are documented here. Foreloop is pre-1.0 software; layouts, settings schemas, and internal tooling may evolve between minor releases.

## v0.1.13

- Project Preview waits for the pane to have a size before loading. Choose **Capture** and **Save on Mac** to keep a reviewed image locally. **Open latest** works offline. Saved images can contain sensitive information.
- Codex readings now ignore unrelated limit groups. Visible RAM readings still refresh every second, with less polling overhead.
- Closing a newly opened idle shell is less likely to trigger an unnecessary warning. Foreloop still asks when a job might be running.
- Saved tasks stop if the project path redirects elsewhere. Channel reminders reject circular dependencies and never run tasks automatically.
- Updates check the channel and repository before replacing the app.
- In **Agents → Preview**, use **Save & Review** to prepare one managed read-only task on a supported profile. Approving a request can use provider quota.
- Right-click an agent pane in Sessions to select its reopening behavior. Review provider hook changes before enabling them.
- Codex checks visible limits every 30 seconds and rechecks on return. Supported Codex and Claude plans use provider-reported names.
- Workstation and Tesla Roadster have quieter dark surfaces and clearer focus indicators.

## v0.1.11

- In Agents, choose Preview to review a saved agent's Space, model and unsupported settings. Direct launch stays blocked because an interactive terminal cannot enforce the permission policy. Open Channels for managed runs.
- Keep public updates on the public feed even when bundle metadata is missing.
- Wrap the missing CLI title in narrow panes and identify the agent in the spoken labels for Install, Install Guide and Remove from Bar.
- Remove the build machine’s unused Xcode search path before signing. Avoid repeating identical setting names in spoken labels.
- Test pane exit timing and draft cancellation independently of machine speed.

## v0.1.10

### Highlights
- **Unified header-strip navigation & shared design system:** Moved workspace navigation (`Agents`, `Channels`, `Work`, `Activity`, `Settings`, `Tools`) into each layout's own header strip and rebuilt controls, fields, rows, cards, rules, dialogs, empty states, and notices onto one per-layout design scale (`Workstation`, `One Silo`, `Severance`, and `Roadster`), with 24 pt minimum hit targets and custom keyboard focus rings.
- **Rebuilt workspace pages, portraits, and in-window sheets:** Rebuilt Agents (including five portrait styles per layout, expressions, custom tints, and preserved drafts), Channels (busy task lanes, Discussion, Files, Runs, Inbox, and agent search), Work (Tasks and private Versions), Activity, Settings, Looks, and all 31 dialogs with body-only scrolling and pinned footers down to 1024 x 680.
- **Unified Workstation Midnight Glass palette:** Harmonized all Workstation Midnight Glass fills, selection plates, active Space keys, switches, rules, and highlights onto a single cobalt family (`#2A44C0` / `#5B82E8` / `#82A5F2`).
- **Four-layout custom soundscapes:** Each layout now synthesizes its own material-specific audio cues (99 cues per layout) with single-sound press gating and a persistent title-bar mute switch.
- **Memory & leak remediation:** Eliminated full-window offscreen bitmaps, paused covered Ghostty renderers while full pages are open (verified lossless PTY output and ~46 to 66 ms repaint on close), stopped 0.5 Hz idle view-tree republishing, replaced `TextEditor` in `WorkspaceEditor` with native `NSTextView` teardown, and cleaned up terminal teardown observers, bringing idle 5020 x 2736 memory footprint below 300 MiB across all four layouts.
- **Per-pane conversation recovery & reliability:** Added scoped Claude, Antigravity, and Grok conversation resume across restarts, accurate Finished/Failed exit states, idle-shell close without redundant prompts, `SSH` config `Include`/symlink discovery, 12-tab overflow scrolling with visible close controls, and 381 Swift tests with 1,475 matching localization keys across English, Spanish, French, and Simplified Chinese.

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
