#!/usr/bin/env python3
"""Copies what Android must share word for word with the iPhone app: every text in every language, the title font's six cuts,
the sounds and the map data. Run from the repository root after the iPhone app changes:

    python3 android/tools/sync_ios.py /path/to/native/YourNextSpot/Resources

Reads native/YourNextSpot/Resources, writes android/app/src/main/{assets,res}. Nothing here is typed by hand: the iPhone files win.
"""
import json, os, re, shutil, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
# The iPhone app lives on its own branch: pass its Resources folder (e.g. from `git archive <ios-commit> native`) as the first argument.
IOS = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else os.path.join(ROOT, "native", "YourNextSpot", "Resources")
APP = os.path.join(ROOT, "android", "app", "src", "main")
ASSETS = os.path.join(APP, "assets")
LANGS = ["en", "es", "pl", "pt-BR", "pt-PT"]

# Swift's format specifiers to Java's: %@ is any object, %lld/%ld/%d whole numbers, %f stays. Positions (%1$@) are kept.
SPEC = re.compile(r"%(\d+\$)?(lld|llu|ld|lu|d|u|@|f|\.\d+f|lf)")
def java(s: str) -> str:
    def one(m):
        pos, kind = m.group(1) or "", m.group(2)
        if kind == "@": return f"%{pos}s"
        if kind in ("lld", "llu", "ld", "lu", "d", "u"): return f"%{pos}d"
        if kind == "lf": return f"%{pos}f"
        return f"%{pos}{kind}"
    return SPEC.sub(one, s)

def table(path):
    d = json.load(open(path, encoding="utf-8"))
    src = d.get("sourceLanguage", "en")
    out = {l: {} for l in LANGS}
    for key, v in d["strings"].items():
        locs = v.get("localizations", {})
        for lang in LANGS:
            loc = locs.get(lang)
            if loc is None and lang == src:
                # The source language often has no entry of its own: the key is the text.
                out[lang][key] = java(key)
                continue
            if loc is None: continue
            if "stringUnit" in loc:
                out[lang][key] = java(loc["stringUnit"]["value"])
            elif "variations" in loc and "plural" in loc["variations"]:
                out[lang][key] = {k: java(f["stringUnit"]["value"]) for k, f in loc["variations"]["plural"].items() if "stringUnit" in f}
            elif "variations" in loc and "device" in loc["variations"]:
                dev = loc["variations"]["device"]
                pick = dev.get("iphone") or dev.get("other") or next(iter(dev.values()))
                if "stringUnit" in pick: out[lang][key] = java(pick["stringUnit"]["value"])
    return out

def main():
    os.makedirs(os.path.join(ASSETS, "l10n"), exist_ok=True)
    for name in ("Localizable", "Cities"):
        t = table(os.path.join(IOS, f"{name}.xcstrings"))
        for lang, rows in t.items():
            with open(os.path.join(ASSETS, "l10n", f"{name}.{lang}.json"), "w", encoding="utf-8") as f:
                json.dump(rows, f, ensure_ascii=False, separators=(",", ":"), sort_keys=True)
        print(name, {l: len(r) for l, r in t.items()})
    # The title font: one cut per title size, named for Android's resource rules.
    fonts = os.path.join(APP, "res", "font")
    os.makedirs(fonts, exist_ok=True)
    for size in (20, 24, 30, 40, 56, 76):
        shutil.copyfile(os.path.join(IOS, "Fonts", f"BricolageChili{size}-SemiBold.ttf"), os.path.join(fonts, f"bricolage_chili_{size}.ttf"))
    # Sounds and map data, byte for byte.
    raw = os.path.join(APP, "res", "raw")
    os.makedirs(raw, exist_ok=True)
    shutil.copyfile(os.path.join(IOS, "going-pro.m4a"), os.path.join(raw, "going_pro.m4a"))
    for f in ("city-outlines.json", "outlines.json", "news-city.json"):
        shutil.copyfile(os.path.join(IOS, f), os.path.join(ASSETS, f))
    print("fonts, sounds and map data copied")
    images()

def res_name(s: str) -> str:
    """An Android resource name for an iPhone asset: "Card-aesthete" -> "ios_card_aesthete"."""
    return "ios_" + re.sub(r"[^a-z0-9]+", "_", re.sub(r"([a-z])([A-Z])", r"\1_\2", s).lower()).strip("_")

def images():
    """Every picture in the iPhone's asset catalogues, at its sharpest, as drawable-nodpi/ios_<name>. SVG marks become
    vector drawables, filled black so Compose can tint them like the iPhone's template images."""
    out = os.path.join(APP, "res", "drawable-nodpi")
    vec = os.path.join(APP, "res", "drawable")
    os.makedirs(out, exist_ok=True)
    count = 0
    for cat in ("Assets.xcassets", "ProCards.xcassets"):
        for dirpath, dirs, files in os.walk(os.path.join(IOS, cat)):
            name, ext = os.path.splitext(os.path.basename(dirpath))
            if ext not in (".imageset", ".appiconset"): continue
            pics = [f for f in files if f != "Contents.json"]
            if not pics: continue
            # The @3x file when there's one, else the biggest.
            pics.sort(key=lambda f: ("@3x" not in f, -os.path.getsize(os.path.join(dirpath, f))))
            src = os.path.join(dirpath, pics[0])
            target = res_name(name)
            if src.endswith(".svg"):
                with open(os.path.join(vec, target + ".xml"), "w") as f: f.write(svg_to_vector(open(src).read()))
            else:
                shutil.copyfile(src, os.path.join(out, target + os.path.splitext(src)[1].lower()))
            count += 1
    print(count, "pictures copied")

def svg_to_vector(svg: str) -> str:
    """The iPhone's marks are one path each, either filled or stroked: enough to say the same thing as a VectorDrawable."""
    vb = [float(x) for x in re.search(r'viewBox="([^"]+)"', svg).group(1).replace(",", " ").split()]
    stroked = 'stroke="#000"' in svg
    width = re.search(r'stroke-width="([\d.]+)"', svg)
    paths = re.findall(r'<path[^>]* d="([^"]+)"', svg)
    rows = []
    for d in paths:
        if stroked:
            rows.append(f'  <path android:pathData="{d}" android:strokeColor="#FF000000" android:strokeWidth="{width.group(1) if width else 1}" '
                        f'android:strokeLineCap="round" android:strokeLineJoin="round" android:fillColor="#00000000"/>')
        else:
            rows.append(f'  <path android:pathData="{d}" android:fillColor="#FF000000"/>')
    return ('<?xml version="1.0" encoding="utf-8"?>\n<!-- Made by android/tools/sync_ios.py from the iPhone asset. Don\'t edit. -->\n'
            f'<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="24dp" android:height="24dp" '
            f'android:viewportWidth="{vb[2]:g}" android:viewportHeight="{vb[3]:g}">\n' + "\n".join(rows) + "\n</vector>\n")

if __name__ == "__main__":
    sys.exit(main())
