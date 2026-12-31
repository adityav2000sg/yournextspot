"""Gives each cut of Chili's title font Arabic letters, cut down from IBM Plex Sans Arabic SemiBold (OFL, npm @ibm/plex-sans-arabic).

Without them iOS draws an Arabic name in whatever Arabic font it likes, sometimes one far taller than the line.
usage: arabic-titles.py arabic.woff2 in.ttf out.ttf   (needs fonttools and brotli; start from cuts with no Arabic in them)"""
import sys
from fontTools.ttLib import TTFont
from fontTools.subset import Subsetter, Options
from fontTools.merge import Merger
from fontTools.ttLib.scaleUpem import scale_upem
import tempfile, os
arabic, src, out = sys.argv[1:4]
base = TTFont(src); own = set(base.getBestCmap())
a = TTFont(arabic); a.flavor = None
want = [c for r in ((0x600,0x6FF),(0x750,0x77F),(0x8A0,0x8FF),(0xFB50,0xFDFF),(0xFE70,0xFEFE)) for c in range(r[0], r[1]+1)] + [0x200C,0x200D,0x25CC]
want = [c for c in want if c not in own]
o = Options(); o.layout_features=['*']; o.layout_scripts=['arab']; o.hinting=False; o.notdef_outline=False; o.glyph_names=True
o.drop_tables += ['STAT','gasp','prep','DSIG','meta']
s = Subsetter(o); s.populate(unicodes=want); s.subset(a)
SCALE, LIFT = 0.88, 30   # so the dots under a final yeh stay inside the line, clear of what's below
scale_upem(a, round(1000*SCALE)); a['head'].unitsPerEm = 1000
gl = a['glyf']
for g in a.getGlyphOrder():
    if gl[g].numberOfContours > 0:
        gl[g].coordinates.translate((0, LIFT)); gl[g].recalcBounds(gl)
with tempfile.TemporaryDirectory() as d:
    p, q = os.path.join(d,'b.ttf'), os.path.join(d,'a.ttf'); a.save(q)
    b = TTFont(src); [b.__delitem__(t) for t in ('STAT','prep','gasp','GlyphOrder') if t in b and t!='GlyphOrder']; b.save(p)
    m = Merger().merge([p, q])
for t in ('name','STAT','prep','gasp'): 
    if t in base: m[t] = base[t]
for k in ('ascent','descent','lineGap'): setattr(m['hhea'], k, getattr(base['hhea'], k))
for k in ('sTypoAscender','sTypoDescender','sTypoLineGap','usWinAscent','usWinDescent','sxHeight','sCapHeight','fsSelection','usWeightClass','achVendID','panose','xAvgCharWidth'):
    setattr(m['OS/2'], k, getattr(base['OS/2'], k))
m['OS/2'].ulUnicodeRange1 = base['OS/2'].ulUnicodeRange1 | (1<<13)
m['OS/2'].ulUnicodeRange2 = base['OS/2'].ulUnicodeRange2 | (1<<31)
m['head'].fontRevision = base['head'].fontRevision; m['head'].macStyle = base['head'].macStyle
m.save(out)
