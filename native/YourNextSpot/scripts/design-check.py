#!/usr/bin/env python3
"""Holds every everyday screen to docs/ember/SYSTEM.md: one scale for titles, text, gaps and colour.

    scripts/design-check.py            fails (exit 1) on anything outside the sets
    scripts/design-check.py --count    also lists how many exceptions there are, by reason

Checked in Sources/ (the phone app and the App Clip):
  title     a title that isn't one of the six steps (.typo(.poster/.hero/.large/.title/.section/.group))
  text      SF text that isn't 17, 15, 13 or 11
  gap       a spacing or padding that isn't 4, 8, 12, 16, 20, 24, 32 or 48
  bleed     a sideways bleed that isn't -Theme.margin, so an edge misses everything above it
  close     CloseButton outside a toolbar, where iOS 26 draws it as a word instead of an X
  tracking  letters squeezed by hand: tracking belongs to the title step
  hex       a colour written in place instead of a token
  ink3      words in Ember.ink3 (2.6:1 on cream): shapes only
  glow      a red gradient (Ember.band, Ember.hot, Ember.hotNight) outside fixed-size art
  loop      repeatForever on a screen that isn't waiting for something
  narrow    a scrolling page that doesn't say it's as wide as the phone, so it shrinks when it runs empty
  red       a button, link or icon to tap in red that doesn't delete, remove or block; or a page tinted red
  menu      a Menu or contextMenu whose items aren't in MenuItems { }, or one that deletes without .tint(.red)

One line can be let off with "// design-ok: why". Whole files are let off only in EXEMPT, with the reason.
"""
import bisect, collections, pathlib, re, sys

HERE = pathlib.Path(__file__).resolve().parent
SOURCES = HERE.parent / "Sources"
TEXT = {17, 15, 13, 11}
GAPS = {0, 4, 8, 12, 16, 20, 24, 32, 48}
STYLES = {"body": 17, "headline": 17, "subheadline": 15, "footnote": 13, "caption2": 11,
          "caption": 12, "callout": 16, "title3": 20, "title2": 22, "title": 28, "largeTitle": 34}

EXEMPT = {
    # Drawn once at a fixed size, never laid out on a phone screen.
    "ShareCard.swift": "share poster", "StoryCards.swift": "share poster", "GrowthCards.swift": "share poster",
    "RichShare.swift": "share poster", "WalletCard.swift": "Wallet card", "CardFinish.swift": "Wallet card",
    "CardSheen.swift": "Wallet card", "YearVideo.swift": "year video", "Wrapped.swift": "Hot Takes stories",
    "NotificationArt.swift": "notification picture", "AppIcons.swift": "app icon art",
    "GoingProStage.swift": "going Pro moment", "GoingPro.swift": "going Pro moment", "ProFilm.swift": "Pro film", "ProPromo.swift": "Pro picture",
    # Where the tokens themselves are written.
    "Ember.swift": "tokens", "Theme.swift": "tokens", "Plate.swift": "tokens", "KindLight.swift": "tokens",
}
# Being changed on a branch of their own that isn't in yet: counted and printed, but they don't fail. Empty now: every branch is in.
WAITING = {}
# The Chili card's parts inside everyday files: fixed art too.
EXEMPT_PARTS = {
    "PassportEmber.swift": ["struct MetalCard: View", "struct CardPrint: View", "struct CardLogo: View"],
    "InviteLadder.swift": ["extension CardFinish"],
    "ProfileView.swift": ["struct WalletRow: View"],
    "TypeHero.swift": ["func typeCard"],
}
# Which rules a token file is let off: it may write colours, but its own components still use the scale.
TOKEN_RULES = {"hex", "glow"}
# Theme.swift is where a title step becomes a font, so it alone may name one.
TOKEN_RULES_FOR = {"Theme.swift": TOKEN_RULES | {"title", "tracking"}}


