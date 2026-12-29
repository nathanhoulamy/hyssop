"""The flower in violet glass on a bright tile. python3 assets/icons/glass.py draws glass.png beside itself, and needs numpy and Pillow.

Everything is worked out on the 1024 grid of assets/icon.svg and halved at the end. Each petal is a pane: it knows how far each
point is from its edge, and from that come the bent light at the edge, the bright rim, the inner light and the shadow it casts.
What lies behind a pane may only add light to it, so a crossing is never darker than the petal itself."""
import os, re
import numpy as np
from PIL import Image
HERE = os.path.dirname(os.path.abspath(__file__))
# the outline of the tile and the flower of assets/icon.svg
TILE = "M 382.8 100 C 301.4 100 254.9 100 216.8 113.9 C 169 131.3 131.3 169 113.9 216.8 C 100 254.9 100 301.4 100 382.8 L 100 641.2 C 100 722.6 100 769.1 113.9 807.2 C 131.3 855 169 892.7 216.8 910.1 C 254.9 924 301.4 924 382.8 924 L 641.2 924 C 722.6 924 769.1 924 807.2 910.1 C 855 892.7 892.7 855 910.1 807.2 C 924 769.1 924 722.6 924 641.2 L 924 382.8 C 924 301.4 924 254.9 910.1 216.8 C 892.7 169 855 131.3 807.2 113.9 C 769.1 100 722.6 100 641.2 100 Z"
TOP = "M 536 450 C 640.5 412.9 717.4 416.3 738 342.5 C 754 288.5 732.7 244.5 684 232.3 C 647.5 223.2 608.8 232.6 589.5 255.8 C 586.1 226.9 560.6 193.7 524.1 184.6 C 475.4 172.5 431.5 201.4 414.9 257.1 C 393.6 333.2 462.5 366.6 536 450 Z"
RIGHT = "M 536 450 C 587 551.1 588.2 622.8 674.4 659.5 C 736.2 692.6 792 656.4 813 571.9 C 834.1 487.5 808.8 401.3 747 368.2 C 660.8 331.5 627 390.9 536 450 Z"
LOW = "M 536 450 C 381 514.3 268 511.9 237.8 633 C 215.5 722.1 248.3 793.4 319.6 811.2 C 373.2 824.5 433.2 791.2 461.8 747.7 C 466.4 799.5 506.7 844.1 559.8 857.3 C 630.6 875 692.1 829.3 713.6 743.2 C 742.8 626 642.4 576.1 536 450 Z"
LEFT = "M 536 450 C 483.2 356.1 480.9 288.6 387.6 280.6 C 317.5 280.8 254.9 344.2 234.2 427.6 C 213.4 511 245.8 568.4 315.9 568.2 C 409.2 576.2 443.7 514.3 536 450 Z"
LONG = "M 535.5 455 C 500.9 456.8 470.4 463.4 439.2 471.3 C 392.4 483.3 363.1 501.8 327.4 521.4 C 285.4 544.5 250.7 481.4 292.7 458.3 C 328.4 438.7 386 430.3 434.2 430.6 C 466.4 430.9 502.9 436.5 536.5 445 Z"
SHORT = "M 539 454 C 514 479.1 495.2 505 477 532.4 C 449.5 573.4 439.3 607.9 425.4 647.1 C 409.3 692.2 341.5 668.1 357.5 623 C 371.5 583.8 409.2 538.4 446 505.5 C 470.5 483.6 501.8 462.8 533 446 Z"
# the ends of each petal: where its shade begins and where it ends
ENDS = {"top": (542.1, 425.7, 604, 208.5), "right": (564.8, 457.7, 813, 571.9), "low": (526.4, 488.4, 440.2, 834.4), "left": (506.9, 443.3, 234.2, 427.6)}
N = 1024
Y, X = np.mgrid[0:N, 0:N].astype(np.float32) + .5

