"""Preview renders of the flora (Cycles, overcast sky), from the exported .glb files, with the photographed bark and
the painted atlases put on as Godot would: the files carry plain materials only.

  blender -b --factory-startup --python tools/blender/flora/preview.py -- --flora assets/nordic/flora \
      --out <work dir> [--views trees,plants,lods,grove] [--samples 48]

Writes <work>/<view>.png; build.sh turns them into docs/images/nordic/flora/*.jpg.
"""
import argparse
import json
import math
import os
import random
import sys
from pathlib import Path

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bpy  # noqa: E402
from mathutils import Vector  # noqa: E402

ROOT = Path(HERE).parents[2]
TEXTURES = ROOT / "assets/external/polyhaven/textures"
SKY = ROOT / "assets/external/polyhaven/hdris/kloofendal_overcast_puresky_2k.hdr"
TREE_ORDER = ["pine_old_a", "pine_old_b", "pine_young", "pine_bent", "snag", "spruce_tall_a", "spruce_tall_b",
              "spruce_mid", "spruce_small", "birch_a", "birch_b"]
PLANT_ORDER = ["heather", "crowberry", "fern", "grass", "moss", "juniper", "stones", "litter", "lichen"]


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def image(path: Path, non_color=False):
    if not path.exists():
        return None
    img = bpy.data.images.load(str(path), check_existing=True)
    if non_color:
        img.colorspace_settings.name = "Non-Color"
    return img


