#!/usr/bin/env python3
"""Shared icon authoring engines and Foreloop inventory (D-054).

- Severance: High-craft 32x32 vector pixel-art canvas (exact 1px integer squares, zero mixels,
  44x44 CRT keycap tile frame, 25%/50% Bayer dithering, 32x32 optical construction grid).
- One Silo: Precision 24x24 chamfered architectural phosphor (exact 2u 45-degree chamfers,
  octagonal/hexagonal forms, explicit 32x32 clipPath pixel-dither fields with zero moire,
  240x240 high-res vector masks, detached 4-corner Citadel bracket tile frame).
"""

from __future__ import annotations

import math

ICON_GROUPS: list[tuple[str, list[tuple[str, str]]]] = [
    ("01 WORKSPACE & TERMINALS", [
        ("code-2", "Terminal / CRT Console"),
        ("bot", "Agent Space"),
        ("folder", "Project / Dossier"),
        ("folder-git-2", "Git Project / Repo"),
        ("file-text", "File / Transcript"),
        ("file-code-2", "Source Code File"),
        ("columns-2", "Split View / Dual Pane"),
        ("rows-3", "Stacked Panes / Rows"),
    ]),
    ("02 NAVIGATION & CHROME", [
        ("panel-left", "Sidebar / Drawer"),
        ("search", "Search / Palette"),
        ("command", "Command / Shortcut"),
        ("layout-grid", "Layouts / Presets"),
        ("chevron-down", "Chevron Down"),
        ("chevron-right", "Chevron Right"),
        ("maximize-2", "Focus / Expand"),
        ("external-link", "Open External"),
    ]),
    ("03 ACTIONS & CONTROLS", [
        ("plus", "Add / New Space"),
        ("x", "Close / Dismiss"),
        ("rotate-cw", "Refresh / Sync"),
        ("download", "Install / Import"),
        ("upload", "Export / Publish"),
        ("copy", "Copy / Duplicate"),
        ("pencil", "Edit / Rename"),
        ("trash-2", "Delete / Remove"),
    ]),
    ("04 STATUS & APPROVALS", [
        ("shield-check", "Security / Verified"),
        ("shield-alert", "Approval Required"),
        ("triangle-alert", "Warning / Attention"),
        ("circle-help", "Needs Answer / Help"),
        ("check", "Completed / Checked"),
        ("clock", "Waiting / Timeout"),
        ("lock", "Keychain / Locked"),
        ("bell", "Notifications / Bell"),
    ]),
    ("05 AGENTS, CHANNELS & TOOLS", [
        ("activity", "Usage / Instruments"),
        ("git-branch", "Git Branch / Worktree"),
        ("history", "Shell History / Timeline"),
        ("message-square-text", "Channels / Agent Chat"),
        ("skill", "Skills Library"),
        ("mcp", "MCP Servers"),
        ("plug", "Connections / Adapters"),
        ("hard-drive", "Project Memory / Storage"),
    ]),
    ("06 LOOKS, EXECUTION & SETTINGS", [
        ("swatch-book", "Looks / Palette"),
        ("type", "Typography"),
        ("layers", "Surface / Depth"),
        ("mouse-pointer", "Cursor"),
        ("sliders-horizontal", "Settings / Controls"),
        ("play", "Run / Start"),
        ("square", "Stop / Halt"),
        ("workflow", "Handoff / Workflow"),
    ]),
    ("07 WORKSPACE NAVIGATION", [
        ("agents", "Agent Profiles"),
        ("channels", "Project Channels"),
        ("agent-activity", "Agents and Subagents"),
        ("local-call", "Local Call"),
    ]),
    ("08 SOUND", [
        ("volume-2", "Sound On"),
        ("volume-x", "Sound Off"),
        ("mic", "Microphone On"),
        ("mic-off", "Microphone Muted"),
    ]),
]

ALL_ICONS: list[str] = [name for _, items in ICON_GROUPS for name, _ in items]
ICON_LABELS: dict[str, str] = {name: label for _, items in ICON_GROUPS for name, label in items}


