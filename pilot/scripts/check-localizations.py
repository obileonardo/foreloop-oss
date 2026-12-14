#!/usr/bin/env python3
"""Check the shipped tables and literal Swift lookups on the build Mac."""
import json
from pathlib import Path
import re
import subprocess

root = Path(__file__).resolve().parents[1]


def read_table(language):
    path = root / "Localization" / f"{language}.lproj" / "Localizable.strings"
    table = json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", path]))
    # A duplicate key would be silently collapsed by plutil.
    lines = path.read_text(encoding="utf-8").splitlines()
    if len(table) != sum(line.lstrip().startswith('"') for line in lines):
        raise SystemExit(f"{language} has duplicate keys or a malformed line")
    return table


source = read_table("en")
for key, value in source.items():
    if key != value:
        raise SystemExit(f"English fallback differs for {key!r}")
for locale in ("zh-Hans", "fr", "es"):
    catalog = read_table(locale)
    if catalog.keys() != source.keys():
        raise SystemExit(f"{locale} has mismatched keys {catalog.keys() ^ source.keys()}")
    for key, value in catalog.items():
        if not value.strip() or re.findall(r"%.", key) != re.findall(r"%.", value):
            raise SystemExit(f"{locale} has a missing value or invalid substitution for {key!r}")

lookup = re.compile(r'InterfaceLanguage\.(?:text|format)\("([^"\\]+)"')
for swift in (root / "Sources" / "ForeloopPilot").glob("*.swift"):
    missing = set(lookup.findall(swift.read_text(encoding="utf-8"))) - source.keys()
    if missing:
        raise SystemExit(f"{swift.name} needs translation entries for {sorted(missing)}")
print(f"{len(source)} keys in each of four tables. Literal lookups and placeholders match.")
