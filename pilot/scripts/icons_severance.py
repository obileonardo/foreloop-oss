#!/usr/bin/env python3
"""Foreloop icons authored in Severance high-craft 32x32 pixel art (D-054).

Every icon supports three core modes (`line`, `solid`, `duotone`) plus automatic 44x44
CRT keycap framing (`framed`) and 32x32 optical construction grids (`grid`).
"""

from __future__ import annotations

import math
from icon_engine import ALL_ICONS, PixelCanvas


# ---------------------------------------------------------------------------
# GROUP 01: WORKSPACE & TERMINALS (8)
# ---------------------------------------------------------------------------

def sev_terminal(mode: str) -> PixelCanvas:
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
        for vy in (9, 11, 13):
            c.hline(23, 26, vy, 0)
        c.fill_rect(24, 16, 2, 2, 0)
        c.line(8, 11, 11, 14, 3)
        c.line(8, 17, 11, 14, 3)
        c.hline(13, 17, 17, 3)
        c.line(16, 9, 18, 11, 2)
        c.set(18, 9, 2)
        return c

    c.rrect_stroke(3, 5, 26, 18, r=2, val=3)
    c.rrect_stroke(6, 8, 15, 12, r=1, val=3)
    c.hline(11, 20, 23, 3)
    c.vline(11, 23, 25, 3)
    c.vline(20, 23, 25, 3)
    c.hline(8, 23, 25, 3)
    c.hline(7, 24, 26, 3)
    c.hline(7, 24, 27, 3)
    for vy in (9, 11, 13):
        c.hline(23, 26, vy, 3)
    c.fill_rect(24, 16, 2, 2, 3)
    c.line(8, 11, 11, 14, 3)
    c.line(8, 17, 11, 14, 3)
    c.hline(13, 17, 17, 3)
    c.line(16, 10, 18, 12, 2)
    c.set(18, 10, 2)
    return c


