"""Preview renders of the Nordic buildings, for review against docs/reference/nordic/round2/.

Overcast light (Poly Haven's CC0 kloofendal_overcast_puresky, fetched by tools/fetch_assets.py; a flat grey sky
without it), dark granite and still dark water round the building, warm lamps inside at its Lamp_ markers (where
the world is meant to put real lights), the photographed materials swapped in (nordic_kit.texture_materials),
Cycles on the CPU with denoising, saved as a JPEG of at most 300 KB in docs/images/nordic/buildings/.

These are Blender renders of the exported geometry, not engine captures: they show the model and its materials,
not how Godot will light it.
"""
from __future__ import annotations

import math
import random
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector, noise

from nordic_kit import GODOT_TO_BLENDER, ROOT

IMAGES = ROOT / "docs" / "images" / "nordic" / "buildings"
HDRI = ROOT / "assets" / "external" / "polyhaven" / "hdris" / "kloofendal_overcast_puresky_2k.hdr"
MAX_BYTES = 300 * 1024
WARM = (1.0, 0.62, 0.32)


def b(p) -> Vector:
    """A Godot position in Blender space."""
    return (GODOT_TO_BLENDER @ Vector(p).to_4d()).to_3d()


def _node(nodes, kind, **values):
    node = nodes.new(kind)
    for key, value in values.items():
        setattr(node, key, value)
    return node


def world(strength: float, rotation: float):
    scene = bpy.context.scene
    sky = bpy.data.worlds.new("Overcast")
    scene.world = sky
    sky.use_nodes = True
    nodes, links = sky.node_tree.nodes, sky.node_tree.links
    background = nodes.get("Background")
    background.inputs["Strength"].default_value = strength
    if HDRI.exists():
        env = nodes.new("ShaderNodeTexEnvironment")
        env.image = bpy.data.images.load(str(HDRI), check_existing=True)
        mapping = nodes.new("ShaderNodeMapping")
        mapping.inputs["Rotation"].default_value = (0.0, 0.0, math.radians(rotation))
        coords = nodes.new("ShaderNodeTexCoord")
        links.new(coords.outputs["Generated"], mapping.inputs["Vector"])
        links.new(mapping.outputs["Vector"], env.inputs["Vector"])
        links.new(env.outputs["Color"], background.inputs["Color"])
    else:
        background.inputs["Color"].default_value = (0.42, 0.45, 0.5, 1.0)


def granite() -> bpy.types.Material:
    """Dark wet granite with moss where it faces up."""
    material = bpy.data.materials.get("preview_granite")
    if material:
        return material
    material = bpy.data.materials.new("preview_granite")
    material.use_nodes = True
    nodes, links = material.node_tree.nodes, material.node_tree.links
    bsdf = nodes.get("Principled BSDF")
    coords = nodes.new("ShaderNodeTexCoord")
    noise = _node(nodes, "ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 0.9
    noise.inputs["Detail"].default_value = 10.0
    noise.inputs["Roughness"].default_value = 0.62
    links.new(coords.outputs["Object"], noise.inputs["Vector"])
    ramp = nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.3
    ramp.color_ramp.elements[0].color = (0.012, 0.013, 0.014, 1)
    ramp.color_ramp.elements[1].position = 0.75
    ramp.color_ramp.elements[1].color = (0.075, 0.075, 0.07, 1)
    links.new(noise.outputs["Fac"], ramp.inputs["Fac"])
    # Moss and lichen on the tops.
    geometry = nodes.new("ShaderNodeNewGeometry")
    up = nodes.new("ShaderNodeSeparateXYZ")
    links.new(geometry.outputs["Normal"], up.inputs["Vector"])
    patches = _node(nodes, "ShaderNodeTexNoise")
    patches.inputs["Scale"].default_value = 0.35
    patches.inputs["Detail"].default_value = 6.0
    links.new(coords.outputs["Object"], patches.inputs["Vector"])
    mask = nodes.new("ShaderNodeMath")
    mask.operation = "MULTIPLY"
    facing = nodes.new("ShaderNodeMapRange")
    facing.inputs["From Min"].default_value = 0.55
    facing.inputs["From Max"].default_value = 0.95
    links.new(up.outputs["Z"], facing.inputs["Value"])
    spots = nodes.new("ShaderNodeMapRange")
    spots.inputs["From Min"].default_value = 0.5
    spots.inputs["From Max"].default_value = 0.62
    links.new(patches.outputs["Fac"], spots.inputs["Value"])
    links.new(facing.outputs["Result"], mask.inputs[0])
    links.new(spots.outputs["Result"], mask.inputs[1])
    moss = nodes.new("ShaderNodeMix")
    moss.data_type = "RGBA"
    moss.inputs[7].default_value = (0.022, 0.032, 0.008, 1)
    links.new(mask.outputs["Value"], moss.inputs["Factor"])
    links.new(ramp.outputs["Color"], moss.inputs[6])
    links.new(moss.outputs[2], bsdf.inputs["Base Color"])
    wet = nodes.new("ShaderNodeMapRange")
    wet.inputs["To Min"].default_value = 0.62
    wet.inputs["To Max"].default_value = 0.9
    links.new(mask.outputs["Value"], wet.inputs["Value"])
    links.new(wet.outputs["Result"], bsdf.inputs["Roughness"])
    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.6
    bump.inputs["Distance"].default_value = 0.06
    detail = _node(nodes, "ShaderNodeTexNoise")
    detail.inputs["Scale"].default_value = 2.5
    detail.inputs["Detail"].default_value = 8.0
    links.new(coords.outputs["Object"], detail.inputs["Vector"])
    links.new(detail.outputs["Fac"], bump.inputs["Height"])
    links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    return material


def water_material() -> bpy.types.Material:
    material = bpy.data.materials.new("preview_water")
    material.use_nodes = True
    nodes, links = material.node_tree.nodes, material.node_tree.links
    bsdf = nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.006, 0.012, 0.013, 1)
    bsdf.inputs["Roughness"].default_value = 0.035
    bsdf.inputs["IOR"].default_value = 1.33
    coords = nodes.new("ShaderNodeTexCoord")
    ripple = _node(nodes, "ShaderNodeTexWave")
    ripple.inputs["Scale"].default_value = 0.6
    ripple.inputs["Distortion"].default_value = 6.0
    ripple.inputs["Detail"].default_value = 3.0
    links.new(coords.outputs["Object"], ripple.inputs["Vector"])
    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.06
    links.new(ripple.outputs["Fac"], bump.inputs["Height"])
    links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    return material


