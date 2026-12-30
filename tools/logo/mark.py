"""The Chili mark (30 Dec 2026, "one curve"), drawn from numbers: a pod whose outer edge is a true circle, thinning from the
shoulder to the tip, and a cap that sits on the shoulder with one gap. mark() gives (pod, stem) in a 1024 icon. pip install shapely numpy."""
import math, numpy as np
from shapely.affinity import affine_transform
from shapely.geometry import Polygon, Point
from shapely.ops import unary_union

def bez(p0, p1, p2, p3, n=80):
    t = np.linspace(0, 1, n)[:, None]; p0, p1, p2, p3 = map(np.array, (p0, p1, p2, p3))
    return (1-t)**3*p0 + 3*(1-t)**2*t*p1 + 3*(1-t)*t*t*p2 + t**3*p3
def ribbon(center, width):
    d = np.gradient(center, axis=0); d /= np.linalg.norm(d, axis=1)[:, None]; n = np.c_[-d[:, 1], d[:, 0]]; w = width[:, None]/2
    parts = [Polygon(np.vstack([center+n*w, (center-n*w)[::-1]])).buffer(0)]
    parts += [Point(*center[i]).buffer(width[i]/2, quad_segs=48) for i in (0, -1) if width[i] > 2]
    return unary_union(parts)
def fillet(g, r): return g.buffer(r, quad_segs=48).buffer(-r, quad_segs=48)
def smooth(spine, n, k):
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(spine, axis=0), axis=1))]; u = np.linspace(0, s[-1], n)
    q = np.c_[np.interp(u, s, spine[:, 0]), np.interp(u, s, spine[:, 1])]
    pad = np.vstack([2*q[0]-q[k:0:-1], q, 2*q[-1]-q[-2:-k-2:-1]]); ker = np.hanning(k+2)[1:-1]; ker /= ker.sum()
    return np.c_[np.convolve(pad[:, 0], ker, 'same'), np.convolve(pad[:, 1], ker, 'same')][k:-k]
def taper(n, fat, hold, pw):
    t = np.linspace(0, 1, n); w = fat*(1-np.clip((t-hold)/(1-hold), 0, 1)**pw)
    k = n//7 | 1; ker = np.hanning(k+2)[1:-1]; ker /= ker.sum()
    sm = np.convolve(np.pad(w, k//2, mode='edge'), ker, 'valid'); b = np.clip((1-t)/.12, 0, 1)
    return np.maximum(sm*b+w*(1-b), 1)
def raw(fat=144, R=248, c=(500, 552), gap=15):
    n = 900; w = taper(n, fat, .36, 1.75); a = np.radians(np.linspace(-47, -350, n)); r = R-w/2
    spine = np.c_[c[0]+r*np.cos(a), c[1]+r*np.sin(a)]; pod = fillet(ribbon(spine, w), 70)
    u = np.array([math.cos(math.radians(-38)), math.sin(math.radians(-38))]); rh = w[0]/2; o = spine[0]+u*rh*.74
    cap = Point(*o).buffer(rh*1.06, quad_segs=90).difference(pod.buffer(gap, quad_segs=48))
    cap = cap if cap.geom_type == 'Polygon' else max(cap.geoms, key=lambda x: x.area)
    cap = cap.buffer(-3).buffer(3, quad_segs=32); x, y = o+u*rh*1.06
    line = bez((x-26, y+18), (x+8, y-22), (x+22, y-76), (x+84, y-84))
    stem = ribbon(smooth(line, 200, 21), np.linspace(68, 52, 200)).difference(pod.buffer(gap))
    return pod, fillet(unary_union([cap, stem]), 26).difference(pod.buffer(gap))
def mark(size=600):
    """Centred on weight: the light stem doesn't push the c down and left."""
    b, g = raw(); u = b.union(g); x0, y0, x1, y1 = u.bounds; k = size/max(x1-x0, y1-y0); bx = b.bounds
    cx = .6*(x0+x1)/2+.4*(bx[0]+bx[2])/2; cy = .6*(y0+y1)/2+.4*(bx[1]+bx[3])/2
    f = lambda q: affine_transform(q, [k, 0, 0, k, 512-k*cx, 512-k*cy])
    return f(b), f(g)
