"""The props sheet: every prop in rows by where it belongs, named, under the overcast sky, rendered with Cycles and
put together as docs/images/nordic/props/sheet.jpg (at most 400 KB).

The props wear their photographed materials (as Godot puts them on: nordic_kit.texture_materials) and the paper
atlas; lanterns and lamps glow by their own emission. Blender renders of the exported geometry, not engine
captures.
"""
from __future__ import annotations

import math
import subprocess
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

import nordic_preview
from nordic_kit import GODOT_TO_BLENDER, ROOT

OUT = ROOT / "docs" / "images" / "nordic" / "props"
WORK = ROOT / "tools" / "blender" / "props" / ".build"
ATLAS = ROOT / "assets" / "nordic" / "props" / "textures" / "atlas.jpg"
LIMIT = 400 * 1024

# The panels: (title, props in order). Each is laid out in rows and framed by its own camera.
PANELS = [
    ("Decks", ["lounge_sofa", "deck_chair", "side_table", "low_table", "deck_lantern", "door_lantern", "planter",
               "grass_pot", "firewood_stack", "stove_flue"]),
    ("Jetty and paths", ["canoe_rack", "handcart", "bench", "rain_barrel", "fish_crate", "creel", "rope_coil", "oars",
                         "cairn", "cairn_small", "stepping_stone"]),
    ("Lodge", ["sofa", "sofa_dark", "armchair", "lounge_chair", "coffee_table", "rug", "bookshelf", "dining_table", "dining_chair",
               "kitchen_island", "kitchen_counter", "bar_stool", "plant_tree", "plant_floor", "plant_pot", "floor_lamp", "table_lamp",
               "vase_branches", "bowl", "book_stack"]),
    ("Builder's hall", ["parts_shelf", "parts_bins", "spools", "pegboard", "tool_chest", "cable_tray", "bench_instrument", "microscope",
                        "printer_3d", "vise", "soldering_station", "part_arm", "part_board", "part_frame", "shop_stool"]),
    ("Mail room", ["sorting_desk", "side_cabinet", "archive_boxes", "paper_stack", "library_ladder", "basket_scrolls"]),
    ("Genesis's library", ["globe", "armillary", "candelabra", "brass_lamp", "candles", "scrolls", "book_stack_tall",
                           "library_ladder_tall"]),
]


def b(p) -> Vector:
    return (GODOT_TO_BLENDER @ Vector(p).to_4d()).to_3d()


def atlas_material():
    material = bpy.data.materials.get("nordic_atlas")
    if material is None or not ATLAS.exists():
        return
    nodes, links = material.node_tree.nodes, material.node_tree.links
    bsdf = nodes.get("Principled BSDF")
    image = nodes.new("ShaderNodeTexImage")
    image.image = bpy.data.images.load(str(ATLAS), check_existing=True)
    image.interpolation = "Smart"
    links.new(image.outputs["Color"], bsdf.inputs["Base Color"])


def floor(size=200.0):
    material = bpy.data.materials.new("sheet_floor")
    material.use_nodes = True
    bsdf = material.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.16, 0.16, 0.155, 1)
    bsdf.inputs["Roughness"].default_value = 0.8
    mesh = bpy.data.meshes.new("sheet_floor")
    s = size / 2
    mesh.from_pydata([(-s, -s, 0), (s, -s, 0), (s, s, 0), (-s, s, 0)], [], [(0, 1, 2, 3)])
    obj = bpy.data.objects.new("sheet_floor", mesh)
    mesh.materials.append(material)
    bpy.context.scene.collection.objects.link(obj)


def label(text, position, size):
    """A name lying on the floor in front of a prop (Blender position), readable from the camera."""
    curve = bpy.data.curves.new("label_" + text, "FONT")
    curve.body = text.replace("_", " ")
    curve.size = size
    curve.align_x = "CENTER"
    obj = bpy.data.objects.new("label_" + text, curve)
    obj.location = Vector(position) + Vector((0, 0, 0.002))
    obj.rotation_euler = (0.0, 0.0, math.pi)
    material = bpy.data.materials.get("sheet_label") or bpy.data.materials.new("sheet_label")
    material.use_nodes = True
    material.node_tree.nodes.get("Principled BSDF").inputs["Base Color"].default_value = (0.75, 0.73, 0.68, 1)
    curve.materials.append(material)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def bounds(kit):
    lo = Vector((1e9, 1e9, 1e9))
    hi = -lo
    for obj in kit.objects:
        if obj.type != "MESH" or obj.name.endswith("-colonly"):
            continue
        for v in obj.data.vertices:
            p = obj.matrix_world @ v.co
            lo = Vector(map(min, lo, p))
            hi = Vector(map(max, hi, p))
    return lo, hi


