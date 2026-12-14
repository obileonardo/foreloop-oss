#!/usr/bin/env python3
"""Generate the D-054 UI glyph masters for Severance and One Silo.

Run from any directory with Python 3. From pilot/, render each layout with
swift scripts/make-glyphs.swift --subdir <layout> scripts/icon/layout-glyphs/<layout>.
The renderer reads the icon inventory from the generated manifest.
"""

import json
from pathlib import Path

from icon_engine import ALL_ICONS, emit_severance_svg, emit_silo_svg
from icons_severance import build_all_severance
from icons_silo import build_all_silo


OUTPUT = Path(__file__).resolve().parent / "icon" / "layout-glyphs"
VARIANTS = ("line", "solid", "duotone", "framed")


def main():
    severance = build_all_severance()
    silo = build_all_silo()
    for layout in ("severance", "silo"):
        for variant in VARIANTS:
            directory = OUTPUT / layout / variant
            directory.mkdir(parents=True, exist_ok=True)
            framed = variant == "framed"
            mode = "duotone" if framed else variant
            for name in ALL_ICONS:
                if layout == "severance":
                    svg = emit_severance_svg(severance[name][mode], framed=framed)
                else:
                    svg = emit_silo_svg(silo[name][mode], mask_prefix=f"{variant}-{name}",
                                        framed=framed, size_px=120)
                (directory / f"{name}.svg").write_text(svg, encoding="utf-8")

    manifest = {"icons": ALL_ICONS, "variants": VARIANTS, "layouts": ["severance", "silo"]}
    (OUTPUT / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Generated {len(ALL_ICONS)} masters per style and layout in {OUTPUT}")


if __name__ == "__main__":
    main()
