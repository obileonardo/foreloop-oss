#!/usr/bin/env python3
"""Brand-grade icon pilot generator for Foreloop (D-054).

- **Severance:** High-craft 32x32 pixel-art art style (Ben Vessey `ic-sev-one-bit-office-icons` +
  `ic-sev-dense-pixel-objects` + `ic-sev-retro-device-line-icons`). Authored on a strict 32x32
  optical pixel grid (live area 3..28 = 26x26) with mathematically balanced pixel arcs, 1-pixel
  interior bezels, diagonal specular glass glints, hardware vents, and authentic 50%/25% Bayer
  dithering in Duotone/Solid. Rendered as pure vector squares at 256px Retina (zero blur).
- **One Silo:** Precision 24x24 chamfered architectural phosphor (`ic-silo-cyan-bracket-tiles` +
  `ic-silo-badge-emblems`) with exact 2u 45-degree chamfers, octagonal/hexagonal forms, crisp
  subtle dithered Duotone fields, and detached 4-corner Citadel bracket tiles.

Outputs:
    pilot/build/icons-pilot/{severance,silo}/{line,solid,duotone,framed,grid}/<name>.svg
"""

from __future__ import annotations

import math
import os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.abspath(os.path.join(HERE, "..", "build", "icons-pilot"))

PILOT_NAMES = [
    "terminal",
    "folder",
    "bot",
    "shield-check",
    "search",
    "git-branch",
    "columns-2",
    "triangle-alert",
]


def n(v: float) -> str:
    s = ("%.2f" % v).rstrip("0").rstrip(".")
    return "0" if s in ("", "-0") else s


# ===========================================================================
# HIGH-CRAFT 32x32 PIXEL-ART CANVAS ENGINE (Severance)
# Pixel values: 0 = empty, 1 = dim fill (duotone ~24%), 2 = mid dither (~52%), 3 = full ink (100%)
# Every pixel is emitted as crisp vector rectangles merged horizontally per row.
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
                # Corner cut distance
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
        """Crisp 1-pixel rounded pixel-art outline (refined Ben Vessey corner stepping, zero double-thick corners)."""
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
        """Returns set of (x, y) inside a mathematically symmetric pixel circle."""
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
        """Symmetric 1-px (or 2-px) pixel circle outline with zero stray orphan pixels."""
        outer = self.circle_mask(cx, cy, r)
        inner = self.circle_mask(cx, cy, max(0.0, r - thickness))
        ring = outer - inner
        for x, y in ring:
            self.set(x, y, val)

    def poly_fill(self, pts: list[tuple[float, float]], val: int = 1, dither: str | None = None):
        """Scanline polygon fill on pixel centres (x+0.5, y+0.5)."""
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
                    self.set(x, y, val)

    def outline_of(self, mask_val: int, out_val: int = 3):
        """Extracts crisp 4-connected 1-px perimeter of pixels with value >= mask_val."""
        edge = []
        for y in range(self.size):
            for x in range(self.size):
                if self.grid[y][x] >= mask_val:
                    if any(self.get(x + dx, y + dy) < mask_val for dx, dy in [(-1, 0), (1, 0), (0, -1), (0, 1)]):
                        edge.append((x, y))
        for x, y in edge:
            self.set(x, y, out_val)

    def to_paths_by_level(self) -> dict[int, str]:
        """Merges contiguous horizontal runs per tone level into clean vector SVG path strings."""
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
    """Visible 32x32 optical pixel construction grid (safe margin 3..29, circle r=13, square 24x24, horiz 26x20, vert 20x26)."""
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


def emit_severance_svg(canvas: PixelCanvas, color: str, framed: bool = False, show_grid: bool = False, grid_color: str = "#4AA8C8") -> str:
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
        # 4 crisp corner mounting screws
        for sx, sy in [(5, 5), (38, 5), (5, 38), (38, 38)]:
            f.set(sx, sy, 3)
        f_levels = f.to_paths_by_level()
        f_parts = []
        for lvl in (1, 2, 3):
            if lvl in f_levels:
                op = {1: 0.10, 2: 0.36, 3: 0.85}[lvl]
                f_parts.append(f'<path d="{f_levels[lvl]}" fill="{color}" fill-opacity="{n(op)}" shape-rendering="crispEdges"/>')
        return (
            f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 44 44" width="256" height="256">'
            f'{"".join(f_parts)}<g transform="translate(6 6)">{body}</g></svg>\n'
        )

    grid = pixel_grid_overlay_32(grid_color) if show_grid else ""
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" width="256" height="256">'
        f'{grid}{body}</svg>\n'
    )


