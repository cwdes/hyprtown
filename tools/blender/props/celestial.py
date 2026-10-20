"""The celestial globe's sky (Home's office): an equirectangular map for the sphere on the celestial_globe
stand (antiquities.py), painted as the old engraved globes were, gilt on a dark lacquered ground: the hour circles and
parallels, the equator lettered in hours (I to XXIV), the ecliptic as a band with its degrees, the polar circles, the
Milky Way as a pale haze, the brighter stars at their real places (right ascension and declination, J2000, rounded)
with the old figures' lines between them, a scatter of fainter ones, and a cartouche, COELUM STELLATUM. Our own, from
public star positions; the lettering is EB Garamond (books_atlas.py's serif, SIL OFL 1.1).

    blender --background --python tools/blender/props/celestial.py -- assets/nordic/props/textures
    # writes celestial.jpg (2048 x 1024, sRGB); top row the north pole, u = right ascension. Same seed, same file.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import atlas as A  # noqa: E402
import books_atlas as B  # noqa: E402

WIDTH, HEIGHT = 2048, 1024
SS = 2
GROUND = np.array((0.10, 0.12, 0.20))
GILT = np.array((0.78, 0.63, 0.37))
HAZE = np.array((0.42, 0.42, 0.46))

# name: [(ra hours, dec degrees), ...] and the lines between them (index pairs).
FIGURES = {
    "orion": ([(5.92, 7.4), (5.42, 6.35), (5.68, -1.94), (5.60, -1.20), (5.53, -0.30), (5.80, -9.67), (5.24, -8.2), (5.59, 9.93)],
              [(0, 1), (0, 2), (1, 4), (2, 3), (3, 4), (2, 5), (4, 6), (0, 7), (1, 7)]),
    "ursa_major": ([(11.06, 61.75), (11.03, 56.38), (11.90, 53.69), (12.26, 57.03), (12.90, 55.96), (13.40, 54.93), (13.79, 49.31)],
                   [(0, 1), (1, 2), (2, 3), (3, 0), (3, 4), (4, 5), (5, 6)]),
    "cassiopeia": ([(0.15, 59.15), (0.68, 56.54), (0.95, 60.72), (1.43, 60.24), (1.91, 63.67)], [(0, 1), (1, 2), (2, 3), (3, 4)]),
    "cygnus": ([(20.69, 45.28), (20.37, 40.26), (20.77, 33.97), (19.75, 45.13), (19.51, 27.96)], [(0, 1), (1, 2), (1, 3), (1, 4)]),
    "scorpius": ([(16.09, -19.81), (16.01, -22.62), (15.98, -26.11), (16.49, -26.43), (16.60, -28.22), (16.84, -34.29),
                  (16.86, -38.05), (16.91, -42.36), (17.20, -43.24), (17.62, -43.0), (17.79, -40.13), (17.71, -39.03), (17.56, -37.10)],
                 [(0, 1), (1, 2), (1, 3), (3, 4), (4, 5), (5, 6), (6, 7), (7, 8), (8, 9), (9, 10), (10, 11), (11, 12)]),
    "leo": ([(10.14, 11.97), (10.12, 16.76), (10.33, 19.84), (9.76, 23.77), (9.88, 26.0), (11.24, 20.52), (11.82, 14.57), (11.24, 15.43)],
            [(0, 1), (1, 2), (2, 3), (3, 4), (2, 5), (5, 6), (6, 7), (7, 0)]),
    "taurus": ([(4.60, 16.51), (4.48, 19.18), (4.38, 17.54), (4.33, 15.63), (5.44, 28.61), (5.63, 21.14), (3.79, 24.1)],
               [(0, 3), (3, 2), (2, 1), (1, 4), (0, 5), (3, 6)]),
    "gemini": ([(7.58, 31.89), (7.76, 28.03), (6.63, 16.40), (6.73, 25.13), (6.38, 22.51)], [(0, 3), (3, 4), (1, 2), (0, 1)]),
    "lyra": ([(18.62, 38.78), (18.75, 37.6), (18.98, 32.69), (18.83, 33.36)], [(0, 1), (1, 3), (3, 2), (2, 1)]),
    "aquila": ([(19.85, 8.87), (19.77, 10.61), (19.92, 6.41), (19.10, 13.86), (20.19, -0.82)], [(0, 1), (0, 2), (1, 3), (2, 4)]),
    "crux": ([(12.44, -63.1), (12.52, -57.11), (12.80, -59.69), (12.25, -58.75)], [(0, 1), (2, 3)]),
}
# Bright stars outside the figures: Sirius, Procyon, Arcturus, Spica, Capella, Fomalhaut, Canopus, Achernar, Polaris,
# Alpha and Beta Centauri, Regulus's neighbours aside.
SINGLES = [(6.75, -16.72), (7.66, 5.22), (14.26, 19.18), (13.42, -11.16), (5.28, 46.0), (22.96, -29.62), (6.40, -52.70),
           (1.63, -57.24), (2.53, 89.26), (14.66, -60.83), (14.06, -60.37), (23.06, 28.08), (0.14, 29.09), (2.12, 23.46)]
ROMAN = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII", "XIII", "XIV", "XV", "XVI", "XVII",
         "XVIII", "XIX", "XX", "XXI", "XXII", "XXIII", "XXIV"]


def grid():
    h, w = HEIGHT * SS, WIDTH * SS
    lon = (np.arange(w) + 0.5) / w * 2 * math.pi
    lat = math.pi / 2 - (np.arange(h) + 0.5) / h * math.pi
    return np.meshgrid(lon, lat)


def unit(lon, lat):
    return np.stack([np.cos(lat) * np.cos(lon), np.cos(lat) * np.sin(lon), np.sin(lat)], axis=-1)


def great_circle(p, pole, width):
    """How much of a line of `width` radians along the great circle round `pole` covers each pixel (0..1)."""
    d = np.abs(np.arcsin(np.clip(p @ pole, -1, 1)))
    return np.clip(1.0 - (d - width * 0.5) / (1.5 / (HEIGHT * SS) * math.pi), 0, 1)


def over(img, cover, colour, alpha=1.0):
    a = (np.clip(cover, 0, 1) * alpha)[..., None]
    img[:] = img * (1 - a) + colour * a


def stamp(img, mask, cx, cy, colour, alpha=0.95):
    h, w = mask.shape
    x0, y0 = int(round(cx - w / 2)), int(round(cy - h / 2))
    H, W = img.shape[:2]
    for dx in (0, -W, W):   # wrap round the seam
        xa, xb = max(0, x0 + dx), min(W, x0 + dx + w)
        ya, yb = max(0, y0), min(H, y0 + h)
        if xa < xb and ya < yb:
            m = mask[ya - y0:yb - y0, xa - x0 - dx:xb - x0 - dx][..., None] * alpha
            img[ya:yb, xa:xb] = img[ya:yb, xa:xb] * (1 - m) + colour * m


def pixel(ra_hours, dec):
    """A sky position's pixel: u is right ascension (0 to 24 hours across), v declination (the north pole at the top),
    as the grid's longitude and latitude are."""
    u = (ra_hours / 24.0) % 1.0
    v = (90.0 - dec) / 180.0
    return u * WIDTH * SS, v * HEIGHT * SS


