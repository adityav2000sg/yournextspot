"""python3 tools/logo/make.py app|server|android [repo folder]   (pip install shapely numpy pillow)

Draws every copy of the Chili logo from mark.py, straight into the repo. "server" and "android" live on main.
Leaves the web client's own old logo and the ribbon C on the cards alone.
"""
import glob, os, struct, sys, zlib
import numpy as np
from PIL import Image, ImageDraw, ImageFont
from shapely.affinity import affine_transform
from shapely.ops import unary_union
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mark
what = sys.argv[1]; ROOT = sys.argv[2] if len(sys.argv) > 2 else '.'
WINE, CREAM, GREEN = (135, 14, 30), (251, 243, 230), (85, 182, 101)

def alpha(g, w, h, ss=6):
    """A shape's coverage, w x h pixels, in pixel coordinates."""
    im = Image.new('L', (w*ss, h*ss), 0); d = ImageDraw.Draw(im)
    for q in (g.geoms if hasattr(g, 'geoms') else [g]):
        d.polygon([(x*ss-.5, y*ss-.5) for x, y in q.exterior.coords], fill=255)
    return im.resize((w, h), Image.BOX)
def on(bg, size=600, stem=GREEN):
    """The two-colour mark, centred on a picture. size is out of 1024 of the picture's short side."""
    im = bg.convert('RGB'); w, h = im.size; k = min(w, h)/1024
    for g, ink in zip(mark.mark(size), (CREAM, stem)):
        im.paste(ink, (0, 0), alpha(affine_transform(g, [k, 0, 0, k, w/2-512*k, h/2-512*k]), w, h, 4 if w > 600 else 8))
    return im
def glyph(h, gap):
    """One ink, cropped tight, h pixels tall. A wider gap keeps the stem apart from the pod at small sizes."""
    pod, stem = mark.raw(gap=gap); u = unary_union([pod, stem]); x0, y0, x1, y1 = u.bounds; k = h/(y1-y0)
    f = [k, 0, 0, k, -k*x0, -k*y0]; w = round((x1-x0)*k)
    return alpha(affine_transform(pod, f), w, h), alpha(affine_transform(stem, f), w, h)
def ink(a, rgb): i = Image.new('RGBA', a.size, rgb+(0,)); i.putalpha(a); return i
def both(h, gap): a, b = glyph(h, gap); return Image.fromarray(np.maximum(np.asarray(a), np.asarray(b)))
def save(im, p): p = os.path.join(ROOT, p); im.save(p, **({'quality': 92} if p.endswith('jpg') else {'optimize': True})); print(p, im.size)

def background(path):
    """An icon's gradient without the logo: the ground is fitted, and only used where the logo was."""
    im = Image.open(path).convert('RGB'); a = np.asarray(im).astype(float); n = 256
    s = np.asarray(im.resize((n, n), Image.BOX)).astype(float); y, x = np.mgrid[-1:1:n*1j, -1:1:n*1j]
    m = np.ones((n, n), bool); m[45:205, 55:200] = False
    basis = lambda x, y: np.stack([x**i*y**j for i in range(8) for j in range(8-i)], -1)
    P = basis(x, y)
    for tol in (30, 20, 14, 10):
        c = np.linalg.lstsq(P[m], s[m], rcond=None)[0]; m = np.abs(P@c-s).max(-1) < tol
    t = np.linspace(-1, 1, 1024); X, Y = np.meshgrid(t, t); fit = np.stack([(basis(X, Y)@c[:, q]) for q in range(3)], -1)
    d = np.maximum(np.abs(X)/.78, np.abs(Y)/.78); w = np.clip((1-d)/.12, 0, 1)[..., None]
    noise = np.random.default_rng(1).uniform(-.5, .5, fit.shape)
    return Image.fromarray(np.clip(np.where(w > 0, a*(1-w)+(fit+noise)*w, a)+.5, 0, 255).astype('uint8'))

