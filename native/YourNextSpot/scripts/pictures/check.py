"""Pictures of every key screen, against the accepted ones. Run through scripts/picture-check.sh."""
import argparse, os, re, shlex, subprocess, sys, time
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw

HERE = Path(__file__).resolve().parent
ROOT = Path(os.environ.get("CHILI_PICTURES", "~/chili-picture-tests")).expanduser()
BUNDLE = "com.adityavaidya.chili"
CLOCK = 1798422060   # Mon 28 Dec 2026, 9:41 in Singapore
PHONES = {"S": ("polish-small", "iPhone SE (3rd generation)"), "L": ("polish-large", "iPhone 18 Pro Max")}
# look: (appearance argument, text size, extra arguments)
LOOKS = {
    "light": ("1", "large", ""), "dark": ("2", "large", ""),
    "big": ("1", "accessibility-large", ""),
    "largest": ("1", "accessibility-extra-extra-extra-large", ""),
    "names": ("1", "large", "-longNames"),
    "spanish": ("1", "large", "-AppleLanguages (es) -AppleLocale es_ES"),
}

def sh(*a, check=True, env=None):
    r = subprocess.run(a, capture_output=True, text=True, env=env)
    if check and r.returncode: sys.exit(f"picture-check: {' '.join(a[:5])} failed\n{r.stderr[-600:]}")
    return r.stdout

def phone(key):
    import json
    name, kind = PHONES[key]
    for ds in json.loads(sh("xcrun", "simctl", "list", "devices", "available", "-j"))["devices"].values():
        for d in ds:
            if d["name"] == name: return d["udid"], d["state"] == "Booted"
    return sh("xcrun", "simctl", "create", name, kind).strip(), False

def screens():
    for line in (HERE / "screens.txt").read_text().splitlines():
        if not line.strip() or line.startswith("#"): continue
        name, args, wait, out = [p.strip() for p in (line + "|||").split("|")[:4]]
        yield name, args, float(wait), [tuple(map(float, m.split())) for m in out.split(";") if m.strip()]

def grab(u, tmp):
    sh("xcrun", "simctl", "io", u, "screenshot", "--type=png", str(tmp))
    return Image.open(tmp).convert("RGB").copy()

def cover(im, parts):
    im = im.copy(); d = ImageDraw.Draw(im); w, h = im.size
    for x, y, pw, ph in parts: d.rectangle([x * w, y * h, (x + pw) * w, (y + ph) * h], fill=(128, 128, 128))
    return im

def changed(a, b):
    """The dots that differ by more than a rendering wobble, and the box around them."""
    r, g, bl = ImageChops.difference(a, b).split()
    m = ImageChops.lighter(ImageChops.lighter(r, g), bl).point(lambda v: 255 if v > 24 else 0)
    return m.histogram()[255], m.getbbox(), m

def settled(u, tmp, parts, wait, most=14):
    """The screen once two looks in a row are the same."""
    time.sleep(wait); last = grab(u, tmp); end = time.time() + most
    while time.time() < end:
        time.sleep(0.8); now = grab(u, tmp)
        if changed(cover(last, parts), cover(now, parts))[0] < 60: return now, True
        last = now
    return last, False

def side_by_side(old, new, mask, box, to):
    w, h = new.size; f = 520 / w
    marked = Image.blend(new, Image.new("RGB", new.size, "white"), 0.6)
    marked.paste((226, 0, 60), mask=mask)
    ImageDraw.Draw(marked).rectangle([box[0] - 12, box[1] - 12, box[2] + 12, box[3] + 12], outline=(226, 0, 60), width=5)
    sheet = Image.new("RGB", (520 * 3 + 40, int(h * f) + 40), "white"); d = ImageDraw.Draw(sheet)
    for i, (t, im) in enumerate([("Accepted", old), ("Now", new), ("What changed", marked)]):
        d.text((i * 540 + 4, 12), t, fill="black"); sheet.paste(im.resize((520, int(h * f))), (i * 540, 40))
    to.parent.mkdir(parents=True, exist_ok=True); sheet.save(to, quality=88)

