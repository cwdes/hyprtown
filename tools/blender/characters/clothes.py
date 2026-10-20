"""Clothes: cloth skinned over the ceramic body, in the stance the body is bound in.

Cloth is draped, not sculpted: for every column of the garment (an angle round the body) the cloth is laid a
little outside whatever of the body a ray from outside meets first (chest, shoulder, an arm), and below where it
starts to hang it never comes back in: it falls straight from the widest point above, flaring toward the hem.
That gives a coat hanging from the shoulders over the arms, an apron falling from the chest over the thighs, a
cape over the elbows. Soft folds are added on top, and each vertex is weighted by where it is (the spine by
height, the legs below the hips, the arms where the cloth lies over them), so the cloth follows the body without
the hard edges of a rigid part.

  * coat: Genesis' long charcoal drape from the shoulders over a robe, open in a V, with a standing collar.
  * apron: Builder's canvas bib apron with neck strap, waist ties and pockets.
  * cape + satchel: the Mailman's hooded oilskin cape and slim satchel on a strap across the body.
"""
import math

from mathutils import Vector
from mathutils.bvhtree import BVHTree

from rig import Rig
from shapes import TAU, along_chain, lerp, mix, smoothstep, normalize_weights

UP = Vector((0, 0, 1))


class Context:
    """What every garment needs: the body to drape over and the weights to follow."""

    def __init__(self, body):
        self.body = body
        self.r = body.r
        self.m = body.m
        r = self.r
        self.bvh = BVHTree.FromPolygons([tuple(v) for v in self.m.verts], self.m.faces, epsilon=0.0)
        o, along, front, side = r.axes("spine.003")
        f = Vector((front.x, front.y, 0)).normalized()
        self.front = f
        self.side = UP.cross(f).normalized()
        self.hips = r.head("hips")
        self.spine = [r.head(b) for b in ("hips", "spine.001", "spine.002", "spine.003", "neck", "head")]
        self.spine_bones = [Rig.full(b) for b in ("hips", "spine.001", "spine.002", "spine.003", "neck", "head")]
        # The body's vertices in 1 cm slabs by height, with and without the arms, for the cross-section hulls.
        arm_bones = {i for i, n in enumerate(r.names) if any(k in n for k in ("arm", "hand", "f_", "thumb"))}
        arm_names = {r.names[i] for i in arm_bones}
        self.slabs = {}
        self.slabs_no_arms = {}
        for v, w in zip(self.m.verts, self.m.weights):
            key = int(math.floor(v.z * 100))
            self.slabs.setdefault(key, []).append((v.x, v.y))
            if not any(b in arm_names for b in w):
                self.slabs_no_arms.setdefault(key, []).append((v.x, v.y))
        self._hulls = {}
        # Draped again in another pose (correct.py): each drape's folds and the spacing of its rows as the standing
        # build made them, replayed in order (`replay`), so the posed cloth keeps its folds across the lap instead of
        # folds made for the heights it now has. Standing, they are logged here.
        self.log = []
        self.replay = getattr(body, "replay", None)

    def remember(self, value):
        """A count the standing build chose (how many rows a trim covers), replayed unchanged in a posed one, where
        the heights it was chosen by have moved: the posed clothes must have the same vertices (correct.py)."""
        if self.replay is None:
            self.log.append(("kept", value))
            return value
        kept = self.replay[len(self.log)]
        self.log.append(None)
        return kept[1]

    def direction(self, theta):
        return self.front * math.cos(theta) + self.side * math.sin(theta)

    def reach(self, centre, theta, z, far=1.2):
        """How far from `centre` (at height z) the body reaches in the direction of `theta` (0 if it does not)."""
        d = self.direction(theta)
        start = Vector((centre.x, centre.y, z)) + d * far
        hit = self.bvh.ray_cast(start, -d, far)
        if hit[0] is None:
            return 0.0
        return far - hit[3]

    def hull(self, z, arms=True, slab=0.02, centre=None):
        """The convex hull of the body's cross-section at height z (2D points, counter-clockwise), with `centre` in
        it: angles about the centre then always see the hull from inside (between separate legs, say)."""
        at = (round(centre.x, 3), round(centre.y, 3)) if centre is not None else None
        key = (int(math.floor(z * 100)), arms, slab, at)
        if key in self._hulls:
            return self._hulls[key]
        source = self.slabs if arms else self.slabs_no_arms
        span = int(math.ceil(slab * 100))
        points = [at] if at else []
        for k in range(key[0] - span, key[0] + span + 1):
            points.extend(source.get(k, ()))
        self._hulls[key] = _convex_hull(points)
        return self._hulls[key]

    def hull_reach(self, centre, theta, z, arms=True):
        """How far from `centre` the body's convex cross-section at height z reaches toward `theta` (0 if none)."""
        hull = self.hull(z, arms, centre=centre)
        d = self.direction(theta)
        return _ray_polygon(centre.x, centre.y, d.x, d.y, hull)

    # ---- weights ----------------------------------------------------------------------------

    def trunk(self, p, blend=0.07):
        return along_chain(self.spine[:5], self.spine_bones[:4], p, blend)

    def legs(self, p, blend=0.07):
        """The thigh and shin on the side of the body `p` is on, by height, blended over `blend` metres either side
        of the middle."""
        r = self.r
        o, along, front, side = r.axes("hips")
        across = (p - self.hips).dot(side)
        left_side = 1.0 if (r.head("thigh.L") - self.hips).dot(side) > 0 else -1.0
        t = smoothstep(-blend, blend, across * left_side)
        thighs = mix({Rig.full("thigh.R"): 1.0}, {Rig.full("thigh.L"): 1.0}, t)
        shins = mix({Rig.full("shin.R"): 1.0}, {Rig.full("shin.L"): 1.0}, t)
        knee = 0.5 * (r.head("shin.L").z + r.head("shin.R").z)
        return mix(thighs, shins, smoothstep(knee + 0.12, knee - 0.18, p.z))

    def arm(self, sd, p):
        """(weight, weights): how much `p` lies over this arm, and the arm chain's weights there."""
        r = self.r
        joints = [r.head("upper_arm." + sd), r.head("forearm." + sd), r.head("hand." + sd)]
        tip = joints[2] + (joints[2] - joints[1]).normalized() * 0.12
        chain = joints + [tip]
        best = 1e9
        for k in range(3):
            a, b = chain[k], chain[k + 1]
            e = b - a
            t = max(0.0, min(1.0, (p - a).dot(e) / e.length_squared))
            best = min(best, (a + e * t - p).length)
        bones = [Rig.full(x + "." + sd) for x in ("upper_arm", "forearm", "hand")]
        return best, along_chain(chain, bones + [bones[-1]], p, 0.06)

    # ---- the drape --------------------------------------------------------------------------

    def drape(self, rows, thetas, z_of, centre_of, clearance, hang_below, flare=None, folds=None, smooth=3,
              min_radius=None, arms=True, fitted=False, arms_above=None, round_band=None):
        """A grid of cloth points: `rows` values v (0 top .. 1 hem), columns at `thetas(v)` (a list per row, the
        same length each row). `z_of(v, theta)` gives the height, `centre_of(z)` the axis the angles turn about,
        `clearance(z, theta)` the gap to the body, `hang_below(theta)` the height under which the cloth only falls
        (never comes back in), `flare(z, theta)` how much it widens per metre of fall, `folds(z, theta)` a radial
        ripple added last."""
        radii = []
        heights = []
        angles = []
        for v in rows:
            row_t = thetas(v)
            row_z = [z_of(v, t) for t in row_t]
            row_r = []
            for t, z in zip(row_t, row_z):
                c = centre_of(z)
                rr = self.hull_reach(c, t, z, arms or (arms_above is not None and z >= arms_above)) + clearance(z, t)
                if min_radius:
                    rr = max(rr, min_radius(z, t))
                row_r.append(rr)
            radii.append(row_r)
            heights.append(row_z)
            angles.append(row_t)
        cols = len(angles[0])
        # Smooth round each row, so the cloth bridges bumps (fingers, kneecaps) instead of following them.
        for _ in range(smooth):
            for i in range(len(rows)):
                line = radii[i]
                radii[i] = [line[0]] + [max(line[j], 0.25 * line[j - 1] + 0.5 * line[j] + 0.25 * line[j + 1])
                                        for j in range(1, cols - 1)] + [line[-1]]
        # Over the shoulders the cloth spans from the collar to the shoulder's point in a straight line, not into the
        # dip between them: per column, the outer (convex) envelope of the profile above the hang line. A `fitted`
        # layer skips this and the hang: it follows the body.
        for j in range(cols if not fitted else 0):
            top_rows = [i for i in range(len(rows)) if heights[i][j] >= hang_below(angles[i][j]) - 0.1]
            for i in top_rows:
                for k in top_rows:
                    for m in top_rows:
                        if not (heights[k][j] > heights[i][j] > heights[m][j]):
                            continue
                        t = (heights[k][j] - heights[i][j]) / (heights[k][j] - heights[m][j])
                        radii[i][j] = max(radii[i][j], lerp(radii[k][j], radii[m][j], t))
        # Hang, row by row from the top: below where it starts to hang a column never comes back in, and widens as
        # it falls; and each row is made convex round its axis, so the cloth spans from one protrusion to the next
        # (a knee, the heel of the foot behind) in straight lines instead of folding in between.
        for i in range(len(rows) if not fitted else 0):
            for j in range(cols):
                t = angles[i][j]
                z = heights[i][j]
                if i > 0 and z < hang_below(t):
                    drop = heights[i - 1][j] - z
                    grow = flare(z, t) * drop if flare else 0.0
                    radii[i][j] = max(radii[i][j], radii[i - 1][j] + grow)
            points = [(0.0, 0.0)]
            for j in range(cols):
                d = self.direction(angles[i][j]) * radii[i][j]
                points.append((d.x, d.y))
            hull = _convex_hull(points)
            for j in range(cols):
                d = self.direction(angles[i][j])
                radii[i][j] = max(radii[i][j], _ray_polygon(0.0, 0.0, d.x, d.y, hull))
        # Smooth down the columns a little, so the cloth leaves the body softly where it starts to hang.
        for _ in range(2):
            for j in range(cols):
                for i in range(1, len(rows) - 1):
                    a, b, c = radii[i - 1][j], radii[i][j], radii[i + 1][j]
                    radii[i][j] = max(b, 0.25 * a + 0.5 * b + 0.25 * c) if heights[i][j] < hang_below(angles[i][j]) else b
        if round_band:
            # Round a corner the hull leaves (over the shoulder): average down the columns in the band.
            z0, z1, passes = round_band
            for _ in range(passes):
                for j in range(cols):
                    for i in range(1, len(rows) - 1):
                        if z0 <= heights[i][j] <= z1:
                            a, b, c = radii[i - 1][j], radii[i][j], radii[i + 1][j]
                            radii[i][j] = 0.25 * a + 0.5 * b + 0.25 * c
        base = []
        for i in range(len(rows)):
            line = []
            for j in range(cols):
                t, z = angles[i][j], heights[i][j]
                c = centre_of(z)
                line.append(Vector((c.x, c.y, z)) + self.direction(t) * radii[i][j])
            base.append(line)
        if self.replay is None:
            fold = [[folds(heights[i][j], angles[i][j]) if folds else 0.0 for j in range(cols)] for i in range(len(rows))]
            self.log.append((fold, _spacing(base)))
            return [[base[i][j] + self.direction(angles[i][j]) * fold[i][j] for j in range(cols)]
                    for i in range(len(rows))]
        # Posed: the rows spaced down each column as they were standing (a lap is not crossed in one step), and the
        # standing folds laid along the cloth's own normal.
        fold, spacing = self.replay[len(self.log)]
        self.log.append(None)
        base = _respace(base, spacing)
        out = []
        for i in range(len(rows)):
            line = []
            for j in range(cols):
                p = base[i][j]
                down = base[min(i + 1, len(rows) - 1)][j] - base[max(i - 1, 0)][j]
                across = base[i][min(j + 1, cols - 1)] - base[i][max(j - 1, 0)]
                n = across.cross(down)
                c = centre_of(p.z)
                away = Vector((p.x - c.x, p.y - c.y, 0.0))
                if n.length < 1e-9:
                    n = away if away.length > 1e-9 else Vector((0, 0, 1))
                n.normalize()
                if away.length > 1e-9 and n.dot(away) < 0:
                    n = -n
                line.append(p + n * fold[i][j])
            out.append(line)
        return out