def sev_bot(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    if mode == "solid":
        c.rrect_fill(5, 7, 22, 17, r=2, val=3)
        c.fill_rect(15, 4, 2, 3, 3)
        c.fill_rect(14, 2, 4, 2, 3)
        c.fill_rect(3, 12, 2, 6, 3)
        c.fill_rect(27, 12, 2, 6, 3)
        c.fill_rect(7, 24, 4, 3, 3)
        c.fill_rect(21, 24, 4, 3, 3)
        c.rrect_fill(8, 10, 16, 9, r=1, val=0)
        c.rrect_stroke(10, 12, 4, 4, r=1, val=3)
        c.rrect_stroke(18, 12, 4, 4, r=1, val=3)
        c.hline(14, 17, 16, 3)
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
    c.vline(15, 4, 7, 3)
    c.vline(16, 4, 7, 3)
    c.fill_rect(14, 2, 4, 2, 3)
    c.rrect_stroke(3, 12, 3, 6, r=0, val=3)
    c.rrect_stroke(26, 12, 3, 6, r=0, val=3)
    c.rrect_stroke(10, 12, 4, 4, r=1, val=3)
    c.rrect_stroke(18, 12, 4, 4, r=1, val=3)
    c.hline(14, 17, 16, 3)
    c.fill_rect(8, 21, 2, 1, 3)
    c.hline(17, 23, 21, 3)
    c.rrect_stroke(7, 24, 4, 3, r=0, val=3)
    c.rrect_stroke(21, 24, 4, 3, r=0, val=3)
    return c


def sev_folder(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    if mode == "solid":
        c.rrect_fill(3, 6, 11, 5, r=1, val=3)
        c.rrect_fill(3, 9, 26, 17, r=2, val=3)
        c.hline(4, 27, 11, 0)
        c.fill_rect(5, 7, 5, 1, 0)
        c.hline(7, 19, 15, 0)
        c.hline(7, 15, 18, 0)
        c.hline(7, 12, 21, 0)
        c.fill_rect(22, 19, 3, 3, 0)
        return c

    if mode == "duotone":
        c.rrect_fill(3, 6, 11, 5, r=1, val=2, dither="50")
        c.rrect_fill(3, 9, 26, 17, r=2, val=1)
        c.fill_rect(6, 13, 20, 10, val=2, dither="25")

    c.hline(4, 12, 6, 3)
    c.vline(3, 7, 24, 3)
    c.line(12, 6, 15, 9, 3)
    c.hline(15, 27, 9, 3)
    c.set(28, 10, 3)
    c.vline(28, 10, 24, 3)
    c.hline(5, 26, 25, 3)
    c.set(4, 24, 3)
    c.set(27, 24, 3)
    c.hline(4, 27, 11, 3)
    c.fill_rect(9, 10, 2, 3, 3)
    c.fill_rect(21, 10, 2, 3, 3)
    c.hline(6, 10, 8, 3)
    c.hline(7, 22, 16, 3)
    c.hline(7, 17, 19, 3)
    c.hline(7, 13, 22, 2)
    return c


def sev_folder_git(mode: str) -> PixelCanvas:
    """MDR dossier folder stamped with a 3-node pixel branch emblem."""
    c = PixelCanvas(32)
    if mode == "solid":
        c.rrect_fill(3, 6, 11, 5, r=1, val=3)
        c.rrect_fill(3, 9, 26, 17, r=2, val=3)
        c.hline(4, 27, 11, 0)
        c.fill_rect(5, 7, 5, 1, 0)
        # Knocked-out git fork inside dossier
        c.fill_rect(10, 14, 3, 3, 0)
        c.fill_rect(10, 21, 3, 3, 0)
        c.fill_rect(19, 15, 3, 3, 0)
        c.vline(11, 16, 21, 0)
        c.vline(20, 17, 20, 0)
        c.line(20, 20, 18, 22, 0)
        c.hline(13, 18, 22, 0)
        return c

    if mode == "duotone":
        c.rrect_fill(3, 6, 11, 5, r=1, val=2, dither="50")
        c.rrect_fill(3, 9, 26, 17, r=2, val=1)
        c.fill_rect(6, 13, 20, 10, val=2, dither="25")

    c.hline(4, 12, 6, 3)
    c.vline(3, 7, 24, 3)
    c.line(12, 6, 15, 9, 3)
    c.hline(15, 27, 9, 3)
    c.vline(28, 10, 24, 3)
    c.hline(5, 26, 25, 3)
    c.set(4, 24, 3)
    c.set(27, 24, 3)
    c.hline(4, 27, 11, 3)
    c.hline(6, 10, 8, 3)
    # Mini branch fork
    c.rrect_stroke(10, 13, 3, 3, r=0, val=3)
    c.rrect_stroke(10, 20, 3, 3, r=0, val=3)
    c.rrect_stroke(19, 15, 3, 3, r=0, val=3)
    c.vline(11, 16, 20, 3)
    c.vline(20, 18, 20, 3)
    c.line(20, 20, 18, 21, 3)
    c.hline(13, 18, 21, 3)
    return c


def sev_file_text(mode: str) -> PixelCanvas:
    """Dog-eared MDR memo sheet with ruled lines and punch holes."""
    c = PixelCanvas(32)
    pts = [(6, 3), (19, 3), (26, 10), (26, 28), (6, 28)]
    if mode == "solid":
        c.poly_fill(pts, val=3)
        # Fold crease knocked out
        c.vline(19, 3, 10, 0)
        c.hline(19, 26, 10, 0)
        # Header badge + text bars
        c.fill_rect(9, 7, 6, 2, 0)
        c.hline(9, 22, 14, 0)
        c.hline(9, 22, 18, 0)
        c.hline(9, 18, 22, 0)
        c.hline(9, 14, 25, 0)
        return c

    if mode == "duotone":
        c.poly_fill(pts, val=1)
        c.poly_fill([(19, 3), (26, 10), (19, 10)], val=2, dither="50")
        c.fill_rect(8, 12, 16, 13, val=2, dither="25")

    c.hline(6, 19, 3, 3)
    c.vline(6, 3, 28, 3)
    c.hline(6, 26, 28, 3)
    c.vline(26, 10, 28, 3)
    c.line(19, 3, 26, 10, 3)
    c.vline(19, 3, 10, 3)
    c.hline(19, 26, 10, 3)
    c.fill_rect(9, 7, 6, 2, 3)
    c.hline(9, 22, 14, 3)
    c.hline(9, 22, 18, 3)
    c.hline(9, 18, 22, 3)
    c.hline(9, 14, 25, 2)
    return c


def sev_file_code(mode: str) -> PixelCanvas:
    """Dog-eared sheet bearing crisp </> pixel source brackets."""
    c = PixelCanvas(32)
    pts = [(6, 3), (19, 3), (26, 10), (26, 28), (6, 28)]
    if mode == "solid":
        c.poly_fill(pts, val=3)
        c.vline(19, 3, 10, 0)
        c.hline(19, 26, 10, 0)
        # Knocked-out < / >
        c.line(12, 15, 9, 18, 0)
        c.line(9, 18, 12, 21, 0)
        c.line(13, 15, 10, 18, 0)
        c.line(10, 18, 13, 21, 0)
        c.line(17, 14, 15, 22, 0)
        c.line(20, 15, 23, 18, 0)
        c.line(23, 18, 20, 21, 0)
        c.line(19, 15, 22, 18, 0)
        c.line(22, 18, 19, 21, 0)
        return c

    if mode == "duotone":
        c.poly_fill(pts, val=1)
        c.poly_fill([(19, 3), (26, 10), (19, 10)], val=2, dither="50")
        c.fill_rect(8, 12, 16, 13, val=2, dither="25")

    c.hline(6, 19, 3, 3)
    c.vline(6, 3, 28, 3)
    c.hline(6, 26, 28, 3)
    c.vline(26, 10, 28, 3)
    c.line(19, 3, 26, 10, 3)
    c.vline(19, 3, 10, 3)
    c.hline(19, 26, 10, 3)
    # Crisp < / >
    c.line(12, 15, 9, 18, 3)
    c.line(9, 18, 12, 21, 3)
    c.line(17, 14, 15, 22, 3)
    c.line(20, 15, 23, 18, 3)
    c.line(23, 18, 20, 21, 3)
    return c


def sev_columns(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    if mode == "solid":
        c.rrect_fill(3, 5, 26, 22, r=2, val=3)
        c.fill_rect(6, 7, 2, 2, 0)
        c.fill_rect(9, 7, 2, 2, 0)
        c.fill_rect(5, 11, 10, 14, 0)
        c.fill_rect(17, 11, 10, 14, 0)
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
    c.fill_rect(6, 7, 2, 2, 3)
    c.fill_rect(9, 7, 2, 2, 3)
    c.hline(6, 12, 14, 3)
    c.hline(6, 11, 17, 3)
    c.hline(6, 13, 20, 3)
    c.line(22, 13, 24, 15, 2)
    c.fill_rect(19, 18, 2, 3, 2)
    return c


def sev_rows(mode: str) -> PixelCanvas:
    """Stacked horizontal terminal rows / split-down window."""
    c = PixelCanvas(32)
    if mode == "solid":
        c.rrect_fill(3, 5, 26, 22, r=2, val=3)
        c.fill_rect(5, 7, 22, 5, 0)
        c.fill_rect(5, 14, 22, 4, 0)
        c.fill_rect(5, 20, 22, 5, 0)
        c.hline(7, 16, 9, 3)
        c.hline(7, 20, 16, 3)
        c.hline(7, 14, 22, 3)
        return c

    if mode == "duotone":
        c.rrect_fill(3, 5, 26, 22, r=2, val=1)
        c.fill_rect(4, 6, 24, 6, val=2, dither="50")
        c.fill_rect(4, 20, 24, 6, val=2, dither="25")

    c.rrect_stroke(3, 5, 26, 22, r=2, val=3)
    c.hline(4, 27, 12, 3)
    c.hline(4, 27, 19, 3)
    c.fill_rect(6, 8, 2, 2, 3)
    c.hline(10, 21, 9, 3)
    c.fill_rect(6, 15, 2, 2, 3)
    c.hline(10, 24, 16, 3)
    c.fill_rect(6, 22, 2, 2, 3)
    c.hline(10, 18, 23, 2)
    return c


# ---------------------------------------------------------------------------
# GROUP 02: NAVIGATION & CHROME (8)
# ---------------------------------------------------------------------------

def sev_panel_left(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    if mode == "solid":
        c.rrect_fill(3, 5, 26, 22, r=2, val=3)
        c.fill_rect(12, 7, 15, 18, 0)
        # Knocked-out sidebar rail items on left
        c.hline(5, 9, 9, 0)
        c.hline(5, 9, 13, 0)
        c.hline(5, 8, 17, 0)
        c.hline(5, 9, 21, 0)
        # Terminal prompt glint in main area
        c.line(15, 12, 17, 14, 3)
        c.line(15, 16, 17, 14, 3)
        c.hline(19, 23, 16, 3)
        return c

    if mode == "duotone":
        c.rrect_fill(3, 5, 26, 22, r=2, val=1)
        c.fill_rect(4, 6, 7, 20, val=2, dither="50")

    c.rrect_stroke(3, 5, 26, 22, r=2, val=3)
    c.vline(11, 5, 26, 3)
    c.hline(6, 9, 9, 3)
    c.hline(6, 9, 13, 3)
    c.hline(6, 8, 17, 3)
    c.hline(6, 9, 21, 2)
    c.line(15, 12, 17, 14, 3)
    c.line(15, 16, 17, 14, 3)
    c.hline(19, 23, 16, 2)
    return c


def sev_search(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    if mode == "solid":
        c.circle_fill(13.5, 13.5, 9.8, val=3)
        c.circle_fill(13.5, 13.5, 6.2, val=0)
        c.hline(10, 12, 9, 2)
        c.set(9, 10, 2)
        for offset in (-1, 0, 1):
            c.line(20 + offset, 20, 28 + offset, 28, 3)
        c.line(20, 21, 27, 28, 3)
        return c

    if mode == "duotone":
        c.circle_fill(13.5, 13.5, 9.6, val=1)
        c.circle_fill(13.5, 13.5, 6.8, val=2, dither="25")

    c.circle_stroke(13.5, 13.5, 9.8, val=3, thickness=1.15)
    c.circle_stroke(13.5, 13.5, 7.4, val=2, thickness=1.0)
    c.hline(10, 12, 9, 3)
    c.set(9, 10, 3)
    c.set(9, 11, 3)
    c.line(20, 20, 28, 28, 3)
    c.line(21, 20, 28, 27, 3)
    c.line(20, 21, 27, 28, 3)
    c.line(20, 23, 23, 20, 2)
    return c


def sev_command(mode: str) -> PixelCanvas:
    """Pixel-stepped cloverleaf key (Command) with 4 corner loops and inner chassis."""
    c = PixelCanvas(32)
    loops = [(5, 5), (19, 5), (5, 19), (19, 19)]
    if mode == "solid":
        for lx, ly in loops:
            c.rrect_fill(lx, ly, 8, 8, r=2, val=3)
            c.fill_rect(lx + 2, ly + 2, 4, 4, 0)
        c.fill_rect(11, 11, 10, 10, 3)
        c.fill_rect(13, 13, 6, 6, 0)
        return c

    if mode == "duotone":
        for lx, ly in loops:
            c.rrect_fill(lx, ly, 8, 8, r=2, val=2, dither="50")
        c.fill_rect(12, 12, 8, 8, val=1)

    for lx, ly in loops:
        c.rrect_stroke(lx, ly, 8, 8, r=2, val=3)
        c.fill_rect(lx + 2, ly + 2, 4, 4, 1 if mode == "duotone" else 0)
    c.rrect_stroke(11, 11, 10, 10, r=0, val=3)
    c.rrect_stroke(12, 12, 8, 8, r=0, val=3)
    return c


def sev_layout_grid(mode: str) -> PixelCanvas:
    """2x2 Lumon MDR workstation grid tiles with top title dots."""
    c = PixelCanvas(32)
    quads = [(4, 4, 11, 11), (17, 4, 11, 11), (4, 17, 11, 11), (17, 17, 11, 11)]
    if mode == "solid":
        for idx, (x, y, w, h) in enumerate(quads):
            c.rrect_fill(x, y, w, h, r=2, val=3)
            c.fill_rect(x + 3, y + 3, 5, 5, 0)
            if idx in (0, 3):
                c.fill_rect(x + 4, y + 4, 3, 3, 3)
        return c

    if mode == "duotone":
        for idx, (x, y, w, h) in enumerate(quads):
            c.rrect_fill(x, y, w, h, r=2, val=2 if idx in (0, 3) else 1, dither="50" if idx in (0, 3) else None)

    for idx, (x, y, w, h) in enumerate(quads):
        c.rrect_stroke(x, y, w, h, r=2, val=3)
        if mode == "line":
            c.rrect_stroke(x + 2, y + 2, w - 4, h - 4, r=1, val=2)
        c.fill_rect(x + 4, y + 4, 3, 3, 3 if idx in (0, 3) else 2)
    return c


def sev_chevron_down(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    if mode == "duotone":
        c.poly_fill([(6, 10), (26, 10), (16, 22)], val=2, dither="50")
    if mode == "solid":
        c.poly_fill([(6, 10), (26, 10), (16, 22)], val=3)
        c.hline(10, 22, 12, 0)
        return c
    # Crisp 2px pixel chevron
    for t in range(3):
        c.line(7 + t, 11, 16, 20 + (t if t < 2 else 1), 3)
        c.line(25 - t, 11, 16, 20 + (t if t < 2 else 1), 3)
    c.line(6, 11, 16, 21, 3)
    c.line(26, 11, 16, 21, 3)
    c.line(7, 10, 16, 19, 3)
    c.line(25, 10, 16, 19, 3)
    c.set(16, 22, 3)
    return c


def sev_chevron_right(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    if mode == "duotone":
        c.poly_fill([(11, 6), (23, 16), (11, 26)], val=2, dither="50")
    if mode == "solid":
        c.poly_fill([(11, 6), (23, 16), (11, 26)], val=3)
        c.vline(13, 10, 22, 0)
        return c
    c.line(11, 6, 21, 16, 3)
    c.line(11, 26, 21, 16, 3)
    c.line(10, 7, 19, 16, 3)
    c.line(10, 25, 19, 16, 3)
    c.line(12, 7, 21, 16, 3)
    c.line(12, 25, 21, 16, 3)
    c.set(22, 16, 3)
    return c


def sev_maximize(mode: str) -> PixelCanvas:
    """Four-corner expansion arrows around a framed CRT viewport."""
    c = PixelCanvas(32)
    if mode == "duotone":
        c.rrect_fill(9, 9, 14, 14, r=1, val=2, dither="25")
        c.rrect_stroke(9, 9, 14, 14, r=1, val=2)
    if mode == "solid":
        c.rrect_fill(4, 4, 24, 24, r=2, val=3)
        c.fill_rect(7, 7, 18, 18, 0)
        # Diagonal arrowheads pointing out
        c.poly_fill([(9, 9), (14, 9), (9, 14)], val=3)
        c.poly_fill([(23, 9), (18, 9), (23, 14)], val=3)
        c.poly_fill([(9, 23), (14, 23), (9, 18)], val=3)
        c.poly_fill([(23, 23), (18, 23), (23, 18)], val=3)
        return c
    # Top-right & bottom-left + subtle inner viewport
    c.hline(19, 27, 4, 3)
    c.hline(19, 27, 5, 3)
    c.vline(26, 4, 12, 3)
    c.vline(27, 4, 12, 3)
    c.thick_line(18, 13, 26, 5, 3)
    c.hline(4, 12, 26, 3)
    c.hline(4, 12, 27, 3)
    c.vline(4, 19, 27, 3)
    c.vline(5, 19, 27, 3)
    c.thick_line(5, 26, 13, 18, 3)
    # Corner reference ticks for top-left & bottom-right
    c.hline(5, 9, 5, 2)
    c.vline(5, 5, 9, 2)
    c.hline(22, 26, 26, 2)
    c.vline(26, 22, 26, 2)
    return c


def sev_external_link(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    if mode == "solid":
        c.rrect_fill(4, 10, 18, 18, r=2, val=3)
        c.fill_rect(7, 13, 12, 12, 0)
        c.fill_rect(14, 4, 14, 14, 0)
        # Arrow out top-right
        c.hline(17, 27, 4, 3)
        c.hline(17, 27, 5, 3)
        c.vline(26, 4, 14, 3)
        c.vline(27, 4, 14, 3)
        c.thick_line(14, 17, 26, 5, 3)
        return c

    if mode == "duotone":
        c.rrect_fill(4, 10, 18, 18, r=2, val=1)
        c.fill_rect(6, 12, 14, 14, val=2, dither="25")

    # Box frame (open top-right)
    c.hline(6, 14, 10, 3)
    c.vline(4, 12, 25, 3)
    c.hline(6, 19, 27, 3)
    c.vline(21, 17, 25, 3)
    c.set(5, 11, 3)
    c.set(5, 26, 3)
    c.set(20, 26, 3)
    # Bold arrow
    c.hline(18, 27, 4, 3)
    c.hline(18, 27, 5, 3)
    c.vline(26, 4, 13, 3)
    c.vline(27, 4, 13, 3)
    c.thick_line(14, 17, 26, 5, 3)
    return c


# ---------------------------------------------------------------------------
# GROUP 03: ACTIONS & CONTROLS (8)
# ---------------------------------------------------------------------------

def sev_plus(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    if mode == "solid":
        c.rrect_fill(4, 4, 24, 24, r=3, val=3)
        c.fill_rect(14, 9, 4, 14, 0)
        c.fill_rect(9, 14, 14, 4, 0)
        return c

    if mode == "duotone":
        c.rrect_fill(5, 5, 22, 22, r=2, val=1)
        c.fill_rect(7, 7, 18, 18, val=2, dither="25")
        c.rrect_stroke(5, 5, 22, 22, r=2, val=2)

    c.fill_rect(14, 6, 4, 20, 3)
    c.fill_rect(6, 14, 20, 4, 3)
    c.fill_rect(15, 7, 2, 18, 3)
    c.fill_rect(7, 15, 18, 2, 3)
    return c


def sev_close(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    if mode == "solid":
        c.rrect_fill(4, 4, 24, 24, r=3, val=3)
        for o in (-1, 0, 1):
            c.line(10 + o, 10, 22 + o, 22, 0)
            c.line(22 + o, 10, 10 + o, 22, 0)
        return c

    if mode == "duotone":
        c.rrect_fill(5, 5, 22, 22, r=2, val=1)
        c.fill_rect(7, 7, 18, 18, val=2, dither="25")
        c.rrect_stroke(5, 5, 22, 22, r=2, val=2)

    for o in (-1, 0, 1):
        c.line(8 + o, 8, 24 + o, 24, 3)
        c.line(24 + o, 8, 8 + o, 24, 3)
    return c


def sev_refresh(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    if mode == "duotone":
        c.circle_fill(16.0, 16.0, 11.5, val=1)
        c.circle_fill(16.0, 16.0, 8.2, val=2, dither="25")
        c.circle_fill(16.0, 16.0, 5.2, val=1)

    if mode == "solid":
        c.circle_fill(16.0, 16.0, 11.8, val=3)
        c.circle_fill(16.0, 16.0, 7.6, val=0)
        # Clean gap + directional arrowhead
        c.fill_rect(22, 11, 7, 5, 0)
        c.poly_fill([(21, 4), (28, 11), (20, 12)], val=3)
        c.circle_fill(16.0, 16.0, 2.2, val=3)
        return c

    c.arc_stroke(16.0, 16.0, 11.2, 25, 325, val=3, thickness=2.1)
    # Crisp pixel arrowhead at top-right
    c.poly_fill([(21, 5), (27, 11), (20, 12)], val=3)
    c.hline(20, 26, 11, 3)
    c.vline(26, 5, 11, 3)
    return c


def sev_download(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    if mode == "solid":
        # Tray + bold filled arrow
        c.rrect_fill(4, 19, 24, 9, r=2, val=3)
        c.fill_rect(7, 21, 18, 4, 0)
        c.fill_rect(14, 4, 4, 11, 3)
        c.poly_fill([(9, 13), (23, 13), (16, 20)], val=3)
        c.fill_rect(22, 24, 2, 1, 0)
        return c

    if mode == "duotone":
        c.rrect_fill(4, 19, 24, 9, r=2, val=1)
        c.fill_rect(6, 21, 20, 5, val=2, dither="50")

    # Hardware tray
    c.vline(4, 19, 26, 3)
    c.vline(5, 19, 26, 3)
    c.vline(26, 19, 26, 3)
    c.vline(27, 19, 26, 3)
    c.hline(5, 26, 26, 3)
    c.hline(5, 26, 27, 3)
    # Down arrow
    c.fill_rect(15, 4, 2, 14, 3)
    c.thick_line(10, 13, 16, 19, 3)
    c.thick_line(22, 13, 16, 19, 3)
    return c


def sev_upload(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    if mode == "solid":
        c.rrect_fill(4, 19, 24, 9, r=2, val=3)
        c.fill_rect(7, 21, 18, 4, 0)
        c.fill_rect(14, 10, 4, 11, 3)
        c.poly_fill([(9, 12), (23, 12), (16, 4)], val=3)
        return c

    if mode == "duotone":
        c.rrect_fill(4, 19, 24, 9, r=2, val=1)
        c.fill_rect(6, 21, 20, 5, val=2, dither="50")

    c.vline(4, 19, 26, 3)
    c.vline(5, 19, 26, 3)
    c.vline(26, 19, 26, 3)
    c.vline(27, 19, 26, 3)
    c.hline(5, 26, 26, 3)
    c.hline(5, 26, 27, 3)
    # Up arrow
    c.fill_rect(15, 6, 2, 14, 3)
    c.thick_line(10, 11, 16, 5, 3)
    c.thick_line(22, 11, 16, 5, 3)
    return c


def sev_copy(mode: str) -> PixelCanvas:
    """Twin overlapping MDR index cards."""
    c = PixelCanvas(32)
    if mode == "solid":
        c.rrect_fill(4, 4, 16, 18, r=2, val=3)
        c.fill_rect(10, 10, 18, 18, 0)
        c.rrect_fill(12, 10, 16, 18, r=2, val=3)
        c.hline(15, 24, 15, 0)
        c.hline(15, 24, 19, 0)
        c.hline(15, 21, 23, 0)
        return c

    if mode == "duotone":
        c.rrect_fill(4, 4, 16, 18, r=2, val=2, dither="50")
        c.rrect_fill(12, 10, 16, 18, r=2, val=1)
        c.fill_rect(14, 12, 12, 14, val=2, dither="25")

    # Back card
    c.rrect_stroke(4, 4, 16, 18, r=2, val=3)
    # Clear foreground card zone
    c.rrect_fill(12, 10, 16, 18, r=2, val=1 if mode == "duotone" else 0)
    if mode == "duotone":
        c.fill_rect(14, 12, 12, 14, val=2, dither="25")
    c.rrect_stroke(12, 10, 16, 18, r=2, val=3)
    c.hline(15, 24, 15, 3)
    c.hline(15, 24, 19, 3)
    c.hline(15, 21, 23, 2)
    return c


def sev_pencil(mode: str) -> PixelCanvas:
    """Stepped 45-degree pixel drafting stylus with ferrule and tip."""
    c = PixelCanvas(32)
    body = [(20, 4), (27, 11), (12, 26), (5, 26), (5, 19)]
    if mode == "solid":
        c.poly_fill(body, val=3)
        # Knocked-out ferrule band + tip collar
        c.line(18, 6, 25, 13, 0)
        c.line(17, 7, 24, 14, 0)
        c.line(6, 19, 12, 25, 0)
        c.hline(14, 27, 27, 3)
        return c

    if mode == "duotone":
        c.poly_fill(body, val=1)
        c.poly_fill([(20, 4), (27, 11), (24, 14), (17, 7)], val=2, dither="50")
        c.poly_fill([(17, 7), (24, 14), (13, 25), (6, 18)], val=2, dither="25")

    c.poly_outline(body, val=3)
    c.line(17, 7, 24, 14, 3)
    c.line(19, 5, 26, 12, 2)
    c.line(6, 19, 12, 25, 3)
    c.fill_rect(5, 24, 3, 3, 3)
    c.hline(15, 27, 27, 2)
    return c


def sev_trash(mode: str) -> PixelCanvas:
    """Stepped pixel office shredder bin with lid handle and vertical flutes."""
    c = PixelCanvas(32)
    if mode == "solid":
        c.rrect_fill(12, 3, 8, 3, r=1, val=3)
        c.fill_rect(5, 6, 22, 3, 3)
        c.rrect_fill(7, 10, 18, 18, r=2, val=3)
        c.vline(11, 13, 24, 0)
        c.vline(12, 13, 24, 0)
        c.vline(15, 13, 24, 0)
        c.vline(16, 13, 24, 0)
        c.vline(19, 13, 24, 0)
        c.vline(20, 13, 24, 0)
        return c

    if mode == "duotone":
        c.fill_rect(5, 6, 22, 3, val=2, dither="50")
        c.rrect_fill(7, 9, 18, 19, r=2, val=1)
        c.fill_rect(9, 11, 14, 15, val=2, dither="25")

    c.rrect_stroke(12, 3, 8, 4, r=1, val=3)
    c.rrect_stroke(5, 6, 22, 4, r=1, val=3)
    c.rrect_stroke(7, 9, 18, 19, r=2, val=3)
    c.vline(12, 13, 24, 3)
    c.vline(16, 13, 24, 3)
    c.vline(20, 13, 24, 3)
    return c


# ---------------------------------------------------------------------------
# GROUP 04: STATUS & APPROVALS (8)
# ---------------------------------------------------------------------------

def sev_shield_check(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    crest = [(16, 3), (27, 7), (27, 16), (25, 21), (21, 26), (16, 29), (11, 26), (7, 21), (5, 16), (5, 7)]
    inner = [(16, 6), (24, 9), (24, 16), (22, 20), (19, 24), (16, 26), (13, 24), (10, 20), (8, 16), (8, 9)]
    if mode == "solid":
        c.poly_fill(crest, val=3)
        c.thick_line(11, 15, 14, 18, 0)
        c.thick_line(14, 18, 21, 11, 0)
        return c

    if mode == "duotone":
        c.poly_fill(crest, val=1)
        c.poly_fill(inner, val=2, dither="50")
        c.fill_rect(10, 11, 12, 10, val=1)

    c.poly_outline(crest, val=3)
    if mode == "line":
        c.poly_outline(inner, val=2)
    c.thick_line(11, 15, 14, 18, 3)
    c.thick_line(14, 18, 21, 11, 3)
    return c


def sev_shield_alert(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    crest = [(16, 3), (27, 7), (27, 16), (25, 21), (21, 26), (16, 29), (11, 26), (7, 21), (5, 16), (5, 7)]
    inner = [(16, 6), (24, 9), (24, 16), (22, 20), (19, 24), (16, 26), (13, 24), (10, 20), (8, 16), (8, 9)]
    if mode == "solid":
        c.poly_fill(crest, val=3)
        c.fill_rect(15, 10, 2, 8, 0)
        c.fill_rect(15, 20, 2, 2, 0)
        return c

    if mode == "duotone":
        c.poly_fill(crest, val=1)
        c.poly_fill(inner, val=2, dither="50")
        c.fill_rect(13, 9, 6, 14, val=1)

    c.poly_outline(crest, val=3)
    if mode == "line":
        c.poly_outline(inner, val=2)
    c.fill_rect(15, 10, 2, 8, 3)
    c.fill_rect(15, 20, 2, 2, 3)
    return c


def sev_triangle_alert(mode: str) -> PixelCanvas:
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

    c.poly_outline(tri, val=3)
    if mode == "line":
        c.poly_outline(tri_in, val=2)
    c.fill_rect(15, 12, 2, 8, 3)
    c.fill_rect(15, 22, 2, 2, 3)
    return c


def sev_circle_help(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    if mode == "solid":
        c.circle_fill(16.0, 16.0, 12.2, val=3)
        # Knocked-out crisp ?
        c.hline(13, 18, 9, 0)
        c.hline(13, 18, 10, 0)
        c.fill_rect(12, 10, 2, 3, 0)
        c.fill_rect(18, 10, 2, 5, 0)
        c.fill_rect(15, 14, 4, 2, 0)
        c.fill_rect(15, 15, 2, 4, 0)
        c.fill_rect(15, 21, 2, 2, 0)
        return c

    if mode == "duotone":
        c.circle_fill(16.0, 16.0, 12.0, val=1)
        c.circle_fill(16.0, 16.0, 9.6, val=2, dither="25")

    c.circle_stroke(16.0, 16.0, 12.2, val=3, thickness=1.2)
    if mode == "line":
        c.circle_stroke(16.0, 16.0, 9.8, val=2, thickness=0.9)
    # Crisp ?
    c.hline(13, 18, 9, 3)
    c.hline(13, 18, 10, 3)
    c.fill_rect(12, 10, 2, 3, 3)
    c.fill_rect(18, 10, 2, 5, 3)
    c.fill_rect(15, 14, 4, 2, 3)
    c.fill_rect(15, 15, 2, 4, 3)
    c.fill_rect(15, 21, 2, 2, 3)
    return c


def sev_check(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    if mode == "solid":
        c.rrect_fill(4, 4, 24, 24, r=3, val=3)
        c.thick_line(9, 16, 14, 21, 0)
        c.thick_line(14, 21, 23, 11, 0)
        c.line(9, 15, 14, 20, 0)
        c.line(14, 20, 23, 10, 0)
        return c

    if mode == "duotone":
        c.rrect_fill(5, 5, 22, 22, r=2, val=1)
        c.fill_rect(7, 7, 18, 18, val=2, dither="25")
        c.rrect_stroke(5, 5, 22, 22, r=2, val=2)

    c.thick_line(7, 16, 13, 22, 3)
    c.thick_line(13, 22, 25, 10, 3)
    c.line(7, 15, 13, 21, 3)
    c.line(13, 21, 25, 9, 3)
    return c


def sev_clock(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    if mode == "solid":
        c.circle_fill(16.0, 16.0, 12.2, val=3)
        c.fill_rect(15, 8, 2, 9, 0)
        c.thick_line(16, 16, 22, 19, 0)
        # Cardinal hour pips
        for px, py in [(15, 5), (15, 25), (5, 15), (25, 15)]:
            c.fill_rect(px, py, 2, 2, 0)
        return c

    if mode == "duotone":
        c.circle_fill(16.0, 16.0, 12.0, val=1)
        c.circle_fill(16.0, 16.0, 9.6, val=2, dither="25")

    c.circle_stroke(16.0, 16.0, 12.2, val=3, thickness=1.2)
    for px, py in [(15, 6), (15, 24), (6, 15), (24, 15)]:
        c.fill_rect(px, py, 2, 2, 2)
    c.fill_rect(15, 9, 2, 8, 3)
    c.thick_line(16, 16, 22, 19, 3)
    c.fill_rect(15, 15, 2, 2, 3)
    return c


def sev_lock(mode: str) -> PixelCanvas:
    """Heavy departmental padlock with shackle arch and keyhole."""
    c = PixelCanvas(32)
    if mode == "solid":
        c.arc_stroke(16.0, 12.0, 6.2, 180, 360, val=3, thickness=2.2)
        c.fill_rect(10, 11, 2, 4, 3)
        c.fill_rect(20, 11, 2, 4, 3)
        c.rrect_fill(6, 14, 20, 14, r=2, val=3)
        c.circle_fill(16.0, 20.0, 2.2, val=0)
        c.fill_rect(15, 21, 2, 4, 0)
        return c

    if mode == "duotone":
        c.rrect_fill(6, 14, 20, 14, r=2, val=1)
        c.fill_rect(8, 16, 16, 10, val=2, dither="50")
        c.fill_rect(13, 18, 6, 7, val=1)

    c.arc_stroke(16.0, 12.0, 6.2, 180, 360, val=3, thickness=2.0)
    c.vline(10, 11, 14, 3)
    c.vline(11, 11, 14, 3)
    c.vline(20, 11, 14, 3)
    c.vline(21, 11, 14, 3)
    c.rrect_stroke(6, 14, 20, 14, r=2, val=3)
    c.circle_fill(16.0, 20.0, 2.0, val=3)
    c.fill_rect(15, 21, 2, 4, 3)
    return c


def sev_bell(mode: str) -> PixelCanvas:
    """Desk intercom / alert bell with clapper and sound waves."""
    c = PixelCanvas(32)
    bell = [(16, 5), (21, 7), (23, 12), (24, 19), (26, 22), (6, 22), (8, 19), (9, 12), (11, 7)]
    if mode == "solid":
        c.fill_rect(15, 3, 2, 3, 3)
        c.poly_fill(bell, val=3)
        c.hline(5, 26, 22, 3)
        c.hline(5, 26, 23, 3)
        c.fill_rect(13, 25, 6, 3, 3)
        # Specular highlight knocked out on left flank
        c.vline(11, 11, 17, 0)
        c.set(12, 10, 0)
        return c

    if mode == "duotone":
        c.poly_fill(bell, val=1)
        c.fill_rect(10, 11, 12, 9, val=2, dither="50")

    c.fill_rect(15, 3, 2, 3, 3)
    c.poly_outline(bell, val=3)
    c.hline(5, 26, 22, 3)
    c.hline(5, 26, 23, 3)
    c.rrect_stroke(13, 24, 6, 4, r=1, val=3)
    c.vline(11, 11, 16, 2)
    return c


# ---------------------------------------------------------------------------
# GROUP 05: AGENTS, CHANNELS & TOOLS (8)
# ---------------------------------------------------------------------------

def sev_activity(mode: str) -> PixelCanvas:
    """Oscilloscope heartbeat trace inside a framed telemetry dial."""
    c = PixelCanvas(32)
    if mode == "solid":
        c.rrect_fill(3, 5, 26, 22, r=2, val=3)
        c.fill_rect(5, 7, 22, 18, 0)
        # Crisp ECG pulse inside dark screen
        c.hline(6, 10, 16, 3)
        c.thick_line(10, 16, 13, 9, 3)
        c.thick_line(13, 9, 17, 22, 3)
        c.thick_line(17, 22, 20, 16, 3)
        c.hline(20, 25, 16, 3)
        return c

    if mode == "duotone":
        c.rrect_fill(3, 5, 26, 22, r=2, val=1)
        c.fill_rect(5, 7, 22, 18, val=2, dither="25")

    c.rrect_stroke(3, 5, 26, 22, r=2, val=3)
    # Graticule ticks
    for tx in (9, 16, 23):
        c.set(tx, 7, 2)
        c.set(tx, 24, 2)
    c.hline(5, 10, 16, 3)
    c.thick_line(10, 16, 13, 9, 3)
    c.thick_line(13, 9, 17, 22, 3)
    c.thick_line(17, 22, 20, 16, 3)
    c.hline(20, 26, 16, 3)
    return c


def sev_git_branch(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    nodes = [(9.0, 7.0), (9.0, 25.0), (23.0, 11.0)]
    if mode == "solid":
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


def sev_history(mode: str) -> PixelCanvas:
    """Counter-clockwise rewind arc around a pixel clock core."""
    c = PixelCanvas(32)
    if mode == "duotone":
        c.circle_fill(16.0, 16.0, 11.4, val=1)
        c.circle_fill(16.0, 16.0, 8.6, val=2, dither="25")

    if mode == "solid":
        c.circle_fill(16.0, 16.0, 11.8, val=3)
        c.fill_rect(3, 8, 8, 7, 0)
        c.poly_fill([(4, 11), (11, 5), (12, 13)], val=3)
        c.fill_rect(15, 9, 2, 8, 0)
        c.thick_line(16, 16, 22, 19, 0)
        return c

    c.arc_stroke(16.0, 16.0, 11.2, 225, 165, val=3, thickness=1.9)
    c.poly_fill([(4, 12), (10, 6), (11, 13)], val=3)
    c.fill_rect(15, 9, 2, 8, 3)
    c.thick_line(16, 16, 21, 19, 3)
    return c


def sev_channels(mode: str) -> PixelCanvas:
    """Stepped intercom speech bubble with transcript message lines."""
    c = PixelCanvas(32)
    if mode == "solid":
        c.rrect_fill(4, 5, 24, 17, r=2, val=3)
        c.poly_fill([(8, 22), (15, 22), (8, 28)], val=3)
        c.hline(8, 23, 10, 0)
        c.hline(8, 23, 11, 0)
        c.hline(8, 19, 15, 0)
        c.hline(8, 19, 16, 0)
        return c

    if mode == "duotone":
        c.rrect_fill(4, 5, 24, 17, r=2, val=1)
        c.fill_rect(6, 7, 20, 13, val=2, dither="25")
        c.poly_fill([(8, 22), (14, 22), (8, 27)], val=1)

    c.rrect_stroke(4, 5, 24, 17, r=2, val=3)
    c.hline(9, 13, 21, 1 if mode == "duotone" else 0)
    c.vline(8, 21, 27, 3)
    c.line(8, 27, 14, 21, 3)
    c.hline(8, 23, 10, 3)
    c.hline(8, 20, 14, 3)
    c.hline(8, 15, 18, 2)
    return c


def sev_skill(mode: str) -> PixelCanvas:
    """Lumon cartridge / diamond capability chip with precision star core."""
    c = PixelCanvas(32)
    hex_pts = [(16, 3), (27, 9), (27, 23), (16, 29), (5, 23), (5, 9)]
    if mode == "solid":
        c.poly_fill(hex_pts, val=3)
        # Knocked-out 4-point pixel spark
        c.fill_rect(15, 9, 2, 14, 0)
        c.fill_rect(9, 15, 14, 2, 0)
        c.fill_rect(13, 13, 6, 6, 0)
        c.fill_rect(15, 15, 2, 2, 3)
        return c

    if mode == "duotone":
        c.poly_fill(hex_pts, val=1)
        c.poly_fill([(16, 6), (24, 11), (24, 21), (16, 26), (8, 21), (8, 11)], val=2, dither="50")
        c.fill_rect(11, 11, 10, 10, val=1)

    c.poly_outline(hex_pts, val=3)
    c.fill_rect(15, 9, 2, 14, 3)
    c.fill_rect(9, 15, 14, 2, 3)
    c.rrect_stroke(13, 13, 6, 6, r=1, val=3)
    return c


def sev_mcp(mode: str) -> PixelCanvas:
    """Modular bus hub: central processor node linked to 3 orthogonal ports."""
    c = PixelCanvas(32)
    if mode == "solid":
        c.rrect_fill(10, 10, 12, 12, r=2, val=3)
        c.fill_rect(13, 13, 6, 6, 0)
        c.fill_rect(15, 15, 2, 2, 3)
        # 4 port pins + terminal blocks
        c.fill_rect(15, 4, 2, 6, 3)
        c.fill_rect(13, 3, 6, 3, 3)
        c.fill_rect(15, 22, 2, 6, 3)
        c.fill_rect(13, 26, 6, 3, 3)
        c.fill_rect(4, 15, 6, 2, 3)
        c.fill_rect(3, 13, 3, 6, 3)
        c.fill_rect(22, 15, 6, 2, 3)
        c.fill_rect(26, 13, 3, 6, 3)
        return c

    if mode == "duotone":
        c.rrect_fill(10, 10, 12, 12, r=2, val=2, dither="50")
        c.fill_rect(13, 13, 6, 6, val=1)

    c.rrect_stroke(10, 10, 12, 12, r=2, val=3)
    c.rrect_stroke(13, 13, 6, 6, r=0, val=3)
    # 4 bus links + endpoint sockets
    c.vline(15, 6, 10, 3)
    c.vline(16, 6, 10, 3)
    c.rrect_stroke(13, 3, 6, 4, r=0, val=3)
    c.vline(15, 22, 26, 3)
    c.vline(16, 22, 26, 3)
    c.rrect_stroke(13, 25, 6, 4, r=0, val=3)
    c.hline(6, 10, 15, 3)
    c.hline(6, 10, 16, 3)
    c.rrect_stroke(3, 13, 4, 6, r=0, val=3)
    c.hline(22, 26, 15, 3)
    c.hline(22, 26, 16, 3)
    c.rrect_stroke(25, 13, 4, 6, r=0, val=3)
    return c


def sev_plug(mode: str) -> PixelCanvas:
    """Two-prong industrial data plug with cord tail."""
    c = PixelCanvas(32)
    if mode == "solid":
        c.fill_rect(11, 4, 3, 7, 3)
        c.fill_rect(18, 4, 3, 7, 3)
        c.rrect_fill(7, 10, 18, 10, r=2, val=3)
        c.fill_rect(11, 20, 10, 3, 3)
        c.fill_rect(14, 23, 4, 6, 3)
        c.hline(10, 21, 14, 0)
        c.hline(10, 21, 17, 0)
        return c

    if mode == "duotone":
        c.rrect_fill(7, 10, 18, 10, r=2, val=1)
        c.fill_rect(9, 12, 14, 6, val=2, dither="50")
        c.fill_rect(11, 20, 10, 3, val=2)

    c.rrect_stroke(11, 4, 3, 7, r=0, val=3)
    c.rrect_stroke(18, 4, 3, 7, r=0, val=3)
    c.rrect_stroke(7, 10, 18, 10, r=2, val=3)
    c.hline(10, 21, 15, 3)
    c.rrect_stroke(11, 19, 10, 4, r=0, val=3)
    c.fill_rect(15, 23, 2, 6, 3)
    return c


def sev_hard_drive(mode: str) -> PixelCanvas:
    """Lumon magnetic tape / hard drive chassis with front LEDs and vent deck."""
    c = PixelCanvas(32)
    if mode == "solid":
        c.poly_fill([(7, 6), (25, 6), (28, 17), (4, 17)], val=3)
        c.rrect_fill(4, 16, 24, 10, r=2, val=3)
        c.hline(5, 26, 17, 0)
        c.fill_rect(7, 20, 3, 3, 0)
        c.fill_rect(12, 20, 3, 3, 0)
        c.hline(18, 24, 21, 0)
        c.hline(11, 20, 11, 0)
        return c

    if mode == "duotone":
        c.poly_fill([(7, 6), (25, 6), (28, 17), (4, 17)], val=2, dither="25")
        c.rrect_fill(4, 16, 24, 10, r=2, val=1)
        c.fill_rect(6, 18, 20, 6, val=2, dither="50")

    c.hline(7, 24, 6, 3)
    c.line(7, 6, 4, 17, 3)
    c.line(24, 6, 27, 17, 3)
    c.rrect_stroke(4, 16, 24, 10, r=2, val=3)
    c.fill_rect(7, 20, 3, 2, 3)
    c.fill_rect(12, 20, 3, 2, 3)
    c.hline(18, 24, 21, 3)
    c.hline(11, 20, 11, 2)
    return c


# ---------------------------------------------------------------------------
# GROUP 06: LOOKS, EXECUTION & SETTINGS (8)
# ---------------------------------------------------------------------------

def sev_swatch_book(mode: str) -> PixelCanvas:
    """Fanned colour swatch deck with pivot rivet and sample chips."""
    c = PixelCanvas(32)
    if mode == "solid":
        # Back fan blades
        c.poly_fill([(13, 6), (23, 9), (18, 25), (8, 22)], val=2)
        c.rrect_fill(13, 15, 14, 12, r=2, val=2)
        # Front vertical swatch card
        c.rrect_fill(5, 4, 11, 23, r=2, val=3)
        c.fill_rect(8, 7, 5, 4, 0)
        c.fill_rect(8, 13, 5, 4, 0)
        c.fill_rect(9, 22, 3, 3, 0)
        return c

    if mode == "duotone":
        c.rrect_fill(13, 15, 14, 12, r=2, val=2, dither="50")
        c.rrect_fill(5, 4, 11, 23, r=2, val=1)
        c.fill_rect(7, 7, 7, 4, val=2)
        c.fill_rect(7, 13, 7, 4, val=2, dither="50")

    # Back horizontal swatch leaf
    c.rrect_stroke(13, 15, 14, 12, r=2, val=3)
    c.vline(20, 16, 26, 2)
    # Front upright leaf (clears overlap)
    c.rrect_fill(5, 4, 11, 23, r=2, val=1 if mode == "duotone" else 0)
    if mode == "duotone":
        c.fill_rect(7, 7, 7, 4, val=2)
        c.fill_rect(7, 13, 7, 4, val=2, dither="50")
    c.rrect_stroke(5, 4, 11, 23, r=2, val=3)
    c.hline(6, 14, 11, 3)
    c.hline(6, 14, 18, 3)
    c.fill_rect(9, 21, 3, 3, 3)
    return c


def sev_type(mode: str) -> PixelCanvas:
    """Heavy serif/slab bitmap capital T inside optical specimen key."""
    c = PixelCanvas(32)
    if mode == "solid":
        c.rrect_fill(4, 4, 24, 24, r=2, val=3)
        c.fill_rect(8, 8, 16, 3, 0)
        c.fill_rect(8, 8, 3, 5, 0)
        c.fill_rect(21, 8, 3, 5, 0)
        c.fill_rect(14, 10, 4, 14, 0)
        c.fill_rect(11, 22, 10, 2, 0)
        return c

    if mode == "duotone":
        c.rrect_fill(4, 4, 24, 24, r=2, val=1)
        c.fill_rect(6, 6, 20, 20, val=2, dither="25")
        c.rrect_stroke(4, 4, 24, 24, r=2, val=2)

    # Crisp slab pixel T
    c.fill_rect(6, 6, 20, 3, 3)
    c.fill_rect(6, 6, 3, 6, 3)
    c.fill_rect(23, 6, 3, 6, 3)
    c.fill_rect(14, 8, 4, 17, 3)
    c.fill_rect(10, 24, 12, 3, 3)
    return c


def sev_layers(mode: str) -> PixelCanvas:
    """Stacked isometric pixel diamond strata."""
    c = PixelCanvas(32)
    top_d = [(16, 4), (27, 10), (16, 16), (5, 10)]
    if mode == "solid":
        c.poly_fill(top_d, val=3)
        c.thick_line(5, 16, 16, 22, 3)
        c.thick_line(27, 16, 16, 22, 3)
        c.thick_line(5, 21, 16, 27, 3)
        c.thick_line(27, 21, 16, 27, 3)
        return c

    if mode == "duotone":
        c.poly_fill(top_d, val=2, dither="50")
        c.poly_fill([(16, 16), (27, 16), (16, 22), (5, 16)], val=1)

    c.poly_outline(top_d, val=3)
    c.line(5, 16, 16, 22, 3)
    c.line(27, 16, 16, 22, 3)
    c.line(5, 17, 16, 23, 3)
    c.line(27, 17, 16, 23, 3)
    c.line(5, 21, 16, 27, 3)
    c.line(27, 21, 16, 27, 3)
    c.line(5, 22, 16, 28, 3)
    c.line(27, 22, 16, 28, 3)
    return c


def sev_mouse_pointer(mode: str) -> PixelCanvas:
    """Classic Mac / Lumon crisp pixel arrow pointer."""
    c = PixelCanvas(32)
    arrow = [(7, 4), (25, 16), (17, 17), (21, 26), (17, 28), (13, 19), (7, 24)]
    if mode == "solid":
        c.poly_fill(arrow, val=3)
        c.line(10, 9, 10, 18, 0)
        return c

    if mode == "duotone":
        c.poly_fill(arrow, val=2, dither="50")

    c.poly_outline(arrow, val=3)
    return c


def sev_sliders(mode: str) -> PixelCanvas:
    """Three-channel console mixer faders with stepped thumb caps."""
    c = PixelCanvas(32)
    rows = [(8, 10), (16, 20), (24, 13)]
    if mode == "solid":
        for y, kx in rows:
            c.fill_rect(4, y - 1, 24, 2, 3)
            c.rrect_fill(kx - 3, y - 3, 7, 7, r=1, val=3)
            c.fill_rect(kx - 1, y - 1, 3, 3, 0)
        return c

    if mode == "duotone":
        c.rrect_fill(4, 4, 24, 24, r=2, val=1)
        for y, kx in rows:
            c.rrect_fill(kx - 3, y - 3, 7, 7, r=1, val=2, dither="50")

    for y, kx in rows:
        c.hline(4, kx - 4, y, 3)
        c.hline(kx + 4, 27, y, 3)
        c.rrect_fill(kx - 3, y - 3, 7, 7, r=1, val=2 if mode == "duotone" else 0)
        c.rrect_stroke(kx - 3, y - 3, 7, 7, r=1, val=3)
        c.set(kx, y, 3)
    return c


def sev_play(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    tri = [(9, 5), (26, 16), (9, 27)]
    if mode == "solid":
        c.poly_fill(tri, val=3)
        c.vline(12, 11, 21, 0)
        return c

    if mode == "duotone":
        c.poly_fill(tri, val=1)
        c.poly_fill([(11, 8), (22, 16), (11, 24)], val=2, dither="50")

    c.poly_outline(tri, val=3)
    if mode == "line":
        c.poly_outline([(12, 10), (21, 16), (12, 22)], val=2)
    return c


def sev_stop(mode: str) -> PixelCanvas:
    c = PixelCanvas(32)
    if mode == "solid":
        c.rrect_fill(6, 6, 20, 20, r=2, val=3)
        c.rrect_stroke(9, 9, 14, 14, r=1, val=0)
        return c

    if mode == "duotone":
        c.rrect_fill(6, 6, 20, 20, r=2, val=1)
        c.fill_rect(9, 9, 14, 14, val=2, dither="50")

    c.rrect_stroke(6, 6, 20, 20, r=2, val=3)
    c.rrect_stroke(9, 9, 14, 14, r=1, val=2)
    return c


def sev_workflow(mode: str) -> PixelCanvas:
    """Two linked station nodes with stepped relay routing arrow (Handoff)."""
    c = PixelCanvas(32)
    if mode == "solid":
        c.rrect_fill(4, 4, 10, 10, r=2, val=3)
        c.fill_rect(7, 7, 4, 4, 0)
        c.rrect_fill(18, 18, 10, 10, r=2, val=3)
        c.fill_rect(21, 21, 4, 4, 0)
        # Bus connector
        c.hline(14, 23, 8, 3)
        c.hline(14, 23, 9, 3)
        c.vline(22, 9, 17, 3)
        c.vline(23, 9, 17, 3)
        # Return bus
        c.vline(8, 14, 23, 2)
        c.hline(8, 17, 23, 2)
        return c

    if mode == "duotone":
        c.rrect_fill(4, 4, 10, 10, r=2, val=2, dither="50")
        c.rrect_fill(18, 18, 10, 10, r=2, val=2, dither="50")

    c.rrect_stroke(4, 4, 10, 10, r=2, val=3)
    c.fill_rect(8, 8, 2, 2, 3)
    c.rrect_stroke(18, 18, 10, 10, r=2, val=3)
    c.fill_rect(22, 22, 2, 2, 3)
    c.hline(14, 23, 8, 3)
    c.hline(14, 23, 9, 3)
    c.vline(22, 9, 17, 3)
    c.vline(23, 9, 17, 3)
    c.vline(8, 14, 23, 2)
    c.hline(8, 17, 23, 2)
    return c


def sev_profiles(mode: str) -> PixelCanvas:
    """Two stacked identity cards with a pair of phosphor eyes."""
    c = PixelCanvas()
    c.rrect_fill(6, 4, 20, 3, 1, 2 if mode == "duotone" else 3)
    c.rrect_fill(3, 9, 26, 19, 3, 3)
    if mode != "solid":
        c.rrect_fill(5, 11, 22, 15, 2, 0)
        if mode == "duotone":
            c.rrect_fill(5, 11, 22, 15, 2, 2, "50")
    for x in [9, 19]:
        c.rrect_fill(x, 15, 4, 7, 1, 0 if mode == "solid" else 3)
    return c


def sev_channel_sign(mode: str) -> PixelCanvas:
    """Sloped rails advance exactly one column every five scanlines."""
    c = PixelCanvas()
    for y in range(3, 29):
        step = (y - 1) // 5
        for x in [12 - step, 22 - step]:
            if mode == "duotone":
                c.hline(x - 1, x + 2, y, 2)
            c.hline(x - 1 if mode == "solid" else x, x + (2 if mode == "solid" else 1), y)
    for x, y in [(5, 10), (3, 20)]:
        c.fill_rect(x, y - (mode == "solid"), 24, 4 if mode == "solid" else 2)
    return c


def sev_subagents(mode: str) -> PixelCanvas:
    """A bright lead and two workers on a T-shaped trace."""
    c = PixelCanvas()
    c.fill_rect(15, 11, 2, 5)
    c.fill_rect(7, 15, 18, 2)
    for x in [7, 23]:
        c.fill_rect(x, 17, 2, 4)
    for x, y in [(11, 3), (3, 20), (19, 20)]:
        c.rrect_fill(x, y, 10, 9, 2, 3)
        if mode == "line" or (mode == "duotone" and y == 20):
            c.rrect_fill(x + 2, y + 2, 6, 5, 1, 0)
            if mode == "duotone":
                c.rrect_fill(x + 2, y + 2, 6, 5, 1, 2, "50")
    return c


def sev_local_call(mode: str) -> PixelCanvas:
    """The off-hook receiver follows a stepped quarter arc."""
    c = PixelCanvas()
    outer = [(3, 7), (7, 3), (12, 3), (14, 11), (11, 14), (18, 21), (21, 18),
             (29, 20), (29, 25), (25, 29), (19, 29), (12, 26), (6, 20), (3, 13)]
    inner = [(5, 8), (8, 5), (10.5, 5), (12, 10), (8, 14), (18, 24), (22, 20),
             (27, 21.5), (27, 24), (24, 27), (19, 27), (13, 24), (8, 19), (5, 13)]
    c.poly_fill(outer, 3)
    if mode != "solid":
        c.poly_fill(inner, 0)
        if mode == "duotone":
            c.poly_fill(inner, 2, "50")
    for radius in (6, 12):
        level = 2 if mode == "duotone" and radius == 12 else 3
        c.arc_stroke(17, 15, radius, 270, 359, val=level, thickness=3 if mode == "solid" else 2)
    return c


def sev_speaker(c: PixelCanvas, mode: str):
    """A stepped loudspeaker: the driver box and its flared cone."""
    horn = [(3, 12), (8, 12), (15, 5), (15, 27), (8, 20), (3, 20)]
    c.poly_fill(horn, 3)
    if mode != "solid":
        c.poly_fill([(5, 14), (9, 14), (13, 10), (13, 22), (9, 18), (5, 18)], 0)
        if mode == "duotone":
            c.poly_fill([(5, 14), (9, 14), (13, 10), (13, 22), (9, 18), (5, 18)], 2, "50")


def sev_sound_on(mode: str) -> PixelCanvas:
    c = PixelCanvas()
    sev_speaker(c, mode)
    for radius in (6, 12):
        level = 2 if mode == "duotone" and radius == 12 else 3
        c.arc_stroke(15, 16, radius, -50, 50, val=level, thickness=3 if mode == "solid" else 2)
    return c


def sev_sound_off(mode: str) -> PixelCanvas:
    c = PixelCanvas()
    sev_speaker(c, mode)
    for step in range(10):
        for x in (19 + step, 28 - step):
            c.fill_rect(x, 11 + step, 3 if mode == "solid" else 2, 2)
    return c


def sev_mic(mode: str) -> PixelCanvas:
    """A desk microphone: capsule, yoke and foot."""
    c = PixelCanvas()
    c.arc_stroke(15.5, 15, 10, 0, 180, val=3, thickness=3 if mode == "solid" else 2)
    c.fill_rect(15, 24, 2, 4)
    c.fill_rect(10, 27, 12, 2)
    c.rrect_fill(11, 3, 10, 17, 4, 3)
    if mode != "solid":
        c.rrect_fill(13, 5, 6, 13, 2, 0)
        if mode == "duotone":
            c.rrect_fill(13, 5, 6, 13, 2, 2, "50")
    return c


def sev_mic_off(mode: str) -> PixelCanvas:
    """The same microphone struck through, with a dark column either side of the stroke."""
    c = sev_mic(mode)
    for step in range(26):
        x, y = 3 + step, 3 + step
        c.fill_rect(x - 3, y, 3, 1, 0)
        c.fill_rect(x + 3, y, 3, 1, 0)
        c.fill_rect(x, y, 3, 1, 3)
    return c


BUILDERS = {
    "code-2": sev_terminal,
    "bot": sev_bot,
    "folder": sev_folder,
    "folder-git-2": sev_folder_git,
    "file-text": sev_file_text,
    "file-code-2": sev_file_code,
    "columns-2": sev_columns,
    "rows-3": sev_rows,
    "panel-left": sev_panel_left,
    "search": sev_search,
    "command": sev_command,
    "layout-grid": sev_layout_grid,
    "chevron-down": sev_chevron_down,
    "chevron-right": sev_chevron_right,
    "maximize-2": sev_maximize,
    "external-link": sev_external_link,
    "plus": sev_plus,
    "x": sev_close,
    "rotate-cw": sev_refresh,
    "download": sev_download,
    "upload": sev_upload,
    "copy": sev_copy,
    "pencil": sev_pencil,
    "trash-2": sev_trash,
    "shield-check": sev_shield_check,
    "shield-alert": sev_shield_alert,
    "triangle-alert": sev_triangle_alert,
    "circle-help": sev_circle_help,
    "check": sev_check,
    "clock": sev_clock,
    "lock": sev_lock,
    "bell": sev_bell,
    "activity": sev_activity,
    "git-branch": sev_git_branch,
    "history": sev_history,
    "message-square-text": sev_channels,
    "skill": sev_skill,
    "mcp": sev_mcp,
    "plug": sev_plug,
    "hard-drive": sev_hard_drive,
    "swatch-book": sev_swatch_book,
    "type": sev_type,
    "layers": sev_layers,
    "mouse-pointer": sev_mouse_pointer,
    "sliders-horizontal": sev_sliders,
    "play": sev_play,
    "square": sev_stop,
    "workflow": sev_workflow,
    "agents": sev_profiles,
    "channels": sev_channel_sign,
    "agent-activity": sev_subagents,
    "local-call": sev_local_call,
    "volume-2": sev_sound_on,
    "volume-x": sev_sound_off,
    "mic": sev_mic,
    "mic-off": sev_mic_off,
}


def build_all_severance() -> dict[str, dict[str, PixelCanvas]]:
    missing = [name for name in ALL_ICONS if name not in BUILDERS]
    assert not missing, f"Missing Severance builders: {missing}"
    return {
        name: {
            "line": BUILDERS[name]("line"),
            "solid": BUILDERS[name]("solid"),
            "duotone": BUILDERS[name]("duotone"),
        }
        for name in ALL_ICONS
    }