def n(v: float) -> str:
    s = ("%.2f" % v).rstrip("0").rstrip(".")
    return "0" if s in ("", "-0") else s


# ===========================================================================
# SEVERANCE: High-Craft 32x32 Vector Pixel-Art Canvas Engine
# Pixel levels: 0 = empty, 1 = dim backing (~22%), 2 = mid dither/bevel (~52%), 3 = full ink (100%)
# ===========================================================================

class PixelCanvas:
    def __init__(self, size: int = 32):
        self.size = size
        self.grid = [[0] * size for _ in range(size)]

    def clone(self) -> PixelCanvas:
        c = PixelCanvas(self.size)
        c.grid = [row[:] for row in self.grid]
        return c

    def set(self, x: int, y: int, val: int = 3):
        if 0 <= x < self.size and 0 <= y < self.size:
            self.grid[y][x] = val

    def get(self, x: int, y: int) -> int:
        if 0 <= x < self.size and 0 <= y < self.size:
            return self.grid[y][x]
        return 0

    def hline(self, x0: int, x1: int, y: int, val: int = 3):
        for x in range(min(x0, x1), max(x0, x1) + 1):
            self.set(x, y, val)

    def vline(self, x: int, y0: int, y1: int, val: int = 3):
        for y in range(min(y0, y1), max(y0, y1) + 1):
            self.set(x, y, val)

    def line(self, x0: int, y0: int, x1: int, y1: int, val: int = 3):
        """Crisp Bresenham integer pixel line."""
        dx = abs(x1 - x0)
        dy = -abs(y1 - y0)
        sx = 1 if x0 < x1 else -1
        sy = 1 if y0 < y1 else -1
        err = dx + dy
        x, y = x0, y0
        while True:
            self.set(x, y, val)
            if x == x1 and y == y1:
                break
            e2 = 2 * err
            if e2 >= dy:
                err += dy
                x += sx
            if e2 <= dx:
                err += dx
                y += sy

    def thick_line(self, x0: int, y0: int, x1: int, y1: int, val: int = 3):
        """2-pixel crisp diagonal/orthogonal line."""
        self.line(x0, y0, x1, y1, val)
        if abs(x1 - x0) >= abs(y1 - y0):
            self.line(x0, y0 + 1, x1, y1 + 1, val)
        else:
            self.line(x0 + 1, y0, x1 + 1, y1, val)

    def fill_rect(self, x: int, y: int, w: int, h: int, val: int = 3, dither: str | None = None):
        for py in range(y, y + h):
            for px in range(x, x + w):
                if dither == "50" and (px + py) % 2 != 0:
                    continue
                if dither == "25" and not (px % 2 == 0 and py % 2 == 0):
                    continue
                if dither == "diag" and (px + py) % 3 != 0:
                    continue
                self.set(px, py, val)

    def rrect_fill(self, x: int, y: int, w: int, h: int, r: int = 2, val: int = 1, dither: str | None = None):
        """Rounded pixel rectangle fill with refined pixel-art corner stepping."""
        x2, y2 = x + w - 1, y + h - 1
        for py in range(y, y + h):
            for px in range(x, x + w):
                dx = max(0, (x + r) - px, px - (x2 - r))
                dy = max(0, (y + r) - py, py - (y2 - r))
                if r == 1 and dx == 1 and dy == 1:
                    continue
                if r == 2 and dx + dy >= 3:
                    continue
                if r == 3 and (dx + dy >= 5 or (dx == 3 and dy == 2) or (dx == 2 and dy == 3)):
                    continue
                if dither == "50" and (px + py) % 2 != 0:
                    continue
                if dither == "25" and not (px % 2 == 0 and py % 2 == 0):
                    continue
                self.set(px, py, val)

    def rrect_stroke(self, x: int, y: int, w: int, h: int, r: int = 2, val: int = 3):
        """Crisp 1-pixel rounded pixel-art outline (zero double-thick corners)."""
        x2, y2 = x + w - 1, y + h - 1
        self.hline(x + r, x2 - r, y, val)
        self.hline(x + r, x2 - r, y2, val)
        self.vline(x, y + r, y2 - r, val)
        self.vline(x2, y + r, y2 - r, val)
        if r == 1:
            pass
        elif r == 2:
            for cx, cy in [(x + 1, y + 1), (x2 - 1, y + 1), (x + 1, y2 - 1), (x2 - 1, y2 - 1)]:
                self.set(cx, cy, val)
        elif r == 3:
            pts = [
                (x + 2, y + 1), (x + 1, y + 1), (x + 1, y + 2),
                (x2 - 2, y + 1), (x2 - 1, y + 1), (x2 - 1, y + 2),
                (x + 2, y2 - 1), (x + 1, y2 - 1), (x + 1, y2 - 2),
                (x2 - 2, y2 - 1), (x2 - 1, y2 - 1), (x2 - 1, y2 - 2),
            ]
            for cx, cy in pts:
                self.set(cx, cy, val)

    def circle_mask(self, cx: float, cy: float, r: float):
        pts = set()
        for y in range(self.size):
            for x in range(self.size):
                if math.hypot((x + 0.5) - cx, (y + 0.5) - cy) <= r:
                    pts.add((x, y))
        return pts

    def circle_fill(self, cx: float, cy: float, r: float, val: int = 1, dither: str | None = None):
        for x, y in self.circle_mask(cx, cy, r):
            if dither == "50" and (x + y) % 2 != 0:
                continue
            if dither == "25" and not (x % 2 == 0 and y % 2 == 0):
                continue
            self.set(x, y, val)

    def circle_stroke(self, cx: float, cy: float, r: float, val: int = 3, thickness: float = 1.0):
        outer = self.circle_mask(cx, cy, r)
        inner = self.circle_mask(cx, cy, max(0.0, r - thickness))
        for x, y in outer - inner:
            self.set(x, y, val)

    def arc_stroke(self, cx: float, cy: float, r: float, start_deg: float, end_deg: float, val: int = 3, thickness: float = 1.15):
        """Pixel arc stroke (angles in degrees, 0 = right, 90 = down)."""
        outer = self.circle_mask(cx, cy, r)
        inner = self.circle_mask(cx, cy, max(0.0, r - thickness))
        s = start_deg % 360
        e = end_deg % 360
        for x, y in outer - inner:
            ang = math.degrees(math.atan2((y + 0.5) - cy, (x + 0.5) - cx)) % 360
            inside = (s <= ang <= e) if s <= e else (ang >= s or ang <= e)
            if inside:
                self.set(x, y, val)

    def poly_fill(self, pts: list[tuple[float, float]], val: int = 1, dither: str | None = None):
        num = len(pts)
        for y in range(self.size):
            py = y + 0.5
            for x in range(self.size):
                px = x + 0.5
                inside = False
                j = num - 1
                for i in range(num):
                    xi, yi = pts[i]
                    xj, yj = pts[j]
                    if ((yi > py) != (yj > py)) and (px < (xj - xi) * (py - yi) / (yj - yi + 1e-9) + xi):
                        inside = not inside
                    j = i
                if inside:
                    if dither == "50" and (x + y) % 2 != 0:
                        continue
                    if dither == "25" and not (x % 2 == 0 and y % 2 == 0):
                        continue
                    self.set(x, y, val)

    def poly_outline(self, pts: list[tuple[float, float]], val: int = 3):
        """Extracts crisp 1-px perimeter of a polygon symmetrically."""
        tmp = PixelCanvas(self.size)
        tmp.poly_fill(pts, val=3)
        tmp.outline_of(3, out_val=2)
        for y in range(self.size):
            for x in range(self.size):
                if tmp.get(x, y) == 2:
                    self.set(x, y, val)

    def outline_of(self, mask_val: int, out_val: int = 3):
        edge = []
        for y in range(self.size):
            for x in range(self.size):
                if self.grid[y][x] >= mask_val:
                    if any(self.get(x + dx, y + dy) < mask_val for dx, dy in [(-1, 0), (1, 0), (0, -1), (0, 1)]):
                        edge.append((x, y))
        for x, y in edge:
            self.set(x, y, out_val)

    def to_paths_by_level(self) -> dict[int, str]:
        runs: dict[int, list[str]] = {1: [], 2: [], 3: []}
        for y in range(self.size):
            x = 0
            while x < self.size:
                v = self.grid[y][x]
                if v in runs:
                    start = x
                    while x < self.size and self.grid[y][x] == v:
                        x += 1
                    w = x - start
                    runs[v].append(f"M{start} {y}h{w}v1h-{w}Z")
                else:
                    x += 1
        return {k: "".join(v) for k, v in runs.items() if v}


