"""The fourth pass's clothes and signatures: the Analyst's own dress, the owner's knit, and one
detail for each founding agent tied to its role and to the world's thread of old books and old instruments
(DECISIONS 178). Built like clothes.py (cloth draped over the body by clothes.Context, skinned by where it lies), on
the same skeleton, for the same contract.

  * waistcoat, spectacles, red_string: the Analyst: a fitted charcoal waistcoat with brass buttons and welt pockets;
    round brass spectacles on the faceless head; three red pins in the breast with red thread wound between them, the
    end tucked into the pocket (the pin board's yarn, worn).
  * sweater: the owner: a charcoal knit with a rolled collar, ribbed cuffs and hem.
  * sun_disc: Genesis: a brass sun with twelve rays clasping the coat where the V closes.
  * square_compass: the Mason: a brass-stocked try-square and a pair of compasses carried behind the hips (the buckle
    marked with both is clothes.apron's).
  * seal_and_horn: the Mailman: a red wax seal on the satchel's flap and a small brass post horn on its strap.
"""
import math

from mathutils import Vector

from rig import Rig
from shapes import TAU, lerp, mix, smoothstep, normalize_weights
from clothes import UP, _ctx, _level, _on_body, cloth_weights, sleeve, strap, overlay


def _ring(m, centre, normal, radius, tube, material, weights, count=18):
    """A thin ring (a torus of short capsules) round `centre`, facing `normal`."""
    a = normal.orthogonal().normalized()
    b = normal.cross(a).normalized()
    points = [centre + (a * math.cos(TAU * k / count) + b * math.sin(TAU * k / count)) * radius for k in range(count)]
    for k in range(count):
        m.capsule(points[k], points[(k + 1) % count], tube, material, weights, 6, cap_rings=1, middle=1)


def _disc(m, centre, normal, radius, thickness, material, weights, segments=24):
    """A flat round plate with a softly rounded edge, facing `normal`."""
    a = normal.orthogonal().normalized()
    b = normal.cross(a).normalized()
    m.ellipsoid(centre, (normal, a, b), (thickness * 0.5, radius, radius), material, weights, segments, 6, exponent=5.0)


def _soft(amount, count):
    return lambda z, t: amount * math.sin(count * t + 3.0 * z)


# ---- the Analyst --------------------------------------------------------------------------------

def waistcoat(body):
    """A fitted charcoal waistcoat: a deep V to the breastbone, four brass buttons below, the fronts cut to points over
    the hips, two welt pockets; it follows the chest and the waist (fitted), over the shoulders to the arms' tops."""
    c = _ctx(body)
    r = c.r
    neck = r.head("neck")
    chest = r.head("spine.003")
    shoulder = r.head("upper_arm.L").z
    hips = c.hips
    top = neck.z - 0.005
    v_low = chest.z - 0.19
    hem = hips.z + 0.075
    armpit = shoulder - 0.1

    def top_at(t):
        # Cut away under the arms: the armholes drop to the armpit at the sides, the straps cross the shoulders.
        return lerp(top, armpit, smoothstep(0.88, 0.985, abs(math.sin(t))))

    def centre_of(z):
        return hips.lerp(neck, smoothstep(hips.z, neck.z, z))

    def opening(z):
        if z > v_low:
            return math.radians(lerp(7, 42, smoothstep(v_low, top, z) ** 0.8))
        return math.radians(1.2)

    cols = 60
    rows = [k / 34 for k in range(35)]

    def thetas(v):
        a = opening(lerp(top, hem, v))
        return [lerp(a, TAU - a, j / (cols - 1)) for j in range(cols)]

    def z_of(v, t):
        # The fronts come down to points over the hips.
        front = max(0.0, math.cos(t)) ** 3
        return lerp(top_at(t), hem - 0.035 * front, v)

    def clearance(z, t):
        return 0.009 + 0.005 * smoothstep(chest.z, hips.z, z) + 0.006 * abs(math.sin(t)) * smoothstep(shoulder - 0.05, shoulder - 0.15, z)

    def min_radius(z, t):
        return 0.05 if z > shoulder else 0.0

    grid = c.drape(rows, thetas, z_of, lambda z: centre_of(z), clearance, lambda t: -9.0, None,
                   _soft(0.0015, 7), min_radius=min_radius, arms=False, fitted=True, smooth=5)
    weights = cloth_weights(c, arms=0.0, legs=0.0, collar=top)
    # The waistcoat in the agent's colour, front and back (DECISIONS 264; its back alone was, 262), bound in the
    # charcoal wool down its fronts and round the V, a little proud, so its edge reads as cut cloth.
    body.m.sheet(grid, "Accent", weights, thickness=0.007, inside=_level(centre_of))
    for edge in (0, 1):
        band = []
        for line in grid:
            j0, j1 = (0, 2) if edge == 0 else (len(line) - 1, len(line) - 3)
            a, b = line[j0], line[j1]
            out = a - centre_of(a.z)
            out.z = 0
            out = out.normalized() * 0.0025
            band.append([a + out, a.lerp(b, 0.5) + out, b + out] if edge == 0 else [b + out, b.lerp(a, 0.5) + out, a + out])
        body.m.sheet(band, "Wool", weights, thickness=0.004, inside=_level(centre_of))
    body.vest_grid = grid
    body.vest_centre = centre_of
    m = body.m
    # Buttons down the closed front, and the welt pockets.
    for k in range(4):
        z = lerp(v_low - 0.01, hem + 0.04, k / 3)
        p = _on_body(c, centre_of, 0.0, z, clearance(z, 0.0) + 0.006)
        out = c.front
        m.ellipsoid(p, (out, c.side, UP), (0.003, 0.007, 0.007), "Brass", weights(p), 10, 5)
    for sd in (1, -1):
        for z, theta, width in ((hips.z + 0.07, 0.62, 0.05), (chest.z - 0.05, 0.55, 0.035)):
            if width < 0.04 and sd < 0:
                continue  # the breast pocket on the left only
            p = _on_body(c, centre_of, sd * theta, z, clearance(z, theta) + 0.006)
            out = p - centre_of(p.z)
            out.z = 0
            out.normalize()
            across = UP.cross(out).normalized()
            m.box(p, (UP, out, across), (0.006, 0.003, width), "Wool", weights(p), bevel=0.002, steps=4)
    body.vest_weights = weights