class Materials:
    def __init__(self, flora: Path):
        self.flora = flora
        self.cache = {}

    def _base(self, name):
        material = bpy.data.materials.new(name)
        try:
            material.use_nodes = True
        except Exception:
            pass
        nodes = material.node_tree.nodes
        nodes.clear()
        out = nodes.new("ShaderNodeOutputMaterial")
        return material, nodes, material.node_tree.links, out

    def _vertex(self, nodes, links):
        attr = nodes.new("ShaderNodeVertexColor")
        attr.layer_name = "Color"
        sep = nodes.new("ShaderNodeSeparateColor")
        links.new(attr.outputs["Color"], sep.inputs["Color"])
        return attr, sep

    def foliage(self, atlas: str):
        key = "foliage|" + atlas
        if key in self.cache:
            return self.cache[key]
        material, nodes, links, out = self._base(key)
        tex = nodes.new("ShaderNodeTexImage")
        tex.image = image(self.flora / "textures" / f"{atlas}_albedo.png")
        tex.interpolation = "Linear"
        attr, sep = self._vertex(nodes, links)
        # Albedo x occlusion (r) x a little tint variation (b).
        occ = nodes.new("ShaderNodeMath")
        occ.operation = "MULTIPLY_ADD"
        links.new(sep.outputs["Blue"], occ.inputs[0])
        occ.inputs[1].default_value = 0.25
        occ.inputs[2].default_value = 0.87
        shade = nodes.new("ShaderNodeMath")
        shade.operation = "MULTIPLY"
        links.new(sep.outputs["Red"], shade.inputs[0])
        links.new(occ.outputs[0], shade.inputs[1])
        mix = nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        mix.blend_type = "MULTIPLY"
        mix.inputs["Factor"].default_value = 1.0
        links.new(tex.outputs["Color"], mix.inputs[6])
        links.new(shade.outputs[0], mix.inputs[7])
        bsdf = nodes.new("ShaderNodeBsdfPrincipled")
        links.new(mix.outputs[2], bsdf.inputs["Base Color"])
        bsdf.inputs["Roughness"].default_value = 0.7
        cut = nodes.new("ShaderNodeMath")
        cut.operation = "GREATER_THAN"
        cut.inputs[1].default_value = 0.5
        links.new(tex.outputs["Alpha"], cut.inputs[0])
        translucent = nodes.new("ShaderNodeBsdfTranslucent")
        links.new(mix.outputs[2], translucent.inputs["Color"])
        both = nodes.new("ShaderNodeMixShader")
        both.inputs[0].default_value = 0.22
        links.new(bsdf.outputs[0], both.inputs[1])
        links.new(translucent.outputs[0], both.inputs[2])
        clear = nodes.new("ShaderNodeBsdfTransparent")
        alpha = nodes.new("ShaderNodeMixShader")
        links.new(cut.outputs[0], alpha.inputs[0])
        links.new(clear.outputs[0], alpha.inputs[1])
        links.new(both.outputs[0], alpha.inputs[2])
        links.new(alpha.outputs[0], out.inputs["Surface"])
        self.cache[key] = material
        return material

    def bark(self, dead=False, birch=False):
        key = "bark|dead" if dead else "bark|birch" if birch else "bark"
        if key in self.cache:
            return self.cache[key]
        material, nodes, links, out = self._base(key)
        bsdf = nodes.new("ShaderNodeBsdfPrincipled")
        links.new(bsdf.outputs[0], out.inputs["Surface"])
        diff = image(TEXTURES / "pine_bark/pine_bark_diff_1k.jpg")
        nor = image(TEXTURES / "pine_bark/pine_bark_nor_gl_1k.jpg", True)
        attr, sep = self._vertex(nodes, links)
        uv = nodes.new("ShaderNodeTexCoord")
        mapping = nodes.new("ShaderNodeMapping")
        mapping.inputs["Scale"].default_value = (1.0, 1.0, 1.0)
        links.new(uv.outputs["UV"], mapping.inputs["Vector"])
        if dead:
            grey = (0.62, 0.6, 0.57, 1)
            orange = grey
        elif birch:
            # White over the photograph's pattern, dark (vertex alpha) at the foot and on the thin limbs.
            grey = (2.3, 2.25, 2.1, 1)
            orange = (0.3, 0.28, 0.26, 1)
        else:
            grey = (0.62, 0.56, 0.52, 1)
            orange = (1.25, 0.72, 0.42, 1)
        tint = nodes.new("ShaderNodeMix")
        tint.data_type = "RGBA"
        tint.inputs[6].default_value = grey
        tint.inputs[7].default_value = orange
        links.new(attr.outputs["Alpha"], tint.inputs["Factor"])
        col = nodes.new("ShaderNodeMix")
        col.data_type = "RGBA"
        col.blend_type = "MULTIPLY"
        col.inputs["Factor"].default_value = 1.0
        if diff:
            tex = nodes.new("ShaderNodeTexImage")
            tex.image = diff
            links.new(mapping.outputs[0], tex.inputs["Vector"])
            if dead or birch:
                hsv = nodes.new("ShaderNodeHueSaturation")
                hsv.inputs["Saturation"].default_value = 0.15 if dead else 0.08
                hsv.inputs["Value"].default_value = 1.6 if dead else 1.3
                links.new(tex.outputs["Color"], hsv.inputs["Color"])
                links.new(hsv.outputs[0], col.inputs[6])
            else:
                links.new(tex.outputs["Color"], col.inputs[6])
        else:
            col.inputs[6].default_value = (0.3, 0.25, 0.2, 1)
        links.new(tint.outputs[2], col.inputs[7])
        occ = nodes.new("ShaderNodeMix")
        occ.data_type = "RGBA"
        occ.blend_type = "MULTIPLY"
        occ.inputs["Factor"].default_value = 1.0
        links.new(col.outputs[2], occ.inputs[6])
        links.new(sep.outputs["Red"], occ.inputs[7])
        links.new(occ.outputs[2], bsdf.inputs["Base Color"])
        bsdf.inputs["Roughness"].default_value = 0.85
        if nor:
            ntex = nodes.new("ShaderNodeTexImage")
            ntex.image = nor
            links.new(mapping.outputs[0], ntex.inputs["Vector"])
            nmap = nodes.new("ShaderNodeNormalMap")
            links.new(ntex.outputs["Color"], nmap.inputs["Color"])
            links.new(nmap.outputs[0], bsdf.inputs["Normal"])
        self.cache[key] = material
        return material

    def stone(self):
        if "stone" in self.cache:
            return self.cache["stone"]
        material, nodes, links, out = self._base("stone")
        bsdf = nodes.new("ShaderNodeBsdfPrincipled")
        noise = nodes.new("ShaderNodeTexNoise")
        noise.inputs["Scale"].default_value = 12.0
        ramp = nodes.new("ShaderNodeValToRGB")
        ramp.color_ramp.elements[0].color = (0.1, 0.1, 0.095, 1)
        ramp.color_ramp.elements[1].color = (0.26, 0.26, 0.25, 1)
        links.new(noise.outputs["Fac"], ramp.inputs["Fac"])
        links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
        bsdf.inputs["Roughness"].default_value = 0.8
        links.new(bsdf.outputs[0], out.inputs["Surface"])
        self.cache["stone"] = material
        return material