flat = lambda w, h=None: Image.new('RGB', (w, h or w), WINE)
if what == 'app':
    R = 'native/YourNextSpot/'; A = R+'Resources/Assets.xcassets/'
    master = on(flat(1024))
    save(master, A+'AppIcon.appiconset/AppIcon.png'); save(master, R+'Watch/Assets.xcassets/AppIcon.appiconset/AppIcon.png')
    save(on(flat(600)), A+'Logo.imageset/Logo.png')
    for k in ('Night', 'Ember', 'Honey', 'Volt', 'Emerald', 'Titanium'):
        p = f'{A}AppIcon-{k}.appiconset/AppIcon-{k}.png'
        bg = os.path.join(os.path.dirname(os.path.abspath(__file__)), f'ground-{k}.png')
        if not os.path.exists(bg): background(os.path.join(ROOT, p)).save(bg, optimize=True)
        save(on(Image.open(bg), stem=CREAM if k in ('Volt', 'Emerald') else GREEN), p)
    # The same icons, small, for the picker in Settings: icon sets can't be loaded as pictures.
    for p in glob.glob(os.path.join(ROOT, A, 'AppIcon*.appiconset/*.png')):
        k = os.path.basename(p)[:-4]; Image.open(p).convert('RGB').resize((408, 408), Image.LANCZOS).save(os.path.join(ROOT, A, f'Look-{k}.imageset/look.jpg'), quality=92, subsampling=0)
    # And without the C, for the What's new film, which moves the C on its own.
    for k in ('Night', 'Ember', 'Honey', 'Volt', 'Emerald', 'Titanium'):
        g = os.path.join(os.path.dirname(os.path.abspath(__file__)), f'ground-{k}.png')
        save(Image.open(g).convert('RGB').resize((264, 264), Image.LANCZOS), f'{A}Ground-AppIcon-{k}.imageset/ground.jpg')
    for p in sorted(glob.glob(os.path.join(ROOT, R, 'Messages/Assets.xcassets/*/*.png'))):
        w, h = Image.open(p).size; save(on(flat(w, h), 680), os.path.relpath(p, ROOT))
    for s in (1, 2, 3):
        # iOS's launch screen can't know which icon was chosen, so it has only the C they all share, where the icon's own C
        # will be (OpeningIcon in AppIcons.swift).
        n = 88*s; f = [n/1024, 0, 0, n/1024, 0, 0]; c = alpha(affine_transform(unary_union(mark.mark(600)), f), n, n, 8)
        save(ink(c, WINE), f'{A}LaunchC.imageset/c@{s}x.png'); save(ink(c, CREAM), f'{A}LaunchC.imageset/c-dark@{s}x.png')
        save(ink(both(24*s, 30), (0, 0, 0)), f'{A}ChiliGlyph.imageset/chili@{s}x.png')
    save(ink(both(550, 18), (255, 255, 255)), A+'ChiliMark.imageset/ChiliMark.png')
    save(ink(both(312, 22), (0, 0, 0)), A+'CardGlyph.imageset/mark.png')
    save(ink(both(72, 30), (255, 246, 236)), R+'Widgets/OutGlyph.png')
elif what == 'server':
    S = 'server/assets/'; P = S+'pass/'
    n = Image.open(os.path.join(ROOT, S+'app-icon.jpg')).size[0]; save(on(flat(n)), S+'app-icon.jpg')
    for s in (1, 2, 3): save(on(flat(29*s), 680), P+f"icon{'' if s == 1 else f'@{s}x'}.png")
    h = struct.unpack('<HH', open(os.path.join(ROOT, P+'mark.alpha'), 'rb').read(4))[1]; a = both(h, 18)
    open(os.path.join(ROOT, P+'mark.alpha'), 'wb').write(struct.pack('<HH', *a.size)+zlib.compress(a.tobytes(), 9))
    # Wallet's two slots: (height, width or None to fit, mark height, word size, space before the word), in points.
    font_f = os.path.join(ROOT, S, 'bricolage-semibold.ttf')
    for folder, slots, two in (('', {'primaryLogo': (30, None, 28, 24, 1.5), 'logo': (50, 160, 38, 26, 2)}, True),
                               ('cards-2/', {'primaryLogo': (30, None, 28, 21.5, 2.3), 'logo': (50, 160, 28, 21.5, 2.3)}, False)):
        for name, (H, W, mh, fs, sp) in slots.items():
            U = 24; pod, stem = glyph(mh*U, 22); f = ImageFont.truetype(font_f, round(fs*U)); x1 = pod.width+round(sp*U)
            l, t, r, b = f.getbbox('Chili', anchor='ls'); w = W*U if W else x1+r+U
            body = Image.new('L', (w, H*U)); leaf = body.copy(); top = (H-mh)*U//2
            body.paste(pod, (0, top)); leaf.paste(stem, (0, top))
            ImageDraw.Draw(body).text((x1, H*U//2-(t+b)//2+round(1.2*U)), 'Chili', font=f, fill=255, anchor='ls')
            for suffix, c in (('', (255, 245, 235)), ('-dark', (42, 14, 13))):
                green = (GREEN if not suffix else (44, 128, 62)) if two else c
                for s in (1, 2, 3):
                    size = (round(w/U*s), H*s); B, L = (np.asarray(i.resize(size, Image.LANCZOS)).astype(float) for i in (body, leaf))
                    o = np.zeros(size[::-1]+(4,), 'uint8'); o[..., :3] = np.where((L > B)[..., None], green, c); o[..., 3] = np.clip(B+L, 0, 255)
                    save(Image.fromarray(o), f"{P}{folder}{name}{suffix}{'' if s == 1 else f'@{s}x'}.png")
elif what == 'android':
    D = 'android/app/src/main/res/'
    n = Image.open(os.path.join(ROOT, D+'drawable-nodpi/chili_logo.png')).size[0]; save(on(flat(n)), D+'drawable-nodpi/chili_logo.png')
    save(ink(both(72, 30), (0, 0, 0)), D+'drawable-nodpi/chili_glyph.png')
    for p in sorted(glob.glob(os.path.join(ROOT, D, 'mipmap-*/ic_launcher_foreground.png'))):
        n = Image.open(p).size[0]; save(on(flat(n), 500), os.path.relpath(p, ROOT))
