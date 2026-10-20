"""Rasterises EB Garamond (assets/fonts/eb_garamond, SIL OFL 1.1) into tools/blender/props/serif.npz: one anti-aliased
mask per glyph, for the book atlas's spine lettering (books_atlas.py), so a build needs neither the font nor a
rasteriser. Run inside Blender (it turns each glyph into a filled mesh and rasterises the triangles with numpy):

    blender --background --factory-startup --python tools/blender/props/make_serif.py

Every mask is EM pixels to the em, ASCENT above the baseline and DESCENT below, as wide as its advance (plus any
overhang). The regular (400) instance of the variable font; a bolder weight is a dilation in the atlas.
"""
import math
from pathlib import Path

import bpy
import numpy as np

ROOT = Path(__file__).resolve().parents[3]
FONT = ROOT / "assets/fonts/eb_garamond/EBGaramond-Variable.ttf"
OUT = Path(__file__).resolve().parent / "serif.npz"
EM, ASCENT, DESCENT, SS = 160, 0.95, 0.30, 4
CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 .,'-&:;!?()/"
HEIGHT = int((ASCENT + DESCENT) * EM)

font = bpy.data.fonts.load(str(FONT))


def mesh_of(text):
    curve = bpy.data.curves.new("t", "FONT")
    curve.body = text
    curve.font = font
    curve.size = 1.0
    curve.resolution_u = 12
    curve.fill_mode = "BOTH"
    obj = bpy.data.objects.new("t", curve)
    bpy.context.scene.collection.objects.link(obj)
    bpy.context.view_layer.update()
    evaluated = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh = evaluated.to_mesh()
    mesh.calc_loop_triangles()
    verts = np.array([v.co[:2] for v in mesh.vertices])
    tris = np.array([t.vertices[:] for t in mesh.loop_triangles])
    evaluated.to_mesh_clear()
    bpy.data.objects.remove(obj)
    bpy.data.curves.remove(curve)
    return verts, tris


I_RIGHT = mesh_of("I")[0][:, 0].max()


def raster(verts, tris, width_px):
    """Coverage 0..1 of the triangles (even-odd, so counters stay open), y up in font units, baseline at ASCENT."""
    w = width_px
    toggle = np.zeros((HEIGHT * SS, w * SS), np.uint8)
    scale = EM * SS
    for a, b, c in tris:
        p = verts[[a, b, c]] * scale
        px, py = p[:, 0], (ASCENT * scale) - p[:, 1]
        x0, x1 = int(max(0, math.floor(px.min()))), int(min(w * SS, math.ceil(px.max()) + 1))
        y0, y1 = int(max(0, math.floor(py.min()))), int(min(HEIGHT * SS, math.ceil(py.max()) + 1))
        if x1 <= x0 or y1 <= y0:
            continue
        ys, xs = np.mgrid[y0:y1, x0:x1] + 0.5
        d = (py[1] - py[2]) * (px[0] - px[2]) + (px[2] - px[1]) * (py[0] - py[2])
        if abs(d) < 1e-9:
            continue
        l1 = ((py[1] - py[2]) * (xs - px[2]) + (px[2] - px[1]) * (ys - py[2])) / d
        l2 = ((py[2] - py[0]) * (xs - px[2]) + (px[0] - px[2]) * (ys - py[2])) / d
        toggle[y0:y1, x0:x1] ^= ((l1 >= 0) & (l2 >= 0) & (l1 + l2 <= 1)).astype(np.uint8)
    return toggle.astype(float).reshape(HEIGHT, SS, w, SS).mean(axis=(1, 3))


out, advances = {}, []
for ch in CHARS:
    if ch == " ":
        advances.append((mesh_of("I I")[0][:, 0].max() - 2 * I_RIGHT) * EM)
        out["g%d" % ord(ch)] = np.zeros((HEIGHT, 1), np.uint8)
        continue
    verts, tris = mesh_of(ch)
    advance = mesh_of(ch + "I")[0][:, 0].max() - I_RIGHT
    shift = max(0.0, -verts[:, 0].min())
    verts = verts + np.array([shift, 0.0])
    width = int(math.ceil(max(advance + shift, verts[:, 0].max()) * EM)) + 2
    out["g%d" % ord(ch)] = (raster(verts, tris, width) * 255 + 0.5).astype(np.uint8)
    advances.append((advance + shift) * EM)
np.savez_compressed(OUT, chars=np.array(CHARS), advance=np.array(advances), em=np.array(EM),
                    ascent=np.array(ASCENT), descent=np.array(DESCENT), **out)
print("SERIF", OUT, len(CHARS), "glyphs", OUT.stat().st_size, "bytes")
