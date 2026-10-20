"""The ceramic body every Nordic android shares (docs/reference/nordic/round2/10_characters_A_ceramic.jpg): smooth
glazed shells with fine panel lines, over dark technical fabric where it bends.

The torso is one shell from the leg line to the base of the neck, laid along the curve of the spine and skinned
smoothly down it, so it bends a little like a body and never opens a crack: a narrow waist, ribs, a soft chest or
bust, shoulder blades, hips and the seat, a dark inset over the small of the back, a dark gusset in the groin. The
limbs are rigid shells, each on its own bone, shaped like muscle (a shoulder cap, the calf, the swell of the forearm)
and tucked over short dark fabric joints that are skinned across the bend, so a bent elbow shows dark cloth, not a
ball. Hands are small and slender. Each character changes the numbers in its `Build`, not the method; Builder's
work body (dark under-suit, ceramic plates, mechanical forearms and hands, boots) is the same body with its
switches on.

Panel lines are cut into the shells (`Mesh.shell` grooves), shaded in the vertex colour, which also carries a
little wear.
"""
import math
from mathutils import Vector

from rig import Rig
from shapes import Mesh, Path, TAU, lerp, smoothstep, along_chain, mix, table, normalize_weights, superellipse

FINGERS = ("f_index", "f_middle", "f_ring", "f_pinky")
SAMPLES = 24
# Panel lines: wide and dark enough to read at the distance the game is seen from (a figure a few hundred pixels
# tall), still fine up close: the groove's width (metres) and the shade of its floor in the vertex colour.
LINE = 0.0068
INK = 0.2
# The radius of the round top of the thigh (times Build.thigh), which the hips' width is measured from.
THIGH = 0.08


class Build:
    """A body's shape numbers. Radii in metres; factors relative to the slender townsfolk figure."""

    def __init__(self, **kw):
        # The head: an elongated egg, no face, one seam down the front and over the crown.
        self.head_height = 0.245
        self.head_width = 0.066      # half-width at the widest
        self.head_front = 0.081      # forward half-depth
        self.head_back = 0.09        # backward half-depth
        self.head_forward = 0.016    # how far the egg sits in front of the head joint
        self.head_drop = 0.046       # how far below the head joint the chin reaches
        # Groove half-widths (radians): the glowing floor, the ceramic lip. About a centimetre wide on the face, so
        # the agent's colour still reads as a line at 7 m (it was 4 mm, a white hairline even at 1.5 m; DECISIONS 262).
        self.seam = (0.08, 0.115)
        self.seam_depth = 0.0028
        # The seam's light on the glaze either side of it (radians from its middle): a film the game draws additive and
        # fading out, a soft glow round the line (`SeamGlow`; DECISIONS 262). 0: none.
        self.seam_glow = 0.21
        self.neck_radius = 0.028
        # Torso: factors on the shoulder span (chest) and the hip span (pelvis).
        self.chest_width = 1.0
        self.chest_depth = 1.0
        self.waist = 1.0             # waist half-width factor (on 0.105 m)
        self.waist_depth = 1.0
        self.pelvis_width = 1.0
        self.bust = 0.0              # a soft bust (the townsfolk's figure), metres
        self.pecs = 0.004            # flat chest plates
        self.glutes = 0.014
        self.torso_style = "shell"   # "shell": white with dark insets; "plates": dark under-suit, ceramic plates
        self.pelvis_dark = False     # Genesis' dark hip harness
        self.under_dark = 0.0        # the torso dark from the leg line up this share of it: a tunic under open clothes
        self.torso_seam = False      # a glowing line down the sternum (Genesis, after the reference)
        self.torso_seam_width = 0.04  # its half-width (radians round the torso): about a centimetre, like the head's
        # Limbs.
        self.deltoid = 1.0
        self.arm = 1.0               # upper arm and forearm thickness
        self.upper_arm_dark = False  # Builder: dark sleeve under a big ceramic shoulder cap
        self.forearm_mechanism = False
        self.hand = 1.0              # finger thickness
        self.hand_mechanism = False
        self.thigh = 1.0
        self.thigh_dark = False      # Builder's work trousers
        self.knee_mechanism = False
        self.shin = 1.0
        self.shin_dark = False       # dark legs under a long robe (Genesis): a parting front shows shadow, not glaze
        self.foot = 1.0
        self.boots = False
        self.limb_segments = 22
        self.wear = 1.0
        self.__dict__.update(kw)


def _lr(lat, lateral, medial):
    """(radius toward +side, toward -side) for a limb whose lateral side is +side (lat 1) or -side (lat -1)."""
    return (lateral, medial) if lat > 0 else (medial, lateral)


def _ang(theta):
    """An angle folded into -pi..pi."""
    a = theta % TAU
    return a - TAU if a > math.pi else a


