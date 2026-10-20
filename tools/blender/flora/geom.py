"""Mesh building for the flora, in Godot's axes (metres, +Y up), turned into Blender objects (Z up) at the end.

A Geo holds one level of detail: per material, triangles with their corners' positions, UVs, normals and vertex
colours (r occlusion, g wind, b random, a orange-ness of pine bark). Cards and tubes are written corner by corner,
so every face can carry its own normals (cards bend theirs toward the outside of the crown).
"""
from __future__ import annotations

import math

import bpy
import numpy as np
from mathutils import Vector

import textures

UP = Vector((0.0, 1.0, 0.0))


def perpendicular(v: Vector) -> Vector:
    other = Vector((1.0, 0.0, 0.0)) if abs(v.x) < 0.9 else Vector((0.0, 0.0, 1.0))
    return v.cross(other).normalized()


def smoothstep(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3 - 2 * t)


class Part:
    def __init__(self, state: dict | None = None):
        self.positions: list[Vector] = []   # three per triangle
        self.uvs: list[tuple] = []
        self.normals: list[Vector] = []
        self.colors: list[list] = []        # [r, g, b, a], r filled in later (occlusion)
        # The limb each corner sways with: (pivot x, y, z, flex); flex 0 is the trunk and anything that doesn't bend.
        self.pivots: list[tuple] = []
        # A billboard's corner (geom.Geo.billboard): its offset from the card's middle, metres (x right, y up; x + 8
        # for one that turns only about the vertical); (0, 0) for everything else. glTF TEXCOORD_1, Godot's UV2.
        self.uv2s: list[tuple] = []
        self.state = state if state is not None else {"pivot": (0.0, 0.0, 0.0, 0.0)}

    def triangle(self, p, uv, n, col):
        # Wind every face so its front is the side its normals face: a renderer that draws both sides flips the
        # normals of the back, and a crown's bent normals must stay pointing out of it on the side that faces out.
        facing = (p[1] - p[0]).cross(p[2] - p[0])
        if facing.dot(n[0] + n[1] + n[2]) < 0.0:
            p, uv, n, col = (p[0], p[2], p[1]), (uv[0], uv[2], uv[1]), (n[0], n[2], n[1]), (col[0], col[2], col[1])
        self.positions.extend(p)
        self.uvs.extend(uv)
        self.normals.extend(n)
        self.colors.extend([list(c) for c in col])
        self.pivots.extend([self.state["pivot"]] * 3)
        self.uv2s.extend([(0.0, 0.0)] * 3)

    def quad(self, p, uv, n, col):
        """Corners in order round the quad: two triangles (0 1 2) and (0 2 3)."""
        self.triangle((p[0], p[1], p[2]), (uv[0], uv[1], uv[2]), (n[0], n[1], n[2]), (col[0], col[1], col[2]))
        self.triangle((p[0], p[2], p[3]), (uv[0], uv[2], uv[3]), (n[0], n[2], n[3]), (col[0], col[2], col[3]))

    @property
    def triangles(self) -> int:
        return len(self.positions) // 3


