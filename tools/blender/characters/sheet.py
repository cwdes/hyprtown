"""The Nordic cast's character sheet, rendered in Blender like docs/reference/nordic/round2/10_characters_A_ceramic.jpg:
every body front, side and back on light grey, a height scale, names and heights, and a row of close-ups.

  blender -b --factory-startup --python tools/blender/characters/sheet.py -- --blend DIR --out DIR

Writes <out>/lineup.png and <out>/detail_<n>.png; build.sh tiles them into docs/images/nordic/characters/.
Prints `SHEET <path>` per image.
"""
import argparse
import math
import os
import sys

import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import look  # noqa: E402

argv = sys.argv[sys.argv.index("--") + 1:]
parser = argparse.ArgumentParser()
parser.add_argument("--blend", required=True)
parser.add_argument("--out", required=True)
parser.add_argument("--scale", type=float, default=1.0, help="resolution multiplier")
args = parser.parse_args(argv)
os.makedirs(args.out, exist_ok=True)

GROUPS = [
    ("genesis", "GENESIS", "2.2 m", 0.88),
    ("builder", "BUILDER", "1.8 m", 0.9),
    ("correspondent", "MAILMAN", "1.75 m", 0.92),
    ("townsfolk", "PLAIN FIGURE", "1.7 m", 0.72),
]
GREY = (0.36, 0.36, 0.36)
INK = (0.03, 0.03, 0.03)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def load_meshes(name):
    with bpy.data.libraries.load(os.path.join(args.blend, name + ".blend")) as (src, dst):
        dst.objects = list(src.objects)
    return [ob for ob in dst.objects if ob.type == "MESH"]


def place(meshes, at, yaw):
    root = bpy.data.objects.new("root", None)
    scene.collection.objects.link(root)
    for ob in meshes:
        copy = bpy.data.objects.new(ob.name, ob.data)
        scene.collection.objects.link(copy)
        copy.parent = root
    root.location = at
    root.rotation_euler = (0, 0, math.radians(yaw))
    return root


def material(name, colour, rough=0.9, emit=None):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*colour, 1)
    bsdf.inputs["Roughness"].default_value = rough
    if emit:
        bsdf.inputs["Emission Color"].default_value = (*colour, 1)
        bsdf.inputs["Emission Strength"].default_value = emit
    return mat


def text(body, at, size, colour=INK, align="CENTER"):
    curve = bpy.data.curves.new("t", "FONT")
    curve.body = body
    curve.size = size
    curve.align_x = align
    curve.space_character = 1.15
    ob = bpy.data.objects.new("t", curve)
    ob.location = at
    ob.rotation_euler = (math.radians(90), 0, 0)
    ob.data.materials.append(material("ink", colour, emit=0.0))
    scene.collection.objects.link(ob)
    return ob


def bar(a, b, thickness, mat):
    me = bpy.data.meshes.new("bar")
    d = Vector(b) - Vector(a)
    n = Vector((0, -1, 0))
    side = d.cross(n).normalized() * thickness * 0.5
    a, b = Vector(a), Vector(b)
    me.from_pydata([a - side, b - side, b + side, a + side], [], [(0, 1, 2, 3)])
    ob = bpy.data.objects.new("bar", me)
    ob.data.materials.append(mat)
    scene.collection.objects.link(ob)
    return ob


def lights(centre, width):
    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.5, 0.5, 0.5, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.55
    scene.world = world
    for loc, energy, size, colour in (((-4, -6, 5), 420 * width / 6, 6, (1.0, 0.97, 0.92)),
                                      ((5, -4, 3), 120 * width / 6, 5, (0.92, 0.95, 1.0)),
                                      ((0, 5, 4), 220 * width / 6, 5, (1.0, 0.96, 0.9))):
        ld = bpy.data.lights.new("l", "AREA")
        ld.energy = energy
        ld.size = size
        ld.color = colour
        lo = bpy.data.objects.new("l", ld)
        lo.location = (centre + loc[0], loc[1], loc[2])
        lo.rotation_euler = (Vector((centre, 0, 1.0)) - Vector(lo.location)).to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(lo)