# ---- shapes ----
def outline(path):
    """The points of a path of M, L, C and Z (an arc is only used by the dot at the heart, which is drawn as a circle)."""
    points, at, t = [], None, np.linspace(0, 1, 25)[1:, None]
    for letter, rest in re.findall(r"([MLCZ])([^MLCZ]*)", path):
        v = np.array(re.findall(r"-?[\d.]+", rest), float).reshape(-1, 2)
        if letter in "ML": points += [v[0]]; at = v[0]
        for i in range(0, len(v) if letter == "C" else 0, 3):
            a, b, c = v[i:i + 3]
            points += list((1 - t) ** 3 * at + 3 * (1 - t) ** 2 * t * a + 3 * (1 - t) * t * t * b + t ** 3 * c); at = c
    return np.array(points)

def distance(path):
    """How far each point is from the outline: above 0 inside, below 0 outside."""
    p = outline(path).astype(np.float32); q = np.roll(p, -1, 0)
    (x0, y0), (x1, y1) = np.maximum(p.min(0).astype(int) - 24, 0), np.minimum(p.max(0).astype(int) + 24, N)
    part = np.s_[y0:y1, x0:x1]; X, Y = globals()["X"][part], globals()["Y"][part]
    best, inside = np.full(X.shape, 1e12, np.float32), np.zeros(X.shape, bool)
    for (ax, ay), (bx, by) in zip(p, q):
        ex, ey = bx - ax, by - ay
        if ex == 0 and ey == 0: continue
        s = np.clip(((X - ax) * ex + (Y - ay) * ey) / (ex * ex + ey * ey), 0, 1)
        np.minimum(best, (X - ax - s * ex) ** 2 + (Y - ay - s * ey) ** 2, out=best)
        if ey != 0: inside ^= ((ay > Y) != (by > Y)) & (X < ex * (Y - ay) / ey + ax)
    all = np.full((N, N), -24, np.float32); all[part] = np.maximum(np.where(inside, 1, -1) * np.sqrt(best), -24)
    return all

EDGE = 128
fx, fy = np.meshgrid(np.fft.rfftfreq(N + 2 * EDGE).astype(np.float32), np.fft.fftfreq(N + 2 * EDGE).astype(np.float32))
def blur(a, sigma):
    if a.ndim == 3: return np.stack([blur(a[..., i], sigma) for i in range(a.shape[2])], -1)
    big = np.pad(a.astype(np.float32), EDGE, mode="edge")
    return np.fft.irfft2(np.fft.rfft2(big) * np.exp(-2 * (np.pi * sigma) ** 2 * (fx ** 2 + fy ** 2)), s=big.shape)[EDGE:-EDGE, EDGE:-EDGE].astype(np.float32)

def move(a, dx, dy): return np.roll(a, (dy, dx), (0, 1))
cover = lambda d: np.clip(d + .5, 0, 1)

class Shape:
    def __init__(self, d):
        self.d, self.cover = d, cover(d)
        gy, gx = np.gradient(blur(d, 3)); size = np.maximum(np.hypot(gx, gy), 1e-3)
        self.nx, self.ny = -gx / size, -gy / size  # outwards
        self.deep = np.maximum(blur(np.maximum(d, 0), 9), 0)              # the same distance without a crease along the middle
        self.low = np.clip(blur(np.clip(self.ny, 0, 1) * self.cover, 10) / np.maximum(blur(self.cover, 10), .05), 0, 1)  # how much it faces the foot

def sample(a, x, y):
    x, y = np.clip(x - .5, 0, N - 1.001), np.clip(y - .5, 0, N - 1.001)
    i, j = x.astype(int), y.astype(int); u, v = (x - i)[..., None], (y - j)[..., None]
    return (a[j, i] * (1 - u) + a[j, i + 1] * u) * (1 - v) + (a[j + 1, i] * (1 - u) + a[j + 1, i + 1] * u) * v

# ---- colour ----
rgb = lambda h: np.array([int(h[i:i + 2], 16) for i in (1, 3, 5)], np.float32) / 255
def mix(a, b, t): return a + (b - a) * (t[..., None] if isinstance(t, np.ndarray) and t.ndim == 2 else t)
def screen(a, b): return 1 - (1 - a) * (1 - np.clip(b, 0, 1))
def ramp(ends, a, b):
    x1, y1, x2, y2 = ends; dx, dy = x2 - x1, y2 - y1
    return mix(rgb(a)[None, None], rgb(b)[None, None], np.clip(((X - x1) * dx + (Y - y1) * dy) / (dx * dx + dy * dy), 0, 1).astype(np.float32))