def _spacing(grid):
    """How far down each column of a grid each row lies, as a share of the column's length."""
    out = []
    for j in range(len(grid[0])):
        marks = [0.0]
        for i in range(1, len(grid)):
            marks.append(marks[-1] + (grid[i][j] - grid[i - 1][j]).length)
        total = marks[-1] if marks[-1] > 1e-9 else 1.0
        out.append([m / total for m in marks])
    return out


def _respace(grid, spacing):
    """The grid's rows moved along each column so they lie at `spacing`'s shares of its length."""
    out = [list(line) for line in grid]
    for j in range(len(grid[0])):
        column = [grid[i][j] for i in range(len(grid))]
        marks = [0.0]
        for i in range(1, len(column)):
            marks.append(marks[-1] + (column[i] - column[i - 1]).length)
        total = marks[-1]
        if total < 1e-9:
            continue
        k = 0
        for i, share in enumerate(spacing[j]):
            want = share * total
            while k < len(column) - 2 and marks[k + 1] < want:
                k += 1
            span = marks[k + 1] - marks[k]
            t = 0.0 if span < 1e-12 else min(1.0, max(0.0, (want - marks[k]) / span))
            out[i][j] = column[k].lerp(column[k + 1], t)
    return out


def _ray_polygon(ox, oy, dx, dy, polygon):
    """How far a ray from (ox, oy) along (dx, dy) runs before it leaves a convex polygon (0 if it never meets it)."""
    if len(polygon) < 3:
        return 0.0
    best = 0.0
    for k in range(len(polygon)):
        ax, ay = polygon[k]
        bx, by = polygon[(k + 1) % len(polygon)]
        ex, ey = bx - ax, by - ay
        den = dx * ey - dy * ex
        if abs(den) < 1e-12:
            continue
        t = ((ax - ox) * ey - (ay - oy) * ex) / den
        u = ((ax - ox) * dy - (ay - oy) * dx) / den
        if t > 0 and -1e-9 <= u <= 1 + 1e-9:
            best = max(best, t)
    return best


def _convex_hull(points):
    pts = sorted(set(points))
    if len(pts) < 3:
        return pts

    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

    lower, upper = [], []
    for p in pts:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], p) <= 0:
            lower.pop()
        lower.append(p)
    for p in reversed(pts):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], p) <= 0:
            upper.pop()
        upper.append(p)
    return lower[:-1] + upper[:-1]


def _level(centre_of):
    """The `inside` of a sheet draped round an axis: the axis at the height of the point, so the cloth's back lies
    straight in toward it."""
    def inside(p):
        c = centre_of(p.z)
        return Vector((c.x, c.y, p.z))
    return inside


def _ctx(body):
    if not hasattr(body, "_cloth"):
        body._cloth = Context(body)
    return body._cloth


def _soft_folds(depth, count, phase=0.0):
    def folds(z, t):
        return depth(z) * (0.62 * math.sin(t * count + phase + 1.3 * math.sin(z * 5.0))
                           + 0.38 * math.sin(t * (count * 0.53) + 2.1 + z * 3.0))
    return folds


# ---- Genesis' coat ------------------------------------------------------------------------------

def _drapery(depth, count, seed=0.0):
    """Hanging folds: rounded ridges with narrow valleys between, irregularly spaced, merging as they rise (fewer
    and shallower near the shoulders, where the cloth hangs from), deepest at the hem. `depth(z)` is the fold depth
    there, `count` how many round the full circle at the hem."""
    def folds(z, t):
        d = depth(z)
        if d <= 0:
            return 0.0
        x = count * t + 0.7 * math.sin(3.0 * t + seed) + 0.35 * math.sin(7.0 * t + 2.0 * seed) + 0.25 * math.sin(z * 4.0 + t)
        crest = ((math.cos(x) + 1.0) * 0.5) ** 0.55          # broad rounded ridges, sharp valleys
        # A second, slower set of folds, so they do not repeat like a pleat.
        y = (count * 0.45) * t + 1.7 + seed + 0.5 * math.sin(2.0 * t)
        slow = (math.cos(y) + 1.0) * 0.5
        return d * (0.75 * (2.0 * crest - 1.0) + 0.45 * (slow - 0.5))
    return folds


