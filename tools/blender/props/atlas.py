"""The props' paper atlas, painted here from code (our own art: no downloads, no fonts): book spines with titles and
authors in a small built-in lettering (capitals drawn as anti-aliased strokes), cloth and leather covers, page edges,
parchment, a pegboard and a globe.

    atlas.build(out_dir)        # writes <out_dir>/atlas.jpg (2048 x 2048, sRGB) and atlas.json (the cells)
    atlas.spine_rect(i)         # cell i's (u0, v0, u1, v1) in Blender's UV space (v up from the image's bottom)

Layout (pixels, row 0 at the top):
    y    0..1152   96 spines, 64 x 384 each, 32 to a row (a spine's head at the top of its cell)
    y 1152..1792   16 covers, 256 x 320 each, 8 to a row (the book's head at the top)
    y 1792..2048   page edges (cream, white, aged, gilt), parchment, pegboard (256 x 256 each), the globe (512 x 256,
                   equirectangular: u = longitude, v = latitude from the north pole down)

Every cell is painted at four times its size and averaged down, so lettering and rules are smooth. Every random
choice comes from a fixed seed: the same script paints the same atlas, byte for byte. Runs anywhere numpy does (no
Blender needed), though build.py calls it from Blender.
"""
from __future__ import annotations

import json
import math
import struct
import zlib
from pathlib import Path

import numpy as np

SIZE = 2048
SS = 4                       # supersampling: cells are painted at SS times their size
SPINE = (64, 384)            # cell width, height
SPINE_COLUMNS, SPINE_ROWS = 32, 3
SPINES = SPINE_COLUMNS * SPINE_ROWS
COVER = (256, 320)
COVER_COLUMNS, COVER_ROWS = 8, 2
COVERS = COVER_COLUMNS * COVER_ROWS
COVER_Y = SPINE[1] * SPINE_ROWS
STRIP_Y = COVER_Y + COVER[1] * COVER_ROWS
PAGES = ("cream", "white", "aged", "gilt")
STRIP = {"page_cream": (0, 256), "page_white": (256, 256), "page_aged": (512, 256), "page_gilt": (768, 256),
         "parchment": (1024, 256), "pegboard": (1280, 256), "globe": (1536, 512)}

# ---- a small lettering: capitals drawn as strokes ---------------------------------------------------------------
#
# Each capital is a few strokes (polylines) on a grid 6 units tall and, mostly, 4 wide (y down from the cap line),
# drawn as round-ended lines of even weight and anti-aliased, so titles read as lettering rather than pixels. The
# atlas paints at SS times its size and averages down, which smooths them further.


def _arc(cx, cy, rx, ry, a0, a1, steps=10):
    """Points along an elliptical arc, angles in degrees (0 = +x, 90 = down)."""
    return [(cx + rx * math.cos(math.radians(a0 + (a1 - a0) * k / steps)),
             cy + ry * math.sin(math.radians(a0 + (a1 - a0) * k / steps))) for k in range(steps + 1)]


_BOWL_TOP = [(0, 0), (2.4, 0)] + _arc(2.4, 1.5, 1.4, 1.5, -90, 90, 8) + [(0, 3)]
STROKES = {
    "A": (4, [[(0, 6), (2, 0), (4, 6)], [(0.66, 4.0), (3.34, 4.0)]]),
    "B": (4, [[(0, 3), (0, 0), (2.3, 0)] + _arc(2.3, 1.5, 1.3, 1.5, -90, 90, 8) + [(0, 3)],
              [(2.3, 3)] + _arc(2.4, 4.5, 1.6, 1.5, -90, 90, 8) + [(0, 6), (0, 3)]]),
    "C": (4, [_arc(2.2, 3, 2.2, 3, -38, -322, 18)]),
    "D": (4, [[(0, 0), (1.6, 0)] + _arc(1.6, 3, 2.4, 3, -90, 90, 12) + [(0, 6), (0, 0)]]),
    "E": (3.6, [[(3.6, 0), (0, 0), (0, 6), (3.6, 6)], [(0, 3), (3.0, 3)]]),
    "F": (3.6, [[(3.6, 0), (0, 0), (0, 6)], [(0, 3), (3.0, 3)]]),
    "G": (4.2, [_arc(2.2, 3, 2.2, 3, -38, -330, 18) + [(4.2, 3.4), (2.6, 3.4)]]),
    "H": (4, [[(0, 0), (0, 6)], [(4, 0), (4, 6)], [(0, 3), (4, 3)]]),
    "I": (1.6, [[(0.8, 0), (0.8, 6)], [(0, 0), (1.6, 0)], [(0, 6), (1.6, 6)]]),
    "J": (3.4, [[(3.4, 0), (3.4, 4.3)] + _arc(1.7, 4.3, 1.7, 1.7, 0, 160, 8)]),
    "K": (4, [[(0, 0), (0, 6)], [(4, 0), (0, 4.2)], [(1.5, 2.6), (4, 6)]]),
    "L": (3.6, [[(0, 0), (0, 6), (3.6, 6)]]),
    "M": (5, [[(0, 6), (0, 0), (2.5, 4.2), (5, 0), (5, 6)]]),
    "N": (4, [[(0, 6), (0, 0), (4, 6), (4, 0)]]),
    "O": (4.4, [_arc(2.2, 3, 2.2, 3, 0, 360, 22)]),
    "P": (4, [[(0, 6)] + _BOWL_TOP]),
    "Q": (4.4, [_arc(2.2, 3, 2.2, 3, 0, 360, 22), [(2.6, 4.5), (4.4, 6.3)]]),
    "R": (4, [[(0, 6)] + _BOWL_TOP, [(1.9, 3), (4, 6)]]),
    "S": (4, [_arc(2.0, 1.5, 1.9, 1.5, -20, -270, 10) + _arc(2.0, 4.5, 2.0, 1.5, -90, 160, 12)]),
    "T": (4, [[(0, 0), (4, 0)], [(2, 0), (2, 6)]]),
    "U": (4, [[(0, 0), (0, 4.0)] + _arc(2, 4.0, 2, 2, 180, 0, 10) + [(4, 0)]]),
    "V": (4, [[(0, 0), (2, 6), (4, 0)]]),
    "W": (5.4, [[(0, 0), (1.35, 6), (2.7, 1.6), (4.05, 6), (5.4, 0)]]),
    "X": (4, [[(0, 0), (4, 6)], [(4, 0), (0, 6)]]),
    "Y": (4, [[(0, 0), (2, 3.1), (4, 0)], [(2, 3.1), (2, 6)]]),
    "Z": (4, [[(0, 0), (4, 0), (0, 6), (4, 6)]]),
    ".": (1.0, [[(0.5, 5.8), (0.5, 5.8)]]),
    "-": (2.6, [[(0.3, 3.4), (2.3, 3.4)]]),
    " ": (2.4, []),
}
_GLYPH_CACHE: dict = {}


