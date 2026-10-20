"""Mesh building for the Nordic cast: one accumulator per body, shapes go in, one skinned mesh comes out.

Every vertex carries its bone weights ({bone: weight}); every face its material and per-corner UVs (metres, so
fabric and grain tile at a real scale). Shapes are built in the stance, in armature (Blender) coordinates.

  * `loft`: rings of superellipses along an axis (limbs, torso shells, the head with its seam).
  * `sheet`: a grid of points given row by row, made into cloth with a thickness and closed edges.
  * `ellipsoid`, `capsule`, `box`: the small parts.
"""
import math
from mathutils import Vector

TAU = math.tau


def smoothstep(a, b, x):
    if a == b:
        return 0.0 if x < a else 1.0
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3.0 - 2.0 * t)


def lerp(a, b, t):
    return a + (b - a) * t


def table(rows, x):
    """Rows of a table (first column the key, ascending; the rest channels), blended smoothly at `x` (Catmull-Rom)."""
    if x <= rows[0][0]:
        return list(rows[0][1:])
    if x >= rows[-1][0]:
        return list(rows[-1][1:])
    i = 0
    while i < len(rows) - 2 and x > rows[i + 1][0]:
        i += 1
    a, b = rows[i], rows[i + 1]
    pre, post = rows[max(i - 1, 0)], rows[min(i + 2, len(rows) - 1)]
    t = (x - a[0]) / (b[0] - a[0])
    out = []
    for c in range(1, len(a)):
        p0, p1, p2, p3 = pre[c], a[c], b[c], post[c]
        t2, t3 = t * t, t * t * t
        out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
    return out


def superellipse(theta, n):
    """Unit superellipse point: (across, front) for an angle measured from the front toward the side."""
    s, c = math.sin(theta), math.cos(theta)
    e = 2.0 / n
    return (math.copysign(abs(s) ** e, s), math.copysign(abs(c) ** e, c))


def ring_angles(count, seam=None):
    """`count` angles round a ring from the front. With `seam` = (inner, outer) half-widths in radians, the front
    gets four extra angles so a groove can be cut there sharply."""
    angles = [TAU * k / count for k in range(count)]
    if seam:
        inner, outer = seam
        angles = [a for a in angles if outer * 1.6 < a < TAU - outer * 1.6]
        angles += [0.0, inner, outer, TAU - outer, TAU - inner]
        angles.sort()
    return angles


def normalize_weights(weights):
    total = sum(weights.values())
    if total <= 0:
        return weights
    kept = sorted(weights.items(), key=lambda kv: -kv[1])[:4]
    total = sum(w for _, w in kept)
    return {b: w / total for b, w in kept if w / total > 0.002}


def mix(a, b, t):
    """Blend two weight dicts."""
    if t <= 0.001:
        return dict(a)
    if t >= 0.999:
        return dict(b)
    out = {}
    for k, w in a.items():
        out[k] = out.get(k, 0.0) + w * (1.0 - t)
    for k, w in b.items():
        out[k] = out.get(k, 0.0) + w * t
    return out


def along_chain(joints, bones, point, blend=0.06):
    """Weights down a chain of joints (say upper arm, forearm, hand) by where `point` falls along it, softened
    over `blend` metres either side of each joint (the same rule as scripts/characters/rig.gd `along`)."""
    best, best_at, travelled = float("inf"), 0.0, 0.0
    marks = [0.0]
    for k in range(len(joints) - 1):
        edge = joints[k + 1] - joints[k]
        length = edge.length
        t = 0.0
        if length > 1e-4:
            t = min(1.0, max(0.0, (point - joints[k]).dot(edge) / (length * length)))
        gap = (joints[k] + edge * t - point).length
        if gap < best:
            best, best_at = gap, travelled + t * length
        travelled += length
        marks.append(travelled)
    result = {}
    previous = 1.0
    for k, bone in enumerate(bones):
        upto = 0.0
        if k < len(bones) - 1:
            upto = smoothstep(-blend, blend, best_at - marks[k + 1])
        w = previous * (1.0 - upto)
        if w > 0.001:
            result[bone] = result.get(bone, 0.0) + w
        previous *= upto
    return result


