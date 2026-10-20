"""A small numpy painter for the foliage atlases: anti-aliased tapered strokes (needles, twigs, blades) and soft dots
(flowers, berries), composited front to back as painted, with a normal map painted alongside (each stroke a little
cylinder, its normal tilting across it). Deterministic: the same calls give the same pixels.

A Canvas is one atlas cell. Coordinates are pixels with y DOWN (row 0 at the top), as the image is stored; the
cell's base (where a spray attaches to its branch) is at the bottom centre.
"""
from __future__ import annotations

import math
import struct
import zlib

import numpy as np


def srgb(r: int, g: int, b: int) -> np.ndarray:
    """An sRGB colour as 0..1 floats (the atlases are stored and painted in sRGB)."""
    return np.array([r, g, b], dtype=np.float32) / 255.0


class Canvas:
    def __init__(self, width: int, height: int):
        self.w = width
        self.h = height
        self.color = np.zeros((height, width, 3), np.float32)   # premultiplied
        self.alpha = np.zeros((height, width), np.float32)
        self.normal = np.zeros((height, width, 3), np.float32)  # premultiplied, tangent space, y up

    # ---- primitives ---------------------------------------------------------------------------------------------

    def _over(self, y0, y1, x0, x1, cov, rgb, nrm):
        """Composites coverage `cov` (h, w) with colour rgb (h, w, 3) and normal nrm (h, w, 3) over the canvas."""
        a = self.alpha[y0:y1, x0:x1]
        keep = 1.0 - cov
        self.color[y0:y1, x0:x1] = rgb * cov[..., None] + self.color[y0:y1, x0:x1] * keep[..., None]
        self.normal[y0:y1, x0:x1] = nrm * cov[..., None] + self.normal[y0:y1, x0:x1] * keep[..., None]
        self.alpha[y0:y1, x0:x1] = cov + a * keep

    def stroke(self, p0, p1, r0: float, r1: float, c0, c1, shade: float = 0.35, bend=(0.0, 0.0), opacity: float = 1.0,
               tilt: float = 0.0):
        """A tapered capsule from p0 (radius r0, colour c0) to p1 (r1, c1), lit as a cylinder (`shade` darkens its
        sides), optionally bent: `bend` moves its middle sideways (pixels), drawn as two straight halves. `tilt` leans
        its normal along its length (toward p1 is +), for needles that point toward or away from the viewer."""
        p0 = np.asarray(p0, np.float32)
        p1 = np.asarray(p1, np.float32)
        if bend[0] or bend[1]:
            mid = (p0 + p1) * 0.5 + np.asarray(bend, np.float32)
            rm = (r0 + r1) * 0.5
            cm = (np.asarray(c0) + np.asarray(c1)) * 0.5
            self.stroke(p0, mid, r0, rm, c0, cm, shade, opacity=opacity, tilt=tilt)
            self.stroke(mid, p1, rm, r1, cm, c1, shade, opacity=opacity, tilt=tilt)
            return
        reach = max(r0, r1) + 1.5
        x0 = int(max(math.floor(min(p0[0], p1[0]) - reach), 0))
        x1 = int(min(math.ceil(max(p0[0], p1[0]) + reach) + 1, self.w))
        y0 = int(max(math.floor(min(p0[1], p1[1]) - reach), 0))
        y1 = int(min(math.ceil(max(p0[1], p1[1]) + reach) + 1, self.h))
        if x1 <= x0 or y1 <= y0:
            return
        ys, xs = np.mgrid[y0:y1, x0:x1].astype(np.float32)
        xs += 0.5
        ys += 0.5
        d = p1 - p0
        length2 = float(d @ d)
        if length2 < 1e-6:
            t = np.zeros_like(xs)
        else:
            t = np.clip(((xs - p0[0]) * d[0] + (ys - p0[1]) * d[1]) / length2, 0.0, 1.0)
        cx = p0[0] + d[0] * t
        cy = p0[1] + d[1] * t
        dx = xs - cx
        dy = ys - cy
        dist = np.sqrt(dx * dx + dy * dy)
        radius = r0 + (r1 - r0) * t
        # Thin strokes keep their weight as fainter coverage rather than vanishing.
        width_scale = np.clip(radius * 2.0, 0.0, 1.0)
        cov = np.clip(np.maximum(radius, 0.5) - dist + 0.5, 0.0, 1.0) * width_scale * opacity
        if not cov.any():
            return
        # Across the stroke: -1 .. 1 (signed by the side), for the cylinder's shading and normal.
        length = math.sqrt(max(length2, 1e-6))
        side_x, side_y = -d[1] / length, d[0] / length
        across = np.clip((dx * side_x + dy * side_y) / np.maximum(radius, 0.5), -1.0, 1.0)
        light = 1.0 - shade * (across * across) + 0.12 * shade * across
        c0 = np.asarray(c0, np.float32)
        c1 = np.asarray(c1, np.float32)
        rgb = (c0[None, None, :] * (1.0 - t[..., None]) + c1[None, None, :] * t[..., None]) * light[..., None]
        # The normal (tangent space, +y up the image): tilted across the stroke, and along it by `tilt`.
        nz = np.sqrt(np.clip(1.0 - across * across * 0.7, 0.05, 1.0))
        nx = across * side_x * 0.84
        ny = -across * side_y * 0.84
        if tilt:
            ax, ay = d[0] / length, -d[1] / length
            nx = nx + ax * tilt
            ny = ny + ay * tilt
        nrm = np.stack([nx, ny, nz], axis=-1)
        nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
        self._over(y0, y1, x0, x1, cov, rgb, nrm)

    def dot(self, p, radius: float, color, shade: float = 0.4, opacity: float = 1.0):
        """A soft round blob (a flower, a berry, a bud), lit as a little sphere from above."""
        reach = radius + 1.5
        x0 = int(max(math.floor(p[0] - reach), 0))
        x1 = int(min(math.ceil(p[0] + reach) + 1, self.w))
        y0 = int(max(math.floor(p[1] - reach), 0))
        y1 = int(min(math.ceil(p[1] + reach) + 1, self.h))
        if x1 <= x0 or y1 <= y0:
            return
        ys, xs = np.mgrid[y0:y1, x0:x1].astype(np.float32)
        dx = xs + 0.5 - p[0]
        dy = ys + 0.5 - p[1]
        dist = np.sqrt(dx * dx + dy * dy)
        cov = np.clip(max(radius, 0.5) - dist + 0.5, 0.0, 1.0) * min(radius * 2.0, 1.0) * opacity
        u = np.clip(dx / max(radius, 0.5), -1, 1)
        v = np.clip(dy / max(radius, 0.5), -1, 1)
        nz = np.sqrt(np.clip(1.0 - u * u - v * v, 0.05, 1.0))
        light = (1.0 - shade) + shade * (nz * 0.7 - v * 0.3 + 0.3)
        rgb = np.asarray(color, np.float32)[None, None, :] * light[..., None]
        nrm = np.stack([u * 0.8, -v * 0.8, nz], axis=-1)
        nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
        self._over(y0, y1, x0, x1, cov, rgb, nrm)

    def fill(self, rgb: np.ndarray, nrm: np.ndarray | None = None):
        """An opaque fill (moss): rgb (h, w, 3), normal (h, w, 3) or flat."""
        self.color[:] = rgb
        self.alpha[:] = 1.0
        if nrm is None:
            self.normal[:] = (0.0, 0.0, 1.0)
        else:
            self.normal[:] = nrm

    # ---- finishing ----------------------------------------------------------------------------------------------

    def finished(self, cutoff: float = 0.5, harden: float = 0.0):
        """Straight (not premultiplied) colour, padded out into the empty pixels so mipmaps never fringe dark,
        the alpha (optionally hardened toward the cutoff so thin needles survive the cut), and the normal map."""
        a = self.alpha
        safe = np.maximum(a, 1e-4)[..., None]
        color = np.where(a[..., None] > 1e-3, self.color / safe, 0.0)
        normal = np.where(a[..., None] > 1e-3, self.normal / safe, np.array([0.0, 0.0, 1.0], np.float32))
        normal /= np.maximum(np.linalg.norm(normal, axis=-1, keepdims=True), 1e-4)
        color = pad(color, a > 0.25)
        if harden > 0.0:
            # Lift partially covered pixels a little so a needle one pixel wide still reaches the cutoff.
            a = np.clip(a + harden * a * (1.0 - a) * 2.0, 0.0, 1.0)
        return np.clip(color, 0.0, 1.0), np.clip(a, 0.0, 1.0), normal


