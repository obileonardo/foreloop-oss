<p align="center">
  <img src="docs/assets/foreloop-icon.png" width="128" height="128" alt="Foreloop app icon">
</p>

<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/foreloop-lockup-dark.svg">
    <img src="docs/assets/foreloop-lockup-light.svg" width="320" alt="foreloop">
  </picture>
</h1>

<p align="center">
  <strong>The native macOS terminal designed for working with multiple AI coding agents side by side.</strong><br>
  Ghostty PTY speed, dedicated agent Spaces, ordered multi-agent Channels, portable Projects, live usage meters, custom icon packs, procedural agent avatars, and four live-switchable layouts.
</p>

<p align="center">
  <a href="https://github.com/obileonardo/foreloop-oss/releases/latest"><img src="https://img.shields.io/github/v/release/obileonardo/foreloop-oss?label=Download&color=2563eb" alt="Latest Release"></a>
  <a href="https://github.com/obileonardo/foreloop-oss/actions/workflows/tests.yml"><img src="https://github.com/obileonardo/foreloop-oss/actions/workflows/tests.yml/badge.svg" alt="Tests"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-16a34a" alt="MIT License"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B%20(Apple%20Silicon)-111827" alt="macOS 14+ Apple Silicon">
  <img src="https://img.shields.io/badge/Swift-6.4-334155" alt="Swift 6.4">
</p>

<p align="center">
  <a href="#what-foreloop-offers">Overview</a> ·
  <a href="#four-layouts-three-looks">Layouts</a> ·
  <a href="#custom-icons-and-agent-avatars">Icons & Avatars</a> ·
  <a href="#guide-1-agent-spaces-splits-and-terminal-core">Spaces</a> ·
  <a href="#guide-2-multi-agent-channels-and-approvals">Channels</a> ·
  <a href="#guide-3-projects-work-versions-and-activity">Projects</a> ·
  <a href="#guide-4-settings-looks-and-customization">Settings</a> ·
  <a href="#download-and-install">Download</a> ·
  <a href="#build-from-source">Build</a>
</p>

<p align="center">
  <img src="docs/assets/screenshots/workstation-terminal.png" width="100%" alt="Foreloop Workstation layout in Midnight Glass showing a live Ghostty terminal, 3D isometric terminal grid diagram, Instruments panel, Space bar, and Workspace navigation.">
</p>

---

## What Foreloop Offers

AI-assisted software engineering today rarely lives in a single tool. You run `zsh` for builds and Git, Codex for implementation, Claude Code for deep reviews, Antigravity or Gemini for second opinions, and custom CLIs alongside them. Standard terminals turn that into anonymous tabs, lost context, opaque rate limits, copy-pasted handoffs, and unguarded file edits.

**Foreloop** is a native SwiftUI + AppKit Mac terminal powered by Ghostty's embeddable rendering engine (`libghostty-spm`). It runs everything `Terminal.app` runs (`zsh`, `ssh`, `vim`, `tmux`, scripts, `git`) and wraps it in a calm, local-first command deck built specifically for multi-agent work:

| Value Pillar | What You Get in Foreloop |
|---|---|
| **Real PTYs, zero vendor lock-in** | Hosts each provider's own official CLI (`codex`, `claude`, `agy`, `gemini`, `vibe`, `grok`, `openclaw`, or any custom CLI) inside genuine Ghostty PTYs. No web scraping, no proxy middleman, no cloud telemetry. |
| **Zero-interruption context switching** | Jump between 8+ Spaces (`⌃1` to `⌃8`), switch between 4 full layouts, change Looks, or move across **Terminal**, **Agents**, **Channels**, **Work**, and **Activity** while every running shell stays untouched. |
| **Auditable multi-agent coordination** | Assemble named agent teams with discovered CLI models, send 1 to 6 ordered `@mention` requests, isolate proposed code edits inside Git worktrees with SQLite path locks, and gate actions behind **Ask First**, **Balanced**, or scoped **Autonomous** approvals. |
| **Portable project intelligence** | Keep Git status, ordered context sets, estimated context-window cost, Markdown memory, automatic local UTF-8 file checkpoints (**Versions**), and redacted **Handoff Packets** tied to each project folder. |
| **Live visibility without guesswork** | Read real plan quota windows (`5H` / `WK`), context fill, and macOS RAM pressure from official CLI commands/hooks, plus out-of-sight Space attention alerts, Dock/menu-bar face states, and a cross-Space **Activity** feed. |
| **Designer-grade native craft** | Four complete layouts (**Workstation**, **One Silo**, **Severance**, **Roadster**), three Looks (**Midnight Glass**, **Paper Studio**, **Mono Grid**), 52 custom icons per layout, 20 avatar portrait style sheets, bundled JetBrains Mono, four layout-specific soundscapes (99 cues each), and 4 languages. |