def layout(kits, row_width, label_size):
    """Places the kits in rows (Blender space: the props' fronts face +Y, the camera looks from +Y, so its right
    is -X): each row runs along -X, the next row behind it (towards -Y). Returns [(name, label spot, width)] and
    the panel's lo, hi corners."""
    x = 0.0
    y = 0.0
    row_depth = 0.0
    placed = []
    for name, kit in kits:
        lo, hi = bounds(kit)
        width = hi.x - lo.x
        depth = hi.y - lo.y
        named = len(name) * label_size * 0.62
        gap = max(0.3, 0.15 * max(width, depth))
        span = max(width, named)
        if x > 0 and x + span > row_width:
            x = 0.0
            y += row_depth + 0.7
            row_depth = 0.0
        x += (span - width) / 2
        # The prop's right edge (seen from the camera, its lowest x) at -x, its front at -y, its lowest point on the floor.
        shift = Vector((-x - hi.x, -y - hi.y, -lo.z))
        for obj in kit.objects:
            obj.matrix_world = Matrix.Translation(shift) @ obj.matrix_world
        placed.append((name, Vector((-x - width / 2, -y + 0.22, 0.0)), max(width, 0.4)))
        x += width + (span - width) / 2 + gap
        row_depth = max(row_depth, depth)
    extent_x = max(p[1].x * -1 + p[2] / 2 for p in placed)
    return placed, Vector((-extent_x, -(y + row_depth), 0.0)), Vector((0.0, 0.4, 0.0))


def render_panel(title, names, models, make, samples, index):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    kits = []
    for name in names:
        if name not in models:
            continue
        kits.append((name, make(name)))
    if not kits:
        return None
    for name, kit in kits:
        kit.texture_materials()
        if "ladder" in name:
            # Laid down on the sheet, so a 4.5 m ladder doesn't dwarf the rest of its panel.
            for obj in kit.objects:
                obj.matrix_world = Matrix.Rotation(math.pi / 2, 4, "Y") @ obj.matrix_world
    atlas_material()
    total = sum(bounds(k)[1].x - bounds(k)[0].x for _, k in kits)
    row_width = max(3.0, math.sqrt(total * 5.0))
    size = max(0.07, min(0.13, row_width / 55))
    placed, lo, hi = layout(kits, row_width, size)
    width, depth = hi.x - lo.x, hi.y - lo.y
    for name, spot, w in placed:
        label(name, spot, size)
    floor()
    for obj in bpy.context.scene.objects:
        if "-colonly" in obj.name:
            obj.hide_render = True
    nordic_preview.world(1.0, 40.0)
    # An orthographic camera 32 degrees above the floor, fitted to the panel (the tallest prop included).
    tallest = max(max(v.z for obj in kit.objects if obj.type == "MESH" and "-colonly" not in obj.name
                      for v in [obj.matrix_world @ c for c in [Vector(b) for b in obj.bound_box]]) for _, kit in kits)
    elevation = math.radians(32.0)
    centre = Vector(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, tallest * 0.4))
    aspect = 1200 / 760
    tall = depth * math.sin(elevation) + tallest * math.cos(elevation) + 0.6
    eye = centre + Vector((0.0, math.cos(elevation), math.sin(elevation))) * 60.0
    data = bpy.data.cameras.new("Sheet")
    data.type = "ORTHO"
    data.ortho_scale = max(width + 0.8, tall * aspect) * 1.04
    data.clip_end = 200.0
    cam = bpy.data.objects.new("Sheet", data)
    cam.location = eye
    cam.rotation_euler = (centre - eye).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(cam)
    bpy.context.scene.camera = cam
    sun = bpy.data.lights.new("Key", "SUN")
    sun.energy = 1.2
    sun.angle = math.radians(20)
    key = bpy.data.objects.new("Key", sun)
    key.rotation_euler = (math.radians(50), 0, math.radians(-35))
    bpy.context.scene.collection.objects.link(key)
    nordic_preview.settings(samples, 0.3)
    scene = bpy.context.scene
    scene.render.resolution_x = 1200
    scene.render.resolution_y = 760
    WORK.mkdir(parents=True, exist_ok=True)
    path = WORK / f"panel_{index}.png"
    scene.render.image_settings.file_format = "PNG"
    bpy.ops.render.render()
    bpy.data.images["Render Result"].save_render(str(path), scene=scene)
    titled = WORK / f"panel_{index}_titled.png"
    subprocess.run(["magick", str(path), "-gravity", "NorthWest", "-fill", "#e8e4dc", "-pointsize", "34",
                    "-annotate", "+24+18", title, str(titled)], check=True)
    return titled


def render(models, make, samples, only=()) -> list[Path]:
    """Renders every panel (or only those indices: a quick look, which writes the panels but not the sheet)."""
    panels = []
    for index, (title, names) in enumerate(PANELS):
        if only and index not in only:
            continue
        path = render_panel(title, names, models, make, samples, index)
        if path:
            panels.append(path)
    if only:
        return panels
    OUT.mkdir(parents=True, exist_ok=True)
    sheet = OUT / "sheet.jpg"
    rows = [panels[i:i + 2] for i in range(0, len(panels), 2)]
    row_files = []
    for k, row in enumerate(rows):
        target = WORK / f"row_{k}.png"
        subprocess.run(["magick", *map(str, row), "+append", str(target)], check=True)
        row_files.append(str(target))
    combined = WORK / "sheet.png"
    subprocess.run(["magick", *row_files, "-append", str(combined)], check=True)
    for quality in (86, 82, 78, 74, 70, 66, 62, 58):
        subprocess.run(["magick", str(combined), "-resize", "2000x", "-strip", "-quality", str(quality), str(sheet)], check=True)
        if sheet.stat().st_size <= LIMIT:
            break
    return [sheet]
