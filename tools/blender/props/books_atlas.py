"""The book atlas: 256 painted spines in the styles of real editions, serif lettering (EB Garamond, SIL OFL 1.1, rasterised
by make_serif.py into serif.npz), covers, page edges and bookends. Interiors' books (scripts/nordic/interiors/books.gd)
draw from it; the props' own atlas (atlas.py) stays as it is for the baked props.

    books_atlas.build(out_dir)        # writes <out_dir>/books.jpg (4096 x 2048, sRGB) and books.json (the cells)

Editions are evoked by their conventions, never copied: a black paperback spine with a coloured band, a green or red
cloth Loeb-style hardback with gilt rules, a gilt-ruled cloth Everyman-style volume with a lozenge, a pale paperback
with dark bands, a worn calf binding with raised bands and a coloured label, a modern paperback, a dust jacket, a
Bible in black leather. No publisher's name, mark or trade dress: the lettering is the real author and title.

Layout (pixels, row 0 at the top):
    y    0..1472   256 spines, 64 x 368 each, 64 to a row, every one a real book: TITLED in two or three editions, then EXTRA
    y 1472..1792   16 covers, 256 x 320 each
    y 1792..2048   page edges (cream, white, aged, gilt, red, dark: 256 x 256 each), bookends (brass, stone, iron: 128 x 256)

books.json also says each spine's family (its edition style, so a run of a set stays in one binding), a thickness and a
height multiplier (a Bible is thick, a paperback tall and slim) and its page edge. Same seeds, same atlas, byte for byte.
"""
from __future__ import annotations

import json
import math
from pathlib import Path

import sys

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import atlas as A  # noqa: E402
SS = A.SS
SW, SH = 64, 368
COLS, ROWS = 64, 4
SPINES = COLS * ROWS
CW, CH, CCOLS = 256, 320, 16
COVER_Y = SH * ROWS
STRIP_Y = COVER_Y + CH
WIDTH, HEIGHT = 4096, 2048
PAGE_KINDS = ("cream", "white", "aged", "gilt", "red", "dark")
BOOKENDS = ("bookend_brass", "bookend_stone", "bookend_iron")
W, H = SW * SS, SH * SS

# ---- serif lettering ----------------------------------------------------------------------------------------

_Z = np.load(HERE / "serif.npz")
_CHARS = str(_Z["chars"])
_ADV = _Z["advance"]
_GLYPH = {c: _Z["g%d" % ord(c)].astype(np.float32) / 255.0 for c in _CHARS}
_CAP = 0.65 * float(_Z["em"])      # EB Garamond's cap height in glyph pixels


def _area(m, new, axis):
    m = np.moveaxis(m, axis, 0)
    n = m.shape[0]
    c = np.concatenate([np.zeros((1,) + m.shape[1:]), np.cumsum(m, axis=0)])
    e = np.linspace(0, n, new + 1)
    i = np.minimum(np.floor(e).astype(int), n - 1)
    f = (e - i).reshape((-1,) + (1,) * (m.ndim - 1))
    cv = c[i] + (c[np.minimum(i + 1, n)] - c[i]) * f
    return np.moveaxis((cv[1:] - cv[:-1]) / (n / new), 0, axis)


def _resize(m, s):
    if abs(s - 1) < 1e-3:
        return m
    h, w = m.shape
    nh, nw = max(1, round(h * s)), max(1, round(w * s))
    if s < 1:
        return np.clip(_area(_area(m, nh, 0), nw, 1), 0, 1)
    ys = np.linspace(0, h - 1, nh)
    xs = np.linspace(0, w - 1, nw)
    y0, x0 = np.floor(ys).astype(int), np.floor(xs).astype(int)
    y1, x1 = np.minimum(y0 + 1, h - 1), np.minimum(x0 + 1, w - 1)
    fy, fx = (ys - y0)[:, None], (xs - x0)[None, :]
    top = m[y0][:, x0] * (1 - fx) + m[y0][:, x1] * fx
    bottom = m[y1][:, x0] * (1 - fx) + m[y1][:, x1] * fx
    return top * (1 - fy) + bottom * fy


def _crop(m):
    rows = np.where(m.max(axis=1) > 0.02)[0]
    cols = np.where(m.max(axis=0) > 0.02)[0]
    if len(rows) == 0:
        return np.zeros((1, 1), np.float32)
    return m[rows[0]:rows[-1] + 1, cols[0]:cols[-1] + 1]


def compose(text, tracking=0.06, weight=0):
    """A line of text as a mask at glyph size (cropped to its ink); tracking in ems."""
    pen, parts = 0.0, []
    em = float(_Z["em"])
    for ch in text:
        if ch not in _GLYPH:
            ch = ch.upper() if ch.upper() in _GLYPH else " "
        g = _GLYPH[ch]
        parts.append((int(round(pen)), g))
        pen += _ADV[_CHARS.index(ch)] + tracking * em
    total = int(math.ceil(max([x + g.shape[1] for x, g in parts] + [1])))
    out = np.zeros((g.shape[0], total), np.float32)
    for x, g in parts:
        out[:, x:x + g.shape[1]] = np.maximum(out[:, x:x + g.shape[1]], g)
    for k in range(weight):
        out = np.maximum(out, np.pad(out, ((0, 0), (1, 0)))[:, :-1])
        out = np.maximum(out, np.pad(out, ((1, 0), (0, 0)))[:-1])
    return _crop(out)


def balanced_lines(text, n):
    words = text.split(" ")
    if n <= 1 or len(words) < n:
        return [text]
    best, target = None, len(text) / n
    # Greedy fill to the target length, the remainder in the last line.
    lines, line = [], ""
    for word in words:
        if line and len(line) + 1 + len(word) / 2 > target and len(lines) < n - 1:
            lines.append(line)
            line = word
        else:
            line = (line + " " + word).strip()
    lines.append(line)
    return lines


