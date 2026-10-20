"""Builds the Nordic cast in Blender and exports each body as glTF 2.0 (.glb) for Godot.

  blender -b --factory-startup --python tools/blender/characters/build.py -- \
      --rig tools/blender/characters/rig.json --out assets/nordic/characters [--only genesis,builder] [--blend DIR]

Usually run through tools/blender/characters/build.sh, which also writes rig.json and renders the sheet.
Prints one `BUILT <name> <triangles> <height>` line per body and writes <out>/stats.json.
"""
import argparse
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bpy  # noqa: E402

import body as body_mod  # noqa: E402
import cast  # noqa: E402
import clothes  # noqa: E402
import correct  # noqa: E402
import materials  # noqa: E402
import textures  # noqa: E402
from rig import Rig  # noqa: E402
from shapes import Mesh  # noqa: E402


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def solve_rig(rig_path, name):
    """The skeleton with the spine stretched so the crown of the head is at the character's height."""
    spec = cast.CAST[name]
    build = cast.build(name)

    def crown(spine):
        rig = Rig(rig_path, cast.proportions(name, spine))
        o, along, front, side = rig.axes("head")
        top = o + along * (build.head_height - build.head_drop) + front * build.head_forward
        return rig, top.z

    target = spec.get("crown", spec["height"])
    a, b = 0.9, 1.1
    fa, fb = crown(a)[1] - target, crown(b)[1] - target
    for _ in range(12):
        c = b - fb * (b - a) / (fb - fa)
        a, fa = b, fb
        b, fb = c, crown(c)[1] - target
        if abs(fb) < 1e-5:
            break
    return crown(b)[0], b


# How many texture tiles a metre of each cloth holds (the meshes' UVs are in metres).
UV_SCALE = {"Wool": 14.0, "Canvas": 18.0, "Oilskin": 3.5, "Leather": 6.0, "Joint": 30.0, "Ceramic": 4.0, "Felt": 12.0,
            "Knit": 9.0, "Linen": 16.0, "LinenDark": 16.0, "Cream": 12.0, "Ochre": 12.0, "Broadcloth": 16.0, "Serge": 16.0,
            "Worsted": 16.0, "Dove": 16.0, "FeltBlack": 12.0, "Fleece": 10.0, "Jersey": 10.0, "Shirt": 20.0, "Suit": 16.0}
# The council's figures' cloths (era_attire.py), each with the weave, and how strongly it shows.
ERA_WEAVES = {"Linen": 0.9, "LinenDark": 0.8, "Cream": 0.8, "Ochre": 0.8, "Broadcloth": 0.5, "Serge": 0.7, "Worsted": 0.6,
              "Dove": 0.7, "FeltBlack": 0.4, "Fleece": 0.6, "Jersey": 0.7, "Shirt": 0.5, "Suit": 0.6}


def dress_materials(mats):
    """The textures: a weave for wool and canvas (each thread its own shade), creases for oilskin and leather, and
    on the ceramic a satin glaze's speckles, fine scratches and faint mottling (colour only: a bump in the glaze
    read as scales at a distance)."""
    weave = textures.weave(bpy, "Weave", 16, 1)
    creases = textures.creases(bpy, "Creases", 2)
    textures.apply(bpy, mats["Wool"], weave, 0.7)
    textures.apply(bpy, mats["Canvas"], weave, 1.0)
    textures.apply(bpy, mats["Oilskin"], creases, 0.35)
    textures.apply(bpy, mats["Leather"], creases, 0.7)
    textures.apply(bpy, mats["Felt"], weave, 0.45)
    textures.apply(bpy, mats["Knit"], textures.rib(bpy), 0.9)
    for name, strength in ERA_WEAVES.items():
        if name in mats:
            textures.apply(bpy, mats[name], weave, strength)
    spec = materials.SPECS
    textures.apply_colour(bpy, mats["Ceramic"], textures.glaze_colour(bpy, spec["Ceramic"][0]))
    textures.apply_colour(bpy, mats["Canvas"], textures.yarn_colour(bpy, "Duck", spec["Canvas"][0], amount=0.14))
    textures.apply_colour(bpy, mats["Wool"], textures.yarn_colour(bpy, "Heather", spec["Wool"][0], seed=9,
                                                                  amount=0.12))
    textures.apply_colour(bpy, mats["Felt"], textures.yarn_colour(bpy, "Slate", spec["Felt"][0], seed=11, amount=0.1))
    textures.apply_colour(bpy, mats["Knit"], textures.yarn_colour(bpy, "Marl", spec["Knit"][0], threads=8, seed=13,
                                                                  amount=0.16))


