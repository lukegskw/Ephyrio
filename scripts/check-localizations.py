#!/usr/bin/env python3
"""Validate catalog coverage/format arguments, optionally against compiler-emitted .stringsdata."""
import argparse
from collections import Counter
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
LANGUAGES = {"en", "pt-BR", "es", "de", "fr", "it"}
FORMAT = re.compile(r"%(?:\d+\$)?(?:ll|l)?[@dif]")


def units(value):
    if "stringUnit" in value:
        yield value["stringUnit"]
    for variants in value.get("variations", {}).values():
        for variant in variants.values():
            yield from units(variant)


def check():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--extracted-dir", type=Path)
    args = parser.parse_args()
    errors = []
    main = None
    total = 0
    for path in sorted((ROOT / "Shared/Resources").glob("*.xcstrings")):
        catalog = json.loads(path.read_text())
        if catalog["sourceLanguage"] != "en":
            errors.append(f"{path.name}: source language must be en")
        if path.stem == "Localizable":
            main = catalog["strings"]
        for key, entry in catalog["strings"].items():
            if entry.get("shouldTranslate") is False:
                if path.stem == "InfoPlist":
                    errors.append(f"{path.name}: {key!r}: shouldTranslate=false is disallowed in InfoPlist")
                continue
            total += 1
            localized = entry.get("localizations", {})
            if set(localized) != LANGUAGES:
                errors.append(f"{path.name}: {key!r}: incomplete language coverage")
            # InfoPlist keys are identifiers; the English value supplies their format contract.
            english = list(units(localized.get("en", {})))
            if path.stem != "Localizable" and not english:
                errors.append(f"{path.name}: {key!r}: missing English source value")
                continue
            source = key if path.stem == "Localizable" else english[0]["value"]
            expected = Counter(FORMAT.findall(source))
            for language, value in localized.items():
                plural = value.get("variations", {}).get("plural")
                if plural is not None and not {"one", "other"}.issubset(plural):
                    errors.append(f"{key!r}/{language}: missing singular or plural")
                values = list(units(value))
                if not values:
                    errors.append(f"{key!r}/{language}: no translation")
                for unit in values:
                    if not unit.get("value") or unit.get("state") != "translated":
                        errors.append(f"{key!r}/{language}: incomplete translation")
                    if Counter(FORMAT.findall(unit.get("value", ""))) != expected:
                        errors.append(f"{key!r}/{language}: format arguments differ")
        print(f"{path.name}: {len(catalog['strings'])} keys")
    if main is None:
        errors.append("Missing Localizable.xcstrings")
    if args.extracted_dir:
        emitted = list(args.extracted_dir.rglob("*.stringsdata"))
        if not emitted:
            errors.append("No compiler extraction files found")
        for path in emitted:
            data = json.loads(path.read_text())
            for item in data.get("tables", {}).get("Localizable", []):
                if item["key"] not in (main or {}):
                    errors.append(f"{Path(data['source']).name}: missing key {item['key']!r}")
    if errors:
        raise SystemExit("\n".join(sorted(set(errors))))
    print(f"Validated {total} translated keys in {len(LANGUAGES)} languages.")


if __name__ == "__main__":
    check()