> **Current Release (`v0.1.13`, pre-1.0 preview):** Download the signed, Apple-notarized macOS app directly from [GitHub Releases](https://github.com/obileonardo/foreloop-oss/releases/latest). Core terminal emulation, Spaces, Projects, four Layouts, three Looks, unified header-strip navigation and shared per-layout design scale, four custom soundscapes, per-pane conversation recovery, live ordered Channel delivery (Codex, Claude, Antigravity), provider model discovery, 1,533 localized strings across 4 languages, and 409 unit/integration tests are active today.

---

## New in 0.1.13

- Project Preview waits for the pane to have a size before loading. Choose **Capture** and **Save on Mac** to keep a reviewed image locally. **Open latest** works offline. Saved images can contain sensitive information.
- Codex readings now ignore unrelated limit groups. Visible RAM readings still refresh every second, with less polling overhead.
- Closing a newly opened idle shell is less likely to trigger an unnecessary warning. Foreloop still asks when a job might be running.
- Saved tasks stop if the project path redirects elsewhere. Channel reminders reject circular dependencies and never run tasks automatically.
- Updates check the channel and repository before replacing the app.
- In **Agents → Preview**, use **Save & Review** to prepare one managed read-only task on a supported profile. Approving a request can use provider quota.
- Right-click an agent pane in Sessions to select its reopening behavior. Review provider hook changes before enabling them.
- Codex checks visible limits every 30 seconds and rechecks on return. Supported Codex and Claude plans use provider-reported names.
- Workstation and Tesla Roadster have quieter dark surfaces and clearer focus indicators.

## Four Layouts, Three Looks

Switch between **Workstation**, **One Silo**, **Severance**, and **Roadster** at any time while your running terminals stay alive. Each layout re-architects the entire window: rulers, instruments, Space selector, icon pack, portrait shaders, and palette contrast.

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/screenshots/workstation-terminal.png" alt="Workstation layout in Midnight Glass showing 3D terminal grid diagram, Instruments, and Space bar.">
      <p align="center"><strong>Workstation</strong> · Drafting-sheet rulers, live 3D isometric split diagram, Instruments telemetry, and cobalt Space bar.</p>
    </td>
    <td width="50%">
      <img src="docs/assets/screenshots/silo-terminal.png" alt="One Silo layout in Midnight Glass showing lit numbered top keys, inline tabs, reset timer, and radial quota gauge.">
      <p align="center"><strong>One Silo</strong> · Phosphor-green register console, numbered hardware keys, inline tab bar, reset countdown, and radial quota gauge.</p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/assets/screenshots/severance-terminal.png" alt="Severance layout in Midnight Glass showing curved cyan CRT bezel and animated bottom Space bins.">
      <p align="center"><strong>Severance</strong> · Curved cyan CRT bezel with adjustable phosphor glow, oval meridian seal, and animated Space bins.</p>
    </td>
    <td width="50%">
      <img src="docs/assets/screenshots/roadster-terminal.png" alt="Roadster layout in Midnight Glass showing curved crimson cockpit, perimeter telemetry scales, and centered hexagonal Space wheel.">
      <p align="center"><strong>Roadster</strong> · Curved crimson cockpit frame, flanking perimeter telemetry scales, crisp white legends, and hexagonal Space wheel.</p>
    </td>
  </tr>
</table>

### Built-In Looks: Midnight Glass, Paper Studio, and Mono Grid
Pair any layout with **Midnight Glass** (deep dark), **Paper Studio** (crisp daylight blueprint), or **Mono Grid** (high-contrast monochrome), or import your own ANSI palette from iTerm2, Ghostty, Alacritty, VS Code, or Base16.

<table>
  <tr>
    <td width="33.3%">
      <img src="docs/assets/screenshots/workstation-picker.png" alt="Live Layout switcher menu in Midnight Glass.">
      <p align="center"><strong>Live Layout Switcher</strong> (`Midnight Glass`)</p>
    </td>
    <td width="33.3%">
      <img src="docs/assets/screenshots/explore-agents-workstation.png" alt="Paper Studio daylight look in Workstation.">
      <p align="center"><strong>Paper Studio</strong> (Daylight blueprint theme)</p>
    </td>
    <td width="33.3%">
      <img src="docs/assets/screenshots/workstation-monogrid.png" alt="Mono Grid monochrome look in Workstation.">
      <p align="center"><strong>Mono Grid</strong> (High-contrast monochrome)</p>
    </td>
  </tr>
</table>

See [docs/LAYOUTS.md](docs/LAYOUTS.md) for the complete visual system reference.

---

## Custom Icons and Agent Avatars

### 52 Layout-Matched Custom Icons per Theme
Rather than reusing generic system symbols across drastically different themes, every Foreloop layout carries its own authored 52-glyph icon set across **Solid**, **Line**, **Duotone**, and **Framed** variants.

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/icons/icons-workstation.png" alt="Workstation 52-glyph custom icon sheet across Solid and Line treatments.">
      <p align="center"><strong>Workstation Icons</strong> · 52 glyphs (Solid & Line)</p>
    </td>
    <td width="50%">
      <img src="docs/assets/icons/icons-silo.png" alt="One Silo 52-glyph custom icon sheet across Duotone, Solid, Line, and Framed treatments.">
      <p align="center"><strong>One Silo Icons</strong> · 52 glyphs (Duotone, Solid, Line & Framed)</p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/assets/icons/icons-severance.png" alt="Severance 52-glyph custom icon sheet across Duotone, Solid, Line, and Framed treatments.">
      <p align="center"><strong>Severance Icons</strong> · 52 glyphs (Duotone, Solid, Line & Framed)</p>
    </td>
    <td width="50%">
      <img src="docs/assets/icons/icons-roadster.png" alt="Roadster 52-glyph custom icon sheet across Solid and Line treatments.">
      <p align="center"><strong>Roadster Icons</strong> · 52 glyphs (Solid & Line)</p>
    </td>
  </tr>
</table>

### Procedural Agent Avatars (20 Style Families)
Give every agent in your roster an unmistakable face. Foreloop includes 8 animal heads (**Bear**, **Otter**, **Fox**, **Lynx**, **Owl**, **Hare**, **Raven**, **Ram**) and 8 human silhouettes across 4 eye expressions (`Loops`, `Bars`, `Dots`, `Arcs`), optional blink animations, and color swatches. Every avatar automatically adapts to your active layout's visual language (**Blueprint**, **Wireframe**, **Sculpture**, **Hologram**, **Etching**, **X-Ray**, **Cyborg**, **Machine**, **Pixel**, and **Animals**).

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/portraits/portraits-workstation-animals.png" alt="Workstation Animals avatar sheet.">
      <p align="center"><strong>Workstation · Animals</strong></p>
    </td>
    <td width="50%">
      <img src="docs/assets/portraits/portraits-workstation-blueprint.png" alt="Workstation Blueprint human avatar sheet.">
      <p align="center"><strong>Workstation · Blueprint</strong></p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/assets/portraits/portraits-silo-sculpture.png" alt="One Silo 3D Sculpture avatar sheet.">
      <p align="center"><strong>One Silo · Sculpture</strong></p>
    </td>
    <td width="50%">
      <img src="docs/assets/portraits/portraits-severance-hologram.png" alt="Severance Hologram wireframe avatar sheet.">
      <p align="center"><strong>Severance · Hologram</strong></p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/assets/portraits/portraits-roadster-animals.png" alt="Roadster crimson angular Animals avatar sheet.">
      <p align="center"><strong>Roadster · Animals</strong></p>
    </td>
    <td width="50%">
      <img src="docs/assets/portraits/portraits-roadster-cyborg.png" alt="Roadster Cyborg telemetry avatar sheet.">
      <p align="center"><strong>Roadster · Cyborg</strong></p>
    </td>
  </tr>
</table>

<details>
<summary>View One Silo & Severance Animals avatar sheets</summary>

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/portraits/portraits-silo-animals.png" alt="One Silo Animals avatar sheet.">
      <p align="center"><strong>One Silo · Animals</strong></p>
    </td>
    <td width="50%">
      <img src="docs/assets/portraits/portraits-severance-animals.png" alt="Severance Animals avatar sheet.">
      <p align="center"><strong>Severance · Animals</strong></p>
    </td>
  </tr>
</table>

</details>

---

## Guide 1: Agent Spaces, Splits, and Terminal Core

Foreloop organizes your terminal into dedicated **Spaces** so each CLI keeps its own persistent tabs, splits, scrollback, working directory, and usage telemetry.

<p align="center">
  <img src="docs/assets/screenshots/workstation-sessions.png" width="100%" alt="Foreloop Sessions sidebar with split panes and live 3D split-pane diagram in Workstation layout.">
</p>

### Built-In Spaces

| Space | Default CLI | Live Telemetry | Key Capabilities |
|---|---|---|---|
| **Shell** | `zsh` (login shell) | macOS RAM usage & pressure | Full Ghostty VT/xterm emulation, tabs, splits, command history (`⌘⇧M`), SSH Remote Hosts |
| **Codex** | `codex` | Official `5H` / `WK` rate limits & context | Theme-matched prompt/approval highlights (Metal shader), Channels delivery & model discovery |
| **Antigravity** | `agy` | Official model-group quotas & status line | Channels delivery & model discovery, confirmation attention detection |
| **Claude** | `claude` | Official status-line context & turn hooks | Hardened `O_NOFOLLOW` status-line relay, Channels delivery & model discovery, Skill activity |
| **Gemini** | `gemini` | Official CLI session integration | Persistent PTY Space, Quote Reply, project context & handoffs |
| **Mistral** | `vibe` | Official CLI session integration | Persistent PTY Space, Quote Reply, project context & handoffs |
| **Grok** | `grok` | Official hook events & period readings | Wait/attention hooks, theme-matched picker highlights |
| **OpenClaw** | `openclaw` | Official CLI session integration | Persistent PTY Space, Quote Reply, project context & handoffs |
| **Custom Spaces** | Any CLI on `PATH` | Optional session monitoring | Add any CLI with custom launch flags via **Explore Agents -> + Add Custom Space...** |

### Everyday Terminal Workflows
- **Switch & Pair Spaces:** Jump with `⌃1` to `⌃8` or `⌃←` / `⌃→`, open two Spaces side by side with `⌃⌘2`, inspect everything in **Space Overview** (`⌘⇧K`), or search across every Space, layout, project, and menu item with **Command Palette** (`⌘K`).
- **Splits, Floating Panes & Sessions Sidebar:** Split right (`⌘D`) or below (`⌘⇧D`), drag/swap panes, float or zoom a pane, or toggle **Terminal -> Sessions Sidebar** to rename and jump between panes across Spaces.
- **Quote Reply (`⇧⌘R`):** Highlight any output in an agent terminal to draft a clean plain-text reply back into that pane without automatically pressing Return.
- **Quick Terminal & Remote Hosts:** Summon a slide-down **Quick Terminal** (`⌃⌥` + backtick), search scrollback (`⌘F`), fuzzy-search shell history (`⌘⇧M`), save literal `~/.ssh/config` aliases or `user@host:port` hosts in **Terminal -> Remote Hosts...**, and enable opt-in **Command Output Cards**.
- **Theme-Matched Agent Highlights:** A custom Metal pass (`AgentHighlights.metal`) harmonizes Codex, Claude, and Grok prompt/approval fills with your active layout without modifying terminal bytes.

<details>
<summary>View Explore Agents catalog and theme-matched Codex terminal highlights</summary>

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/screenshots/explore-agents-workstation.png" alt="Explore Agents catalog showing CLI detection and Add Custom Space.">
      <p align="center"><strong>Explore Agents</strong> · Auto-detects CLIs on your PATH; never uninstalls anything.</p>
    </td>
    <td width="50%">
      <img src="docs/assets/screenshots/codex-terminal-highlights.png" alt="Theme-matched Codex prompt and approval highlights across Foreloop layouts.">
      <p align="center"><strong>Theme-Matched Codex Rows</strong> · Harmonized via Metal shader without mutating bytes.</p>
    </td>
  </tr>
</table>

</details>

---

## Guide 2: Multi-Agent Channels and Approvals

In **Agents**, choose **Preview** on a saved agent to check its Space, model and unsupported settings. Direct terminal launch stays blocked because the terminal cannot enforce agent permissions. **Open Channels** opens managed tasks without sending a request.

**Agents** and **Channels** turn multiple coding CLIs into a structured, auditable team right inside your terminal window. See [docs/CHANNELS.md](docs/CHANNELS.md) for the complete reference.

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/screenshots/workstation-agents.png" alt="Agents Studio showing portrait picker, platform selector, default model, and instructions.">
      <p align="center"><strong>Step 1: Agents Studio</strong> · Pick a portrait, provider, discovered model, and role instructions.</p>
    </td>
    <td width="50%">
      <img src="docs/assets/screenshots/workstation-channels.png" alt="Channels task board showing four agents, Git worktrees, Discussion, File Ownership, Run History, and Dictate.">
      <p align="center"><strong>Step 2: Channels Board</strong> · Assign tasks, prepare Git worktrees, and dispatch ordered requests.</p>
    </td>
  </tr>
</table>

### Step-by-Step Workflow (`v0.1.13`)
1. **Create your team in `Agents`:** Choose a platform (**Codex**, **Claude**, or **Antigravity**), pick a portrait and color swatch, click **Default model** to discover models exposed by that CLI (or enter a saved/manual model ID), and write scoped role instructions.
2. **Send ordered requests in `Channels -> Tasks` or `Discussion`:** Type a request mentioning 1 to 6 members in order (for example, `@Aster Draft the API contract. @Iris Audit edge cases and error paths.`). Verify the execution order, provider, and model shown above **Send**. Each step sees earlier answers in that send without leaking terminal scrollback or unrelated threads.
3. **Keep local planning separate:** **Post Task** creates a local assignment on the board and **Add note** posts a local discussion note; neither triggers a provider call.
4. **Reply & Dictate:** Click **Reply** on any completed run in **Discussion** to hand off its full saved result to another agent, or use **Dictate** for up to one minute of on-device speech-to-text drafting (always editable before posting).
5. **Control execution with `Approvals`:**
   - **Ask First:** Confirms every single provider request before dispatch.
   - **Balanced:** Starts the explicitly listed agents on **Send**; **Propose File Edits...** executes in an isolated Git worktree with SQLite path locks and shows a diff before writing.
   - **Autonomous:** Permits **Send and apply** to apply small, bounded edits only to selected tracked text files inside the agent's assigned writable folders in its worktree; larger rewrites, added project context, budget exceptions, and shell commands still wait for review.

<table>
  <tr>
    <td width="33.3%">
      <img src="docs/assets/screenshots/roadster-channels.png" alt="Channels board styled in Roadster.">
      <p align="center"><strong>Channels in Roadster</strong></p>
    </td>
    <td width="33.3%">
      <img src="docs/assets/screenshots/silo-channels.png" alt="Channels board styled in One Silo.">
      <p align="center"><strong>Channels in One Silo</strong></p>
    </td>
    <td width="33.3%">
      <img src="docs/assets/screenshots/approvals-silo.png" alt="Approvals inbox styled in One Silo.">
      <p align="center"><strong>Approvals Inbox</strong></p>
    </td>
  </tr>
</table>

---

## Guide 3: Projects, Work, Versions, and Activity

Register any Git repository or local folder as a portable **Project** (`⌘P` / `⌘⇧O`) to keep context, tasks, checkpoints, and subagent visibility organized alongside your code:

- **Work -> Tasks:** Tracks visible agent requests submitted in registered folders alongside Channel tasks with explicit status transitions (**To do**, **In progress**, **Needs review**, **Done**).
- **Work -> Versions:** Saves private local UTF-8 checkpoints before edits (up to 30 snapshots per project, automatically skipping hidden, ignored, binary, and sensitive files) with **Review Restore** and undo.
- **Activity:** Aggregates reported subagents and active runs across Codex, Antigravity, and Claude with one-click jump back to the originating pane.
- **Context Sets, Handoffs, Skills & MCP:** Maintain ordered context files with live token-cost estimates against provider limits, export redacted **Handoff Packets**, link local **Skills**, inspect **MCP** server health anonymously, and preview local web servers in a strict `127.0.0.1` loopback drawer.

<table>
  <tr>
    <td width="33.3%">
      <img src="docs/assets/screenshots/workstation-work.png" alt="Project Work tasks view tracking open requests and Channel tasks.">
      <p align="center"><strong>Work -> Tasks</strong></p>
    </td>
    <td width="33.3%">
      <img src="docs/assets/screenshots/workstation-versions.png" alt="Project Work local Versions checkpoints view.">
      <p align="center"><strong>Work -> Versions</strong></p>
    </td>
    <td width="33.3%">
      <img src="docs/assets/screenshots/workstation-activity.png" alt="Cross-Space Agent Activity feed across Codex, Antigravity, and Claude.">
      <p align="center"><strong>Agent Activity</strong></p>
    </td>
  </tr>
</table>

---

## Guide 4: Settings, Looks, and Customization

Both **Settings** (`⌘,`) and **Looks** (`⇧⌘,`) open as draggable, resizable in-app windows so you can adjust behavior and appearance live without interrupting any terminal. Read the full reference in [docs/SETTINGS.md](docs/SETTINGS.md).

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/screenshots/settings-terminal-roadster.png" alt="Settings Terminal tab in Roadster showing Session summaries, Project Work, Local versions, Copy-on-select, and Quote Reply.">
      <p align="center"><strong>Settings -> Terminal</strong> · Session summaries, Project Work & local Versions toggles, Copy-on-select, Quote Reply, quit confirmation.</p>
    </td>
    <td width="50%">
      <img src="docs/assets/screenshots/settings-notifications-workstation.png" alt="Settings Notifications tab in Paper Studio showing attention alerts and subagent hook setup buttons.">
      <p align="center"><strong>Settings -> Notifications</strong> · Space attention alerts, Claude/long-shell notifications, and guided subagent hooks.</p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/assets/screenshots/looks-palette-roadster.png" alt="Looks Palette editor showing color swatches and live WCAG AA contrast ratios.">
      <p align="center"><strong>Looks -> Palette</strong> · Live color controls with real-time WCAG contrast checks and 5-format ANSI palette import.</p>
    </td>
    <td width="50%">
      <img src="docs/assets/screenshots/looks-typography-workstation.png" alt="Looks Typography editor showing JetBrains Mono Default, sizing, spacing, ligatures, and Reset type.">
      <p align="center"><strong>Looks -> Typography</strong> · Bundled JetBrains Mono, spacing/ligatures sliders, and confirmed Reset type / Reset Look.</p>
    </td>
  </tr>
</table>

<details>
<summary>View Settings -> Shortcuts and Built-In Looks Gallery</summary>

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/screenshots/settings-shortcuts-workstation.png" alt="Settings Shortcuts tab listing customizable bindings.">
      <p align="center"><strong>Settings -> Shortcuts</strong> · Rebind any action with conflict detection.</p>
    </td>
    <td width="50%">
      <img src="docs/assets/screenshots/review-look-gallery.jpg" alt="Built-in Looks gallery showing Midnight Glass, Paper Studio, and Mono Grid.">
      <p align="center"><strong>Looks -> Presets</strong> · Live preview across all built-in Looks.</p>
    </td>
  </tr>
</table>

</details>

- **Four Layout Soundscapes:** Each layout synthesizes its own material-specific audio palette (99 cues per layout) covering launch, CLI sign-in, prompt submit, attention alerts, approvals, and navigation, with a persistent one-click mute speaker icon in every layout's title bar.
- **Four Languages:** Follows macOS **Language & Region** across English (`en`), Spanish (`es`), French (`fr`), and Simplified Chinese (`zh-Hans`) with 1,533 parity-verified keys.

---

## Download and Install

### System Requirements
- **macOS:** macOS 14.0 (Sonoma) or later on **Apple Silicon (`arm64`)** (Intel Macs are not currently supported).
- **Optional CLIs:** Foreloop works out of the box as a standalone terminal in **Shell** with `zsh`. Install any official agent CLI (`codex`, `agy`, `claude`, `gemini`, `vibe`, `grok`, `openclaw`) on your `PATH` and sign in through that CLI's own flow to enable its Space.

### Install the Signed & Notarized Release (`v0.1.13`)
1. Download `Foreloop-v0.1.13.zip` and `Foreloop-v0.1.13.zip.sha256` from the [latest GitHub Release](https://github.com/obileonardo/foreloop-oss/releases/latest).
2. Verify the SHA-256 digest before extracting:

```sh
shasum -a 256 -c Foreloop-v0.1.13.zip.sha256
```

3. Double-click `Foreloop-v0.1.13.zip` in Finder and drag `Foreloop.app` into `/Applications` (or `~/Applications`).
4. Launch Foreloop. Official releases are Developer ID signed, hardened-runtime enabled, stapled, and notarized by Apple.

### In-App HTTPS Updates & Rollback
Signed builds check [GitHub Releases](https://github.com/obileonardo/foreloop-oss/releases/latest) over HTTPS at launch, roughly every six active hours, or via **Foreloop -> Check for Updates...**. Every update is verified for allowlisted GitHub HTTPS asset hosts, SHA-256 checksum, safe ZIP entries, Developer ID signature, matching signing team, and Gatekeeper/notarization before swapping atomically while keeping active terminals alive and retaining the previous bundle for instant rollback.

---

## Build from Source

Requires **macOS 14+ (Apple Silicon)**, **Swift 6.2+** (tested on **Swift 6.4** / Xcode 27.1), and **Python 3**. No Zig compiler or Ghostty source build is needed: SwiftPM downloads the SHA-256 pinned `libghostty-spm` XCFramework automatically.

```sh
git clone https://github.com/obileonardo/foreloop-oss.git
cd foreloop-oss/pilot

# Run all 409 ForeloopCore unit and integration tests
make test

# Verify localization parity across en, es, fr, and zh-Hans (1,533 keys each)
python3 scripts/check-localizations.py

# Build and launch an isolated ad hoc development app ("Foreloop Test")
make bundle SIGN_IDENTITY=-
open build/ForeloopPilot.app
```

- **Safe contributor isolation:** `make bundle` builds **Foreloop Test** (`com.elvisobi.foreloop.pilot.test`, isolated data directory `~/Library/Application Support/Foreloop Test`) so local development never touches an installed daily app.
- **Hardened & notarized release builds:** `make release-build TAG=v0.1.13` builds an optimized hardened-runtime daily bundle with `LICENSE` and `THIRD_PARTY_NOTICES.md` inside `Foreloop.app/Contents/Resources/`; `make release TAG=v0.1.13` also notarizes, staples, Gatekeeper-checks, and checksums the archive.

See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) for the complete contributor engineering guide.

---

## Keyboard Shortcuts

Every shortcut can be customized in **Settings -> Shortcuts** (`⌘,`).

| Group | Keys | Action |
|---|---|---|
| **Spaces** | `⌃1` to `⌃8` | Switch directly to Spaces 1 through 8 |
| | `⌃←` / `⌃→` | Switch to previous or next Space |
| | `⌘⇧K` | Open Space Overview |
| | `⌃⌘2` | Open Space Beside (paired side-by-side Spaces) |
| **Tabs & Panes** | `⌘T` / `⇧⌘[` / `⇧⌘]` | New Tab / Previous Tab / Next Tab |
| | `⌘D` / `⌘⇧D` / `⌥⌘W` | Split Right / Split Below / Close Pane |
| | `⌃Tab` / `⌃⇧Tab` | Move keyboard focus out of the terminal into app controls |
| **Navigation & Search** | `⌘K` | Command Palette (Spaces, layouts, Looks, projects, panes, menus) |
| | `⌘P` / `⌘⇧O` | Find Project / Open Project |
| | `⌘F` / `⌘G` / `⌘⇧G` | Find in Terminal / Next Match / Previous Match |
| | `⌘⇧F` / `⌘⇧M` | Search Workspace / Fuzzy Command History |
| **Workspace & Replies** | `⇧⌘R` | Quote Reply on selected agent terminal text (inserts without submitting) |
| | `⌘\` | Toggle Instruments panel |
| | `⌘,` / `⇧⌘,` | Open Settings / Open Looks |
| | `⌃⌥` + backtick | Toggle Quick Terminal |

---

## Safety and Privacy

Foreloop runs local shells and third-party CLIs under your macOS user permissions and adds layered safeguards around automation, files, and updates (see [docs/SAFETY.md](docs/SAFETY.md)):

- **Explicit approval gates:** Managed Git pushes, proposed Channel file edits, CLI installs, safe Trash moves, and multi-line or privileged pastes outside bracketed paste require explicit visible confirmation showing the exact command or target.
- **Worktree & lock isolation:** Managed Channel edits run inside isolated Git worktrees with read-only provider sandboxes and SQLite-transactional file claims before any diff is applied.
- **POSIX safe I/O & redaction:** Sensitive paths (`.ssh`, `.gnupg`, `Secrets.noindex`, `OneDrive*`) are excluded from scans and recovery; file access uses descriptor-based `O_NOFOLLOW` guards; recognized token formats are redacted before writing logs, transcripts, handoffs, or diagnostics.
- **Hardened hooks & loopback boundaries:** Untrusted repo-tracked `.claude/settings.json` status-line commands are skipped by default unless explicitly opted in (`FORELOOP_TRUST_PROJECT_STATUSLINE=1`); Project Preview binds strictly to `127.0.0.1` loopback origins; internal probe flags are disabled in signed daily builds.

---

## Architecture and Documentation

```text
LICENSE                      MIT License for Foreloop source code
THIRD_PARTY_NOTICES.md       SwiftPM dependencies, bundled fonts, mesh, and marks
TRADEMARKS.md                Foreloop brand reservation and third-party disclaimers
docs/
  ARCHITECTURE.md            System diagram, SwiftPM modules, SQLite stores, HTTPS updater
  CHANNELS.md                Agents Studio, model discovery, ordered delivery, approvals, worktrees
  DEVELOPMENT.md             Build, test, localization parity, probes, signing & notarization
  LAYOUTS.md                 Workstation, One Silo, Severance, Roadster, icons, avatars, Looks
  SAFETY.md                  Threat model, approval gates, redaction, O_NOFOLLOW, binary provenance
  SETTINGS.md                Terminal, Notifications/Hooks, Shortcuts, Palette, Typography guide
  assets/                    App icon, adaptive wordmarks, 52-glyph icon sheets, avatars, screenshots
pilot/
  Package.swift              SwiftPM manifest (ForeloopCore, ForeloopPTY, ForeloopPilot)
  Package.resolved           Pinned dependency revisions (libghostty-spm, DisplayLink)
  Makefile                   test, build, bundle, run, probe, release-build, release
  Localization/              en, es, fr, zh-Hans .lproj string tables (1,533 keys each)
  Sources/ForeloopCore/      Models, SQLite stores, safety guards, Channel delivery, updater
  Sources/ForeloopPTY/       Minimal C PTY capture helper
  Sources/ForeloopPilot/     SwiftUI + AppKit app, 4 layouts, Ghostty integration, Metal shader
  Tests/ForeloopCoreTests/   409 unit and integration tests (Swift Testing)
  scripts/                   Info.plist, entitlements, release script, localization parity check
```

| Guide | Covers |
|---|---|
| [docs/CHANNELS.md](docs/CHANNELS.md) | Agents Studio, model discovery, ordered 1-to-6 delivery, approval modes, worktrees, file claims, Discussion & Dictate |
| [docs/LAYOUTS.md](docs/LAYOUTS.md) | All 4 layouts, 3 Looks, 52-glyph icon packs, 20 avatar portrait sheets, retro audio cues, localization |
| [docs/SETTINGS.md](docs/SETTINGS.md) | Terminal settings, session summaries, local storage toggles, notifications & subagent hooks, shortcuts, palette & typography |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | System overview, module boundaries, local SQLite/JSON schemas, public HTTPS update pipeline |
| [docs/SAFETY.md](docs/SAFETY.md) | Threat model, approval gates, secret redaction, POSIX `O_NOFOLLOW`, trust boundaries |
| [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) | Building from source, Swift Testing commands, localization checks, probe flags, release signing |
| [SUPPORT.md](SUPPORT.md) | Checksum verification, in-app updates, rollback, storage defaults, troubleshooting |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Issue forms, pull request checklist, local test commands, style conventions |
| [SECURITY.md](SECURITY.md) | Private vulnerability reporting, `foreloop@elvisobi.com`, response policy |
| [CHANGELOG.md](CHANGELOG.md) | Public release history |
| [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) | Contributor Covenant 2.1 community standards |

---

## FAQ and Contact

- **Do I need AI subscriptions or API keys to use Foreloop?**
  No. Foreloop runs immediately as a native Ghostty-powered macOS terminal in **Shell** (`zsh`). Agent Spaces and Channels are optional and use whichever official CLIs you already have installed and signed into.
- **Does Foreloop collect telemetry or proxy my prompts?**
  No. There is no telemetry backend and no cloud sync. Every CLI talks directly to its own provider under your existing CLI login, and all Foreloop state stays locally under `~/Library/Application Support/Foreloop/`.
- **Why Apple Silicon (`arm64`) and macOS 14+ only?**
  Foreloop builds on macOS 14 SwiftUI/AppKit APIs and links the Apple Silicon `libghostty-spm` XCFramework.
- **How do I reach the maintainer?**
  Open an [Issue](https://github.com/obileonardo/foreloop-oss/issues) for bugs or feature requests, or email [foreloop@elvisobi.com](mailto:foreloop@elvisobi.com) (and use GitHub Private Vulnerability Reporting for security reports).

---

## Licence and Attribution

- Foreloop's original source code is licensed under the **MIT License** (see [LICENSE](LICENSE)).
- Foreloop's name, app icon, and wordmark are reserved; third-party names and marks belong to their respective owners (see [TRADEMARKS.md](TRADEMARKS.md)).
- Third-party dependencies (`libghostty-spm`, upstream Ghostty, `DisplayLink`), bundled fonts (`JetBrains Mono`, `IBM 3270`), the MediaPipe canonical face mesh, and provider marks are credited in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
