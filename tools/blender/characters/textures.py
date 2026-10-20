"""Small tileable textures, made from numbers (no downloaded textures), packed into the .glb with the materials:
normal maps (a plain weave for the wool and the canvas, soft creases for the oilskin and the leather) and colour
maps (the glaze's speckles, fine scratches and faint mottling; the cloth's yarn, each thread a little different),
which carry the material's base colour."""
import numpy as np

SIZE = 256


def _normal_image(bpy, name, height, strength):
    """A normal map (tangent space, OpenGL convention as glTF wants) from a tileable height field."""
    dx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 0.5
    dy = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 0.5
    nx, ny, nz = -dx * strength, -dy * strength, np.ones_like(height)
    length = np.sqrt(nx * nx + ny * ny + nz * nz)
    rgba = np.stack([nx / length * 0.5 + 0.5, ny / length * 0.5 + 0.5, nz / length * 0.5 + 0.5, np.ones_like(height)], axis=-1)
    image = bpy.data.images.new(name, SIZE, SIZE, alpha=False, float_buffer=False)
    image.colorspace_settings.name = "Non-Color"
    image.pixels.foreach_set(rgba.astype(np.float32).ravel())
    image.file_format = "PNG"
    image.pack()
    return image


def _grid():
    u = np.arange(SIZE) / SIZE
    return np.meshgrid(u, u)


def _noise(seed, octaves, base):
    """Tileable value noise from summed random sinusoids."""
    rng = np.random.default_rng(seed)
    U, V = _grid()
    out = np.zeros((SIZE, SIZE))
    for k in range(octaves):
        f = base * (2 ** k)
        for _ in range(4):
            a, b = rng.integers(-f, f + 1, size=2)
            if a == 0 and b == 0:
                continue
            out += np.sin(2 * np.pi * (a * U + b * V) + rng.uniform(0, 2 * np.pi)) / (2 ** k)
    return out / max(1e-6, np.abs(out).max())


def weave(bpy, name="Weave", threads=16, seed=1):
    """A plain weave: threads over and under each other, with a little irregularity in the yarn."""
    U, V = _grid()
    warp = 0.5 + 0.5 * np.cos(2 * np.pi * threads * U)
    weft = 0.5 + 0.5 * np.cos(2 * np.pi * threads * V)
    over = np.sign(np.sin(np.pi * threads * U) * np.sin(np.pi * threads * V))
    # Where the warp is on top it is the high thread, and the weft dips under it; and the other way round.
    along_u = np.sin(np.pi * threads * V) ** 2
    along_v = np.sin(np.pi * threads * U) ** 2
    height = np.where(over > 0, along_u, along_v) * 0.8 + 0.2 * np.maximum(warp, weft)
    height += 0.25 * _noise(seed, 3, 2)
    return _normal_image(bpy, name, height, 4.0)


def rib(bpy, name="Rib", ribs=12, seed=3):
    """A knit: vertical ribs of stitches, each column of loops a little uneven."""
    U, V = _grid()
    column = 0.5 + 0.5 * np.cos(2 * np.pi * ribs * U)
    loops = 0.5 + 0.5 * np.cos(2 * np.pi * ribs * 2 * V + np.pi * np.sign(np.sin(2 * np.pi * ribs * U)))
    height = 0.7 * column ** 0.6 + 0.3 * loops * column + 0.15 * _noise(seed, 3, 2)
    return _normal_image(bpy, name, height, 3.0)


def creases(bpy, name="Creases", seed=2):
    """Soft creases and a fine grain: waxed cotton, oiled leather."""
    height = 0.7 * _noise(seed, 3, 1) + 0.3 * _noise(seed + 7, 2, 8)
    return _normal_image(bpy, name, height, 3.0)


def _srgb(linear):
    linear = np.clip(linear, 0.0, 1.0)
    return np.where(linear <= 0.0031308, linear * 12.92, 1.055 * np.power(linear, 1.0 / 2.4) - 0.055)


