"""The council's figures' clothes (DECISIONS 195): each member of the owner's council dressed as its own time and place,
built like clothes.py and attire.py (cloth draped over the body by clothes.Context, skinned by where it lies, draped
again seated and stepping as blend shapes by correct.py), on the same skeleton, for the same contract. Readable from
across the room: each figure is told by its silhouette and one colour.

  * chiton, himation_cream / himation_ochre: Athens, the 4th century BC. A sleeveless tunic to mid-calf, belted; over
    it the himation, a rectangle of wool worn as the statues wear it: over the left shoulder, under the right arm,
    its weight across the back, the right shoulder and arm free. Plato's in undyed cream wool, Aristotle's in ochre.
  * frock_black, moustache: Nietzsche, the 1880s. A black frock coat to the knee buttoned high, a standing collar,
    sleeves; the walrus moustache on the faceless head.
  * frock_blue, shoulder_straps, slouch_hat: Grant, 1864. A Union officer's dark-blue frock coat with two rows of
    brass buttons, the straps of rank on the shoulders, a black slouch hat.
  * vest_pale, frock_grey, watch_chain, top_hat: Rockefeller, the 1870s and 80s. A charcoal frock coat open over a
    pale waistcoat with a brass watch chain, a silk top hat.
  * shirt, suit_jacket: the Contrarian: a charcoal suit jacket open over a white shirt, no tie (its dossier's note).
  * zip_jacket: the Deployer: a fitted dark technical quarter-zip with a standing collar.
  * hoodie: the Toolmaker: a heavy dark hoodie, the hood lying back, a kangaroo pocket, drawstrings.
The lenses are methods, not people: plain clothes and nothing of a face.
"""
import math

from mathutils import Vector

from rig import Rig
from shapes import TAU, lerp, mix, smoothstep, normalize_weights
from clothes import (UP, ride_arms, _ctx, _level, _heavy_drapery, _on_body, _wrap, cloth_weights, skirt_weights,
                     sleeve, strap)
from attire import _soft


def _revolve(m, origin, along, front, side, profile, material, weights, segments=24, inside_r=0.0):
    """A turned form on the head: `profile` [(radius, height along the axis), ...] from the bottom up, revolved about
    `along` through `origin`; a closed sheet, its inner face toward the axis."""
    grid = []
    for radius, h in profile:
        centre = origin + along * h
        line = [centre + (front * math.cos(TAU * j / segments) + side * math.sin(TAU * j / segments)) * max(radius, 0.002)
                for j in range(segments)]
        grid.append(line)
    m.sheet(grid, material, weights, thickness=0.004, closed=True, inside=lambda p: origin + along * (p - origin).dot(along))


# ---- Athens ---------------------------------------------------------------------------------------------------------

def chiton(body, material="Linen", hem_below_knee=0.14):
    """A sleeveless tunic from the shoulders to mid-calf: pinned at the shoulders (the neck low before and behind),
    falling straight and full, gathered by a cord at the waist with the cloth bloused over it."""
    c = _ctx(body)
    r = c.r
    neck = r.head("neck")
    chest = r.head("spine.003")
    shoulder = r.head("upper_arm.L").z
    hips = c.hips
    knee = 0.5 * (r.head("shin.L").z + r.head("shin.R").z)
    hem = knee - hem_below_knee
    waist = hips.z + 0.1

    def centre_of(z):
        feet = 0.5 * (r.head("foot.L") + r.head("foot.R"))
        toward = Vector((feet.x - hips.x, feet.y - hips.y, 0.0))
        if toward.length > 0.08:
            toward = toward.normalized() * 0.08
        low = hips + toward * (0.55 * smoothstep(hips.z, 0.2, z))
        return low.lerp(neck, smoothstep(hips.z, neck.z, z))

    cols = 64
    rows = [k / 44 for k in range(45)]

    def ring(v):
        return [TAU * j / cols for j in range(cols)]

    def top_at(t):
        # Low before and behind, up to the pins at the shoulders.
        return lerp(shoulder + 0.02, chest.z + 0.02, abs(math.cos(t)) ** 1.5)

    def z_of(v, t):
        return lerp(top_at(t), hem, v)

    def clearance(z, t):
        blouse = 0.03 * math.exp(-((z - waist - 0.04) / 0.05) ** 2)
        ease = 0.03 * max(0.0, math.cos(t)) * smoothstep(hips.z, hips.z - 0.3, z)
        return lerp(0.012, 0.03, smoothstep(chest.z, hips.z - 0.2, z)) + blouse + ease

    def hang_below(t):
        return lerp(chest.z - 0.05, shoulder - 0.14, abs(math.sin(t)) ** 2)

    def flare(z, t):
        return 0.012

    # Long vertical folds, shallow: the chiton shows only at the right shoulder and below the himation's hem, and its
    # crests must stay under the himation (the first round's deeper, noisy folds poked through it in spots).
    depth = lambda z: 0.003 * smoothstep(shoulder, chest.z, z) + 0.011 * smoothstep(waist, hem + 0.1, z)
    folds = _long_folds(depth, 11, 0.7)
    grid = c.drape(rows, ring, z_of, centre_of, clearance, hang_below, flare, folds, arms=False,
                   arms_above=shoulder - 0.08, round_band=(shoulder - 0.08, shoulder + 0.04, 3))
    weights = skirt_weights(c, centre_of, leg_start=hips.z + 0.03, leg_depth=0.24, collar=shoulder + 0.02)
    body.m.sheet(grid, material, weights, thickness=0.008, closed=True, inside=_level(centre_of))
    body.chiton_centre = centre_of
    body.chiton_clearance = clearance
    # (The cord at the waist lies under the blousing, unseen; modelled, it rode into a raised thigh at a desk.)