def spectacles(body):
    """Round brass spectacles on the faceless head, where eyes would be: two thin rims, a bridge over the seam, the
    arms back along the head's sides."""
    c = _ctx(body)
    r = c.r
    b = body.b
    m = body.m
    ho, along, front, side = r.axes("head")
    w = {Rig.full("head"): 1.0}
    eye = ho + along * (-b.head_drop + 0.53 * b.head_height)

    def surface(direction, start):
        hit = c.bvh.ray_cast(start + direction * 0.4, -direction, 0.6)
        return hit[0] if hit[0] is not None else start + direction * 0.09

    lens_r = 0.018
    rims = []
    for sd in (1.0, -1.0):
        # Where an eye would be: straight ahead of the face either side of the seam, the lens a little off it and
        # turned a touch outward with the face's curve.
        on = surface(front, eye + side * sd * 0.027)
        aim = (front + side * sd * 0.18).normalized()
        centre = on + front * 0.012
        _ring(m, centre, aim, lens_r, 0.0024, "Brass", w, 22)
        rims.append((centre, aim))
    (a, _), (b_, _) = rims
    mid = (a + b_) * 0.5 + front * 0.006 + along * 0.004
    m.capsule(a + (b_ - a).normalized() * lens_r, mid, 0.0022, "Brass", w, 6, cap_rings=1, middle=2)
    m.capsule(mid, b_ + (a - b_).normalized() * lens_r, 0.0022, "Brass", w, 6, cap_rings=1, middle=2)
    for (centre, aim), sd in zip(rims, (1.0, -1.0)):
        # Each arm from its hinge back along the side of the head, laid a little off its surface all the way.
        points = [centre + side * sd * lens_r]
        for k in range(1, 6):
            points.append(surface(side * sd, eye + front * (0.04 - 0.022 * k)) + side * sd * 0.006)
        for p, q in zip(points, points[1:]):
            m.capsule(p, q, 0.0022, "Brass", w, 6, cap_rings=1, middle=1)


def red_string(body):
    """Three red-headed pins in the waistcoat's left breast with red thread wound between them, its end running down
    into the breast pocket: the investigator's board, carried."""
    c = _ctx(body)
    r = c.r
    m = body.m
    centre_of = body.vest_centre
    weights = body.vest_weights
    chest = r.head("spine.003")
    left = 1.0 if (r.head("thigh.L") - c.hips).dot(c.side) > 0 else -1.0
    pins = []
    for theta, dz in ((0.86, -0.02), (1.06, 0.03), (1.14, -0.05)):
        z = chest.z + dz - 0.03
        p = _on_body(c, centre_of, left * theta, z, 0.018)
        out = p - centre_of(p.z)
        out.z = 0
        out.normalize()
        m.capsule(p - out * 0.006, p + out * 0.006, 0.0012, "Steel", weights(p), 5, cap_rings=1, middle=1)
        m.ellipsoid(p + out * 0.008, (out, c.side, UP), (0.005, 0.005, 0.005), "Wax", weights(p), 10, 5)
        pins.append(p + out * 0.004)
    path = pins + [pins[0], _on_body(c, centre_of, left * 0.55, chest.z - 0.05, 0.02)]
    for a, b in zip(path, path[1:]):
        m.capsule(a, b, 0.0013, "Wax", weights(a), 5, cap_rings=1, middle=2)