def _colour_image(bpy, name, base, factor):
    """A colour map: the base colour (linear) times a tileable factor field, stored as sRGB."""
    rgb = [_srgb(np.asarray(factor) * c) for c in base]
    rgba = np.stack(rgb + [np.ones_like(factor)], axis=-1)
    image = bpy.data.images.new(name, SIZE, SIZE, alpha=False, float_buffer=False)
    image.colorspace_settings.name = "sRGB"
    image.pixels.foreach_set(rgba.astype(np.float32).ravel())
    image.file_format = "PNG"
    image.pack()
    return image


def _spots(rng, count, radius):
    """Soft round spots at random places, wrapping round the tile (0..1)."""
    U, V = _grid()
    out = np.zeros((SIZE, SIZE))
    for _ in range(count):
        cx, cy, r = rng.uniform(0, 1), rng.uniform(0, 1), radius * rng.uniform(0.5, 1.5)
        dx = np.minimum(np.abs(U - cx), 1 - np.abs(U - cx))
        dy = np.minimum(np.abs(V - cy), 1 - np.abs(V - cy))
        out = np.maximum(out, np.exp(-(dx * dx + dy * dy) / (r * r)))
    return out


def _scratches(rng, count):
    """Fine straight scratches, wrapping round the tile, each fading along its length."""
    U, V = _grid()
    out = np.zeros((SIZE, SIZE))
    for _ in range(count):
        cx, cy = rng.uniform(0, 1), rng.uniform(0, 1)
        a = rng.uniform(0, np.pi)
        length = rng.uniform(0.05, 0.22)
        dx = (U - cx + 0.5) % 1.0 - 0.5
        dy = (V - cy + 0.5) % 1.0 - 0.5
        along = dx * np.cos(a) + dy * np.sin(a)
        across = -dx * np.sin(a) + dy * np.cos(a)
        line = np.exp(-(across / 0.0016) ** 2) * np.clip(1 - np.abs(along) / length, 0, 1)
        out = np.maximum(out, line * rng.uniform(0.5, 1.0))
    return out


def glaze_colour(bpy, base, name="Glaze", seed=5):
    """The ceramic's colour: faint mottling in the glaze, small dark speckles and a few fine scratches."""
    rng = np.random.default_rng(seed)
    factor = 1.0 + 0.025 * _noise(seed, 3, 2) + 0.012 * _noise(seed + 1, 2, 12)
    factor -= 0.22 * _spots(rng, 26, 0.0035)
    factor -= 0.07 * _scratches(rng, 14)
    return _colour_image(bpy, name, base, factor)


def yarn_colour(bpy, name, base, threads=16, seed=7, amount=0.1):
    """Cloth's colour: each thread of the weave a slightly different shade, and a faint heathered fleck."""
    rng = np.random.default_rng(seed)
    U, V = _grid()
    warp = rng.normal(0, 1, threads)[(U * threads).astype(int) % threads]
    weft = rng.normal(0, 1, threads)[(V * threads).astype(int) % threads]
    over = np.sign(np.sin(np.pi * threads * U) * np.sin(np.pi * threads * V))
    factor = 1.0 + amount * np.where(over > 0, warp, weft) * 0.5 + amount * 0.6 * _noise(seed, 2, 6)
    return _colour_image(bpy, name, base, factor)


def apply_colour(bpy, material, image):
    """Wire a colour map into a Principled material's base colour (the map carries the colour)."""
    nodes = material.node_tree.nodes
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = image
    material.node_tree.links.new(tex.outputs["Color"], nodes["Principled BSDF"].inputs["Base Color"])


def apply(bpy, material, image, strength=1.0):
    """Wire a normal map into a Principled material (UVs are in metres; the mesh's UVs carry the tiling)."""
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    bsdf = nodes["Principled BSDF"]
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = image
    nmap = nodes.new("ShaderNodeNormalMap")
    nmap.inputs["Strength"].default_value = strength
    links.new(tex.outputs["Color"], nmap.inputs["Color"])
    links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
