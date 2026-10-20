"""The modelling kit behind the Nordic buildings (assets/nordic/buildings/), run inside Blender.

Everything here is written in Godot's coordinates: metres, X right, Y up, a building's front (its glass and main
entrance) facing -Z, the origin at the centre of its footprint at floor level. The kit builds in that space, turns
the result into Blender's Z-up space when it makes the objects, and the glTF exporter turns it back, so a .glb
arrives in Godot exactly as written here.

Primitives (boxes, extruded outlines, beams, posts, quads) each get:
  * bevelled edges where asked (2-4 cm on masses, so light catches them), the bevels shaded smooth, the faces flat;
  * UVs box-projected at real scale: one UV unit is one tile of the material's photograph (materials.json gives
    its size and which way its boards run), laid so concrete boards run level, cladding runs upright and deck
    boards run along their length.
A part (one glTF node) collects primitives of several materials. Collision parts are named `<Name>-colonly`, which
Godot's importer turns into a StaticBody3D with a trimesh shape (and no visible mesh); markers are empties.

The exported materials carry plain glTF factors only (no images: the photographs are third-party and stay out of
git). For the preview renders the kit then swaps in the photographs from assets/external/, as Godot does at run
time (scripts/nordic/building_materials.gd).
"""
from __future__ import annotations

import json
import math
import random
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
MATERIALS = ROOT / "assets" / "nordic" / "materials" / "materials.json"
MANIFEST = ROOT / "assets" / "manifest.json"
TEXTURES = ROOT / "assets" / "external" / "polyhaven" / "textures"
OUT = ROOT / "assets" / "nordic" / "buildings"

# Godot (x, y, z) -> Blender (x, -z, y): a proper rotation, so windings and normals survive it.
GODOT_TO_BLENDER = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))

# A box's faces by side, each wound so its normal points out (vertex i has x = i & 1, y = i & 2, z = i & 4).
BOX_FACES = (("-x", (0, 4, 6, 2)), ("+x", (1, 3, 7, 5)), ("-y", (0, 1, 5, 4)),
             ("+y", (2, 6, 7, 3)), ("-z", (0, 2, 3, 1)), ("+z", (4, 5, 7, 6)))
SIDE_GROUPS = {"-x": "sides", "+x": "sides", "-z": "sides", "+z": "sides", "+y": "top", "-y": "bottom"}
AXES = {"x": Vector((1, 0, 0)), "y": Vector((0, 1, 0)), "z": Vector((0, 0, 1))}
# An outline's plane for each extrusion axis: (p unit, q unit).
PLANES = {"y": (AXES["x"], AXES["z"]), "x": (AXES["z"], AXES["y"]), "z": (AXES["x"], AXES["y"])}


def v3(x, y, z) -> Vector:
    return Vector((float(x), float(y), float(z)))


def srgb_to_linear(c: float) -> float:
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def hex_linear(code: str) -> tuple[float, float, float]:
    code = code.lstrip("#")
    return tuple(srgb_to_linear(int(code[i:i + 2], 16) / 255.0) for i in (0, 2, 4))


def frame(origin, x_axis, y_axis) -> Matrix:
    """A right-handed placement: local X along x_axis, local Y along y_axis (made perpendicular), Z = X x Y."""
    x = Vector(x_axis).normalized()
    y = Vector(y_axis)
    y = (y - x * y.dot(x)).normalized()
    z = x.cross(y)
    m = Matrix.Identity(4)
    for row in range(3):
        m[row][0], m[row][1], m[row][2], m[row][3] = x[row], y[row], z[row], origin[row]
    return m


def perpendicular(direction: Vector) -> Vector:
    """An 'up' hint not parallel to direction: world up, or +X for vertical directions."""
    d = direction.normalized()
    return AXES["x"] if abs(d.y) > 0.95 else AXES["y"]


class Part:
    """One glTF node: a bmesh being filled, in Godot space, and the materials its faces use."""

    def __init__(self, name: str):
        self.name = name
        self.bm = bmesh.new()
        self.uv = self.bm.loops.layers.uv.new("UVMap")
        self.materials: list[str] = []

    def slot(self, material: str | None) -> int:
        if material is None:
            return 0
        if material not in self.materials:
            self.materials.append(material)
        return self.materials.index(material)


