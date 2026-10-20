"""Quick look-development renders of built .blend files: front, side and back of each, side by side.

  blender -b --factory-startup --python tools/blender/characters/preview.py -- --blend DIR --names a,b --out x.png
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
parser.add_argument("--names", required=True)
parser.add_argument("--out", required=True)
parser.add_argument("--views", default="0,90,180")
parser.add_argument("--size", default="1800x1000")
parser.add_argument("--focus", default="")  # "z0,z1" crop height range in metres
parser.add_argument("--engine", default="BLENDER_EEVEE")
args = parser.parse_args(argv)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
names = args.names.split(",")
views = [float(v) for v in args.views.split(",")]
spacing = 0.9
x = 0.0
placed = []
for name in names:
    path = os.path.join(args.blend, name + ".blend")
    with bpy.data.libraries.load(path) as (src, dst):
        dst.objects = [n for n in src.objects]
    meshes = [ob for ob in dst.objects if ob.type == "MESH"]
    for k, yaw in enumerate(views):
        root = bpy.data.objects.new("root_%s_%d" % (name, k), None)
        scene.collection.objects.link(root)
        # The stance is the rest pose: the meshes alone show it, no armature needed.
        for ob in meshes:
            copy = bpy.data.objects.new(ob.name + "_%d" % k, ob.data)
            scene.collection.objects.link(copy)
            copy.parent = root
        root.location = (x, 0, 0)
        root.rotation_euler = (0, 0, math.radians(yaw))
        x += spacing
        placed.append(root)
    x += 0.3

look.game_shading(scene.objects)
width = x - 0.3 - spacing
world = bpy.data.worlds.new("w")
world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = (0.42, 0.42, 0.42, 1)
world.node_tree.nodes["Background"].inputs[1].default_value = 0.6
scene.world = world
cam_data = bpy.data.cameras.new("cam")
cam_data.type = "ORTHO"
z0, z1 = (0.0, 2.35)
if args.focus:
    z0, z1 = [float(v) for v in args.focus.split(",")]
w_px, h_px = [int(v) for v in args.size.split("x")]
cam_data.ortho_scale = max(width + 0.9, (z1 - z0) * w_px / h_px)
cam = bpy.data.objects.new("cam", cam_data)
scene.collection.objects.link(cam)
cam.location = (width / 2, -10, (z0 + z1) / 2)
cam.rotation_euler = (math.radians(90), 0, 0)
scene.camera = cam
for loc, energy, size in (((-3, -4, 4), 900, 4), ((4, -3, 2.5), 300, 4), ((0, 4, 3), 500, 3)):
    ld = bpy.data.lights.new("l", "AREA")
    ld.energy = energy
    ld.size = size
    lo = bpy.data.objects.new("l", ld)
    lo.location = (width / 2 + loc[0], loc[1], loc[2])
    lo.rotation_euler = (Vector((width / 2, 0, 1.1)) - Vector(lo.location)).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(lo)
floor = bpy.data.meshes.new("floor")
floor.from_pydata([(-20, -20, 0), (20, -20, 0), (20, 20, 0), (-20, 20, 0)], [], [(0, 1, 2, 3)])
fo = bpy.data.objects.new("floor", floor)
scene.collection.objects.link(fo)
scene.render.engine = args.engine
scene.render.resolution_x = w_px
scene.render.resolution_y = h_px
scene.render.filepath = args.out
scene.view_settings.view_transform = "AgX"
bpy.ops.render.render(write_still=True)