def build_severance_32_pilot():
    """Authors all 8 pilot icons in high-craft 32x32 pixel art across Line, Solid, and Duotone."""
    icons = {}

    # 1. TERMINAL: Lumon MDR CRT monitor with recessed screen, >_ prompt, glass reflection glint, vents, knob & plinth
    def make_terminal(mode: str) -> PixelCanvas:
        c = PixelCanvas(32)
        if mode == "duotone":
            c.rrect_fill(3, 5, 26, 18, r=2, val=1)
            c.rrect_fill(6, 8, 15, 12, r=1, val=2, dither="25")
            c.fill_rect(9, 24, 14, 3, val=1)
        elif mode == "solid":
            c.rrect_fill(3, 5, 26, 18, r=2, val=3)
            c.rrect_fill(6, 8, 15, 12, r=1, val=0)
            c.fill_rect(8, 24, 16, 3, val=3)
            c.hline(10, 21, 23, 3)
            # Knocked-out vents & knob on right cheek
            for vy in (9, 11, 13):
                c.hline(23, 26, vy, 0)
            c.fill_rect(24, 16, 2, 2, 0)
            # Prompt inside dark glass
            c.line(8, 11, 11, 14, 3)
            c.line(8, 17, 11, 14, 3)
            c.hline(13, 17, 17, 3)
            # Crisp 1-px glass reflection glint
            c.line(16, 9, 18, 11, 2)
            c.set(18, 9, 2)
            return c

        # Outer CRT housing + screen bezel + stand
        c.rrect_stroke(3, 5, 26, 18, r=2, val=3)
        c.rrect_stroke(6, 8, 15, 12, r=1, val=3 if mode == "line" else 3)
        # Neck + grounded plinth
        c.hline(11, 20, 23, 3)
        c.vline(11, 23, 25, 3)
        c.vline(20, 23, 25, 3)
        c.hline(8, 23, 25, 3)
        c.hline(7, 24, 26, 3)
        c.hline(7, 24, 27, 3)
        # Vents & power dial on right bezel
        for vy in (9, 11, 13):
            c.hline(23, 26, vy, 3)
        c.fill_rect(24, 16, 2, 2, 3)
        # >_ prompt inside CRT
        c.line(8, 11, 11, 14, 3)
        c.line(8, 17, 11, 14, 3)
        c.hline(13, 17, 17, 3)
        # Subtle specular diagonal reflection streak
        c.line(16, 10, 18, 12, 2)
        c.set(18, 10, 2)
        return c

    # 2. FOLDER: MDR tabbed file-cabinet dossier with binder clips, ruled index card & dithered back tab
    def make_folder(mode: str) -> PixelCanvas:
        c = PixelCanvas(32)
        if mode == "solid":
            # Back tab + body
            c.rrect_fill(3, 6, 11, 5, r=1, val=3)
            c.rrect_fill(3, 9, 26, 17, r=2, val=3)
            # Knocked-out crisp crease + index card detail
            c.hline(4, 27, 11, 0)
            c.fill_rect(5, 7, 5, 1, 0)
            # Inner label lines + small dossier stamp
            c.hline(7, 19, 15, 0)
            c.hline(7, 15, 18, 0)
            c.hline(7, 12, 21, 0)
            c.fill_rect(22, 19, 3, 3, 0)
            return c

        if mode == "duotone":
            c.rrect_fill(3, 6, 11, 5, r=1, val=2, dither="50")
            c.rrect_fill(3, 9, 26, 17, r=2, val=1)
            c.fill_rect(6, 13, 20, 10, val=2, dither="25")

        # Tab top contour
        c.hline(4, 12, 6, 3)
        c.vline(3, 7, 24, 3)
        c.line(12, 6, 15, 9, 3)
        c.hline(15, 27, 9, 3)
        c.set(28, 10, 3)
        c.vline(28, 10, 24, 3)
        c.hline(5, 26, 25, 3)
        c.set(4, 24, 3)
        c.set(27, 24, 3)
        # Inner card separator + twin MDR binder clips
        c.hline(4, 27, 11, 3)
        c.fill_rect(9, 10, 2, 3, 3)
        c.fill_rect(21, 10, 2, 3, 3)
        # Tab badge + ruled lines
        c.hline(6, 10, 8, 3)
        c.hline(7, 22, 16, 3)
        c.hline(7, 17, 19, 3)
        c.hline(7, 13, 22, 2)
        return c

    # 3. BOT: Retro boxy computer-face desktop unit with o_o pixel eyes, antenna, floppy slot & feet
    def make_bot(mode: str) -> PixelCanvas:
        c = PixelCanvas(32)
        if mode == "solid":
            c.rrect_fill(5, 7, 22, 17, r=2, val=3)
            c.fill_rect(15, 4, 2, 3, 3)
            c.fill_rect(14, 2, 4, 2, 3)
            c.fill_rect(3, 12, 2, 6, 3)
            c.fill_rect(27, 12, 2, 6, 3)
            c.fill_rect(7, 24, 4, 3, 3)
            c.fill_rect(21, 24, 4, 3, 3)
            # Knocked-out CRT visor
            c.rrect_fill(8, 10, 16, 9, r=1, val=0)
            # o_o face inside visor
            c.rrect_stroke(10, 12, 4, 4, r=1, val=3)
            c.rrect_stroke(18, 12, 4, 4, r=1, val=3)
            c.hline(14, 17, 16, 3)
            # Floppy slot & LED knocked out
            c.hline(17, 23, 21, 0)
            c.fill_rect(8, 21, 2, 1, 0)
            return c

        if mode == "duotone":
            c.rrect_fill(5, 7, 22, 17, r=2, val=1)
            c.rrect_fill(8, 10, 16, 9, r=1, val=2, dither="25")
            c.fill_rect(3, 12, 2, 6, val=2)
            c.fill_rect(27, 12, 2, 6, val=2)
            c.fill_rect(7, 24, 4, 3, val=2)
            c.fill_rect(21, 24, 4, 3, val=2)

        c.rrect_stroke(5, 7, 22, 17, r=2, val=3)
        c.rrect_stroke(8, 10, 16, 9, r=1, val=3)
        # Antenna
        c.vline(15, 4, 7, 3)
        c.vline(16, 4, 7, 3)
        c.fill_rect(14, 2, 4, 2, 3)
        # Side ear lugs
        c.rrect_stroke(3, 12, 3, 6, r=0, val=3)
        c.rrect_stroke(26, 12, 3, 6, r=0, val=3)
        # o_o pixel eyes + cursor mouth
        c.rrect_stroke(10, 12, 4, 4, r=1, val=3)
        c.rrect_stroke(18, 12, 4, 4, r=1, val=3)
        c.hline(14, 17, 16, 3)
        # Bottom chin detail: LED + floppy slot
        c.fill_rect(8, 21, 2, 1, 3)
        c.hline(17, 23, 21, 3)
        # Feet
        c.rrect_stroke(7, 24, 4, 3, r=0, val=3)
        c.rrect_stroke(21, 24, 4, 3, r=0, val=3)
        return c

    # 4. SHIELD-CHECK: Pixel-stepped departmental security crest with inner contour & bold pixel check
    def make_shield(mode: str) -> PixelCanvas:
        c = PixelCanvas(32)
        crest = [(16, 3), (27, 7), (27, 16), (25, 21), (21, 26), (16, 29), (11, 26), (7, 21), (5, 16), (5, 7)]
        inner = [(16, 6), (24, 9), (24, 16), (22, 20), (19, 24), (16, 26), (13, 24), (10, 20), (8, 16), (8, 9)]
        if mode == "solid":
            c.poly_fill(crest, val=3)
            # Crisp 2-px knocked-out check
            c.thick_line(11, 15, 14, 18, 0)
            c.thick_line(14, 18, 21, 11, 0)
            return c

        if mode == "duotone":
            c.poly_fill(crest, val=1)
            c.poly_fill(inner, val=2, dither="50")
            # Keep centre clear around check
            c.fill_rect(10, 11, 12, 10, val=1)

        # Crisp 1-px outer outline extracted symmetrically from polygon
        tmp = PixelCanvas(32)
        tmp.poly_fill(crest, val=3)
        tmp.outline_of(3, out_val=2)
        for y in range(32):
            for x in range(32):
                if tmp.get(x, y) == 2:
                    c.set(x, y, 3)

        # Subtle inner crest bevel
        if mode == "line":
            tmp2 = PixelCanvas(32)
            tmp2.poly_fill(inner, val=3)
            tmp2.outline_of(3, out_val=2)
            for y in range(32):
                for x in range(32):
                    if tmp2.get(x, y) == 2:
                        c.set(x, y, 2)

        # Crisp 2-px check mark
        c.thick_line(11, 15, 14, 18, 3)
        c.thick_line(14, 18, 21, 11, 3)
        return c

    # 5. SEARCH: High-craft 32x32 optical loupe with symmetric pixel ring, reflection arc, collar & stepped handle
    def make_search(mode: str) -> PixelCanvas:
        c = PixelCanvas(32)
        if mode == "solid":
            c.circle_fill(13.5, 13.5, 9.8, val=3)
            c.circle_fill(13.5, 13.5, 6.2, val=0)
            # Reflection pixel glint inside lens
            c.hline(10, 12, 9, 2)
            c.set(9, 10, 2)
            # Bold stepped handle
            for offset in (-1, 0, 1):
                c.line(20 + offset, 20, 28 + offset, 28, 3)
            c.line(20, 21, 27, 28, 3)
            return c

        if mode == "duotone":
            c.circle_fill(13.5, 13.5, 9.6, val=1)
            c.circle_fill(13.5, 13.5, 6.8, val=2, dither="25")

        c.circle_stroke(13.5, 13.5, 9.8, val=3, thickness=1.15)
        c.circle_stroke(13.5, 13.5, 7.4, val=2, thickness=1.0)
        # Specular glass reflection arc
        c.hline(10, 12, 9, 3)
        c.set(9, 10, 3)
        c.set(9, 11, 3)
        # Knurled collar + stepped handle
        c.line(20, 20, 28, 28, 3)
        c.line(21, 20, 28, 27, 3)
        c.line(20, 21, 27, 28, 3)
        c.line(20, 23, 23, 20, 2)
        return c

    # 6. GIT-BRANCH: Crisp 32x32 stepped pixel bus-circuit fork with ringed nodes & pixel dots
    def make_branch(mode: str) -> PixelCanvas:
        c = PixelCanvas(32)
        nodes = [(9.0, 7.0), (9.0, 25.0), (23.0, 11.0)]
        if mode == "solid":
            # 2-px trunk and stepped fork
            c.vline(8, 10, 22, 3)
            c.vline(9, 10, 22, 3)
            c.vline(22, 14, 19, 3)
            c.vline(23, 14, 19, 3)
            c.line(22, 19, 20, 21, 3)
            c.line(23, 19, 20, 22, 3)
            c.hline(10, 20, 21, 3)
            c.hline(10, 20, 22, 3)
            for nx, ny in nodes:
                c.circle_fill(nx, ny, 3.8, val=3)
                c.circle_fill(nx, ny, 1.5, val=0)
            return c

        if mode == "duotone":
            for nx, ny in nodes:
                c.circle_fill(nx, ny, 3.6, val=2, dither="50")

        # Crisp 2-px bus lines
        c.vline(8, 10, 21, 3)
        c.vline(9, 10, 21, 3)
        c.vline(22, 14, 19, 3)
        c.vline(23, 14, 19, 3)
        c.line(22, 19, 20, 21, 3)
        c.line(23, 19, 20, 22, 3)
        c.hline(10, 20, 21, 3)
        c.hline(10, 20, 22, 3)
        for nx, ny in nodes:
            c.circle_fill(nx, ny, 3.0, val=1 if mode == "duotone" else 0)
            c.circle_stroke(nx, ny, 3.8, val=3, thickness=1.15)
            c.fill_rect(int(nx) - 1, int(ny) - 1, 2, 2, 3)
        return c

    # 7. COLUMNS-2 (Split View): Dual-pane MDR terminal window with top title bar, dithered active pane & divider
    def make_columns(mode: str) -> PixelCanvas:
        c = PixelCanvas(32)
        if mode == "solid":
            c.rrect_fill(3, 5, 26, 22, r=2, val=3)
            # Header dots knocked out
            c.fill_rect(6, 7, 2, 2, 0)
            c.fill_rect(9, 7, 2, 2, 0)
            # Two knocked-out terminal panes
            c.fill_rect(5, 11, 10, 14, 0)
            c.fill_rect(17, 11, 10, 14, 0)
            # Active left pane lines + right pane glint
            c.hline(7, 12, 14, 3)
            c.hline(7, 11, 17, 3)
            c.hline(7, 13, 20, 3)
            c.line(22, 13, 24, 15, 2)
            return c

        if mode == "duotone":
            c.rrect_fill(3, 5, 26, 22, r=2, val=1)
            c.fill_rect(4, 6, 24, 4, val=2, dither="50")
            c.fill_rect(5, 11, 10, 14, val=2, dither="25")

        c.rrect_stroke(3, 5, 26, 22, r=2, val=3)
        c.hline(4, 27, 10, 3)
        c.vline(15, 10, 26, 3)
        c.vline(16, 10, 26, 3)
        # Header indicator dots
        c.fill_rect(6, 7, 2, 2, 3)
        c.fill_rect(9, 7, 2, 2, 3)
        # Left pane code lines
        c.hline(6, 12, 14, 3)
        c.hline(6, 11, 17, 3)
        c.hline(6, 13, 20, 3)
        # Right pane glass streak + cursor block
        c.line(22, 13, 24, 15, 2)
        c.fill_rect(19, 18, 2, 3, 2)
        return c

    # 8. TRIANGLE-ALERT: Precision 32x32 stepped pixel warning triangle with double inner rim & bold exclamation
    def make_alert(mode: str) -> PixelCanvas:
        c = PixelCanvas(32)
        tri = [(15.5, 4.0), (16.5, 4.0), (28.5, 26.5), (27.5, 27.5), (4.5, 27.5), (3.5, 26.5)]
        tri_in = [(16.0, 8.2), (24.8, 24.8), (7.2, 24.8)]
        if mode == "solid":
            c.poly_fill(tri, val=3)
            c.fill_rect(15, 12, 2, 8, 0)
            c.fill_rect(15, 22, 2, 2, 0)
            return c

        if mode == "duotone":
            c.poly_fill(tri, val=1)
            c.poly_fill(tri_in, val=2, dither="50")
            c.fill_rect(13, 11, 6, 14, val=1)

        tmp = PixelCanvas(32)
        tmp.poly_fill(tri, val=3)
        tmp.outline_of(3, out_val=2)
        for y in range(32):
            for x in range(32):
                if tmp.get(x, y) == 2:
                    c.set(x, y, 3)
        if mode == "line":
            tmp2 = PixelCanvas(32)
            tmp2.poly_fill(tri_in, val=3)
            tmp2.outline_of(3, out_val=2)
            for y in range(32):
                for x in range(32):
                    if tmp2.get(x, y) == 2:
                        c.set(x, y, 2)
        c.fill_rect(15, 12, 2, 8, 3)
        c.fill_rect(15, 22, 2, 2, 3)
        return c

    builders = {
        "terminal": make_terminal,
        "folder": make_folder,
        "bot": make_bot,
        "shield-check": make_shield,
        "search": make_search,
        "git-branch": make_branch,
        "columns-2": make_columns,
        "triangle-alert": make_alert,
    }
    for name, fn in builders.items():
        icons[name] = {
            "line": fn("line"),
            "solid": fn("solid"),
            "duotone": fn("duotone"),
        }
    return icons