def main():
    p = argparse.ArgumentParser()
    p.add_argument("--accept", action="store_true"); p.add_argument("--build", action="store_true")
    p.add_argument("--only", default="."); p.add_argument("--phones", default="S,L"); p.add_argument("--looks", default="light,dark,big")
    p.add_argument("--build-folder", default=os.environ.get("CHILI_BUILD", "~/chili-polish-build"))
    o = p.parse_args()
    folder = Path(o.build_folder).expanduser(); app = folder / "Build/Products/Debug-iphonesimulator/YourNextSpot.app"
    if o.build:
        project = HERE.parent.parent; subprocess.run(["xcodegen", "-q"], cwd=project, check=True)
        sh("xcodebuild", "build", "-project", str(project / "YourNextSpot.xcodeproj"), "-scheme", "YourNextSpot", "-destination",
           "generic/platform=iOS Simulator", "-derivedDataPath", str(folder), "-jobs", "4", "COMPILER_INDEX_STORE_ENABLE=NO", "-quiet")
    if not app.exists(): sys.exit(f"picture-check: no app at {app}. Add --build.")
    ROOT.mkdir(parents=True, exist_ok=True)
    clock = ROOT / "clock.dylib"
    sh("xcrun", "-sdk", "iphonesimulator", "clang", "-dynamiclib", "-target", "arm64-apple-ios18.0-simulator", "-O1", "-o", str(clock), str(HERE / "clock.c"))
    env = dict(os.environ, SIMCTL_CHILD_DYLD_INSERT_LIBRARIES=str(clock), SIMCTL_CHILD_CHILI_CLOCK=str(CLOCK), SIMCTL_CHILD_TZ="Asia/Singapore")
    same, diff, new, moving, bad = 0, [], [], [], []
    todo = [s for s in screens() if re.search(o.only, s[0])]
    for key in o.phones.split(","):
        u, was_on = phone(key)
        if not was_on: sh("xcrun", "simctl", "boot", u)
        sh("xcrun", "simctl", "bootstatus", u)
        try:
            sh("xcrun", "simctl", "install", u, str(app))
            sh("xcrun", "simctl", "status_bar", u, "override", "--time", "9:41", "--batteryState", "charged", "--batteryLevel", "100",
               "--wifiBars", "3", "--cellularBars", "4", "--dataNetwork", "wifi")
            for look in o.looks.split(","):
                mode, size, extra = LOOKS[look]
                sh("xcrun", "simctl", "ui", u, "content_size", size)
                for name, args, wait, parts in todo:
                    a = ["-demo", "-city", "singapore", "-onboarded", "YES", "-appearance", mode]
                    if "-AppleLanguages" not in extra: a += ["-AppleLanguages", "(en)", "-AppleLocale", "en_SG"]
                    sh("xcrun", "simctl", "terminate", u, BUNDLE, check=False)
                    sh("xcrun", "simctl", "launch", u, BUNDLE, *a, *shlex.split(args), *shlex.split(extra), env=env)
                    im, still = settled(u, ROOT / ".look.png", parts, wait)
                    rel = f"{key}-{look}/{name}.png"; now, ref = ROOT / "now" / rel, ROOT / "accepted" / rel
                    now.parent.mkdir(parents=True, exist_ok=True); im.save(now)
                    if BUNDLE not in sh("xcrun", "simctl", "spawn", u, "launchctl", "list"): bad.append(rel); print("CRASHED ", rel, flush=True); continue
                    if not still: moving.append(rel)
                    if o.accept:
                        ref.parent.mkdir(parents=True, exist_ok=True); im.save(ref); print("kept    ", rel, flush=True); continue
                    if not ref.exists(): new.append(rel); print("NEW     ", rel, flush=True); continue
                    old = Image.open(ref).convert("RGB")
                    if old.size != im.size: diff.append(rel); print("CHANGED ", rel, "different size", flush=True); continue
                    n, box, mask = changed(cover(old, parts), cover(im, parts))
                    out = ROOT / "changes" / rel.replace(".png", ".jpg")
                    if n < 60: same += 1; print("same    ", rel, flush=True); continue
                    side_by_side(old, im, mask, box, out); diff.append(rel); print("CHANGED ", rel, f"{n} dots", out, flush=True)
        finally:
            sh("xcrun", "simctl", "ui", u, "content_size", "large", check=False)
            if not was_on: sh("xcrun", "simctl", "shutdown", u, check=False)
    if moving: print(f"\nStill moving when photographed: {', '.join(moving)}")
    if o.accept: print("\nKept as the pictures to compare with."); sys.exit(1 if bad else 0)
    print(f"\n{same} the same, {len(diff)} changed, {len(new)} new, {len(bad)} crashed. Pictures in {ROOT}")
    sys.exit(1 if diff or new or bad else 0)

main()