def _heavy_drapery(depth, count, seed=0.0, merge=None):
    """Folds of heavy cloth: rounded ridges and narrow valleys, unevenly spaced (some close, some wide apart) and
    unevenly deep, merging two into one as they rise (`merge(z)`, 0 at the hem to 1 high up), deepest at the hem
    where the weight of the cloth pulls them out."""
    def crest_at(x):
        return ((math.cos(x) + 1.0) * 0.5) ** 0.6

    def folds(z, t):
        d = depth(z)
        if d <= 0:
            return 0.0
        warp = 1.1 * math.sin(1.3 * t + seed) + 0.6 * math.sin(2.9 * t + 1.7 * seed) + 0.3 * math.sin(6.1 * t + seed)
        x = count * t + warp + 0.2 * math.sin(z * 3.0 + t)
        crest = crest_at(x)
        if merge is not None:
            crest = lerp(crest, crest_at(0.5 * x + 0.8), merge(z))
        amount = 0.62 + 0.38 * math.sin(2.1 * t + 0.8 * seed + 0.6 * math.sin(4.3 * t))
        slow = (math.cos(0.45 * count * t + 1.7 + seed + 0.5 * math.sin(2.0 * t)) + 1.0) * 0.5
        return d * amount * (0.8 * (2.0 * crest - 1.0) + 0.35 * (slow - 0.5))
    return folds


def _angle(c, centre_of, p):
    """A point's angle round a garment's axis: 0 at the front, positive toward the figure's +side."""
    d = p - centre_of(p.z)
    return math.atan2(d.dot(c.side), d.dot(c.front)) % TAU


def overlay(c, grid, centre_of, edge, weights, material, push, rows=12, cols=None, closed=False, stand=0.0,
            thickness=0.005, inner_material=None, rise=0.003):
    """A piece cut to a designed edge and laid over a garment (a yoke, a pelerine, a knit yoke; DECISIONS 264): each of
    the garment grid's columns (`cols`, a range of them; all by default) from its top row down to where it crosses
    `edge(theta)`, a height for each angle round the axis (0 at the front), resampled into `rows` rows and lifted
    `push` metres off the cloth along its normal, plus `stand` more toward the edge (a layer standing off at its hem).
    It rises `rise` clear of anything already built that stands out of the cloth under it (a sleeve's top tucked under
    a shoulder shows through a yoke in another colour), so lay it after the sleeves. Its weights are the garment's
    under it, so it rides exactly as the cloth does. Where each column stops is chosen standing and kept for the posed
    drapes (Context.remember), so the correctives keep their vertices."""
    n_rows, n_cols = len(grid), len(grid[0])
    built = BVHTree.FromPolygons([tuple(v) for v in c.m.verts], c.m.faces, epsilon=0.0) if rise > 0 else None
    cols = list(cols if cols is not None else range(n_cols))

    def stop(j):
        # The fractional row where column j first passes below the edge (a sliver if it starts below it).
        if grid[0][j].z < edge(_angle(c, centre_of, grid[0][j])):
            return 0.3
        for i in range(1, n_rows):
            a, b = grid[i - 1][j], grid[i][j]
            da = a.z - edge(_angle(c, centre_of, a))
            db = b.z - edge(_angle(c, centre_of, b))
            if da >= 0 > db:
                return i - 1 + da / (da - db)
        return float(n_rows - 1)

    stops = c.remember([stop(j) for j in cols])

    def normal(i, j):
        if closed:
            across = grid[i][(j + 1) % n_cols] - grid[i][(j - 1) % n_cols]
        else:
            across = grid[i][min(j + 1, n_cols - 1)] - grid[i][max(j - 1, 0)]
        down = grid[min(i + 1, n_rows - 1)][j] - grid[max(i - 1, 0)][j]
        n = across.cross(down)
        p = grid[i][j]
        o = centre_of(p.z)
        away = Vector((p.x - o.x, p.y - o.y, 0.0))
        if n.dot(away) + 0.5 * n.z * away.length < 0:
            n = -n
        return n.normalized() if n.length > 1e-9 else away.normalized()

    normals = [[normal(i, j) for j in range(n_cols)] for i in range(n_rows)]
    width = len(cols)
    points, dirs, lifts = [], [], []
    for r_ in range(rows):
        s = r_ / (rows - 1)
        p_line, n_line, l_line = [], [], []
        for k, j in enumerate(cols):
            f = s * stops[k]
            i = min(int(f), n_rows - 2)
            t = f - i
            p = grid[i][j].lerp(grid[i + 1][j], t)
            n = normals[i][j].lerp(normals[i + 1][j], t).normalized()
            q = p + n * (push + stand * s * s)
            lift = 0.0
            if built is not None:
                # The topmost surface under it along its normal: the cloth itself, or something through it.
                hit = built.ray_cast(q + n * 0.04, -n, 0.04 + push)
                if hit[0] is not None:
                    lift = max(0.0, (hit[0] - q).dot(n) + rise)
            p_line.append(p)
            n_line.append(q)
            l_line.append(lift)
        points.append(p_line)
        dirs.append(n_line)
        lifts.append(l_line)
    # A bump lifts the cloth round it too, so it cannot show between the piece's vertices.
    spread = [[max(lifts[a][b % width if closed else b] for a in range(max(0, r_ - 1), min(rows, r_ + 2))
                   for b in range(k - 1, k + 2) if closed or 0 <= b < width)
               for k in range(width)] for r_ in range(rows)]
    piece, base = [], {}
    for r_ in range(rows):
        line = []
        for k in range(width):
            p, q = points[r_][k], dirs[r_][k]
            q = q + (q - p).normalized() * spread[r_][k]
            line.append(q)
            base[(round(q.x, 6), round(q.y, 6), round(q.z, 6))] = p
        piece.append(line)

    def under(q):
        return weights(base.get((round(q.x, 6), round(q.y, 6), round(q.z, 6)), q))

    c.m.sheet(piece, material, under, thickness=thickness, closed=closed, inside=_level(centre_of),
              inner_material=inner_material)
    return piece, stops