class Body:
    def __init__(self, rig, build, mesh=None):
        self.r = rig
        self.b = build
        self.m = mesh or Mesh()

    @staticmethod
    def on(bone):
        return {Rig.full(bone): 1.0}

    def frame(self, bone):
        return self.r.axes(bone)

    def lateral(self, bone, side_axis):
        """1 if the bone frame's +side points away from the body's midline, else -1."""
        o = self.r.head(bone)
        mid = self.r.head("spine.003")
        out = Vector((o.x - mid.x, o.y - mid.y, 0.0))
        if out.length < 1e-6:
            return 1
        return 1 if side_axis.dot(out) > 0 else -1

    def chain(self, joints, bones, blend):
        return lambda p: along_chain(joints, [Rig.full(b) for b in bones], p, blend)

    def all(self):
        self.head()
        self.neck()
        self.torso()
        for side in ("L", "R"):
            self.arm(side)
            self.hand(side)
            self.leg(side)
            self.foot(side)
        return self.m

    # ---- head and neck ----------------------------------------------------------------------

    def head_profile(self, u):
        """The egg's size at height u (0 chin, 1 crown) as a fraction of its widest: blunt crown, narrower chin."""
        c = 0.6
        if u < c:
            x = (c - u) / c
            return max(0.0, 1.0 - x ** 2.1) ** 0.6
        x = (u - c) / (1.0 - c)
        return max(0.0, 1.0 - x ** 2.0) ** 0.5

    def head(self):
        b = self.b
        o, along, front, side = self.frame("head")
        s0 = -b.head_drop
        rows = []
        count = 26
        for k in range(count + 1):
            u = 0.004 + 0.99 * (1 - math.cos(math.pi * k / count)) / 2
            f = self.head_profile(u)
            # The face leans a little forward toward the chin, like a jaw.
            cf = b.head_forward + 0.012 * (1 - u)
            rows.append((s0 + u * b.head_height, cf, 0.0, b.head_front * f, b.head_back * f, b.head_width * f, 2.0))
        inner, outer = b.seam
        lo, hi = s0 + 0.05 * b.head_height, s0 + 0.985 * b.head_height
        nape = s0 + 0.3 * b.head_height

        def on_seam(theta, s, width):
            front_side = min(theta, TAU - theta) <= width + 1e-6
            back_side = abs(theta - math.pi) <= width + 1e-6
            return (front_side and lo <= s <= hi) or (back_side and nape <= s <= hi)

        def dent(theta, s):
            return b.seam_depth if on_seam(theta, s, inner) else 0.0

        def material_at(theta, s):
            return "Seam" if on_seam(theta, s, inner) else "Ceramic"

        from shapes import ring_angles
        angles = ring_angles(32, (inner, outer))
        angles = sorted([a for a in angles if abs(a - math.pi) > outer * 1.6] +
                        [math.pi - outer, math.pi - inner, math.pi, math.pi + inner, math.pi + outer])
        self.m.loft((o, along, front, side), rows, "Ceramic", self.on("head"), angles,
                    cap=(True, True), material_at=material_at, dent=dent)
        if b.seam_glow > 0:
            self.seam_film((o, along, front, side), rows, ((0.0, lo, hi), (math.pi, nape, hi)))
        # Under the chin, the dark socket the neck goes into.
        self.m.ellipsoid(o + along * (s0 + 0.012) + front * (b.head_forward * 0.6), (along, front, side),
                         (0.022, b.neck_radius * 1.25, b.neck_radius * 1.35), "Joint", self.on("head"), 18, 8)
        self.head_top = o + along * (s0 + b.head_height)

    def seam_film(self, frame, rows, spans):
        """The seam's glow (`SeamGlow`): a film a millimetre off the head along each run of the seam, `seam_glow` either
        side of it, its UV running across from the seam's middle (u 0) to its edges (u 1) and along in metres, so the
        game can fade its light out across it. `spans`: (the seam's angle, from s, to s) for each run."""
        o, along, front, side = frame
        b = self.b
        lift = 0.001
        flip = along.cross(front).dot(side) < 0
        cols = [b.seam_glow * (j / 4.0 - 1.0) for j in range(9)]
        weights = self.on("head")
        for centre, s_lo, s_hi in spans:
            grid = []
            for s, cf, cs, rf, rb, rs, ex in rows:
                if not s_lo <= s <= s_hi:
                    continue
                line = []
                for d in cols:
                    ax, az = superellipse(centre + d, ex)
                    reach = (rf if az >= 0 else rb) + lift
                    p = o + along * s + front * (cf + az * reach) + side * (cs + ax * (rs + lift))
                    line.append(self.m.vert(p, weights))
                grid.append((line, s))
            for k in range(len(grid) - 1):
                (lower, sa), (upper, sb) = grid[k], grid[k + 1]
                for j in range(len(cols) - 1):
                    u0, u1 = abs(cols[j]) / b.seam_glow, abs(cols[j + 1]) / b.seam_glow
                    quad = [lower[j], lower[j + 1], upper[j + 1], upper[j]]
                    uv = [(u0, sa), (u1, sa), (u1, sb), (u0, sb)]
                    if flip:
                        quad.reverse()
                        uv.reverse()
                    self.m.face(quad, "SeamGlow", uv)

    def neck(self):
        """A slim column of dark technical fabric, finely ribbed, bending from the chest into the head."""
        b = self.b
        r = self.r
        o, along, front, side = self.frame("neck")
        head = r.head("head")
        top = (head - o).dot(along) + 0.02
        start = -0.05
        period = 0.0085
        stations = [start + k * period * 0.5 for k in range(int((top - start) / (period * 0.5)) + 1)]

        def profile(s):
            # Wider where it meets the shoulders, slim under the head.
            t = smoothstep(start, top, s)
            rad = b.neck_radius * lerp(1.22, 0.92, smoothstep(0.0, 0.6, t))
            return (0.004, 0.0, rad, rad * 1.04, rad, rad, 2.0)

        def dent(theta, s, sb):
            k = round((s - start) / (period * 0.5))
            return 0.0018 * (k % 2) * smoothstep(start + 0.03, start + 0.05, s)

        joints = [r.head("spine.003"), o, head, head + along * 0.2]
        weights = self.chain(joints, ["spine.003", "neck", "head"], 0.025)

        def material_at(theta, s, sb):
            # Every other rib a graphite ring: a segmented, mechanical neck, as in the reference's close-ups.
            k = round((sb - start) / (period * 0.5))
            return "Mechanism" if k % 4 in (1, 2) and s > start + 0.035 else "Joint"

        self.m.shell((o, along, front, side), stations, 16, profile, "Joint", weights, dent=dent,
                     material_at=material_at)
        # Two thin steel tendons up the front of the throat, from the collarbones to under the jaw.
        lo_s, hi_s = start + 0.03, top - 0.035
        for sign in (1, -1):
            def at(s):
                rad = profile(s)[2]
                return o + along * s + front * (rad * 0.78) + side * (sign * rad * 0.62)
            self.m.capsule(at(lo_s), at(hi_s), 0.0032, "Steel", weights, 8, cap_rings=2,
                           middle=3)

    # ---- torso ------------------------------------------------------------------------------

    def torso_path(self):
        r = self.r
        names = ["hips", "spine.001", "spine.002", "spine.003", "neck"]
        joints = [r.head(n) for n in names]
        fronts = [self.frame(n)[2] for n in names]
        oh, alh, frh, sdh = self.frame("hips")
        on, aln, frn, sdn = self.frame("neck")
        points = [joints[0] - alh * 0.22] + joints + [joints[-1] + aln * 0.08]
        path = Path(points, [frh] + fronts + [frn], zero=1, samples=SAMPLES)
        return path, path.marks[5 * SAMPLES]

    def shoulder_half(self):
        o, along, front, side = self.frame("spine.003")
        return abs((self.r.head("upper_arm.L") - o).dot(side))

    def hip_half(self):
        o, along, front, side = self.frame("hips")
        return abs((self.r.head("thigh.L") - self.r.head("thigh.R")).dot(side)) * 0.5

    def torso(self):
        b = self.b
        r = self.r
        path, T = self.torso_path()
        self.torso_T = T
        W = self.shoulder_half()
        H = self.hip_half()
        cw, cd, pw = b.chest_width, b.chest_depth, b.pelvis_width
        waist = 0.105 * b.waist
        # The hips' half-width: just over the round tops of the thighs, which show below the shell's high-cut edge
        # at the sides, so the hip's line runs on into the thigh's without a ledge.
        hips = (0.92 * H + 0.95 * THIGH * b.thigh) * pw
        # f (0 the hips joint, 1 the base of the neck): front offset, half-depth front, back, half-width, exponent.
        rows = [
            (-0.23, 0.014, 0.020, 0.024, 0.4 * H, 2.0),
            (-0.18, 0.012, 0.044, 0.062, 0.55 * hips, 2.2),
            (-0.10, 0.008, 0.066, 0.082, 0.86 * hips, 2.3),
            (0.00, 0.006, 0.080, 0.087, 1.0 * hips, 2.4),
            (0.10, 0.007, 0.082, 0.088, 1.02 * hips, 2.4),
            (0.20, 0.009, 0.080, 0.076, 0.95 * hips, 2.3),
            (0.33, 0.011, 0.076 * b.waist_depth, 0.065 * b.waist_depth, waist, 2.15),
            (0.46, 0.015, 0.084, 0.073, 0.65 * W * cw, 2.25),
            (0.57, 0.018, 0.090, 0.080, 0.72 * W * cw, 2.35),
            (0.67, 0.019, 0.092, 0.086, 0.765 * W * cw, 2.4),
            (0.76, 0.015, 0.086, 0.087, 0.775 * W * cw, 2.5),
            (0.83, 0.009, 0.076, 0.080, 0.775 * W * cw, 2.6),
            (0.89, 0.005, 0.066, 0.071, 0.77 * W * cw, 2.8),
            (0.94, 0.002, 0.056, 0.061, 0.70 * W * cw, 2.8),
            (0.98, 0.000, 0.047, 0.051, 0.52 * W * cw, 2.6),
            (1.01, 0.000, 0.039, 0.042, 0.33 * W * cw, 2.3),
            (1.04, 0.000, 0.031, 0.033, 0.19 * W * cw, 2.0),
        ]

        def profile(s):
            cf, rf, rb, hw, ex = table(rows, s / T)
            return (cf, 0.0, rf * cd, rb * cd, hw, hw, ex)

        # The leg line: the shell's lower edge, cut high like the reference's, from the hip bone (above the hip
        # joint, where the thigh's round top shows) down to the groin in front, and under the seat behind (the
        # gluteal folds). Angles: 0 the front, pi/2 the figure's left.
        f_front, f_side, f_cleft, f_fold = -0.165, 0.06, -0.17, -0.19

        def leg_line(theta):
            c, sn = math.cos(theta), abs(math.sin(theta))
            if c >= 0:
                return f_front + (f_side - f_front) * sn ** 0.6
            # Behind: under each half of the seat (the gluteal folds), up a little between them and at the sides.
            if sn < 0.45:
                return f_cleft + (f_fold - f_cleft) * smoothstep(0.0, 0.45, sn)
            return f_fold + (f_side - f_fold) * smoothstep(0.45, 1.0, sn)

        f_low = min(f_front, f_fold)
        bottom = f_low * T
        top = 1.04 * T
        stations = [lerp(bottom, top, k / 54) for k in range(55)]
        warps = [(bottom, lambda t: (leg_line(t) - f_low) * T, -0.42 * T)]
        grooves = []
        meridians = []
        # Panel lines: the arch under the ribs (high in front), the line low across the belly, the spine.
        f_ribs = 0.55
        warps.append((f_ribs * T, lambda t: 0.05 * T * max(0.0, math.cos(t)) ** 1.6 - 0.01 * T, 0.12 * T))
        grooves.append((f_ribs * T, LINE * 0.9, 0.0018, INK + 0.14))
        f_belly = 0.24
        warps.append((f_belly * T, lambda t: -0.045 * T * max(0.0, math.cos(t)) ** 2, 0.1 * T))
        grooves.append((f_belly * T, LINE, 0.002, INK + 0.04))
        meridians.append((math.pi, 0.024, 0.0016, 0.5 * T, 0.99 * T, INK + 0.08))
        if b.glutes > 0:
            meridians.append((math.pi, 0.02, 0.003, bottom, 0.1 * T, 0.6))
        if b.torso_seam:
            meridians.append((0.0, b.torso_seam_width, 0.0012, 0.47 * T, 0.93 * T, 1.0))
        plates = b.torso_style == "plates"
        if plates:
            # Builder: a chest plate and a back plate, their edges cut as panel lines.
            grooves.append((0.47 * T, LINE, 0.002, INK + 0.06))
            grooves.append((0.93 * T, LINE, 0.002, INK + 0.06))

        def lumbar(theta, f):
            """The dark inset over the small of the back: a narrow upright panel over the spine, where the graphite
            vertebrae show, so it reads as mechanism under the shell, not a belt."""
            return abs(_ang(theta)) > 2.62 and 0.25 <= f <= 0.47

        def plate(theta, f):
            a = abs(_ang(theta))
            front_plate = a < 1.3 and 0.47 <= f <= 0.93
            back_plate = a > 1.75 and 0.47 <= f <= 0.93
            return front_plate or back_plate

        def material_at(theta, s, sb):
            f = sb / T
            a = abs(_ang(theta))
            if b.torso_seam and a < b.torso_seam_width and 0.47 * T <= sb <= 0.93 * T:
                return "Seam"
            if plates:
                return "Ceramic" if plate(theta, f) else "Joint"
            if (b.pelvis_dark and f < 0.2) or f < b.under_dark:
                return "Joint"
            if lumbar(theta, f):
                return "Joint"
            return "Ceramic"

        def dent(theta, s, sb):
            f = s / T
            a = _ang(theta)
            d = 0.0
            # The chest: a soft bust, or flat plates either side of the breastbone.
            for sign in (-1, 1):
                lobe = math.exp(-((a - sign * 0.5) / 0.33) ** 2)
                d -= b.bust * math.exp(-((f - 0.645) / 0.08) ** 2) * lobe
                d -= b.pecs * math.exp(-((f - 0.7) / 0.1) ** 2) * math.exp(-((a - sign * 0.55) / 0.42) ** 2)
                # Shoulder blades.
                d -= 0.006 * cd * math.exp(-((f - 0.78) / 0.09) ** 2) * math.exp(-((a - sign * 2.4) / 0.35) ** 2)
                # The seat.
                d -= b.glutes * math.exp(-((f + 0.01) / 0.085) ** 2) * math.exp(-((a - sign * 2.7) / 0.36) ** 2)
            # The small of the back curves in.
            d += 0.006 * math.exp(-((f - 0.36) / 0.1) ** 2) * math.exp(-((abs(a) - math.pi) / 0.5) ** 2)
            if lumbar(theta, sb / T) and not plates:
                d += 0.0035
            if plates and not plate(theta, sb / T):
                d += 0.004
            return d

        hips = r.head("hips")
        neck = r.head("neck")
        joints = [r.head(n) for n in ("hips", "spine.001", "spine.002", "spine.003", "neck")]
        o3, al3, fr3, sd3 = self.frame("spine.003")
        oh, alh, frh, sdh = self.frame("hips")
        shoulder_z = r.head("upper_arm.L").z
        thigh_z = r.head("thigh.L").z

        def weights(p):
            w = along_chain(joints, [Rig.full(x) for x in ("hips", "spine.001", "spine.002", "spine.003")], p, 0.07)
            # Toward the collarbones over the shoulders.
            across = (p - o3).dot(sd3)
            for sd, sign in (("L", 1.0), ("R", -1.0)):
                if sign * across <= 0:
                    continue
                amount = 0.55 * smoothstep(0.5 * W, 0.85 * W, abs(across)) * smoothstep(shoulder_z - 0.1, shoulder_z, p.z)
                if amount > 0:
                    w = mix(w, {Rig.full("shoulder." + sd): 1.0}, amount)
            # The seat and the hips ride a little on the thighs.
            across_h = (p - oh).dot(sdh)
            for sd, sign in (("L", 1.0), ("R", -1.0)):
                if sign * across_h <= 0:
                    continue
                amount = 0.4 * smoothstep(thigh_z + 0.02, thigh_z - 0.08, p.z) * smoothstep(0.2 * H, 0.9 * H, abs(across_h))
                if amount > 0:
                    w = mix(w, {Rig.full("thigh." + sd): 1.0}, amount)
            return normalize_weights(w)

        def shade(theta, s, sb):
            return 1.0

        self.m.shell(path, stations, 48, profile, "Ceramic", weights, cap=(False, True), material_at=material_at,
                     dent=dent, warps=warps, grooves=grooves, meridians=meridians, lip=(0.011, 0.026, (True, False)))
        # The gusset: a ceramic bridge in the groin between the thighs' round tops, under the shell's edge, in their
        # shadow: between the legs the figure reads as one glazed form with fine lines, never a dark "brief".
        rows_g = [
            (-0.18, 0.012, 0.008, 0.010, 0.22 * H, 2.0),
            (-0.16, 0.012, 0.024, 0.022, 0.42 * H, 2.2),
            (-0.12, 0.010, 0.046, 0.044, 0.7 * H * pw, 2.4),
            (-0.04, 0.008, 0.06, 0.066, 0.95 * H * pw, 2.4),
            (0.04, 0.008, 0.062, 0.068, 1.0 * H * pw, 2.4),
        ]

        def gusset(s):
            cf, rf, rb, hw, ex = table(rows_g, s / T)
            return (cf, 0.0, rf * cd, rb * cd, hw, hw, ex)

        self.m.shell(path, [lerp(-0.18 * T, 0.04 * T, k / 9) for k in range(10)], 24, gusset,
                     "Joint" if b.pelvis_dark or plates else "Ceramic", weights, cap=(True, True),
                     shade=lambda t, s_, sb: 0.72)
        if not plates:
            # In the inset over the small of the back, the spine's graphite vertebrae, a small pivot either side.
            for k in range(5):
                f = lerp(0.265, 0.455, k / 4)
                po, pal, pfr, psd = path.frame(f * T)
                cf, _, rf, rb, hw, _, _ = profile(f * T)
                at = po + pfr * (cf - rb + 0.0065)
                self.m.ellipsoid(at, (pal, pfr, psd), (0.0085, 0.0075, 0.017 - 0.002 * abs(k - 2)), "Mechanism",
                                 weights(at), 12, 6, exponent=3.0)
            # Two steel tendons either side of them.
            for sign in (1, -1):
                def at(f):
                    po, pal, pfr, psd = path.frame(f * T)
                    cf, _, rf, rb, hw, _, _ = profile(f * T)
                    return po + pfr * (cf - (rb - 0.006) * 0.94) + psd * (sign * hw * 0.3)
                self.m.capsule(at(0.26), at(0.46), 0.0032, "Steel", weights, 8, cap_rings=2, middle=6)

    # ---- arms and hands -------------------------------------------------------------------------

    def joint_sleeve(self, a, joint, c, bones, radii, blend=0.03, material="Joint", ribs=0.0):
        """Dark fabric over a bend: a tube from `a` through `joint` to `c`, skinned across it so it bends."""
        path = Path([a, joint, c], [self._any_front(a, c)] * 3, zero=0, samples=12)
        length = path.marks[-1]
        r0, r1, r2 = radii
        stations = [length * k / 10 for k in range(11)]
        mid = path.marks[12]

        def profile(s):
            rad = r0 + (r1 - r0) * smoothstep(0, mid, s) if s < mid else r1 + (r2 - r1) * smoothstep(mid, length, s)
            return (0.0, 0.0, rad, rad, rad, rad, 2.0)

        dent = (lambda t, s, sb: ribs * (0.5 + 0.5 * math.cos(TAU * s / 0.009))) if ribs else None
        self.m.shell(path, stations, 14, profile, material, self.chain([a, joint, c, c + (c - joint)], bones, blend),
                     cap=(True, True), dent=dent)

    @staticmethod
    def _any_front(a, c):
        d = (c - a).normalized()
        f = Vector((0, -1, 0))
        if abs(d.dot(f)) > 0.9:
            f = Vector((1, 0, 0))
        return (f - d * f.dot(d)).normalized()

    def pivot(self, centre, axis, radius, bone, depth=0.006, material="Mechanism"):
        """A round pivot on the side of a joint: a low graphite hub."""
        axis = axis.normalized()
        u = axis.orthogonal().normalized()
        v = axis.cross(u)
        self.m.ellipsoid(centre, (axis, u, v), (depth, radius, radius), material, self.on(bone), 18, 6, exponent=3.0)

    def arm(self, sd):
        b = self.b
        r = self.r
        seg = b.limb_segments
        a = b.arm
        o, along, front, side = self.frame("upper_arm." + sd)
        lat = self.lateral("upper_arm." + sd, side)
        lat_theta = lat * math.pi / 2
        length = (r.head("forearm." + sd) - o).dot(along)
        d = b.deltoid
        cap_r = 0.052 * d

        rows = [
            # s, front offset, lateral offset, front, back, lateral, medial
            (-cap_r * 0.98, 0.0, 0.004, 0.006, 0.006, 0.006, 0.006),
            (-cap_r * 0.8, 0.0, 0.006, 0.6 * cap_r, 0.6 * cap_r, 0.62 * cap_r, 0.55 * cap_r),
            (-cap_r * 0.45, 0.0, 0.007, 0.88 * cap_r, 0.9 * cap_r, 0.92 * cap_r, 0.82 * cap_r),
            (0.0, 0.0, 0.007, 1.0 * cap_r, 1.02 * cap_r, 1.04 * cap_r, 0.88 * cap_r),
            (0.05, 0.0, 0.006, 0.96 * cap_r, 0.98 * cap_r, 0.98 * cap_r, 0.8 * cap_r),
            (0.11, 0.0, 0.002, 0.04 * a, 0.041 * a, 0.039 * a, 0.035 * a),
            (0.5 * length, 0.002, 0.0, 0.039 * a, 0.039 * a, 0.035 * a, 0.033 * a),
            (length - 0.05, 0.0, 0.0, 0.034 * a, 0.035 * a, 0.032 * a, 0.031 * a),
            (length - 0.022, 0.0, 0.0, 0.031 * a, 0.032 * a, 0.03 * a, 0.029 * a),
        ]

        def profile(s):
            cf, cs, rf, rb, rl, rm = table(rows, s)
            rsp, rsn = _lr(lat, rl, rm)
            return (cf, cs * lat, rf, rb, rsp, rsn, 2.15)

        end = length - 0.022
        stations = [lerp(-cap_r * 0.98, end, k / 20) for k in range(21)]
        # The shoulder cap's panel line, lower on the outside of the arm, and one down the back of the arm.
        s_cap = 0.085
        warps = [(s_cap, lambda t: 0.028 * math.sin(t) * lat, 0.05)]
        grooves = [(s_cap, LINE, 0.002, INK)]
        meridians = [((math.pi - 0.35 * lat) % TAU, 0.045, 0.0012, 0.14, end - 0.03, INK + 0.32)]
        material = "Ceramic"
        material_at = None
        if b.upper_arm_dark:
            # Builder: a dark sleeve under a big ceramic shoulder cap.
            grooves, meridians = [], []
            material_at = lambda t, s, sb: "Ceramic" if sb < s_cap else "Joint"
        self.m.shell((o, along, front, side), stations, seg - 2, profile, material, self.on("upper_arm." + sd),
                     cap=(True, True), material_at=material_at, warps=warps, grooves=grooves, meridians=meridians,
                     lip=(0.004, 0.01, (False, True)))
        # The socket: dark fabric round the joint, closing the gap between the chest and the cap.
        so, salong, sfront, sside = self.frame("shoulder." + sd)
        self.m.ellipsoid(o + along * 0.03 - side * lat * 0.016, (along, front, side), (0.03 * d, 0.03 * d, 0.026 * d),
                         "Joint", lambda p: normalize_weights(mix({Rig.full("upper_arm." + sd): 1.0},
                                                                  {Rig.full("shoulder." + sd): 1.0}, 0.4)), 18, 10)
        if b.upper_arm_dark:
            # The cap stands proud of the sleeve, like a pauldron.
            # A smooth dome over the shoulder, its lower edge flaring a little, like a pauldron.
            k = cap_r * 1.08
            rows_c = [(-k * 1.0, 0.0, 0.006, 0.008, 0.008, 0.008, 0.008),
                      (-k * 0.75, 0.0, 0.008, 0.66 * k, 0.68 * k, 0.7 * k, 0.6 * k),
                      (-k * 0.35, 0.0, 0.01, 0.93 * k, 0.95 * k, 0.98 * k, 0.82 * k),
                      (0.02, 0.0, 0.011, 1.0 * k, 1.02 * k, 1.06 * k, 0.86 * k),
                      (0.075, 0.0, 0.011, 1.0 * k, 1.02 * k, 1.07 * k, 0.8 * k),
                      (0.095, 0.0, 0.011, 1.01 * k, 1.03 * k, 1.08 * k, 0.78 * k)]

            def cap_profile(s):
                cf, cs, rf, rb, rl, rm = table(rows_c, s)
                rsp, rsn = _lr(lat, rl, rm)
                return (cf, cs * lat, rf, rb, rsp, rsn, 2.0)

            self.m.shell((o, along, front, side), [lerp(-k, 0.095, i / 14) for i in range(15)], seg,
                         cap_profile, "Ceramic", self.on("upper_arm." + sd), cap=(True, True),
                         grooves=[(0.035, LINE, 0.0018, INK + 0.06)], lip=(0.008, 0.014, (False, True)))
        # The elbow: dark fabric across the bend, a round pivot on the outside.
        elbow = r.head("forearm." + sd)
        fo, falong, ffront, fside = self.frame("forearm." + sd)
        flat = self.lateral("forearm." + sd, fside)
        self.joint_sleeve(elbow - along * 0.05, elbow, elbow + falong * 0.05, ["upper_arm." + sd, "forearm." + sd],
                          (0.027 * a, 0.026 * a, 0.026 * a), blend=0.025)
        hinge = along.cross(falong)
        if hinge.length < 0.2:
            hinge = fside * flat
        hinge = hinge.normalized()
        if hinge.dot(fside * flat) < 0:
            hinge = -hinge
        self.pivot(elbow + hinge * 0.021 * a, hinge, 0.012 * a, "forearm." + sd, 0.005)
        # The forearm.
        flength = (r.head("hand." + sd) - fo).dot(falong)
        if b.forearm_mechanism:
            self.mechanical_forearm(sd, fo, falong, ffront, fside, flength, flat)
        else:
            frows = [
                # s, front (thumb side), back (little finger side), lateral (back of the hand), medial (palm)
                (0.012, 0.022, 0.022, 0.022, 0.022),
                (0.03, 0.031, 0.031, 0.032, 0.03),
                (0.065, 0.035, 0.034, 0.036, 0.032),
                (0.45 * flength, 0.03, 0.03, 0.028, 0.026),
                (flength - 0.04, 0.024, 0.024, 0.019, 0.018),
                (flength - 0.016, 0.022, 0.022, 0.017, 0.016),
            ]

            def fprofile(s):
                rf, rb, rl, rm = table(frows, s)
                rsp, rsn = _lr(flat, rl * a, rm * a)
                return (0.0, 0.0, rf * a, rb * a, rsp, rsn, 2.2)

            fend = flength - 0.016
            self.m.shell((fo, falong, ffront, fside), [lerp(0.012, fend, k / 15) for k in range(16)], seg - 4, fprofile,
                         "Ceramic", self.on("forearm." + sd), cap=(True, True),
                         grooves=[(fend - 0.03, LINE * 0.85, 0.0015, INK + 0.06)],
                         meridians=[((flat * math.pi / 2) % TAU, 0.06, 0.0012, 0.05, fend - 0.045, INK + 0.3)],
                         lip=(0.004, 0.01, (True, True)))
        # The wrist.
        wrist = r.head("hand." + sd)
        ho, halong, hfront, hside = self.frame("hand." + sd)
        self.joint_sleeve(wrist - falong * 0.03, wrist, wrist + halong * 0.02, ["forearm." + sd, "hand." + sd],
                          (0.018 * a, 0.016 * a, 0.017 * a), blend=0.015)

    def mechanical_forearm(self, sd, o, along, front, side, length, lat):
        """Builder's forearms: a heavy ceramic guard over the back of the forearm, graphite mechanics under it (a
        ribbed core and two pistons), a dark band at the wrist."""
        a = self.b.arm
        bone = self.on("forearm." + sd)
        # The core: a ribbed graphite column.
        stations = [0.02 + k * 0.004 for k in range(int((length - 0.05) / 0.004))]

        def core(s):
            rad = 0.025 * a * lerp(1.0, 0.82, s / length)
            return (0.0, 0.0, rad, rad, rad, rad, 2.0)

        self.m.shell((o, along, front, side), stations, 14, core, "Mechanism", bone,
                     dent=lambda t, s, sb: 0.0025 * (0.5 + 0.5 * math.cos(TAU * s / 0.012)))
        # Two pistons along the palm side.
        for sign in (1, -1):
            off = front * (0.022 * a * sign) - side * (0.02 * a * lat)
            self.m.capsule(o + along * 0.05 + off, o + along * (length - 0.05) + off * 0.8, 0.006 * a, "Steel", bone, 10)
            self.m.capsule(o + along * 0.04 + off, o + along * (length * 0.5) + off, 0.0105 * a, "Mechanism", bone, 10)
        # The guard: a broad shell over the back and sides, open on the palm side (the core shows there).
        grows = [(0.015, 0.032, 0.032, 0.034, 0.026), (0.04, 0.04, 0.04, 0.042, 0.03),
                 (0.09, 0.041, 0.041, 0.044, 0.03), (0.5 * length, 0.037, 0.037, 0.039, 0.027),
                 (length - 0.06, 0.032, 0.032, 0.032, 0.024), (length - 0.04, 0.03, 0.03, 0.03, 0.022)]

        def guard(s):
            rf, rb, rl, rm = table(grows, s)
            rsp, rsn = _lr(lat, rl * a, rm * a)
            return (0.0, 0.0, rf * a, rb * a, rsp, rsn, 3.0)

        palm_theta = (-lat * math.pi / 2) % TAU

        def mat(t, s, sb):
            da = min(abs(t - palm_theta), TAU - abs(t - palm_theta))
            return "Mechanism" if da < 0.75 else "Ceramic"

        gend = length - 0.04
        self.m.shell((o, along, front, side), [lerp(0.015, gend, k / 18) for k in range(19)], 28, guard, "Ceramic",
                     bone, cap=(True, True), material_at=mat, grooves=[(0.115, LINE, 0.002, INK + 0.06)],
                     lip=(0.006, 0.012, (True, True)))
        # A dark band at the wrist.
        rows = [(length - 0.045, 0.0, 0, 0.031 * a, 0.031 * a, 0.031 * a, 0.031 * a, 2.6),
                (length - 0.035, 0.0, 0, 0.034 * a, 0.034 * a, 0.034 * a, 0.034 * a, 2.6),
                (length - 0.012, 0.0, 0, 0.033 * a, 0.033 * a, 0.033 * a, 0.033 * a, 2.6),
                (length - 0.004, 0.0, 0, 0.028 * a, 0.028 * a, 0.028 * a, 0.028 * a, 2.6)]
        self.m.shell((o, along, front, side), [x[0] for x in rows], 20,
                     lambda s: tuple(table([(x[0],) + x[1:] for x in rows], s)), "Mechanism", bone, cap=(True, True))

    def hand(self, sd):
        b = self.b
        r = self.r
        o, along, front, side = self.frame("hand." + sd)
        lat = self.lateral("hand." + sd, side)
        h = b.hand
        mech = b.hand_mechanism
        knuckles = sum((r.head(f + ".01." + sd) for f in FINGERS), Vector()) / 4
        reach = (knuckles - o).dot(along)
        shell = "Mechanism" if mech else "Ceramic"
        index = (r.head("f_index.01." + sd) - o).dot(front)
        pinky = (r.head("f_pinky.01." + sd) - o).dot(front)
        mid = 0.5 * (index + pinky)
        width = abs(index - pinky) * 0.5 + 0.009 * h
        thick = (0.0125 if not mech else 0.015) * h

        def palm(s):
            t = smoothstep(-0.004, reach + 0.004, s)
            wd = width * lerp(0.74, 1.0, smoothstep(0.0, 0.55, t))
            th = thick * lerp(1.0, 0.82, t)
            return (mid * smoothstep(0.0, 0.5, t), 0.0, wd, wd, th, th, 3.2 if mech else 2.8)

        self.m.shell((o, along, front, side), [lerp(-0.004, reach + 0.006, k / 8) for k in range(9)], 16, palm,
                     shell, self.on("hand." + sd), cap=(True, True))
        # The fingers and thumb: a slim segment per bone, a dark knuckle in each gap.
        for finger in FINGERS + ("thumb",):
            chain = [finger + ".01." + sd, finger + ".02." + sd, finger + ".03." + sd]
            heads = [r.head(c) for c in chain]
            o3, along3, _, _ = self.frame(chain[2])
            last = (heads[2] - heads[1]).length
            tip = heads[2] + along3 * last * 0.95
            points = heads + [tip]
            base_r = (0.0078 if finger == "thumb" else 0.0066) * h * (1.18 if mech else 1.0)
            for k, bone in enumerate(chain):
                a, c = points[k], points[k + 1]
                gap = 0.003 * h
                dirn = (c - a).normalized()
                rad = base_r * (1.0 - 0.1 * k)
                if mech:
                    # Graphite phalanges, a steel ring at each knuckle.
                    fo = (front - dirn * front.dot(dirn)).normalized()
                    self.m.capsule(a + dirn * 0.0015, c - dirn * (0.0015 if k < 2 else 0.0), rad, "Mechanism",
                                   self.on(bone), 8, radius_b=rad * 0.92, cap_rings=2, middle=2)
                    self.m.ellipsoid(a, (dirn, fo, dirn.cross(fo)), (rad * 0.45, rad * 1.12, rad * 1.12), "Steel",
                                     self.on(bone), 8, 3)
                else:
                    self.m.capsule(a + dirn * gap, c - dirn * (gap if k < 2 else 0.0), rad, shell, self.on(bone), 8,
                                   radius_b=rad * 0.9, cap_rings=2, middle=2)
                    fo = (front - dirn * front.dot(dirn)).normalized()
                    self.m.ellipsoid(a, (dirn, fo, dirn.cross(fo)), (rad * 0.55, rad * 0.8, rad * 0.8), "Joint",
                                     self.on(bone), 6, 3)

    # ---- legs and feet --------------------------------------------------------------------------

    def leg(self, sd):
        b = self.b
        r = self.r
        seg = b.limb_segments
        o, along, front, side = self.frame("thigh." + sd)
        lat = self.lateral("thigh." + sd, side)
        length = (r.head("shin." + sd) - o).dot(along)
        th = b.thigh
        R0 = THIGH * th
        rows = [
            # s, front offset, lateral offset, front, back, lateral, medial
            (-R0 * 0.96, 0.0, 0.0, 0.18 * R0, 0.18 * R0, 0.18 * R0, 0.18 * R0),
            (-R0 * 0.7, 0.0, 0.0, 0.71 * R0, 0.71 * R0, 0.71 * R0, 0.71 * R0),
            (-R0 * 0.35, 0.0, 0.0, 0.94 * R0, 0.94 * R0, 0.94 * R0, 0.94 * R0),
            (0.0, 0.0, 0.0, R0, R0, R0, R0),
            (0.09, 0.004, 0.0, 0.074 * th, 0.073 * th, 0.07 * th, 0.066 * th),
            (0.3 * length, 0.006, 0.0, 0.067 * th, 0.065 * th, 0.062 * th, 0.06 * th),
            (0.62 * length, 0.004, 0.0, 0.058 * th, 0.055 * th, 0.053 * th, 0.052 * th),
            (length - 0.07, 0.002, -0.002, 0.05 * th, 0.046 * th, 0.044 * th, 0.048 * th),
            (length - 0.028, 0.0, -0.002, 0.045 * th, 0.042 * th, 0.04 * th, 0.043 * th),
        ]

        # The top of the thigh fills the groin, its inner side reaching almost to the midline, so between the legs
        # the torso's edge meets ceramic with only a dark line between, never an open gap.
        H = self.hip_half()

        def profile(s):
            cf, cs, rf, rb, rl, rm = table(rows, s)
            inner = max(0.0, (H - 0.012) - rm) * (1.0 - smoothstep(0.04, 0.2, s))
            rsp, rsn = _lr(lat, rl, rm + inner)
            return (cf, cs * lat - 0.2 * inner * lat, rf, rb, rsp, rsn, 2.1)

        end = length - 0.028
        stations = [lerp(-R0 * 0.96, end, k / 26) for k in range(27)]
        dark = b.thigh_dark
        meridians = [] if dark else [((lat * math.pi / 2) % TAU, 0.045, 0.0012, 0.06, end - 0.06, INK + 0.28)]
        self.m.shell((o, along, front, side), stations, seg, profile, "Joint" if dark else "Ceramic",
                     self.on("thigh." + sd), cap=(True, True), meridians=meridians, lip=(0.005, 0.012, (False, True)))
        if dark:
            # Builder's trousers are cloth: a little slack, gathered at the knee.
            pass
        # The knee: dark fabric across the bend, a ceramic cap in front, round pivots either side.
        knee = r.head("shin." + sd)
        o2, along2, front2, side2 = self.frame("shin." + sd)
        lat2 = self.lateral("shin." + sd, side2)
        self.joint_sleeve(knee - along * 0.05, knee, knee + along2 * 0.045, ["thigh." + sd, "shin." + sd],
                          (0.039 * th, 0.036 * th, 0.034 * b.shin), blend=0.03,
                          material="Mechanism" if b.knee_mechanism else "Joint")
        cap = knee + front2 * 0.028 * th + along2 * 0.01
        self.m.ellipsoid(cap, (along2, front2, side2), (0.034 * th, 0.013 * th, 0.028 * th), "Joint", self.on("shin." + sd),
                         18, 8)
        # On dark legs (trousers, a robe's legs) the kneecap is dark too: no white knee pads under the cloth.
        self.m.ellipsoid(cap + front2 * 0.0035, (along2, front2, side2), (0.031 * th, 0.012 * th, 0.025 * th),
                         "Joint" if b.shin_dark else "Ceramic", self.on("shin." + sd), 18, 8)
        for sign in (1, -1):
            axis = side2 * sign
            self.pivot(knee + axis * 0.034 * th, axis, (0.02 if b.knee_mechanism else 0.013) * th, "shin." + sd, 0.006)
        # Pistons down the back of the knee (fine on the slender bodies, heavy on Builder's), each a graphite
        # cylinder on the thigh and a steel rod into it from the shin, so they slide as the knee bends.
        heavy = b.knee_mechanism
        for sign in (1, -1):
            off = side2 * ((0.024 if heavy else 0.019) * th * sign) - front2 * (0.03 if heavy else 0.026) * th
            rod = (0.006 if heavy else 0.0034) * th
            self.m.capsule(knee - along * 0.08 + off, knee - along * 0.015 + off, rod * 1.7, "Mechanism",
                           self.on("thigh." + sd), 10, cap_rings=2, middle=2)
            self.m.capsule(knee - along * 0.03 + off, knee + along2 * 0.08 + off, rod, "Steel",
                           self.on("shin." + sd), 8, cap_rings=2, middle=2)
        # The shin, with the calf behind.
        length2 = (r.head("foot." + sd) - o2).dot(along2)
        sh = b.shin
        rows2 = [
            # s, front offset, front, back, lateral, medial
            (0.022, 0.002, 0.032, 0.034, 0.034, 0.034),
            (0.05, 0.004, 0.043, 0.046, 0.044, 0.044),
            (0.15, 0.002, 0.044, 0.057, 0.046, 0.048),
            (0.3, 0.0, 0.04, 0.05, 0.041, 0.042),
            (0.62 * length2, 0.0, 0.033, 0.036, 0.032, 0.032),
            (length2 - 0.06, 0.0, 0.028, 0.03, 0.027, 0.027),
            (length2 - 0.022, 0.0, 0.026, 0.028, 0.025, 0.025),
        ]

        def profile2(s):
            cf, rf, rb, rl, rm = table(rows2, s)
            rsp, rsn = _lr(lat2, rl * sh, rm * sh)
            return (cf * sh, 0.0, rf * sh, rb * sh, rsp, rsn, 2.1)

        end2 = length2 - 0.022
        stations2 = [lerp(0.022, end2, k / 22) for k in range(23)]
        material_at = None
        if b.boots:
            # Builder's shins: a ceramic guard in front, dark behind.
            material_at = lambda t, s, sb: "Ceramic" if abs(_ang(t)) < 1.7 else "Joint"
        self.m.shell((o2, along2, front2, side2), stations2, seg, profile2, "Joint" if b.shin_dark else "Ceramic",
                     self.on("shin." + sd),
                     cap=(True, True), material_at=material_at,
                     grooves=[(end2 - 0.06, LINE * 0.85, 0.0014, INK + 0.08)],
                     meridians=[] if b.boots else [(math.pi, 0.045, 0.0012, 0.08, end2 - 0.08, INK + 0.3)],
                     lip=(0.005, 0.012, (True, True)))
        # The ankle.
        ankle = r.head("foot." + sd)
        self.joint_sleeve(ankle - along2 * 0.03, ankle, ankle + Vector((0, 0, -0.012)), ["shin." + sd, "foot." + sd],
                          (0.024 * sh, 0.023 * sh, 0.023 * sh), blend=0.02)

    def foot(self, sd):
        """A sleek shoe-like shell, flat on the floor: heel to ball on the foot, the toe cap on the toe; a dark sole."""
        b = self.b
        r = self.r
        f = b.foot
        ankle = r.head("foot." + sd)
        ball = r.head("toe." + sd)
        fwd = ball - ankle
        fwd.z = 0
        fwd.normalize()
        up = Vector((0, 0, 1))
        side = fwd.cross(up)
        base = Vector((ankle.x, ankle.y, 0.0))
        to_ball = (ball - base).dot(fwd)
        heel = -0.048 * f
        boot = b.boots
        # s, height, half-width.
        prof = [
            (heel, 0.05 if not boot else 0.07, 0.024),
            (heel + 0.016, 0.086 if not boot else 0.12, 0.034),
            (0.0, 0.094 if not boot else 0.13, 0.037),
            (to_ball * 0.4, 0.066 if not boot else 0.088, 0.04),
            (to_ball * 0.8, 0.042 if not boot else 0.056, 0.042),
            (to_ball + 0.006, 0.033 if not boot else 0.046, 0.042),
        ]
        stations = [lerp(heel, to_ball + 0.006, k / 14) for k in range(15)]
        boost = 1.12 if boot else 1.0

        def profile(s):
            height, half = table(prof, s)
            height *= f
            half *= f * boost
            return (height * 0.5, 0.0, height * 0.5, height * 0.5, half, half, 3.2)

        def sole(theta, s, sb):
            if abs(theta - math.pi) < 0.8:
                return "Joint"
            if boot and s > to_ball * 0.15:
                return "Joint"
            return "Ceramic"

        self.m.shell((base, fwd, up, side), stations, 22, profile, "Ceramic", self.on("foot." + sd),
                     material_at=sole, grooves=[(to_ball * 0.15, LINE * 0.7, 0.0012, INK + 0.12)] if not boot else [])
        if boot:
            # A strap over the instep.
            self.m.shell((base, fwd, up, side), [to_ball * 0.3, to_ball * 0.33, to_ball * 0.42, to_ball * 0.45], 22,
                         lambda s: (lambda h, w: (h * 0.5, 0.0, h * 0.5 + 0.004, h * 0.5 + 0.004, w + 0.004, w + 0.004, 3.2))(
                             *[v * f for v in table(prof, s)]), "Leather", self.on("foot." + sd), cap=(True, True))
        start = to_ball - 0.006
        length = 0.062 * f
        rows = []
        for k in range(8):
            t = k / 7
            s = start + length * t
            height = lerp(0.033 if not boot else 0.046, 0.022 if not boot else 0.03, t) * f
            half = lerp(0.042, 0.03, t) * f * boost * (1.0 - 0.38 * smoothstep(0.55, 1.0, t))
            rows.append((s, height * 0.5, 0.0, height * 0.5, height * 0.5, half, half, 3.0))

        def toe_profile(s):
            return tuple(table([(x[0],) + x[1:] for x in rows], s))

        self.m.shell((base, fwd, up, side), [x[0] for x in rows], 20, toe_profile, "Ceramic", self.on("toe." + sd),
                     material_at=lambda t, s, sb: "Joint" if abs(t - math.pi) < 0.8 else "Ceramic", cap=(True, True))

    # ---- wear ---------------------------------------------------------------------------------

    def wear(self):
        """Wear and grime in the vertex colour, per material, so nothing looks new: soft patches and a few scuffs on
        the glaze, dirt low on the legs; on the cloth, mottling, stains and dust gathered toward the hem (Builder's
        canvas apron the most worn, Genesis' wool the least). Multiplied into the baked occlusion."""
        k = self.b.wear
        if k <= 0:
            return
        m = self.m
        material = [None] * len(m.verts)
        for face, mi in zip(m.faces, m.face_mat):
            name = m.materials[mi]
            for v in face:
                if material[v] is None or name == "Ceramic":
                    material[v] = name
        low = {}
        for v, name in zip(m.verts, material):
            low[name] = min(low.get(name, 9.0), v.z)
        for i, (v, name) in enumerate(zip(m.verts, material)):
            if name in (None, "Seam", "SeamGlow"):
                continue
            hem = 1.0 - smoothstep(low[name], low[name] + 0.3, v.z)
            broad = 0.5 + 0.5 * _noise(v, 6.0, 1)
            fine = 0.5 + 0.5 * _noise(v, 31.0, 2)
            if name == "Ceramic":
                patches = smoothstep(0.55, 0.95, broad) * 0.09 + 0.035 * fine
                scuffs = smoothstep(0.86, 0.97, 0.5 + 0.5 * _noise(v, 63.0, 3)) * 0.16
                grime = patches + scuffs + 0.1 * (1.0 - smoothstep(0.0, 0.4, v.z))
            elif name == "Canvas":
                # A working apron: blotchy stains, grime wiped on at hand height, the hem darkest.
                stains = smoothstep(0.45, 0.85, 0.5 + 0.5 * _noise(v, 3.5, 4)) * 0.38
                wiped = smoothstep(0.55, 0.9, 0.5 + 0.5 * _noise(v, 9.0, 8)) * 0.22
                grime = 0.24 * broad + 0.1 * fine + stains + wiped + 0.36 * hem
            elif name == "Wool":
                grime = 0.06 * broad + 0.05 * fine + 0.16 * hem
            elif name == "Oilskin":
                grime = 0.13 * broad + 0.06 * fine + 0.14 * hem
            elif name == "Leather":
                grime = 0.16 * broad + 0.08 * fine
            else:
                grime = 0.05 * broad + 0.05 * fine
            m.tint[i] *= max(0.35, 1.0 - k * grime)


def _noise(p, frequency, seed):
    """Smooth, irregular noise in -1..1 over space (sums of sines along scattered directions), for wear."""
    total = 0.0
    weight = 0.0
    for octave in range(3):
        f = frequency * (2.03 ** octave)
        a = 1.0 / (1.7 ** octave)
        for j in range(3):
            x = seed * 12.9898 + octave * 78.233 + j * 37.719
            dx, dy, dz = math.sin(x), math.sin(x * 1.7 + 1.3), math.sin(x * 2.3 + 2.1)
            total += a * math.sin(f * (dx * p.x + dy * p.y + dz * p.z) + x * 4.1)
            weight += a
    return max(-1.0, min(1.0, 1.6 * total / weight))
