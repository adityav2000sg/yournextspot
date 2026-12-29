"""python3 logo.py <ChiliMark.png> <Bricolage SemiBold .ttf> <server/assets/pass/cards-2> <CardGlyph.png>

The one-ink Chili logo as the app's card draws it (mark, then "Chili"), for Wallet's two logo slots, and the mark alone for
the app. Drawn at 8x and brought down, so it is as sharp as the slot allows.
"""
import sys
from PIL import Image, ImageDraw, ImageFont
mark_f, font_f, out, glyph_f = sys.argv[1:]
mark = Image.open(mark_f).getchannel('A'); mark = mark.crop(mark.getbbox())
g = mark.resize((round(mark.width * 312 / mark.height), 312), Image.LANCZOS)
im = Image.new('RGBA', g.size, (0, 0, 0, 0)); im.putalpha(g); im.save(glyph_f, optimize=True)
INKS = {'': (255, 245, 235), '-dark': (42, 14, 13)}
# slot: (height in points, width or None to fit, left edge, mark height)
SLOTS = {'primaryLogo': (30, None, 0, 28), 'logo': (50, 160, 0, 28)}
for name, (h, w, left, mh) in SLOTS.items():
    U = 24
    m = mark.resize((round(mark.width * mh * U / mark.height), mh * U), Image.LANCZOS)
    font = ImageFont.truetype(font_f, round(mh * 20 / 26 * U))
    x1 = left * U + m.width + round(4.3 * U); l, t, r, b = font.getbbox('Chili', anchor='ls')
    W = w * U if w else x1 + r + U
    a = Image.new('L', (W, h * U), 0); a.paste(m, (left * U, (h - mh) * U // 2))
    ImageDraw.Draw(a).text((x1, h * U // 2 - (t + b) // 2 + round(1.2 * U)), 'Chili', font=font, fill=255, anchor='ls')
    for suffix, ink in INKS.items():
        for sc in (1, 2, 3):
            s = a.resize((round(W / U * sc), h * sc), Image.LANCZOS)
            i = Image.new('RGBA', s.size, ink + (0,)); i.putalpha(s)
            i.save(f"{out}/{name}{suffix}{'' if sc == 1 else f'@{sc}x'}.png", optimize=True)