# ===========================================================================
# ONE SILO: Precision 24x24 chamfered architectural phosphor + subtle pixel
# dither fields (`ic-silo-cyan-bracket-tiles` + `ic-silo-badge-emblems`).
# ===========================================================================

def poly(pts, close=True) -> str:
    out = [f"M{n(pts[0][0])} {n(pts[0][1])}"]
    for x, y in pts[1:]:
        out.append(f"L{n(x)} {n(y)}")
    if close:
        out.append("Z")
    return "".join(out)


def rect(x, y, w, h) -> str:
    return f"M{n(x)} {n(y)}h{n(w)}v{n(h)}h-{n(w)}Z"


def chamfer_rect(x, y, w, h, c) -> str:
    return poly([
        (x + c, y), (x + w - c, y),
        (x + w, y + c), (x + w, y + h - c),
        (x + w - c, y + h), (x + c, y + h),
        (x, y + h - c), (x, y + c),
    ])


def octagon(cx, cy, r) -> str:
    k = r * 0.41421356
    return poly([
        (cx - k, cy - r), (cx + k, cy - r),
        (cx + r, cy - k), (cx + r, cy + k),
        (cx + k, cy + r), (cx - k, cy + r),
        (cx - r, cy + k), (cx - r, cy - k),
    ])