def _long_folds(depth, count, seed=0.0):
    """Long vertical folds of wool hanging from a shoulder: broad rounded ridges between narrow valleys, a little uneven
    in spacing round the body but the same all the way down (no radial ripple, no noise along the fall), `depth(z)`
    deep."""
    def folds(z, t):
        d = depth(z)
        if d <= 0:
            return 0.0
        x = count * t + 0.6 * math.sin(t + seed) + 0.25 * math.sin(3.0 * t + 2.0 * seed)
        valley = (0.5 - 0.5 * math.cos(x)) ** 2.2
        return d * (0.55 - valley)
    return folds


def _himation(body, material):
    """The mantle: a rectangle of wool over the left shoulder, across the back, under the right arm and back over the
    left shoulder, so its top edge runs on a slant from the left shoulder down to the right armpit; it hangs to
    mid-calf in heavy diagonal folds. The right shoulder and arm are free (the chiton shows there)."""
    c = _ctx(body)
    r = c.r
    neck = r.head("neck")
    chest = r.head("spine.003")
    shoulder = r.head("upper_arm.L").z
    hips = c.hips
    knee = 0.5 * (r.head("shin.L").z + r.head("shin.R").z)
    hem = knee - 0.2
    left = 1.0 if (r.head("thigh.L") - hips).dot(c.side) > 0 else -1.0
    left_theta = left * math.pi / 2  # the angle round the body of the left shoulder
    centre_of = body.chiton_centre if hasattr(body, "chiton_centre") else (lambda z: hips.lerp(neck, smoothstep(hips.z, neck.z, z)))

    def top_at(t):
        # High over the left shoulder, down to the right armpit, the slant between.
        d = abs(_wrap(t - left_theta)) / math.pi  # 0 at the left shoulder, 1 at the right side
        return lerp(neck.z + 0.04, shoulder - 0.2, smoothstep(0.1, 0.85, d))

    cols = 72
    rows = [k / 44 for k in range(45)]

    def ring(v):
        return [left_theta + math.pi + TAU * j / cols for j in range(cols)]  # the seam under the right arm

    def z_of(v, t):
        return lerp(top_at(t), hem - 0.03 * (0.5 - 0.5 * math.cos(t)), v)

    def clearance(z, t):
        under = body.chiton_clearance(z, t) if hasattr(body, "chiton_clearance") else 0.02
        over_cap = 0.02 * max(0.0, math.cos(_wrap(t - left_theta))) * smoothstep(shoulder - 0.12, shoulder + 0.02, z)
        # Clear of the chiton's own folds (at most 0.011 m deep) and its thickness.
        return under + 0.02 + over_cap + 0.008 * smoothstep(hips.z, hem + 0.2, z)

    def min_radius(z, t):
        return 0.055 if z > shoulder else 0.0

    def hang_below(t):
        return lerp(chest.z - 0.02, shoulder - 0.22, abs(math.sin(_wrap(t - left_theta))) ** 2)

    def flare(z, t):
        # Always a little more than the chiton's under it, so the chiton never comes through.
        return 0.022 + 0.008 * (0.5 - 0.5 * math.cos(t))

    # A few long vertical folds falling from the wrap, the same line all the way down (no ripple), deepening toward
    # the hem where the weight of the wool pulls them out.
    depth = lambda z: 0.005 * smoothstep(shoulder, chest.z - 0.1, z) + 0.032 * smoothstep(chest.z - 0.1, hem + 0.15, z) ** 1.2
    folds = _long_folds(depth, 8, 1.1)

    grid = c.drape(rows, ring, z_of, centre_of, clearance, hang_below, flare, folds, min_radius=min_radius, arms=False,
                   arms_above=shoulder - 0.1, round_band=(shoulder - 0.12, shoulder + 0.08, 6))
    skirt = skirt_weights(c, centre_of, leg_start=hips.z + 0.03, leg_depth=0.24, collar=neck.z + 0.04)

    def weights(p):
        w = skirt(p)
        return normalize_weights(ride_arms(c, w, p, neck.z, shoulder))

    body.m.sheet(grid, material, weights, thickness=0.011, closed=True, inside=_level(centre_of))
    # The loose end over the left shoulder: a panel hanging straight down the left front from the shoulder nearly to
    # the hem, one long vertical fold standing out of the drape.
    panel = []
    for i in range(len(rows)):
        line = []
        for dj in range(-4, 3):
            # The drape's own columns round the left shoulder (theta = left_theta at column cols / 2), lifted off it.
            p = grid[i][(cols // 2 + dj) % cols]
            axis = centre_of(p.z)
            out = Vector((p.x - axis.x, p.y - axis.y, 0.0))
            out = out.normalized() if out.length > 1e-6 else c.front
            line.append(p + out * (0.012 + 0.012 * rows[i]))
        panel.append(line)
    body.m.sheet(panel, material, weights, thickness=0.009, inside=_level(centre_of))


def himation_cream(body):
    _himation(body, "Cream")


def himation_ochre(body):
    _himation(body, "Ochre")


def chiton_dark(body):
    chiton(body, "LinenDark", 0.08)


# ---- the nineteenth century -------------------------------------------------------------------------------------------

def _frock(body, material, opening_top, opening_waist, rows_of_buttons, button_material="Horn", hem_above_knee=0.02):
    """A frock coat: fitted to the waist with a seam there, its skirts flaring to the knee, sleeves, a standing collar
    with lapels turned back from the opening; buttons down the front (one row, or two for a double-breasted coat)."""
    c = _ctx(body)
    r = c.r
    neck = r.head("neck")
    chest = r.head("spine.003")
    shoulder = r.head("upper_arm.L").z
    armpit = shoulder - 0.09
    hips = c.hips
    knee = 0.5 * (r.head("shin.L").z + r.head("shin.R").z)
    hem = knee + hem_above_knee
    waist = hips.z + 0.12
    top = neck.z + 0.04

    def centre_of(z):
        feet = 0.5 * (r.head("foot.L") + r.head("foot.R"))
        toward = Vector((feet.x - hips.x, feet.y - hips.y, 0.0))
        if toward.length > 0.08:
            toward = toward.normalized() * 0.08
        low = hips + toward * (0.55 * smoothstep(hips.z, 0.2, z))
        return low.lerp(neck, smoothstep(hips.z, neck.z, z))

    def opening(z):
        if z > waist:
            return math.radians(lerp(opening_waist, opening_top, smoothstep(waist, top, z) ** 0.9))
        return math.radians(lerp(opening_waist, 9, smoothstep(waist, hem, z)))

    cols = 72
    rows = [k / 46 for k in range(47)]

    def thetas(v):
        a = opening(lerp(top, hem, v))
        return [lerp(a, TAU - a, j / (cols - 1)) for j in range(cols)]

    def z_of(v, t):
        back = 0.5 - 0.5 * math.cos(t)
        return lerp(top, hem - 0.015 * back, v)

    def clearance(z, t):
        over_cap = 0.014 * abs(math.sin(t)) * smoothstep(armpit, shoulder, z)
        nip = -0.004 * math.exp(-((z - waist) / 0.05) ** 2)
        skirt = 0.03 * smoothstep(waist, hips.z - 0.2, z)
        ease = 0.03 * max(0.0, math.cos(t)) * smoothstep(hips.z, hips.z - 0.3, z)
        return 0.014 + over_cap + nip + skirt + ease

    def min_radius(z, t):
        if z > shoulder:
            return 0.05 + 0.018 * smoothstep(top, shoulder, z)
        return 0.0

    def hang_below(t):
        return lerp(waist + 0.02, armpit - 0.1, abs(math.sin(t)) ** 2)

    def flare(z, t):
        return 0.09 + 0.05 * (0.5 - 0.5 * math.cos(t))

    depth = lambda z: 0.004 * smoothstep(shoulder, chest.z - 0.1, z) + 0.04 * smoothstep(waist, hem + 0.08, z) ** 1.3
    hanging = _heavy_drapery(depth, 12, 0.6, merge=lambda z: smoothstep(hem + 0.2, waist - 0.05, z))

    def folds(z, t):
        edge = min(t, TAU - t) - opening(z)
        return hanging(z, t) * (0.4 + 0.6 * smoothstep(0.0, 0.5, edge))

    grid = c.drape(rows, thetas, z_of, centre_of, clearance, hang_below, flare, folds, min_radius=min_radius,
                   arms=False, arms_above=armpit, round_band=(armpit - 0.06, shoulder + 0.05, 3))
    skirt_w = skirt_weights(c, centre_of, leg_start=hips.z + 0.03, leg_depth=0.24, collar=top)

    def weights(p):
        w = skirt_w(p)
        for sd in ("L", "R"):
            joint = r.head("upper_arm." + sd)
            near = 1.0 - smoothstep(0.06, 0.13, (p - joint).length)
            if near > 0:
                w = mix(w, {Rig.full("upper_arm." + sd): 1.0}, 0.6 * near)
        return normalize_weights(w)

    body.coat_grid = grid
    body.frock_centre = centre_of
    body.frock_clearance = clearance
    body.frock_weights = weights
    body.m.sheet(grid, material, weights, thickness=0.011, inside=_level(centre_of))
    # The lapels: a band down each front edge from the collar to the waist, turned a little proud; the facings
    # below as a plainer band.
    for edge in (0, 1):
        band = []
        for i in range(len(grid)):
            line = grid[i]
            j0, j1 = (0, 4) if edge == 0 else (len(line) - 1, len(line) - 5)
            a, b = line[j0], line[j1]
            out = a - centre_of(a.z)
            out.z = 0
            lapel = 0.012 * smoothstep(waist - 0.02, chest.z - 0.08, a.z) * (1.0 - smoothstep(top - 0.06, top, a.z))
            out = out.normalized() * (0.004 + lapel)
            band.append([a + out, a.lerp(b, 0.5) + out, b + out] if edge == 0 else [b + out, b.lerp(a, 0.5) + out, a + out])
        body.m.sheet(band, material, weights, thickness=0.006, inside=_level(centre_of))
    # The buttons: one row down the middle, or two rows either side of it.
    m = body.m
    offsets = [0.0] if rows_of_buttons == 1 else [-0.07, 0.07]
    count = 5 if rows_of_buttons == 1 else 4
    for k in range(count):
        z = lerp(chest.z - 0.02, waist - 0.02, k / (count - 1))
        for off in offsets:
            p = _on_body(c, centre_of, off, z, clearance(z, 0.0) + 0.013)
            out = c.front
            m.ellipsoid(p, (out, c.side, UP), (0.0035, 0.009, 0.009), button_material, weights(p), 10, 5)
    for sd in ("L", "R"):
        # Roomy as Genesis' coat's sleeves are (an arm bent on an armrest pierced a closer cut at the elbow).
        sleeve(c, body, sd, material, top_radius=0.058, elbow_radius=0.06, cuff_radius=0.056, past=0.03, tuck=(0.012, 0.8))


def frock_black(body):
    _frock(body, "Broadcloth", 28, 6, 1, "Horn")


def frock_blue(body):
    _frock(body, "Serge", 24, 6, 2, "Brass", hem_above_knee=-0.02)


def frock_grey(body):
    _frock(body, "Worsted", 40, 18, 1, "Horn")


def vest_pale(body):
    """A pale waistcoat under an open coat: fitted, buttoned, to the hips (as the Analyst's, in dove grey)."""
    c = _ctx(body)
    r = c.r
    neck = r.head("neck")
    chest = r.head("spine.003")
    shoulder = r.head("upper_arm.L").z
    hips = c.hips
    top = neck.z - 0.005
    v_low = chest.z - 0.16
    hem = hips.z + 0.07
    armpit = shoulder - 0.1

    def top_at(t):
        return lerp(top, armpit, smoothstep(0.88, 0.985, abs(math.sin(t))))

    def centre_of(z):
        return hips.lerp(neck, smoothstep(hips.z, neck.z, z))

    def opening(z):
        if z > v_low:
            return math.radians(lerp(7, 40, smoothstep(v_low, top, z) ** 0.8))
        return math.radians(1.2)

    cols = 60
    rows = [k / 34 for k in range(35)]

    def thetas(v):
        a = opening(lerp(top, hem, v))
        return [lerp(a, TAU - a, j / (cols - 1)) for j in range(cols)]

    def z_of(v, t):
        front = max(0.0, math.cos(t)) ** 3
        return lerp(top_at(t), hem - 0.03 * front, v)

    def clearance(z, t):
        return 0.009 + 0.005 * smoothstep(chest.z, hips.z, z) + 0.006 * abs(math.sin(t)) * smoothstep(shoulder - 0.05, shoulder - 0.15, z)

    def min_radius(z, t):
        return 0.05 if z > shoulder else 0.0

    grid = c.drape(rows, thetas, z_of, centre_of, clearance, lambda t: -9.0, None, _soft(0.0015, 7),
                   min_radius=min_radius, arms=False, fitted=True, smooth=5)
    weights = cloth_weights(c, arms=0.0, legs=0.0, collar=top)
    body.m.sheet(grid, "Dove", weights, thickness=0.006, inside=_level(centre_of))
    body.vest_centre = centre_of
    body.vest_clearance = clearance
    body.vest_weights = weights
    m = body.m
    for k in range(5):
        z = lerp(v_low - 0.01, hem + 0.035, k / 4)
        p = _on_body(c, centre_of, 0.0, z, clearance(z, 0.0) + 0.006)
        m.ellipsoid(p, (c.front, c.side, UP), (0.003, 0.006, 0.006), "Brass", weights(p), 10, 5)


def watch_chain(body):
    """A brass chain in a shallow swag from a waistcoat button to the left pocket."""
    c = _ctx(body)
    r = c.r
    hips = c.hips
    m = body.m
    centre_of = body.vest_centre
    clearance = body.vest_clearance
    weights = body.vest_weights
    left = 1.0 if (r.head("thigh.L") - hips).dot(c.side) > 0 else -1.0
    z0 = hips.z + 0.17
    a = _on_body(c, centre_of, 0.0, z0, clearance(z0, 0.0) + 0.01)
    b = _on_body(c, centre_of, 0.6 * left, hips.z + 0.11, clearance(hips.z + 0.11, 0.6) + 0.01)
    points = []
    for k in range(9):
        t = k / 8
        p = a.lerp(b, t)
        p = p - UP * (0.035 * math.sin(math.pi * t))
        out = p - centre_of(p.z)
        out.z = 0
        points.append(_on_body(c, centre_of, math.atan2(out.dot(c.side), out.dot(c.front)), p.z, clearance(p.z, 0.0) + 0.012))
    for p, q in zip(points, points[1:]):
        m.capsule(p, q, 0.0025, "Brass", weights(p), 6, cap_rings=1, middle=1)
    m.ellipsoid(b, (c.front, c.side, UP), (0.003, 0.008, 0.008), "Brass", weights(b), 10, 5)


def shoulder_straps(body):
    """The straps of rank on the shoulders of the coat: a dark panel edged in brass on each, lying along the top of
    the shoulder from beside the collar out to the arm's cap (laid on the coat's own surface, point by point)."""
    c = _ctx(body)
    r = c.r
    m = body.m
    neck = r.head("neck")
    clearance = body.frock_clearance
    for sd in ("L", "R"):
        joint = r.head("upper_arm." + sd)
        outward = Vector((joint.x - neck.x, joint.y - neck.y, 0.0)).normalized()
        start = neck + outward * 0.045
        end = joint + outward * 0.03
        points = []
        for k in range(7):
            t = k / 6
            p = start.lerp(end, t)
            hit = c.bvh.ray_cast(Vector((p.x, p.y, joint.z + 0.3)), -UP, 0.6)
            top = hit[0] if hit[0] is not None else Vector((p.x, p.y, joint.z + 0.05))
            # Over the coat's cloth on the shoulder (its clearance there plus the strap's own lift).
            points.append(top + UP * (clearance(top.z, math.pi / 2) + 0.012))

        def weights(p, sd=sd, start=start, end=end):
            t = max(0.0, min(1.0, (p - start).dot(end - start) / max(1e-6, (end - start).length_squared)))
            return normalize_weights(mix({Rig.full("spine.003"): 1.0}, {Rig.full("upper_arm." + sd): 1.0}, 0.2 + 0.5 * t))

        strap(c, points, 0.048, 0.006, "Brass", weights)
        strap(c, [p + UP * 0.004 for p in points[1:-1]], 0.036, 0.005, "Navy", weights)


def _head_frame(body):
    c = _ctx(body)
    r = c.r
    b = body.b
    ho, along, front, side = r.axes("head")
    crown = ho + along * (b.head_height - b.head_drop) + front * b.head_forward
    return c, ho, along, front, side, crown


def slouch_hat(body):
    """A black felt slouch hat: a wide brim, a soft crown with a crease pinched in, on the head's crown."""
    c, ho, along, front, side, crown = _head_frame(body)
    base = crown - along * 0.045
    w = {Rig.full("head"): 1.0}
    profile = [(0.17, -0.004), (0.17, 0.0), (0.1, 0.004), (0.1, 0.012), (0.102, 0.06), (0.095, 0.1), (0.07, 0.125), (0.0, 0.13)]
    _revolve(body.m, base, along, front, side, profile, "FeltBlack", w, 28)
    # The band, and the crease: a shallow dent across the crown's top.
    _revolve(body.m, base, along, front, side, [(0.103, 0.012), (0.104, 0.03), (0.103, 0.032)], "Leather", w, 28)
    body.m.capsule(base + along * 0.128 - front * 0.06, base + along * 0.128 + front * 0.06, 0.012, "FeltBlack", w, 8, cap_rings=2, middle=3)


def top_hat(body):
    """A silk top hat: a narrow curled brim, a tall crown a little wider at the top, a band."""
    c, ho, along, front, side, crown = _head_frame(body)
    base = crown - along * 0.04
    w = {Rig.full("head"): 1.0}
    profile = [(0.135, 0.0), (0.138, 0.008), (0.086, 0.01), (0.086, 0.06), (0.09, 0.13), (0.092, 0.165), (0.0, 0.168)]
    _revolve(body.m, base, along, front, side, profile, "Silk", w, 28)
    _revolve(body.m, base, along, front, side, [(0.088, 0.012), (0.089, 0.03), (0.088, 0.032)], "Felt", w, 28)


def moustache(body):
    """The walrus moustache: a heavy brush below where the nose would be, its ends drooping past the corners."""
    c, ho, along, front, side, crown = _head_frame(body)
    b = body.b
    m = body.m
    w = {Rig.full("head"): 1.0}
    lip = ho + along * (-b.head_drop + 0.4 * b.head_height)

    def surface(direction, start):
        hit = c.bvh.ray_cast(start + direction * 0.4, -direction, 0.6)
        return hit[0] if hit[0] is not None else start + direction * 0.09

    on = surface(front, lip)
    centre = on + front * 0.012
    m.capsule(centre - side * 0.042, centre + side * 0.042, 0.013, "Hair", w, 10, cap_rings=2, middle=4, squash=0.75)
    for sd in (1.0, -1.0):
        end = surface(front, lip + side * sd * 0.045 - along * 0.02) + front * 0.01
        m.capsule(centre + side * sd * 0.03, end - along * 0.02, 0.009, "Hair", w, 8, cap_rings=2, middle=2)


# ---- the lenses -------------------------------------------------------------------------------------------------------

def _fitted_top(body, material, top, hem, collar_r, cuff=(0.052, 0.056, 0.042), thickness=0.008, ease=0.006, sleeves=True):
    """A fitted top over the trunk from `top` (the collar's height) to `hem`, a standing collar of `collar_r`,
    sleeves to the wrists. Returns (grid, centre_of, clearance, weights)."""
    c = _ctx(body)
    r = c.r
    neck = r.head("neck")
    chest = r.head("spine.003")
    shoulder = r.head("upper_arm.L").z
    armpit = shoulder - 0.09
    hips = c.hips

    def centre_of(z):
        return hips.lerp(neck, smoothstep(hips.z, neck.z, z))

    cols = 60
    rows = [k / 36 for k in range(37)]

    def ring(v):
        return [math.pi + TAU * j / cols for j in range(cols)]

    def z_of(v, t):
        return lerp(top, hem, v)

    def clearance(z, t):
        over_cap = 0.005 * abs(math.sin(t)) * smoothstep(armpit, shoulder, z)
        return 0.008 + over_cap + ease * smoothstep(chest.z - 0.1, hips.z + 0.1, z)

    def min_radius(z, t):
        if z > shoulder:
            return lerp(collar_r, collar_r + 0.006, smoothstep(top, neck.z, z))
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

    body.m.sheet(grid, material, weights, thickness=thickness, closed=True, inside=_level(centre_of))
    if sleeves:
        for sd in ("L", "R"):
            sleeve(c, body, sd, material, top_radius=cuff[0], elbow_radius=cuff[1], cuff_radius=cuff[2], past=0.0, tuck=(0.035, 0.8))
    return c, grid, centre_of, clearance, weights


def zip_jacket(body):
    """The Deployer's quarter-zip: a fitted dark technical top with a standing collar, the zip's teeth in a line down
    from the collar to the chest, a small chest pocket's seam."""
    c = _ctx(body)
    r = c.r
    neck = r.head("neck")
    chest = r.head("spine.003")
    hips = c.hips
    c, grid, centre_of, clearance, weights = _fitted_top(body, "Fleece", neck.z + 0.055, hips.z + 0.02, 0.046)
    m = body.m
    points = []
    for k in range(9):
        z = lerp(neck.z + 0.045, chest.z - 0.12, k / 8)
        points.append(_on_body(c, centre_of, 0.0, z, clearance(z, 0.0) + 0.006))
    for p, q in zip(points, points[1:]):
        m.capsule(p, q, 0.0022, "Steel", weights(p), 6, cap_rings=1, middle=1)
    pull = points[-1]
    m.box(pull - UP * 0.012, (UP, c.front, c.side), (0.012, 0.002, 0.005), "Steel", weights(pull), bevel=0.001, steps=3)


def hoodie(body):
    """The Toolmaker's hoodie: a heavy dark jersey, roomier than a sweater, the hood lying back on the shoulders in a
    rounded fold, a kangaroo pocket across the front, two drawstrings hanging from the neck."""
    c = _ctx(body)
    r = c.r
    neck = r.head("neck")
    chest = r.head("spine.003")
    shoulder = r.head("upper_arm.L").z
    hips = c.hips
    c, grid, centre_of, clearance, weights = _fitted_top(body, "Jersey", neck.z + 0.035, hips.z - 0.03, 0.05,
                                                         cuff=(0.058, 0.062, 0.048), thickness=0.01, ease=0.012)
    m = body.m
    # The hood, lying back: a rounded fold from the collar down onto the shoulder blades.
    hood_top = neck.z + 0.03
    hood_low = shoulder - 0.15

    def h_thetas(v):
        a = lerp(1.25, 0.35, v ** 1.25)
        return [math.pi - a + 2.0 * a * j / 20 for j in range(21)]

    def h_z(v, t):
        off = abs(_wrap(t - math.pi)) / 1.25
        return lerp(hood_top, hood_low, v) + 0.07 * off * v

    def h_clear(z, t):
        bulge = 0.028 * math.sin(math.pi * smoothstep(hood_top, hood_low, z))
        return clearance(z, t) + 0.022 + bulge

    trunk = cloth_weights(c, arms=0.0, legs=0.0, collar=hood_top)
    hood = c.drape([k / 14 for k in range(15)], h_thetas, h_z, centre_of, h_clear, lambda t: -9.0, None,
                   _soft(0.004, 5), min_radius=lambda z, t: 0.075 if z > shoulder else 0.0, fitted=True)
    m.sheet(hood, "Jersey", trunk, thickness=0.009, inside=_level(centre_of))
    rim = [p + (p - centre_of(p.z)).normalized() * 0.004 for p in hood[0]]
    strap(c, rim, 0.02, 0.012, "Jersey", trunk)
    # The kangaroo pocket: a panel across the front over the hips, its top edge a little proud.
    pocket = []
    for i in range(6):
        v = i / 5
        line = []
        for j in range(13):
            t = -0.75 + 1.5 * j / 12
            z = lerp(hips.z + 0.17, hips.z - 0.015, v)
            line.append(_on_body(c, centre_of, t, z, clearance(z, t) + 0.012 + 0.006 * (1.0 - v)))
        pocket.append(line)
    m.sheet(pocket, "Jersey", weights, thickness=0.008, inside=_level(centre_of))
    # The drawstrings from the hood's rim at the collar.
    for sd in (1.0, -1.0):
        a = _on_body(c, centre_of, 0.28 * sd, neck.z + 0.02, clearance(neck.z + 0.02, 0.28) + 0.014)
        bottom = _on_body(c, centre_of, 0.22 * sd, chest.z - 0.12, clearance(chest.z - 0.12, 0.22) + 0.012)
        m.capsule(a, bottom, 0.003, "Linen", weights(a), 6, cap_rings=1, middle=3)


def shirt(body):
    """A white shirt under an open jacket: fitted over the trunk, its collar open at the neck, no tie."""
    c = _ctx(body)
    r = c.r
    neck = r.head("neck")
    hips = c.hips
    c, grid, centre_of, clearance, weights = _fitted_top(body, "Shirt", neck.z + 0.04, hips.z + 0.02, 0.046, thickness=0.005,
                                                         ease=0.004, sleeves=False)
    body.shirt_centre = centre_of
    body.shirt_clearance = clearance
    # The collar's points, turned down either side of the open neck.
    m = body.m
    for sd in (1.0, -1.0):
        p = _on_body(c, centre_of, 0.3 * sd, neck.z + 0.01, clearance(neck.z + 0.01, 0.3) + 0.012)
        out = p - centre_of(p.z)
        out.z = 0
        out.normalize()
        m.box(p - UP * 0.02, (UP, out, UP.cross(out)), (0.025, 0.002, 0.018), "Shirt", weights(p), bevel=0.002, steps=4)


def suit_jacket(body):
    """The Contrarian's charcoal jacket: to below the hips, open in a long V over the shirt, lapels, sleeves."""
    c = _ctx(body)
    r = c.r
    neck = r.head("neck")
    chest = r.head("spine.003")
    shoulder = r.head("upper_arm.L").z
    armpit = shoulder - 0.09
    hips = c.hips
    top = neck.z + 0.03
    hem = hips.z - 0.14

    def centre_of(z):
        return hips.lerp(neck, smoothstep(hips.z, neck.z, z))

    def opening(z):
        return math.radians(lerp(8, 36, smoothstep(hips.z + 0.08, top, z) ** 0.9))

    cols = 66
    rows = [k / 36 for k in range(37)]

    def thetas(v):
        a = opening(lerp(top, hem, v))
        return [lerp(a, TAU - a, j / (cols - 1)) for j in range(cols)]

    def z_of(v, t):
        return lerp(top, hem - 0.01 * (0.5 - 0.5 * math.cos(t)), v)

    def clearance(z, t):
        under = body.shirt_clearance(z, t) if hasattr(body, "shirt_clearance") else 0.008
        over_cap = 0.012 * abs(math.sin(t)) * smoothstep(armpit, shoulder, z)
        return under + 0.012 + over_cap + 0.006 * smoothstep(chest.z, hips.z, z)

    def min_radius(z, t):
        return 0.05 + 0.012 * smoothstep(top, shoulder, z) if z > shoulder else 0.0

    def hang_below(t):
        return lerp(hips.z + 0.06, armpit - 0.1, abs(math.sin(t)) ** 2)

    def flare(z, t):
        return 0.05

    grid = c.drape(rows, thetas, z_of, centre_of, clearance, hang_below, flare, _soft(0.003, 7), min_radius=min_radius,
                   arms=False, arms_above=armpit, round_band=(armpit - 0.06, shoulder + 0.05, 3))
    trunk = cloth_weights(c, arms=0.0, legs=0.35, leg_start=hips.z, collar=top)

    def weights(p):
        w = trunk(p)
        for sd in ("L", "R"):
            joint = r.head("upper_arm." + sd)
            near = 1.0 - smoothstep(0.06, 0.13, (p - joint).length)
            if near > 0:
                w = mix(w, {Rig.full("upper_arm." + sd): 1.0}, 0.6 * near)
        return normalize_weights(w)

    body.m.sheet(grid, "Suit", weights, thickness=0.009, inside=_level(centre_of))
    for edge in (0, 1):
        band = []
        for i in range(len(grid)):
            line = grid[i]
            j0, j1 = (0, 4) if edge == 0 else (len(line) - 1, len(line) - 5)
            a, b = line[j0], line[j1]
            out = a - centre_of(a.z)
            out.z = 0
            lapel = 0.012 * smoothstep(hips.z + 0.1, chest.z - 0.05, a.z) * (1.0 - smoothstep(top - 0.05, top, a.z))
            out = out.normalized() * (0.004 + lapel)
            band.append([a + out, a.lerp(b, 0.5) + out, b + out] if edge == 0 else [b + out, b.lerp(a, 0.5) + out, a + out])
        body.m.sheet(band, "Suit", weights, thickness=0.006, inside=_level(centre_of))
    m = body.m
    for k in range(2):
        z = lerp(hips.z + 0.09, hips.z + 0.02, k)
        p = _on_body(c, centre_of, 0.0, z, clearance(z, 0.0) + 0.011)
        m.ellipsoid(p, (c.front, c.side, UP), (0.003, 0.008, 0.008), "Horn", weights(p), 10, 5)
    for sd in ("L", "R"):
        sleeve(c, body, sd, "Suit", top_radius=0.054, elbow_radius=0.06, cuff_radius=0.054, past=0.02, tuck=(0.012, 0.7))