def plane(name, level, material, size=600.0, centre=(0.0, 0.0)):
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=size / 2)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = b((centre[0], level, centre[1]))
    mesh.materials.append(material)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def shore(level, size, centre, flat):
    """Rolling granite round the building: flat (at level) within `flat` metres of the centre (the footprint),
    rising and falling a little beyond, and sloping down into the water towards the edges."""
    mesh = bpy.data.meshes.new("preview_ground")
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=140, y_segments=140, size=size / 2)
    cx, cz = centre
    for vert in bm.verts:
        x, z = vert.co.x + cx, -vert.co.y + cz
        r = max(abs(x - cx), abs(z - cz))
        rolling = noise.noise(Vector((x * 0.11, z * 0.11, 0.3))) * 0.9 + noise.noise(Vector((x * 0.4, z * 0.4, 1.7))) * 0.25
        blend = min(1.0, max(0.0, (r - flat) / 4.0))
        edge = max(0.0, (r - (size / 2 - 9.0)) / 9.0)
        vert.co.z = level - 0.03 + blend * rolling - edge * edge * 3.5
    bm.to_mesh(mesh)
    bm.free()
    for poly in mesh.polygons:
        poly.use_smooth = True
    obj = bpy.data.objects.new("preview_ground", mesh)
    obj.location = (cx, -cz, 0.0)
    mesh.materials.append(granite())
    bpy.context.scene.collection.objects.link(obj)
    return obj


def rock(centre, size, seed, squash=0.55):
    """A granite boulder: a displaced icosphere, size (x, y, z) in Godot metres, its centre at centre."""
    mesh = bpy.data.meshes.new("preview_rock")
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=5, radius=1.0)
    rng = random.Random(seed)
    offset = Vector((rng.uniform(0, 50), rng.uniform(0, 50), rng.uniform(0, 50)))
    for vert in bm.verts:
        p = vert.co * 1.3 + offset
        n = (math.sin(p.x * 1.7) * math.cos(p.y * 1.3) + math.sin(p.z * 2.1 + p.x) * 0.5) * 0.12
        vert.co *= 1.0 + n
    bm.to_mesh(mesh)
    bm.free()
    for poly in mesh.polygons:
        poly.use_smooth = True
    obj = bpy.data.objects.new("preview_rock", mesh)
    obj.location = b(centre)
    sx, sy, sz = size
    obj.scale = (sx, sz, sy)
    obj.rotation_euler = (0, 0, rng.uniform(0, math.tau))
    for kind, scale, strength in (("CLOUDS", 0.55, 0.5), ("VORONOI", 0.22, 0.18)):
        texture = bpy.data.textures.new("preview_rock_" + kind.lower(), type=kind)
        texture.noise_scale = scale
        if kind == "CLOUDS":
            texture.noise_depth = 5
        displace = obj.modifiers.new("Displace " + kind, "DISPLACE")
        displace.texture = texture
        displace.strength = strength
        displace.texture_coords = "OBJECT"
    mesh.materials.append(granite())
    bpy.context.scene.collection.objects.link(obj)
    return obj