def glyph(ch: str, px: int) -> np.ndarray:
    """One capital's mask, 7 * px tall (its cap height 6 units of px, half a unit above and below) and as wide as the
    letter: its strokes px wide, anti-aliased."""
    key = (ch, px)
    if key in _GLYPH_CACHE:
        return _GLYPH_CACHE[key]
    width, strokes = STROKES.get(ch, STROKES[" "])
    h = 7 * px
    w = max(1, int(math.ceil((width + 1.0) * px)))
    ys, xs = np.mgrid[0:h, 0:w].astype(float)
    xs = (xs + 0.5) / px - 0.5     # in units, the stroke's half weight inside the left edge
    ys = (ys + 0.5) / px - 0.5
    best = np.full((h, w), 1e9)
    for line in strokes:
        for (ax, ay), (bx, by) in zip(line, line[1:]):
            dx, dy = bx - ax, by - ay
            length2 = dx * dx + dy * dy
            if length2 < 1e-9:
                d = np.hypot(xs - ax, ys - ay)
            else:
                t = np.clip(((xs - ax) * dx + (ys - ay) * dy) / length2, 0.0, 1.0)
                d = np.hypot(xs - (ax + t * dx), ys - (ay + t * dy))
            best = np.minimum(best, d)
    weight = 0.5 * 0.92      # half the stroke, in units (a unit is px pixels)
    mask = np.clip((weight - best) * px + 0.5, 0.0, 1.0)
    _GLYPH_CACHE[key] = mask
    return mask


