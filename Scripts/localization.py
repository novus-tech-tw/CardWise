#!/usr/bin/env python3
"""Keep the String Catalogs and the store listing complete in every shipped language.

    check [--stringsdata DIR]   fail on any missing/stale/mismatched translation
    missing [--out FILE]        dump strings that still need a translation
    apply FILE [FILE ...]       merge {catalog: {key: {lang: text}}} JSON into the catalogs

`check --stringsdata DIR` also compares the catalogs with the strings the Swift compiler
extracted during a build (DIR is the DerivedData directory), so a string added in code
without a catalog entry fails too. See Scripts/README.md.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE_LANGUAGE = "en"
LANGUAGES = ["zh-Hant", "zh-Hans", "ja", "ko", "es", "id", "ms", "vi", "th", "ru", "kk", "uz", "ar"]

# catalog path -> (build target, strings table) it is synced from; None for hand-written ones.
CATALOGS: dict[str, tuple[str, str] | None] = {
    "CardWise/Resources/Localizable.xcstrings": ("CardWise", "Localizable"),
    "CardWise/Resources/AppShortcuts.xcstrings": ("CardWise", "AppShortcuts"),
    "CardWise/Resources/InfoPlist.xcstrings": None,
    "CardWiseWidget/Localizable.xcstrings": ("CardWiseWidget", "Localizable"),
}

STORE_LISTING = "AppStore/store-listing.json"
STORE_LOCALES = ["en-US", "zh-Hant", "zh-Hans", "ja", "ko", "es-ES", "es-MX", "id", "ms", "vi", "th", "ru", "ar-SA"]
STORE_LIMITS = {"name": 30, "subtitle": 30, "keywords": 100, "promotionalText": 170, "description": 4000}

# printf-style specifiers (optionally positional) and App Shortcuts `${name}` tokens.
SPECIFIER = re.compile(r"%(?:(\d+)\$)?[-+0#]*\d*(?:\.\d+)?(lld|llu|ld|lu|lf|[d@fusi])|(\$\{[A-Za-z]+\})")


def placeholders(text: str) -> Counter:
    """Multiset of (position, type) so reordering with %1$@ / %2$lld still matches."""
    found: Counter = Counter()
    index = 0
    for match in SPECIFIER.finditer(text.replace("%%", "")):
        if match.group(3):
            found[match.group(3)] += 1
            continue
        index += 1
        found[(int(match.group(1)) if match.group(1) else index, match.group(2))] += 1
    return found


def load(path: str) -> dict:
    return json.loads((ROOT / path).read_text(encoding="utf-8"))


def save(path: str, catalog: dict) -> None:
    # Same layout Xcode writes, so opening the catalog in Xcode produces no diff noise.
    text = json.dumps(catalog, ensure_ascii=False, indent=2, sort_keys=True, separators=(",", " : "))
    (ROOT / path).write_text(text, encoding="utf-8")


def values(entry: dict, language: str) -> list[str] | None:
    """All texts of a localization (App Shortcuts phrases can carry several), or None."""
    localization = entry.get("localizations", {}).get(language)
    if not localization:
        return None
    if "stringUnit" in localization:
        unit = localization["stringUnit"]
        return [unit.get("value", "")] if unit.get("state") == "translated" else None
    if "stringSet" in localization:
        unit = localization["stringSet"]
        return list(unit.get("values", [])) if unit.get("state") == "translated" else None
    return None


def source_text(key: str, entry: dict) -> str:
    own = entry.get("localizations", {}).get(SOURCE_LANGUAGE, {}).get("stringUnit", {}).get("value")
    return own if own is not None else key


def translatable(entry: dict) -> bool:
    return entry.get("shouldTranslate", True)


def check_catalog(path: str) -> list[str]:
    problems = []
    for key, entry in load(path)["strings"].items():
        if entry.get("extractionState") == "stale":
            problems.append(f"{path}: {key!r} is no longer used in code (stale)")
        if not translatable(entry):
            continue
        expected = placeholders(source_text(key, entry))
        for language in LANGUAGES:
            texts = values(entry, language)
            if not texts or not all(text.strip() for text in texts):
                problems.append(f"{path}: {key!r} has no {language} translation")
                continue
            for text in texts:
                if placeholders(text) != expected:
                    problems.append(f"{path}: {key!r} [{language}] placeholders differ from the source: {text!r}")
    return problems


def extracted_keys(stringsdata: Path) -> dict[tuple[str, str], set[str]]:
    """Keys per (target, table) that the compiler extracted, skipping deleted sources."""
    keys: dict[tuple[str, str], set[str]] = {}
    for file in stringsdata.rglob("*.stringsdata"):
        builds = [part[:-6] for part in file.parts if part.endswith(".build")]
        target = builds[-1] if builds and builds[-1] in {"CardWise", "CardWiseWidget"} else None
        if target is None:
            continue
        data = json.loads(file.read_text(encoding="utf-8"))
        source = data.get("source", "")
        # Ignore leftovers from deleted files and from other checkouts sharing DerivedData.
        if source.startswith("/") and not (Path(source).exists() and ROOT in Path(source).resolve().parents):
            continue
        for table, entries in data.get("tables", {}).items():
            keys.setdefault((target, table), set()).update(entry["key"] for entry in entries)
    return keys


def check_extraction(stringsdata: Path) -> list[str]:
    extracted = extracted_keys(stringsdata)
    if not extracted:
        return [f"no .stringsdata found under {stringsdata}; build with SWIFT_EMIT_LOC_STRINGS=YES first"]
    problems = []
    for path, origin in CATALOGS.items():
        if origin is None:
            continue
        in_code = extracted.get(origin, set())
        in_catalog = set(load(path)["strings"])
        problems += [f"{path}: {key!r} is used in code but missing from the catalog" for key in sorted(in_code - in_catalog)]
        problems += [f"{path}: {key!r} is in the catalog but no longer used in code" for key in sorted(in_catalog - in_code)]
    return problems


def check_store_listing() -> list[str]:
    listing = load(STORE_LISTING)["locales"]
    problems = [f"{STORE_LISTING}: locale {locale} is missing" for locale in STORE_LOCALES if locale not in listing]
    problems += [f"{STORE_LISTING}: unexpected locale {locale}" for locale in listing if locale not in STORE_LOCALES]
    for locale, fields in listing.items():
        for field, limit in STORE_LIMITS.items():
            text = fields.get(field, "")
            if not text.strip():
                problems.append(f"{STORE_LISTING}: {locale}.{field} is empty")
            elif len(text) > limit:
                problems.append(f"{STORE_LISTING}: {locale}.{field} is {len(text)} characters (limit {limit})")
        keywords = fields.get("keywords", "")
        if ", " in keywords or " ," in keywords or "，" in keywords or "、" in keywords:
            problems.append(f"{STORE_LISTING}: {locale}.keywords must be separated by plain commas without spaces")
    return problems


def run_check(stringsdata: str | None) -> int:
    problems = [problem for path in CATALOGS for problem in check_catalog(path)]
    problems += check_store_listing()
    if stringsdata:
        problems += check_extraction(Path(stringsdata).expanduser())
    for problem in problems:
        print(problem)
    total = sum(len(load(path)["strings"]) for path in CATALOGS)
    print(f"{len(problems)} problem(s); {total} strings x {len(LANGUAGES) + 1} languages; {len(STORE_LOCALES)} store locales")
    return 1 if problems else 0


def run_missing(out: str | None) -> int:
    result: dict = {}
    for path in CATALOGS:
        for key, entry in sorted(load(path)["strings"].items()):
            if not translatable(entry):
                continue
            absent = [language for language in LANGUAGES if not values(entry, language)]
            if absent:
                result.setdefault(path, {})[key] = {"source": source_text(key, entry), "comment": entry.get("comment", ""), "missing": absent}
    text = json.dumps(result, ensure_ascii=False, indent=1)
    if out:
        Path(out).write_text(text, encoding="utf-8")
    else:
        print(text)
    return 0


def run_apply(files: list[str]) -> int:
    rejected = 0
    for file in files:
        for path, translations in json.loads(Path(file).read_text(encoding="utf-8")).items():
            catalog = load(path)
            for key, by_language in translations.items():
                entry = catalog["strings"].get(key)
                if entry is None:
                    print(f"{file}: {path} has no key {key!r}")
                    rejected += 1
                    continue
                expected = placeholders(source_text(key, entry))
                for language, text in by_language.items():
                    texts = text if isinstance(text, list) else [text]
                    if language not in LANGUAGES or not all(t.strip() and placeholders(t) == expected for t in texts):
                        print(f"{file}: rejected {path} {key!r} [{language}]: {text!r}")
                        rejected += 1
                        continue
                    unit = {"state": "translated", "values": texts} if isinstance(text, list) else {"state": "translated", "value": text}
                    entry.setdefault("localizations", {})[language] = {"stringSet" if isinstance(text, list) else "stringUnit": unit}
            save(path, catalog)
    print(f"{rejected} rejected")
    return 1 if rejected else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    check = commands.add_parser("check")
    check.add_argument("--stringsdata")
    missing = commands.add_parser("missing")
    missing.add_argument("--out")
    apply = commands.add_parser("apply")
    apply.add_argument("files", nargs="+")
    args = parser.parse_args()
    if args.command == "check":
        return run_check(args.stringsdata)
    if args.command == "missing":
        return run_missing(args.out)
    return run_apply(args.files)


if __name__ == "__main__":
    sys.exit(main())