class Path:
    """A curved axis for `Mesh.shell`: a smooth curve through points with a front direction at each, measured in
    metres from `zero` (a point index). Beyond the ends it runs straight on. `frame(s)` = (origin, along, front, side)."""

    def __init__(self, points, fronts, zero=0, samples=24):
        self.points = [Vector(p) for p in points]
        self.fronts = [Vector(f) for f in fronts]
        dense, dense_front = [], []
        n = len(self.points)
        for k in range(n - 1):
            p0, p1 = self.points[max(k - 1, 0)], self.points[k]
            p2, p3 = self.points[k + 1], self.points[min(k + 2, n - 1)]
            for i in range(samples):
                t = i / samples
                t2, t3 = t * t, t * t * t
                dense.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2
                                    + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
                dense_front.append(self.fronts[k].lerp(self.fronts[k + 1], t))
        dense.append(self.points[-1])
        dense_front.append(self.fronts[-1])
        self.dense = dense
        self.dense_front = dense_front
        self.marks = [0.0]
        for k in range(1, len(dense)):
            self.marks.append(self.marks[-1] + (dense[k] - dense[k - 1]).length)
        offset = self.marks[zero * samples]
        self.marks = [m - offset for m in self.marks]

    @classmethod
    def straight(cls, origin, along, front, side):
        path = cls.__new__(cls)
        path.fixed = (Vector(origin), Vector(along), Vector(front), Vector(side))
        return path

    def handedness(self):
        o, along, front, side = self.frame(0.0)
        return 1.0 if along.cross(front).dot(side) >= 0 else -1.0

    def frame(self, s):
        if hasattr(self, "fixed"):
            o, along, front, side = self.fixed
            return o + along * s, along, front, side
        marks, dense = self.marks, self.dense
        if s <= marks[0]:
            along = (dense[1] - dense[0]).normalized()
            o = dense[0] + along * (s - marks[0])
            f = self.dense_front[0]
        elif s >= marks[-1]:
            along = (dense[-1] - dense[-2]).normalized()
            o = dense[-1] + along * (s - marks[-1])
            f = self.dense_front[-1]
        else:
            k = 0
            lo, hi = 0, len(marks) - 1
            while hi - lo > 1:
                mid = (lo + hi) // 2
                if marks[mid] <= s:
                    lo = mid
                else:
                    hi = mid
            k = lo
            t = (s - marks[k]) / max(1e-9, marks[k + 1] - marks[k])
            o = dense[k].lerp(dense[k + 1], t)
            a0 = (dense[min(k + 1, len(dense) - 1)] - dense[max(k - 1, 0)]).normalized()
            a1 = (dense[min(k + 2, len(dense) - 1)] - dense[k]).normalized()
            along = a0.lerp(a1, t).normalized()
            f = self.dense_front[k].lerp(self.dense_front[k + 1], t)
        front = (f - along * f.dot(along)).normalized()
        side = along.cross(front).normalized()
        return o, along, front, side