# ---- the owner ----------------------------------------------------------------------------------

def sweater(body):
    """A charcoal knit with a rolled collar standing round the neck, close over the chest, easing at the waist into a
    ribbed band at the hips; sleeves to the wrists with ribbed cuffs. It lies over the shoulders' caps, the sleeves
    tucked under it, like Genesis' coat."""
    c = _ctx(body)
    r = c.r
    neck = r.head("neck")
    chest = r.head("spine.003")
    shoulder = r.head("upper_arm.L").z
    armpit = shoulder - 0.09
    hips = c.hips
    top = neck.z + 0.05
    hem = hips.z + 0.01

    def centre_of(z):
        return hips.lerp(neck, smoothstep(hips.z, neck.z, z))

    cols = 60
    rows = [k / 36 for k in range(37)]

    def ring(v):
        # The knit's seam down the middle of the back, where a sweater has none to see.
        return [math.pi + TAU * j / cols for j in range(cols)]

    def z_of(v, t):
        return lerp(top, hem, v)

    def clearance(z, t):
        over_cap = 0.005 * abs(math.sin(t)) * smoothstep(armpit, shoulder, z)
        ease = 0.006 * smoothstep(chest.z - 0.1, hips.z + 0.1, z) * (1.0 - smoothstep(hips.z + 0.05, hem, z))
        return 0.008 + over_cap + ease

    def min_radius(z, t):
        # The rolled collar: a soft tube standing round the neck.
        if z > shoulder:
            return lerp(0.044, 0.05, smoothstep(top, neck.z, z))
        return 0.0

    grid = c.drape(rows, ring, z_of, centre_of, clearance, lambda t: -9.0, None, _soft(0.0012, 9),
                   min_radius=min_radius, arms=False, arms_above=armpit, fitted=True, smooth=5,
                   round_band=(armpit - 0.05, shoulder + 0.05, 5))
    trunk = cloth_weights(c, arms=0.0, legs=0.0, collar=top)

    def weights(p):
        w = trunk(p)
        for sd in ("L", "R"):
            joint = r.head("upper_arm." + sd)
            near = 1.0 - smoothstep(0.06, 0.13, (p - joint).length)
            if near > 0:
                w = mix(w, {Rig.full("upper_arm." + sd): 1.0}, 0.6 * near)
        return normalize_weights(w)

    body.m.sheet(grid, "Knit", weights, thickness=0.008, closed=True, inside=_level(centre_of))
    # The ribbed band at the hem and the roll of the collar, each a little proud; the collar in the agent's colour
    # (`Accent`, DECISIONS 262).
    for rows_at, push, material in ((range(len(grid) - 4, len(grid)), 0.004, "Knit"), (range(0, 5), 0.006, "Accent")):
        band = []
        for i in rows_at:
            line = []
            for p in grid[i]:
                out = p - centre_of(p.z)
                out.z = 0
                line.append(p + out.normalized() * push)
            band.append(line)
        body.m.sheet(band, material, weights, thickness=0.006, closed=True, inside=_level(centre_of))
    for sd in ("L", "R"):
        sleeve(c, body, sd, "Knit", top_radius=0.045, elbow_radius=0.047, cuff_radius=0.034, past=0.0, tuck=(0.035, 0.8))

    # A knitted yoke in the agent's colour (DECISIONS 264), kept modest: from the collar to just past the shoulders,
    # its lower edge stepped in points round the body like a Nordic sweater's yoke pattern; over the sleeves' tops.
    def yoke_edge(t):
        tooth = abs(((t * 15.0 / TAU) % 1.0) - 0.5) * 2.0
        return shoulder - 0.075 - 0.02 * tooth

    overlay(c, grid, centre_of, yoke_edge, weights, "Accent", push=0.003, rows=10, closed=True, thickness=0.004)


# ---- the founding three's signatures ------------------------------------------------------------

