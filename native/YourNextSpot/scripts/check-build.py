#!/usr/bin/env python3
"""Checks a finished Chili build before it goes to Apple.

    scripts/check-build.py <YourNextSpot.app or .xcarchive> [--derived <DerivedData folder>]

1. Every part is inside (widgets, share, iMessage, App Clip, Watch app, Watch widgets), all on project.yml's version.
2. Every permission text is a real sentence in all five languages, in every part that asks for one. Build 68 shipped
   key names here ("NSContactsUsageDescription") and Apple flagged it (ITMS-90738).
3. With --derived: every text the code can show is translated in the part that shows it. The compiler writes the list
   (SWIFT_EMIT_LOC_STRINGS). English on purpose goes in scripts/english-only.txt.

4. This version has a what's new entry (Sources/WhatsNew.swift).
5. An archive is really signed with everything YourNextSpot.entitlements asks Apple for (an old profile can leave one out).

Prints each problem and exits 1 if there are any. Archive with scripts/archive.sh, which runs this for you.
"""
import argparse, json, pathlib, plistlib, re, subprocess, sys

LANGS = ["en", "es", "pt-BR", "pt-PT", "pl"]
PARTS = {  # target: where it sits in the app
    "YourNextSpot": ".",
    "ChiliWidgets": "PlugIns/ChiliWidgets.appex",
    "ChiliShare": "PlugIns/ChiliShare.appex",
    "ChiliMessages": "PlugIns/ChiliMessages.appex",
    "ChiliAlerts": "PlugIns/ChiliAlerts.appex",
    "ChiliClip": "AppClips/ChiliClip.app",
    "ChiliWatch": "Watch/ChiliWatch.app",
    "ChiliWatchWidgets": "Watch/ChiliWatch.app/PlugIns/ChiliWatchWidgets.appex",
}
WORDLESS = {"ChiliAlerts"}  # shows no text of its own
HERE = pathlib.Path(__file__).resolve().parent
problems = []


def bad(text):
    problems.append(text)


def plist(path):
    return plistlib.loads(path.read_bytes()) if path.is_file() else None


def find_app(path):
    if path.suffix == ".xcarchive":
        path = path / "Products/Applications/YourNextSpot.app"
    if not (path / "Info.plist").is_file():
        sys.exit(f"No built app at {path}")
    return path


def versions(app):
    yml = (HERE.parent / "project.yml").read_text()
    want = []
    for key in ("MARKETING_VERSION", "CURRENT_PROJECT_VERSION"):
        found = set(re.findall(rf'^\s*{key}:\s*"?([\w.]+)"?', yml, re.M))
        if len(found) != 1:
            bad(f"project.yml has {key} as {sorted(found) or 'nothing'}: every target needs the same one")
        want.append(found.pop() if len(found) == 1 else None)
    for target, where in PARTS.items():
        info = plist(app / where / "Info.plist")
        if info is None:
            bad(f"{target} isn't in the build")
            continue
        got = (info.get("CFBundleShortVersionString"), info.get("CFBundleVersion"))
        if None not in want and got != tuple(want):
            bad(f"{target} is {got[0]} ({got[1]}), project.yml says {want[0]} ({want[1]})")
    return want


def whats_new(version):
    """People see what changed the first time each version opens (Sources/WhatsNew.swift), so every version needs an entry."""
    src = (HERE.parent / "Sources/WhatsNew.swift").read_text()
    listed = re.findall(r'NewsRelease\(version: "([\d.]+)"', src)
    if version and version not in listed:
        bad(f"What's new has nothing for {version}. Add it to NewsRelease.all in Sources/WhatsNew.swift")


def entitlements(app):
    want = plist(HERE.parent / "YourNextSpot.entitlements") or {}
    out = subprocess.run(["codesign", "-d", "--entitlements", "-", "--xml", str(app)], capture_output=True).stdout
    try:
        got = plistlib.loads(out)
    except Exception:
        return bad("The app isn't signed, or what it's signed with can't be read")
    for key in sorted(set(want) - set(got)):
        bad(f"The app is signed without {key}: Xcode needs a fresh profile (Settings, Accounts)")