def coat(body):
    """A long charcoal coat from the shoulders to the ankles, after the reference: it lies over the shoulders softly
    and falls from them in heavy, uneven folds, deepest at a faced hem; open in a deep V over the chest and nearly
    closed below, over a robe of the same wool; a placket down each front edge and a soft standing collar behind
    the neck. Sleeves of the same wool hang from under its shoulders to the wrists and move with the arms, so
    nothing passes through it as Genesis walks."""
    c = _ctx(body)
    r = c.r
    neck = r.head("neck")
    chest = r.head("spine.003")
    shoulder = r.head("upper_arm.L").z
    armpit = shoulder - 0.09
    hem = 0.07
    top = neck.z + 0.045
    hips = c.hips

    def centre_of(z):
        # The axis runs from the neck down to between the feet, so a long hem covers the staggered stance.
        feet = 0.5 * (r.head("foot.L") + r.head("foot.R"))
        t = smoothstep(hips.z, neck.z, z)
        toward = Vector((feet.x - hips.x, feet.y - hips.y, 0.0))
        if toward.length > 0.08:
            # Seated (a corrective), the feet are far ahead: the coat still hangs about the hips, not out to them.
            toward = toward.normalized() * 0.08
        low = hips + toward * (0.55 * smoothstep(hips.z, 0.2, z))
        return low.lerp(neck, t)

    def opening(z):
        # Closed behind the neck; open in a deep V over the chest (the white body and the seam show there), then
        # nearly closed below it: the coat's fronts hang close, over the robe under it.
        if z > shoulder + 0.01:
            return math.radians(lerp(62, 34, smoothstep(top, shoulder + 0.01, z)))
        if z > chest.z - 0.16:
            return math.radians(lerp(34, 15, smoothstep(shoulder + 0.01, chest.z - 0.16, z)))
        return math.radians(lerp(15, 11, smoothstep(chest.z - 0.16, hem, z)))

    cols = 78
    rows = [k / 51 for k in range(52)]

    def thetas(v):
        z = lerp(top, hem, v)
        a = opening(z)
        return [lerp(a, TAU - a, j / (cols - 1)) for j in range(cols)]

    def z_of(v, t):
        # The hem dips a little at the back and rides up at the front edges.
        back = 0.5 - 0.5 * math.cos(t)
        return lerp(top, hem - 0.03 * back + 0.02 * (1 - back) ** 4, v) if v > 0 else top

    def clearance(z, t):
        over_cap = 0.016 * abs(math.sin(t)) * smoothstep(armpit, shoulder, z)
        # Ease in front of the knees, so a stride has room inside the coat (and the robe under it).
        ease = 0.04 * max(0.0, math.cos(t)) * smoothstep(hips.z, hips.z - 0.35, z)
        return lerp(0.014, 0.034, smoothstep(chest.z, hips.z - 0.3, z)) + over_cap + ease

    def min_radius(z, t):
        if z > shoulder:
            # The collar stands round the neck.
            return 0.052 + 0.02 * smoothstep(top, shoulder, z)
        return 0.0

    def hang_below(t):
        # Front and back fall from the chest; at the sides the cloth comes in under the arms first.
        return lerp(chest.z, armpit - 0.12, abs(math.sin(t)) ** 2)

    def flare(z, t):
        # Heavy wool: it falls nearly straight, a little fuller behind.
        return 0.035 + 0.05 * (0.5 - 0.5 * math.cos(t))

    depth = lambda z: 0.006 * smoothstep(shoulder, chest.z - 0.1, z) + 0.072 * smoothstep(chest.z - 0.1, hem + 0.12, z) ** 1.4
    hanging = _heavy_drapery(depth, 13, 0.4, merge=lambda z: smoothstep(hem + 0.3, chest.z - 0.2, z))

    def folds(z, t):
        # The fronts hang flatter (faced and heavier at the edge), the folds gather at the sides and the back.
        edge = min(t, TAU - t) - opening(z)
        return hanging(z, t) * (0.45 + 0.55 * smoothstep(0.0, 0.5, edge))

    grid = c.drape(rows, thetas, z_of, centre_of, clearance, hang_below, flare, folds, min_radius=min_radius,
                   arms=False, arms_above=armpit, round_band=(armpit - 0.06, shoulder + 0.05, 3))
    skirt = skirt_weights(c, centre_of, leg_start=hips.z + 0.03, leg_depth=0.24, collar=top)

    def weights(p):
        # The fronts and sides go with the legs (a stride parts the fronts, a seated body's lap carries them); the
        # middle of the back hangs from the hips.
        w = skirt(p)
        # Over the shoulder caps the coat rides on the arms.
        for sd in ("L", "R"):
            joint = r.head("upper_arm." + sd)
            near = 1.0 - smoothstep(0.06, 0.13, (p - joint).length)
            if near > 0:
                w = mix(w, {Rig.full("upper_arm." + sd): 1.0}, 0.6 * near)
        return normalize_weights(w)

    body.coat_grid = grid
    body.m.sheet(grid, "Wool", weights, thickness=0.012, inside=_level(centre_of))
    # The plackets: a band down each front edge, a little proud of the coat, its own line in the cloth. Where the coat
    # lies open in the V they are its facings, in the agent's colour (`Accent`, DECISIONS 262), joined behind the neck
    # by a facing over the standing collar, like a vestment's orphrey; below the V, plain wool.
    facing = c.remember(sum(1 for line in grid if line[0].z > chest.z - 0.16))
    collar_rows = c.remember(max(2, sum(1 for line in grid if line[0].z > shoulder + 0.01)))
    for edge in (0, 1):
        band = []
        for i in range(len(grid)):
            line = grid[i]
            j0, j1 = (0, 3) if edge == 0 else (len(line) - 1, len(line) - 4)
            a, b = line[j0], line[j1]
            out = a - centre_of(a.z)
            out.z = 0
            out = out.normalized() * 0.005
            band.append([a + out, a.lerp(b, 0.5) + out, b + out] if edge == 0 else [b + out, b.lerp(a, 0.5) + out, a + out])
        body.m.sheet(band[:facing], "Accent", weights, thickness=0.006, inside=_level(centre_of))
        body.m.sheet(band[facing - 1:], "Wool", weights, thickness=0.006, inside=_level(centre_of))
    collar = []
    for line in grid[:collar_rows]:
        row = []
        for p in line[3:-3]:
            out = p - centre_of(p.z)
            out.z = 0
            row.append(p + out.normalized() * 0.0055)
        collar.append(row)
    body.m.sheet(collar, "Accent", weights, thickness=0.006, inside=_level(centre_of))

    # The faced hem: a deep band round the bottom, a little proud, so the hem has weight.
    band = []
    for i in range(len(grid) - 3, len(grid)):
        line = []
        for p in grid[i]:
            out = p - centre_of(p.z)
            out.z = 0
            line.append(p + out.normalized() * 0.004)
        band.append(line)
    body.m.sheet(band, "Wool", weights, thickness=0.007, inside=_level(centre_of))
    # The robe under it: the same wool, from a V at the breastbone to the ankles, seen down the front between the
    # coat's edges, so Genesis reads as robed rather than as a coat over a bare figure.
    v_low = chest.z - 0.17
    reach = math.radians(42)

    def robe_top(t):
        a = abs(_wrap(t))
        return lerp(v_low, shoulder - 0.04, min(1.0, a / math.radians(36)) ** 0.85)

    def robe_clearance(z, t):
        # Inside the coat's deepest folds, which reach in furthest near the hem and away from its front edges.
        aside = smoothstep(0.3, 0.7, abs(_wrap(t)))
        return max(0.004, clearance(z, t) - 0.012 - (0.02 + 0.035 * aside) * smoothstep(hips.z, hem + 0.2, z)
                   - 0.012 * aside)

    robe_depth = lambda z: 0.01 * smoothstep(hips.z, hem + 0.2, z)
    # The robe's fronts go wholly with the legs from just under the hips, so a thigh swinging forward carries them.
    on_leg = cloth_weights(c, arms=0.0, legs=1.0, leg_start=hips.z + 0.03, leg_depth=0.16, collar=top, leg_blend=0.03)
    # Two fronts lapped over each other down the middle, each going with its own leg below the hips, so a stride
    # parts them like a long tunic's slit instead of pushing a knee through the cloth.
    for sign, lap in ((1, 0.005), (-1, 0.0)):
        def robe_thetas(v, sign=sign):
            lo, hi = (-0.07, reach) if sign > 0 else (-reach, 0.07)
            return [lerp(lo, hi, j / 12) % TAU for j in range(13)]

        def robe_z(v, t):
            return lerp(robe_top(t), hem + 0.02, v)

        robe = c.drape([k / 31 for k in range(32)], robe_thetas, robe_z, centre_of,
                       lambda z, t, lap=lap: robe_clearance(z, t) + lap, hang_below, flare,
                       _heavy_drapery(robe_depth, 22, 1.9 + sign), arms=False)

        def robe_weights(p, sign=sign):
            shift = smoothstep(hips.z + 0.02, hips.z - 0.1, p.z)
            return on_leg(p + c.side * (sign * 0.09 * shift))

        body.m.sheet(robe, "Wool", robe_weights, thickness=0.006, inside=_level(centre_of))
    for sd in ("L", "R"):
        sleeve(c, body, sd, "Wool", top_radius=0.05, elbow_radius=0.058, cuff_radius=0.066, past=0.03)

    # The yoke (DECISIONS 264): the agent's colour across the shoulders, front and back, so Genesis reads by it from
    # across the water from either side. A hand's breadth down over the shoulders, sloping down at the front into the
    # facings, and behind cut to a point between the shoulder blades, like a vestment's yoke; beside the plackets, over
    # the sleeves' tucked tops.
    def yoke_edge(t):
        front = max(0.0, math.cos(t))
        back = max(0.0, -math.cos(t))
        point = max(0.0, 1.0 - abs(_wrap(t - math.pi)) / 0.8) ** 1.5
        return shoulder - 0.12 - 0.06 * front ** 2 - 0.05 * back - 0.13 * point

    overlay(c, grid, centre_of, yoke_edge, weights, "Accent", push=0.003, rows=14, cols=range(3, cols - 3),
            thickness=0.005)