def load_model(flora: Path, name: str, atlas, materials: Materials, lods=("LOD0",)):
    """Imports a model's file and returns its objects for the asked levels (the rest deleted), materials on."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(flora / f"{name}.glb"))
    new = [o for o in bpy.data.objects if o not in before]
    keep = {}
    for obj in new:
        label = obj.name.split(".")[0]
        if obj.type != "MESH" or label not in lods:
            bpy.data.objects.remove(obj, do_unlink=True)
            continue
        for slot in obj.material_slots:
            base = slot.material.name.split(".")[0] if slot.material else ""
            if base in ("needles", "foliage"):
                slot.material = materials.foliage(atlas or "plants")
            elif base == "bark":
                slot.material = materials.bark(birch=name.startswith("birch"))
            elif base == "deadwood":
                slot.material = materials.bark(dead=True)
            elif base == "stone":
                slot.material = materials.stone()
        keep[label] = obj
    return keep


def world(strength=1.0):
    w = bpy.data.worlds.new("Sky")
    bpy.context.scene.world = w
    try:
        w.use_nodes = True
    except Exception:
        pass
    nodes = w.node_tree.nodes
    links = w.node_tree.links
    nodes.clear()
    out = nodes.new("ShaderNodeOutputWorld")
    bg = nodes.new("ShaderNodeBackground")
    bg.inputs["Strength"].default_value = strength
    if SKY.exists():
        env = nodes.new("ShaderNodeTexEnvironment")
        env.image = bpy.data.images.load(str(SKY))
        links.new(env.outputs["Color"], bg.inputs["Color"])
    else:
        bg.inputs["Color"].default_value = (0.6, 0.65, 0.7, 1)
    links.new(bg.outputs[0], out.inputs["Surface"])


def ground(size=400, color=(0.035, 0.04, 0.03)):
    bpy.ops.mesh.primitive_plane_add(size=size)
    plane = bpy.context.active_object
    material = bpy.data.materials.new("ground")
    try:
        material.use_nodes = True
    except Exception:
        pass
    bsdf = material.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color, 1)
    bsdf.inputs["Roughness"].default_value = 1.0
    plane.data.materials.append(material)
    return plane


def camera(location, target, lens=35.0, ortho=None):
    cam_data = bpy.data.cameras.new("Camera")
    cam_data.lens = lens
    cam_data.clip_end = 2000
    if ortho:
        cam_data.type = "ORTHO"
        cam_data.ortho_scale = ortho
    cam = bpy.data.objects.new("Camera", cam_data)
    bpy.context.scene.collection.objects.link(cam)
    cam.location = location
    direction = Vector(target) - Vector(location)
    cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.camera = cam
    return cam


def render(path: Path, width: int, height: int, samples: int):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.cycles.transparent_max_bounces = 96
    scene.cycles.max_bounces = 6
    scene.render.resolution_x = width
    scene.render.resolution_y = height
    scene.render.film_transparent = False
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.view_settings.exposure = -0.6
    scene.render.image_settings.file_format = "PNG"
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    print(f"PREVIEW {path}")


def lineup(flora, stats, names, gap=1.0):
    materials = Materials(flora)
    x = 0.0
    placed = []
    previous = None
    for name in names:
        objs = load_model(flora, name, stats[name].get("atlas"), materials)
        spread = stats[name]["spread"]
        if previous is not None:
            x += (previous + spread) * 0.42 + gap
        for obj in objs.values():
            obj.location = (x, 0, 0)
        placed.append((name, x))
        previous = spread
    return placed, x


def view_trees(flora, stats, out, samples):
    reset()
    world()
    ground()
    placed, width = lineup(flora, stats, [n for n in TREE_ORDER if n in stats])
    mid = width * 0.5
    camera((mid, -width * 1.12, 7.0), (mid, 0, 8.5), lens=35)
    render(out / "trees.png", 2400, 1000, samples)


def view_plants(flora, stats, out, samples):
    reset()
    world()
    ground(40, (0.045, 0.042, 0.035))
    placed, width = lineup(flora, stats, [n for n in PLANT_ORDER if n in stats], gap=0.35)
    mid = width * 0.5
    camera((mid, -(width * 1.3 + 2.0), 1.6), (mid, 0, 0.55), lens=50)
    render(out / "plants.png", 2400, 900, samples)


def view_lods(flora, stats, out, samples):
    """Each of a pine and a spruce at LOD0, LOD1 and LOD2 side by side, from 70 m (the distance LOD1 takes over)
    and from above at 35 degrees, as the overview sees them."""
    for label, location, target, lens in (("lods_side", (0, -95, 9), (0, 0, 9), 45),
                                          ("lods_above", (0, -80, 60), (0, 0, 6), 45)):
        reset()
        world()
        ground()
        materials = Materials(flora)
        x = -27.0
        for name in ("pine_old_a", "spruce_tall_a"):
            for lod in ("LOD0", "LOD1", "LOD2"):
                objs = load_model(flora, name, stats[name]["atlas"], materials, lods=(lod,))
                for obj in objs.values():
                    obj.location = (x, 0, 0)
                x += 10.8
        camera(location, target, lens=lens)
        render(out / f"{label}.png", 1800, 760, samples)


def view_grove(flora, stats, out, samples):
    """A stand of mixed trees on open rock, as from the boardwalk to Builder's hall (04)."""
    reset()
    world()
    ground(400, (0.04, 0.042, 0.035))
    materials = Materials(flora)
    rng = random.Random(7)
    sources = {}
    mix = ["pine_old_a", "pine_old_b", "spruce_tall_a", "spruce_tall_b", "spruce_mid", "spruce_mid", "pine_young",
           "spruce_small", "spruce_small", "snag", "pine_old_a", "spruce_tall_a"]
    for name in set(mix):
        if name in stats:
            sources[name] = load_model(flora, name, stats[name]["atlas"], materials, lods=("LOD0",))["LOD0"]
            sources[name].location = (0, 0, -500)
    for k in range(46):
        name = rng.choice(mix)
        if name not in sources:
            continue
        obj = sources[name].copy()
        bpy.context.scene.collection.objects.link(obj)
        obj.location = (rng.uniform(-30, 30), rng.uniform(4, 40), 0)
        obj.rotation_euler = (0, 0, rng.uniform(0, math.tau))
        s = rng.uniform(0.8, 1.15)
        obj.scale = (s, s, s)
    for name in ("heather", "crowberry", "juniper", "fern", "grass", "stones"):
        if name not in stats:
            continue
        src = load_model(flora, name, "plants", materials)["LOD0"]
        src.location = (0, 0, -500)
        for k in range(40 if name != "juniper" else 6):
            obj = src.copy()
            bpy.context.scene.collection.objects.link(obj)
            obj.location = (rng.uniform(-14, 14), rng.uniform(-6, 8), 0)
            obj.rotation_euler = (0, 0, rng.uniform(0, math.tau))
            s = rng.uniform(0.8, 1.3)
            obj.scale = (s, s, s)
    camera((0, -22, 2.2), (0, 20, 7.5), lens=28)
    render(out / "grove.png", 2000, 1000, samples)


VIEWS = {"trees": view_trees, "plants": view_plants, "lods": view_lods, "grove": view_grove}


def main(argv):
    parser = argparse.ArgumentParser(prog="preview.py")
    parser.add_argument("--flora", default="assets/nordic/flora")
    parser.add_argument("--out", required=True)
    parser.add_argument("--views", default="trees,plants,lods,grove")
    parser.add_argument("--samples", type=int, default=48)
    args = parser.parse_args(argv)
    flora = Path(args.flora).resolve()
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    stats = json.loads((flora / "stats.json").read_text())
    for view in args.views.split(","):
        VIEWS[view](flora, stats, out, args.samples)
    return 0


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    sys.exit(main(argv))