def sun_disc(body):
    """Genesis: a brass sun of twelve rays clasping the coat where its V closes over the robe."""
    c = _ctx(body)
    r = c.r
    m = body.m
    grid = body.coat_grid
    chest = r.head("spine.003")
    w = normalize_weights(c.trunk(chest))
    z = chest.z - 0.17
    row = min(range(len(grid)), key=lambda i: abs(grid[i][0].z - z))
    a, b = grid[row][0], grid[row][-1]
    centre = (a + b) * 0.5
    n = Vector((c.front.x, c.front.y, 0.0)).normalized()
    centre = centre + n * 0.016
    _disc(m, centre, n, 0.021, 0.007, "Brass", w)
    _ring(m, centre + n * 0.004, n, 0.015, 0.0018, "Brass", w, 16)
    side = UP.cross(n).normalized()
    for k in range(12):
        angle = TAU * k / 12
        d = side * math.cos(angle) + UP * math.sin(angle)
        length = 0.026 if k % 2 == 0 else 0.017
        m.capsule(centre + d * 0.022, centre + d * (0.022 + length), 0.0026 if k % 2 == 0 else 0.002, "Brass", w, 6,
                  cap_rings=1, middle=1, radius_b=0.0008)


def square_compass(body):
    """The Mason: a try-square (brass stock, steel blade) slid into the tool belt behind the right hip, and a pair of
    compasses (steel legs on a brass head) hanging behind the left: the mason's two instruments, where a seated thigh
    or a hand on an armrest never comes."""
    c = _ctx(body)
    r = c.r
    m = body.m
    hips = c.hips
    belt_z = hips.z + 0.17 + 0.005
    centre_of = lambda z: hips.lerp(r.head("spine.003"), smoothstep(hips.z, r.head("spine.003").z, z))
    left = 1.0 if (r.head("thigh.L") - hips).dot(c.side) > 0 else -1.0
    w = lambda p: normalize_weights(c.trunk(p))
    # The square: its stock upright in the belt, the blade reaching forward and down along the apron's side.
    at = _on_body(c, centre_of, -1.95 * left, belt_z - 0.02, 0.05)
    out = at - centre_of(at.z)
    out.z = 0
    out.normalize()
    across = UP.cross(out).normalized()
    stock_top = at + UP * 0.05
    m.box(stock_top - UP * 0.07, (UP, out, across), (0.075, 0.006, 0.014), "Brass", w(at), bevel=0.003, steps=6)
    blade = stock_top - UP * 0.135 + across * (0.0)
    m.box(blade + across * (-left) * 0.07, (across, out, UP), (0.08, 0.003, 0.011), "Steel", w(at), bevel=0.001, steps=4)
    # The compasses: two legs from a round brass head, spread a little, hanging from the belt.
    head = _on_body(c, centre_of, 2.0 * left, belt_z - 0.03, 0.05)
    out = head - centre_of(head.z)
    out.z = 0
    out.normalize()
    across = UP.cross(out).normalized()
    _disc(m, head, out, 0.011, 0.008, "Brass", w(head))
    m.ellipsoid(head + UP * 0.014, (UP, out, across), (0.006, 0.004, 0.004), "Brass", w(head), 8, 4)
    for sd in (1.0, -1.0):
        foot = head - UP * 0.15 + across * sd * 0.03 + out * 0.012
        m.capsule(head, foot, 0.0042, "Steel", w(head), 8, cap_rings=2, middle=3, radius_b=0.0012)


def seal_and_horn(body):
    """The Mailman: a red wax seal pressed on the satchel's flap (an uneven round, a little proud), and a small brass
    post horn on the satchel's strap at the breast."""
    c = _ctx(body)
    m = body.m
    flap, normal, up, across, w = body.satchel_flap
    seal = flap + normal * 0.009 - up * 0.045
    _disc(m, seal, normal, 0.019, 0.006, "Wax", w, 18)
    _disc(m, seal + normal * 0.0035, normal, 0.012, 0.004, "Wax", w, 14)
    # The horn: a coiled tube, its mouth flared, on the strap where it crosses the chest.
    at, n, hw = body.satchel_badge
    centre = at + n * 0.012
    side = UP.cross(n).normalized()
    points = []
    for k in range(15):
        t = k / 14
        angle = lerp(0.3, TAU * 0.92, t)
        radius = lerp(0.012, 0.017, t)
        points.append(centre + (side * math.cos(angle) + UP * math.sin(angle)) * radius)
    for a, b in zip(points, points[1:]):
        m.capsule(a, b, 0.0023, "Brass", hw, 6, cap_rings=1, middle=1)
    mouth = points[-1]
    flare_to = mouth + side * 0.016 - UP * 0.004
    m.capsule(mouth, flare_to, 0.0025, "Brass", hw, 8, cap_rings=1, middle=2, radius_b=0.0075)
    m.capsule(points[0], points[0] - side * 0.01, 0.002, "Brass", hw, 6, cap_rings=1, middle=1)