def line_path(x1, y1, x2, y2) -> str:
    return f"M{n(x1)} {n(y1)}L{n(x2)} {n(y2)}"


def silo_dither_path(step: float = 0.75) -> str:
    """Explicit 32x32 checkerboard pixel-dither grid over 0..24 (zero <pattern> moire)."""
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


SILO_DITHER_GRID = silo_dither_path(0.75)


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


def emit_silo_svg(layers, color: str, mask_prefix: str, framed: bool = False, show_grid: bool = False, grid_color: str = "#2DA284") -> str:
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
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 240 240" width="256" height="256">'
        f'<defs>{defs}</defs><g transform="scale(10)">{grid_layer}{frame_back}{wrapped}</g></svg>\n'
    )


def build_silo_pilot():
    P, D = 1.45, 0.85
    icons = {}

    # 1. TERMINAL
    outer = chamfer_rect(2.2, 3.6, 19.6, 16.8, 2.2)
    band = rect(4.4, 3.6, 15.2, 2.6)
    inner = chamfer_rect(4.2, 7.6, 13.2, 10.6, 1.2)
    prompt = poly([(6.4, 10.4), (9.2, 12.9), (6.4, 15.4)], False) + line_path(10.8, 15.4, 14.6, 15.4)
    ticks = line_path(19.0, 8.6, 20.4, 8.6) + line_path(19.0, 11.4, 20.4, 11.4) + line_path(19.0, 14.2, 20.4, 14.2)
    icons["terminal"] = {
        "line": [
            ("stroke", outer, P), ("stroke", line_path(2.2, 6.6, 21.8, 6.6), D),
            ("stroke", inner, D, 0.7), ("stroke", prompt, 1.4), ("stroke", ticks, D),
        ],
        "solid": [
            ("mask_solid", [
                ("w", outer), ("k", rect(2.2, 6.2, 19.6, 1.1)), ("k", chamfer_rect(4.2, 8.2, 13.0, 10.0, 1.0)),
                ("s", prompt, 1.45), ("k", rect(18.6, 8.8, 2.0, 1.0)),
                ("k", rect(18.6, 11.6, 2.0, 1.0)), ("k", rect(18.6, 14.4, 2.0, 1.0)),
            ]),
        ],
        "duotone": [
            ("fill", outer, 0.14), ("fill", band, 0.42), ("dither", inner),
            ("stroke", outer, P), ("stroke", line_path(2.2, 6.6, 21.8, 6.6), D),
            ("stroke", prompt, 1.5), ("stroke", ticks, D),
        ],
    }

    # 2. FOLDER
    body = poly([(2.2, 4.4), (9.4, 4.4), (11.4, 6.6), (21.8, 6.6), (21.8, 17.6), (19.6, 19.8), (2.2, 19.8)])
    pocket = poly([(2.2, 9.2), (21.8, 9.2), (21.8, 17.6), (19.6, 19.8), (2.2, 19.8)])
    bars = line_path(5.0, 12.6, 14.4, 12.6) + line_path(5.0, 15.4, 11.0, 15.4)
    node = rect(16.6, 12.0, 2.2, 2.2)
    icons["folder"] = {
        "line": [("stroke", body, P), ("stroke", line_path(2.2, 9.2, 21.8, 9.2), D), ("stroke", bars, D), ("fill", node)],
        "solid": [("mask_solid", [("w", body), ("k", rect(2.2, 8.4, 19.6, 1.3)), ("k", rect(4.8, 12.0, 9.8, 1.35)), ("k", rect(4.8, 15.0, 6.4, 1.35)), ("k", rect(16.4, 12.0, 2.4, 2.4))])],
        "duotone": [("fill", body, 0.14), ("dither", pocket), ("stroke", body, P), ("stroke", line_path(2.2, 9.2, 21.8, 9.2), D), ("stroke", bars, D), ("fill", node)],
    }

    # 3. BOT
    head = chamfer_rect(4.2, 5.8, 15.6, 12.6, 2.2)
    visor = chamfer_rect(6.4, 8.2, 11.2, 5.2, 1.0)
    eyes = rect(8.2, 9.8, 2.4, 2.2) + rect(13.4, 9.8, 2.4, 2.2)
    grille = line_path(8.2, 15.8, 15.8, 15.8)
    ant = line_path(12.0, 5.8, 12.0, 2.8)
    ant_node = rect(10.8, 1.8, 2.4, 1.6)
    lugs = rect(1.8, 9.6, 2.4, 4.4) + rect(19.8, 9.6, 2.4, 4.4)
    base_bar = rect(7.4, 18.4, 9.2, 2.0)
    icons["bot"] = {
        "line": [("stroke", head, P), ("stroke", visor, D), ("fill", eyes), ("stroke", grille, D), ("stroke", ant, P), ("fill", ant_node), ("stroke", lugs, D), ("stroke", base_bar, D)],
        "solid": [("mask_solid", [("w", head), ("w", rect(11.2, 2.8, 1.6, 3.2)), ("w", ant_node), ("w", lugs), ("w", base_bar), ("k", visor), ("w", eyes), ("k", rect(8.0, 15.3, 8.0, 1.2))])],
        "duotone": [("fill", head, 0.14), ("dither", visor), ("fill", lugs, 0.35), ("fill", base_bar, 0.35), ("stroke", head, P), ("stroke", visor, D), ("fill", eyes), ("stroke", grille, D), ("stroke", ant, P), ("fill", ant_node)],
    }

    # 4. SHIELD-CHECK
    sh_out = poly([(12.0, 2.2), (20.4, 5.4), (20.4, 13.2), (12.0, 21.8), (3.6, 13.2), (3.6, 5.4)])
    sh_in = poly([(12.0, 4.6), (18.2, 7.0), (18.2, 12.6), (12.0, 19.0), (5.8, 12.6), (5.8, 7.0)])
    chk = poly([(8.2, 12.0), (10.9, 14.7), (16.0, 9.4)], False)
    ticks = line_path(12.0, 2.2, 12.0, 4.6) + line_path(12.0, 19.0, 12.0, 21.8)
    icons["shield-check"] = {
        "line": [("stroke", sh_out, P), ("stroke", sh_in, D, 0.55), ("stroke", ticks, D, 0.7), ("stroke", chk, 1.65)],
        "solid": [("mask_solid", [("w", sh_out), ("sk", chk, 2.1)])],
        "duotone": [("fill", sh_out, 0.16), ("dither", sh_in), ("stroke", sh_out, P), ("stroke", sh_in, D, 0.6), ("stroke", chk, 1.8)],
    }

    # 5. SEARCH
    oct_out = octagon(10.2, 10.2, 7.2)
    oct_in = octagon(10.2, 10.2, 4.2)
    wedge = poly([(10.2, 10.2), (10.2, 3.4), (15.4, 5.2), (16.8, 8.2)])
    cross = line_path(10.2, 3.2, 10.2, 5.6) + line_path(10.2, 14.8, 10.2, 17.2) + line_path(3.2, 10.2, 5.6, 10.2) + line_path(14.8, 10.2, 17.2, 10.2)
    handle = line_path(15.5, 15.5, 20.8, 20.8)
    icons["search"] = {
        "line": [("stroke", oct_out, P), ("stroke", oct_in, D, 0.6), ("stroke", cross, D, 0.75), ("fill", rect(9.5, 9.5, 1.4, 1.4)), ("stroke", handle, 2.2)],
        "solid": [("mask_solid", [("w", oct_out), ("k", octagon(10.2, 10.2, 4.8)), ("w", rect(9.3, 9.3, 1.8, 1.8)), ("s", handle, 2.6)])],
        "duotone": [("fill", oct_out, 0.14), ("dither", wedge), ("fill", wedge, 0.22), ("stroke", oct_out, P), ("stroke", oct_in, D, 0.6), ("stroke", cross, D, 0.75), ("fill", rect(9.5, 9.5, 1.4, 1.4)), ("stroke", handle, 2.3)],
    }

    # 6. GIT-BRANCH
    n1 = chamfer_rect(3.8, 3.0, 5.0, 5.0, 1.0)
    n2 = chamfer_rect(3.8, 16.0, 5.0, 5.0, 1.0)
    n3 = chamfer_rect(15.2, 6.4, 5.0, 5.0, 1.0)
    trunk = line_path(6.3, 8.0, 6.3, 16.0)
    fork = poly([(17.7, 11.4), (17.7, 14.0), (15.4, 16.3), (8.8, 16.3)], False)
    cores = rect(5.5, 4.7, 1.6, 1.6) + rect(5.5, 17.7, 1.6, 1.6) + rect(16.9, 8.1, 1.6, 1.6)
    icons["git-branch"] = {
        "line": [("stroke", trunk, P), ("stroke", fork, P), ("stroke", n1, P), ("stroke", n2, P), ("stroke", n3, P), ("fill", cores)],
        "solid": [("mask_solid", [("s", trunk, 2.0), ("s", fork, 2.0), ("w", n1), ("w", n2), ("w", n3), ("k", rect(5.4, 4.6, 1.8, 1.8)), ("k", rect(5.4, 17.6, 1.8, 1.8)), ("k", rect(16.8, 8.0, 1.8, 1.8))])],
        "duotone": [("dither", n1), ("dither", n2), ("dither", n3), ("stroke", trunk, P), ("stroke", fork, P), ("stroke", n1, P), ("stroke", n2, P), ("stroke", n3, P), ("fill", cores)],
    }

    # 7. COLUMNS-2
    frame = chamfer_rect(2.2, 3.8, 19.6, 16.4, 2.0)
    left_p = rect(4.0, 7.4, 7.0, 11.0)
    right_p = rect(13.0, 7.4, 7.0, 11.0)
    top_strip = rect(4.0, 3.8, 16.0, 2.2)
    mid_line = line_path(12.0, 6.2, 12.0, 20.2)
    left_bars = line_path(5.4, 10.4, 9.6, 10.4) + line_path(5.4, 13.0, 8.4, 13.0) + line_path(5.4, 15.6, 9.6, 15.6)
    right_cross = line_path(15.2, 12.9, 17.8, 12.9) + line_path(16.5, 11.6, 16.5, 14.2)
    icons["columns-2"] = {
        "line": [("stroke", frame, P), ("stroke", line_path(2.2, 6.4, 21.8, 6.4), D), ("stroke", mid_line, 1.3), ("stroke", left_bars, D), ("stroke", right_cross, D, 0.7)],
        "solid": [("mask_solid", [("w", frame), ("k", rect(3.8, 7.6, 7.4, 10.8)), ("k", rect(12.8, 7.6, 7.4, 10.8)), ("w", rect(5.2, 10.0, 4.6, 1.1)), ("w", rect(5.2, 12.8, 3.4, 1.1))])],
        "duotone": [("fill", frame, 0.14), ("fill", top_strip, 0.36), ("dither", left_p), ("fill", right_p, 0.08), ("stroke", frame, P), ("stroke", line_path(2.2, 6.4, 21.8, 6.4), D), ("stroke", mid_line, 1.3), ("stroke", left_bars, D), ("stroke", right_cross, D, 0.7)],
    }

    # 8. TRIANGLE-ALERT
    tri_out = poly([(10.6, 3.0), (13.4, 3.0), (21.6, 18.2), (20.2, 20.4), (3.8, 20.4), (2.4, 18.2)])
    tri_in = poly([(12.0, 5.8), (18.6, 18.2), (5.4, 18.2)])
    bar = rect(11.1, 9.2, 1.8, 5.0)
    dot = rect(11.0, 15.7, 2.0, 2.0)
    icons["triangle-alert"] = {
        "line": [("stroke", tri_out, P), ("stroke", tri_in, D, 0.5), ("fill", bar), ("fill", dot)],
        "solid": [("mask_solid", [("w", tri_out), ("k", rect(11.0, 8.8, 2.0, 5.4)), ("k", rect(10.9, 15.6, 2.2, 2.2))])],
        "duotone": [("fill", tri_out, 0.16), ("dither", tri_in), ("stroke", tri_out, P), ("stroke", tri_in, D, 0.5), ("fill", bar), ("fill", dot)],
    }
    return icons


