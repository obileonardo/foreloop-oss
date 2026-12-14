# Agents and Channels Guide

Foreloop's **Agents** and **Channels** pages let you organize named AI personas, discover models exposed by your installed CLIs, send ordered multi-agent requests, isolate proposed code changes in Git worktrees, and review every diff or command through explicit approval policies.

<p align="center">
  <img src="assets/screenshots/workstation-agents.png" width="49%" alt="Foreloop Agents Studio showing portrait customization, platform selector, default model, and role instructions.">
  <img src="assets/screenshots/workstation-channels.png" width="49%" alt="Foreloop Channels board showing four agents, worktrees, Tasks, Discussion, File Ownership, Run History, Inbox, and Dictate.">
</p>

---

## 1. Agents Studio

Open **Agents** from the workspace navigation bar (your active terminal PTY keeps running underneath).

Each saved agent profile includes:
- **Identity and Portrait:** Name, role label, and an editable portrait chosen from five layout-aware portrait families, eight head silhouettes, four eye expressions (`Loops`, `Bars`, `Dots`, `Arcs`), optional blink animation, and curated backdrop swatches.
- **Platform and Model Selection:** Choose **Codex**, **Claude**, or **Antigravity** for managed Channel execution (or other installed CLIs for roster organization). Click **Default model** to discover models reported by that CLI on your Mac, pick from **Saved models**, enter a manual model ID (validated against strict alphanumeric/dot/hyphen/underscore rules), or leave on **Provider default**.
- **Instructions:** Scoped role instructions passed to that agent when it participates in a Channel request.
- **Context and Permissions:** Configure optional per-agent budgets, writable directory rules, and capability toggles. For plain-text answers and reviews, leave shell, Git, network, and computer-use permissions off.

Model discovery invokes only read-only metadata commands inside an isolated temporary directory with a minimal environment whitelist and a 12-second timeout. No prompts, project files, API keys, or transcripts are sent during discovery.

---

## 2. Ordered Multi-Agent Delivery (`Send`)

Open **Channels -> Tasks** or **Channels -> Discussion** for any registered project.

### Direct Requests vs Local Notes
- **`Send`:** Mention one to six Channel members in order (for example: `@Aster Draft a concise onboarding summary. @Iris Review it for accuracy.`). Foreloop displays the exact sequence, provider, and model above the **Send** button (the number on the button equals the number of provider requests that will run).
- **`Post Task`:** Saves a local task assignment on the Channel board without invoking any provider CLI.
- **`Add note`:** Saves a local discussion note in that Channel. Notes never trigger agent execution even if they contain `@mentions` or command text.

### Execution Rules
- Requests run sequentially (1 to 6 steps) while Foreloop stays open.
- Each agent uses its own installed CLI account and may consume that account's quota or incur provider charges.
- Each step receives the assignment, the agent's role instructions, and the completed answers from earlier steps in the same send. Unrelated terminal scrollback and other discussion threads stay out by default.
- If any step is declined, hits a quota/budget limit, or fails, the sequence stops immediately and remaining tasks stay on the board without automatic retry.
- Completed answers move tasks to **Needs review** so you can inspect the output before marking them **Done**.
- Agent replies can never schedule another run; there is no unattended background scheduler.

### Explicit Handoffs and Project Context
- **Reply:** Click **Reply** on any completed run in **Discussion** to pass its full saved result to another agent as an explicit handoff.
- **Review with project context:** When adding project files to a Channel send, Foreloop shows the exact files and material before dispatch.

---

## 3. Approval Modes

Click **Approvals** in the title bar to choose how Foreloop governs Channel execution and proposed edits across all layouts:

| Mode | Direct `Send` behavior | Proposed file edits (`Propose File Edits...`) |
|---|---|---|
| **Ask First** | Prompts for explicit confirmation before every individual provider request | Prompts before running and requires explicit approval before applying any diff |
| **Balanced** | Runs the explicitly named agents when you click **Send** | Runs in an isolated Git worktree and presents a reviewable diff before applying any change |
| **Autonomous** | Runs the explicitly named agents when you click **Send** | **Send and apply** may apply bounded small changes (limited byte removals and patch size) strictly to selected, tracked UTF-8 text files inside the agent's assigned writable folders and worktree; broader rewrites still wait for review |

In **all three modes**, budget exceptions, added project context, shell/terminal commands, and Git pushes still require explicit user review.

---

## 4. Worktree Isolation and File Ownership

When managed agents propose file edits inside a Git repository:
1. Foreloop creates or prepares a dedicated Git worktree for that agent rather than letting multiple agents write concurrently to your primary checkout.
2. Target file paths are reserved atomically via SQLite-backed **File Ownership** claims (`ChannelRunClaims.swift`). If another active run already holds a claimed path, the waiter takes no partial claim and cannot launch until the path is released.
3. Provider CLIs run inside strict read-only execution flags (`codex exec --sandbox read-only`, `claude --safe-mode --tools ""`, `agy --sandbox --mode plan` with tool permissions denied) and return structured edit proposals.
4. Before applying an approved diff, Foreloop re-verifies path claims, checks for symlinks/redirections, verifies exact UTF-8 round-trip integrity, and rolls back if any write fails.

---

## 5. Discussion, Run History, Inbox, and Voice Drafts

Every Channel exposes six focused views:
- **Tasks:** Kanban-style columns per member with worktree controls and explicit task states.
- **Discussion:** Linked chronological feed of task states, managed results, handoffs, and local notes (loads newest 60 entries, expandable to 500).
- **File Ownership:** Live inspection of active SQLite path claims across Channel runs.
- **Run History:** Paginated ledger of every run, retry, provider token reading, and edit outcome.
- **Inbox:** Addressed inter-agent messages and wait states scoped strictly to their recipient.
- **Members:** Add, reorder, designate a Channel Lead, or remove agents from the Channel.

### On-Device Dictation
Click **Dictate** in **Tasks** or **Discussion** to record up to one minute of on-device speech recognition (requires macOS microphone and speech recognition permissions for your locale). Review the transcript, click **Insert draft** (or **Discard**), and edit the text before clicking **Post Task**, **Add note**, or **Send**.

---

## 6. Channels Across Layouts

Channels inherits the active Foreloop layout and Look seamlessly:

<table>
  <tr>
    <td width="50%">
      <img src="assets/screenshots/roadster-channels.png" alt="Channels board styled in Roadster layout.">
      <p align="center">Channels in <strong>Roadster</strong></p>
    </td>
    <td width="50%">
      <img src="assets/screenshots/silo-channels.png" alt="Channels board styled in One Silo layout.">
      <p align="center">Channels in <strong>One Silo</strong></p>
    </td>
  </tr>
</table>