class Kit:
    def __init__(self, name: str, seed: int = 7):
        self.name = name
        self.specs = json.loads(MATERIALS.read_text(encoding="utf-8"))["materials"]
        self.parts: dict[str, Part] = {}
        self.markers: list[tuple[str, Vector, float]] = []
        self.random = random.Random(seed)

    # ---- parts -------------------------------------------------------------------------------------------

    def part(self, name) -> Part:
        if isinstance(name, Part):
            return name
        if name not in self.parts:
            self.parts[name] = Part(name)
        return self.parts[name]

    def _scratch(self):
        tmp = bmesh.new()
        return tmp, tmp.loops.layers.uv.new("UVMap")

    def _merge(self, part: Part, tmp, tmp_uv, matrix: Matrix | None = None):
        """Copies a finished primitive into its part, placed by matrix."""
        if matrix is not None:
            bmesh.ops.transform(tmp, matrix=matrix, verts=list(tmp.verts))
        mapping = {}
        for vert in tmp.verts:
            mapping[vert] = part.bm.verts.new(vert.co)
        for face in tmp.faces:
            try:
                new = part.bm.faces.new([mapping[v] for v in face.verts])
            except ValueError:
                continue  # a degenerate duplicate (a zero-size bevel): skip it
            new.material_index = face.material_index
            new.smooth = face.smooth
            for loop, source in zip(new.loops, face.loops):
                loop[part.uv].uv = source[tmp_uv].uv
        tmp.free()

    # ---- UVs ---------------------------------------------------------------------------------------------

    def _uv(self, part: Part, tmp, tmp_uv, floor_run="x", wall_run="h", plank=None):
        """Box projection at real scale, per face, in the primitive's own space (before it is placed).

        floor_run: on level faces, which axis ('x' or 'z') the material's boards or grain run along.
        wall_run: on upright faces, 'h' (boards level, like board-formed concrete) or 'v' (upright, like cladding).
        plank: for a modelled board, (centre across, width, index, offset along): its level faces then carry just
        the photograph's plank number `index` (materials.json `planks`), so no seam of the photo runs down it.
        """
        names = part.materials
        for face in tmp.faces:
            material = names[face.material_index] if face.material_index < len(names) else None
            spec = self.specs.get(material, {}) if material else {}
            tile = spec.get("tile") or 1.0
            grain = spec.get("grain")
            planks = spec.get("planks")
            face.normal_update()
            n = face.normal
            ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
            level = ay >= ax and ay >= az
            for loop in face.loops:
                p = loop.vert.co
                if level:
                    along, across = (p.x, p.z) if floor_run == "x" else (p.z, p.x)
                else:
                    h = (p.x if n.z > 0 else -p.x) if az >= ax else (-p.z if n.x > 0 else p.z)
                    along, across = (h, p.y) if wall_run == "h" else (p.y, h)
                along, across = along / tile, across / tile
                if plank and planks and level:
                    centre, width, index, shift = plank
                    along += shift
                    across = (index + 0.5) / planks + (across * tile - centre) / width * 0.8 / planks
                u, v = (across, along) if grain == "v" else (along, across)
                loop[tmp_uv].uv = (u, v)

    # ---- primitives --------------------------------------------------------------------------------------

    def _bevel(self, tmp, width: float, segments: int):
        """Rounds every edge. bmesh's bevel gives each new face the primitive's first material slot (0), whatever
        the faces either side were: a box with an oak top and concrete sides got concrete bevels all round, and a
        part whose first material was another (glass, steel) put that on every bevel in it. So each bevel face takes
        the material of the face it leans toward most: of its neighbours that were faces before, else of all of them
        (the corner patches)."""
        if width <= 0.0015:
            return
        result = bmesh.ops.bevel(tmp, geom=list(tmp.edges) + list(tmp.verts), offset=width, offset_type="OFFSET",
                                 segments=segments, profile=0.5, affect="EDGES", clamp_overlap=True)
        made = set(result["faces"])
        flats = [face for face in tmp.faces if face not in made]
        for face in flats:
            face.normal_update()
        for face in made:
            face.smooth = True
            face.normal_update()
            near = {other for edge in face.edges for other in edge.link_faces if other not in made}
            pool = near or flats
            if pool:
                best = max(pool, key=lambda other: (other.normal.dot(face.normal),
                                                    -(other.calc_center_median() - face.calc_center_median()).length))
                face.material_index = best.material_index

    def box(self, part, lo, hi, material, sides: dict | None = None, bevel=0.02, segments=2,
            floor_run="x", wall_run="h", matrix: Matrix | None = None, skip=(), plank=None):
        """An axis-aligned box from corner lo to corner hi (or, with matrix, a box placed by it).

        sides overrides materials by side ('+x', '-y', ...) or group ('top', 'bottom', 'sides'); skip leaves
        hidden faces out (only without bevel)."""
        part = self.part(part)
        lo, hi = Vector(lo), Vector(hi)
        lo, hi = Vector([min(a, b) for a, b in zip(lo, hi)]), Vector([max(a, b) for a, b in zip(lo, hi)])
        tmp, tmp_uv = self._scratch()
        corners = [Vector((hi.x if i & 1 else lo.x, hi.y if i & 2 else lo.y, hi.z if i & 4 else lo.z)) for i in range(8)]
        verts = [tmp.verts.new(c) for c in corners]
        sides = sides or {}
        for key, indices in BOX_FACES:
            if key in skip and not bevel:
                continue
            face = tmp.faces.new([verts[i] for i in indices])
            face.material_index = part.slot(sides.get(key) or sides.get(SIDE_GROUPS[key]) or material)
            face.smooth = False
        if bevel:
            self._bevel(tmp, min(bevel, 0.3 * min(hi - lo)), segments)
        self._uv(part, tmp, tmp_uv, floor_run, wall_run, plank)
        self._merge(part, tmp, tmp_uv, matrix)

    def prism(self, part, outline, axis, a0, a1, material, sides: dict | None = None, bevel=0.0, segments=1,
              floor_run="x", wall_run="h", matrix: Matrix | None = None, plank=None):
        """An outline (points (p, q) in the plane across axis) extruded along axis from a0 to a1.

        Planes: axis 'y' -> (x, z); axis 'x' -> (z, y); axis 'z' -> (x, y). sides: 'top' (the a1 cap),
        'bottom' (the a0 cap), 'sides'."""
        part = self.part(part)
        pu, qu = PLANES[axis]
        along = AXES[axis]
        sides = sides or {}
        tmp, tmp_uv = self._scratch()

        def point(p, q, a):
            return pu * p + qu * q + along * a

        bottom = [tmp.verts.new(point(p, q, a0)) for p, q in outline]
        top = [tmp.verts.new(point(p, q, a1)) for p, q in outline]
        area = sum(outline[i][0] * outline[(i + 1) % len(outline)][1] - outline[(i + 1) % len(outline)][0] * outline[i][1]
                   for i in range(len(outline)))
        cap0 = tmp.faces.new(bottom)
        cap0.material_index = part.slot(sides.get("bottom") or material)
        cap1 = tmp.faces.new(top)
        cap1.material_index = part.slot(sides.get("top") or material)
        for cap, sign in ((cap0, -1.0), (cap1, 1.0)):
            cap.normal_update()
            if cap.normal.dot(along) * sign < 0:
                cap.normal_flip()
            cap.smooth = False
        count = len(outline)
        for i in range(count):
            j = (i + 1) % count
            face = tmp.faces.new((bottom[i], bottom[j], top[j], top[i]))
            face.material_index = part.slot(sides.get("sides") or material)
            face.smooth = False
            dp, dq = outline[j][0] - outline[i][0], outline[j][1] - outline[i][1]
            out2 = (dq, -dp) if area > 0 else (-dq, dp)
            out3 = pu * out2[0] + qu * out2[1]
            face.normal_update()
            if face.normal.dot(out3) < 0:
                face.normal_flip()
        if bevel:
            self._bevel(tmp, bevel, segments)
        self._uv(part, tmp, tmp_uv, floor_run, wall_run, plank)
        self._merge(part, tmp, tmp_uv, matrix)

    def board_plank(self, centre: float, width: float, material: str = "nordic_deck"):
        """A random plank of the photograph for one modelled board (see _uv)."""
        planks = self.specs.get(material, {}).get("planks") or 1
        return (centre, width, self.random.randrange(planks), self.random.uniform(0.0, 1.0))

    def beam(self, part, a, b, width, height, material, up=None, bevel=0.0, segments=1, sides=None):
        """A rectangular member from a to b: width across, height along 'up' (made perpendicular); grain along it."""
        a, b = Vector(a), Vector(b)
        direction = b - a
        length = direction.length
        if length < 1e-5:
            return
        up = Vector(up) if up is not None else perpendicular(direction)
        m = frame(a, direction, up)
        self.box(part, (0, -height / 2, -width / 2), (length, height / 2, width / 2), material, sides=sides,
                 bevel=bevel, segments=segments, floor_run="x", wall_run="h", matrix=m)

    def post(self, part, a, b, radius, material, sides=8, caps=True, smooth=True):
        """A round member (n-sided) from a to b; grain along it."""
        part = self.part(part)
        a, b = Vector(a), Vector(b)
        direction = b - a
        length = direction.length
        if length < 1e-5:
            return
        hint = AXES["x"] if abs(direction.normalized().dot(AXES["x"])) < 0.9 else AXES["z"]
        side = direction.cross(hint).normalized()
        m = frame(a, side, direction)  # local X across, local Y along the member
        tmp, tmp_uv = self._scratch()
        ring0, ring1 = [], []
        for k in range(sides):
            angle = 2 * math.pi * k / sides
            x, z = radius * math.cos(angle), radius * math.sin(angle)
            ring0.append(tmp.verts.new((x, 0.0, z)))
            ring1.append(tmp.verts.new((x, length, z)))
        slot = part.slot(material)
        for k in range(sides):
            j = (k + 1) % sides
            face = tmp.faces.new((ring0[k], ring1[k], ring1[j], ring0[j]))
            face.normal_update()
            mid = (ring0[k].co + ring0[j].co) / 2
            if face.normal.dot(Vector((mid.x, 0, mid.z))) < 0:
                face.normal_flip()
            face.material_index = slot
            face.smooth = smooth
        if caps:
            for ring, sign in ((ring0, -1), (ring1, 1)):
                cap = tmp.faces.new(ring)
                cap.normal_update()
                if cap.normal.y * sign < 0:
                    cap.normal_flip()
                cap.material_index = slot
                cap.smooth = False
        # Round surfaces: u around the circumference, v along the member (grain along it).
        spec = self.specs.get(material, {})
        tile = spec.get("tile") or 1.0
        for face in tmp.faces:
            for loop in face.loops:
                co = loop.vert.co
                around = math.atan2(co.z, co.x) * radius
                u, v = (around, co.y) if spec.get("grain") == "v" else (co.y, around)
                loop[tmp_uv].uv = (u / tile, v / tile)
        self._merge(part, tmp, tmp_uv, m)

    def quad(self, part, corners, material, uvs=None, floor_run="x", wall_run="h"):
        """One single-sided face through four points (wound so its normal is (c1-c0) x (c2-c0))."""
        part = self.part(part)
        tmp, tmp_uv = self._scratch()
        face = tmp.faces.new([tmp.verts.new(Vector(c)) for c in corners])
        face.material_index = part.slot(material)
        face.smooth = False
        if uvs is None:
            self._uv(part, tmp, tmp_uv, floor_run, wall_run)
        else:
            for loop, uv in zip(face.loops, uvs):
                loop[tmp_uv].uv = uv
        self._merge(part, tmp, tmp_uv)

    def disc(self, part, centre, normal, radius, material, sides=8):
        """A flat n-gon facing along normal (a decal: tie holes). A material with `radial_uv` (materials.json) gets
        UVs round the disc's centre instead of the box projection."""
        part = self.part(part)
        normal = Vector(normal).normalized()
        hint = AXES["y"] if abs(normal.y) < 0.9 else AXES["x"]
        x = hint.cross(normal).normalized()
        y = normal.cross(x)
        tmp, tmp_uv = self._scratch()
        verts = [tmp.verts.new(Vector(centre) + (x * math.cos(2 * math.pi * k / sides) + y * math.sin(2 * math.pi * k / sides)) * radius)
                 for k in range(sides)]
        face = tmp.faces.new(verts)
        face.normal_update()
        if face.normal.dot(normal) < 0:
            face.normal_flip()
        face.material_index = part.slot(material)
        if self.specs.get(material, {}).get("radial_uv"):
            # Its own UVs, round its centre (0.5, 0.5) out to its rim: a shader draws the recess from them.
            for loop, k in zip(face.loops, range(sides)):
                angle = 2 * math.pi * k / sides
                loop[tmp_uv].uv = (0.5 + 0.5 * math.cos(angle), 0.5 + 0.5 * math.sin(angle))
        else:
            self._uv(part, tmp, tmp_uv)
        self._merge(part, tmp, tmp_uv)

    # ---- assemblies --------------------------------------------------------------------------------------

    def wall(self, part, axis, c0, c1, u0, u1, y0, y1, material, openings=(), bevel=0.02, sides=None, wall_run="h"):
        """A wall slab between planes c0..c1 across axis ('x' or 'z'), spanning u0..u1 along it and y0..y1 up,
        with rectangular openings (ou0, ou1, oy0, oy1) cut through. Pieces: full-height piers between openings,
        then sills and lintels."""
        cuts = sorted({u0, u1, *[o[0] for o in openings], *[o[1] for o in openings]})
        cuts = [u for u in cuts if u0 <= u <= u1]
        for a, b in zip(cuts, cuts[1:]):
            if b - a < 1e-4:
                continue
            mid = (a + b) / 2
            blocking = sorted((o[2], o[3]) for o in openings if o[0] <= mid <= o[1])
            spans, low = [], y0
            for oy0, oy1 in blocking:
                if oy0 > low:
                    spans.append((low, oy0))
                low = max(low, oy1)
            if low < y1:
                spans.append((low, y1))
            for s0, s1 in spans:
                if s1 - s0 < 1e-4:
                    continue
                if axis == "z":
                    lo, hi = (a, s0, c0), (b, s1, c1)
                else:
                    lo, hi = (c0, s0, a), (c1, s1, b)
                self.box(part, lo, hi, material, sides=sides, bevel=bevel, wall_run=wall_run)

    def glazing(self, glass_part, frame_part, axis, c, u0, u1, y0, y1, mullions=(), transoms=(), openings=(),
                frame_w=0.06, frame_d=0.12, sill=0.05, head=0.05, jambs=True):
        """A floor-to-ceiling glass wall in the plane axis = c ('z': along x; 'x': along z) from u0 to u1 and
        y0 to y1: black steel sill, head, jambs and mullions (at the given u), transoms (at the given y, skipped
        over openings), one glass quad per pane, and doorway openings (ou0, ou1) left clear to the head."""
        steel = "nordic_steel_black"

        def member(ua, ub, ya, yb, depth=frame_d):
            if axis == "z":
                self.box(frame_part, (ua, ya, c - depth / 2), (ub, yb, c + depth / 2), steel, bevel=0.004, segments=1)
            else:
                self.box(frame_part, (c - depth / 2, ya, ua), (c + depth / 2, yb, ub), steel, bevel=0.004, segments=1)

        def in_opening(u):
            return any(o[0] - 1e-4 <= u <= o[1] + 1e-4 for o in openings)

        member(u0, u1, y0, y0 + sill)
        member(u0, u1, y1 - head, y1)
        posts = sorted(set(([u0 + frame_w / 2, u1 - frame_w / 2] if jambs else []) + list(mullions)
                           + [o[0] - frame_w / 2 for o in openings] + [o[1] + frame_w / 2 for o in openings]))
        for u in posts:
            member(u - frame_w / 2, u + frame_w / 2, y0 + sill, y1 - head)
        edges = sorted(set([u0, u1] + [p - frame_w / 2 for p in posts] + [p + frame_w / 2 for p in posts]))
        panes = []
        for a, b in zip(edges, edges[1:]):
            if b - a < 0.02 or in_opening((a + b) / 2) or any(p - frame_w / 2 - 1e-4 <= (a + b) / 2 <= p + frame_w / 2 + 1e-4 for p in posts):
                continue
            panes.append((a, b))
        for a, b in panes:
            levels = [y0 + sill] + [t for t in transoms] + [y1 - head]
            for t in transoms:
                member(a, b, t - frame_w / 2, t + frame_w / 2)
            for ya, yb in zip(levels, levels[1:]):
                ya2 = ya + (frame_w / 2 if ya in transoms else 0)
                yb2 = yb - (frame_w / 2 if yb in transoms else 0)
                if axis == "z":
                    corners = ((a, ya2, c), (b, ya2, c), (b, yb2, c), (a, yb2, c))
                else:
                    corners = ((c, ya2, b), (c, ya2, a), (c, yb2, a), (c, yb2, b))
                self.quad(glass_part, corners, "nordic_glass", uvs=((0, 0), (1, 0), (1, 1), (0, 1)))
        # Doorways keep a transom over them if there is one, so the head line runs through, glazed above it.
        for o in openings:
            for t in transoms:
                member(o[0], o[1], t - frame_w / 2, t + frame_w / 2)
            if transoms:
                ya, yb = max(transoms) + frame_w / 2, y1 - head
                if axis == "z":
                    corners = ((o[0], ya, c), (o[1], ya, c), (o[1], yb, c), (o[0], yb, c))
                else:
                    corners = ((c, ya, o[1]), (c, ya, o[0]), (c, yb, o[0]), (c, yb, o[1]))
                self.quad(glass_part, corners, "nordic_glass", uvs=((0, 0), (1, 0), (1, 1), (0, 1)))

    def boards(self, part, x0, x1, z0, z1, top, along="x", width=0.14, gap=0.008, thick=0.032,
               lengths=(2.4, 4.8), material="nordic_deck", bevel=0.0, stagger=True):
        """Deck boards over a rectangle, running along 'x' or 'z', in random lengths with hairline end gaps
        (staggered row to row unless stagger is False); their tops at y = top."""
        across0, across1 = (z0, z1) if along == "x" else (x0, x1)
        run0, run1 = (x0, x1) if along == "x" else (z0, z1)
        pitch = width + gap
        rows = max(1, int(round((across1 - across0) / pitch)))
        pitch = (across1 - across0) / rows
        for r in range(rows):
            c0 = across0 + r * pitch + gap / 2
            c1 = c0 + pitch - gap
            start = run0
            first = True
            while start < run1 - 1e-3:
                piece = self.random.uniform(*lengths) * (self.random.uniform(0.3, 1.0) if first and stagger else 1.0)
                end = min(run1, start + piece)
                if run1 - end < 0.6:
                    end = run1
                a, b = start, end - (0.004 if end < run1 else 0.0)
                if along == "x":
                    lo, hi = (a, top - thick, c0), (b, top, c1)
                else:
                    lo, hi = (c0, top - thick, a), (c1, top, b)
                self.box(part, lo, hi, material, bevel=bevel, segments=1, floor_run=along, wall_run="h",
                         skip=("-y",), plank=self.board_plank((c0 + c1) / 2, c1 - c0, material))
                start = end
                first = False

    def battens(self, part, axis, c, sign, u0, u1, y0, y1, spacing=0.3, width=0.045, depth=0.025,
                material="nordic_timber_black"):
        """Upright battens over cladding on the face axis = c (pointing to sign), board-on-board."""
        count = max(1, int((u1 - u0) / spacing))
        step = (u1 - u0) / count
        for k in range(count + 1):
            u = u0 + k * step
            ua, ub = max(u0, u - width / 2), min(u1, u + width / 2)
            if axis == "z":
                lo, hi = (ua, y0, c), (ub, y1, c + sign * depth)
            else:
                lo, hi = (c, y0, ua), (c + sign * depth, y1, ub)
            self.box(part, lo, hi, material, bevel=0.006, segments=1, wall_run="v")

    def ties(self, part, axis, c, sign, u0, u1, y0, y1, du=0.9, dv=0.6, avoid=(), radius=0.022):
        """Form-tie holes: discs a hair proud of a concrete face axis = c (facing sign), on a grid, avoiding
        rectangles (ua, ub, ya, yb). Their material (nordic_tie) is drawn as a cone recessed into the wall, its plug
        dark at the bottom (shaders/nordic_tie.gdshader), from the disc's radial UVs."""
        normal = AXES[axis] * sign
        nu = max(1, int((u1 - u0) / du))
        nv = max(1, int((y1 - y0) / dv))
        su, sv = (u1 - u0) / nu, (y1 - y0) / nv
        for i in range(nu):
            u = u0 + (i + 0.5) * su
            for j in range(nv):
                y = y0 + (j + 0.5) * sv
                if any(a - 0.05 <= u <= b + 0.05 and ya - 0.05 <= y <= yb + 0.05 for a, b, ya, yb in avoid):
                    continue
                centre = v3(u, y, c + sign * 0.002) if axis == "z" else v3(c + sign * 0.002, y, u)
                self.disc(part, centre, normal, radius, "nordic_tie", sides=12)

    def steps(self, part, axis, sign, u0, u1, edge, y_top, y_bottom, risers, tread, material, bevel=0.012,
              base=0.15, collider=True):
        """Solid steps down from a platform: its edge at `edge` along axis ('x' or 'z'), the flight going out
        towards sign, spanning u0..u1 across, from y_top to y_bottom in `risers` equal risers (risers - 1
        treads; the last riser lands on the ground). Each block reaches `base` below the foot. Adds a ramp
        collider along the nosings (DECISIONS 63: no steeper than 37 degrees). Returns the foot's position
        along axis."""
        rise = (y_top - y_bottom) / risers
        for k in range(1, risers):
            a, b = edge + sign * (k - 1) * tread, edge + sign * k * tread
            y = y_top - k * rise
            if axis == "z":
                lo, hi = (u0, y_bottom - base, min(a, b)), (u1, y, max(a, b))
            else:
                lo, hi = (min(a, b), y_bottom - base, u0), (max(a, b), y, u1)
            self.box(part, lo, hi, material, bevel=bevel, segments=1, floor_run="x" if axis == "z" else "z")
        foot = edge + sign * (risers - 1) * tread
        if collider:
            mid = (u0 + u1) / 2
            if axis == "z":
                a, b = v3(mid, y_bottom, foot), v3(mid, y_top, edge)
            else:
                a, b = v3(foot, y_bottom, mid), v3(edge, y_top, mid)
            self.collide_ramp(a, b, u1 - u0)
        return foot

    # ---- colliders and markers ---------------------------------------------------------------------------

    def collide(self, lo, hi, name="Collision"):
        """A box in the collision part (Godot makes it a StaticBody3D with a trimesh shape)."""
        self.box(f"{name}-colonly", lo, hi, None, bevel=0)

    def collide_ramp(self, a, b, width, thickness=0.2, name="Collision"):
        """A ramp collider whose top surface runs from a to b (stair nosing line), width across."""
        a, b = Vector(a), Vector(b)
        direction = b - a
        up = AXES["y"]
        m = frame(a, direction, up)
        self.box(f"{name}-colonly", (0, -thickness, -width / 2), (direction.length, 0, width / 2), None, bevel=0, matrix=m)

    def collide_beam(self, a, b, width, height, name="Collision"):
        """A collider member from a to b (a rail, a wall run on a slope): height up, width across."""
        a, b = Vector(a), Vector(b)
        m = frame(a, b - a, AXES["y"])
        self.box(f"{name}-colonly", (0, -height / 2, -width / 2), ((b - a).length, height / 2, width / 2), None,
                 bevel=0, matrix=m)

    def marker(self, name: str, position, yaw: float = 0.0):
        """An empty at a Godot position, turned yaw radians about Y (0: facing -Z)."""
        self.markers.append((name, Vector(position), yaw))

    # ---- output ------------------------------------------------------------------------------------------

    def material(self, name: str) -> bpy.types.Material:
        """The plain glTF material: factors only (what the .glb carries)."""
        found = bpy.data.materials.get(name)
        if found:
            return found
        spec = self.specs[name]
        material = bpy.data.materials.new(name)
        material.use_nodes = True
        bsdf = material.node_tree.nodes.get("Principled BSDF")
        color = hex_linear(spec["color"])
        alpha = spec.get("alpha", 1.0)
        bsdf.inputs["Base Color"].default_value = (*color, 1.0)
        bsdf.inputs["Roughness"].default_value = spec.get("roughness", 0.8)
        bsdf.inputs["Metallic"].default_value = spec.get("metallic", 0.0)
        if spec.get("emission"):
            bsdf.inputs["Emission Color"].default_value = (*hex_linear(spec["emission"]), 1.0)
            bsdf.inputs["Emission Strength"].default_value = spec.get("emission_strength", 1.0)
        if alpha < 1.0:
            bsdf.inputs["Alpha"].default_value = alpha
            if hasattr(material, "surface_render_method"):
                material.surface_render_method = "BLENDED"
            if hasattr(material, "blend_method"):
                try:
                    material.blend_method = "BLEND"
                except (TypeError, AttributeError):
                    pass
        material.use_backface_culling = not spec.get("double_sided", False)
        material.diffuse_color = (*color, alpha)
        return material

    def build(self) -> list[bpy.types.Object]:
        """Turns the parts into Blender objects (Z up) and the markers into empties."""
        scene = bpy.context.scene
        objects = []
        for part in self.parts.values():
            bm = part.bm
            if not bm.faces:
                continue
            bmesh.ops.transform(bm, matrix=GODOT_TO_BLENDER, verts=list(bm.verts))
            bm.normal_update()
            mesh = bpy.data.meshes.new(part.name)
            bm.to_mesh(mesh)
            bm.free()
            for name in part.materials:
                mesh.materials.append(self.material(name))
            mesh.validate()
            obj = bpy.data.objects.new(part.name, mesh)
            scene.collection.objects.link(obj)
            objects.append(obj)
        for name, position, yaw in self.markers:
            empty = bpy.data.objects.new(name, None)
            empty.empty_display_type = "PLAIN_AXES"
            empty.empty_display_size = 0.3
            empty.location = (GODOT_TO_BLENDER @ position.to_4d()).to_3d()
            empty.rotation_euler = (0.0, 0.0, yaw)
            scene.collection.objects.link(empty)
            objects.append(empty)
        self.objects = objects
        return objects

    def stats(self) -> dict:
        """Triangles per node, the total, and the visible bounds in Godot space."""
        result, total = {}, 0
        lo = Vector((1e9, 1e9, 1e9))
        hi = -lo
        inverse = GODOT_TO_BLENDER.inverted()
        for obj in self.objects:
            if obj.type != "MESH":
                continue
            mesh = obj.data
            tris = sum(len(p.vertices) - 2 for p in mesh.polygons)
            result[obj.name] = tris
            if obj.name.endswith("-colonly"):
                continue
            total += tris
            for vert in mesh.vertices:
                g = inverse @ (obj.matrix_world @ vert.co)
                lo = Vector(map(min, lo, g))
                hi = Vector(map(max, hi, g))
        return {"triangles": total, "nodes": result,
                "min": [round(c, 3) for c in lo], "max": [round(c, 3) for c in hi]}

    def export(self, path: Path):
        path.parent.mkdir(parents=True, exist_ok=True)
        bpy.ops.object.select_all(action="DESELECT")
        for obj in self.objects:
            obj.select_set(True)
        bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True, export_yup=True,
                                  export_apply=True, export_image_format="NONE", export_texcoords=True,
                                  export_normals=True, export_tangents=False, export_materials="EXPORT",
                                  export_extras=False, export_lights=False, export_cameras=False,
                                  export_vertex_color="NONE", export_attributes=False)

    # ---- the photographs, for previews ---------------------------------------------------------------------

    def texture_materials(self) -> list[str]:
        """Swaps each textured material's plain factors for its photograph (diffuse x tint, normal, roughness
        from the ARM map), as Godot does. Returns the textures that were missing."""
        section = json.loads(MANIFEST.read_text(encoding="utf-8"))["polyhaven"]
        # A texture fetched as a 3D texture (`mipmapped`) is used at that resolution.
        manifest = {**section["textures"], **section.get("mipmapped", {})}
        missing = []
        for material in bpy.data.materials:
            spec = self.specs.get(material.name)
            if not spec or not spec.get("texture"):
                continue
            texture = spec["texture"]
            resolution = manifest.get(texture, "2k")
            folder = TEXTURES / texture
            files = {key: folder / f"{texture}_{key}_{resolution}.jpg" for key in ("diff", "nor_gl", "arm")}
            if not files["diff"].exists():
                missing.append(texture)
                continue
            tree = material.node_tree
            nodes, links = tree.nodes, tree.links
            bsdf = nodes.get("Principled BSDF")

            def image(key, color):
                node = nodes.new("ShaderNodeTexImage")
                node.image = bpy.data.images.load(str(files[key]), check_existing=True)
                node.image.colorspace_settings.name = "sRGB" if color else "Non-Color"
                return node

            diff = image("diff", True)
            tint = nodes.new("ShaderNodeMix")
            tint.data_type = "RGBA"
            tint.blend_type = "MULTIPLY"
            tint.inputs["Factor"].default_value = 1.0
            tint_color = [srgb_to_linear(c) if c <= 1.0 else ((c + 0.055) / 1.055) ** 2.4 for c in spec.get("tint", [1, 1, 1])]
            tint.inputs[7].default_value = (*tint_color, 1.0)
            links.new(diff.outputs["Color"], tint.inputs[6])
            links.new(tint.outputs[2], bsdf.inputs["Base Color"])
            if files["arm"].exists():
                arm = image("arm", False)
                split = nodes.new("ShaderNodeSeparateColor")
                links.new(arm.outputs["Color"], split.inputs["Color"])
                rough = nodes.new("ShaderNodeMath")
                rough.operation = "MULTIPLY"
                rough.inputs[1].default_value = spec.get("texture_roughness", 1.0)
                links.new(split.outputs["Green"], rough.inputs[0])
                links.new(rough.outputs["Value"], bsdf.inputs["Roughness"])
            if files["nor_gl"].exists():
                nor = image("nor_gl", False)
                normal = nodes.new("ShaderNodeNormalMap")
                links.new(nor.outputs["Color"], normal.inputs["Color"])
                links.new(normal.outputs["Normal"], bsdf.inputs["Normal"])
        return missing
