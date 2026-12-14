# Settings and Looks Guide

Foreloop separates behavioral preferences (**Settings**, `⌘,`) from visual appearance (**Looks**, `⇧⌘,`). Both open as draggable, resizable floating windows inside the app so you can inspect changes live without hiding or restarting your terminal.

---

## 1. Settings (`⌘,`)

### Terminal Settings
Open **Settings -> Terminal** to control session persistence, local project storage, selection behavior, and quit safety:

<p align="center">
  <img src="assets/screenshots/settings-terminal-roadster.png" width="90%" alt="Foreloop Settings Terminal view in Roadster showing Session summaries, Project Work tracking, local versions, copy-on-select, Quote Reply, and quit confirmation.">
</p>

| Setting | Default | What it does |
|---|---|---|
| **Session summaries** | `Ask every time` | Controls what happens when you close an agent pane: review an excerpt before saving (**Ask every time**), generate on-device via Apple Intelligence, use the closing agent's own signed-in plan, or turn **Off**. |
| **Track agent requests in Project Work** | Enabled (registered folders) | Captures visible agent prompts submitted inside registered project folders into **Work -> Tasks** on this Mac. |
| **Save local versions when drafting a prompt** | Enabled (registered folders) | Takes private UTF-8 local checkpoints of eligible text files before edits (up to 30 snapshots per project; skips hidden, ignored, binary, and sensitive files). |
| **Copy selected terminal text** | Enabled | Copies highlighted terminal text automatically with visual confirmation. Hold `Shift` while dragging to select inside mouse-aware TUIs. |
| **Show Quote Reply on selection** | Enabled | Offers **Quote Reply** (`⇧⌘R`) on highlighted agent output to draft a clean quoted reply without auto-submitting. |
| **Record history in new zsh sessions** | Optional | Enables Foreloop's searchable fuzzy shell history (`⌘⇧M`), skipping credential-like commands automatically. |
| **Ask before quitting with running sessions** | Enabled | Prompts for confirmation before closing active PTYs and preserves quit-recovery state. |

### Notifications and Subagent Hooks
Open **Settings -> Notifications** to configure out-of-sight Space attention alerts and connect subagent activity hooks for **Activity**:

<p align="center">
  <img src="assets/screenshots/settings-notifications-workstation.png" width="90%" alt="Foreloop Settings Notifications view in Paper Studio showing attention toggles and Codex, Antigravity, Gemini, and Vibe subagent hook buttons.">
</p>

- **Attention alerts:** Highlight when an out-of-sight Space needs input or finishes a background turn; optional alerts for Claude turns, long-running shell commands (>= 2 seconds), and quota warnings.
- **Subagent activity hooks:** Claude and Grok connect automatically at launch. Use the guided hook installers for **Codex**, **Antigravity**, **Gemini**, and **Vibe** to surface delegated subagents in the **Activity** page.
- **Privacy guarantee:** Notification banners include only built-in Space names and event types, never prompt text or project contents.

### Shortcuts and Shell Profiles
Open **Settings -> Shortcuts** to inspect or rebind any keyboard shortcut with automatic conflict checking, or **Settings -> Shell Profiles** to define custom shell launch environments and startup commands. Click **Show Settings File** in the bottom-left corner at any time to inspect the underlying JSON files inside `~/Library/Application Support/Foreloop/`.

<p align="center">
  <img src="assets/screenshots/settings-shortcuts-workstation.png" width="90%" alt="Foreloop Settings Shortcuts view in Paper Studio listing customizable keyboard bindings.">
</p>

---

## 2. Looks (`⇧⌘,`)

Open **Looks** (`⇧⌘,`) to switch presets or tune colors, typography, surface effects, cursors, and icon packs in real time:

### Palette and Live WCAG Contrast
<p align="center">
  <img src="assets/screenshots/looks-palette-roadster.png" width="90%" alt="Foreloop Looks Palette editor in Roadster displaying hex color pickers and live WCAG AA contrast ratios.">
</p>

- Pick terminal background, foreground, workspace accent, and selection colors with **real-time WCAG contrast ratio indicators** (e.g., `Text contrast 17.49:1 · AA`).
- Import complete ANSI 16-color palettes from **iTerm2** (`.itermcolors`), **Ghostty**, **Alacritty**, **VS Code**, or **Base16**.
- Every customization stays reversible via confirmed **Reset Look...**.

### Typography and Bundled JetBrains Mono
<p align="center">
  <img src="assets/screenshots/looks-typography-workstation.png" width="90%" alt="Foreloop Looks Typography editor in Paper Studio showing JetBrains Mono Default, font size, line spacing, letter spacing, ligatures, and Reset type.">
</p>

- **JetBrains Mono** (Regular, Medium, Bold, Italic) is bundled with Foreloop and selected by default so code and box-drawing glyphs look crisp immediately.
- Adjust font family, point size, line spacing, letter spacing, ligatures, and interface font independently, or restore defaults cleanly with **Reset type...**.

---

## 3. Explore Agents and Approvals

- **Explore Agents** (bottom-right of the Space bar): Lists all built-in agent CLIs with live detection (`Installed · In the bar` vs `Not installed`), safe guided installation, toggle visibility in the Space bar, and **+ Add Custom Space...** for any CLI on your `PATH`.
- **Approvals** (title bar): Switch between **Ask First**, **Balanced**, and **Autonomous** modes and inspect pending or historical session approval requests in one place.

<table>
  <tr>
    <td width="50%">
      <img src="assets/screenshots/explore-agents-workstation.png" alt="Explore Agents catalog showing Codex, Antigravity, Claude, Gemini, Mistral, Grok, OpenClaw, and Add Custom Space.">
      <p align="center"><strong>Explore Agents</strong> · Auto-detect installed CLIs or add custom Spaces.</p>
    </td>
    <td width="50%">
      <img src="assets/screenshots/approvals-silo.png" alt="Approvals inbox in One Silo layout.">
      <p align="center"><strong>Approvals Inbox</strong> · Review commands, file edits, and policy state.</p>
    </td>
  </tr>
</table>
