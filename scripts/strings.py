#!/usr/bin/env python3
"""Keeps the apps' string catalogs (App/ and AppIOS/Localizable.xcstrings) in step with the code.

The compiler extracts every localizable string of the app targets *and* the MinaKit package into .stringsdata files;
SwiftUI and String(localized:) look them up in the app's main bundle, so each app's catalog holds the strings of every
module it links. This script builds both apps, collects those strings, and rewrites both catalogs: new strings are
added, gone ones removed, translations kept (and shared: a string translated for the Mac is translated for the iPhone).

  scripts/strings.py                 build, update both catalogs, list what is not translated yet
  scripts/strings.py --no-build      use the last builds in .build/strings-mac and .build/strings-ios
  scripts/strings.py --missing F     also write the untranslated keys to F (JSON: key -> "")
  scripts/strings.py --apply F       merge translations from F (JSON: key -> "text" or {"one": …, "other": …})

English plural forms ("%lld days" -> "1 day") are kept in ENGLISH_PLURALS below: a key with a count needs them, or
English shows "1 days".
"""

import argparse
import glob
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LANGUAGE = "de"
APPS = {
    "mac": {"catalog": "App/Localizable.xcstrings", "scheme": "Mina", "destination": "platform=macOS"},
    "ios": {
        "catalog": "AppIOS/Localizable.xcstrings",
        "scheme": "MinaMobile",
        "destination": "generic/platform=iOS Simulator",
    },
}


ENGLISH_PLURALS = {
    "%lld days": {"one": "%lld day", "other": "%lld days"},
    "%lld files can't be read": {"one": "%lld file can't be read", "other": "%lld files can't be read"},
    "%lld hours": {"one": "%lld hour", "other": "%lld hours"},
    "%lld minutes": {"one": "%lld minute", "other": "%lld minutes"},
    "%lld need you": {"one": "%lld needs you", "other": "%lld need you"},
    "%lld runs are still in progress": {"one": "%lld run is still in progress", "other": "%lld runs are still in progress"},
    "%lld sessions or automation runs in progress": {
        "one": "%lld session or automation run in progress",
        "other": "%lld sessions or automation runs in progress",
    },
    "%lld topics": {"one": "%lld topic", "other": "%lld topics"},
    "Accept %lld steps": {"one": "Accept %lld step", "other": "Accept %lld steps"},
}


def build(name, app):
    print(f"Building {app['scheme']}…", file=sys.stderr)
    subprocess.run(
        ["xcodebuild", "-project", "Mina.xcodeproj", "-scheme", app["scheme"], "-destination", app["destination"],
         "-derivedDataPath", f".build/strings-{name}", "-skipPackagePluginValidation", "build", "-quiet"],
        cwd=ROOT, check=True, stdout=subprocess.DEVNULL)


def extracted(name):
    """Key -> comment of every Localizable string the build of one app extracted (previews included)."""
    keys = {}
    for path in glob.glob(f"{ROOT}/.build/strings-{name}/**/*.stringsdata", recursive=True):
        with open(path) as file:
            data = json.load(file)
        for item in data.get("tables", {}).get("Localizable", []):
            comment = item.get("comment") or ""
            if comment or item["key"] not in keys:
                keys[item["key"]] = comment
    return keys


def load(path):
    try:
        with open(os.path.join(ROOT, path)) as file:
            return json.load(file)
    except FileNotFoundError:
        return {"sourceLanguage": "en", "strings": {}, "version": "1.0"}


def unit(value):
    # Swiss spelling: the users are Swiss (AGENTS.md).
    return {"stringUnit": {"state": "translated", "value": value.replace("ß", "ss")}}


def localization(value):
    """A catalog localization from a translation: a string, or plural forms ({"one": …, "other": …})."""
    if isinstance(value, str):
        return unit(value)
    return {"variations": {"plural": {form: unit(text) for form, text in value.items()}}}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--no-build", action="store_true")
    parser.add_argument("--missing")
    parser.add_argument("--apply")
    args = parser.parse_args()

    if not args.no_build:
        for name, app in APPS.items():
            build(name, app)

    catalogs = {name: load(app["catalog"]) for name, app in APPS.items()}
    translations = {}
    for catalog in catalogs.values():
        for key, entry in catalog["strings"].items():
            if LANGUAGE in entry.get("localizations", {}):
                translations.setdefault(key, entry["localizations"][LANGUAGE])
    if args.apply:
        with open(args.apply) as file:
            for key, value in json.load(file).items():
                if value:
                    translations[key] = localization(value)

    missing = {}
    for name, app in APPS.items():
        strings = {}
        for key, comment in sorted(extracted(name).items()):
            if not key.strip() or key.startswith("%") and len(key) <= 4:
                continue  # "", "%@", "%lld": nothing to translate
            entry = {"extractionState": "manual"}
            if comment:
                entry["comment"] = comment
            localizations = {}
            if key in ENGLISH_PLURALS:
                localizations["en"] = localization(ENGLISH_PLURALS[key])
            if key in translations:
                localizations[LANGUAGE] = translations[key]
            else:
                missing[key] = ""
            if localizations:
                entry["localizations"] = localizations
            strings[key] = entry
        catalog = catalogs[name]
        catalog["strings"] = strings
        with open(os.path.join(ROOT, app["catalog"]), "w") as file:
            json.dump(catalog, file, ensure_ascii=False, indent=2, sort_keys=True)
            file.write("\n")
        print(f"{app['catalog']}: {len(strings)} strings", file=sys.stderr)

    print(f"Not translated yet: {len(missing)}", file=sys.stderr)
    if args.missing:
        with open(args.missing, "w") as file:
            json.dump(missing, file, ensure_ascii=False, indent=2, sort_keys=True)


if __name__ == "__main__":
    main()
