"""python3 shrink.py <in> <out>: small PNGs with libimagequant (pip install imagequant pillow), JPEGs for the Passport heroes."""
import os, sys
from concurrent.futures import ProcessPoolExecutor
import imagequant
from PIL import Image
src, out = sys.argv[1:3]
def one(n):
    im = Image.open(os.path.join(src, n))
    if '-hero' in n or '-card' in n: im.convert('RGB').save(os.path.join(out, n[:-3] + 'jpg'), quality=90, optimize=True, progressive=True)
    else: imagequant.quantize_pil_image(im.convert('RGBA'), dithering_level=1.0, max_colors=256, min_quality=0, max_quality=95).save(os.path.join(out, n), optimize=True)
if __name__ == '__main__':
    os.makedirs(out, exist_ok=True)
    with ProcessPoolExecutor() as p: list(p.map(one, sorted(os.listdir(src))))