def text_mask(text: str, px: int, tracking: int = 1) -> np.ndarray:
    """Text in capitals as a mask, 7 * px tall, its letters drawn as strokes px wide, `tracking` px apart."""
    text = text.upper()
    columns = []
    for i, ch in enumerate(text):
        if i:
            columns.append(np.zeros((7 * px, max(0, tracking - 1) * px // 2)))
        columns.append(glyph(ch, px))
    return np.concatenate(columns, axis=1) if columns else np.zeros((7 * px, 1))


def stamp(img: np.ndarray, mask: np.ndarray, x: int, y: int, color, alpha: float = 1.0):
    """Paints color through mask with its top left at (x, y), clipped to the image."""
    h, w = mask.shape
    H, W = img.shape[:2]
    x0, y0, x1, y1 = max(0, x), max(0, y), min(W, x + w), min(H, y + h)
    if x1 <= x0 or y1 <= y0:
        return
    m = mask[y0 - y:y1 - y, x0 - x:x1 - x, None] * alpha
    img[y0:y1, x0:x1] = img[y0:y1, x0:x1] * (1 - m) + np.asarray(color) * m


def rect(img, x0, y0, x1, y1, color, alpha=1.0):
    H, W = img.shape[:2]
    x0, y0, x1, y1 = (int(round(v)) for v in (x0, y0, x1, y1))
    x0, y0, x1, y1 = max(0, x0), max(0, y0), min(W, x1), min(H, y1)
    if x1 > x0 and y1 > y0:
        img[y0:y1, x0:x1] = img[y0:y1, x0:x1] * (1 - alpha) + np.asarray(color) * alpha


def frame_lines(img, x0, y0, x1, y1, width, color, alpha=1.0):
    rect(img, x0, y0, x1, y0 + width, color, alpha)
    rect(img, x0, y1 - width, x1, y1, color, alpha)
    rect(img, x0, y0, x0 + width, y1, color, alpha)
    rect(img, x1 - width, y0, x1, y1, color, alpha)


def smooth_noise(rng, h, w, cell):
    """Value noise: a coarse random grid every `cell` pixels, interpolated smoothly."""
    gh, gw = h // cell + 2, w // cell + 2
    grid = rng.random((gh, gw))
    ys = np.arange(h) / cell
    xs = np.arange(w) / cell
    y0, x0 = ys.astype(int), xs.astype(int)
    fy, fx = ys - y0, xs - x0
    fy, fx = fy * fy * (3 - 2 * fy), fx * fx * (3 - 2 * fx)
    a = grid[y0][:, x0]
    b = grid[y0][:, x0 + 1]
    c = grid[y0 + 1][:, x0]
    d = grid[y0 + 1][:, x0 + 1]
    top = a + (b - a) * fx[None, :]
    bottom = c + (d - c) * fx[None, :]
    return top + (bottom - top) * fy[:, None]


def fbm(rng, h, w, cell, octaves=3):
    """Value noise in octaves (each half the cell of the one before), 0..1: soft, with no grid showing."""
    total, amp, result = 0.0, 1.0, np.zeros((h, w))
    for octave in range(octaves):
        result += amp * smooth_noise(rng, h, w, max(2, int(cell / 2 ** octave)))
        total += amp
        amp *= 0.5
    return result / total


def downsample(img: np.ndarray) -> np.ndarray:
    h, w, c = img.shape
    return img.reshape(h // SS, SS, w // SS, SS, c).mean(axis=(1, 3))


# ---- what books are made of -------------------------------------------------------------------------------

CLOTH = [(0.27, 0.29, 0.31), (0.42, 0.40, 0.37), (0.13, 0.17, 0.27), (0.10, 0.13, 0.22), (0.36, 0.11, 0.10),
         (0.50, 0.21, 0.14), (0.15, 0.22, 0.17), (0.33, 0.33, 0.20), (0.62, 0.46, 0.20), (0.70, 0.55, 0.26),
         (0.76, 0.71, 0.60), (0.64, 0.57, 0.45), (0.09, 0.09, 0.09), (0.13, 0.26, 0.27), (0.27, 0.15, 0.20),
         (0.55, 0.27, 0.13), (0.48, 0.52, 0.42), (0.84, 0.80, 0.70), (0.20, 0.21, 0.23), (0.35, 0.23, 0.16)]
LEATHER = [(0.30, 0.18, 0.10), (0.48, 0.31, 0.16), (0.18, 0.11, 0.07), (0.32, 0.10, 0.07), (0.12, 0.19, 0.14),
           (0.08, 0.07, 0.06), (0.40, 0.22, 0.12)]
GILT = (0.82, 0.66, 0.34)
# The esoteric shelf (Home's office): old leather in oxblood, indigo, bottle green, aubergine and
# black, gilt titles and gilt marks (suns, crescents, the elements' triangles, a hexagram) between raised bands.
ESOTERIC = [(0.30, 0.07, 0.07), (0.10, 0.10, 0.24), (0.07, 0.17, 0.12), (0.07, 0.06, 0.06), (0.22, 0.09, 0.18),
            (0.27, 0.14, 0.06), (0.11, 0.12, 0.15), (0.34, 0.12, 0.05)]
# Home's shelf: real classic titles, public domain or titles only (a title is not copyrighted), lettered
# large in gilt on the first TITLED cells so they read from the desk chair; the rest of the cells stay generic.
TITLED = [("HOLY BIBLE", ""), ("OLD TESTAMENT", ""), ("NEW TESTAMENT", ""),
          ("THUS SPOKE ZARATHUSTRA", "NIETZSCHE"), ("BEYOND GOOD AND EVIL", "NIETZSCHE"), ("THE BIRTH OF TRAGEDY", "NIETZSCHE"),
          ("THE GAY SCIENCE", "NIETZSCHE"), ("GENEALOGY OF MORALS", "NIETZSCHE"), ("TWILIGHT OF THE IDOLS", "NIETZSCHE"),
          ("ECCE HOMO", "NIETZSCHE"), ("THE WILL TO POWER", "NIETZSCHE"),
          ("REVOLT AGAINST THE MODERN WORLD", "EVOLA"), ("RIDE THE TIGER", "EVOLA"), ("MEN AMONG THE RUINS", "EVOLA"),
          ("THE HERMETIC TRADITION", "EVOLA"),
          ("FEAR AND TREMBLING", "KIERKEGAARD"), ("EITHER OR", "KIERKEGAARD"), ("THE SICKNESS UNTO DEATH", "KIERKEGAARD"),
          ("THE CONCEPT OF ANXIETY", "KIERKEGAARD"),
          ("FAUST I", "GOETHE"), ("FAUST II", "GOETHE"), ("THE SORROWS OF YOUNG WERTHER", "GOETHE"), ("WILHELM MEISTER", "GOETHE"),
          ("ELECTIVE AFFINITIES", "GOETHE"), ("THEORY OF COLOURS", "GOETHE"),
          ("THE BROTHERS KARAMAZOV", "DOSTOEVSKY"), ("CRIME AND PUNISHMENT", "DOSTOEVSKY"), ("DEMONS", "DOSTOEVSKY"),
          ("THE IDIOT", "DOSTOEVSKY"), ("NOTES FROM UNDERGROUND", "DOSTOEVSKY"),
          ("WAR AND PEACE", "TOLSTOY"), ("ANNA KARENINA", "TOLSTOY"), ("RESURRECTION", "TOLSTOY"), ("A CONFESSION", "TOLSTOY"),
          ("THE DEATH OF IVAN ILYICH", "TOLSTOY"), ("BRONZE AGE MINDSET", ""),
          ("REPUBLIC", "PLATO"), ("SYMPOSIUM", "PLATO"), ("PHAEDO", "PLATO"), ("APOLOGY", "PLATO"), ("TIMAEUS", "PLATO"),
          ("LAWS", "PLATO"), ("PHAEDRUS", "PLATO"),
          ("FRAGMENTS", "HERACLITUS"), ("ON NATURE", "PARMENIDES"), ("ON NATURE", "EMPEDOCLES"), ("FRAGMENTS", "ANAXIMANDER"),
          ("THE GOLDEN VERSES", "PYTHAGORAS"),
          ("NICOMACHEAN ETHICS", "ARISTOTLE"), ("METAPHYSICS", "ARISTOTLE"), ("POLITICS", "ARISTOTLE"), ("POETICS", "ARISTOTLE"),
          ("ENCHIRIDION", "EPICTETUS"), ("MEDITATIONS", "MARCUS AURELIUS"), ("LETTERS", "SENECA"), ("ENNEADS", "PLOTINUS"),
          ("LIVES OF THE PHILOSOPHERS", "DIOGENES LAERTIUS")]
ESOTERIC_TITLES = ["HERMETICA", "THE EMERALD TABLE", "DE SPHAERA", "ALCHEMIA", "OPUS MAGNUM", "THE STARRY HOUSE",
                   "ON THE AETHER", "SIGILS", "EMBLEMATA", "THE SEVEN METALS", "DE MERCURIO", "TABULA", "THE LUNAR HOURS",
                   "GEOMETRIA", "DREAMS AND SIGNS", "PLANETARUM", "CIPHERS", "THE SALT OF STARS", "ASTRONOMICON",
                   "LAPIS", "AURORA", "THE QUIET FIRE", "ELEMENTA", "SPECULUM", "ORBIS", "VOX STELLARUM", "THE OLD ART",
                   "DE OCCULTA", "THE SMALL HOURS", "MONAS", "THE NIGHT SKY", "SAL SULPHUR MERCURIUS"]
CREAM = (0.90, 0.86, 0.76)
INK = (0.07, 0.07, 0.07)
LABEL_COLOURS = [(0.42, 0.09, 0.07), (0.08, 0.08, 0.08), (0.12, 0.2, 0.14), (0.5, 0.34, 0.16)]

NOUNS = ["FJORDS", "SKERRIES", "TIDES", "STONE", "TIMBER", "LIGHT", "THE NORTH", "WINTER", "SAGAS", "ATLAS",
         "LEDGERS", "LETTERS", "CHARTS", "MAPS", "HOUSES", "CRAFT", "GLASS", "CONCRETE", "RIVERS", "ISLANDS",
         "HARBOURS", "WEATHER", "BIRDS", "PINES", "MOSS", "HOURS", "NOTES", "ESSAYS", "POEMS", "ANNALS", "RECORDS",
         "MEMOIRS", "JOURNALS", "ORDER", "LOGIC", "NUMBERS", "MACHINES", "CLOCKS", "BRIDGES", "ROADS", "SHIPS",
         "SAILS", "IRON", "SALT", "FIRE", "ICE", "SNOW", "WIND", "STARS", "THE SEA", "THE COAST", "VALLEYS", "FORESTS",
         "LANTERNS", "KEYS", "GARDENS", "TOOLS", "WAYS", "LAWS", "NAMES", "SIGNS", "SONGS", "TALES", "WALLS"]
ADJECTIVES = ["OLD", "LONG", "QUIET", "NORTHERN", "GREY", "DEEP", "FIRST", "LAST", "NEW", "SMALL", "GREAT", "OPEN",
              "HIDDEN", "WESTERN", "EASTERN", "STILL", "WILD", "LOST", "COLD", "SLOW"]
SURNAMES = ["LIND", "HALVORSEN", "BERG", "STRAND", "NYGAARD", "DAHL", "VIK", "HOLM", "FJELL", "SUND", "AASEN",
            "LUND", "MOE", "EIDE", "SKOG", "BAKKE", "HAGEN", "NESS", "RUD", "SOLBERG", "VOLD", "TANGEN", "MYHRE",
            "ENGEN", "LIE", "BREKKE", "OKSNES", "ROLD", "AUNE", "KVAM"]
ROMAN = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII"]


def title(rng) -> str:
    n = NOUNS[rng.integers(len(NOUNS))]
    m = NOUNS[rng.integers(len(NOUNS))].replace("THE ", "")
    a = ADJECTIVES[rng.integers(len(ADJECTIVES))]
    forms = [n, n, f"{a} {n.replace('THE ', '')}", f"ON {n}", f"{n.replace('THE ', '')} AND {m}",
             f"A BOOK OF {m}", f"NOTES ON {m}", f"THE {a} {m}", f"{m} OF {n}"]
    return forms[rng.integers(len(forms))]


def short_title(rng) -> str:
    """One or two short words, for a label across a spine."""
    n = NOUNS[rng.integers(len(NOUNS))]
    if len(n) <= 6 and rng.random() < 0.5:
        a = ADJECTIVES[rng.integers(len(ADJECTIVES))]
        if len(a) <= 6:
            return f"{a} {n.replace('THE ', '')}"
    return n


def author(rng) -> str:
    return f"{chr(65 + rng.integers(26))}. {SURNAMES[rng.integers(len(SURNAMES))]}"


def material(img, rng, colour, kind):
    """Cloth (a fine weave) or leather (soft blotches, a grain) over the whole image."""
    h, w = img.shape[:2]
    img[:] = colour
    if kind == "leather":
        blotch = fbm(rng, h, w, 96) - 0.5
        grain = smooth_noise(rng, h, w, 6) - 0.5
        img *= (1.0 + blotch[..., None] * 0.32 + grain[..., None] * 0.08)
    else:
        weave = 0.5 + 0.5 * np.sin(np.arange(w) * 2.1)[None, :] * np.sin(np.arange(h) * 2.1)[:, None]
        mottle = fbm(rng, h, w, 96) - 0.5
        img *= (0.97 + weave[..., None] * 0.05 + mottle[..., None] * 0.12)
    img += rng.normal(0, 0.012, img.shape)


def lettering(text, px, max_w, max_h):
    """The text's mask at the largest size up to px that fits max_w x max_h (horizontal)."""
    for size in range(px, 1, -1):
        mask = text_mask(text, size)
        if mask.shape[1] <= max_w and mask.shape[0] <= max_h:
            return mask
    return text_mask(text, 1)[:max_h, :max_w]


# ---- spines -----------------------------------------------------------------------------------------------

def motif(kind: str, s: int) -> np.ndarray:
    """A gilt mark s x s: a sun (a ring round a dot), a crescent, the elements' triangles (up: fire; down: water; a bar
    through them: air, earth), a hexagram, or a ringed cross."""
    y, x = np.mgrid[-s:s, -s:s] + 0.5
    r = np.hypot(x, y) / s
    if kind == "sun":
        return ((r > 0.72) & (r < 0.88) | (r < 0.2)).astype(float)
    if kind == "crescent":
        r2 = np.hypot(x - s * 0.32, y - s * 0.12) / s
        return ((r < 0.82) & (r2 > 0.72)).astype(float)
    if kind == "ring_cross":
        return (((r > 0.72) & (r < 0.86)) | ((np.abs(x) < s * 0.06) & (r < 0.86)) | ((np.abs(y) < s * 0.06) & (r < 0.86))).astype(float)

    def tri(up, scale=1.0):
        yy = (y if up else -y) / (s * scale)
        xx = np.abs(x) / (s * scale)
        return (yy > -0.8) & (xx < (yy + 0.8) * 0.58)

    if kind == "hexagram":
        a, b = tri(True), tri(False)
        return ((a & ~tri(True, 0.82)) | (b & ~tri(False, 0.82))).astype(float)
    up = kind in ("fire", "air")
    shape = tri(up) & ~tri(up, 0.8)
    if kind in ("air", "earth"):
        shape |= (np.abs(y + (s * 0.3 if up else -s * 0.3)) < s * 0.07) & (np.abs(x) < s * 0.72)
    return shape.astype(float)


MOTIFS = ["sun", "crescent", "fire", "water", "air", "earth", "hexagram", "ring_cross"]


def paint_esoteric(img, rng, W, H):
    """An old esoteric binding: dark leather, three to five raised bands, the title in gilt capitals down the largest
    panel, a gilt mark in another, double gilt rules at every band."""
    colour = np.array(ESOTERIC[rng.integers(len(ESOTERIC))])
    material(img, rng, colour, "leather")
    bands = int(rng.integers(3, 6))
    top, bottom = H * 0.07, H * 0.93
    step = (bottom - top) / bands
    for k in range(bands + 1):
        y = top + k * step
        rect(img, 0, y - H * 0.009, W, y + H * 0.009, colour * 0.5)
        rect(img, 0, y - H * 0.009, W, y - H * 0.004, np.minimum(colour * 1.7 + 0.04, 1.0))
        for d in (-H * 0.018, H * 0.015):
            rect(img, W * 0.07, y + d, W * 0.93, y + d + 2, GILT, 0.85)
    words = ESOTERIC_TITLES[rng.integers(len(ESOTERIC_TITLES))] if rng.random() < 0.5 else TITLED[rng.integers(len(TITLED))][0]
    if rng.random() < 0.55 and bands >= 4:
        # The title across the top panel, a line to a word, the mark in the middle.
        lines = words.split(" ")[:3]
        px = 6
        y0 = top + step * 0.5 - len(lines) * px * 4.5
        for i, line in enumerate(lines):
            mask = lettering(line, px, int(W * 0.84), px * 7)
            stamp(img, mask, int((W - mask.shape[1]) / 2), int(y0 + i * px * 9), GILT, 0.92)
        mark_k = bands // 2
    else:
        # The title down the long way between the first and the third band.
        mask = lettering(words, 11, int(step * 1.9), int(W * 0.6))
        mask = np.rot90(mask, -1)
        stamp(img, mask, int((W - mask.shape[1]) / 2), int(top + step * 1.0 + (step * 2 - mask.shape[0]) / 2), GILT, 0.92)
        mark_k = 0 if rng.random() < 0.5 else bands - 1
    s = int(W * 0.14)
    cy = top + step * (mark_k + 0.5)
    stamp(img, motif(MOTIFS[rng.integers(len(MOTIFS))], s), int(W / 2 - s), int(cy - s), GILT, 0.9)
    if bands >= 4:
        for k in range(bands):
            if k != mark_k and rng.random() < 0.35:
                cy = top + step * (k + 0.5)
                t = int(W * 0.06)
                stamp(img, motif("sun" if rng.random() < 0.5 else "ring_cross", t), int(W / 2 - t), int(cy - t), GILT, 0.7)
    horizontal_tail = ROMAN[rng.integers(len(ROMAN))]
    mask = lettering(horizontal_tail, 7, int(W * 0.6), 60)
    stamp(img, mask, int((W - mask.shape[1]) / 2), int(bottom - step * 0.5 - mask.shape[0] / 2), GILT, 0.8)


def paint_titled(rng, title: str, who: str) -> np.ndarray:
    """A spine with its real title large in gilt capitals down it (and the author across the tail), on dark leather
    between raised bands, so it reads at arm's length: letters about a third of the spine's width."""
    W, H = SPINE[0] * SS, SPINE[1] * SS
    img = np.zeros((H, W, 3))
    colour = np.array((ESOTERIC + LEATHER)[rng.integers(len(ESOTERIC) + len(LEATHER))])
    material(img, rng, colour, "leather")
    top, bottom = H * 0.06, H * 0.94
    bands = 2 if len(title) > 16 else int(rng.integers(2, 4))
    # The title's panel from the first band down to the author's; the bands at its ends and, if short, one more above.
    edges = [top, top + (bottom - top) * 0.08] if bands == 2 else [top, top + (bottom - top) * 0.1, top + (bottom - top) * 0.2]
    edges += [bottom - (bottom - top) * 0.17, bottom]
    for y in edges:
        rect(img, 0, y - H * 0.008, W, y + H * 0.008, colour * 0.5)
        rect(img, 0, y - H * 0.008, W, y - H * 0.004, np.minimum(colour * 1.7 + 0.04, 1.0))
        for d in (-H * 0.017, H * 0.014):
            rect(img, W * 0.07, y + d, W * 0.93, y + d + 2, GILT, 0.85)
    y0, y1 = edges[-3] + H * 0.02, edges[-2] - H * 0.02
    if title == "HOLY BIBLE" or " " not in title and len(title) <= 7:
        # Short titles across the spine, a word to a line, large.
        lines = title.split(" ")
        px = 44 if len(title) <= 7 else 36
        y = (y0 + y1) / 2 - len(lines) * px * 0.75
        for i, line in enumerate(lines):
            mask = lettering(line, px, int(W * 0.86), px * 2)
            stamp(img, mask, int((W - mask.shape[1]) / 2), int(y + i * px * 1.5), GILT, 0.95)
    else:
        mask = lettering(title, 84, int(y1 - y0), int(W * 0.72))
        mask = np.rot90(mask, -1)
        stamp(img, mask, int((W - mask.shape[1]) / 2), int((y0 + y1) / 2 - mask.shape[0] / 2), GILT, 0.95)
    if who:
        mask = lettering(who, 40, int(H * 0.13), int(W * 0.5))
        mask = np.rot90(mask, -1)
        cy = (edges[-2] + edges[-1]) / 2
        stamp(img, mask, int((W - mask.shape[1]) / 2), int(cy - mask.shape[0] / 2), GILT, 0.9)
    if bands == 3:
        t = int(W * 0.1)
        cy = (edges[1] + edges[2]) / 2
        stamp(img, motif(MOTIFS[rng.integers(len(MOTIFS))], t), int(W / 2 - t), int(cy - t), GILT, 0.85)
    x = (np.arange(W) + 0.5) / W
    img *= (0.62 + 0.38 * np.sin(np.pi * x) ** 0.6)[None, :, None]
    for a, b in ((0, H * 0.012), (H * 0.988, H)):
        rect(img, 0, a, W, b, img.mean(axis=(0, 1)) * 0.7, 0.8)
    wear = fbm(rng, H, W, 48)
    img *= (1.0 + np.clip(wear - 0.66, 0, 1)[..., None] * 0.45)
    return downsample(np.clip(img, 0, 1))


def paint_spine(rng) -> np.ndarray:
    W, H = SPINE[0] * SS, SPINE[1] * SS
    img = np.zeros((H, W, 3))
    roll = rng.random()
    if roll < 0.25:
        paint_esoteric(img, rng, W, H)
        x = (np.arange(W) + 0.5) / W
        img *= (0.62 + 0.38 * np.sin(np.pi * x) ** 0.6)[None, :, None]
        for y0, y1 in ((0, H * 0.012), (H * 0.988, H)):
            rect(img, 0, y0, W, y1, img.mean(axis=(0, 1)) * 0.7, 0.8)
        wear = fbm(rng, H, W, 48)
        img *= (1.0 + np.clip(wear - 0.64, 0, 1)[..., None] * 0.5)
        return downsample(np.clip(img, 0, 1))
    roll = rng.random()
    if roll < 0.24:
        style = "banded"
    elif roll < 0.58:
        style = "cloth"
    elif roll < 0.72:
        style = "bands"
    elif roll < 0.86:
        style = "paper"
    else:
        style = "label"
    leather = style == "banded" or (style == "label" and rng.random() < 0.5)
    colour = np.array(LEATHER[rng.integers(len(LEATHER))] if leather else CLOTH[rng.integers(len(CLOTH))])
    if style == "paper":
        colour = np.array([(0.88, 0.85, 0.78), (0.92, 0.91, 0.88), (0.78, 0.76, 0.72), (0.83, 0.74, 0.6)][rng.integers(4)])
    material(img, rng, colour, "leather" if leather else "cloth")
    light = float(colour.mean())
    ink = np.array(INK) if light > 0.5 else (np.array(GILT) if rng.random() < 0.6 or leather else np.array(CREAM))
    words = title(rng)
    who = author(rng)

    def vertical(text, centre_y, span, px, colour_, top_down=True):
        mask = lettering(text, px, span, int(W * 0.62))
        mask = np.rot90(mask, -1 if top_down else 1)
        y = int(centre_y - mask.shape[0] / 2)
        x = int((W - mask.shape[1]) / 2)
        stamp(img, mask, x, y, colour_, 0.95)

    def horizontal(text, y, px, colour_):
        mask = lettering(text, px, int(W * 0.84), px * 7)
        stamp(img, mask, int((W - mask.shape[1]) / 2), int(y), colour_, 0.95)

    if style == "banded":
        bands = rng.integers(4, 6)
        top, bottom = H * 0.06, H * 0.94
        step = (bottom - top) / bands
        for k in range(bands + 1):
            y = top + k * step
            rect(img, 0, y - H * 0.008, W, y + H * 0.008, colour * 0.55)
            rect(img, 0, y - H * 0.008, W, y - H * 0.004, np.minimum(colour * 1.6, 1.0))
            for d in (-H * 0.016, H * 0.014):
                rect(img, W * 0.08, y + d, W * 0.92, y + d + 3, GILT, 0.9)
        label = LABEL_COLOURS[rng.integers(len(LABEL_COLOURS))]
        y0, y1 = top + step * 0.18, top + step * 0.92
        rect(img, W * 0.1, y0, W * 0.9, y1, label)
        frame_lines(img, W * 0.12, y0 + 6, W * 0.88, y1 - 6, 3, GILT, 0.8)
        lines = short_title(rng).split(" ")[:2]
        px = 6
        total = len(lines) * px * 9
        for i, line in enumerate(lines):
            horizontal(line, (y0 + y1) / 2 - total / 2 + i * px * 9 + px, px, GILT)
        horizontal(ROMAN[rng.integers(len(ROMAN))], top + step * 1.35, 8, GILT)
        for k in range(2, bands):
            cy = top + step * (k + 0.5)
            s = W * 0.12
            diamond = np.clip(1.0 - (np.abs(np.arange(-s, s)[None, :]) + np.abs(np.arange(-s, s)[:, None])) / s, 0, 1)
            stamp(img, (diamond > 0.35).astype(float), int(W / 2 - s), int(cy - s), GILT, 0.85)
    elif style == "cloth":
        vertical(words, H * 0.41, int(H * 0.58), 12, ink)
        vertical(who, H * 0.855, int(H * 0.17), 7, ink)
        if rng.random() < 0.6:
            rect(img, W * 0.3, H * 0.955, W * 0.7, H * 0.975, ink, 0.9)
        if rng.random() < 0.4:
            for y in (H * 0.05, H * 0.95):
                rect(img, 0, y, W, y + 4, ink, 0.8)
    elif style == "bands":
        band = np.array(CLOTH[rng.integers(len(CLOTH))])
        rect(img, 0, H * 0.04, W, H * 0.17, band)
        rect(img, 0, H * 0.83, W, H * 0.96, band)
        band_ink = np.array(INK) if float(band.mean()) > 0.5 else np.array(CREAM)
        vertical(words, H * 0.5, int(H * 0.6), 12, ink)
        vertical(who.split(" ")[-1], H * 0.105, int(H * 0.11), 6, band_ink)
    elif style == "paper":
        block = np.array(CLOTH[rng.integers(len(CLOTH))])
        y0 = H * rng.uniform(0.08, 0.2)
        rect(img, 0, y0, W, y0 + H * 0.12, block)
        vertical(words, H * 0.6, int(H * 0.52), 11, INK)
        vertical(who, y0 + H * 0.06, int(H * 0.11), 6, CREAM if float(block.mean()) < 0.5 else INK)
        rect(img, W * 0.36, H * 0.93, W * 0.64, H * 0.96, block)
    else:   # a pasted paper label with the title across
        paper = np.array((0.86, 0.82, 0.72))
        y0, y1 = H * 0.1, H * 0.3
        rect(img, W * 0.1, y0, W * 0.9, y1, paper)
        frame_lines(img, W * 0.14, y0 + 8, W * 0.86, y1 - 8, 2, INK, 0.7)
        for i, line in enumerate(short_title(rng).split(" ")[:2]):
            horizontal(line, y0 + 24 + i * 46, 5, INK)
        horizontal(who.split(" ")[-1], y1 - 40, 4, INK)
        rect(img, W * 0.1, H * 0.86, W * 0.9, H * 0.9, paper, 0.9)
    # The spine's round: darker towards both edges; head and tail caps; scuffs.
    x = (np.arange(W) + 0.5) / W
    img *= (0.62 + 0.38 * np.sin(np.pi * x) ** 0.6)[None, :, None]
    for y0, y1 in ((0, H * 0.012), (H * 0.988, H)):
        rect(img, 0, y0, W, y1, img.mean(axis=(0, 1)) * 0.7, 0.8)
    wear = fbm(rng, H, W, 48)
    img *= (1.0 + np.clip(wear - 0.68, 0, 1)[..., None] * 0.35)
    return downsample(np.clip(img, 0, 1))


# ---- covers ------------------------------------------------------------------------------------------------

def paint_cover(rng) -> np.ndarray:
    W, H = COVER[0] * SS, COVER[1] * SS
    img = np.zeros((H, W, 3))
    leather = rng.random() < 0.35
    colour = np.array(LEATHER[rng.integers(len(LEATHER))] if leather else CLOTH[rng.integers(len(CLOTH))])
    material(img, rng, colour, "leather" if leather else "cloth")
    light = float(colour.mean())
    ink = np.array(INK) if light > 0.5 else (np.array(GILT) if leather or rng.random() < 0.5 else np.array(CREAM))
    # A blind-stamped or gilt frame.
    m = W * 0.08
    frame_lines(img, m, m, W - m, H - m, 6, colour * 0.7 if rng.random() < 0.5 else ink, 0.9)
    if rng.random() < 0.5:
        frame_lines(img, m + 22, m + 22, W - m - 22, H - m - 22, 3, ink, 0.7)
    words = title(rng).split(" ")
    lines, line = [], ""
    for word in words:
        if len(line) + len(word) + 1 > 10 and line:
            lines.append(line)
            line = word
        else:
            line = (line + " " + word).strip()
    lines.append(line)
    y = H * 0.18
    for line in lines[:3]:
        mask = lettering(line, 14, int(W * 0.7), 14 * 7)
        stamp(img, mask, int((W - mask.shape[1]) / 2), int(y), ink, 0.95)
        y += mask.shape[0] + 40
    # An emblem: a ring with a star, or a diamond.
    cx, cy, r = W / 2, H * 0.66, W * 0.12
    yy, xx = np.mgrid[0:H, 0:W]
    d = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2)
    if rng.random() < 0.6:
        ring = ((d > r - 10) & (d < r)).astype(float)
        angle = np.arctan2(yy - cy, xx - cx)
        star = (d < r * (0.35 + 0.55 * np.abs(np.cos(angle * 2)) ** 8)).astype(float)
        img[:] = img * (1 - (ring + star).clip(0, 1)[..., None] * 0.9) + ink * (ring + star).clip(0, 1)[..., None] * 0.9
    else:
        diamond = ((np.abs(xx - cx) + np.abs(yy - cy)) < r).astype(float)
        img[:] = img * (1 - diamond[..., None] * 0.85) + ink * diamond[..., None] * 0.85
    mask = lettering(author(rng), 8, int(W * 0.6), 8 * 7)
    stamp(img, mask, int((W - mask.shape[1]) / 2), int(H * 0.84), ink, 0.9)
    # The hinge along the spine side (left as you look at the front) and wear at the corners.
    rect(img, 0, 0, W * 0.05, H, colour * 0.8, 0.8)
    wear = fbm(rng, H, W, 96)
    img *= (1.0 + np.clip(wear - 0.68, 0, 1)[..., None] * 0.35)
    return downsample(np.clip(img, 0, 1))


# ---- the strip: pages, parchment, pegboard, globe --------------------------------------------------------------

def paint_pages(rng, kind) -> np.ndarray:
    W = H = 256 * SS
    base = {"cream": (0.90, 0.86, 0.76), "white": (0.93, 0.92, 0.89), "aged": (0.80, 0.72, 0.56), "gilt": (0.78, 0.62, 0.32)}[kind]
    img = np.zeros((H, W, 3)) + np.array(base)
    # Leaves: fine lines along the block (the cell's u), each leaf a little different.
    leaf = (np.arange(H) // 12)
    shade = 0.93 + 0.07 * np.random.default_rng(int(rng.integers(1 << 30))).random(leaf.max() + 1)[leaf]
    gap = (np.arange(H) % 12 < 2)
    img *= (shade * np.where(gap, 0.82, 1.0))[:, None, None]
    img *= (0.95 + 0.1 * fbm(rng, H, W, 160))[..., None]
    if kind == "gilt":
        img *= (0.9 + 0.25 * fbm(rng, H, W, 24))[..., None]
    return downsample(np.clip(img, 0, 1))


def paint_parchment(rng) -> np.ndarray:
    W = H = 256 * SS
    img = np.zeros((H, W, 3)) + np.array((0.84, 0.76, 0.6))
    img *= (0.86 + 0.2 * smooth_noise(rng, H, W, 90))[..., None]
    img *= (0.95 + 0.06 * smooth_noise(rng, H, W, 12))[..., None]
    # Faint lines of writing.
    for k in range(14):
        y = int(H * (0.08 + k * 0.064))
        x = int(W * 0.08)
        while x < W * 0.9:
            word = int(rng.integers(30, 120))
            rect(img, x, y, min(x + word, W * 0.92), y + 10, (0.32, 0.24, 0.16), 0.35)
            x += word + 24
    edge = np.minimum.outer(np.minimum(np.arange(H), H - 1 - np.arange(H)), np.minimum(np.arange(W), W - 1 - np.arange(W)))
    img *= (0.75 + 0.25 * np.clip(edge / 60.0, 0, 1))[..., None]
    return downsample(np.clip(img, 0, 1))


def paint_pegboard(rng) -> np.ndarray:
    """Birch-faced pegboard: holes on a 16 x 16 grid (tiles seamlessly)."""
    W = H = 256 * SS
    img = np.zeros((H, W, 3)) + np.array((0.74, 0.64, 0.5))
    grain = smooth_noise(rng, H, W // 8, 6)
    img *= (0.92 + 0.12 * np.repeat(grain, 8, axis=1)[:, :W])[..., None]
    pitch = W // 16
    yy, xx = np.mgrid[0:H, 0:W]
    d = np.sqrt(((xx % pitch) - pitch / 2) ** 2 + ((yy % pitch) - pitch / 2) ** 2)
    hole = np.clip((pitch * 0.17 - d) / 3.0, 0, 1)
    rim = np.clip((pitch * 0.22 - d) / 3.0, 0, 1) - hole
    img = img * (1 - hole[..., None]) + np.array((0.05, 0.04, 0.035)) * hole[..., None]
    img *= (1 - rim[..., None] * 0.18)
    return downsample(np.clip(img, 0, 1))


def value_noise3(p, seed):
    """Smooth 3D value noise at points p (..., 3), values 0..1."""
    i = np.floor(p).astype(np.int64)
    f = p - i
    f = f * f * (3 - 2 * f)

    def h(ix, iy, iz):
        n = (ix * 374761393 + iy * 668265263 + iz * 2147483647 + seed * 144269) & 0xFFFFFFFF
        n = (n ^ (n >> 13)) * 1274126177 & 0xFFFFFFFF
        return ((n ^ (n >> 16)) & 0xFFFF) / 65535.0

    x, y, z = i[..., 0], i[..., 1], i[..., 2]
    fx, fy, fz = f[..., 0], f[..., 1], f[..., 2]
    result = 0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = (fx if dx else 1 - fx) * (fy if dy else 1 - fy) * (fz if dz else 1 - fz)
                result = result + w * h(x + dx, y + dy, z + dz)
    return result


def paint_globe(rng) -> np.ndarray:
    """An old globe, equirectangular: aged blue-green seas, parchment lands, a graticule every 15 degrees."""
    W, H = 512 * SS // 2, 256 * SS // 2   # painted at twice its size (it is large)
    lon = (np.arange(W) + 0.5) / W * 2 * np.pi - np.pi
    lat = np.pi / 2 - (np.arange(H) + 0.5) / H * np.pi
    LON, LAT = np.meshgrid(lon, lat)
    p = np.stack([np.cos(LAT) * np.cos(LON), np.sin(LAT), np.cos(LAT) * np.sin(LON)], axis=-1)
    n = 0
    amp, total = 1.0, 0
    for octave in range(6):
        n = n + amp * value_noise3(p * (1.6 * 2 ** octave) + 7.3, 11 + octave)
        total += amp
        amp *= 0.5
    n = n / total
    land = np.clip((n - 0.52) / 0.012, 0, 1)
    coast = np.clip(1 - np.abs(n - 0.52) / 0.006, 0, 1)
    sea = np.array((0.42, 0.52, 0.5)) * (0.9 + 0.2 * n[..., None])
    ground = np.array((0.80, 0.70, 0.5)) * (0.85 + 0.3 * (n[..., None] - 0.5))
    img = sea * (1 - land[..., None]) + ground * land[..., None]
    img *= (1 - coast[..., None] * 0.45)
    lines = (np.abs((np.degrees(LON) + 180) % 15 - 7.5) > 7.2) | (np.abs((np.degrees(LAT) + 90) % 15 - 7.5) > 7.2)
    img = img * (1 - lines[..., None] * 0.35) + np.array((0.3, 0.25, 0.18)) * lines[..., None] * 0.35
    img *= (0.88 + 0.16 * smooth_noise(rng, H, W, 40))[..., None]
    h, w, c = img.shape
    return np.clip(img.reshape(h // 2, 2, w // 2, 2, c).mean(axis=(1, 3)), 0, 1)


# ---- the atlas -----------------------------------------------------------------------------------------------

def spine_cell(i):
    return ((i % SPINE_COLUMNS) * SPINE[0], (i // SPINE_COLUMNS) * SPINE[1], SPINE[0], SPINE[1])


def cover_cell(i):
    return ((i % COVER_COLUMNS) * COVER[0], COVER_Y + (i // COVER_COLUMNS) * COVER[1], COVER[0], COVER[1])


def strip_cell(name):
    x, w = STRIP[name]
    return (x, STRIP_Y, w, 256)


def to_blender(cell, inset=0.5):
    """A cell (x, y, w, h in pixels, row 0 at the top) as (u0, v0, u1, v1) with v up from the bottom, inset by
    `inset` pixels so mipmaps don't bleed in from the neighbours."""
    x, y, w, h = cell
    return ((x + inset) / SIZE, 1 - (y + h - inset) / SIZE, (x + w - inset) / SIZE, 1 - (y + inset) / SIZE)


def spine_rect(i):
    return to_blender(spine_cell(i % SPINES), 1.0)


def cover_rect(i):
    return to_blender(cover_cell(i % COVERS), 1.5)


def strip_rect(name):
    return to_blender(strip_cell(name), 1.5)


def build(out_dir: Path) -> Path:
    out_dir.mkdir(parents=True, exist_ok=True)
    rng = np.random.default_rng(1907)
    atlas = np.zeros((SIZE, SIZE, 3))
    for i in range(SPINES):
        x, y, w, h = spine_cell(i)
        atlas[y:y + h, x:x + w] = paint_titled(rng, *TITLED[i]) if i < len(TITLED) else paint_spine(rng)
    for i in range(COVERS):
        x, y, w, h = cover_cell(i)
        atlas[y:y + h, x:x + w] = paint_cover(rng)
    for kind in PAGES:
        x, y, w, h = strip_cell("page_" + kind)
        atlas[y:y + h, x:x + w] = paint_pages(rng, kind)
    for name, painter in (("parchment", paint_parchment), ("pegboard", paint_pegboard), ("globe", paint_globe)):
        x, y, w, h = strip_cell(name)
        atlas[y:y + h, x:x + w] = painter(rng)
    pixels = (atlas * 255.0 + 0.5).astype(np.uint8)
    path = write_jpeg(out_dir / "atlas.jpg", pixels)
    cells = {"size": SIZE, "titled": len(TITLED), "spines": [spine_cell(i) for i in range(SPINES)], "covers": [cover_cell(i) for i in range(COVERS)]}
    cells.update({name: strip_cell(name) for name in STRIP})
    (out_dir / "atlas.json").write_text(json.dumps({"_comment": "Cells of atlas.jpg in pixels, [x, y, width, height], "
        "row 0 at the top (tools/blender/props/atlas.py). Spines have the book's head at the top of the cell, covers "
        "too; the globe is equirectangular.", **cells}, indent=1) + "\n", encoding="utf-8")
    return path


def write_jpeg(path: Path, pixels: np.ndarray, quality=92) -> Path:
    """A JPEG through Blender's image writer (no colour management on the way: the pixels are already sRGB), or a
    PNG beside it when run outside Blender."""
    try:
        import bpy
    except ImportError:
        path = path.with_suffix(".png")
        write_png(path, pixels)
        return path
    height, width, _ = pixels.shape
    image = bpy.data.images.new("props_atlas", width, height, alpha=False)
    rgba = np.concatenate([pixels[::-1].astype(np.float32) / 255.0, np.ones((height, width, 1), np.float32)], axis=-1)
    image.pixels.foreach_set(rgba.ravel())
    image.file_format = "JPEG"
    image.save(filepath=str(path), quality=quality)
    bpy.data.images.remove(image)
    return path


def write_png(path, pixels: np.ndarray):
    """A PNG from (h, w, 3 or 4) uint8, row 0 at the top. Plain zlib, no timestamps: the same pixels, the same file."""
    height, width, channels = pixels.shape
    color_type = 6 if channels == 4 else 2
    raw = b"".join(b"\x00" + pixels[y].tobytes() for y in range(height))

    def chunk(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    header = struct.pack(">IIBBBBB", width, height, 8, color_type, 0, 0, 0)
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    with open(path, "wb") as handle:
        handle.write(data)


if __name__ == "__main__":
    import sys
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    print(build(Path(args[0] if args else "assets/nordic/props/textures")))