class Swift:
    """Just enough of Swift to know what a modifier is attached to: strings, comments and brackets."""

    def __init__(self, text):
        self.text = text
        self.mask = list(text)      # comments and string contents blanked out
        self.match = {}             # closing bracket -> its opening one, and back
        self._scan(0, None)
        self.mask = "".join(self.mask)
        self.lines = [0] + [m.end() for m in re.finditer("\n", text)]

    def line(self, i):
        return bisect.bisect_right(self.lines, i)

    def _blank(self, a, b):
        for k in range(a, min(b, len(self.mask))):
            if self.mask[k] != "\n":
                self.mask[k] = " "

    def _scan(self, i, until):
        t, stack = self.text, []
        while i < len(t):
            c = t[i]
            if t.startswith("//", i):
                e = t.find("\n", i); e = len(t) if e < 0 else e
                self._blank(i, e); i = e; continue
            if t.startswith("/*", i):
                e = t.find("*/", i); e = len(t) if e < 0 else e + 2
                self._blank(i, e); i = e; continue
            if c == '"' or (c == "#" and re.match(r'#+"', t[i:])):
                i = self._string(i); continue
            if c in "([{":
                stack.append(i)
            elif c in ")]}":
                if not stack:
                    return i
                o = stack.pop(); self.match[i] = o; self.match[o] = i
            i += 1
        return i

    def _string(self, i):
        t = self.text
        hashes = re.match(r"#*", t[i:]).group()
        j = i + len(hashes)
        multi = t.startswith('"""', j)
        end = ('"""' if multi else '"') + hashes
        j += 3 if multi else 1
        esc = "\\" + hashes
        while j < len(t):
            if t.startswith(end, j):
                return j + len(end)
            if t.startswith(esc + "(", j):
                o = j + len(esc)
                self._blank(j, o)
                e = self._scan(o + 1, ")")
                self.match[e] = o; self.match[o] = e
                j = e + 1; continue
            if t.startswith("\\", j) and not hashes:
                self._blank(j, j + 2); j += 2; continue
            self._blank(j, j + 1); j += 1
        return j

    def head(self, dot):
        """What the modifier starting at `dot` is attached to: "Text", "Image", "HStack"…, and where it starts."""
        m, i = self.mask, dot
        while True:
            i -= 1
            while i >= 0 and m[i].isspace():
                i -= 1
            while i >= 0 and m[i] in ")]}":
                i = self.match.get(i, 0) - 1
                while i >= 0 and m[i].isspace():
                    i -= 1
            e = i + 1
            while i >= 0 and (m[i].isalnum() or m[i] in "_$"):
                i -= 1
            word, s = m[i + 1:e], i + 1
            if i >= 0 and m[i] == "?":
                i -= 1
            if i >= 0 and m[i] == "." and word:
                j = i - 1
                while j >= 0 and m[j].isspace():
                    j -= 1
                if j >= 0 and (m[j].isalnum() or m[j] in "_)]}?\"$"):
                    dot = i; i = dot; continue
            return word, s

    def args(self, o):
        """The text between the bracket at `o` and its other half."""
        return self.text[o + 1:self.match.get(o, o + 1)]

    def is_icon(self, dot):
        w, s = self.head(dot)
        return w == "Image" or (w in ("EmberChevron", "ChiliGlyph", "ExperienceIcon"))


def numbers(expr):
    """The plain numbers an argument can come to: both sides of a ternary, not the condition."""
    parts = re.split(r"\?", expr, maxsplit=1)
    if len(parts) == 2 and ":" in parts[1]:
        a, b = parts[1].split(":", 1)
        return numbers(a) + numbers(b)
    e = expr.strip().strip("()").strip()
    return [float(e)] if re.fullmatch(r"-?\d+(\.\d+)?", e) else []


def split_args(s):
    out, depth, cur = [], 0, ""
    for ch in s:
        if ch in "([{": depth += 1
        if ch in ")]}": depth -= 1
        if ch == "," and depth == 0: out.append(cur); cur = ""
        else: cur += ch
    return out + [cur]