def block(text, cap_max, max_w, max_h, tracking=0.06, weight=0, max_lines=3, gap=0.45):
    """The text as one to `max_lines` centred lines, at the largest cap height up to cap_max that fits max_w x max_h;
    the number of lines is whichever gives the biggest letters. A mask, laid out horizontally."""
    best = None
    for n in range(1, max_lines + 1):
        lines = balanced_lines(text, n)
        if n > 1 and len(lines) < n:
            break
        masks = [compose(line, tracking, weight) for line in lines]
        wide = max(m.shape[1] for m in masks)
        tall = sum(m.shape[0] for m in masks) + (len(masks) - 1) * gap * _CAP
        s = min(cap_max / _CAP, max_w / wide, max_h / tall)
        if best is None or s > best[0] * 1.02:
            best = (s, masks)
    s, masks = best
    gap_px = int(round(gap * _CAP))
    wide = max(m.shape[1] for m in masks)
    rows = []
    for k, m in enumerate(masks):
        pad = wide - m.shape[1]
        rows.append(np.pad(m, ((0, 0), (pad // 2, pad - pad // 2))))
        if k < len(masks) - 1:
            rows.append(np.zeros((gap_px, wide), np.float32))
    return np.clip(_resize(np.concatenate(rows, axis=0), s), 0, 1)


def _lettering(text, px, max_w, max_h):
    """A drop-in for atlas.lettering (the legacy painters): the serif, caps height up to 6 * px."""
    return block(text, 6 * px, max_w, max_h, 0.08, 0, 1)


A.lettering = _lettering


def title_case(text):
    small = {"AND", "OF", "THE", "TO", "A", "ON", "IN", "UNTO", "OR"}
    words = [w if w in ("I", "II", "III") else w.capitalize() if (w not in small or k == 0) else w.lower() for k, w in enumerate(text.split(" "))]
    return " ".join(words)


# ---- painting helpers ---------------------------------------------------------------------------------------

def paint(img, rng, mask, x, y, color, alpha=0.95, rub=0.0, sheen=0.0):
    """Ink or gilt through a mask with its top left at (x, y): `rub` wears the lettering away in patches, `sheen`
    varies the colour (gilt catches the light unevenly)."""
    h, w = mask.shape
    x0, y0, x1, y1 = max(0, x), max(0, y), min(img.shape[1], x + w), min(img.shape[0], y + h)
    if x1 <= x0 or y1 <= y0:
        return
    m = mask[y0 - y:y1 - y, x0 - x:x1 - x].astype(np.float64) * alpha
    if rub > 0:
        wear = A.fbm(rng, y1 - y0, x1 - x0, 14, 2)
        m = m * np.clip(1.0 - np.clip(wear - (0.78 - rub * 0.5), 0, 1) * 5.0 * rub, 0.25, 1.0)
    col = np.asarray(color, np.float64)
    if sheen > 0:
        lift = (A.fbm(rng, y1 - y0, x1 - x0, 20, 2) - 0.5) * sheen
        col = col[None, None, :] * (1.0 + lift[..., None])
    m = m[..., None]
    img[y0:y1, x0:x1] = img[y0:y1, x0:x1] * (1 - m) + col * m


def vertical(img, rng, text, cx, cy, span, thick, cap, color, alpha=0.95, rub=0.0, tracking=0.06, weight=0, sheen=0.0,
             max_lines=3, up=False):
    """Text reading down the spine (or up), centred at (cx, cy), at most `span` long and `thick` across."""
    mask = block(text, cap, span, thick, tracking, weight, max_lines)
    mask = np.rot90(mask, 1 if up else -1)
    paint(img, rng, mask, int(cx - mask.shape[1] / 2), int(cy - mask.shape[0] / 2), color, alpha, rub, sheen)
    return mask


def across(img, rng, text, cy, cap, color, alpha=0.95, rub=0.0, tracking=0.06, weight=0, maxw=0.84, sheen=0.0, max_lines=3):
    mask = block(text, cap, W * maxw, cap * 5, tracking, weight, max_lines)
    paint(img, rng, mask, int((W - mask.shape[1]) / 2), int(cy - mask.shape[0] / 2), color, alpha, rub, sheen)
    return mask


def begin(rng, colour, kind="cloth"):
    img = np.zeros((H, W, 3))
    if kind == "paper":
        img[:] = colour
        img *= (0.97 + 0.06 * A.fbm(rng, H, W, 40))[..., None]
        img += rng.normal(0, 0.008, img.shape)
    elif kind == "matte":
        img[:] = colour
        img *= (0.96 + 0.08 * A.fbm(rng, H, W, 64))[..., None]
        img += rng.normal(0, 0.006, img.shape)
    else:
        A.material(img, rng, np.array(colour), kind)
    return img


def rules(img, ys, color, alpha=0.9, inset=0.08, width=3):
    for y in ys:
        A.rect(img, W * inset, y, W * (1 - inset), y + width, color, alpha)


def band(img, y0, y1, colour, alpha=1.0):
    A.rect(img, 0, y0, W, y1, colour, alpha)


def raised(img, y, colour, thick=0.009, rules_=True, gilt=None):
    """A raised band across a leather spine at y: a dark lower edge, a bright upper, double gilt rules either side."""
    colour = np.array(colour)
    gilt = A.GILT if gilt is None else gilt
    A.rect(img, 0, y - H * thick, W, y + H * thick, colour * 0.5)
    A.rect(img, 0, y - H * thick, W, y - H * thick * 0.45, np.minimum(colour * 1.7 + 0.04, 1.0))
    if rules_:
        for d in (-H * 0.018, H * 0.015):
            A.rect(img, W * 0.07, y + d, W * 0.93, y + d + 3, gilt, 0.85)


def lozenge(img, cx, cy, r, color, alpha=0.9):
    yy, xx = np.mgrid[int(cy - r):int(cy + r) + 1, int(cx - r):int(cx + r) + 1]
    d = 1.0 - (np.abs(xx - cx) + np.abs(yy - cy)) / r
    A.stamp(img, np.clip(d * 3, 0, 1), int(cx - r), int(cy - r), color, alpha)


def fleuron(img, cx, cy, r, color, alpha=0.85):
    """A small four-petal gilt flower: a lozenge with a dot at each point."""
    lozenge(img, cx, cy, r * 0.7, color, alpha)
    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        lozenge(img, cx + dx * r * 1.0, cy + dy * r * 1.0, r * 0.28, color, alpha)


def shade_round(img, amount=0.38):
    x = (np.arange(W) + 0.5) / W
    img *= ((1 - amount) + amount * np.sin(np.pi * x) ** 0.6)[None, :, None]


def sun_fade(img, rng, amount, pale=0.55):
    """The spine's top (or one side) bleached by a window: toward a pale, desaturated version of itself."""
    if amount <= 0:
        return
    grad = np.linspace(1, 0, H) ** rng.uniform(1.0, 2.2) if rng.random() < 0.7 else np.linspace(0, 1, W)[None, :] * np.ones((H, 1))
    if grad.ndim == 1:
        grad = grad[:, None] * np.ones((1, W))
    patch = A.fbm(rng, H, W, 200, 2)
    t = (amount * (0.5 + patch) * grad)[..., None]
    grey = img.mean(axis=2, keepdims=True)
    img[:] = img * (1 - t) + (grey * 0.7 + pale * 0.3) * t


def finish(img, rng, round_=0.38, fade=0.0, wear=0.4, creases=0, dirt=0.1, hinge=0.0):
    shade_round(img, round_)
    for a, b in ((0, H * 0.010), (H * 0.99, H)):
        A.rect(img, 0, a, W, b, img.mean(axis=(0, 1)) * 0.65, 0.85)
    sun_fade(img, rng, fade)
    if dirt > 0:
        img *= (1.0 - dirt * A.fbm(rng, H, W, 90, 3) * np.linspace(0.3, 1.0, H)[:, None])[..., None]
    if hinge > 0:   # the joints: a darker, creased strip along both edges
        for x0, x1 in ((0, W * 0.045), (W * 0.955, W)):
            A.rect(img, x0, 0, x1, H, img.mean(axis=(0, 1)) * 0.6, hinge)
    for _ in range(creases):   # a paperback's spine breaks: pale lines across, slightly slanted
        y = rng.uniform(0.1, 0.9) * H
        slant = rng.uniform(-6, 6)
        for x in range(W):
            yy = int(y + slant * x / W)
            if 0 <= yy < H - 2:
                img[yy:yy + 2, x] = img[yy:yy + 2, x] * 0.8 + 0.2 * np.minimum(img[yy:yy + 2, x] * 1.8 + 0.1, 1.0)
    rub = A.fbm(rng, H, W, 48)
    edge = np.clip(1.0 - np.minimum(np.arange(W), W - 1 - np.arange(W)) / (W * 0.1), 0, 1)[None, :]
    lift = np.clip(rub - 0.66, 0, 1) * wear + edge * 0.18 * wear * (0.5 + rub)
    img[:] = img * (1 - lift[..., None] * 0.5) + np.minimum(img * 1.5 + 0.05, 1.0) * lift[..., None] * 0.5
    # Head and tail: a worn, lighter cap.
    for y0, y1 in ((0, H * 0.04), (H * 0.96, H)):
        sub = img[int(y0):int(y1)]
        patch = (A.fbm(rng, sub.shape[0], W, 20) > 0.55 - wear * 0.2)
        sub[:] = sub * (1 - patch[..., None] * 0.25) + patch[..., None] * 0.25 * np.minimum(sub * 1.4, 1.0)
    return A.downsample(np.clip(img, 0, 1))


# ---- palettes --------------------------------------------------------------------------------------------------

CREAM, INK, GILT = np.array(A.CREAM), np.array(A.INK), np.array(A.GILT)
WHITE = np.array((0.93, 0.92, 0.88))
BANDS = [(0.80, 0.50, 0.12), (0.72, 0.18, 0.12), (0.10, 0.45, 0.48), (0.12, 0.25, 0.60), (0.45, 0.50, 0.15),
         (0.82, 0.38, 0.40), (0.88, 0.84, 0.72), (0.56, 0.25, 0.55), (0.85, 0.7, 0.2)]
EVERYMAN = [(0.42, 0.10, 0.11), (0.10, 0.17, 0.34), (0.11, 0.27, 0.19), (0.27, 0.19, 0.11), (0.28, 0.09, 0.22), (0.07, 0.20, 0.24)]
OXFORD_BANDS = [(0.10, 0.17, 0.32), (0.40, 0.10, 0.10), (0.10, 0.25, 0.18), (0.15, 0.15, 0.17), (0.33, 0.17, 0.10)]
PAPERBACKS = [(0.10, 0.37, 0.40), (0.78, 0.60, 0.16), (0.65, 0.17, 0.13), (0.88, 0.85, 0.75), (0.13, 0.17, 0.30),
              (0.09, 0.09, 0.10), (0.42, 0.44, 0.35), (0.80, 0.42, 0.20), (0.62, 0.62, 0.64), (0.35, 0.18, 0.28),
              (0.93, 0.92, 0.88), (0.20, 0.30, 0.20), (0.74, 0.30, 0.25)]
CALF = [(0.36, 0.20, 0.10), (0.48, 0.30, 0.15), (0.27, 0.15, 0.09), (0.55, 0.38, 0.21), (0.30, 0.16, 0.10), (0.20, 0.13, 0.09),
        (0.42, 0.24, 0.12)]
LABELS = [(0.42, 0.08, 0.07), (0.07, 0.20, 0.13), (0.08, 0.09, 0.08), (0.14, 0.16, 0.30), (0.45, 0.12, 0.08)]
JACKETS = [(0.86, 0.80, 0.64), (0.78, 0.84, 0.76), (0.88, 0.84, 0.74), (0.80, 0.72, 0.60), (0.72, 0.78, 0.82), (0.90, 0.88, 0.80)]


def pick(rng, seq):
    return seq[int(rng.integers(len(seq)))]


# ---- edition styles --------------------------------------------------------------------------------------------
# Each: (rng, title, author) -> a (368, 64, 3) cell, plus a (thickness, height, page edge) hint in STYLE_HINT.

def s_penguin(rng, t, a):
    """A black paperback: title in white, the author beneath, a coloured band (low, high or doubled)."""
    black = tuple(rng.uniform(0.04, 0.09, 3) * np.array((1, 1, 1.05)))
    img = begin(rng, black, "matte")
    col = np.array(pick(rng, BANDS))
    k = int(rng.integers(3))
    if k == 0:
        band(img, H * 0.78, H * 0.835, col)
        top, bottom = H * 0.05, H * 0.75
    elif k == 1:
        band(img, 0, H * 0.085, col)
        top, bottom = H * 0.115, H * 0.80
    else:
        band(img, H * 0.80, H * 0.822, col)
        band(img, H * 0.842, H * 0.864, col)
        top, bottom = H * 0.05, H * 0.77
    split = top + (bottom - top) * 0.7
    vertical(img, rng, title_case(t), W / 2, (top + split) / 2 - H * 0.01, split - top - H * 0.02, W * 0.7, W * 0.34, WHITE, 0.95, 0.15, 0.02, 0)
    if a:
        vertical(img, rng, a.title() if rng.random() < 0.5 else a, W / 2, (split + bottom) / 2 + H * 0.01, bottom - split - H * 0.02, W * 0.5,
                 W * 0.2, col if float(col.mean()) > 0.3 else CREAM, 0.9, 0.1, 0.1 if rng.random() < 0.5 else 0.03, 0, max_lines=1)
    return finish(img, rng, 0.22, rng.uniform(0, 0.12), 0.45, int(rng.integers(0, 4)), 0.08)


def s_loeb(rng, t, a, latin=False):
    """A green (Greek) or red (Latin) cloth hardback: gilt rules at both ends, the author over the title, the volume."""
    base = (0.07, 0.28, 0.17) if not latin else (0.47, 0.08, 0.09)
    colour = np.array(base) * rng.uniform(0.85, 1.15, 3).clip(0.8, 1.2)
    img = begin(rng, colour, "cloth")
    ink = np.array((0.88, 0.78, 0.52)) if rng.random() < 0.7 else CREAM
    rules(img, [H * 0.04, H * 0.055, H * 0.945, H * 0.96], ink, 0.85, 0.06, 3)
    if a:
        vertical(img, rng, a, W / 2, H * 0.2, H * 0.24, W * 0.5, W * 0.21, ink, 0.92, 0.25, 0.1, 0, 0.3, 1)
    vertical(img, rng, t, W / 2, H * 0.55, H * 0.46, W * 0.6, W * 0.3, ink, 0.92, 0.25, 0.05, 0, 0.3, 2)
    rules(img, [H * 0.84, H * 0.855], ink, 0.85, 0.2, 2)
    across(img, rng, A.ROMAN[int(rng.integers(len(A.ROMAN)))], H * 0.9, W * 0.2, ink, 0.9, 0.25, 0.1, 0, 0.5, 0.3)
    return finish(img, rng, 0.36, rng.uniform(0, 0.25), 0.55, 0, 0.12, 0.35)


def s_everyman(rng, t, a):
    """A gilt-ruled cloth volume: three rules at head and tail, the author small above, the title large, a lozenge."""
    colour = np.array(pick(rng, EVERYMAN)) * rng.uniform(0.9, 1.1)
    img = begin(rng, colour, "cloth")
    ink = np.array((0.86, 0.72, 0.42)) if rng.random() < 0.75 else CREAM
    rules(img, [H * 0.035, H * 0.05, H * 0.065, H * 0.935, H * 0.95, H * 0.965], ink, 0.88, 0.07, 3)
    lozenge(img, W / 2, H * 0.115, W * 0.1, ink, 0.9)
    if a:
        vertical(img, rng, a, W / 2, H * 0.27, H * 0.15, W * 0.45, W * 0.15, ink, 0.9, 0.3, 0.14, 0, 0.35, 1)
    vertical(img, rng, t, W / 2, H * 0.58, H * 0.5, W * 0.7, W * 0.3, ink, 0.92, 0.3, 0.04, 0, 0.35, 2)
    lozenge(img, W / 2, H * 0.885, W * 0.1, ink, 0.9)
    return finish(img, rng, 0.38, rng.uniform(0, 0.3), 0.55, 0, 0.1, 0.3)


def s_oxford(rng, t, a):
    """A pale paperback with a dark band at head and tail, the title in dark ink between."""
    paper = np.array(pick(rng, [(0.92, 0.90, 0.84), (0.86, 0.84, 0.76), (0.94, 0.93, 0.90)]))
    img = begin(rng, paper, "paper")
    col = np.array(pick(rng, OXFORD_BANDS))
    band(img, 0, H * 0.15, col)
    band(img, H * 0.86, H, col)
    band(img, H * 0.15, H * 0.162, col * 1.6)
    if a:
        vertical(img, rng, a, W / 2, H * 0.075, H * 0.12, W * 0.55, W * 0.17, CREAM, 0.92, 0.1, 0.12, 0, 0, 1)
    vertical(img, rng, t, W / 2, H * 0.51, H * 0.66, W * 0.72, W * 0.34, col * 0.9, 0.95, 0.1, 0.03, 0, 0, 2)
    return finish(img, rng, 0.2, rng.uniform(0, 0.15), 0.4, int(rng.integers(0, 4)), 0.1)


def s_paper_modern(rng, t, a):
    """A modern trade paperback: a bold ground, the title large in mixed case, the author along the foot, one stripe."""
    ground = np.array(pick(rng, PAPERBACKS))
    img = begin(rng, ground, "paper")
    light = float(ground.mean())
    ink = INK if light > 0.55 else (WHITE if rng.random() < 0.7 else np.array(pick(rng, BANDS)))
    accent = np.array(pick(rng, BANDS))
    style = int(rng.integers(3))
    if style == 0:
        band(img, 0, H * 0.07, accent)
    elif style == 1:
        band(img, H * 0.22, H * 0.245, accent)
    else:
        band(img, H * 0.9, H, accent)
    vertical(img, rng, t if rng.random() < 0.3 else title_case(t), W / 2, H * 0.43, H * 0.58, W * 0.78, W * 0.4, ink, 0.96, 0.05, 0.0, 1 if rng.random() < 0.5 else 0, 0, 3)
    if a:
        vertical(img, rng, a, W / 2, H * 0.85, H * 0.17, W * 0.5, W * 0.17, ink, 0.9, 0.05, 0.1, 0, 0, 1)
    return finish(img, rng, 0.18, rng.uniform(0, 0.35), 0.4, int(rng.integers(0, 5)), 0.12)


def s_cloth(rng, t, a):
    """A cloth hardback: gilt or ink lettering, a rule or two, the author at the foot; often sun-faded."""
    colour = np.array(pick(rng, A.CLOTH + EVERYMAN))
    img = begin(rng, colour, "cloth")
    light = float(colour.mean())
    ink = INK if light > 0.55 else (GILT if rng.random() < 0.65 else CREAM)
    if rng.random() < 0.6:
        rules(img, [H * 0.045, H * 0.06, H * 0.94, H * 0.955], ink, 0.85, 0.08, 3)
    vertical(img, rng, t, W / 2, H * 0.42, H * 0.58, W * 0.72, W * 0.3, ink, 0.93, 0.3, 0.05, 0, 0.3, 2)
    if a:
        vertical(img, rng, a, W / 2, H * 0.83, H * 0.18, W * 0.5, W * 0.17, ink, 0.9, 0.3, 0.1, 0, 0.3, 1)
    return finish(img, rng, 0.36, rng.choice([0, 0, 0.15, 0.35, 0.55]), 0.6, 0, 0.14, 0.25)


def s_antique(rng, t, a):
    """Worn calf with raised bands: a coloured title label between two, the author in another, a fleuron in the rest."""
    colour = np.array(pick(rng, CALF)) * rng.uniform(0.85, 1.1)
    img = begin(rng, colour, "leather")
    bands_ = int(rng.integers(4, 7))
    top, bottom = H * 0.045, H * 0.955
    step = (bottom - top) / bands_
    gilt = GILT * rng.uniform(0.75, 1.0)
    label = np.array(pick(rng, LABELS))
    tk = int(rng.integers(0, 2))      # the title's compartment
    ak = tk + 1
    for k in range(bands_ + 1):
        raised(img, top + k * step, colour, 0.009, True, gilt)
    for k in range(bands_):
        y0, y1 = top + k * step + H * 0.024, top + (k + 1) * step - H * 0.024
        if k == tk:
            A.rect(img, W * 0.08, y0, W * 0.92, y1, label)
            A.frame_lines(img, W * 0.12, y0 + 6, W * 0.88, y1 - 6, 2, gilt, 0.7)
            vertical(img, rng, t, W / 2, (y0 + y1) / 2, y1 - y0 - 28, W * 0.62, W * 0.26, gilt, 0.93, 0.5, 0.05, 0, 0.35, 2)
        elif k == ak and a:
            A.rect(img, W * 0.08, y0, W * 0.92, y1, label * rng.uniform(0.8, 1.1))
            vertical(img, rng, a, W / 2, (y0 + y1) / 2, y1 - y0 - 20, W * 0.6, W * 0.2, gilt, 0.9, 0.5, 0.08, 0, 0.35, 2)
        elif rng.random() < 0.8:
            fleuron(img, W / 2, (y0 + y1) / 2, W * 0.1, gilt, 0.7 * rng.uniform(0.6, 1))
    out = finish(img, rng, 0.45, rng.uniform(0, 0.2), 1.0, 0, 0.2, 0.55)
    return out


def s_bible(rng, t, a):
    """A black, oxblood or brown leather Bible: HOLY / BIBLE stacked in gilt, a rule at each end, a little rubbing."""
    colour = np.array(pick(rng, [(0.06, 0.055, 0.05), (0.07, 0.065, 0.06), (0.30, 0.07, 0.07), (0.20, 0.12, 0.07), (0.05, 0.08, 0.14)]))
    img = begin(rng, colour, "leather")
    gilt = GILT * rng.uniform(0.85, 1.0)
    rules(img, [H * 0.04, H * 0.055, H * 0.945, H * 0.96], gilt, 0.85, 0.07, 3)
    if rng.random() < 0.5:
        for y in (H * 0.14, H * 0.86):
            raised(img, y, colour, 0.007, False, gilt)
    across(img, rng, t, H * 0.34, W * 0.3, gilt, 0.95, 0.35, 0.1, 1, 0.8, 0.3, 3)
    if a:
        vertical(img, rng, a, W / 2, H * 0.68, H * 0.25, W * 0.5, W * 0.17, gilt, 0.9, 0.35, 0.12, 0, 0.3, 1)
    fleuron(img, W / 2, H * 0.915, W * 0.1, gilt, 0.8)
    return finish(img, rng, 0.42, rng.uniform(0, 0.1), 0.6, 0, 0.16, 0.45)


def s_jacket(rng, t, a):
    """A dust jacket: a pale ground, a coloured block at the head with the author, the title in colour, a rule."""
    ground = np.array(pick(rng, JACKETS))
    img = begin(rng, ground, "paper")
    col = np.array(pick(rng, [(0.45, 0.12, 0.10), (0.12, 0.25, 0.35), (0.15, 0.30, 0.20), (0.30, 0.22, 0.12), (0.05, 0.05, 0.06)]))
    y1 = H * rng.uniform(0.17, 0.24)
    band(img, 0, y1, col)
    if a:
        vertical(img, rng, a, W / 2, y1 / 2, y1 - 24, W * 0.5, W * 0.18, ground, 0.92, 0.1, 0.1, 0, 0, 1)
    rules(img, [y1 + H * 0.025, y1 + H * 0.037], col, 0.9, 0.1, 3)
    vertical(img, rng, t, W / 2, (y1 + H * 0.06 + H * 0.93) / 2, H * 0.93 - y1 - H * 0.08, W * 0.7, W * 0.36, col * 0.9, 0.95, 0.1, 0.03, 0, 0, 2)
    lozenge(img, W / 2, H * 0.955, W * 0.07, col, 0.85)
    return finish(img, rng, 0.2, rng.uniform(0.1, 0.5), 0.5, 0, 0.18)


def s_legacy(rng, t, a):
    return A.paint_spine(rng)[8:8 + SH]


def s_esoteric(rng, t, a):
    img = np.zeros((H, W, 3))
    A.paint_esoteric(img, rng, W, H)
    return finish(img, rng, 0.45, rng.uniform(0, 0.2), 0.7, 0, 0.15, 0.4)


# style: (painter, thickness multiplier range, height multiplier range, page edge)
STYLES = {
    "penguin": (s_penguin, (0.55, 1.1), (0.9, 0.96), "white"),
    "loeb_g": (lambda r, t, a: s_loeb(r, t, a, False), (0.7, 1.05), (0.78, 0.84), "cream"),
    "loeb_r": (lambda r, t, a: s_loeb(r, t, a, True), (0.7, 1.05), (0.78, 0.84), "cream"),
    "everyman": (s_everyman, (0.8, 1.25), (0.92, 1.0), "cream"),
    "oxford": (s_oxford, (0.55, 1.0), (0.88, 0.94), "white"),
    "paper_modern": (s_paper_modern, (0.5, 1.0), (0.9, 1.0), "white"),
    "cloth": (s_cloth, (0.7, 1.35), (0.95, 1.05), "cream"),
    "antique": (s_antique, (1.0, 1.65), (0.85, 1.05), "red"),
    "bible": (s_bible, (1.5, 2.1), (0.95, 1.05), "gilt"),
    "jacket": (s_jacket, (0.8, 1.2), (0.96, 1.06), "aged"),
    "legacy": (s_legacy, (0.7, 1.3), (0.9, 1.05), "aged"),
    "esoteric": (s_esoteric, (0.9, 1.5), (0.85, 1.0), "dark"),
}
FAMILIES = list(STYLES)

POOLS = {
    "NIETZSCHE": ["penguin", "oxford", "cloth", "antique", "paper_modern", "everyman"],
    "EVOLA": ["paper_modern", "cloth", "jacket", "paper_modern"],
    "KIERKEGAARD": ["penguin", "oxford", "paper_modern", "cloth"],
    "GOETHE": ["antique", "everyman", "penguin", "cloth"],
    "DOSTOEVSKY": ["penguin", "oxford", "everyman", "jacket", "cloth"],
    "TOLSTOY": ["penguin", "oxford", "everyman", "jacket", "cloth"],
    "PLATO": ["loeb_g", "penguin", "oxford", "antique", "paper_modern"],
    "SENECA": ["loeb_r", "penguin", "oxford", "antique"],
    "": ["bible", "bible", "antique"],
}
GREEK = ["loeb_g", "penguin", "oxford", "paper_modern", "everyman"]
MORE = {"NIETZSCHE", "PLATO", "DOSTOEVSKY", "TOLSTOY", "GOETHE", ""}
GENERIC = {"cloth": 22, "penguin": 14, "loeb_g": 6, "loeb_r": 6, "everyman": 10, "oxford": 10, "paper_modern": 22,
           "jacket": 8, "antique": 14, "esoteric": 8, "legacy": 8}

# The second half of the atlas (2026-10-10): more real classic titles where there were made-up ones,
# so no shelf shows an invented book. More of the same authors, the rest of the pre- and post-Socratics, the Greek poets
# and historians the philosophers read, the mystics and the Hermetic books (the "esoteric" in moderation), and a few
# moderns in the same line. Titles and authors only, nearly all public domain (a title is not copyrighted).
EXTRA = [("HUMAN, ALL TOO HUMAN", "NIETZSCHE"), ("DAYBREAK", "NIETZSCHE"), ("THE ANTICHRIST", "NIETZSCHE"),
         ("UNTIMELY MEDITATIONS", "NIETZSCHE"),
         ("THE DOCTRINE OF AWAKENING", "EVOLA"), ("THE MYSTERY OF THE GRAIL", "EVOLA"), ("METAPHYSICS OF WAR", "EVOLA"),
         ("INTRODUCTION TO MAGIC", "EVOLA"), ("MEDITATIONS ON THE PEAKS", "EVOLA"), ("EROS AND THE MYSTERIES OF LOVE", "EVOLA"),
         ("REPETITION", "KIERKEGAARD"), ("PHILOSOPHICAL FRAGMENTS", "KIERKEGAARD"), ("WORKS OF LOVE", "KIERKEGAARD"),
         ("THE PRESENT AGE", "KIERKEGAARD"),
         ("ITALIAN JOURNEY", "GOETHE"), ("MAXIMS AND REFLECTIONS", "GOETHE"), ("THE METAMORPHOSIS OF PLANTS", "GOETHE"),
         ("POETRY AND TRUTH", "GOETHE"),
         ("THE HOUSE OF THE DEAD", "DOSTOEVSKY"), ("THE GAMBLER", "DOSTOEVSKY"), ("WHITE NIGHTS", "DOSTOEVSKY"),
         ("HADJI MURAT", "TOLSTOY"), ("THE KREUTZER SONATA", "TOLSTOY"), ("THE COSSACKS", "TOLSTOY"), ("WHAT IS ART?", "TOLSTOY"),
         ("GORGIAS", "PLATO"), ("MENO", "PLATO"), ("THEAETETUS", "PLATO"), ("CRITO", "PLATO"), ("SOPHIST", "PLATO"),
         ("PARMENIDES", "PLATO"),
         ("THE ILIAD", "HOMER"), ("THE ODYSSEY", "HOMER"),
         ("FRAGMENTS", "XENOPHANES"), ("FRAGMENTS", "ANAXAGORAS"), ("FRAGMENTS", "DEMOCRITUS"),
         ("EARLY GREEK PHILOSOPHY", "BURNET"), ("THE PRESOCRATIC PHILOSOPHERS", "KIRK AND RAVEN"),
         ("THEOGONY", "HESIOD"), ("WORKS AND DAYS", "HESIOD"), ("THE ORESTEIA", "AESCHYLUS"), ("THE THEBAN PLAYS", "SOPHOCLES"),
         ("THE BACCHAE", "EURIPIDES"), ("THE HISTORIES", "HERODOTUS"), ("THE PELOPONNESIAN WAR", "THUCYDIDES"),
         ("THE AENEID", "VIRGIL"), ("CONFESSIONS", "AUGUSTINE"), ("THE DIVINE COMEDY", "DANTE"),
         ("ON THE NATURE OF THINGS", "LUCRETIUS"), ("LIVES", "PLUTARCH"), ("THE CONSOLATION OF PHILOSOPHY", "BOETHIUS"),
         ("MEMORABILIA", "XENOPHON"), ("ANABASIS", "XENOPHON"), ("DE ANIMA", "ARISTOTLE"), ("PHYSICS", "ARISTOTLE"),
         ("LETTERS AND SAYINGS", "EPICURUS"), ("DISCOURSES", "EPICTETUS"), ("ON THE SHORTNESS OF LIFE", "SENECA"),
         ("OUTLINES OF PYRRHONISM", "SEXTUS EMPIRICUS"), ("TUSCULAN DISPUTATIONS", "CICERO"), ("ON DUTIES", "CICERO"),
         ("MORALIA", "PLUTARCH"), ("ON THE MYSTERIES", "IAMBLICHUS"), ("ELEMENTS OF THEOLOGY", "PROCLUS"),
         ("THE CITY OF GOD", "AUGUSTINE"), ("THE IMITATION OF CHRIST", "THOMAS A KEMPIS"), ("THE PHILOKALIA", "THE FATHERS"),
         ("SERMONS", "MEISTER ECKHART"), ("THE CLOUD OF UNKNOWING", "ANONYMOUS"),
         ("CORPUS HERMETICUM", "HERMES TRISMEGISTUS"), ("THREE BOOKS OF OCCULT PHILOSOPHY", "AGRIPPA"),
         ("MONAS HIEROGLYPHICA", "JOHN DEE"), ("AURORA", "JACOB BOEHME"), ("ASTRONOMICON", "MANILIUS"),
         ("THE REIGN OF QUANTITY", "GUENON"), ("THE CRISIS OF THE MODERN WORLD", "GUENON"),
         ("THE DECLINE OF THE WEST", "SPENGLER"), ("THE WORLD AS WILL AND REPRESENTATION", "SCHOPENHAUER"),
         ("ESSAYS", "MONTAIGNE"), ("THE PRINCE", "MACHIAVELLI"), ("ON HEROES AND HERO WORSHIP", "CARLYLE"),
         ("THE GOLDEN BOUGH", "FRAZER")]
# Editions for the second half's authors (else GREEK's): Latin in red cloth, the mystics and the Hermetic books in old
# calf and cloth, the moderns in cloth, jackets and paperbacks.
LATIN = ["loeb_r", "penguin", "oxford", "everyman"]
OLD = ["antique", "cloth", "antique", "everyman"]
MODERN = ["cloth", "jacket", "paper_modern", "penguin"]
EXTRA_POOLS = {**{who: LATIN for who in ("VIRGIL", "LUCRETIUS", "CICERO", "AUGUSTINE", "BOETHIUS", "MANILIUS")},
               **{who: OLD for who in ("THE FATHERS", "MEISTER ECKHART", "ANONYMOUS", "HERMES TRISMEGISTUS", "AGRIPPA",
                                       "JOHN DEE", "JACOB BOEHME", "THOMAS A KEMPIS", "DANTE", "MONTAIGNE", "MACHIAVELLI")},
               **{who: MODERN for who in ("GUENON", "SPENGLER", "SCHOPENHAUER", "CARLYLE", "FRAZER", "BURNET", "KIRK AND RAVEN")}}
# The second half's works that get a second edition: the first half's authors and the great Greeks first.
EXTRA_TWICE = {"NIETZSCHE", "EVOLA", "KIERKEGAARD", "GOETHE", "DOSTOEVSKY", "TOLSTOY", "PLATO", "HOMER", "HESIOD",
               "AESCHYLUS", "SOPHOCLES", "HERODOTUS", "THUCYDIDES", "VIRGIL", "AUGUSTINE", "DANTE"}


def _editions(rng, title, who, n, pool):
    order = list(rng.permutation(len(pool)))
    chosen = []
    for i in order:
        if pool[i] not in chosen:
            chosen.append(pool[i])
        if len(chosen) == n:
            break
    return chosen


def plan_all():
    """The 256 spines as (style, title, author, titled, work): DECISIONS 147's 128 (the first half, unchanged) and
    then the second half, every one a real book (EXTRA), each work in one or two editions. `work` numbers a title by
    its author, the same in every edition, so a shelf can keep from showing one book twice."""
    first, titled = plan()
    rng = np.random.default_rng(1010)
    second = []
    for title, who in EXTRA:
        pool = POOLS.get(who) if who in POOLS else EXTRA_POOLS.get(who, GREEK)
        n = 2 if who in EXTRA_TWICE else 1
        second += [(style, title, who, True) for style in _editions(rng, title, who, n, pool)]
    spare = SPINES - titled
    second = second[:spare]
    k = 0
    while len(second) < spare:   # fill with second editions of the rest, in order
        title, who = EXTRA[k % len(EXTRA)]
        if who not in EXTRA_TWICE:
            pool = EXTRA_POOLS.get(who, GREEK)
            have = {s for s, t, w, _ in second if t == title and w == who}
            style = next((s for s in pool if s not in have), pool[0])
            second.append((style, title, who, True))
        k += 1
    second = [second[i] for i in rng.permutation(len(second))]
    works = {}
    out = []
    for style, title, who, _ in first[:titled] + second:
        key = (title, who)
        works.setdefault(key, len(works))
        out.append((style, title, who, True, works[key]))
    return out, len(out)


def plan():
    """The 256 spines as (style, title, author, titled): each real title in two editions (three for the big names),
    then the generic ones, in a seeded shuffle within each part."""
    rng = np.random.default_rng(311)
    titled = []
    for title, who in A.TITLED:
        pool = POOLS.get(who, GREEK)
        if title == "BRONZE AGE MINDSET":
            pool = ["paper_modern", "paper_modern"]
        n = 3 if who in MORE else 2
        n = min(n, len(set(pool)) if title != "BRONZE AGE MINDSET" else 2)
        order = list(rng.permutation(len(pool)))
        chosen = []
        for i in order:
            if pool[i] not in chosen or title == "BRONZE AGE MINDSET":
                chosen.append(pool[i])
            if len(chosen) == n:
                break
        if title in ("OLD TESTAMENT", "NEW TESTAMENT", "HOLY BIBLE"):
            chosen = chosen[:2]
        titled += [(style, title, who, True) for style in chosen]
    titled = titled[:128]
    generic = [(style, None, None, False) for style, n in GENERIC.items() for _ in range(n)]
    out = [titled[i] for i in rng.permutation(len(titled))] + [generic[i] for i in rng.permutation(len(generic))]
    while len(out) < SPINES:
        out.append(("cloth", None, None, False))
    return out[:SPINES], len(titled)


def paint_spine(i, spec):
    style, t, who, titled = spec[:4]
    rng = np.random.default_rng(7000 + i)
    if t is None:
        t = A.title(rng)
        who = A.author(rng) if rng.random() < 0.75 else ""
    painter, thick, tall, pages = STYLES[style]
    cell = painter(rng, t, who)
    return cell, [FAMILIES.index(style), round(float(rng.uniform(*thick)), 3), round(float(rng.uniform(*tall)), 3),
                  PAGE_KINDS.index(pages)]


def paint_bookend(rng, kind):
    w, h = 128 * SS, 256 * SS
    colour = {"bookend_brass": (0.55, 0.40, 0.17), "bookend_stone": (0.45, 0.43, 0.40), "bookend_iron": (0.10, 0.10, 0.11)}[kind]
    img = np.zeros((h, w, 3)) + colour
    img *= (0.88 + 0.24 * A.fbm(rng, h, w, 60))[..., None]
    img += rng.normal(0, 0.008, img.shape)
    if kind == "bookend_brass":
        sheen = A.fbm(rng, h, w, 400, 2)
        img *= (0.85 + 0.4 * sheen)[..., None]
    return A.downsample(np.clip(img, 0, 1))


def build(out_dir: Path) -> Path:
    out_dir.mkdir(parents=True, exist_ok=True)
    atlas = np.zeros((HEIGHT, WIDTH, 3))
    specs, titled = plan_all()
    meta, cells = [], []
    for i, spec in enumerate(specs):
        x, y = (i % COLS) * SW, (i // COLS) * SH
        cell, hint = paint_spine(i, spec)
        atlas[y:y + SH, x:x + SW] = cell
        meta.append(hint)
        cells.append([x, y, SW, SH])
    rng = np.random.default_rng(1908)
    covers = []
    # The covers (the boards seen when a book leans or ends a run) carry no lettering since 2026-10-10: a made-up
    # title on a board read as a fake book beside the real spines. Frames and emblems stay.
    lettering = A.lettering
    A.lettering = lambda text, px, max_w, max_h: np.zeros((1, 1), np.float32)
    for i in range(CCOLS):
        x = i * CW
        atlas[COVER_Y:COVER_Y + CH, x:x + CW] = A.paint_cover(rng)
        covers.append([x, COVER_Y, CW, CH])
    A.lettering = lettering
    out = {"size": [WIDTH, HEIGHT], "titled": titled, "spines": cells, "covers": covers, "families": FAMILIES,
           "page_kinds": list(PAGE_KINDS), "meta": meta, "works": [spec[4] for spec in specs]}
    for k, kind in enumerate(PAGE_KINDS):
        x = k * 256
        if kind in ("red", "dark"):
            tile = A.paint_pages(rng, "aged") * (np.array((1.0, 0.25, 0.2)) if kind == "red" else np.array((0.25, 0.22, 0.2)))
        else:
            tile = A.paint_pages(rng, kind)
        atlas[STRIP_Y:STRIP_Y + 256, x:x + 256] = tile
        out["page_" + kind] = [x, STRIP_Y, 256, 256]
    for k, kind in enumerate(BOOKENDS):
        x = 1536 + k * 128
        atlas[STRIP_Y:STRIP_Y + 256, x:x + 128] = paint_bookend(rng, kind)
        out[kind] = [x, STRIP_Y, 128, 256]
    path = A.write_jpeg(out_dir / "books.jpg", (atlas * 255.0 + 0.5).astype(np.uint8), 93)
    out["_comment"] = ("Cells of books.jpg in pixels, [x, y, width, height], row 0 at the top (tools/blender/props/books_atlas.py). "
                       "meta[i] = [family, thickness x, height x, page edge] of spine i; works[i] numbers its title (by its author), the same in every edition.")
    (out_dir / "books.json").write_text(json.dumps(out, separators=(",", ":")) + "\n", encoding="utf-8")
    return path


if __name__ == "__main__":
    import sys
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    print(build(Path(args[0] if args else "assets/nordic/props/textures")))