class Geo:
    def __init__(self):
        self.parts: dict[str, Part] = {}
        self.state = {"pivot": (0.0, 0.0, 0.0, 0.0)}

    def part(self, material: str) -> Part:
        if material not in self.parts:
            self.parts[material] = Part(self.state)
        return self.parts[material]

    def set_pivot(self, pivot: Vector | None, flex: float = 0.0):
        """What is added from now on sways about `pivot` (its limb's base) by `flex` (scripts: nordic_flora.gdshaderinc
        flora_limb()); None for what doesn't (the trunk)."""
        self.state["pivot"] = (0.0, 0.0, 0.0, 0.0) if pivot is None else (pivot.x, pivot.y, pivot.z, flex)

    @property
    def triangles(self) -> int:
        return sum(p.triangles for p in self.parts.values())

    # ---- primitives -------------------------------------------------------------------------------------------

    def tube(self, material, points, radii, sides, color=lambda t, p: (1, 0, 0.5, 1), cap=False, twist=0.0,
             jagged=None, rng=None, profile=None):
        """A tube along `points` (Vectors) with `radii`, `sides` round, rings turned by parallel transport so it never
        twists. UV: u round it in metres of the first ring's circumference, v along it in metres. `color(t, p)` gives
        each ring's colour (t 0..1 along). `jagged` (metres) breaks the last ring's height, for a snapped top.
        `profile(i, angle, point)` scales ring i's radius at `angle` round it (a trunk's flutes and bark plates); the
        normals follow the bumps it makes."""
        part = self.part(material)
        n = len(points)
        if n < 2:
            return
        tangents = []
        for i in range(n):
            a = points[max(i - 1, 0)]
            b = points[min(i + 1, n - 1)]
            tangents.append((b - a).normalized())
        frame = perpendicular(tangents[0])
        if twist:
            frame = frame.lerp(tangents[0].cross(frame), 0.0)
        rings = []
        lengths = [0.0]
        for i in range(1, n):
            lengths.append(lengths[-1] + (points[i] - points[i - 1]).length)
        circumference = 2 * math.pi * radii[0]
        for i in range(n):
            if i > 0:
                # Parallel transport: keep the frame square to the new tangent.
                frame = (frame - tangents[i] * frame.dot(tangents[i])).normalized()
            side = tangents[i].cross(frame).normalized()
            ring = []
            for k in range(sides + 1):
                angle = 2 * math.pi * k / sides + twist * i
                normal = frame * math.cos(angle) + side * math.sin(angle)
                scale = 1.0 if profile is None else profile(i, angle % (2 * math.pi), points[i])
                p = points[i] + normal * radii[i] * scale
                if profile is not None:
                    # The bump's slope round the ring tilts the normal toward the lower side.
                    step = 0.08
                    slope = (profile(i, (angle + step) % (2 * math.pi), points[i]) -
                             profile(i, (angle - step) % (2 * math.pi), points[i])) / (2 * step)
                    tangent_round = -frame * math.sin(angle) + side * math.cos(angle)
                    normal = (normal - tangent_round * slope * 0.9).normalized()
                if jagged and i == n - 1 and rng is not None and k < sides:
                    p = p + tangents[i] * rng.uniform(-jagged, jagged * 0.3)
                ring.append((p, normal, (circumference * k / sides, lengths[i])))
            if jagged and i == n - 1:
                ring[sides] = (ring[0][0], ring[sides][1], ring[sides][2])
            rings.append(ring)
        for i in range(n - 1):
            t0, t1 = i / (n - 1), (i + 1) / (n - 1)
            c0, c1 = color(t0, points[i]), color(t1, points[i + 1])
            for k in range(sides):
                a, b = rings[i][k], rings[i][k + 1]
                c, d = rings[i + 1][k + 1], rings[i + 1][k]
                part.quad((a[0], b[0], c[0], d[0]), (a[2], b[2], c[2], d[2]), (a[1], b[1], c[1], d[1]), (c0, c0, c1, c1))
        if cap:
            top = rings[-1]
            tip = points[-1] + tangents[-1] * radii[-1] * 0.6
            ct = color(1.0, points[-1])
            for k in range(sides):
                a, b = top[k], top[k + 1]
                part.triangle((a[0], b[0], tip), (a[2], b[2], (a[2][0], a[2][1] + 0.1)), (a[1], b[1], tangents[-1]), (ct, ct, ct))

    def card(self, material, cell, base, axis, side, length, width, rnd, wind=(0.4, 1.0), outward=None,
             bend=0.0, sub=(0.0, 0.0, 1.0, 1.0), sphere=None):
        """A textured card from `base` along `axis` (unit) for `length`, `width` across along `side` (unit), mapped to
        atlas cell `cell` (its sub-rectangle `sub`, as fractions u0 v0 u1 v1). `bend` droops its far half (metres,
        along -Y) for a two-segment card. Normals lean toward `outward` (unit) by 60%. Wind weight from wind[0] at the
        base to wind[1] at the tip. `sphere` (centre, radius, weight): the foliage pad the card belongs to, whose round
        normal (out from a centre a little below the pad's middle) takes `weight` of every corner's normal, so a pad of
        tufts shades as one lit-on-top, dark-underneath mass (Peterson & Lee's aggregate normals, per pad); its lower and
        inner corners start darker (r), before the crown's own occlusion is laid over."""
        part = self.part(material)
        u0, v0, u1, v1 = textures.uv_rect(cell)
        su0, sv0, su1, sv1 = sub
        cu0, cu1 = u0 + (u1 - u0) * su0, u0 + (u1 - u0) * su1
        cv0, cv1 = v0 + (v1 - v0) * sv0, v0 + (v1 - v0) * sv1
        half = side * (width * 0.5)
        face = axis.cross(side).normalized()
        if outward is not None and face.dot(outward) < 0:
            face = -face

        def normal_at(p):
            if outward is None:
                n = face
            else:
                n = (face * 0.4 + outward * 0.6).normalized()
            if sphere is not None:
                centre, radius, weight = sphere
                round_n = (p - centre)
                round_n = round_n.normalized() if round_n.length > 1e-4 else UP
                n = (n * (1.0 - weight) + round_n * weight).normalized()
            return n

        def shade_at(p):
            if sphere is None:
                return 1.0
            centre, radius, weight = sphere
            d = p - centre
            up = d.y / max(d.length, 1e-4)
            reach = min(d.length / max(radius, 1e-3), 1.0)
            return (0.62 + 0.38 * (0.5 + 0.5 * up)) * (0.8 + 0.2 * reach)

        if bend:
            mid = base + axis * (length * 0.5)
            tip = base + axis * length + Vector((0, -bend, 0))
            rows = [(base, 0.0), (mid, 0.5), (tip, 1.0)]
        else:
            rows = [(base, 0.0), (base + axis * length, 1.0)]
        for (pa, fa), (pb, fb) in zip(rows, rows[1:]):
            va, vb = cv0 + (cv1 - cv0) * fa, cv0 + (cv1 - cv0) * fb
            ga, gb = wind[0] + (wind[1] - wind[0]) * fa, wind[0] + (wind[1] - wind[0]) * fb
            corners = (pa - half, pa + half, pb + half, pb - half)
            sh = [shade_at(c) for c in corners]
            part.quad(corners, ((cu0, va), (cu1, va), (cu1, vb), (cu0, vb)), [normal_at(c) for c in corners],
                      ((sh[0], ga, rnd, 1), (sh[1], ga, rnd, 1), (sh[2], gb, rnd, 1), (sh[3], gb, rnd, 1)))

    def billboard(self, material, cell, centre, size, rnd, wind=(0.5, 1.0), normal=None, shade=1.0, upright=False,
                  sphere=None, square=False, mirror=False):
        """A card that always faces the camera (nordic_needles.gdshader turns it): `cell` (a rendered one, twigs.py)
        `size` metres across, cut to the cell's outline (an octagon: a third less empty fill than a square), centred
        at `centre`. `upright` turns it only about the vertical (a sprig that rises), else it faces the camera square
        on (a tuft, round from every side). In the file it faces +Z; every corner carries its offset from the middle
        (UV2). Its normal is `normal`, or the pad's round normal (`sphere`) at its middle, the same at every corner,
        and its occlusion `shade` (times the pad's, lower and inside darker). `square`: the outline's bounding square
        (two triangles, for the far levels). `mirror` shows the cell turned over left to right."""
        part = self.part(material)
        meta = textures.cell_meta(cell)
        corners = meta.get("outline") or [[0, 0], [1, 0], [1, 1], [0, 1]]
        if square:
            us, vs = [c[0] for c in corners], [c[1] for c in corners]
            corners = [[min(us), min(vs)], [max(us), min(vs)], [max(us), max(vs)], [min(us), max(vs)]]
        u0, v0, u1, v1 = textures.uv_rect(cell)
        if sphere is not None:
            middle, radius, weight = sphere
            d = centre - middle
            round_n = d.normalized() if d.length > 1e-4 else UP
            n = round_n if normal is None else (normal * (1.0 - weight) + round_n * weight).normalized()
            up = d.y / max(d.length, 1e-4)
            reach = min(d.length / max(radius, 1e-3), 1.0)
            # A pad is lit on its top and dark under it and in its middle: more so than a card's corners (a tuft is
            # small and faces the camera, so the pad's shading is all it gets).
            shade *= (0.38 + 0.62 * (0.5 + 0.5 * up) ** 1.5) * (0.7 + 0.3 * reach)
        else:
            n = normal if normal is not None else UP
        points, uvs, offsets, colors = [], [], [], []
        for cu, cv in corners:
            ox, oy = (cu - 0.5) * size * (-1.0 if mirror else 1.0), (cv - 0.5) * size
            points.append(centre + Vector((ox, oy, 0.0)))
            uvs.append((u0 + (u1 - u0) * cu, v0 + (v1 - v0) * cv))
            offsets.append((ox + (8.0 if upright else 0.0), oy))
            g = wind[0] + (wind[1] - wind[0]) * cv
            colors.append([shade, g, rnd, 1.0])
        # A fan, wound counter-clockwise as the corners are (it faces +Z here, the camera once turned); turned over,
        # the other way round.
        for k in range(1, len(corners) - 1):
            for j in ((0, k + 1, k) if mirror else (0, k, k + 1)):
                part.positions.append(points[j])
                part.uvs.append(uvs[j])
                part.normals.append(n)
                part.colors.append(list(colors[j]))
                part.pivots.append(self.state["pivot"])
                part.uv2s.append(offsets[j])

    def centred_card(self, material, cell, centre, axis, side, length, width, rnd, wind=(0.5, 1.0), outward=None,
                     sub=(0.0, 0.0, 1.0, 1.0), sphere=None):
        self.card(material, cell, centre - axis * (length * 0.5), axis, side, length, width, rnd, wind, outward, sub=sub,
                  sphere=sphere)

    # ---- finishing --------------------------------------------------------------------------------------------

    def shade(self, occlusion):
        """Sets every corner's r from `occlusion(points array) -> array` (foliage and bark alike)."""
        for part in self.parts.values():
            if not part.positions:
                continue
            pts = np.array([[p.x, p.y, p.z] for p in part.positions], np.float32)
            occ = occlusion(pts)
            for c, o in zip(part.colors, occ):
                c[0] = float(o) * c[0]

    def bounds(self):
        lo = Vector((1e9, 1e9, 1e9))
        hi = -lo
        for part in self.parts.values():
            for p in part.positions:
                lo = Vector(map(min, lo, p))
                hi = Vector(map(max, hi, p))
        return lo, hi

    def to_object(self, name: str, materials: dict) -> bpy.types.Object:
        """A Blender object (Z up) with one material slot per part, custom normals, UVs and a float colour
        attribute `Color` on the corners."""
        verts, faces, uvs, normals, colors, mat_index, pivots, uv2s = [], [], [], [], [], [], [], []
        index_of = {}
        order = sorted(self.parts)
        for slot, key in enumerate(order):
            part = self.parts[key]
            for i in range(0, len(part.positions), 3):
                corners = []
                for j in range(3):
                    p = part.positions[i + j]
                    # Corners at one position share a vertex; their normals, UVs and colours stay per corner, so the
                    # exporter keeps one vertex per distinct combination.
                    k = (round(p.x, 5), round(p.y, 5), round(p.z, 5))
                    if k not in index_of:
                        index_of[k] = len(verts)
                        verts.append((p.x, -p.z, p.y))
                    corners.append(index_of[k])
                if len(set(corners)) < 3:
                    continue
                for j in range(3):
                    n = part.normals[i + j]
                    normals.append((n.x, -n.z, n.y))
                    uvs.append(part.uvs[i + j])
                    colors.append(part.colors[i + j])
                    pivots.append(part.pivots[i + j] if part.pivots else (0.0, 0.0, 0.0, 0.0))
                    uv2s.append(part.uv2s[i + j] if part.uv2s else (0.0, 0.0))
                faces.append(tuple(corners))
                mat_index.append(slot)
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(verts, [], faces)
        for key in order:
            mesh.materials.append(materials[key])
        mesh.polygons.foreach_set("material_index", mat_index)
        uv_layer = mesh.uv_layers.new(name="UVMap")
        # Corners are in face order, as from_pydata made the loops.
        uv_layer.data.foreach_set("uv", [c for uv in uvs for c in uv])
        # The limbs' pivots, for the wind: glTF TEXCOORD_2 and _3, which Godot reads as CUSTOM0 (x, y, z, flex) in its
        # own axes. The exporter turns v over (1 - v), so it is stored turned over; TEXCOORD_1 (Godot's UV2) holds the
        # billboards' corner offsets, stored the same way.
        boards = any(o != (0.0, 0.0) for o in uv2s)
        if boards or any(p[3] > 0.0 for p in pivots):
            layer = mesh.uv_layers.new(name="UV1")
            layer.data.foreach_set("uv", [c for o in uv2s for c in (o[0], 1.0 - o[1])])
            layer = mesh.uv_layers.new(name="Pivot_xy")
            layer.data.foreach_set("uv", [c for p in pivots for c in (p[0], 1.0 - p[1])])
            layer = mesh.uv_layers.new(name="Pivot_zf")
            layer.data.foreach_set("uv", [c for p in pivots for c in (p[2], 1.0 - p[3])])
        mesh.uv_layers.active = uv_layer
        attribute = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="CORNER")
        attribute.data.foreach_set("color", [c for col in colors for c in col])
        mesh.color_attributes.active_color = attribute
        mesh.color_attributes.render_color_index = 0
        mesh.update()
        mesh.normals_split_custom_set([tuple(Vector(n).normalized()) for n in normals])
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        return obj