def sleeve(c, body, sd, material, top_radius, elbow_radius, cuff_radius, past=0.04, thickness=0.01, tuck=(0.01, 0.68)):
    """A sleeve down one arm, from under the coat's shoulder (no cap of its own, so the shoulder stays soft) to a
    little past the wrist, roomy, with folds gathered at the elbow and the cuff. It moves with the arm chain."""
    r = c.r
    shoulder = r.head("upper_arm." + sd)
    elbow = r.head("forearm." + sd)
    wrist = r.head("hand." + sd)
    hand_dir = (wrist - elbow).normalized()
    top_dir = (elbow - shoulder).normalized()
    # The top starts about the shoulder joint (`tuck`: how far above it, and how far its rim is drawn in), so it stays
    # under the coat's shoulder however the arm moves.
    knots = [shoulder - top_dir * tuck[0], shoulder + top_dir * 0.05, elbow, wrist, wrist + hand_dir * past]
    marks = [0.0]
    for k in range(1, len(knots)):
        marks.append(marks[-1] + (knots[k] - knots[k - 1]).length)
    total = marks[-1]

    def at(d):
        k = 0
        while k < len(knots) - 2 and d > marks[k + 1]:
            k += 1
        t = (d - marks[k]) / max(1e-6, marks[k + 1] - marks[k])
        p0, p1, p2, p3 = knots[max(k - 1, 0)], knots[k], knots[k + 1], knots[min(k + 2, len(knots) - 1)]
        t2, t3 = t * t, t * t * t
        return 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)

    elbow_at = marks[2] / total
    rows = 30
    cols = 22
    grid = []
    for i in range(rows):
        v = i / (rows - 1)
        d = lerp(0.0, total, v)
        if v < elbow_at:
            radius = lerp(top_radius, elbow_radius, smoothstep(0.0, elbow_at, v))
            # The top rim tucks in under the coat's shoulder.
            radius *= lerp(tuck[1], 1.0, smoothstep(0.0, 0.12, v))
        else:
            radius = lerp(elbow_radius, cuff_radius, smoothstep(elbow_at, 1.0, v) ** 1.4)
        centre = at(min(d, total))
        tangent = (at(min(total, d + 0.01)) - at(max(0.0, d - 0.01))).normalized()
        front = (c.front - tangent * c.front.dot(tangent)).normalized()
        side = tangent.cross(front).normalized()
        # Folds: rings bunched at the inside of the elbow and over the cuff, and a few long ones down the sleeve.
        bunch = 0.006 * (math.exp(-((v - elbow_at) / 0.08) ** 2) + math.exp(-((v - 0.9) / 0.06) ** 2))
        line = []
        for j in range(cols):
            t = TAU * j / cols
            rr = radius + bunch * math.sin(v * 70.0 + 2.0 * math.sin(t)) + 0.006 * smoothstep(0.15, 0.9, v) * math.sin(t * 3 + v * 4 + 0.5)
            # Roomier behind the arm, where a sleeve hangs.
            rr *= 1.0 + 0.14 * (0.5 - 0.5 * math.cos(t)) * smoothstep(0.2, 0.8, v)
            line.append(centre + front * math.cos(t) * rr + side * math.sin(t) * rr)
        grid.append(line)
    bones = [Rig.full(x + "." + sd) for x in ("upper_arm", "forearm", "hand")]
    chain = [shoulder, elbow, wrist, wrist + hand_dir * 0.2]

    def weights(p):
        return normalize_weights(along_chain(chain, bones + [bones[-1]], p, 0.08))

    body.m.sheet(grid, material, weights, thickness=thickness, closed=True, inside=lambda p: _nearest_on(chain, p))


def _nearest_on(chain, p):
    best, best_point = 1e9, chain[0]
    for k in range(len(chain) - 1):
        a, b = chain[k], chain[k + 1]
        e = b - a
        t = max(0.0, min(1.0, (p - a).dot(e) / e.length_squared))
        q = a + e * t
        if (q - p).length < best:
            best, best_point = (q - p).length, q
    return best_point


# Cloth lying over the upper arms (a poncho's or a mantle's sides) rides on them: up to ARM_RIDE of it within
# ARM_NEAR of the arm's line, fading out by ARM_REACH (further in front, ARM_REACH_FRONT, where a raised arm swings
# into the cloth), but only outboard of the chest: cloth before the chest stays on it (ARM_INBOARD metres in from the
# shoulder joint it has let go), or an arm reaching across the body would pull it into the chest. At 0.7 out to
# 0.16 m, an arm raised forward to a desk, a stamp or a pointing hand came out through the cloth's edge and the panel
# before it (DECISIONS 184).
ARM_RIDE = 0.92
ARM_NEAR = 0.05
ARM_REACH = 0.2
ARM_REACH_FRONT = 0.26
ARM_INBOARD = (0.04, -0.01)


def ride_arms(c, w, p, neck_z, shoulder):
    """`w` with the cloth at `p` riding on the upper arms as far as it lies over them (below the shoulder line)."""
    for sd in ("L", "R"):
        dist, _ = c.arm(sd, p)
        arm = c.r.head("upper_arm." + sd)
        outward = c.side if (arm - c.hips).dot(c.side) > 0 else -c.side
        out_arm = (arm - c.hips).dot(outward)
        outboard = smoothstep(out_arm - ARM_INBOARD[0], out_arm - ARM_INBOARD[1], (p - c.hips).dot(outward))
        ahead = smoothstep(0.0, 0.08, (p - arm).dot(c.front))
        reach = lerp(ARM_REACH, ARM_REACH_FRONT, ahead)
        over = (1.0 - smoothstep(ARM_NEAR, reach, dist)) * smoothstep(neck_z - 0.02, shoulder - 0.05, p.z) * outboard
        if over > 0:
            w = mix(w, {Rig.full("upper_arm." + sd): 1.0}, ARM_RIDE * over)
    return w


def cloth_weights(c, arms=0.5, legs=0.8, leg_start=None, collar=None, arm_reach=(0.07, 0.17), leg_blend=0.07,
                  leg_depth=0.35):
    """Weights for cloth by where it lies: the spine by height; the arms where it lies over them (`arms` at most);
    the legs below `leg_start`, reaching `legs` `leg_depth` metres lower, each side to its own leg; the neck up
    the collar."""
    r = c.r
    leg_start = c.hips.z if leg_start is None else leg_start
    shoulder = r.head("upper_arm.L").z

    def weigh(p):
        w = c.trunk(p)
        if collar is not None and p.z > shoulder:
            w = mix(w, {Rig.full("neck"): 1.0}, 0.5 * smoothstep(shoulder, collar, p.z))
        # Below the hips, toward the legs.
        down = legs * smoothstep(leg_start, leg_start - leg_depth, p.z)
        if down > 0:
            w = mix(w, c.legs(p, leg_blend), down)
        # Over the arms.
        if arms > 0:
            for sd in ("L", "R"):
                dist, aw = c.arm(sd, p)
                amount = arms * (1.0 - smoothstep(arm_reach[0], arm_reach[1], dist))
                # Not over the shoulder top: there the trunk carries the cloth.
                amount *= smoothstep(shoulder + 0.03, shoulder - 0.06, p.z)
                if amount > 0:
                    w = mix(w, aw, amount)
        return normalize_weights(w)

    return weigh


def skirt_weights(c, centre_of, leg_start, leg_depth, collar=None, front_blend=0.03, back_blend=0.16, back_hang=0.6):
    """Weights for a long skirt (a coat's, a robe's, an apron's) round `centre_of`: the spine above `leg_start`, then
    wholly the legs `leg_depth` metres lower (the thighs, the shins below the knees), each side with its own leg. At the
    front the two sides part sharply (`front_blend` metres either side of the middle: a coat's fronts part with the
    stride instead of a knee pushing through them); toward the back they blend widely (`back_blend`), and the middle
    of the back hangs `back_hang` from the hips, so it falls straight behind a stride. Seated, the fronts and sides
    lie along the thighs and fall from the knees with the shins instead of standing out."""
    base = cloth_weights(c, arms=0.0, legs=0.0, collar=collar)
    hips_bone = Rig.full("hips")

    def weigh(p):
        w = base(p)
        down = smoothstep(leg_start, leg_start - leg_depth, p.z)
        if down <= 0:
            return normalize_weights(w)
        out = p - centre_of(p.z)
        out.z = 0
        theta = math.atan2(out.dot(c.side), out.dot(c.front)) if out.length > 1e-6 else math.pi
        back = smoothstep(1.2, 2.6, abs(theta))
        legs = c.legs(p, lerp(front_blend, back_blend, smoothstep(0.6, 2.2, abs(theta))))
        return normalize_weights(mix(w, mix(legs, {hips_bone: 1.0}, back_hang * back), down))

    return weigh


# ---- Builder's apron ----------------------------------------------------------------------------