def check(sw):
    """Yields (rule, position, what)."""
    m = sw.mask
    for x in re.finditer(r"Typo\.(display|fixedDisplay)\(|\.custom\(", m):
        yield "title", x.start(), sw.text[x.start():m.find("\n", x.start())][:60]
    for x in re.finditer(r"\.scaledFont\(", m):
        if sw.is_icon(x.start()): continue
        for n in numbers(split_args(sw.args(x.end() - 1))[0]):
            if n not in TEXT: yield "text", x.start(), f"{n:g} pt"
    for x in re.finditer(r"\.system\(", m):
        a = split_args(sw.args(x.end() - 1))[0].strip()
        f = m.rfind(".font(", 0, x.start())
        attached = f >= 0 and sw.match.get(f + 5, 0) > x.start()
        if attached and sw.is_icon(f): continue
        if a.startswith("size:"):
            for n in numbers(a[5:]):
                if n not in TEXT: yield "text", x.start(), f"{n:g} pt"
        elif a.startswith(".") and STYLES.get(a[1:], 17) not in TEXT:
            yield "text", x.start(), a
    for x in re.finditer(r"\.font\(\s*\.(\w+)", m):
        if x.group(1) in STYLES and STYLES[x.group(1)] not in TEXT and not sw.is_icon(x.start()):
            yield "text", x.start(), "." + x.group(1)
    for x in re.finditer(r"\bspacing:\s*|\bminLength:\s*", m):
        e = x.end()
        while e < len(m) and m[e] not in ",)\n":
            e = sw.match.get(e, e) + 1 if m[e] in "([{" else e + 1
        for n in numbers(m[x.end():e]):
            if abs(n) not in GAPS: yield "gap", x.start(), f"{x.group().strip()} {n:g}"
    for x in re.finditer(r"\.(padding|gapAbove|safeAreaPadding|contentMargins)\(", m):
        parts = split_args(sw.args(x.end() - 1))
        for p in parts:
            for n in numbers(p):
                if abs(n) not in GAPS: yield "gap", x.start(), f"{x.group(1)} {n:g}"
    for x in re.finditer(r"\.padding\(\s*\.(horizontal|leading|trailing)\s*,\s*(-\s*\d+)", m):
        yield "bleed", x.start(), f"{x.group(1)} {x.group(2)}"
    for x in re.finditer(r"\bCloseButton\s*[({]", m):
        if "ToolbarItem" not in m[max(0, x.start() - 200):x.start()]: yield "close", x.start(), "CloseButton outside a toolbar"
    for x in re.finditer(r"\.(tracking|kerning)\(", m):
        yield "tracking", x.start(), sw.args(x.end() - 1)
    for x in re.finditer(r"\b0x[0-9A-Fa-f]{6}\b|Color\(red:", m):
        yield "hex", x.start(), x.group()
    for x in re.finditer(r"\bEmber\.ink3\b", m):
        f = max(m.rfind(".foregroundStyle(", 0, x.start()), m.rfind(".foregroundColor(", 0, x.start()))
        if f < 0: continue
        o = m.index("(", f)
        if sw.match.get(o, 0) > x.start() and not sw.is_icon(f):
            yield "ink3", x.start(), sw.head(f)[0]
    for x in re.finditer(r"\bEmber\.(band|hot|hotNight)\b|\.hotText\(", m):
        yield "glow", x.start(), x.group()
    for x in re.finditer(r"\brepeatForever\b|\.repeating\b", m):
        yield "loop", x.start(), x.group()
    yield from narrow_pages(sw)
    yield from reds(sw)