class Mesh:
    def __init__(self):
        self.verts = []
        self.weights = []
        self.faces = []
        self.face_mat = []
        self.face_uv = []
        self.materials = []
        self.flat = []
        # A per-vertex shade multiplied into the baked occlusion: panel lines, wear.
        self.tint = []

    def material(self, name):
        if name not in self.materials:
            self.materials.append(name)
        return self.materials.index(name)

    def vert(self, co, weights, tint=1.0):
        self.verts.append(Vector(co))
        self.weights.append(normalize_weights(dict(weights)))
        self.tint.append(tint)
        return len(self.verts) - 1

    def face(self, idx, material, uvs=None, flat=False):
        self.faces.append(tuple(idx))
        self.face_mat.append(self.material(material))
        self.face_uv.append(uvs or [(0.0, 0.0)] * len(idx))
        self.flat.append(flat)

    def triangles(self):
        return sum(len(f) - 2 for f in self.faces)

    # ---- shapes -----------------------------------------------------------------------------

    def loft(self, frame, sections, material, weights, angles=24, cap=(True, True), material_at=None, dent=None,
             flip=False):
        """Rings along `frame` = (origin, along, front, side). `sections` is a list of rows
        (s, front offset, side offset, radius front, radius back, radius side, exponent), `s` in metres along the axis.
        `angles` is a count or a list (0 = front, then toward +side). `weights` a dict or a callable(point).
        `material_at(theta, s)` picks a face's material; `dent(theta, s)` pushes a vertex in (metres)."""
        origin, along, front, side = frame
        # Faces are wound for a right-handed frame (side = along x front); a left-handed one turns them inside out.
        if along.cross(front).dot(side) < 0:
            flip = not flip
        if isinstance(angles, int):
            angles = ring_angles(angles)
        n = len(angles)
        rings = []
        uvs_v = []
        for row in sections:
            s, cf, cs, rf, rb, rs, ex = row
            ring = []
            perimeter = 0.0
            last = None
            for theta in angles:
                ax, az = superellipse(theta, ex)
                r_front = rf if az >= 0 else rb
                d = dent(theta, s) if dent else 0.0
                p = origin + along * s + front * (cf + az * max(0.0, r_front - d)) + side * (cs + ax * max(0.0, rs - d))
                ring.append(p)
                if last is not None:
                    perimeter += (p - last).length
                last = p
            perimeter += (ring[0] - ring[-1]).length
            ids = [self.vert(p, weights(p) if callable(weights) else weights) for p in ring]
            rings.append((ids, perimeter, s))
            uvs_v.append(s)
        for k in range(len(rings) - 1):
            a, pa, sa = rings[k]
            b, pb, sb = rings[k + 1]
            per = 0.5 * (pa + pb)
            for j in range(n):
                j2 = (j + 1) % n
                t0 = angles[j]
                t1 = angles[j2] if j2 else TAU
                quad = [a[j], a[j2], b[j2], b[j]]
                uv = [(t0 / TAU * per, sa), (t1 / TAU * per, sa), (t1 / TAU * per, sb), (t0 / TAU * per, sb)]
                if flip:
                    quad.reverse()
                    uv.reverse()
                m = material_at(0.5 * (t0 + t1), 0.5 * (sa + sb)) if material_at else material
                self.face(quad, m, uv)
        # Caps: a pole a little beyond each end ring.
        for end, (enabled, k, direction) in enumerate(((cap[0], 0, -1.0), (cap[1], len(rings) - 1, 1.0))):
            if not enabled:
                continue
            ids, per, s = rings[k]
            centre = Vector((0, 0, 0))
            for i in ids:
                centre += self.verts[i]
            centre /= len(ids)
            pole_w = weights(centre) if callable(weights) else weights
            pole = self.vert(centre, pole_w)
            for j in range(n):
                j2 = (j + 1) % n
                tri = [ids[j], ids[j2], pole]
                uv = [(angles[j] / TAU * per, s), ((angles[j2] if j2 else TAU) / TAU * per, s), (0.5 * per, s + 0.05 * direction)]
                if (end == 1) == flip:
                    tri.reverse()
                    uv.reverse()
                m = material_at(angles[j], s) if material_at else material
                self.face(tri, m, uv)
        return rings

    def shell(self, path, stations, angles, profile, material, weights, cap=(True, True), material_at=None,
              dent=None, shade=None, warps=(), grooves=(), meridians=(), flip=False, lip=None):
        """A refined loft: rings round `path` (a Path, or a fixed frame (origin, along, front, side) for a straight
        axis) at the base stations `stations` (metres along it). `profile(s)` gives the ring at s as
        (front offset, side offset, radius front, radius back, radius toward +side, radius toward -side, exponent).

        * `warps`: (s0, h(theta), reach): the ring at base station s0 is moved to s0 + h(theta), the rings within
          `reach` of it following less and less, so a groove or an edge there runs along a curve (a leg line, the
          arch under the ribs). With reach < 0 only the rings above s0 follow (an edge at the bottom of a shell);
          with reach > 0 and s0 the last station, only those below.
        * `grooves`: (s0, width, depth, tint): a panel line round the ring at base station s0 (following its warp),
          cut `depth` in, its floor shaded by `tint` (the vertex colour).
        * `meridians`: (theta0, half_angle, depth, s_lo, s_hi, tint): a panel line along the shell at an angle.
        * `lip`: (depth, length, (bottom, top)): those ends roll in by `depth` over their last `length` metres (a
          quarter round), like the edge of a thick shell.
        `dent(theta, s, sb)` pushes a vertex in (metres; negative pushes out), `shade(theta, s, sb)` multiplies its
        tint, `material_at(theta, s, sb)` picks a face's material (s the warped station, sb the base one)."""
        if isinstance(path, tuple):
            fixed = path
            path = Path.straight(*fixed)
        if isinstance(angles, int):
            angles = [TAU * k / angles for k in range(angles)]
        angles = list(angles)
        for theta0, half, depth, s_lo, s_hi, tint in meridians:
            for a in (theta0 - half * 2.2, theta0 - half, theta0, theta0 + half, theta0 + half * 2.2):
                angles.append(a % TAU)
        angles = sorted(set(round(a, 6) for a in angles))
        # Drop base angles crowding a meridian's cut.
        cuts = []
        for theta0, half, *_ in meridians:
            cuts += [(theta0 - half * 2.2) % TAU, (theta0 - half) % TAU, theta0 % TAU, (theta0 + half) % TAU,
                     (theta0 + half * 2.2) % TAU]
        keep = []
        for a in angles:
            near = [c for c in cuts if min(abs(a - c), TAU - abs(a - c)) < 1e-5]
            if near or all(min(abs(a - c), TAU - abs(a - c)) > 0.6 * (TAU / max(8, len(angles))) for c in cuts):
                keep.append(a)
        angles = keep
        n = len(angles)
        stations = list(stations)
        for s0, width, depth, tint in grooves:
            stations += [s0 - width * 1.1, s0 - width * 0.5, s0, s0 + width * 0.5, s0 + width * 1.1]
        stations = sorted(set(round(x, 6) for x in stations))
        # Drop base stations crowding a groove's cut.
        cut_s = [(s0, width) for s0, width, _, _ in grooves]
        kept = []
        for x in stations:
            crowd = False
            for s0, width in cut_s:
                exact = min(abs(x - y) for y in (s0 - width * 1.1, s0 - width * 0.5, s0, s0 + width * 0.5, s0 + width * 1.1))
                if exact > 1e-7 and abs(x - s0) < width * 2.2:
                    crowd = True
            if not crowd:
                kept.append(x)
        stations = kept
        lo_s, hi_s = stations[0], stations[-1]

        def warped(theta, sb):
            s = sb
            for s0, h, reach in warps:
                if reach < 0:
                    f = 1.0 - smoothstep(s0, s0 - reach, sb) if sb >= s0 - 1e-9 else 1.0
                elif reach > 0 and abs(s0 - hi_s) < 1e-6:
                    f = 1.0 - smoothstep(s0, s0 - reach, sb) if sb <= s0 + 1e-9 else 1.0
                else:
                    f = 1.0 - smoothstep(0.0, abs(reach), abs(sb - s0))
                if f > 0:
                    s += h(theta) * f
            return s

        def groove_depth(theta, sb):
            depth, tint = 0.0, 1.0
            for s0, width, d, t in grooves:
                if abs(sb - s0) <= width * 0.5 + 1e-7:
                    depth = max(depth, d)
                    tint = min(tint, t)
                elif abs(sb - s0) <= width * 1.1 + 1e-7:
                    tint = min(tint, lerp(t, 1.0, 0.55))
            for theta0, half, d, s_lo, s_hi, t in meridians:
                da = min(abs(theta - theta0) % TAU, TAU - abs(theta - theta0) % TAU)
                if s_lo <= sb <= s_hi:
                    if da <= half + 1e-6:
                        depth = max(depth, d)
                        tint = min(tint, t)
                    elif da <= half * 2.2 + 1e-6:
                        tint = min(tint, lerp(t, 1.0, 0.55))
            return depth, tint

        frame_cache = {}
        rings = []
        for sb in stations:
            ring = []
            perimeter = 0.0
            last = None
            ss = []
            for theta in angles:
                s = warped(theta, sb)
                ss.append(s)
                key = round(s, 5)
                if key not in frame_cache:
                    frame_cache[key] = (path.frame(s), profile(s))
                (o, along, front, side), (cf, cs, rf, rb, rsp, rsn, ex) = frame_cache[key]
                ax, az = superellipse(theta, ex)
                d, t = groove_depth(theta, sb)
                if dent:
                    d += dent(theta, s, sb)
                if lip:
                    depth, length, ends = lip
                    roll = 0.0
                    if ends[0]:
                        roll = max(roll, 1.0 - (sb - lo_s) / length if sb < lo_s + length else 0.0)
                    if ends[1]:
                        roll = max(roll, 1.0 - (hi_s - sb) / length if sb > hi_s - length else 0.0)
                    d += depth * (1.0 - math.sqrt(max(0.0, 1.0 - roll * roll)))
                if shade:
                    t *= shade(theta, s, sb)
                r_front = rf if az >= 0 else rb
                r_side = rsp if ax >= 0 else rsn
                p = o + front * (cf + az * max(0.0, r_front - d)) + side * (cs + ax * max(0.0, r_side - d))
                ring.append((p, t))
                if last is not None:
                    perimeter += (p - last).length
                last = p
            perimeter += (ring[0][0] - ring[-1][0]).length
            ids = [self.vert(p, weights(p) if callable(weights) else weights, t) for p, t in ring]
            rings.append((ids, perimeter, sb, ss))
        handed = path.handedness()
        if handed < 0:
            flip = not flip
        for k in range(len(rings) - 1):
            a, pa, sa, ssa = rings[k]
            b, pb, sb_, ssb = rings[k + 1]
            per = 0.5 * (pa + pb)
            for j in range(n):
                j2 = (j + 1) % n
                t0 = angles[j]
                t1 = angles[j2] if j2 else TAU
                quad = [a[j], a[j2], b[j2], b[j]]
                uv = [(t0 / TAU * per, ssa[j]), (t1 / TAU * per, ssa[j2]), (t1 / TAU * per, ssb[j2]), (t0 / TAU * per, ssb[j])]
                if flip:
                    quad.reverse()
                    uv.reverse()
                tm = 0.5 * (t0 + t1)
                m = material_at(tm, 0.25 * (ssa[j] + ssa[j2] + ssb[j] + ssb[j2]), 0.5 * (sa + sb_)) if material_at else material
                self.face(quad, m, uv)
        for end, (enabled, k, direction) in enumerate(((cap[0], 0, -1.0), (cap[1], len(rings) - 1, 1.0))):
            if enabled is not True:
                continue
            ids, per, sb, ss = rings[k]
            centre = Vector((0, 0, 0))
            for i in ids:
                centre += self.verts[i]
            centre /= len(ids)
            pole = self.vert(centre, weights(centre) if callable(weights) else weights,
                             sum(self.tint[i] for i in ids) / len(ids))
            for j in range(n):
                j2 = (j + 1) % n
                tri = [ids[j], ids[j2], pole]
                uv = [(angles[j] / TAU * per, ss[j]), ((angles[j2] if j2 else TAU) / TAU * per, ss[j2]), (0.5 * per, ss[j] + 0.05 * direction)]
                if (end == 1) == flip:
                    tri.reverse()
                    uv.reverse()
                m = material_at(angles[j], ss[j], sb) if material_at else material
                self.face(tri, m, uv)
        return rings

    def ellipsoid(self, centre, axes, radii, material, weights, segments=20, rings=12, exponent=2.0):
        """An ellipsoid (or a rounded box, with a bigger exponent) with semi-axes `radii` along `axes`
        = (along, front, side)."""
        along, front, side = axes
        rows = []
        for k in range(rings + 1):
            phi = -math.pi / 2 + math.pi * k / rings
            sp, cp = math.sin(phi), math.cos(phi)
            e = 2.0 / exponent
            r = math.copysign(abs(cp) ** e, cp)
            h = math.copysign(abs(sp) ** e, sp)
            rows.append((h * radii[0], 0.0, 0.0, max(1e-4, r * radii[1]), max(1e-4, r * radii[1]), max(1e-4, r * radii[2]), exponent))
        return self.loft((Vector(centre), along, front, side), rows[1:-1], material, weights, segments)

    def capsule(self, a, b, radius, material, weights, segments=16, radius_b=None, front=None, squash=1.0, cap_rings=4,
                middle=4):
        """A rounded cylinder from point `a` to `b` (radius tapering to `radius_b`)."""
        a, b = Vector(a), Vector(b)
        axis = b - a
        length = axis.length
        along = axis.normalized()
        if front is None:
            front = along.orthogonal().normalized()
        front = (front - along * front.dot(along)).normalized()
        side = along.cross(front).normalized()
        rb = radius if radius_b is None else radius_b
        rows = []
        for k in range(1, cap_rings + 1):
            phi = math.pi / 2 * (1 - k / cap_rings)
            r = radius * math.cos(phi)
            rows.append((-radius * math.sin(phi), 0, 0, r * squash, r * squash, r, 2.0))
        for k in range(1, middle):
            t = k / middle
            r = lerp(radius, rb, t)
            rows.append((length * t, 0, 0, r * squash, r * squash, r, 2.0))
        for k in range(0, cap_rings):
            phi = math.pi / 2 * k / cap_rings
            r = rb * math.cos(phi)
            rows.append((length + rb * math.sin(phi), 0, 0, r * squash, r * squash, r, 2.0))
        return self.loft((a, along, front, side), rows, material, weights, segments)

    def face_toward(self, idx, material, uvs, direction):
        """A face wound so its normal points along `direction`."""
        pts = [self.verts[i] for i in idx]
        n = Vector((0, 0, 0))
        for k in range(len(pts)):
            a, b = pts[k], pts[(k + 1) % len(pts)]
            n += Vector(((a.y - b.y) * (a.z + b.z), (a.z - b.z) * (a.x + b.x), (a.x - b.x) * (a.y + b.y)))
        if n.dot(direction) < 0:
            idx = list(reversed(idx))
            uvs = list(reversed(uvs))
        self.face(idx, material, uvs)

    def sheet(self, grid, material, weights, thickness=0.008, closed=False, edges=True, uv_scale=1.0,
              inner_material=None, inside=None):
        """Cloth from a grid of points: `grid[row][col]`, rows running down the garment, columns across it (or round
        it, with `closed`). `inside` is a point (or a callable(point) -> point) on the body side of the cloth: the outer
        face points away from it, the inner one is `thickness` behind, and open edges are closed with a strip."""
        rows, cols = len(grid), len(grid[0])

        def toward_inside(p):
            q = inside(p) if callable(inside) else inside
            return q - p

        normals = []
        for i in range(rows):
            line = []
            for j in range(cols):
                up = grid[max(i - 1, 0)][j] - grid[min(i + 1, rows - 1)][j]
                if closed:
                    across = grid[i][(j + 1) % cols] - grid[i][(j - 1) % cols]
                else:
                    across = grid[i][min(j + 1, cols - 1)] - grid[i][max(j - 1, 0)]
                n = across.cross(up)
                if across.length < 1e-6:
                    # A pole: the row has collapsed to a point. Point away from the row next to it.
                    k = 1 if i == 0 else rows - 2
                    centroid = sum(grid[k], Vector()) / cols
                    n = grid[i][j] - centroid
                n = n.normalized() if n.length > 1e-9 else Vector((0, 0, 1))
                if inside is not None and n.dot(toward_inside(grid[i][j])) > 0 and across.length >= 1e-6:
                    n = -n
                if inside is not None:
                    # The cloth's back lies toward the body: where a fold turns the surface sideways its own normal
                    # is unreliable, so lean it onto the direction away from the body.
                    away = -toward_inside(grid[i][j])
                    if away.length > 1e-6:
                        n = (n + away.normalized() * 1.5).normalized()
                line.append(n)
            normals.append(line)
        # UVs in metres: along the rows and down the columns.
        u = [[0.0] * cols for _ in range(rows)]
        v = [[0.0] * cols for _ in range(rows)]
        for i in range(rows):
            for j in range(1, cols):
                u[i][j] = u[i][j - 1] + (grid[i][j] - grid[i][j - 1]).length
        for j in range(cols):
            for i in range(1, rows):
                v[i][j] = v[i - 1][j] + (grid[i][j] - grid[i - 1][j]).length
        outer, inner = [], []
        for i in range(rows):
            o_line, i_line = [], []
            for j in range(cols):
                p = grid[i][j]
                w = weights(p) if callable(weights) else weights
                o_line.append(self.vert(p, w))
                if inside is not None:
                    # The back of the cloth lies straight toward the body: two layers that never cross, however the
                    # grid's own normals tilt in a fold.
                    away = -toward_inside(p)
                    depth = min(thickness, 0.7 * away.length)
                    back = p - away.normalized() * depth if away.length > 1e-6 else p - normals[i][j] * thickness
                else:
                    back = p - normals[i][j] * thickness
                i_line.append(self.vert(back, w))
            outer.append(o_line)
            inner.append(i_line)
        inner_material = inner_material or material
        span = cols if closed else cols - 1

        def newell(points):
            n = Vector((0, 0, 0))
            for k in range(len(points)):
                a, b = points[k], points[(k + 1) % len(points)]
                n += Vector(((a.y - b.y) * (a.z + b.z), (a.z - b.z) * (a.x + b.x), (a.x - b.x) * (a.y + b.y)))
            return n

        # One winding for the whole sheet, the one that faces away from the body over most of it: a cell folded by
        # a bump then shows its fold rather than flipping on its own.
        score = 0.0
        for i in range(rows - 1):
            for j in range(span):
                j2 = (j + 1) % cols
                cell = [grid[i][j], grid[i][j2], grid[i + 1][j2], grid[i + 1][j]]
                mid = (cell[0] + cell[1] + cell[2] + cell[3]) * 0.25
                out = -toward_inside(mid) if inside is not None else normals[i][j] + normals[i + 1][j2]
                score += newell(cell).dot(out)
        forward = score >= 0.0
        for i in range(rows - 1):
            for j in range(span):
                j2 = (j + 1) % cols
                wrap = closed and j2 == 0
                uv = [(u[i][j], -v[i][j]), (u[i][j2] if not wrap else u[i][j] + (grid[i][0] - grid[i][j]).length, -v[i][j2]),
                      (u[i + 1][j2] if not wrap else u[i + 1][j] + (grid[i + 1][0] - grid[i + 1][j]).length, -v[i + 1][j2]),
                      (u[i + 1][j], -v[i + 1][j])]
                uv = [(a * uv_scale, b * uv_scale) for a, b in uv]
                o = [outer[i][j], outer[i][j2], outer[i + 1][j2], outer[i + 1][j]]
                n_ = [inner[i][j], inner[i][j2], inner[i + 1][j2], inner[i + 1][j]]
                if forward:
                    self.face(o, material, uv)
                    self.face(list(reversed(n_)), inner_material, list(reversed(uv)))
                else:
                    self.face(list(reversed(o)), material, list(reversed(uv)))
                    self.face(n_, inner_material, uv)
        if not edges:
            return outer, inner

        def strip(path_o, path_i, direction):
            for k in range(len(path_o) - 1):
                self.face_toward([path_o[k], path_i[k], path_i[k + 1], path_o[k + 1]], material,
                                 [(k * 0.02, 0), (k * 0.02, 0.01), ((k + 1) * 0.02, 0.01), ((k + 1) * 0.02, 0)],
                                 direction(k))
        loop = (lambda line: line + [line[0]]) if closed else (lambda line: line)
        top_dir = lambda k: grid[0][k % cols] - grid[1][k % cols]
        bottom_dir = lambda k: grid[-1][k % cols] - grid[-2][k % cols]
        def collapsed(line):
            return max((p - line[0]).length for p in line) < 1e-5

        if not collapsed(grid[0]):
            strip(loop(outer[0]), loop(inner[0]), top_dir)
        if not collapsed(grid[-1]):
            strip(loop(outer[-1]), loop(inner[-1]), bottom_dir)
        if not closed:
            strip([outer[i][0] for i in range(rows)], [inner[i][0] for i in range(rows)],
                  lambda k: grid[k][0] - grid[k][1])
            strip([outer[i][-1] for i in range(rows)], [inner[i][-1] for i in range(rows)],
                  lambda k: grid[k][-1] - grid[k][-2])
        return outer, inner

    def box(self, centre, axes, half, material, weights, bevel=0.0, segments=2, steps=6):
        """A box with rounded edges: a superellipsoid-ish loft (exponent from the bevel)."""
        along, front, side = axes
        ex = 8.0 if bevel > 0 else 40.0
        rows = []
        for k in range(steps + 1):
            t = -1 + 2 * k / steps
            # Flat sides with rounded ends.
            edge = 1.0 - smoothstep(1.0 - (bevel / half[0] if half[0] > 0 else 0), 1.0, abs(t)) * 0.999 if bevel > 0 else 1.0
            rows.append((t * half[0], 0, 0, half[1] * max(edge, 0.05), half[1] * max(edge, 0.05), half[2] * max(edge, 0.05), ex))
        return self.loft((Vector(centre), along, front, side), rows, material, weights, 16 * segments)

    # ---- output --------------------------------------------------------------------------------

    def to_object(self, bpy, name, materials, armature=None, sharp_angle=None, uv_scale=None):
        """The mesh as a Blender object, parented to and deformed by `armature`. UVs are in metres; `uv_scale` maps
        a material name to how many texture tiles a metre of it holds."""
        uv_scale = uv_scale or {}
        me = bpy.data.meshes.new(name)
        me.from_pydata([tuple(v) for v in self.verts], [], self.faces)
        for mat_name in self.materials:
            me.materials.append(materials[mat_name])
        me.polygons.foreach_set("material_index", self.face_mat)
        me.polygons.foreach_set("use_smooth", [not f for f in self.flat])
        uv = me.uv_layers.new(name="UVMap")
        flat_uv = []
        for poly_uv, m in zip(self.face_uv, self.face_mat):
            k = uv_scale.get(self.materials[m], 1.0)
            for c in poly_uv:
                flat_uv.extend((c[0] * k, c[1] * k))
        uv.data.foreach_set("uv", flat_uv)
        me.validate(clean_customdata=False)
        me.update()
        if sharp_angle is not None:
            me.set_sharp_from_angle(angle=sharp_angle)
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        if armature is not None:
            ob.parent = armature
            groups = {}
            for i, weights in enumerate(self.weights):
                for bone, w in weights.items():
                    if bone not in groups:
                        groups[bone] = ob.vertex_groups.new(name=bone)
                    groups[bone].add([i], w, "REPLACE")
            mod = ob.modifiers.new("Armature", "ARMATURE")
            mod.object = armature
        return ob
