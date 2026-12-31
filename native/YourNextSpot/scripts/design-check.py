#!/usr/bin/env python3
"""Holds every everyday screen to docs/ember/SYSTEM.md: one scale for titles, text, gaps and colour.

    scripts/design-check.py            fails (exit 1) on anything outside the sets that isn't in scripts/design-exceptions.json
    scripts/design-check.py --count    also lists how many exceptions there are, by reason and by screen
    scripts/design-check.py --list     every counted exception, with its file and line
    scripts/design-check.py --lower    after fixing some: writes the lower counts. It never writes a higher one.

design-exceptions.json is what was off on 30 December 2026, counted per file and rule. It can only shrink: one more anywhere
fails, and so does a count that is higher than what's left (run --lower). That goes for "design-ok" lines too, so a new
one can't be let off quietly. Runs on every push that touches the app (.github/workflows/design.yml) and before every archive.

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
  section   room above a part of a page that isn't 12 (belongs to what's above), 24 (a card of its own) or 32 (a new heading)
  button    a button that isn't 52 (the main one) or 44 (every other) high
  second    the line under a name or a sentence in 13 pt: second lines are 15
  shrink    words allowed to shrink below 13 pt (11 for tab labels and credits)
  computed  a gap worked out from the screen's size: it lands on a different number on every iPhone
  edge      words that touch the line, the picture or the card's edge above or below them: less than 12
  sum       gaps that are each on the scale but add up to one that isn't (16 from the stack and 12 of its own is 28)

One line can be let off with "// design-ok: why". Whole files are let off only in EXEMPT, with the reason.
"""
import bisect, collections, json, pathlib, re, sys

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
    "CardSheen.swift": "Wallet card", "YearVideo.swift": "year video", 
    "NotificationArt.swift": "notification picture", "AppIcons.swift": "app icon art",
    "GoingProStage.swift": "going Pro moment", "SurpriseDoor.swift": "Surprise me's door",
    # Where the tokens themselves are written.
    "Ember.swift": "tokens", "Theme.swift": "tokens", "Plate.swift": "tokens", "KindLight.swift": "tokens",
}
# Whole pages people read and tap, drawn over a picture or a film. Only their colours and light are let off: until 30 December 2026
# everything was, and that is how "One dinner." went out with its own type sizes, gaps and button.
ON_SCREEN = {"Wrapped.swift", "GoingPro.swift", "ProFilm.swift", "ProPromo.swift", "FirstOpenFilm.swift"}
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
TAPS = re.compile(r"\b(Button|NavigationLink|ZoomLink|ShareLink|InviteShareLink|Link|PhotosPicker|GuestLinkMenu|Menu)\s*(?=[({])")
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
    for x in TAPS.finditer(m):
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
            # Red for what's chosen and grey for what isn't is a tick, not a warning.
            if r and not re.search(r"\?\s*" + re.escape(r.group()) + r"\s*:\s*Ember\.ink[23]\b", m[a:b]): yield "red", a, f"{r.group()} on something you tap"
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


# Where a line of words gets its size: "13" from .scaledFont(13…), the text styles, the six title steps.
STEPS = {"poster": 76, "hero": 56, "large": 40, "title": 30, "section": 24, "group": 20}
ALIAS = {"headline": 17, "body": 17, "secondary": 15, "caption": 13}
BUTTONS = {52, 44}
ABOVE = {0, 12, 24, 32}


def text_size(code):
    """The size of the first words in `code`, or None."""
    x = re.search(r"(?:\.typo\(|\bstep:)\s*\.(\w+)|\bTypo\.(headline|body|secondary|caption)\b|\.scaledFont\(\s*(\d+)|\.system\(size:\s*(\d+)"
                  r"|\.system\(\s*\.(\w+)|\.font\(\s*\.(?!system\b)(\w+)", code)
    if not x: return None
    a, b, c, d, e, f = x.groups()
    return STEPS.get(a) if a else ALIAS[b] if b else int(c or d) if c or d else STYLES.get(e or f)


