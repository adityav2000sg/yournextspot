"""python3 shrink.py <in> <out>: brings the 8x drawings down to size (pip install numpy pillow).

Full colour, never a palette: 256 colours made the light look grainy. The resize works in floats and a half-step of noise
goes on before rounding, so the soft gradients do not band.
"""
import os, sys
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from PIL import Image
# Pixels per point. Wallet stretches the poster past its nominal size on the big iPhones, so its @3x file is really 4x.
SIZES = {'card': {3: 4}, 'cardpro': {3: 4}, 'poster': {2: 2, 3: 4}, 'strip': {2: 2, 3: 3}, 'hero': {3: 4}, 'herolight': {3: 4}}
Image.MAX_IMAGE_PIXELS = None
src, out = sys.argv[1:3]
def one(n):
    key, kind = n[:-4].rsplit('-', 1)
    im = Image.open(os.path.join(src, n)).convert('RGB'); W, H = im.size
    bands = [b.convert('F') for b in im.split()]
    for name, px in SIZES[kind].items():
        w, h = W * px // 8, H * px // 8
        a = np.stack([np.asarray(b.resize((w, h), Image.LANCZOS)) for b in bands], -1)
        a = a + np.random.default_rng(7).random((h, w, 1)) - 0.5
        r = Image.fromarray(np.clip(np.rint(a), 0, 255).astype('uint8'))
        f = os.path.join(out, f'{key}-{kind}@{name}x')
        if kind in ('poster', 'strip'): r.save(f + '.png', optimize=True)
        else: r.save(f + '.jpg', quality=94, subsampling=0, optimize=True, progressive=True)
if __name__ == '__main__':
    os.makedirs(out, exist_ok=True)
    with ProcessPoolExecutor(3) as p: list(p.map(one, sorted(os.listdir(src))))