def lively(c, by):
    """More of the colour itself, at the same light."""
    grey = c @ np.array([.3, .59, .11], np.float32); return np.clip(grey[..., None] + (c - grey[..., None]) * by, 0, 1)

NIGHT = {"top": ("#A99BFF", "#DED7FF"), "right": ("#8674F6", "#BDB2FF"), "low": ("#523BD2", "#8371F6"), "left": ("#6A54E4", "#A192FF")}

BASE = dict(tile=("#2C1B9E", "#100650"), shades=NIGHT, body=1., fade=0., bevel=64, bend=60, through=0., rim=.9, line=2.4, edge=.30, vivid=1.12,
            glow=.10, foot=.35, dark=.35, shadow=.6, spill=.3, tile_rim=.6, white="#FFFFFF", white_low="#E8E3FF", frost=2, deepen=1.6, shade="#0A0338")
WHITE = np.ones(3, np.float32)

def pane(o, shape, colour, behind, ground):
    """One pane of glass over what is behind it. `ground` is the bare tile: what `behind` has more than it is light from another petal.
    body: how much of the light the pane keeps to itself, 1 is a solid colour. fade: how much clearer it gets towards the foot of the icon."""
    d, t = np.maximum(shape.d, 0), np.clip(shape.deep / o["bevel"], 0, 1)
    up, down = np.clip(-shape.ny, 0, 1), np.clip(shape.ny, 0, 1)
    body = o["body"] * (1 - o["fade"] * np.clip((Y - 200) / 660, 0, 1))
    body = body + (1 - body) * .55 * (1 - t) ** 2                              # there is more glass to look through at the edge
    colour = lively(colour, o["vivid"])
    thin = (1 - body)[..., None]
    out = screen(ground * thin, np.maximum(colour, 1e-3) ** (1 + o["deepen"] * thin) * (1 - .55 * thin))   # light is added to the tile; less glass is more of its hue, never grey
    if o["through"]:
        pull = o["bend"] * (1 - t) ** 2
        seen = sample(blur(behind, o["frost"]), X - shape.nx * pull, Y - shape.ny * pull)
        out = screen(out, np.clip(seen - ground, 0, 1) * o["through"])
    out = screen(out, colour * (o["glow"] * (1 - t) ** 2)[..., None])          # light gathered in the thickness of the edge
    out = screen(out, lively(colour, 1.35) * (o["foot"] * shape.low * (1 - t) ** 1.6)[..., None])   # and where it leaves the pane, at the foot
    out = out * (1 - (o["dark"] * (1 - .6 * down) * np.exp(-((d - o["line"] * 2.4) / (o["line"] * 1.5)) ** 2))[..., None] * (1 - colour) * .8)  # a thin dark line inside of the rim
    lit = o["rim"] * np.clip(.28 + .72 * up ** 1.2 + .4 * down ** 2, 0, 1)
    band = np.clip(1 - np.abs(d - o["line"] / 2) / (o["line"] / 2 + .5), 0, 1)
    out = mix(out, mix(lively(colour, 1.6), WHITE, .6), np.clip(band * lit, 0, 1))
    return screen(out, mix(colour, WHITE, .3) * (np.exp(-d / 8) * up ** 1.5 * o["edge"])[..., None])

def cast(o, picture, shape, colour, strength=1., near=7, far=26, drop=14):
    """The shadow of a pane: a close one that parts it from what is below, a wide one, and some of its own colour."""
    close, wide = blur(move(shape.cover, 0, 4), near), blur(move(shape.cover, 0, drop), far)
    out = mix(picture, picture * mix(rgb(o["shade"]), picture, .45), np.clip((close * .55 + wide * .6) * o["shadow"] * strength, 0, 1))
    return screen(out, colour * (wide * o["spill"] * .35)[..., None])