def children(sw, o):
    """The views straight inside the closure that opens at `o`, as (start, end)."""
    m, e = sw.mask, sw.match[o]
    out, cur, i = [], None, o + 1
    while i < e:
        c = m[i]
        if c in "([{":
            i = sw.match.get(i, i) + 1; continue
        if c == "\n":
            r = re.match(r"\s*", m[i:e]).end()
            if cur is not None and not re.match(r"\.\w|else\b|[?:&|]", m[i + r:i + r + 5]): out.append((cur, i)); cur = None
            i += r; continue
        if cur is None and not c.isspace(): cur = i
        i += 1
    if cur is not None: out.append((cur, e))
    return [p for p in out if not re.match(r"(let|var)\b", m[p[0]:p[0] + 4])]


def own_room(sw, a, b):
    """The room a view adds above and below itself, or None when that isn't a plain number."""
    m, top, foot, i = sw.mask, 0, 0, a
    while i < b:
        if re.match(r"\.(background|quiet|plate|glass|overlay|emberSurface|clipShape)\b", m[i:i + 16]): top = foot = 0   # it's inside a surface
        x = re.match(r"\.padding\(", m[i:i + 9])
        if x:
            p = [q.strip() for q in split_args(sw.args(i + x.end() - 1))]
            edge = p[0] if len(p) > 1 or p[0].startswith((".", "[")) else ""
            up, down = [not edge or ".vertical" in edge or k in edge for k in (".top", ".bottom")]
            if up or down:
                if not re.fullmatch(r"-?\d+", p[-1]): return None
                top += up * int(p[-1]); foot += down * int(p[-1])
        i = sw.match.get(i, i) + 1 if m[i] in "([{" else i + 1
    return top, foot


def roles(sw):
    """The scale says which numbers exist. This says which one goes where."""
    m = sw.mask
    for x in re.finditer(r"\bVStack\s*(\([^{}]*?\)\s*)?\{", m):
        o = x.end() - 1
        if o not in sw.match: continue
        sp = re.search(r"spacing:\s*(\d+)", x.group(1) or "")
        kids = children(sw, o)
        for n, ((a, b), (c, e)) in enumerate(zip(kids, kids[1:])):
            if re.match(r"(if|ForEach|switch|Spacer)\b", m[a:a + 8]): continue
            if re.match(r"if\b", m[c:c + 4]):   # words that are there only sometimes count too
                o2 = m.find("{", c, e)
                inner = children(sw, o2) if o2 in sw.match else []
                if not inner: continue
                c, e = inner[0]
            over = sw.text[a:b]
            if not re.search(r"\b(Text|FullName|EmberTitle|Label)\(", m[a:b]): continue   # a name under a face or an icon is a label: 13
            # Title, line, note: the third line is a note, and notes are 13.
            if text_size(over) == 15 and any("Text(" in m[x:y] or "FullName(" in m[x:y] for x, y in kids[:n]): continue
            if m.startswith("Text(", c) and text_size(sw.text[c:e]) == 13 and (text_size(over) or 0) >= 15:
                yield "second", c, "13 pt straight under the line it belongs to"
            p, q = own_room(sw, a, b), own_room(sw, c, e)
            if sp and p and q and (p[1] or q[0]) and abs(int(sp.group(1)) + p[1] + q[0]) not in GAPS:
                yield "sum", c, f"{sp.group(1)} + {p[1]} + {q[0]}"
    yield from edges(sw)
    for x in re.finditer(r"\b(Ember|Glass|Quiet|Cream)Button\w*\(|\.(ember|cream|quiet|glass)\w*\(", m):
        h = re.search(r"\bheight:\s*([^,)]+)", sw.args(x.end() - 1))
        for n in numbers(h.group(1)) if h else []:
            if n not in BUTTONS: yield "button", x.start(), f"{n:g} high"
    for x in re.finditer(r"\.gapAbove\(|\bstatic let section\w*\s*(?::\s*CGFloat)?\s*=\s*", m):
        a = sw.args(x.end() - 1) if x.group() == ".gapAbove(" else re.match(r"[^\n/]*", m[x.end():]).group()
        for n in numbers(a):
            if n not in ABOVE: yield "section", x.start(), f"{n:g} above"
    for x in re.finditer(r"\.minimumScaleFactor\(\s*([\d.]+)", m):
        if sw.is_icon(x.start()): continue
        _, s = sw.head(x.start())
        size = text_size(sw.text[s:sw.text.find("\n\n", x.end())][:x.end() - s + 200])
        least = 11 if size == 11 else 13
        if size and size * float(x.group(1)) < min(least, size) - 0.01: yield "shrink", x.start(), f"{size} pt can go down to {size * float(x.group(1)):.1f}"
    for x in re.finditer(r"\.padding\(|\bspacing:\s*", m):
        a = sw.args(x.end() - 1) if x.group() == ".padding(" else re.match(r"[^,)\n]*", m[x.end():]).group()
        if re.search(r"\d\s*\*\s*[a-z]|\w\s*\*\s*\d", a): yield "computed", x.start(), a.strip()[:40]