def lamps(kit, power: float):
    for name, position, _yaw in kit.markers:
        if not name.startswith("Lamp_"):
            continue
        light = bpy.data.lights.new(name, "POINT")
        light.energy = power
        light.color = WARM
        light.shadow_soft_size = 0.25
        obj = bpy.data.objects.new(name + "_preview", light)
        obj.location = b(position)
        bpy.context.scene.collection.objects.link(obj)


def camera(position, target, lens):
    data = bpy.data.cameras.new("Preview")
    data.lens = lens
    data.clip_end = 2000
    obj = bpy.data.objects.new("Preview", data)
    obj.location = b(position)
    direction = b(target) - b(position)
    obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(obj)
    bpy.context.scene.camera = obj


def settings(samples: int, exposure: float):
    scene = bpy.context.scene
    for obj in scene.objects:
        if "-colonly" in obj.name:
            obj.hide_render = True
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    try:
        scene.cycles.denoiser = "OPENIMAGEDENOISE"
    except TypeError:
        pass
    scene.cycles.max_bounces = 8
    scene.cycles.transparent_max_bounces = 16
    scene.cycles.caustics_reflective = False
    scene.cycles.caustics_refractive = False
    scene.render.resolution_x = 1600
    scene.render.resolution_y = 900
    scene.render.resolution_percentage = 100
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.exposure = exposure


def save(path: Path) -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    scene = bpy.context.scene
    bpy.ops.render.render()
    result = bpy.data.images["Render Result"]
    scene.render.image_settings.file_format = "JPEG"
    for quality in (88, 84, 80, 76, 72, 68, 64, 60, 55, 50):
        scene.render.image_settings.quality = quality
        result.save_render(str(path), scene=scene)
        if path.stat().st_size <= MAX_BYTES:
            break
    return path


def surroundings(spec):
    if spec.get("water") is not None:
        plane("preview_water", spec["water"], water_material())
    for i, (centre, size) in enumerate(spec.get("rocks", [])):
        rock(centre, size, seed=i + 3)
    if spec.get("ground") is not None:
        shore(spec["ground"], spec.get("ground_size", 60.0), spec.get("ground_centre", (0.0, 0.0)),
              spec.get("flat", 10.0))


def render(kit, spec: dict, name: str, samples: int) -> Path:
    missing = kit.texture_materials()
    if missing:
        print(f"NORDIC preview: missing textures {missing}: run python3 tools/fetch_assets.py")
    world(spec.get("sky", 1.0), spec.get("sky_rotation", 0.0))
    surroundings(spec)
    lamps(kit, spec.get("lamp_power", 120.0))
    camera(spec["camera"], spec["target"], spec.get("lens", 28.0))
    settings(samples, spec.get("exposure", 0.0))
    path = save(IMAGES / f"{name}.jpg")
    # Further views of the same scene (an overview where the reference's angle shows little of the building).
    for extra in spec.get("extra", []):
        camera(extra["camera"], extra["target"], extra.get("lens", 28.0))
        save(IMAGES / f"{extra['name']}.jpg")
    return path


def render_sheet(kits, samples: int) -> Path:
    """The smaller parts side by side: each kit's objects placed by its sheet entry (offset, yaw in degrees)."""
    spec = {"water": -0.8, "ground": 0.0, "ground_size": 40.0, "ground_centre": (0.0, 18.0), "flat": 10.0}
    for kit, entry in kits:
        kit.texture_materials()
        offset = Matrix.Translation(b(entry["offset"])) @ Matrix.Rotation(math.radians(entry.get("yaw", 0.0)), 4, "Z")
        for obj in kit.objects:
            obj.matrix_world = offset @ obj.matrix_world
        lamps(kit, 60.0)
    world(1.0, 0.0)
    surroundings(spec)
    camera((0.0, 10.5, -44.0), (1.5, 0.0, 2.0), 30.0)
    settings(samples, 0.0)
    return save(IMAGES / "props.jpg")