def bake_occlusion(ob, distance=0.18, floor=0.42, tint=None):
    """Ambient occlusion baked into the vertex colours (COLOR_0): crevices under a shell's edge, inside a hood,
    between the fingers. Lightened so it shades, never blackens; the seam ignores it in the game. `tint` (one
    number per vertex) is multiplied in: the panel lines and the wear."""
    scene = bpy.context.scene
    engine = scene.render.engine
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 48
    scene.cycles.device = "CPU"
    if scene.world is None:
        scene.world = bpy.data.worlds.new("World")
    scene.world.light_settings.distance = distance
    me = ob.data
    attr = me.color_attributes.new("Occlusion", "BYTE_COLOR", "POINT")
    me.color_attributes.active_color = attr
    me.color_attributes.render_color_index = me.color_attributes.active_color_index
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.bake(type="AO", target="VERTEX_COLORS")
    values = [0.0] * (len(attr.data) * 4)
    attr.data.foreach_get("color", values)
    if tint is not None and len(tint) * 4 != len(values):
        raise RuntimeError("tint has %d values for %d vertices" % (len(tint), len(values) // 4))
    for k in range(0, len(values), 4):
        a = floor + (1.0 - floor) * values[k]
        if tint is not None:
            a *= tint[k // 4]
        values[k:k + 3] = (a, a, a)
        values[k + 3] = 1.0
    attr.data.foreach_set("color", values)
    scene.render.engine = engine


def export(path, objects, extras):
    bpy.ops.object.select_all(action="DESELECT")
    for ob in objects:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    scene = bpy.context.scene
    for key, value in extras.items():
        scene[key] = value
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", use_selection=True, export_animations=False, export_skins=True,
        export_yup=True, export_apply=False, export_extras=True, export_tangents=True, export_texcoords=True,
        export_normals=True, export_morph=True, export_morph_normal=True, export_materials="EXPORT", export_cameras=False, export_lights=False,
        export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_image_format="AUTO")


def build_character(name, rig_path, out_dir, blend_dir=None):
    reset()
    rig, spine = solve_rig(rig_path, name)
    spec = cast.CAST[name]
    colour, strength = materials.SEAMS[name]
    mats = materials.build(bpy, colour, strength)
    dress_materials(mats)
    # The garment's trim in the agent's colour (DECISIONS 262): cut from the garment's own cloth, maps and tiling and
    # all, so undyed it is that cloth; the game dyes it (scripts/characters/nordic.gd, ACCENT).
    uv_scale = UV_SCALE
    if spec.get("trim"):
        mats["Accent"] = materials.accent(mats[spec["trim"]])
        uv_scale = dict(UV_SCALE, Accent=UV_SCALE.get(spec["trim"], 1.0))
    arm = rig.build_armature(bpy)
    mesh = Mesh()
    body = body_mod.Body(rig, cast.build(name), mesh)
    body.all()
    body_count = len(mesh.verts)
    for piece in spec["clothes"]:
        clothes.wear(body, piece)
    body.wear()
    # The clothes draped again in the poses that skinning alone gets wrong (correct.py), as blend shapes.
    correctives = correct.shapes(name, rig, cast.build(name), mesh, body_count, spec["clothes"],
                                 spec.get("correctives", []), standing=body)
    ob = mesh.to_object(bpy, "Body", mats, arm, sharp_angle=math.radians(50), uv_scale=uv_scale)
    bake_occlusion(ob, tint=mesh.tint)
    correct.add_shape_keys(ob, correctives)
    top = max(v.co.z for v in ob.data.vertices)
    crown = body.head_top.z
    stats = {"triangles": mesh.triangles(), "height": round(top, 4), "crown": round(crown, 4),
             "motion_scale": round(rig.motion_scale, 5), "spine": round(spine, 5), "seam": list(colour),
             "shapes": sorted(correctives)}
    export(os.path.join(out_dir, name + ".glb"), [arm, ob],
           {"agora_character": name, "agora_height": spec["height"], "agora_motion_scale": rig.motion_scale})
    if blend_dir:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(blend_dir, name + ".blend"))
    print("BUILT %s %d triangles, top %.3f m (crown %.3f m), motion scale %.3f" % (
        name, stats["triangles"], top, crown, rig.motion_scale))
    return stats


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    parser = argparse.ArgumentParser()
    parser.add_argument("--rig", default=os.path.join(HERE, "rig.json"))
    parser.add_argument("--out", required=True)
    parser.add_argument("--only", default="")
    parser.add_argument("--blend", default="")
    args = parser.parse_args(argv)
    os.makedirs(args.out, exist_ok=True)
    if args.blend:
        os.makedirs(args.blend, exist_ok=True)
    names = [n for n in args.only.split(",") if n] or list(cast.CAST)
    stats_path = os.path.join(args.out, "stats.json")
    stats = {}
    if os.path.exists(stats_path):
        with open(stats_path) as f:
            stats = json.load(f)
    for name in names:
        stats[name] = build_character(name, args.rig, args.out, args.blend or None)
    with open(stats_path, "w") as f:
        json.dump(stats, f, indent=2, sort_keys=True)
        f.write("\n")


if __name__ == "__main__":
    main()
