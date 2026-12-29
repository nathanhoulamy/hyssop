"""Draws the icon "paper", a printed paper held by a binder clip: python3 assets/icons/paper.py [TARGET.png] [SIZE] draws paper.png beside itself. Needs numpy and Pillow."""
import math, os, re, sys
import numpy as np
from PIL import Image, ImageDraw
HERE = os.path.dirname(os.path.abspath(__file__))
TILE = "M 382.8 100 C 301.4 100 254.9 100 216.8 113.9 C 169 131.3 131.3 169 113.9 216.8 C 100 254.9 100 301.4 100 382.8 L 100 641.2 C 100 722.6 100 769.1 113.9 807.2 C 131.3 855 169 892.7 216.8 910.1 C 254.9 924 301.4 924 382.8 924 L 641.2 924 C 722.6 924 769.1 924 807.2 910.1 C 855 892.7 892.7 855 910.1 807.2 C 924 769.1 924 722.6 924 641.2 L 924 382.8 C 924 301.4 924 254.9 910.1 216.8 C 892.7 169 855 131.3 807.2 113.9 C 769.1 100 722.6 100 641.2 100 Z"
N, FINE = 1024, 4
Y, X = np.mgrid[0:N, 0:N] + .5

def points(d, steps=24):
    """The corners of a path of M, L, C and Z."""
    out, at = [], (0, 0)
    for c, rest in re.findall(r"([MLCZ])([^MLCZ]*)", d):
        v = [float(n) for n in re.findall(r"-?[\d.]+", rest)]
        if c in "ML": at = tuple(v[:2]); out.append(at)
        for i in range(0, len(v) if c == "C" else 0, 6):
            p = [at, *zip(v[i:i+6:2], v[i+1:i+6:2])]
            for k in range(1, steps + 1):
                t = k / steps; w = ((1-t)**3, 3*t*(1-t)**2, 3*t*t*(1-t), t**3)
                out.append((sum(a * q[0] for a, q in zip(w, p)), sum(a * q[1] for a, q in zip(w, p))))
            at = p[3]
    return out
def mask(paint):
    im = Image.new("L", (N * FINE, N * FINE)); paint(ImageDraw.Draw(im)); return np.asarray(im.reduce(FINE), np.float32) / 255
def shape(d, move=lambda x, y: (x, y)):
    p = [move(*q) for q in (points(d) if isinstance(d, str) else d)]
    return mask(lambda g: g.polygon([(x * FINE, y * FINE) for x, y in p], fill=255))
def box(x0, y0, x1, y1, r=0): return mask(lambda g: g.rounded_rectangle([x0 * FINE, y0 * FINE, x1 * FINE - 1, y1 * FINE - 1], r * FINE, fill=255))
def line(p, w):
    """A line of width w with round ends through the points p."""
    def paint(g):
        r = w * FINE / 2
        for (a, b), (c, d) in zip(p, p[1:]):  # a round pen, set down every half unit
            n = int(math.hypot(c - a, d - b) * 2) + 1
            for k in range(n + 1): x, y = (a + (c - a) * k / n) * FINE, (b + (d - b) * k / n) * FINE; g.ellipse([x - r, y - r, x + r, y + r], fill=255)
    return mask(paint)
def curve(*p, steps=60): return points("M {} {} C {} {} {} {} {} {}".format(*[v for q in p for v in q]), steps)
def blur(m, s):
    k = np.exp(-.5 * (np.arange(-int(3*s) - 1, int(3*s) + 2) / s) ** 2); k /= k.sum(); r = len(k) // 2
    for _ in (0, 1):
        q = np.pad(m, ((r, r), (0, 0)), mode="constant"); n = len(q) + len(k)
        m = np.fft.irfft(np.fft.rfft(q, n, 0) * np.fft.rfft(k, n)[:, None], n, 0)[2*r:2*r + N].T
    return np.clip(m, 0, 1).astype(np.float32)
def shift(m, dx, dy): return np.roll(m, (dy, dx), (0, 1))
def rgb(c): return np.array([int(c[i:i+2], 16) for i in (1, 3, 5)], np.float32) / 255 if isinstance(c, str) else np.asarray(c, np.float32)
def ramp(t, *stops):
    """Colours along t: ramp(t, (0, "#..."), (1, "#..."))."""
    c = np.array([rgb(s[1]) for s in stops]); return np.stack([np.interp(t, [s[0] for s in stops], c[:, i]) for i in range(3)], -1)