def pixel_grid_overlay_32(accent: str) -> str:
    lines = []
    for i in range(1, 32):
        major = i in (3, 16, 29)
        op = 0.34 if major else 0.13
        w = 0.22 if major else 0.12
        lines.append(f'<line x1="{i}" y1="0" x2="{i}" y2="32" stroke="{accent}" stroke-width="{w}" stroke-opacity="{op}"/>')
        lines.append(f'<line x1="0" y1="{i}" x2="32" y2="{i}" stroke="{accent}" stroke-width="{w}" stroke-opacity="{op}"/>')
    lines.append(f'<line x1="3" y1="3" x2="29" y2="29" stroke="{accent}" stroke-width="0.20" stroke-opacity="0.28" stroke-dasharray="0.8 0.7"/>')
    lines.append(f'<line x1="29" y1="3" x2="3" y2="29" stroke="{accent}" stroke-width="0.20" stroke-opacity="0.28" stroke-dasharray="0.8 0.7"/>')
    lines.append(f'<circle cx="16" cy="16" r="13" fill="none" stroke="{accent}" stroke-width="0.26" stroke-opacity="0.48"/>')
    lines.append(f'<rect x="4" y="4" width="24" height="24" fill="none" stroke="{accent}" stroke-width="0.22" stroke-opacity="0.38"/>')
    lines.append(f'<rect x="3" y="6" width="26" height="20" fill="none" stroke="{accent}" stroke-width="0.20" stroke-opacity="0.30" stroke-dasharray="0.9 0.6"/>')
    lines.append(f'<rect x="6" y="3" width="20" height="26" fill="none" stroke="{accent}" stroke-width="0.20" stroke-opacity="0.30" stroke-dasharray="0.9 0.6"/>')
    return "".join(lines)