def backdrop():
    paper = material("paper", (0.42, 0.42, 0.42), 0.95)
    me = bpy.data.meshes.new("floor")
    # A floor that curves up into the wall: no horizon line.
    verts, faces = [], []
    steps = 16
    for k in range(steps + 1):
        a = (math.pi / 2) * k / steps
        y = 3.0 + 1.2 * math.sin(a) if k else -8.0
        z = 1.2 - 1.2 * math.cos(a) if k else 0.0
        verts += [(-40, y, z), (40, y, z)]
    verts += [(-40, 4.2, 12), (40, 4.2, 12)]
    for k in range(steps + 1):
        faces.append((2 * k, 2 * k + 1, 2 * k + 3, 2 * k + 2))
    me.from_pydata(verts, [], faces)
    ob = bpy.data.objects.new("paper", me)
    ob.data.materials.append(paper)
    scene.collection.objects.link(ob)


def render(path, w, h):
    scene.render.resolution_x = int(w * args.scale)
    scene.render.resolution_y = int(h * args.scale)
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    print("SHEET", path)


scene.render.engine = "BLENDER_EEVEE"
scene.view_settings.view_transform = "AgX"
scene.view_settings.look = "AgX - Medium High Contrast" if "AgX - Medium High Contrast" in [
    i.identifier for i in scene.view_settings.bl_rna.properties["look"].enum_items] else "None"
try:
    scene.eevee.use_shadows = True
    scene.eevee.use_raytracing = True
except AttributeError:
    pass
backdrop()

# ---- the lineup ----------------------------------------------------------------------------------
x = 0.9
line = material("rule", (0.16, 0.16, 0.16), 0.9)
centres = []
for name, label, height, spacing in GROUPS:
    meshes = load_meshes(name)
    start = x
    for k, yaw in enumerate((0, 90, 180)):
        place(meshes, (x + spacing * 0.5, 0, 0), yaw)
        x += spacing
    centres.append((start + (x - start) / 2, label, height))
    x += 0.45
width = x - 0.45 + 0.2
for centre, label, height in centres:
    text(label, (centre, -0.5, 2.62), 0.13)
    text(height, (centre, -0.5, 2.44), 0.11)
# The height scale: ticks every half metre at the left, and faint rules across behind the figures.
for k in range(6):
    z = 0.5 * k
    bar((0.55, 2.6, z), (width, 2.6, z), 0.004, material("faint", (0.3, 0.3, 0.3), 0.9))
    bar((0.42, -0.4, z), (0.6, -0.4, z), 0.008, line)
    text("%.1f m" % z if k else "0 m", (0.36, -0.4, z - 0.03), 0.075, align="RIGHT")
bar((0.6, -0.4, 0.0), (0.6, -0.4, 2.5), 0.008, line)
look.game_shading(scene.objects)
lights(width / 2, width)
cam_data = bpy.data.cameras.new("cam")
cam_data.type = "ORTHO"
aspect = 3600 / 1000
cam_data.ortho_scale = max(width + 0.2, 2.95 * aspect)
cam = bpy.data.objects.new("cam", cam_data)
scene.collection.objects.link(cam)
cam.location = (width / 2 - 0.05, -12, 1.36)
cam.rotation_euler = (math.radians(90), 0, 0)
scene.camera = cam
render(os.path.join(args.out, "lineup.png"), 3600, 1000)

# ---- the close-ups: a perspective camera on each detail ------------------------------------------
cam_data.type = "PERSP"
cam_data.lens = 85
DETAILS = [
    # (group index, figure (0 front, 1 side, 2 back), look-at height, distance, yaw of the camera, sideways offset)
    (0, 0, 2.02, 1.2, -25, 0.0),
    (0, 1, 1.3, 1.9, 0, 0.0),
    (1, 2, 1.15, 2.0, 15, 0.0),
    (1, 0, 1.05, 1.15, -40, -0.3),
    (2, 0, 1.58, 1.2, -20, 0.0),
    (2, 0, 0.98, 1.3, -35, -0.12),
    (3, 2, 1.18, 1.3, -20, 0.0),
]
for n, (group, figure, height, distance, yaw, dx) in enumerate(DETAILS):
    name, label, h, spacing = GROUPS[group]
    gx = 0.9
    for g in range(group):
        gx += GROUPS[g][3] * 3 + 0.45
    target = Vector((gx + spacing * (figure + 0.5) + dx, 0, height))
    a = math.radians(yaw)
    cam.location = target + Vector((math.sin(a) * distance, -math.cos(a) * distance, 0.05))
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    render(os.path.join(args.out, "detail_%d.png" % n), 700, 700)
