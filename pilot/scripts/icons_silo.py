"""One Silo glyphs on the approved 24-unit chamfered phosphor grid."""

from icon_engine import ALL_ICONS, chamfer_rect, line_path, octagon, poly, rect


def build_silo_pilot():
    P, D = 1.45, 0.85
    icons = {}

    # 1. TERMINAL
    outer = chamfer_rect(2.2, 3.6, 19.6, 16.8, 2.2)
    band = rect(4.4, 3.6, 15.2, 2.6)
    inner = chamfer_rect(4.2, 7.6, 13.2, 10.6, 1.2)
    prompt = poly([(6.4, 10.4), (9.2, 12.9), (6.4, 15.4)], False) + line_path(10.8, 15.4, 14.6, 15.4)
    ticks = line_path(19.0, 8.6, 20.4, 8.6) + line_path(19.0, 11.4, 20.4, 11.4) + line_path(19.0, 14.2, 20.4, 14.2)
    icons["code-2"] = {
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


def stroke(path, width=1.45, opacity=1.0):
    return ("stroke", path, width, opacity)


def cutout(outer, holes="", marks="", width=1.6):
    layers = [("w", outer)]
    if holes:
        layers.append(("k", holes))
    if marks:
        layers.append(("sk", marks, width))
    return ("mask_solid", layers)


def plate(outer, marks="", *, field=None, holes="", trim=()):
    """A beveled silhouette, with open linework and a dithered relief variant."""
    details = [stroke(marks, 1.25)] if marks else []
    return {
        "line": [stroke(outer), *details, *trim],
        "solid": [cutout(outer, holes, marks)],
        "duotone": [
            ("fill", outer, 0.14), ("dither", field or outer),
            stroke(outer), *details, *trim,
        ],
    }


def trace(path, *, width=1.55):
    """Open control marks use a dim rail under the lit center in Duotone."""
    return {
        "line": [stroke(path, width)],
        "solid": [stroke(path, width + 1.0)],
        "duotone": [stroke(path, width + 1.7, 0.38), stroke(path, width)],
    }


def open_path(*points):
    return poly(points, close=False)


def plus_at(x, y, radius):
    return line_path(x - radius, y, x + radius, y) + line_path(x, y - radius, x, y + radius)


def build_all_silo():
    icons = build_silo_pilot()

    # Project folder with a recessed branch diagram on the face.
    folder = poly([(2.4, 4.4), (9.4, 4.4), (11.5, 6.6), (21.6, 6.6),
                   (21.6, 17.8), (19.6, 19.8), (2.4, 19.8)])
    pocket = chamfer_rect(3.5, 10.0, 17.0, 8.7, 1.2)
    folder_seam = line_path(2.5, 9.5, 21.5, 9.5)
    branch = open_path((12, 12.3), (12, 17.0), (17.2, 17.0), (18.4, 15.8), (18.4, 13.5))
    nodes = rect(11.05, 11.35, 1.9, 1.9) + rect(17.45, 12.55, 1.9, 1.9)
    marks = folder_seam + line_path(5.8, 13.8, 8.5, 13.8) + branch
    icons["folder-git-2"] = plate(folder, marks, field=pocket, holes=nodes, trim=[("fill", nodes)])

    # Files share a real folded corner. Their inset tells a transcript from source.
    page = poly([(5, 2.4), (14.2, 2.4), (19.6, 7.8), (19.6, 20),
                 (17.7, 21.8), (5, 21.8), (4, 20.8), (4, 3.4)])
    fold = open_path((14.2, 3.1), (14.2, 7.8), (19, 7.8))
    page_field = chamfer_rect(5.9, 9.8, 11.8, 10.2, 1.4)
    writing = (line_path(7.4, 11.1, 15.5, 11.1) + line_path(7.4, 14.1, 15.5, 14.1)
               + line_path(7.4, 17.1, 12.8, 17.1))
    code = (open_path((9.8, 11.3), (7.2, 14.2), (9.8, 17.2))
            + open_path((14.1, 11.3), (16.7, 14.2), (14.1, 17.2)))
    icons["file-text"] = plate(page, fold + writing, field=page_field)
    icons["file-code-2"] = plate(page, fold + code, field=page_field)

    console = chamfer_rect(2.5, 3.6, 19, 16.8, 2)
    top = line_path(2.8, 6.7, 21.2, 6.7)
    icons["rows-3"] = plate(console, top + line_path(2.9, 11.3, 21.1, 11.3)
                            + line_path(2.9, 16, 21.1, 16),
                            field=rect(3.5, 11.6, 16.5, 4.2),
                            trim=[("fill", rect(5.1, 8.1, 2.5, 1.3))])
    rail = rect(3.5, 7.0, 5.6, 12.0)
    icons["panel-left"] = plate(console, top + line_path(9.4, 6.7, 9.4, 20)
                                + line_path(5.1, 10.3, 7.3, 10.3)
                                + line_path(5.1, 13.4, 7.3, 13.4), field=rail)

    command = (
        open_path((8.1, 8.1), (5, 8.1), (3.2, 6.3), (3.2, 4.5), (4.5, 3.2), (6.3, 3.2),
                  (8.1, 5), (8.1, 19), (6.3, 20.8), (4.5, 20.8), (3.2, 19.5), (3.2, 17.7),
                  (5, 15.9), (19, 15.9), (20.8, 17.7), (20.8, 19.5), (19.5, 20.8), (17.7, 20.8),
                  (15.9, 19), (15.9, 5), (17.7, 3.2), (19.5, 3.2), (20.8, 4.5), (20.8, 6.3),
                  (19, 8.1), (8.1, 8.1))
    )
    icons["command"] = trace(command, width=1.35)

    tiles = [chamfer_rect(x, y, 7.1, 7.1, 1.2) for x in (3.5, 13.4) for y in (3.5, 13.4)]
    icons["layout-grid"] = {
        "line": [stroke(tile) for tile in tiles],
        "solid": [("fill", "".join(tiles))],
        "duotone": [("dither", tiles[0]), ("fill", tiles[3], 0.3), *[stroke(tile) for tile in tiles]],
    }
    icons["chevron-down"] = trace(open_path((5.3, 8.8), (12, 15.5), (18.7, 8.8)), width=1.7)
    icons["chevron-right"] = trace(open_path((8.8, 5.3), (15.5, 12), (8.8, 18.7)), width=1.7)
    corners = (open_path((3.8, 9.1), (3.8, 3.8), (9.1, 3.8))
               + open_path((14.9, 3.8), (20.2, 3.8), (20.2, 9.1))
               + open_path((3.8, 14.9), (3.8, 20.2), (9.1, 20.2))
               + open_path((14.9, 20.2), (20.2, 20.2), (20.2, 14.9)))
    icons["maximize-2"] = trace(corners, width=1.65)
    launch = (open_path((13, 5.5), (5.7, 5.5), (3.8, 7.4), (3.8, 18.3), (5.7, 20.2),
                        (16.6, 20.2), (18.5, 18.3), (18.5, 11))
              + open_path((14.2, 3.8), (20.2, 3.8), (20.2, 9.8)) + line_path(10.8, 13.2, 20.2, 3.8))
    icons["external-link"] = trace(launch)

    icons["plus"] = trace(plus_at(12, 12, 7), width=1.8)
    icons["x"] = trace(line_path(6, 6, 18, 18) + line_path(18, 6, 6, 18), width=1.75)
    refresh_arc = open_path((20, 8.6), (17.7, 5.4), (14.5, 3.8), (8.6, 3.8), (4.4, 8),
                            (4.4, 15.6), (8.6, 19.8), (15.4, 19.8), (19.3, 15.9))
    refresh_arrow = open_path((16.1, 9.1), (20.0, 9.1), (20.0, 4.9))
    icons["rotate-cw"] = trace(refresh_arc + refresh_arrow)

    tray = open_path((3.5, 14.7), (3.5, 18.6), (5.5, 20.6), (18.5, 20.6), (20.5, 18.6), (20.5, 14.7))
    down = line_path(12, 3.4, 12, 14.8) + open_path((7.9, 10.7), (12, 14.8), (16.1, 10.7))
    up = line_path(12, 14.8, 12, 3.4) + open_path((7.9, 7.5), (12, 3.4), (16.1, 7.5))
    for name, arrow in [("download", down), ("upload", up)]:
        icons[name] = {
            "line": [stroke(tray), stroke(arrow, 1.6)],
            "solid": [stroke(tray, 2.1), stroke(arrow, 2.45)],
            "duotone": [("dither", chamfer_rect(4.2, 16.5, 15.6, 3.6, 1.1)), stroke(tray), stroke(arrow, 1.65)],
        }

    sheet = chamfer_rect(8, 7.3, 12.3, 13.4, 1.7)
    rear = open_path((15.1, 3.8), (5.5, 3.8), (3.8, 5.5), (3.8, 15.3), (5.2, 16.7))
    marks = line_path(11.2, 12, 16.6, 12) + line_path(11.2, 15.4, 15.5, 15.4)
    icons["copy"] = plate(sheet, marks, trim=[stroke(rear)])
    icons["copy"]["solid"].insert(0, stroke(rear, 1.9))

    pencil = poly([(4, 15.4), (15.3, 4.1), (17.6, 4.1), (20, 6.5), (20, 8.8),
                   (8.8, 20), (3.7, 20.4)])
    pencil_cut = line_path(13.7, 6, 18.6, 10.9) + line_path(4.7, 15.3, 8.7, 19.3)
    pencil_field = poly([(7.4, 13.7), (13.2, 7.9), (16, 10.7), (10.2, 16.5)])
    icons["pencil"] = plate(pencil, pencil_cut, field=pencil_field)

    bin_body = poly([(5.8, 8.3), (18.2, 8.3), (17.4, 19.3), (15.8, 21.0), (8.2, 21.0), (6.6, 19.3)])
    lid = line_path(4.3, 5.9, 19.7, 5.9) + open_path((9.3, 5.9), (9.3, 3.5), (14.7, 3.5), (14.7, 5.9))
    slots = line_path(10, 11.2, 10.3, 17.9) + line_path(14, 11.2, 13.7, 17.9)
    icons["trash-2"] = plate(bin_body, slots, trim=[stroke(lid)])
    icons["trash-2"]["solid"].append(stroke(lid, 1.9))

    shield = poly([(12, 2.2), (20.4, 5.4), (20.4, 13.2), (12, 21.8), (3.6, 13.2), (3.6, 5.4)])
    shield_in = poly([(12, 4.6), (18.2, 7), (18.2, 12.6), (12, 19), (5.8, 12.6), (5.8, 7)])
    exclamation = rect(11.1, 7.6, 1.8, 5.4) + rect(11, 14.6, 2, 2)
    icons["shield-alert"] = plate(shield, field=shield_in, holes=exclamation,
                                  trim=[stroke(shield_in, 0.85, 0.6), ("fill", exclamation)])
    help_outline = octagon(12, 12, 8.5)
    help_mark = open_path((9.1, 9.6), (9.1, 8.4), (10.5, 7), (13, 7), (14.6, 8.6),
                          (14.6, 10.2), (12, 12.5), (12, 13.5))
    help_dot = rect(11.1, 15.2, 1.8, 1.8)
    icons["circle-help"] = plate(help_outline, help_mark, field=octagon(12, 12, 7), holes=help_dot,
                                 trim=[("fill", help_dot)])
    icons["check"] = trace(open_path((4.4, 12.7), (9.1, 17.4), (19.8, 6.6)), width=1.9)

    clock = octagon(12, 12, 8.5)
    hands = open_path((12, 7.2), (12, 12.2), (15.3, 14.2))
    ticks = rect(11.4, 4.6, 1.2, 1.2) + rect(18.2, 11.4, 1.2, 1.2) + rect(11.4, 18.2, 1.2, 1.2)
    dial_field = poly([(12, 12), (6.5, 5.3), (8.5, 3.8), (15.5, 3.8), (18.4, 6.5)])
    icons["clock"] = plate(clock, hands, field=dial_field, holes=ticks, trim=[("fill", ticks)])

    lock_body = chamfer_rect(5.6, 10, 12.8, 10.5, 1.6)
    shackle = open_path((8.2, 10), (8.2, 6.5), (10.1, 4.6), (13.9, 4.6), (15.8, 6.5), (15.8, 10))
    keyhole = chamfer_rect(10.85, 13.35, 2.3, 2.3, 0.45) + rect(11.45, 15.7, 1.1, 2)
    icons["lock"] = plate(lock_body, holes=keyhole, trim=[stroke(shackle), ("fill", keyhole)])
    icons["lock"]["solid"].insert(0, stroke(shackle, 2.05))

    bell = poly([(5, 17.2), (5, 15.8), (6.5, 14.3), (6.5, 8.4), (9.4, 5.5),
                 (14.6, 5.5), (17.5, 8.4), (17.5, 14.3), (19, 15.8), (19, 17.2)])
    bell_pin = line_path(12, 3.6, 12, 5.3)
    clapper = open_path((9.7, 19.2), (10.8, 20.3), (13.2, 20.3), (14.3, 19.2))
    bell_trim = line_path(7.4, 13.9, 7.4, 9.1) + line_path(7.4, 9.1, 9.8, 6.7)
    icons["bell"] = plate(bell, bell_trim, trim=[stroke(bell_pin), stroke(clapper)])
    icons["bell"]["solid"].extend([stroke(bell_pin, 1.8), stroke(clapper, 1.8)])

    pulse = open_path((3, 13), (7, 13), (9.2, 7.1), (12, 17.5), (15, 10.5), (17, 13), (21, 13))
    icons["activity"] = trace(pulse, width=1.55)
    history_ring = open_path((4.2, 8.3), (7.6, 4.2), (15.4, 4.2), (19.8, 8.6),
                             (19.8, 15.4), (15.4, 19.8), (8.6, 19.8), (5.1, 16.3))
    history_arrow = open_path((4.2, 4.2), (4.2, 9.2), (9.2, 9.2))
    history_hand = open_path((12, 8), (12, 12.5), (15.1, 14.5))
    icons["history"] = {
        "line": [stroke(history_ring + history_arrow), stroke(history_hand, 1.25)],
        "solid": [stroke(history_ring + history_arrow, 2.15), stroke(history_hand, 1.8)],
        "duotone": [("dither", octagon(12, 12, 6.3)), stroke(history_ring + history_arrow),
                    stroke(history_hand, 1.45)],
    }

    message = poly([(5, 4.2), (19, 4.2), (21, 6.2), (21, 14.8), (19, 16.8), (10, 16.8),
                    (5.7, 20.6), (5.7, 16.8), (3, 14.1), (3, 6.2)])
    messages = line_path(7, 9.1, 17, 9.1) + line_path(7, 12.2, 14, 12.2)
    icons["message-square-text"] = plate(message, messages, field=chamfer_rect(5, 6.3, 14, 8, 1.3))

    left_leaf = poly([(3.2, 5.4), (9.7, 5.4), (12, 7.8), (12, 19), (9.7, 16.6), (3.2, 16.6)])
    right_leaf = poly([(12, 7.8), (14.3, 5.4), (20.8, 5.4), (20.8, 16.6), (14.3, 16.6), (12, 19)])
    indexes = line_path(5.8, 9.7, 8.9, 9.7) + line_path(5.8, 12.8, 8.9, 12.8)
    skill_cross = plus_at(16.4, 10.8, 1.7)
    icons["skill"] = {
        "line": [stroke(left_leaf + right_leaf), stroke(indexes + skill_cross, 1.2)],
        "solid": [cutout(left_leaf + right_leaf, marks=indexes + skill_cross + line_path(12, 7.8, 12, 19))],
        "duotone": [("dither", left_leaf), ("fill", right_leaf, 0.25),
                    stroke(left_leaf + right_leaf), stroke(indexes + skill_cross, 1.25)],
    }

    connector = open_path((3.8, 11.4), (11.2, 4), (14.0, 4), (16, 6), (16, 8.6), (8.9, 15.7),
                          (8.9, 18.4), (11, 20.5), (13.7, 20.5), (20.2, 14))
    connector_return = open_path((6.3, 13.9), (13.8, 6.4), (16.6, 6.4), (18.6, 8.4), (18.6, 11.1),
                                 (12.4, 17.3))
    icons["mcp"] = trace(connector + connector_return, width=1.3)

    plug_body = poly([(6.5, 8.6), (17.5, 8.6), (17.5, 13), (14.6, 15.9), (9.4, 15.9), (6.5, 13)])
    prongs = line_path(9, 4.1, 9, 8.6) + line_path(15, 4.1, 15, 8.6)
    cable = open_path((12.1, 16), (12.1, 18.1), (10.3, 19.9), (7, 19.9))
    pins = line_path(5.2, 8.6, 18.8, 8.6) + prongs + cable
    icons["plug"] = plate(plug_body, line_path(9.1, 11.9, 14.9, 11.9), trim=[stroke(pins)])
    icons["plug"]["solid"].append(stroke(pins, 1.9))

    drive = poly([(5.7, 5), (18.3, 5), (21, 11.1), (21, 17.6), (19.4, 19.2),
                  (4.6, 19.2), (3, 17.6), (3, 11.1)])
    front = chamfer_rect(3.8, 11.3, 16.4, 7.1, 1.4)
    ports = rect(6.1, 14.1, 3.6, 1.8) + rect(16.2, 14.1, 1.8, 1.8)
    icons["hard-drive"] = plate(drive, line_path(3.7, 11.4, 20.3, 11.4), field=front,
                                 holes=ports, trim=[("fill", ports)])

    swatch = poly([(5.1, 3.5), (11.9, 3.5), (13.5, 5.1), (13.5, 17.6), (10.8, 20.3),
                   (6.2, 20.3), (3.5, 17.6), (3.5, 5.1)])
    fan = open_path((13.7, 6.0), (16.6, 4.9), (20.6, 9.4), (20.6, 11), (13.8, 17.5))
    ink_rows = line_path(6.4, 7.2, 10.6, 7.2) + line_path(6.4, 10.6, 10.6, 10.6)
    hole = rect(7.7, 15.9, 1.8, 1.8)
    icons["swatch-book"] = plate(swatch, ink_rows, holes=hole, trim=[stroke(fan), ("fill", hole)])
    icons["swatch-book"]["solid"].insert(0, stroke(fan, 2.1))

    type_mark = (line_path(5.5, 5.7, 18.5, 5.7) + line_path(12, 5.7, 12, 18.7)
                 + line_path(9.2, 18.7, 14.8, 18.7) + line_path(5.5, 5.7, 5.5, 7.8)
                 + line_path(18.5, 5.7, 18.5, 7.8))
    icons["type"] = trace(type_mark)

    deck = poly([(12, 3.8), (20.5, 8.1), (20.5, 9.1), (12, 13.4), (3.5, 9.1), (3.5, 8.1)])
    tiers = (open_path((3.5, 12.9), (12, 17.2), (20.5, 12.9))
             + open_path((3.5, 16.8), (12, 21.1), (20.5, 16.8)))
    icons["layers"] = plate(deck, field=deck, trim=[stroke(tiers)])
    icons["layers"]["solid"].append(stroke(tiers, 2.0))

    pointer = poly([(5.2, 3.4), (19.8, 13.9), (13.5, 14.6), (16, 19.2),
                    (13, 20.8), (10.3, 16.2), (5.5, 19)])
    pointer_trim = open_path((7.3, 7.1), (14.6, 12.7), (10.2, 13.4))
    icons["mouse-pointer"] = plate(pointer, pointer_trim)

    rails = line_path(4, 6.2, 20, 6.2) + line_path(4, 12, 20, 12) + line_path(4, 17.8, 20, 17.8)
    sliders = [chamfer_rect(x - 1.8, y - 1.9, 3.6, 3.8, 0.6)
               for x, y in [(8.5, 6.2), (15.5, 12), (10.5, 17.8)]]
    slots = "".join(rect(x - 2, y - 0.7, 4, 1.4) for x, y in [(8.5, 6.2), (15.5, 12), (10.5, 17.8)])
    icons["sliders-horizontal"] = {
        "line": [("mask_solid", [("s", rails, 1.25), ("k", slots)]), *[stroke(slider, 1.3) for slider in sliders]],
        "solid": [stroke(rails, 1.8), ("fill", "".join(sliders))],
        "duotone": [stroke(rails, 1.1, 0.6), *[("dither", slider) for slider in sliders],
                    *[stroke(slider, 1.35) for slider in sliders]],
    }

    play = poly([(6, 4.5), (7.8, 4.5), (19.6, 11.1), (19.6, 12.9), (7.8, 19.5), (6, 19.5)])
    icons["play"] = plate(play, holes=poly([(9.5, 9), (14.7, 12), (9.5, 15)]))
    stop = chamfer_rect(5.2, 5.2, 13.6, 13.6, 1.8)
    icons["square"] = plate(stop, field=chamfer_rect(7.5, 7.5, 9, 9, 1.2))

    outgoing = chamfer_rect(3.3, 4.2, 7.2, 6.4, 1.2)
    incoming = chamfer_rect(13.5, 13.4, 7.2, 6.4, 1.2)
    handoff = open_path((10.5, 7.4), (15, 7.4), (17.1, 9.6), (17.1, 12.8))
    handoff += open_path((14.9, 10.6), (17.1, 12.8), (19.3, 10.6))
    ports = rect(6.05, 6.55, 1.7, 1.7) + rect(16.25, 15.75, 1.7, 1.7)
    icons["workflow"] = {
        "line": [stroke(outgoing + incoming + handoff), ("fill", ports)],
        "solid": [cutout(outgoing + incoming, ports), stroke(handoff, 1.8)],
        "duotone": [("dither", outgoing), ("fill", incoming, 0.3),
                    stroke(outgoing + incoming + handoff), ("fill", ports)],
    }

    # A profile in front of the next register. Two wide eyes survive small title keys.
    face = chamfer_rect(3, 7.5, 18, 13, 2)
    eyes = rect(7.4, 11.8, 2.6, 4.4) + rect(14, 11.8, 2.6, 4.4)
    stack = open_path((5.2, 5.2), (6.6, 3.8), (17.4, 3.8), (18.8, 5.2))
    icons["agents"] = {
        "line": [stroke(stack + face), ("fill", eyes)],
        "solid": [stroke(stack, 1.9), cutout(face, eyes)],
        "duotone": [("dither", face), stroke(stack, 1.55, 0.72), stroke(face), ("fill", eyes)],
    }
    # The inclined columns end on the square caps of the register keys.
    bars = line_path(4, 8.6, 21, 8.6) + line_path(3, 15.4, 20, 15.4)
    rails = line_path(10, 3.2, 6.6, 20.8) + line_path(17.4, 3.2, 14, 20.8)
    icons["channels"] = {
        "line": [stroke(rails + bars, 1.65)],
        "solid": [stroke(rails + bars, 2.55)],
        "duotone": [stroke(rails, 3.6, 0.34), stroke(rails, 1.7), stroke(bars, 1.9)],
    }
    # The lead sits on a centred bus with a separate branch for each worker.
    lead = chamfer_rect(8.6, 2.7, 6.8, 5.7, 1.4)
    workers = chamfer_rect(2.9, 15.6, 6.1, 5.7, 1.4) + chamfer_rect(15, 15.6, 6.1, 5.7, 1.4)
    bus = open_path((5.95, 15.6), (5.95, 12), (18.05, 12), (18.05, 15.6)) + line_path(12, 8.4, 12, 12)
    icons["agent-activity"] = {
        "line": [stroke(lead + workers + bus)],
        "solid": [stroke(bus, 1.95), ("fill", lead + workers)],
        "duotone": [("fill", lead), ("dither", workers), stroke(workers + bus, 1.5)],
    }
    # Square-ended audio traces repeat the chamfer on the handset.
    receiver = poly([(3, 5.5), (5.5, 3), (8.4, 3), (10, 8.1), (7.8, 10.3), (13.7, 16.2),
                     (15.9, 14), (21, 15.6), (21, 18.5), (18.5, 21), (14.4, 21),
                     (10.1, 18.9), (5.1, 13.9), (3, 9.6)])
    inner = open_path((13.2, 7.5), (14.5, 7.5), (16.5, 9.5), (16.5, 10.8))
    outer = open_path((13.2, 3.5), (16.2, 3.5), (20.5, 7.8), (20.5, 10.8))
    icons["local-call"] = {
        "line": [stroke(receiver + inner + outer)],
        "solid": [("fill", receiver), stroke(inner + outer, 2)],
        "duotone": [("dither", receiver), stroke(receiver + inner, 1.55), stroke(outer, 1.55, 0.7)],
    }

    # The speaker is a register key with square wavefronts. Muted, the fronts give way to a cross.
    horn = poly([(2.6, 8.6), (6.8, 8.6), (12.2, 3.8), (12.2, 20.2), (6.8, 15.4), (2.6, 15.4)])
    near = open_path((15, 8.6), (16.6, 10.2), (16.6, 13.8), (15, 15.4))
    far = open_path((17.8, 5.2), (21, 8.4), (21, 15.6), (17.8, 18.8))
    cross = line_path(15.2, 9, 21.2, 15) + line_path(21.2, 9, 15.2, 15)
    icons["volume-2"] = {
        "line": [stroke(horn + near + far)],
        "solid": [("fill", horn), stroke(near + far, 2)],
        "duotone": [("dither", horn), stroke(horn + near, 1.55), stroke(far, 1.55, 0.7)],
    }
    icons["volume-x"] = {
        "line": [stroke(horn + cross)],
        "solid": [("fill", horn), stroke(cross, 2.1)],
        "duotone": [("dither", horn), stroke(horn + cross, 1.6)],
    }
    # A chamfered capsule in an open yoke. Muted, its grille empties and a cross stands beside it.
    capsule = chamfer_rect(8.4, 2.6, 7.2, 11.6, 1.8)
    slots = line_path(10.4, 6.4, 13.6, 6.4) + line_path(10.4, 9.2, 13.6, 9.2)
    yoke = open_path((4.6, 10.6), (4.6, 14), (8, 17.4), (16, 17.4), (19.4, 14), (19.4, 10.6)) + line_path(12, 17.4, 12, 21.2) + line_path(8, 21.2, 16, 21.2)
    strike = line_path(3.4, 3.4, 20.6, 20.6)
    icons["mic"] = {
        "line": [stroke(capsule + yoke), stroke(slots, 0.85)],
        "solid": [stroke(yoke, 1.95), cutout(capsule, rect(10.2, 5.8, 3.6, 1.2) + rect(10.2, 8.6, 3.6, 1.2))],
        "duotone": [("dither", capsule), stroke(capsule + yoke, 1.55), stroke(slots, 1)],
    }
    icons["mic-off"] = {
        "line": [stroke(capsule + yoke, 1.2, 0.5), stroke(strike, 1.9)],
        "solid": [stroke(yoke + capsule, 1.6, 0.5), stroke(strike, 2.5)],
        "duotone": [("dither", capsule), stroke(yoke + capsule, 1.2, 0.5), stroke(strike, 2.1)],
    }

    if icons.keys() != set(ALL_ICONS):
        raise ValueError(f"One Silo inventory differs: {set(ALL_ICONS) ^ icons.keys()}")
    return icons