RED = re.compile(r"\bEmber\.(mark|kicker|ember|emberHi|emberLo|glow|wine|saffronText|yes)\b|\bTheme\.(primary|primaryText)\b|(?<![\w)])(Color)?\.red\b")
BUTTONS = re.compile(r"\b(Button|NavigationLink|ZoomLink|ShareLink|InviteShareLink|Link|PhotosPicker|GuestLinkMenu|Menu)\s*(?=[({])")
# What a tint colours by itself: a switch, a bar, a cursor or a day in the calendar, where chili red is the brand and not a warning.
FILLED = {"Toggle", "ProgressView", "Slider", "DatePicker", "TextField", "Picker", "TabView"}


def chain(sw, i):
    """From just after a view, its closures and modifiers: (name, opening bracket or None, closing). Ends where they do."""
    m, out, name = sw.mask, [], ""
    while True:
        x = re.compile(r"\s*(?:\.(\w+)|(\w+)\s*:\s*(?=\{))?\s*").match(m, i)
        if x.group(1) or x.group(2): name = x.group(1) or x.group(2)
        j = x.end()
        if j < len(m) and m[j] in "({" and j in sw.match and (x.group(1) or x.group(2) or m[j] == "{" or not out):
            if not (x.group(1) or x.group(2)) and "\n" in x.group() and m[j] == "(": return out, i
            out.append((name, j, sw.match[j])); i = sw.match[j] + 1
            continue
        if x.group(1): out.append((name, None, j)); i = x.end(1); continue
        return out, i


def reds(sw):
    m = sw.mask
    wrapped = [(x.end() - 1, sw.match.get(x.end() - 1, 0)) for x in re.finditer(r"\bMenuItems\s*\{", m)]
    inside = lambda i: any(a < i < b for a, b in wrapped)
    for x in re.finditer(r"\bMenu\s*(?=[({])|\.contextMenu\s*(?=[({])", m):
        if inside(x.start()): continue
        parts, _ = chain(sw, x.end())
        body = next((o for n, o, _ in parts if o is not None and m[o] == "{"), None)
        if body is None: continue
        if not re.match(r"\{\s*(if [^{}]*\{\s*)?MenuItems\b", m[body:]): yield "menu", x.start(), "its items aren't in MenuItems { }"
    for x in re.finditer(r"\bButton\s*(?=\()", m):
        parts, _ = chain(sw, x.end())
        o, e = parts[0][1], parts[0][2]
        gone = "role: .destructive" in m[o:e]
        if gone and (inside(x.start()) or "systemImage:" in m[o:e]) and not any(n == "tint" and ".red" in m[a:b] for n, a, b in parts if a): yield "menu", x.start(), "deletes, without .tint(.red)"
    for x in BUTTONS.finditer(m):
        parts, _ = chain(sw, x.end())
        text = sw.text[x.start():parts[0][2] + 1] if parts else ""
        if "role: .destructive" in text or re.search(r'"(Delete|Remove|Block)\b', text): continue
        spans = [(n, a, b) for n, a, b in parts if a and n in ("tint", "foregroundStyle", "foregroundColor")]
        for n, a, b in parts:
            # What it's made of, when that's one view: its own colour is the button's.
            if a is None or m[a] != "{" or n not in ("", "label"): continue
            w = re.compile(r"\s*[A-Z]\w*\s*(?=[({])").match(m, a + 1)
            if not w: continue
            inner, end = chain(sw, w.end())
            if m[end:b].strip(): continue
            spans += [(k, c, d) for k, c, d in inner if c and k in ("tint", "foregroundStyle", "foregroundColor")]
        for n, a, b in spans:
            r = RED.search(m, a, b)
            if r: yield "red", a, f"{r.group()} on something you tap"
    # A tint reaches every button under it.
    for x in re.finditer(r"\.tint\(", m):
        r = RED.search(m, x.end(), sw.match.get(x.end() - 1, x.end()))
        w = sw.head(x.start())[0]
        # With `label:` or `header:` after its first brace the head can't be read: then the lines above it say what it is.
        above = m[sw.head(x.start())[1]:x.start()] if w else "\n".join(m[:x.start()].split("\n")[-14:])
        if r and w != "Button" and not re.search(r"\b(" + "|".join(FILLED) + r"|destructive)\b", above): yield "red", x.start(), f"{r.group()} as the tint of a {w or 'view'}"