def star(img, ra, dec, size, colour=GILT):
    cx, cy = pixel(ra, dec)
    r = size * SS
    sq = 1.0 / max(0.08, math.cos(math.radians(dec)))
    half = int(r * 3 * sq) + 2
    ys = np.arange(int(cy) - int(r * 3) - 2, int(cy) + int(r * 3) + 3)
    xs = np.arange(int(cx) - half, int(cx) + half + 1)
    ys = ys[(ys >= 0) & (ys < img.shape[0])]
    X, Y = np.meshgrid(xs, ys)
    d = np.hypot((X - cx) / sq, Y - cy)
    cover = np.clip(r - d + 0.5, 0, 1) + 0.35 * np.exp(-(d / (r * 1.8)) ** 2)
    img[Y, X % img.shape[1]] = img[Y, X % img.shape[1]] * (1 - np.clip(cover, 0, 1)[..., None]) + colour * np.clip(cover, 0, 1)[..., None]


def segment(img, a, b, width, colour, alpha):
    """A figure's line between two stars, as short steps along the great circle (fine at these lengths)."""
    (ra0, d0), (ra1, d1) = a, b
    if abs(ra1 - ra0) > 12:
        ra1 += 24 if ra0 > ra1 else -24
    n = 60
    for k in range(n + 1):
        t = k / n
        ra, dec = ra0 + (ra1 - ra0) * t, d0 + (d1 - d0) * t
        cx, cy = pixel(ra, dec)
        sq = 1.0 / max(0.08, math.cos(math.radians(dec)))
        r = width * SS
        x0, x1 = int(cx - r * sq - 2), int(cx + r * sq + 3)
        y0, y1 = max(0, int(cy - r - 2)), min(img.shape[0], int(cy + r + 3))
        X, Y = np.meshgrid(np.arange(x0, x1), np.arange(y0, y1))
        d = np.hypot((X - cx) / sq, Y - cy)
        cover = np.clip(r - d + 0.5, 0, 1) * alpha
        cur = img[Y, X % img.shape[1]]
        img[Y, X % img.shape[1]] = np.maximum(cur, cur * (1 - cover[..., None]) + colour * cover[..., None])