def pad(color: np.ndarray, solid: np.ndarray, rounds: int = 48) -> np.ndarray:
    """Spreads the solid pixels' colour into the rest (each round, an empty pixel takes the mean of its solid
    neighbours), then fills whatever is left with the mean colour."""
    color = color.copy()
    known = solid.copy()
    if not known.any():
        return color
    mean = color[known].mean(axis=0)
    for _ in range(rounds):
        if known.all():
            break
        total = np.zeros_like(color)
        count = np.zeros(known.shape, np.float32)
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1)):
            shifted_known = np.roll(np.roll(known, dy, 0), dx, 1)
            shifted = np.roll(np.roll(color, dy, 0), dx, 1)
            total += shifted * shifted_known[..., None]
            count += shifted_known
        grow = (~known) & (count > 0)
        color[grow] = total[grow] / count[grow][..., None]
        known = known | grow
    color[~known] = mean
    return color


class Atlas:
    """Cells laid out in a grid; each painted on its own Canvas and pasted in."""

    def __init__(self, width: int, height: int, columns: int, rows: int):
        self.w, self.h = width, height
        self.columns, self.rows = columns, rows
        self.cw, self.ch = width // columns, height // rows
        self.color = np.zeros((height, width, 3), np.float32)
        self.alpha = np.zeros((height, width), np.float32)
        self.normal = np.zeros((height, width, 3), np.float32)
        self.normal[..., 2] = 1.0

    def canvas(self) -> Canvas:
        return Canvas(self.cw, self.ch)

    def paste(self, index: int, canvas: Canvas, harden: float = 0.0):
        column, row = index % self.columns, index // self.columns
        color, alpha, normal = canvas.finished(harden=harden)
        # A clear margin round every cell, so no cell bleeds into its neighbour as the mipmaps shrink, and nothing
        # stops on a hard straight edge where a stroke ran off the cell.
        if alpha.min() < 0.99:
            ys = np.arange(self.ch, dtype=np.float32)[:, None] + 0.5
            xs = np.arange(self.cw, dtype=np.float32)[None, :] + 0.5
            edge = np.minimum(np.minimum(xs, self.cw - xs), np.minimum(ys, self.ch - ys))
            alpha = alpha * np.clip((edge - 4.0) / 10.0, 0.0, 1.0)
        y0, x0 = row * self.ch, column * self.cw
        self.color[y0:y0 + self.ch, x0:x0 + self.cw] = color
        self.alpha[y0:y0 + self.ch, x0:x0 + self.cw] = alpha
        self.normal[y0:y0 + self.ch, x0:x0 + self.cw] = normal

    def uv_rect(self, index: int) -> tuple[float, float, float, float]:
        """The cell's (u0, v0, u1, v1) in Blender's UV space (v up from the bottom of the image)."""
        column, row = index % self.columns, index // self.columns
        u0 = column / self.columns
        u1 = (column + 1) / self.columns
        v1 = 1.0 - row / self.rows
        v0 = 1.0 - (row + 1) / self.rows
        return (u0, v0, u1, v1)

    def save(self, albedo_path, normal_path=None):
        rgba = np.concatenate([self.color, self.alpha[..., None]], axis=-1)
        write_png(albedo_path, (rgba * 255.0 + 0.5).astype(np.uint8))
        if normal_path is not None:
            n = self.normal * 0.5 + 0.5
            write_png(normal_path, (np.clip(n, 0, 1) * 255.0 + 0.5).astype(np.uint8))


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


def rotate(v, angle: float):
    c, s = math.cos(angle), math.sin(angle)
    return (v[0] * c - v[1] * s, v[0] * s + v[1] * c)