def down(a, b, y0=100, y1=924): return ramp((Y - y0) / (y1 - y0), (0, a), (1, b))
def across(a, b, x0=100, x1=924): return ramp((X - x0) / (x1 - x0), (0, a), (1, b))
SHAPE = shape(TILE)
class Picture:
    def __init__(self, ground): self.c = np.broadcast_to(ground, (N, N, 3)).copy()
    def put(self, m, colour, a=1.):
        m = (m * a)[..., None]; self.c = self.c * (1 - m) + (rgb(colour) if isinstance(colour, str) else colour) * m
    def dim(self, m, colour, a=1.):
        """Ink or marker: the colour is multiplied, so what lies under it stays."""
        m = (m * a)[..., None]; self.c = self.c * (1 - m + rgb(colour) * m)
    def shade(self, m, dy=8, s=10, a=.25, dx=0, inside=1., colour="#14102A"):
        self.put(blur(shift(m, dx, dy), s) * (1 - m) * inside, colour, a)
    def part(self, m, colour, light=.6, dark=.18, w=3):
        """A part with a bright upper edge and a dark lower one."""
        self.put(m, colour); self.put(m * (1 - shift(m, 0, w)), "#FFFFFF", light); self.put(m * (1 - shift(m, 0, -w)), "#000000", dark)
    def finish(self, glow=.6, rim=.9, edge=.0):
        """The light on the edge of the tile, as macOS draws it."""
        self.put(SHAPE * np.clip(1.5 - 1.5 * blur(SHAPE, 15), 0, 1), "#FFFFFF", glow)
        self.put(blur(SHAPE * (1 - shift(SHAPE, 0, 7)), 1.2), "#FFFFFF", rim); self.put(blur(SHAPE * (1 - shift(SHAPE, 0, -7)), 1.2), "#FFFFFF", rim)
        if edge: self.put(SHAPE * np.clip(2 - 2 * blur(SHAPE, 2.2), 0, 1), "#3B3560", edge)
        c = np.clip(self.c, 0, 1)
        return Image.fromarray((np.dstack([c * (SHAPE > 0)[..., None], SHAPE]) * 255 + .5).astype(np.uint8), "RGBA")
PAPER = lambda: down("#FAFAFA", "#EDEDEF")
def bar(p, x, y, w, h, colour="#BDBDC2"): p.put(box(x, y, x + w, y + h, h / 2), colour)
def page(p, title=502, first=608, step=64, rows=3):
    """The printed page: title, two columns whose lines fall on whole pixels at 32, the stack at the foot."""
    for i, y in enumerate((838, 869, 898)):
        p.put(np.clip(Y - y, 0, 1), ("#F8F8FA", "#F2F2F5", "#ECECF0")[i]); p.put(np.exp(-np.clip(Y - y, 0, None) / 8.) * (Y > y), "#2A2640", .30)
    bar(p, 262, title, 500, 54, "#4C4A54")
    for i in range(rows): bar(p, 200, first + i * step, 292, 32); bar(p, 532, first + i * step, (292 if i < rows - 1 else 170), 32)
def edge(p, y, ground):
    """The upper edge of the paper at y, and the ground above it."""
    p.put(np.clip(y - Y, 0, 1), ground); p.put(np.exp(-np.clip(y - Y, 0, None) / 13.) * (Y < y), "#1A1440", .26); p.put((Y >= y) * np.clip(y + 4 - Y, 0, 1), "#FFFFFF", .9)
def wire(top, bot, loop, foot=88, neck=46, wide=95, neck_up=8, side=74):
    """The handle: out of the lips, up in front of the body, a neck, a loop."""
    n = top - neck_up
    r = [(foot, bot - 30), (neck + 3, n + 8)] + curve((neck + 3, n + 8), (neck - 4, n - 22), (wide, loop + side + 34), (wide, loop + side)) + curve((wide, loop + side), (wide, loop + side * .38), (wide * .56, loop), (0, loop))
    return [(512 - x, y) for x, y in r] + [(512 + x, y) for x, y in reversed(r)]
def clip(p, top, bot, loop, half=(196, 222), w=25):
    """A binder clip with its handle up: the face, the wire in front of it, the two rolled lips that hold the wire."""
    a, b = half; h = bot - top
    face = shape(f"M {512-a+16} {top} L {512+a-16} {top} C {512+a-6} {top} {512+a} {top+6} {512+a+2} {top+16} L {512+b-3} {bot-18} L {512-b+3} {bot-18} L {512-a-2} {top+16} C {512-a} {top+6} {512-a+6} {top} {512-a+16} {top} Z")
    curls = np.maximum(box(512 - b, bot - 50, 512 - 66, bot, 21), box(512 + 66, bot - 50, 512 + b, bot, 21))
    p.shade(np.maximum(face, curls), 14, 15, .42)
    p.put(face, ramp((Y - top) / h, (0, "#7A66F4"), (.10, "#6550E6"), (.70, "#432DC2"), (1, "#2F1BA0"))); p.put(face * (1 - shift(face, 0, 4)), "#CFC6FF", .75)
    q = wire(top, bot, loop); m = line(q, w)
    p.shade(m, 8, 7, .50, 4); p.put(m, "#656373"); p.put(blur(line([(x - 2, y - 3) for x, y in q], 10), 1.8), "#FFFFFF", .97)
    p.shade(curls, 4, 7, .45, 0, face); p.put(curls, ramp((Y - bot + 50) / 50, (0, "#5A45DC"), (.30, "#9585FC"), (.62, "#4D37D0"), (1, "#28158A")))
def paper():
    """A printed paper in two columns, a stack of its pages held by a binder clip whose handle stands up over their edge."""
    p = Picture(PAPER()); page(p); edge(p, 314, down("#E4E3EA", "#D3D2DB", 100, 314)); clip(p, 284, 448, 137)
    return p.finish(glow=.32, rim=.8, edge=.30)

if __name__ == "__main__":
    size = int(sys.argv[2]) if len(sys.argv) > 2 else 512
    paper().resize((size, size), 3).save(sys.argv[1] if len(sys.argv) > 1 else HERE + "/paper.png")