def build(out_dir: Path) -> Path:
    rng = np.random.default_rng(2610)
    lon, lat = grid()
    p = unit(lon, lat)
    h, w = lat.shape
    img = np.zeros((h, w, 3)) + GROUND
    # The lacquer: soft mottling, a little warmer where the varnish has aged, darker towards the poles' handling.
    mottle = A.fbm(rng, h, w, 260, 4)
    img *= (0.78 + 0.45 * mottle)[..., None]
    warm = A.fbm(rng, h, w, 500, 3)
    img += (warm[..., None] - 0.5) * np.array((0.04, 0.025, -0.01))
    # The Milky Way: a pale haze round its great circle (its north pole at RA 12h51m, Dec +27.1), ragged.
    gp = unit(np.array(math.radians(192.86)), np.array(math.radians(27.13)))
    d = np.abs(np.arcsin(np.clip(p @ gp, -1, 1)))
    rag = A.fbm(rng, h, w, 90, 4)
    haze = np.exp(-(d / np.radians(9.0 + 6.0 * rag)) ** 2) * (0.35 + 0.65 * rag)
    over(img, haze, HAZE, 0.22)
    # Hour circles every hour, parallels every ten degrees: hairlines.
    fine = 0.0016
    for k in range(24):
        a = 2 * math.pi * k / 24
        # Each hour circle stops at the parallels of 80 degrees, as on the old globes (they would crowd the poles).
        over(img, great_circle(p, np.array((-math.sin(a), math.cos(a), 0.0)), fine) * (np.abs(lat) < math.radians(80)), GILT, 0.42)
    for dec in range(-80, 90, 10):
        if dec == 0:
            continue
        dd = np.abs(lat - math.radians(dec))
        over(img, np.clip(1 - (dd - fine / 2) / (1.5 / h * math.pi), 0, 1), GILT, 0.38)
    # The equator (double), the polar circles, the tropics; the ecliptic's band 8 degrees each side, its middle line.
    for off in (-0.0035, 0.0035):
        over(img, np.clip(1 - (np.abs(lat - off) - 0.0012) / (1.5 / h * math.pi), 0, 1), GILT, 0.9)
    for dec in (66.56, -66.56, 23.44, -23.44):
        over(img, np.clip(1 - (np.abs(lat - math.radians(dec)) - 0.0022) / (1.5 / h * math.pi), 0, 1), GILT, 0.7)
    eps = math.radians(23.44)
    ep = np.array((0.0, -math.sin(eps), math.cos(eps)))
    over(img, great_circle(p, ep, 0.003), GILT, 0.9)
    s = p @ ep
    for edge in (math.radians(8), -math.radians(8)):
        over(img, np.clip(1 - (np.abs(np.arcsin(np.clip(s, -1, 1)) - edge) - 0.0012) / (1.5 / h * math.pi), 0, 1), GILT, 0.75)
    # The ecliptic's degrees: a tick every 5 degrees across the band's lower half, a long one every 30 (the signs).
    for k in range(72):
        L = 2 * math.pi * k / 72
        v = np.array((math.cos(L), math.sin(L) * math.cos(eps), math.sin(L) * math.sin(eps)))
        ra = (math.degrees(math.atan2(v[1], v[0])) / 15.0) % 24
        dec = math.degrees(math.asin(v[2]))
        reach = 8.0 if k % 6 == 0 else 2.5
        a = v + ep * math.radians(-reach if k % 6 else -8.0)   # across the band: along the ecliptic's pole
        b = v + ep * math.radians(reach if k % 6 == 0 else 0.0)
        aa = ((math.degrees(math.atan2(a[1], a[0])) / 15.0) % 24, math.degrees(math.asin(a[2] / np.linalg.norm(a))))
        bb = ((math.degrees(math.atan2(b[1], b[0])) / 15.0) % 24, math.degrees(math.asin(b[2] / np.linalg.norm(b))))
        segment(img, aa, bb, 0.9, GILT, 0.8)
    # The hours along the equator, just north of it.
    for k in range(24):
        mask = B.block(ROMAN[k], 15 * SS, 60 * SS, 18 * SS, 0.06, 0, 1)
        cx, cy = pixel(k + 0.5, 3.2)
        stamp(img, mask, cx, cy, GILT, 0.95)
    # A scatter of faint stars, then the figures' lines and their stars, then the bright singles.
    for k in range(900):
        z = rng.uniform(-1, 1)
        ra = rng.uniform(0, 24)
        dec = math.degrees(math.asin(z))
        star(img, ra, dec, 0.55 + rng.exponential(0.35), GILT * rng.uniform(0.75, 1.0))
    for stars, lines in FIGURES.values():
        for a, b in lines:
            segment(img, stars[a], stars[b], 0.75, GILT, 0.55)
        for k, (ra, dec) in enumerate(stars):
            star(img, ra, dec, 2.0 + 1.6 * rng.random())
    for ra, dec in SINGLES:
        star(img, ra, dec, 3.0 + 1.5 * rng.random())
    # The cartouche: a double-ruled frame, the name in it, south of the ecliptic in the empty sky of Fornax and
    # Sculptor; drawn squeezed to the latitude's scale so it reads true on the sphere.
    dec = -38.0
    cx, cy = pixel(3.4, dec)
    text = B.block("COELUM STELLATUM", 26 * SS, 330 * SS, 30 * SS, 0.12, 0, 1)
    sub = B.block("MDCLXXX", 13 * SS, 120 * SS, 16 * SS, 0.2, 0, 1)
    fw, fh = text.shape[1] + 50 * SS, text.shape[0] + sub.shape[0] + 46 * SS
    frame = np.zeros((fh, fw), np.float32)
    for inset, t in ((0, 3), (8 * SS, 1)):
        frame[inset:inset + t * SS, inset:fw - inset] = 1
        frame[fh - inset - t * SS:fh - inset, inset:fw - inset] = 1
        frame[inset:fh - inset, inset:inset + t * SS] = 1
        frame[inset:fh - inset, fw - inset - t * SS:fw - inset] = 1
    sq = 1.0 / math.cos(math.radians(dec))
    panel = np.ones((fh, fw), np.float32)
    big = B._resize(panel, 1.0)
    over_mask = B._resize(frame, 1.0)
    # Widen what is drawn by the latitude's stretch (the sphere squeezes it back).
    def widen(m):
        hh, ww = m.shape
        xs = np.linspace(0, ww - 1, int(ww * sq))
        x0 = np.floor(xs).astype(int)
        x1 = np.minimum(x0 + 1, ww - 1)
        f = xs - x0
        return m[:, x0] * (1 - f) + m[:, x1] * f
    stamp(img, widen(big), cx, cy, GROUND * 0.7, 0.85)
    stamp(img, widen(over_mask), cx, cy, GILT, 0.9)
    stamp(img, widen(text), cx, cy - sub.shape[0] * 0.55, GILT, 0.95)
    stamp(img, widen(sub), cx, cy + text.shape[0] * 0.6 + 4 * SS, GILT, 0.85)
    # Wear: the gilt rubbed where hands turn it, a fine craquelure of lighter lacquer.
    rub = A.fbm(rng, h, w, 40, 3)
    img = img * (0.92 + 0.12 * rub[..., None])
    img = img.reshape(HEIGHT, SS, WIDTH, SS, 3).mean(axis=(1, 3))
    pixels = (np.clip(img, 0, 1) * 255.0 + 0.5).astype(np.uint8)   # painted in sRGB, as the atlases are
    out_dir.mkdir(parents=True, exist_ok=True)
    return A.write_jpeg(out_dir / "celestial.jpg", pixels, 90)


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    print(build(Path(args[0] if args else "assets/nordic/props/textures")))