def apron(body):
    """A heavy canvas bib apron, after the reference: from the chest to below the knees, wrapping round the hips,
    two deep pockets with tools in them; straps from the bib over the shoulders that cross in an X on the back and
    come round to the waist; and a leather tool belt over it all, with a buckle, pouches behind the hips and a
    hammer hanging behind, so Builder reads from behind as well as from the front."""
    c = _ctx(body)
    r = c.r
    chest = r.head("spine.003")
    neck = r.head("neck")
    hips = c.hips
    knee = 0.5 * (r.head("shin.L").z + r.head("shin.R").z)
    top = neck.z - 0.13
    waist = hips.z + 0.17
    hem = knee - 0.12

    def centre_of(z):
        t = smoothstep(hips.z, chest.z, z)
        return hips.lerp(chest, t)

    def half_angle(z):
        # Narrow bib at the chest, a skirt wrapping round the hips.
        return lerp(math.radians(44), math.radians(98), smoothstep(waist + 0.06, waist - 0.04, z))

    cols = 40
    rows = [k / 36 for k in range(37)]

    def thetas(v):
        z = lerp(top, hem, v)
        a = half_angle(z)
        return [lerp(-a, a, j / (cols - 1)) % TAU for j in range(cols)]

    def z_of(v, t):
        return lerp(top, hem, v)

    def clearance(z, t):
        return 0.014 + 0.026 * smoothstep(waist, hem, z)

    def hang_below(t):
        return waist + 0.15

    def flare(z, t):
        return 0.03

    # Canvas is stiff: few, broad folds.
    depth = lambda z: 0.014 * smoothstep(waist, hem, z)
    grid = c.drape(rows, thetas, z_of, centre_of, clearance, hang_below, flare, _drapery(depth, 9, 2.2), smooth=4,
                   arms=False)
    # One panel across both legs: the middle blends them widely (it is closed, it cannot part like a coat's fronts);
    # the correctives (correct.py) drape it over a seated lap and a step.
    weights = skirt_weights(c, centre_of, leg_start=waist - 0.02, leg_depth=0.25, front_blend=0.09, back_blend=0.12,
                            back_hang=0.0)
    # The bib in the agent's colour (DECISIONS 264), the skirt below in the stained canvas: cut at the row nearest the
    # tool belt, which hides the seam.
    belt_z = waist + 0.005
    bib = c.remember(min(range(len(grid)), key=lambda i: abs(grid[i][cols // 2].z - belt_z)))
    body.m.sheet(grid[:bib + 1], "Accent", weights, thickness=0.006, inside=_level(centre_of))
    body.m.sheet(grid[bib:], "Canvas", weights, thickness=0.006, inside=_level(centre_of))
    # Pockets: two patches on the skirt, a little proud of it, with tool handles standing out of them.
    for sign in (-1, 1):
        rows_p = []
        for i in range(6):
            v = lerp(0.5, 0.68, i / 5)
            line = []
            for j in range(7):
                u = lerp(0.1, 0.36, j / 6) * sign
                p = _on_grid(grid, v, 0.5 + 0.5 * u)
                n = (p - centre_of(p.z))
                n.z = 0
                line.append(p + n.normalized() * 0.006)
            rows_p.append(line if sign > 0 else list(reversed(line)))
        body.m.sheet(rows_p, "Canvas", weights, thickness=0.004, inside=_level(centre_of))
        mouth = _on_grid(grid, 0.5, 0.5 + 0.5 * 0.2 * sign)
        out = mouth - centre_of(mouth.z)
        out.z = 0
        out.normalize()
        for k, (dx, length, rad, mat) in enumerate(((0.0, 0.11, 0.008, "Leather"), (0.035, 0.085, 0.006, "Steel"))):
            across = UP.cross(out).normalized() * (dx * sign)
            base = mouth + out * 0.015 + across - UP * 0.05
            body.m.capsule(base, base + UP * length + out * 0.01, rad, mat, weights(base), 8, cap_rings=2, middle=2)
    # The straps: from the bib's top corners over the shoulders, crossing on the back, round to the belt; webbing in
    # the agent's colour (`Accent`, DECISIONS 262), so it reads front and back.
    W = abs((r.head("upper_arm.L") - chest).dot(c.side))
    belt_z = waist + 0.005
    strap_w = lambda p: normalize_weights(c.trunk(p))
    for sign in (1, -1):
        corner = grid[0][2] if sign < 0 else grid[0][-3]
        corner_theta = math.atan2((corner - centre_of(corner.z)).dot(c.side), (corner - centre_of(corner.z)).dot(c.front))
        over = _over_top(c, centre_of, 0.5 * W * sign, 0.0)
        points = [corner, _on_body(c, centre_of, corner_theta + 0.05 * sign, neck.z - 0.06, 0.012),
                  over + UP * 0.008]
        for t, z in ((math.pi - 0.62, neck.z - 0.08), (math.pi - 0.35, chest.z - 0.04), (math.pi, chest.z - 0.14),
                     (math.pi + 0.45, belt_z + 0.1), (math.pi + 0.78, belt_z)):
            # Clear of the back plate's raised edges, so the straps lie on it rather than sinking into it.
            points.append(_on_body(c, centre_of, sign * t, z, 0.024))
        strap(c, points, 0.032, 0.005, "Accent", strap_w)
    # Where the straps cross on the back, a shield of the same canvas from the base of the neck down to the crossing
    # (DECISIONS 264): the straps run onto it over the shoulders and out of its point, and it carries the Mason's colour
    # across the back, where the straps alone were lost from across the water. Over the back plate, clear of its edges.
    shield_top = neck.z - 0.05
    shield_point = chest.z - 0.17

    def s_thetas(v):
        a = lerp(0.74, 0.07, v ** 0.9)
        return [math.pi - a + 2.0 * a * j / 16 for j in range(17)]

    shield = c.drape([k / 12 for k in range(13)], s_thetas, lambda v, t: lerp(shield_top, shield_point, v), centre_of,
                     lambda z, t: 0.031, lambda t: -9.0, arms=False, fitted=True)
    body.m.sheet(shield, "Accent", strap_w, thickness=0.005, inside=_level(centre_of))
    # The tool belt, over the apron at the waist, and what hangs on it.
    around = []
    for k in range(41):
        t = TAU * k / 40
        around.append(_on_body(c, centre_of, t, belt_z, 0.03 if abs(_wrap(t)) < math.radians(100) else 0.012))
    strap(c, around, 0.048, 0.007, "Leather", strap_w)
    front = _on_body(c, centre_of, 0.0, belt_z, 0.04)
    out = (front - centre_of(front.z)).normalized()
    out.z = 0
    out.normalize()
    across = UP.cross(out).normalized()
    # A brass buckle, the square and compasses on it in steel: the Mason's mark, read from the front.
    body.m.box(front, (UP, out, across), (0.026, 0.005, 0.026), "Brass", strap_w(front), bevel=0.004, steps=8)
    mark = front + out * 0.006
    for sd in (1.0, -1.0):
        body.m.capsule(mark + UP * 0.016, mark - UP * 0.014 + across * sd * 0.013, 0.0022, "Steel", strap_w(front), 6,
                       cap_rings=1, middle=1)
        body.m.capsule(mark - UP * 0.016 + across * sd * 0.001, mark + UP * 0.004 + across * sd * 0.017, 0.0022,
                       "Steel", strap_w(front), 6, cap_rings=1, middle=1)
    # The pouches ride behind the hips, one each side of the back, where a hand on an armrest or a thigh coming up
    # misses them (at the sides, a little behind the hips, a seated hand on the armrest lay on them: DECISIONS 184).
    for t, size in ((math.pi - 0.55, (0.06, 0.026, 0.046)), (math.pi + 0.5, (0.055, 0.025, 0.06))):
        at = _on_body(c, centre_of, t, belt_z - 0.06, 0.055)
        out = at - centre_of(at.z)
        out.z = 0
        out.normalize()
        across = UP.cross(out).normalized()
        body.m.box(at, (UP, out, across), size, "Leather", strap_w(at), bevel=0.01, steps=10)
        body.m.box(at + UP * size[0] * 0.55 + out * size[1] * 0.9, (UP, out, across), (size[0] * 0.4, 0.005, size[2] * 1.03),
                   "Leather", strap_w(at), bevel=0.004, steps=6)
    # A hammer in a loop behind the right hip.
    at = _on_body(c, centre_of, -2.1, belt_z - 0.02, 0.035)
    out = at - centre_of(at.z)
    out.z = 0
    out.normalize()
    w = strap_w(at)
    body.m.capsule(at + UP * 0.03, at - UP * 0.2, 0.011, "Leather", w, 8, cap_rings=2, middle=3)
    head = at + UP * 0.045
    body.m.box(head, (out, UP, out.cross(UP)), (0.014, 0.016, 0.055), "Steel", w, bevel=0.004, steps=6)


def _wrap(t):
    a = t % TAU
    return a - TAU if a > math.pi else a


def _on_body(c, centre_of, theta, z, gap):
    """A point `gap` outside the body (without its arms) at an angle round the trunk and a height."""
    centre = centre_of(z)
    centre = Vector((centre.x, centre.y, z))
    return centre + c.direction(theta) * (c.hull_reach(centre, theta, z, arms=False) + gap)


def _over_top(c, centre_of, across, forward):
    """The top of the shoulder `across` metres out from the spine (toward the figure's left if positive)."""
    base = centre_of(c.spine[4].z)
    start = Vector((base.x, base.y, c.spine[4].z + 0.3)) + c.side * across + c.front * forward
    hit = c.bvh.ray_cast(start, Vector((0, 0, -1)), 1.0)
    return hit[0] if hit[0] is not None else start - UP * 0.3


def _on_grid(grid, v, u):
    rows, cols = len(grid), len(grid[0])
    fi, fj = v * (rows - 1), u * (cols - 1)
    i, j = min(int(fi), rows - 2), min(int(fj), cols - 2)
    a, b = fi - i, fj - j
    p0 = grid[i][j].lerp(grid[i][j + 1], b)
    p1 = grid[i + 1][j].lerp(grid[i + 1][j + 1], b)
    return p0.lerp(p1, a)


def strap(c, points, width, thickness, material, weights, segments=None):
    """A flat band along a smoothed path of points, lying on the body (its face toward the outside)."""
    # Catmull-Rom through the points.
    path = []
    n = len(points)
    steps = 6
    for k in range(n - 1):
        p0, p1, p2, p3 = points[max(k - 1, 0)], points[k], points[k + 1], points[min(k + 2, n - 1)]
        for s in range(steps):
            t = s / steps
            t2, t3 = t * t, t * t * t
            path.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
    path.append(points[-1])
    grid = [[], []]
    for k, p in enumerate(path):
        tangent = (path[min(k + 1, len(path) - 1)] - path[max(k - 1, 0)]).normalized()
        out = p - c.hips.lerp(c.spine[4], smoothstep(c.hips.z, c.spine[4].z, p.z))
        out.z *= 0.3
        across = tangent.cross(out).normalized()
        grid[0].append(p + across * width * 0.5)
        grid[1].append(p - across * width * 0.5)
    grid = [[grid[0][k], grid[1][k]] for k in range(len(path))]
    c.m.sheet(grid, material, weights, thickness=thickness,
              inside=_level(lambda z: c.hips.lerp(c.spine[4], smoothstep(c.hips.z, c.spine[4].z, z))))


# ---- the Mailman's cape and satchel -----------------------------------------------------------

def cape(body):
    """A hooded oilskin poncho, after the reference: a soft hood up over the faceless head with the face open, a
    loose cowl of cloth gathered round the throat, and a poncho falling from the shoulders in a diamond, to a point
    below the hips in front and behind and only to the elbows at the sides, so the arms move free beneath it. Over
    the shoulders it rides on the arms; front and back hang from the chest."""
    c = _ctx(body)
    r = c.r
    b = body.b
    neck = r.head("neck")
    shoulder = r.head("upper_arm.L").z
    elbow = r.head("forearm.L").z
    hips = c.hips
    ho, h_along, h_front, h_side = r.axes("head")
    crown = (ho + h_along * (b.head_height - b.head_drop)).z
    chin = (ho - h_along * b.head_drop).z
    # The hood lies close over the crown (a draped cowl, not a peak standing up) and falls back behind the head.
    pad = 0.011
    top = crown + pad
    hem_point_front = hips.z - 0.2
    hem_point_back = hips.z - 0.25
    hem_side = elbow - 0.01
    head_centre = ho + h_front * b.head_forward
    # The hood ends under the chin, where the cowl takes over: so the head stands as its own rounded form above the
    # shoulders instead of the cloth running in one slope from the crown to the shoulder points.
    throat = chin - 0.012

    def hem(t):
        # The diamond: the front point a little to one side, like cloth thrown over a shoulder.
        c_ = math.cos(t - 0.12)
        point = hem_point_front if c_ >= 0 else hem_point_back
        # Rounded rather than a sharp diamond, and uneven, as a cloth thrown on.
        return lerp(hem_side, point, abs(c_) ** 1.15) + 0.025 * math.sin(3.0 * t + 0.7) * (1.0 - abs(c_))

    def centre_of(z):
        if z >= neck.z:
            # Over the head the hood's axis leans back a little: it hangs behind the head, close in front.
            back = -c.front * (0.012 * smoothstep(chin + 0.02, crown - 0.03, z))
            return head_centre.lerp(neck, smoothstep(chin + 0.05, neck.z, z)) + back
        return hips.lerp(neck, smoothstep(hips.z, neck.z, z))

    def opening(z):
        # The face: open from the brow to under the chin; closed below.
        face = 62.0 * smoothstep(crown - 0.012, crown - 0.07, z) * smoothstep(chin - 0.04, chin + 0.03, z)
        return math.radians(max(face, 0.6))

    cols = 72
    rows = [k / 56 for k in range(57)]

    def z_at(v, t):
        # The first 38 % of the rows cover the hood (crown to throat), the rest the cowl and the poncho.
        if v <= 0.38:
            x = v / 0.38
            return lerp(top, throat, 1 - math.cos(x * math.pi / 2) ** 1.3 if x < 1 else 1.0)
        return lerp(throat, hem(t), (v - 0.38) / 0.62)

    def thetas(v):
        a = opening(z_at(v, 0.0))
        return [lerp(a, TAU - a, j / (cols - 1)) for j in range(cols)]

    def ring(v):
        return [TAU * j / cols for j in range(cols)]

    def clearance(z, t):
        if z > neck.z:
            # The hood stands a little off the head, fuller behind, where it is gathered; its lower edge puffs out
            # round the throat into the cowl.
            back = 0.5 - 0.5 * math.cos(t)
            cowl = 0.042 * smoothstep(chin + 0.06, chin - 0.01, z)
            return pad + 0.014 * back * smoothstep(crown, crown - 0.08, z) + cowl
        # The cowl rolls on, full and loose, round the base of the neck; over the shoulder points the cloth lies
        # close, so it slopes down from the cowl over the shoulders instead of squaring them off.
        cowl = 0.05 * smoothstep(shoulder + 0.005, neck.z + 0.01, z)
        return lerp(0.014, 0.034, smoothstep(shoulder, shoulder - 0.3, z)) + cowl

    def hang_below(t):
        # At the sides it lies on down the upper arm a little before it hangs free.
        return shoulder - 0.05 - 0.07 * abs(math.sin(t))

    def flare(z, t):
        # Oilskin falls close: a little fuller front and back than at the sides.
        return 0.045 * abs(math.cos(t)) + 0.012

    def depth(z):
        cowl = 0.014 * smoothstep(chin, neck.z - 0.06, z) * smoothstep(shoulder - 0.06, neck.z - 0.04, z)
        return 0.004 + cowl + 0.04 * smoothstep(shoulder - 0.08, hem_point_front + 0.05, z) ** 1.3

    folds = _heavy_drapery(depth, 10, 1.3, merge=lambda z: smoothstep(hem_point_front + 0.2, shoulder - 0.05, z))

    def dome(grid):
        # Over the crown the head's cross-section runs out: round the top rows down into a soft dome.
        start = crown - 0.04
        below = next(k for k in range(len(grid)) if grid[k][0].z <= start)
        for i, line in enumerate(grid[:below]):
            z = line[0].z
            u = min(1.0, (z - start) / (top - start))
            f = math.sqrt(max(0.0, 1.0 - u ** 2))
            centre = centre_of(z)
            for j in range(len(line)):
                base = grid[below][j]
                bd = Vector((base.x - centre.x, base.y - centre.y, 0.0))
                line[j] = Vector((centre.x, centre.y, z)) + bd * f
        return grid

    # The hood, open at the face, down into the cowl; the poncho closed all round from under the cowl.
    split = 0.38 + 0.62 * 0.06
    hood_rows = [r_ for r_ in rows if r_ <= split]
    poncho_rows = [0.38 + 0.62 * k / 44 * (1.0) for k in range(45)]
    poncho_rows = [max(r_, 0.38 + 0.62 * 0.02) for r_ in poncho_rows]
    grid = dome(c.drape(hood_rows, thetas, lambda v, t: z_at(v, t), centre_of, clearance, hang_below, flare, folds))
    # The corner over each shoulder rounded off, so the poncho slopes from the cowl over the arm, not a box.
    poncho = c.drape(poncho_rows, ring, lambda v, t: z_at(v, t), centre_of, clearance, hang_below, flare, folds,
                     round_band=(shoulder - 0.16, shoulder + 0.05, 5))
    trunk = cloth_weights(c, arms=0.0, legs=0.35, leg_start=hips.z - 0.03)

    def weights(p):
        w = trunk(p)
        # The cloth over the shoulders and arms rides on the upper arms: most at the sides, little at the points.
        w = ride_arms(c, w, p, neck.z, shoulder)
        # The hood rides the head; below the chin it hands over to the neck and the chest.
        on_head = smoothstep(neck.z + 0.01, chin + 0.03, p.z)
        if on_head > 0:
            w = mix(mix(w, {Rig.full("neck"): 1.0}, 0.4 * smoothstep(shoulder, neck.z, p.z)), {Rig.full("head"): 1.0},
                    on_head)
        return normalize_weights(w)

    # The hood in the agent's colour (DECISIONS 264), inside and out: its inside shows round the face and under its hem.
    body.m.sheet(grid, "Accent", weights, thickness=0.008, inside=_level(centre_of))
    # The hood's edge bound in the agent's colour (`Accent`, DECISIONS 262) where it frames the face, a little proud.
    open_rows = [i for i, v in enumerate(hood_rows) if opening(z_at(v, 0.0)) > math.radians(4.0)]
    first = c.remember(open_rows[0])
    last = c.remember(open_rows[-1] + 1)
    for edge in (0, 1):
        band = []
        for line in grid[first:last]:
            j0, j1 = (0, 4) if edge == 0 else (len(line) - 1, len(line) - 5)
            a, b = line[j0], line[j1]
            out = a - centre_of(a.z)
            out.z = 0
            out = out.normalized() * 0.004
            band.append([a + out, a.lerp(b, 0.5) + out, b + out] if edge == 0 else [b + out, b.lerp(a, 0.5) + out, a + out])
        body.m.sheet(band, "Accent", weights, thickness=0.005, inside=_level(centre_of))
    body.m.sheet(poncho, "Oilskin", weights, thickness=0.008, closed=True, inside=_level(centre_of))

    # The upper cape in the agent's colour (DECISIONS 264): a short shoulder cape over the poncho, as a mail coach's
    # driver wore over his greatcoat, from under the cowl to a rounded edge below the shoulders, deeper front and back
    # like the poncho's own diamond, standing a little off it at its edge so it reads as a layer of its own.
    def pelerine_edge(t):
        c_ = abs(math.cos(t - 0.12))
        return lerp(shoulder - 0.13, shoulder - (0.23 if math.cos(t - 0.12) >= 0 else 0.25), c_ ** 1.6)

    piece, stops = overlay(c, poncho, centre_of, pelerine_edge, weights, "Accent", push=0.004, stand=0.006, rows=12,
                           closed=True, thickness=0.006, inner_material="Oilskin")
    # The poncho, for laying the satchel and its strap on: the shoulder cape's outside where it lies (its rows down each
    # column, to its edge), so the strap runs over it, then the poncho.
    over = [list(line) for line in poncho]
    for j in range(len(poncho[0])):
        for i in range(int(stops[j]) + 1):
            f = i / max(stops[j], 1e-6) * (len(piece) - 1)
            k = min(int(f), len(piece) - 2)
            over[i][j] = piece[k][j].lerp(piece[k + 1][j], f - k)
    body.cape_grid = over
    body.cape_weights = trunk


def satchel(body):
    """A waxed-leather satchel at the hip on a strap from the opposite shoulder, lying on the poncho and riding
    with the body, not the arms: the strap runs up across the front, over the shoulder and down the back."""
    c = _ctx(body)
    r = c.r
    grid = body.cape_grid
    weigh = body.cape_weights
    left = 1.0 if (r.head("thigh.L") - c.hips).dot(c.side) > 0 else -1.0
    # Angles: 0 at the front, positive toward the figure's left. The bag on the left hip, the strap from the right.
    bag_theta = 0.62 * left
    shoulder_theta = -1.45 * left
    bag_z = c.hips.z + 0.02
    shoulder_z = r.head("upper_arm.L").z + 0.05
    centre, normal = _cape_at(c, grid, bag_theta, bag_z)
    normal.z = 0
    normal.normalize()
    up = Vector((0, 0, 1))
    across = up.cross(normal).normalized()
    centre = centre + normal * 0.035
    w = weigh(centre)
    body.m.box(centre, (up, normal, across), (0.1, 0.03, 0.13), "Leather", w, bevel=0.018, steps=14)
    flap = centre + normal * 0.03 + up * 0.04
    body.m.box(flap, (up, normal, across), (0.065, 0.006, 0.134), "Leather", w, bevel=0.006, steps=10)
    # Where the flap closes: attire.seal_and_horn presses a wax seal there.
    body.satchel_flap = (flap, normal, up, across, w)
    # The strap, from the bag's top corners: up across the front, over the shoulder, down the back.
    points = []
    steps = 16
    start_z = bag_z + 0.09
    for k in range(steps + 1):
        t = k / steps
        theta = lerp(bag_theta - 0.2 * left, shoulder_theta, t)
        z = lerp(start_z, shoulder_z, t ** 0.8)
        p, n = _cape_at(c, grid, theta, z)
        points.append(p + n * 0.008)
        if k == 11:
            # On the breast: attire.seal_and_horn's post horn.
            body.satchel_badge = (p + n * 0.008, n, weigh(p))
    back_end = bag_theta + 0.25 * left - TAU * left
    for k in range(1, steps + 1):
        t = k / steps
        theta = lerp(shoulder_theta, back_end, t)
        z = lerp(shoulder_z, start_z, t ** 1.25)
        p, n = _cape_at(c, grid, theta, z)
        points.append(p + n * 0.008)
    strap(c, points, 0.034, 0.005, "Leather", weigh)


def _cape_at(c, grid, theta, z):
    """The point on the poncho's outside at an angle and a height (searched down its rows), and its normal."""
    lo, hi = 0.0, 1.0
    for _ in range(30):
        mid = 0.5 * (lo + hi)
        if _on_ring_grid(grid, mid, (theta % TAU) / TAU).z > z:
            lo = mid
        else:
            hi = mid
    return _cape_point(c, grid, theta, 0.5 * (lo + hi))


def _cape_point(c, grid, theta, v):
    """A point on the cape's outside at an angle (0 front, positive toward +side) and row parameter v, with its
    outward normal."""
    cols = len(grid[0])
    u = (theta % TAU) / TAU
    p = _on_ring_grid(grid, v, u)
    du = 1.0 / cols
    pu = _on_ring_grid(grid, v, u + du) - _on_ring_grid(grid, v, u - du)
    pv = _on_ring_grid(grid, min(1.0, v + 0.03), u) - _on_ring_grid(grid, max(0.0, v - 0.03), u)
    n = pu.cross(pv).normalized()
    axis = c.hips.lerp(c.spine[4], smoothstep(c.hips.z, c.spine[4].z, p.z))
    axis.z = p.z
    if n.dot(p - axis) < 0:
        n = -n
    return p, n


def _on_ring_grid(grid, v, u):
    """A point on a closed grid (columns round a ring, u wrapping at 1)."""
    rows, cols = len(grid), len(grid[0])
    fi = v * (rows - 1)
    fj = (u % 1.0) * cols
    i, j = min(int(fi), rows - 2), int(fj) % cols
    a, b = fi - i, fj - int(fj)
    j2 = (j + 1) % cols
    p0 = grid[i][j].lerp(grid[i][j2], b)
    p1 = grid[i + 1][j].lerp(grid[i + 1][j2], b)
    return p0.lerp(p1, a)


def wear(body, piece):
    """Puts one piece on: a garment of this module, one of attire.py's (the fourth pass's dress and signatures), or
    one of era_attire.py's (the council's figures, DECISIONS 195)."""
    import attire
    import era_attire
    (globals().get(piece) or getattr(attire, piece, None) or getattr(era_attire, piece))(body)