def main():
    sev_icons = build_severance_32_pilot()
    silo_icons = build_silo_pilot()
    total = 0

    for variant in ("line", "solid", "duotone", "framed", "grid"):
        os.makedirs(os.path.join(OUT, "severance", variant), exist_ok=True)
        os.makedirs(os.path.join(OUT, "silo", variant), exist_ok=True)

    for name in PILOT_NAMES:
        sev = sev_icons[name]
        for variant in ("line", "solid", "duotone"):
            with open(os.path.join(OUT, "severance", variant, f"{name}.svg"), "w", encoding="utf-8") as fh:
                fh.write(emit_severance_svg(sev[variant], "#A8E8F2"))
            total += 1
        with open(os.path.join(OUT, "severance", "framed", f"{name}.svg"), "w", encoding="utf-8") as fh:
            fh.write(emit_severance_svg(sev["duotone"], "#A8E8F2", framed=True))
        with open(os.path.join(OUT, "severance", "grid", f"{name}.svg"), "w", encoding="utf-8") as fh:
            fh.write(emit_severance_svg(sev["line"], "#A8E8F2", show_grid=True, grid_color="#4AA8C8"))
        total += 2

        silo = silo_icons[name]
        for variant in ("line", "solid", "duotone"):
            with open(os.path.join(OUT, "silo", variant, f"{name}.svg"), "w", encoding="utf-8") as fh:
                fh.write(emit_silo_svg(silo[variant], "#A7F4DF", f"silo-{variant}-{name}"))
            total += 1
        with open(os.path.join(OUT, "silo", "framed", f"{name}.svg"), "w", encoding="utf-8") as fh:
            fh.write(emit_silo_svg(silo["duotone"], "#A7F4DF", f"silo-framed-{name}", framed=True))
        with open(os.path.join(OUT, "silo", "grid", f"{name}.svg"), "w", encoding="utf-8") as fh:
            fh.write(emit_silo_svg(silo["line"], "#A7F4DF", f"silo-grid-{name}", show_grid=True, grid_color="#2DA284"))
        total += 2

    print(f"Generated {total} pilot SVGs (Severance 32x32 pixel-art + One Silo 24x24 chamfered dither) in {OUT}")


if __name__ == "__main__":
    main()