ROW = re.compile(r"\b(Button|ZoomLink|NavigationLink|ShareLink|Link)\b[^\n{}]*(\{[^{}]*\}\s*(label:)?\s*)?$|label:\s*$")
ROOM = re.compile(r"\.padding\(\s*(\.vertical|\.top|\.bottom|\d|\))|minHeight|\bheight:|\.listRow")


def edges(sw):
    """Words that touch what's above or below them: Boss found both kinds on 31 December 2026 (Get set up, From your calendar)."""
    m = sw.mask
    lists = [(x.end() - 1, sw.match.get(x.end() - 1, 0)) for x in re.finditer(r"\b(List|Form|Section)\s*(\([^{}]*?\)\s*)?\{", m)]
    braces = sorted((k for k, v in sw.match.items() if v > k and m[k] == "{"), reverse=True)
    for x in re.finditer(r"\bVStack\s*(\([^{}]*?\)\s*)?\{", m):
        o = x.end() - 1
        if o not in sw.match: continue
        e, kids = sw.match[o], children(sw, o)
        if not kids: continue
        # Words at the top or foot of a card's own part, held off its sides but not off its edge.
        parts, _ = chain(sw, e + 1)
        inside = []
        for n, a, b in parts:
            if n != "padding": break
            inside.append(m[a + 1:b])
        # Only against an edge you can see: a surface of its own, or something straight above with no gap (a photo).
        around = next((k for k in braces if k < o and sw.match[k] > e), None)
        tight = around is not None and re.search(r"VStack\s*\([^{}()]*spacing:\s*0[^{}()]*\)\s*$", m[max(0, around - 80):around])
        if not tight and not any(n in ("background", "quiet", "plate", "emberSurface", "glass") for n, _, _ in parts): inside = []
        across = any(re.fullmatch(r"\s*\.horizontal,\s*(12|16|20|Theme\.margin)\s*", p) for p in inside)
        for side, (a, b) in ((".top", kids[0]), (".bottom", kids[-1])):
            room = [int(q.group(2)) for p in inside if (q := re.fullmatch(r"\s*\.(\w+),\s*(\d+)\s*", p)) and q.group(1) in (side[1:], "vertical")]
            if across and room and sum(room) < 12 and re.match(r"(Text|Label)\(", m[a:a + 6]): yield "edge", x.start(), f"{sum(room)} between words and the {'top' if side == '.top' else 'foot'} of what holds them"
        # A row of a title and a line under it, with no room of its own. iOS's List, and Section on our settings pages, give it.
        if sum(m.startswith("Text(", a) for a, _ in kids) < 2 or any(a < o < b for a, b in lists): continue
        for k in [k for k in braces if k < o and sw.match[k] > e][:6]:
            if not ROW.search(m[max(0, k - 120):k]): continue
            _, end = chain(sw, sw.match[k] + 1)
            # The room may sit on the row the button is part of; and the settings label has its own.
            row = next((q for q in braces if q < k and sw.match[q] > sw.match[k]), None)
            if row is not None and re.search(r"HStack\s*(\([^{}]*\))?\s*$", m[max(0, row - 80):row]): _, end = chain(sw, sw.match[row] + 1)
            if not ROOM.search(m[k:max(end, sw.match[k])]) and not re.search(r"\bLabel\s*\{\s*$", m[max(0, o - 90):x.start()]): yield "edge", x.start(), "a two-line row with no room above and below"
            break


