# Layouts, Looks, Icons, Avatars, Audio, and Localization

Foreloop treats visual design as an active workspace tool rather than a static color scheme. **Layouts** (structural chrome, instruments, icon packs, portrait rendering, and geometry) and **Looks** (color temperature, contrast mode, terminal palette, typography, and cursor) switch independently without restarting a single PTY process.

---

## 1. Four Layouts

Switch layouts from the title bar **Layout** menu or via the **Command Palette** (`⌘K`):

<p align="center">
  <img src="assets/screenshots/workstation-picker.png" width="85%" alt="Foreloop Layout switcher dropdown listing Workstation, Silo, Severance, and Roadster.">
</p>

### Workstation
<p align="center">
  <img src="assets/screenshots/workstation-terminal.png" width="90%" alt="Workstation layout in Midnight Glass.">
</p>

- **Design character:** Precision technical drafting sheet and mission-control console.
- **Signature elements:** Unified cobalt rulers tracking active column/row counts, live 3D isometric terminal grid diagram reflecting focused splits, dedicated **Instruments** drawer, segmented Space bar with live Shell RAM gauge, and crisp architectural hardware glyphs.

### One Silo
<p align="center">
  <img src="assets/screenshots/silo-terminal.png" width="90%" alt="One Silo layout in Midnight Glass.">
</p>

- **Design character:** Monochrome mint-and-sage phosphor register terminal.
- **Signature elements:** Numbered top keys (`01 PROJECT`, `02 LAYOUT SILO`, `03 APPROVALS`, `04 INSTRUMENTS`, `05 LOOK`), inline tab strip, live reset countdown timer, stepped vertical quota bar, and radial context gauge.

### Severance
<p align="center">
  <img src="assets/screenshots/severance-terminal.png" width="90%" alt="Severance layout in Midnight Glass.">
</p>

- **Design character:** Curved cyan CRT workstation with recessed glass bezel.
- **Signature elements:** Smooth curved tube framing, adjustable CRT phosphor glow (respects macOS Reduce Motion and Increase Contrast), oval meridian project seal, and animated Space bins along the bottom rail whose lids react when an agent is working or needs attention.

### Roadster
<p align="center">
  <img src="assets/screenshots/roadster-terminal.png" width="90%" alt="Roadster layout in Midnight Glass.">
</p>

- **Design character:** Wide curved automotive instrument cockpit.
- **Signature elements:** Curved top and bottom crimson horizon rules, flanking perimeter telemetry scales (Shell RAM / Quota on the left, Context remaining on the right), crisp high-contrast white type, and a centered hexagonal rotating Space selector wheel.

---

## 2. Three Built-In Looks

Open **Looks** (`⇧⌘,`) to switch presets live across every layout (see [SETTINGS.md](SETTINGS.md) for palette and typography controls):

<table>
  <tr>
    <td width="33.3%">
      <img src="assets/screenshots/workstation-terminal.png" alt="Midnight Glass look in Workstation.">
      <p align="center"><strong>Midnight Glass</strong> · Deep dark surface tuned for long sessions.</p>
    </td>
    <td width="33.3%">
      <img src="assets/screenshots/explore-agents-workstation.png" alt="Paper Studio look in Workstation.">
      <p align="center"><strong>Paper Studio</strong> · Crisp daylight palette with blueprint accents.</p>
    </td>
    <td width="33.3%">
      <img src="assets/screenshots/workstation-monogrid.png" alt="Mono Grid look in Workstation.">
      <p align="center"><strong>Mono Grid</strong> · Distraction-free high-contrast monochrome.</p>
    </td>
  </tr>
</table>

---

## 3. Custom Icon Packs (52 Glyphs per Layout)

Every layout ships its own custom-authored 52-glyph icon library rendered on a precision 20-unit grid across **Solid**, **Line**, **Duotone**, and **Framed** treatments:

<table>
  <tr>
    <td width="50%">
      <img src="assets/icons/icons-workstation.png" alt="Workstation 52-glyph icon sheet across Solid and Line treatments.">
      <p align="center"><strong>Workstation Icons</strong> · 52 glyphs (Solid & Line)</p>
    </td>
    <td width="50%">
      <img src="assets/icons/icons-silo.png" alt="One Silo 52-glyph icon sheet across Duotone, Solid, Line, and Framed treatments.">
      <p align="center"><strong>One Silo Icons</strong> · 52 glyphs (Duotone, Solid, Line & Framed)</p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="assets/icons/icons-severance.png" alt="Severance 52-glyph icon sheet across Duotone, Solid, Line, and Framed treatments.">
      <p align="center"><strong>Severance Icons</strong> · 52 glyphs (Duotone, Solid, Line & Framed)</p>
    </td>
    <td width="50%">
      <img src="assets/icons/icons-roadster.png" alt="Roadster 52-glyph icon sheet across Solid and Line treatments.">
      <p align="center"><strong>Roadster Icons</strong> · 52 glyphs (Solid & Line)</p>
    </td>
  </tr>
</table>

---

## 4. Agent Avatar & Portrait System

Agents in Foreloop wear custom, layout-aware portraits rendered across **20 style sheets** (8 animal silhouettes + 8 human silhouettes, 4 eye expressions, optional blink animation, and curated color swatches) that transform visually to match whichever layout you choose:

<table>
  <tr>
    <td width="50%">
      <img src="assets/portraits/portraits-workstation-animals.png" alt="Workstation Animals portrait sheet: Bear, Otter, Fox, Lynx, Owl, Hare, Raven, Ram.">
      <p align="center"><strong>Workstation · Animals</strong> (Bear, Otter, Fox, Lynx, Owl, Hare, Raven, Ram)</p>
    </td>
    <td width="50%">
      <img src="assets/portraits/portraits-workstation-blueprint.png" alt="Workstation Blueprint human portrait sheet across 8 silhouettes and 4 expressions.">
      <p align="center"><strong>Workstation · Blueprint</strong> (8 vector mesh silhouettes)</p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="assets/portraits/portraits-silo-animals.png" alt="One Silo Animals portrait sheet in phosphor green.">
      <p align="center"><strong>One Silo · Animals</strong> (mint phosphor grid)</p>
    </td>
    <td width="50%">
      <img src="assets/portraits/portraits-silo-sculpture.png" alt="One Silo 3D shaded Sculpture portrait sheet.">
      <p align="center"><strong>One Silo · Sculpture</strong> (3D shaded phosphor faces)</p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="assets/portraits/portraits-severance-animals.png" alt="Severance Animals portrait sheet in cyan CRT rings.">
      <p align="center"><strong>Severance · Animals</strong> (cyan CRT rings)</p>
    </td>
    <td width="50%">
      <img src="assets/portraits/portraits-severance-hologram.png" alt="Severance Hologram portrait sheet in cyan wireframe.">
      <p align="center"><strong>Severance · Hologram</strong> (luminous wireframe portraits)</p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="assets/portraits/portraits-roadster-animals.png" alt="Roadster Animals portrait sheet in crimson telemetry reticles.">
      <p align="center"><strong>Roadster · Animals</strong> (angular crimson reticles)</p>
    </td>
    <td width="50%">
      <img src="assets/portraits/portraits-roadster-cyborg.png" alt="Roadster Cyborg portrait sheet in crimson telemetry reticles.">
      <p align="center"><strong>Roadster · Cyborg</strong> (cybernetic telemetry portraits)</p>
    </td>
  </tr>
</table>

---

## 5. Retro Audio Cues, Localization, and Accessibility

- **Four layout soundscapes (99 cues per layout):** Each layout synthesizes its own material-specific audio cues covering launch, CLI sign-in detection, prompt submission, questions, approvals, warnings, completion, accept/decline, and Space/tab/split navigation. Click the **speaker icon** in any layout's title bar to mute or unmute immediately.
- **Four languages (`en`, `es`, `fr`, `zh-Hans`):** Follows macOS **Language & Region** automatically across **1,533** verified localized keys (`pilot/scripts/check-localizations.py`).
- **Accessibility:** Respects macOS **Reduce Motion**, **Increase Contrast**, and **Reduce Transparency** across animations, CRT glow, Space bin lids, and color tokens. Move focus cleanly out of the terminal anytime with `⌃Tab` / `⌃⇧Tab`.