def materials() -> dict:
    """The plain materials the files carry (Godot puts its own on, by name)."""
    spec = {"bark": (0.30, 0.24, 0.19), "needles": (0.10, 0.17, 0.11), "foliage": (0.20, 0.24, 0.12),
            "deadwood": (0.50, 0.48, 0.45), "stone": (0.45, 0.45, 0.44)}
    result = {}
    for name, color in spec.items():
        material = bpy.data.materials.get(name) or bpy.data.materials.new(name)
        material.diffuse_color = (*color, 1.0)
        try:
            material.use_nodes = True
        except Exception:
            pass
        tree = material.node_tree
        if tree:
            bsdf = tree.nodes.get("Principled BSDF")
            if bsdf:
                bsdf.inputs["Base Color"].default_value = (*color, 1.0)
                bsdf.inputs["Roughness"].default_value = 0.9
        result[name] = material
    return result


class Density:
    """Foliage density on a grid (card area per cubic metre), and the occlusion it casts: how much open sky a point
    sees, marched up and out through the crown."""

    def __init__(self, lo: Vector, hi: Vector, cell: float = 0.5):
        self.cell = cell
        self.lo = np.array([lo.x - 1.0, lo.y - 1.0, lo.z - 1.0], np.float32)
        size = np.array([hi.x - lo.x + 2.0, hi.y - lo.y + 2.0, hi.z - lo.z + 2.0], np.float32)
        self.shape = tuple(int(s) for s in np.ceil(size / cell).astype(int) + 1)
        self.grid = np.zeros(self.shape, np.float32)

    def add(self, point: Vector, area: float):
        i = np.floor((np.array([point.x, point.y, point.z], np.float32) - self.lo) / self.cell).astype(int)
        if all(0 <= i[k] < self.shape[k] for k in range(3)):
            self.grid[tuple(i)] += area / self.cell ** 3

    def occlusion(self, points: np.ndarray, sigma: float = 0.55, reach: float = 7.0, floor: float = 0.22) -> np.ndarray:
        directions = [(0, 1, 0)]
        for k in range(6):
            a = k * math.tau / 6
            directions.append((math.cos(a) * 0.8, 0.6, math.sin(a) * 0.8))
            directions.append((math.cos(a + 0.5), 0.05, math.sin(a + 0.5)))
        directions = np.array(directions, np.float32)
        directions /= np.linalg.norm(directions, axis=1, keepdims=True)
        steps = int(reach / (self.cell * 0.8))
        total = np.zeros(len(points), np.float32)
        shape = np.array(self.shape)
        for d in directions:
            depth = np.zeros(len(points), np.float32)
            for s in range(1, steps + 1):
                q = points + d * (s * self.cell * 0.8)
                i = np.floor((q - self.lo) / self.cell).astype(int)
                inside = np.all((i >= 0) & (i < shape), axis=1)
                values = np.zeros(len(points), np.float32)
                values[inside] = self.grid[i[inside, 0], i[inside, 1], i[inside, 2]]
                depth += values * self.cell * 0.8
            total += np.exp(-sigma * depth)
        light = total / len(directions)
        return floor + (1.0 - floor) * light