# Always as wide as they're allowed, whatever is in them.
WIDE = re.compile(r"\.readableColumn\(|maxWidth:\s*(\.infinity|\w+\s*,|\w+ \?)")


def narrow_pages(sw):
    """A page that scrolls up and down is only as wide as what's on it. With a few short words left it shrinks to a strip, and
    takes its colour along. So what it holds says its own width: the modifiers straight on it, or on the scroll view."""
    m = sw.mask
    for x in re.finditer(r"\bScrollView\s*(\([^{}]*?\)\s*)?\{", m):
        if x.group(1) and "horizontal" in x.group(1): continue
        o = x.end() - 1; e = sw.match.get(o)
        if e is None: continue
        # Only what sits at the page's own level: a full-width button deep inside may be the very thing that goes away.
        top, i = [], o + 1
        while i < e:
            if m[i] == "{" and i in sw.match: i = sw.match[i] + 1; continue
            top.append(m[i]); i += 1
        inside = "".join(top)
        first = re.match(r"\s*(\w+)", inside)
        if not first or first.group(1) not in ("VStack", "LazyVStack", "Group", "HStack", "ZStack", "ForEach", "EmberRowGroup"): continue
        after = re.match(r"(\s*\.\w+(\([^\n]*\))?[^\n]*\n)*", m[e + 1:]).group()
        if not (WIDE.search(inside) or WIDE.search(after)): yield "narrow", x.start(), "a page that shrinks when there's little on it: .frame(maxWidth: .infinity) or .readableColumn()"


def main():
    bad, off, waiting = [], collections.Counter(), collections.Counter()
    unused = set(EXEMPT) - {f.name for f in SOURCES.glob("*.swift")}
    for f in sorted(SOURCES.glob("*.swift")):
        why = EXEMPT.get(f.name)
        if why and why != "tokens":
            off[f"whole file: {why}"] += 1; continue
        sw = Swift(f.read_text())
        rows = sw.text.split("\n")
        parts = []
        for d in EXEMPT_PARTS.get(f.name, []):
            i = sw.text.find(d)
            if i < 0:
                print(f"  note: {f.name} has no {d!r} any more"); continue
            parts.append((i, sw.match[sw.mask.index("{", i)]))
        off["part of a file: Chili card"] += len(parts)
        for rule, at, what in check(sw):
            if why == "tokens" and rule in TOKEN_RULES_FOR.get(f.name, TOKEN_RULES): continue
            if any(a <= at <= b for a, b in parts): continue
            n = sw.line(at)
            if "design-ok:" in rows[n - 1] or (n > 1 and rows[n - 2].strip().startswith("// design-ok:")):
                off[f"one line, {rule}: " + (rows[n - 1] + rows[n - 2]).split("design-ok:")[1].split("//")[0].strip()] += 1; continue
            if f.name in WAITING: waiting[f.name] += 1; continue
            bad.append((rule, f.name, n, what))
    if "--count" in sys.argv:
        for k, n in sorted(off.items()): print(f"  let off  {n:3}  {k}")
    for n, k in sorted(waiting.items()): print(f"  waiting  {k:3}  {n}, until {WAITING[n]} is in")
    for n in sorted(unused): print(f"  note: {n} is exempt but isn't there any more")
    for rule, name, n, what in bad: print(f"{name}:{n}: {rule}: {what}")
    if bad:
        c = collections.Counter(b[0] for b in bad)
        print(f"✗ {len(bad)} off the scale (" + ", ".join(f"{k} {v}" for k, v in c.most_common()) + "). See docs/ember/SYSTEM.md")
        return 1
    lines = sum(v for k, v in off.items() if k.startswith("one line"))
    print(f"✓ every everyday screen is on the scale ({lines} lines and {sum(off.values()) - lines} fixed-art files let off)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