def draw(name, shapes, **change):
    o = {**BASE, **change}
    ground = ramp((512, 100, 512, 924), *o["tile"])
    tile, up = shapes["tile"], np.clip(-shapes["tile"].ny, 0, 1)
    colours = {k: ramp(ENDS[k], *o["shades"][k]) for k in ENDS}
    picture = ground
    for k in ("top", "right", "low", "left"):
        new = pane(o, shapes[k], colours[k], picture, ground)
        shaded = cast(o, picture, shapes[k], colours[k])
        if k == "left": shaded = mix(shaded, picture, shapes["top"].cover)          # it lies under the top one
        picture = mix(shaded, new, shapes[k].cover)
    # the ring closes: the top petal lies on the left one too, in the wedge where night has it so
    wedge = cover((-1358.4 * (Y - 450) + 338.7 * (X - 536)) / 1400) * cover(-(338.7 * (Y - 450) + 1358.4 * (X - 536)) / 1400)
    alone = pane(o, shapes["left"], colours["left"], ground, ground)
    below = mix(ground, alone, shapes["left"].cover)
    new = pane(o, shapes["top"], colours["top"], below, ground)
    for k in ("right", "low"): new = cast(o, new, shapes[k], colours[k])
    shaded = cast({**o, "spill": 0}, picture, shapes["top"], colours["top"])
    picture = mix(picture, shaded, shapes["left"].cover * wedge * (1 - shapes["top"].cover))
    picture = mix(picture, new, shapes["top"].cover * wedge)
    # the stamens: thick white glass
    s = shapes["stamens"]
    white = mix(rgb(o["white"])[None, None], rgb(o["white_low"])[None, None], np.clip((Y - 440) / 230, 0, 1))
    glass = pane({**o, "bevel": 30, "bend": 26, "through": 0, "glow": 0, "foot": 0, "dark": 0, "rim": 1, "edge": .5, "vivid": 1, "body": o.get("stamen", .97), "fade": 0}, s, white, picture, picture)
    lower = np.clip(s.ny, 0, 1) * np.exp(-np.maximum(s.d, 0) / 13)
    glass = mix(glass, glass * mix(rgb("#8F7CF0"), np.ones(3, np.float32), .35), np.clip(lower * .55, 0, 1))
    picture = mix(cast({**o, "spill": 0}, picture, s, white, .85, 6, 18, 12), glass, s.cover)
    # the tile: a light that hugs its edge, strongest above
    e = np.maximum(tile.d, 0)
    light = o["tile_rim"] * ((.35 + .65 * up + .2 * np.clip(tile.ny, 0, 1)) * np.exp(-e / 5.5) + .22 * (.3 + .7 * up) * np.exp(-e / 20))
    picture = screen(picture, mix(lively(ground, 1.2) * 1.6, np.ones(3, np.float32), .35) * light[..., None])
    # a bright tile needs a fine line, or it is lost on a white window
    picture = mix(picture, rgb("#8F88B8")[None, None], .42 * np.exp(-e / 3.2))
    a = tile.cover[..., None]
    full = np.concatenate([np.clip(picture, 0, 1) * a, a], -1).reshape(N // 2, 2, N // 2, 2, 4).mean((1, 3))
    full[..., :3] /= np.maximum(full[..., 3:], 1e-6)
    Image.fromarray((np.clip(full, 0, 1) * 255 + .5).astype(np.uint8), "RGBA").save(f"{HERE}/{name}.png", optimize=True)

# violet glass on a tile as bright as the day
SHADES = {"top": ("#9C8BFF", "#C3B8FF"), "right": ("#7B66F5", "#A595FF"), "low": ("#4327CC", "#6B55EE"), "left": ("#5A41E0", "#8B78FB")}
LOOK = dict(tile=("#FFFFFF", "#ECEAF6"), shades=SHADES, shade="#8F82DC", tile_rim=.2, shadow=.6, spill=0, foot=.5, bevel=90, edge=.1, dark=.6)

if __name__ == "__main__":
    shapes = {k: Shape(distance(p)) for k, p in dict(tile=TILE, top=TOP, right=RIGHT, low=LOW, left=LEFT).items()}
    dot = 6.2 - np.hypot(X - 536, Y - 450)
    shapes["stamens"] = Shape(np.maximum(np.maximum(distance(LONG), distance(SHORT)), dot))
    draw("glass", shapes, **LOOK)
