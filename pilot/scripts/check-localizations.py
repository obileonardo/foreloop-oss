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
# The shared components look their words up themselves, so a key handed to one needs an entry too.
component = re.compile(r"\b(?:WorkspaceButton|WorkspaceIconButton|WorkspaceMenuButton|WorkspaceDisclosure|WorkspaceField|WorkspaceEditor"
                       r"|WorkspaceSearchField|WorkspacePicker|WorkspaceEmpty|WorkspaceProgress|WorkspacePage|WorkspaceDialog|WorkspaceTabs"
                       r"|SectionHeader|SectionTitle|PageTitle|FieldLabel|DialogHeader|SheetFrame|SheetSection|SheetList|SheetNote|SheetStatus"
                       r"|SettingsGroup|SettingSwitch|LayoutEmptyState|workspaceHelp)\(")
literal = re.compile(r'(\w+: )?"((?:[^"\\]|\\.)*)"')


def component_keys(text):
    for call in component.finditer(text):
        depth, end, quoted = 1, call.end(), False
        while depth and end < len(text):
            letter = text[end]
            if letter == '"' and text[end - 1] != "\\":
                quoted = not quoted
            elif not quoted:
                depth += (letter in "([{") - (letter in ")]}")
            end += 1
        for label, words in literal.findall(text[call.end():end]):
            if label not in ("identifier: ", "shortcut: ", "help: ") and "\\" not in words and re.search(r"[A-Z!]", words):
                yield words


untranslated = {}
for swift in (root / "Sources" / "ForeloopPilot").glob("*.swift"):
    text = swift.read_text(encoding="utf-8")
    keys = set(lookup.findall(text))
    if swift.name != "ComponentSheet.swift" and not swift.name.endswith("Probe.swift"):
        keys.update(component_keys(text))
    missing = keys - source.keys()
    if missing:
        untranslated[swift.name] = sorted(missing)
# Words kept in a catalogue and looked up where they are drawn.
for path, field in (("ForeloopCore/SpaceDefinition.swift", "summary"), ("ForeloopPilot/CLIInstallPlan.swift", "source")):
    text = (root / "Sources" / path).read_text(encoding="utf-8")
    missing = set(re.findall(rf'\b{field}: "([^"\\]+)"', text)) - source.keys()
    if missing:
        untranslated[path] = sorted(missing)
if untranslated:
    raise SystemExit("\n".join(f"{name} needs translation entries for {keys}" for name, keys in sorted(untranslated.items())))
print(f"{len(source)} keys in each of four tables. Literal lookups and placeholders match.")
