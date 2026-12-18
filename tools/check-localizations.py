#!/usr/bin/env python3
"""Fails when a string of a catalog has no French translation."""

import json
import pathlib
import sys

root = pathlib.Path(__file__).resolve().parent.parent / "apple"
missing = []
for catalog in sorted(root.glob("*/*.xcstrings")):
    for key, entry in json.loads(catalog.read_text())["strings"].items():
        if entry.get("shouldTranslate") is False:
            continue
        unit = entry.get("localizations", {}).get("fr", {}).get("stringUnit", {})
        if unit.get("state") != "translated" or not unit.get("value"):
            missing.append(f"{catalog.relative_to(root)}: {key!r}")

if missing:
    sys.exit("Missing French translations:\n" + "\n".join(missing))