def emit_severance_svg(
    canvas: PixelCanvas,
    color: str = "#000000",
    framed: bool = False,
    show_grid: bool = False,
    grid_color: str = "#4AA8C8",
    size_px: int = 128,
) -> str:
    levels = canvas.to_paths_by_level()
    opacities = {1: 0.22, 2: 0.52, 3: 1.0}
    parts = []
    for lvl in (1, 2, 3):
        if lvl in levels:
            op = opacities[lvl]
            attr = f' fill-opacity="{n(op)}"' if op < 1.0 else ""
            parts.append(f'<path d="{levels[lvl]}" fill="{color}"{attr} shape-rendering="crispEdges"/>')
    body = "".join(parts)

    if framed:
        # 44x44 crisp pixel-stepped double-bezel CRT keycap tile holding the 32x32 pixel icon centred at (6, 6)
        f = PixelCanvas(44)
        f.rrect_fill(1, 1, 42, 42, r=3, val=1)
        f.rrect_stroke(1, 1, 42, 42, r=3, val=3)
        f.rrect_stroke(3, 3, 38, 38, r=2, val=2)
        for sx, sy in [(5, 5), (38, 5), (5, 38), (38, 38)]:
            f.set(sx, sy, 3)
        f_levels = f.to_paths_by_level()
        f_parts = []
        for lvl in (1, 2, 3):
            if lvl in f_levels:
                op = {1: 0.10, 2: 0.36, 3: 0.85}[lvl]
                f_parts.append(f'<path d="{f_levels[lvl]}" fill="{color}" fill-opacity="{n(op)}" shape-rendering="crispEdges"/>')
        frame_px = size_px if size_px % 44 == 0 else ((size_px // 44) + 1) * 44
        return (
            f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 44 44" width="{frame_px}" height="{frame_px}">'
            f'{"".join(f_parts)}<g transform="translate(6 6)">{body}</g></svg>\n'
        )

    grid = pixel_grid_overlay_32(grid_color) if show_grid else ""
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" width="{size_px}" height="{size_px}">'
        f'{grid}{body}</svg>\n'
    )


# ===========================================================================
# ONE SILO: Precision 24x24 Chamfered Architectural Phosphor + Pixel Dither
# ===========================================================================

def poly(pts, close: bool = True) -> str:
    out = [f"M{n(pts[0][0])} {n(pts[0][1])}"]
    for x, y in pts[1:]:
        out.append(f"L{n(x)} {n(y)}")
    if close:
        out.append("Z")
    return "".join(out)


def rect(x: float, y: float, w: float, h: float) -> str:
    return f"M{n(x)} {n(y)}h{n(w)}v{n(h)}h-{n(w)}Z"


def chamfer_rect(x: float, y: float, w: float, h: float, c: float) -> str:
    return poly([
        (x + c, y), (x + w - c, y),
        (x + w, y + c), (x + w, y + h - c),
        (x + w - c, y + h), (x + c, y + h),
        (x, y + h - c), (x, y + c),
    ])


def octagon(cx: float, cy: float, r: float) -> str:
    k = r * 0.41421356
    return poly([
        (cx - k, cy - r), (cx + k, cy - r),
        (cx + r, cy - k), (cx + r, cy + k),
        (cx + k, cy + r), (cx - k, cy + r),
        (cx - r, cy + k), (cx - r, cy - k),
    ])


def hexagon(cx: float, cy: float, r: float) -> str:
    pts = []
    for i in range(6):
        a = math.radians(60 * i - 30)
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return poly(pts)


def line_path(x1: float, y1: float, x2: float, y2: float) -> str:
    return f"M{n(x1)} {n(y1)}L{n(x2)} {n(y2)}"


def _silo_dither_path(step: float = 0.75) -> str:
    cells = int(round(24.0 / step))
    parts = []
    s = n(step)
    for row in range(cells):
        y = n(row * step)
        for col in range(cells):
            if (row + col) % 2 == 0:
                x = n(col * step)
                parts.append(f"M{x} {y}h{s}v{s}h-{s}Z")
    return "".join(parts)


SILO_DITHER_GRID = _silo_dither_path(0.75)


def render_silo_layers(layers, color: str, mask_prefix: str) -> tuple[str, str]:
    defs = []
    body = []
    for idx, item in enumerate(layers):
        kind = item[0]
        if kind == "fill":
            d = item[1]
            op = item[2] if len(item) > 2 else 1.0
            op_attr = f' fill-opacity="{n(op)}"' if op < 1.0 else ""
            body.append(f'<path d="{d}" fill="{color}"{op_attr}/>')
        elif kind == "dither":
            d = item[1]
            op = item[2] if len(item) > 2 else 0.34
            cid = f"{mask_prefix}-c{idx}"
            defs.append(f'<clipPath id="{cid}"><path d="{d}"/></clipPath>')
            body.append(
                f'<path d="{SILO_DITHER_GRID}" fill="{color}" fill-opacity="{n(op)}" '
                f'clip-path="url(#{cid})" shape-rendering="crispEdges"/>'
            )
        elif kind == "stroke":
            d = item[1]
            w = item[2]
            op = item[3] if len(item) > 3 else 1.0
            op_attr = f' stroke-opacity="{n(op)}"' if op < 1.0 else ""
            body.append(
                f'<path d="{d}" fill="none" stroke="{color}" stroke-width="{n(w)}" '
                f'stroke-linecap="square" stroke-linejoin="miter" stroke-miterlimit="6"{op_attr}/>'
            )
        elif kind == "mask_solid":
            mlayers = item[1]
            mid = f"{mask_prefix}-m{idx}"
            parts = []
            for ml in mlayers:
                mk, md = ml[0], ml[1]
                if mk in ("w", "k"):
                    parts.append(f'<path d="{md}" fill="{"#fff" if mk == "w" else "#000"}"/>')
                else:
                    mw = ml[2]
                    parts.append(
                        f'<path d="{md}" fill="none" stroke="{"#fff" if mk == "s" else "#000"}" '
                        f'stroke-width="{n(mw)}" stroke-linecap="square" stroke-linejoin="miter" stroke-miterlimit="6"/>'
                    )
            defs.append(
                f'<mask id="{mid}" maskUnits="userSpaceOnUse" x="0" y="0" width="240" height="240">'
                f'<g transform="scale(10)">{"".join(parts)}</g></mask>'
            )
            body.append(f'<g transform="scale(0.1)"><rect width="240" height="240" fill="{color}" mask="url(#{mid})"/></g>')
    return "".join(defs), "".join(body)


def construction_grid_24(accent: str) -> str:
    lines = []
    for i in range(1, 24):
        major = i in (2, 12, 22)
        op = 0.34 if major else 0.14
        w = 0.18 if major else 0.11
        lines.append(f'<line x1="{i}" y1="0" x2="{i}" y2="24" stroke="{accent}" stroke-width="{w}" stroke-opacity="{op}"/>')
        lines.append(f'<line x1="0" y1="{i}" x2="24" y2="{i}" stroke="{accent}" stroke-width="{w}" stroke-opacity="{op}"/>')
    lines.append(f'<line x1="2" y1="2" x2="22" y2="22" stroke="{accent}" stroke-width="0.18" stroke-opacity="0.30" stroke-dasharray="0.6 0.5"/>')
    lines.append(f'<line x1="22" y1="2" x2="2" y2="22" stroke="{accent}" stroke-width="0.18" stroke-opacity="0.30" stroke-dasharray="0.6 0.5"/>')
    lines.append(f'<circle cx="12" cy="12" r="9.5" fill="none" stroke="{accent}" stroke-width="0.22" stroke-opacity="0.52"/>')
    lines.append(f'<rect x="3" y="3" width="18" height="18" fill="none" stroke="{accent}" stroke-width="0.20" stroke-opacity="0.42"/>')
    lines.append(f'<rect x="2" y="5" width="20" height="14" fill="none" stroke="{accent}" stroke-width="0.18" stroke-opacity="0.34" stroke-dasharray="0.7 0.45"/>')
    lines.append(f'<rect x="5" y="2" width="14" height="20" fill="none" stroke="{accent}" stroke-width="0.18" stroke-opacity="0.34" stroke-dasharray="0.7 0.45"/>')
    return "".join(lines)


def emit_silo_svg(
    layers,
    color: str = "#000000",
    mask_prefix: str = "silo",
    framed: bool = False,
    show_grid: bool = False,
    grid_color: str = "#2DA284",
    size_px: int = 128,
) -> str:
    defs, body = render_silo_layers(layers, color, mask_prefix)
    frame_back = ""
    inner_transform = ""
    if framed:
        b_len = 4.2
        brackets = (
            poly([(0.7, 0.7 + b_len), (0.7, 0.7), (0.7 + b_len, 0.7)], False)
            + poly([(23.3 - b_len, 0.7), (23.3, 0.7), (23.3, 0.7 + b_len)], False)
            + poly([(0.7, 23.3 - b_len), (0.7, 23.3), (0.7 + b_len, 23.3)], False)
            + poly([(23.3 - b_len, 23.3), (23.3, 23.3), (23.3, 23.3 - b_len)], False)
        )
        frame_back = (
            f'<path d="{chamfer_rect(2.1, 2.1, 19.8, 19.8, 1.4)}" fill="{color}" fill-opacity="0.09" '
            f'stroke="{color}" stroke-width="0.65" stroke-opacity="0.45"/>'
            f'<path d="{brackets}" fill="none" stroke="{color}" stroke-width="1.15" stroke-linecap="square" stroke-linejoin="miter"/>'
        )
        inner_transform = ' transform="translate(3.84 3.84) scale(0.68)"'
    grid_layer = construction_grid_24(grid_color) if show_grid else ""
    wrapped = f"<g{inner_transform}>{body}</g>" if inner_transform else body
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 240 240" width="{size_px}" height="{size_px}">'
        f'<defs>{defs}</defs><g transform="scale(10)">{grid_layer}{frame_back}{wrapped}</g></svg>\n'
    )