EXCEPTIONS = HERE / "design-exceptions.json"


def main():
    found, off = [], collections.Counter()     # found: (rule, file, line, what), those let off by hand under "design-ok"
    for n in sorted(set(EXEMPT) - {f.name for f in SOURCES.glob("*.swift")}): print(f"  note: {n} is exempt but isn't there any more")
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
        for rule, at, what in [*check(sw), *roles(sw)]:
            if why == "tokens" and rule in TOKEN_RULES_FOR.get(f.name, TOKEN_RULES): continue
            if f.name in ON_SCREEN and rule in ("hex", "glow", "loop"): continue
            if any(a <= at <= b for a, b in parts): continue
            n = sw.line(at)
            ok = "design-ok:" in rows[n - 1] or (n > 1 and rows[n - 2].strip().startswith("// design-ok:"))
            found.append(("design-ok" if ok else rule, f.name, n, f"{rule}: {what}" if ok else what))
    now = collections.defaultdict(collections.Counter)
    for rule, name, _, _ in found: now[name][rule] += 1
    allowed = json.loads(EXCEPTIONS.read_text()) if EXCEPTIONS.exists() else {}
    get = lambda t, n, r: t.get(n, {}).get(r, 0)
    pairs = sorted({(n, r) for t in (now, allowed) for n in t for r in t[n]})
    more = [(n, r) for n, r in pairs if get(now, n, r) > get(allowed, n, r)]
    fewer = [(n, r) for n, r in pairs if get(now, n, r) < get(allowed, n, r)]
    by = collections.Counter(b[0] for b in found)
    if "--list" in sys.argv:
        for rule, name, n, what in found: print(f"{name}:{n}: {rule}: {what}")
    if "--count" in sys.argv:
        for k, n in sorted(off.items()): print(f"  let off  {n:3}  {k}")
        for n, c in sorted(now.items(), key=lambda x: -sum(x[1].values())): print(f"  {sum(c.values()):4}  {n}  " + ", ".join(f"{r} {k}" for r, k in c.most_common()))
    if "--lower" in sys.argv:
        low = {}
        for n, r in pairs:
            k = min(get(now, n, r), get(allowed, n, r)) if EXCEPTIONS.exists() else get(now, n, r)
            if k: low.setdefault(n, {})[r] = k
        EXCEPTIONS.write_text(json.dumps(low, indent=1, sort_keys=True) + "\n"); allowed = low; fewer = []
        more = [(n, r) for n, r in pairs if get(now, n, r) > get(low, n, r)]
    for n, r in more:
        print(f"✗ {n}: {r} is {get(now, n, r)}, allowed {get(allowed, n, r)}")
        for rule, name, line, what in found:
            if (name, rule) == (n, r): print(f"    {name}:{line}: {what}")
    for n, r in fewer: print(f"✗ {n}: {r} is down to {get(now, n, r)} from {get(allowed, n, r)}. Well done: run scripts/design-check.py --lower and commit it")
    total = f"{len(found)} exceptions left (" + ", ".join(f"{k} {v}" for k, v in by.most_common()) + ")"
    if more or fewer:
        print(f"✗ {total}. See docs/ember/SYSTEM.md"); return 1
    print(f"✓ nothing new outside the design system. {total}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