def permissions(app):
    """Counts the texts checked, so "all fine" can't mean "found none"."""
    checked = 0
    for target, where in PARTS.items():
        root = app / where
        asks = {k: v for k, v in (plist(root / "Info.plist") or {}).items() if re.fullmatch(r"NS\w+UsageDescription", k)}
        for key, text in asks.items():
            if not sentence(key, text):
                bad(f"{target}: {key} in Info.plist is {text!r}")
        if not asks:
            continue
        english = plist(root / "en.lproj/InfoPlist.strings") or {}
        for lang in LANGS:
            texts = plist(root / f"{lang}.lproj/InfoPlist.strings") or {}
            for key in sorted(set(asks) | {k for k in texts if k.endswith("UsageDescription")}):
                checked += 1
                text = texts.get(key)
                if not sentence(key, text):
                    bad(f"{target}, {lang}: {key} is {text!r}")
                elif lang != "en" and text == english.get(key):
                    bad(f"{target}, {lang}: {key} is still in English")
    if checked == 0:
        bad("No permission texts found at all")
    return checked


def sentence(key, text):
    return isinstance(text, str) and text != key and not re.search(r"NS\w+Description", text) and len(text) >= 15 and " " in text


def translations(app, derived):
    lines = [l for l in (HERE / "english-only.txt").read_text().splitlines() if l.strip() and not l.startswith("#")]
    files = {l[5:].strip() for l in lines if l.startswith("file ")}
    allowed = {l.replace("\\n", "\n") for l in lines if not l.startswith("file ")}
    used, checked = set(), 0
    for target, where in PARTS.items():
        shown = {}
        for f in derived.rglob("*.stringsdata"):
            # ".../YourNextSpot.build/Debug/ChiliShare.build/...": the project, then the target. The last one counts.
            if [x for x in f.parts if x.endswith(".build")][-1:] != [f"{target}.build"]:
                continue
            d = json.loads(f.read_text())
            if pathlib.Path(d["source"]).name in files:
                continue
            for item in d.get("tables", {}).get("Localizable", []):
                shown.setdefault(item["key"], f"{pathlib.Path(d['source']).name}:{item.get('location', {}).get('startingLine', '?')}")
        if not shown and target in WORDLESS:
            continue
        if not shown:
            bad(f"{target}: no list of texts in {derived} (is that this build's DerivedData?)")
            continue
        have = {}
        for lang in LANGS[1:]:
            folder = app / where / f"{lang}.lproj"
            have[lang] = set(plist(folder / "Localizable.strings") or {}) | set(plist(folder / "Localizable.stringsdict") or {})
        for key, at in sorted(shown.items(), key=lambda x: x[1]):
            # Only numbers, names and punctuation: the same in every language.
            if not re.search(r"[^\W\d_]{2,}", re.sub(r"%(\d+\$)?(@|l*[du]|\.?\d*l?f|%)", " ", key)):
                continue
            if key in allowed:
                used.add(key)
                continue
            checked += 1
            missing = [l for l in LANGS[1:] if key not in have[l]]
            if missing:
                bad(f"{target}, {at}: {key!r} has no {', '.join(missing)}")
    for key in sorted(allowed - used):
        print(f"note: english-only.txt still lists {key!r}, which nothing shows any more")
    return checked


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("build", type=pathlib.Path)
    p.add_argument("--derived", type=pathlib.Path)
    a = p.parse_args()
    app = find_app(a.build)
    version, build = versions(app)
    whats_new(version)
    if a.build.suffix == ".xcarchive":
        entitlements(app)
    n = permissions(app)
    t = translations(app, a.derived) if a.derived else None
    for x in problems:
        print("✗", x)
    if problems:
        print(f"\n{len(problems)} problem{'s' if len(problems) != 1 else ''}. Don't upload this build.")
        sys.exit(1)
    print(f"✓ Chili {version} ({build}): {len(PARTS)} parts, {n} permission texts"
          + (f", {t} texts in {len(LANGS)} languages" if t is not None else " (translations not checked: no --derived)"))


if __name__ == "__main__":
    main()
