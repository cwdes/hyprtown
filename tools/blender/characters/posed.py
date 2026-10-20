"""The built bodies in the clips' poses (rig.json `poses`, sampled from the game by dump_rig.gd): a row of figures,
one per pose, to check that cloth clears the limbs as they move (a hand through a cape, a sleeve through a coat).

  blender -b --factory-startup --python tools/blender/characters/posed.py -- --blend DIR --name genesis \
      [--poses all|walk|talk|"Walk@0.33,Idle_Talking@1.2"] [--yaw 0] [--out posed.png] [--size 2400x900]

A pose is the clip's local rotations on this body's own bones; the root's and the hips' positions are the clip's,
scaled by the legs (as Skeleton3D.motion_scale does in the game).
"""
import argparse
import json
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

from rig import GODOT_TO_BLENDER, _matrix  # noqa: E402
import look  # noqa: E402

argv = sys.argv[sys.argv.index("--") + 1:]
parser = argparse.ArgumentParser()
parser.add_argument("--blend", required=True)
parser.add_argument("--name", required=True)
parser.add_argument("--rig", default=os.path.join(HERE, "rig.json"))
parser.add_argument("--poses", default="walk")
parser.add_argument("--yaw", default="0")
parser.add_argument("--out", required=True)
parser.add_argument("--size", default="2400x900")
parser.add_argument("--spacing", type=float, default=0.95)
parser.add_argument("--focus", default="", help="z0,z1: the heights to frame (metres)")
args = parser.parse_args(argv)

with open(args.rig) as f:
    RIG = json.load(f)
NAMES = [b["name"] for b in RIG["bones"]]
PARENT = [b["parent"] for b in RIG["bones"]]


def chosen_poses():
    poses = RIG["poses"]
    if args.poses == "all":
        return poses
    if args.poses in ("walk", "talk", "work", "kneel", "jog"):
        clip = {"walk": "Walk", "talk": "Idle_Talking", "work": "Interact", "kneel": "Fixing_Kneeling",
                "jog": "Jog_Fwd"}[args.poses]
        return [p for p in poses if p["clip"] == clip]
    out = []
    for item in args.poses.split(","):
        clip, at = item.split("@")
        out += [p for p in poses if p["clip"] == clip and abs(p["at"] - float(at)) < 1e-3]
    return out


def locals_of(globals_):
    result = []
    for i, g in enumerate(globals_):
        result.append(g if PARENT[i] < 0 else globals_[PARENT[i]].inverted() @ g)
    return result


def motion_scale(arm):
    """How much longer this body's legs are than the mannequin's: its hips' rest against the stance clip's."""
    to_godot = GODOT_TO_BLENDER.inverted()
    hips = arm.data.bones["DEF-hips"]
    local = (to_godot @ hips.parent.matrix_local).inverted() @ (to_godot @ hips.matrix_local)
    return local.translation.length / Vector(RIG["hips_stance"]).length


def apply_pose(arm, pose, legs):
    """Set the armature's pose bones from a clip frame (mannequin globals, Godot coordinates)."""
    clip_local = locals_of([_matrix(m) for m in pose["bones"]])
    # The body's own rest, in Godot coordinates, from the armature (Blender) back through the axis change.
    to_godot = GODOT_TO_BLENDER.inverted()
    rest_global = [to_godot @ arm.data.bones[n].matrix_local for n in NAMES]
    rest_local = locals_of(rest_global)
    for i, name in enumerate(NAMES):
        local = clip_local[i].to_3x3().normalized().to_4x4()
        if name in ("root", "DEF-hips"):
            local.translation = clip_local[i].translation * legs
        else:
            local.translation = rest_local[i].translation
        arm.pose.bones[name].matrix_basis = rest_local[i].inverted() @ local


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    poses = chosen_poses()
    yaws = [float(y) for y in args.yaw.split(",")]
    x = 0.0
    for pose in poses:
        for yaw in yaws:
            with bpy.data.libraries.load(os.path.join(args.blend, args.name + ".blend")) as (src, dst):
                dst.objects = list(src.objects)
            arm = next(ob for ob in dst.objects if ob.type == "ARMATURE")
            legs = motion_scale(arm)
            for ob in dst.objects:
                scene.collection.objects.link(ob)
            apply_pose(arm, pose, legs)
            arm.location = (x, 0, 0)
            arm.rotation_euler = (0, 0, math.radians(yaw))
            x += args.spacing
    look.game_shading(scene.objects)
    width = x - args.spacing
    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.42, 0.42, 0.42, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.6
    scene.world = world
    w_px, h_px = [int(v) for v in args.size.split("x")]
    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    z0, z1 = (0.0, 2.3) if not args.focus else [float(v) for v in args.focus.split(",")]
    cam_data.ortho_scale = max(width + 1.0, (z1 - z0) * w_px / h_px) if not args.focus else (z1 - z0) * w_px / h_px
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    cam.location = (width / 2, -10, (z0 + z1) / 2)
    cam.rotation_euler = (math.radians(90), 0, 0)
    scene.camera = cam
    for loc, energy, size in (((-3, -4, 4), 900, 4), ((4, -3, 2.5), 300, 4), ((0, 4, 3), 500, 3)):
        ld = bpy.data.lights.new("l", "AREA")
        ld.energy = energy * max(1.0, width / 4)
        ld.size = size
        lo = bpy.data.objects.new("l", ld)
        lo.location = (width / 2 + loc[0], loc[1], loc[2])
        lo.rotation_euler = (Vector((width / 2, 0, 1.1)) - Vector(lo.location)).to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(lo)
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = w_px
    scene.render.resolution_y = h_px
    scene.render.filepath = args.out
    scene.view_settings.view_transform = "AgX"
    bpy.ops.render.render(write_still=True)
    print("POSED", args.out, len(poses), "poses")


main()
