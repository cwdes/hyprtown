"""The Nordic cast: who is how tall, how built and how dressed (docs/reference/nordic/round2/README.md).

Each entry gives the skeleton's proportions (rig.Proportions; the spine is solved so the head's crown stands at
`crown`, which is the height unless a hood stands over the head), the shell's numbers (body.Build), its clothes
(clothes.py) and the cloth its trim in the agent's colour is cut from (`trim`, the `Accent` material; DECISIONS 262).
Heights are to the top of the figure, in the stance the bodies are bound in.
"""
from rig import Proportions
from body import Build

CAST = {
    "genesis": {
        "height": 2.20,
        # Very tall and narrow: long legs and arms, a long neck, a small head for the height.
        "proportions": dict(legs=1.27, hip_width=0.88, neck=1.5, shoulders=0.96, arms=1.2, hands=1.0),
        "build": dict(head_height=0.27, head_width=0.067, head_front=0.082, head_back=0.091, head_drop=0.048,
                      neck_radius=0.029, chest_width=0.92, chest_depth=0.95, waist=0.95, pelvis_width=0.95,
                      pecs=0.005, glutes=0.008, pelvis_dark=True, torso_seam=True,
                      deltoid=0.62, arm=0.9, hand=0.92, thigh=0.88, shin=0.88, foot=1.05,
                      # Under the robe the legs are dark and slimmer: where the fronts part in a stride the gap
                      # shows shadow, not a flash of glaze, and the cloth has room.
                      thigh_dark=True, shin_dark=True),
        "clothes": ["coat", "sun_disc"],
        "trim": "Wool",
        "correctives": ["Seated", "Step"],
    },
    "builder": {
        "height": 1.80,
        # Broad and heavy: wide shoulders and hips, thick limbs, big mechanical hands.
        "proportions": dict(legs=0.98, hip_width=1.15, neck=1.1, shoulders=1.3, arms=1.0, hands=1.15),
        "build": dict(head_height=0.25, head_width=0.069, head_front=0.083, head_back=0.093, head_drop=0.046,
                      neck_radius=0.036, chest_width=1.02, chest_depth=1.22, waist=1.35, waist_depth=1.2,
                      pelvis_width=1.0, pecs=0.008, glutes=0.006, torso_style="plates",
                      deltoid=1.22, arm=1.25, upper_arm_dark=True, forearm_mechanism=True, hand=1.15,
                      hand_mechanism=True, thigh=1.22, thigh_dark=True, knee_mechanism=True, shin=1.22, foot=1.18,
                      boots=True),
        "clothes": ["apron", "square_compass"],
        "trim": "Canvas",
        "correctives": ["Seated", "Step"],
    },
    "correspondent": {
        "height": 1.75,
        # With the hood up: the head's crown stands lower, so the hood's is at the height.
        "crown": 1.73,
        # Lean: average height, narrow build, long stride.
        "proportions": dict(legs=0.99, hip_width=0.95, neck=1.25, shoulders=0.92, arms=1.0, hands=0.92),
        "build": dict(head_height=0.245, head_width=0.066, head_front=0.081, head_back=0.09, chest_width=0.95,
                      chest_depth=0.95, waist=1.0, pelvis_width=0.95, pecs=0.005, glutes=0.01,
                      deltoid=0.8, arm=0.88, hand=0.9, thigh=0.92, shin=0.92, foot=1.0),
        "clothes": ["cape", "satchel", "seal_and_horn"],
        "trim": "Oilskin",
        "correctives": ["Seated", "Step"],
    },
    "analyst": {
        "height": 1.76,
        # The Lab lead (seed id `lab`): an investigator's plain, upright build.
        "proportions": dict(legs=1.0, hip_width=0.97, neck=1.3, shoulders=0.97, arms=1.0, hands=0.9),
        "build": dict(head_height=0.24, head_width=0.065, head_front=0.08, head_back=0.089, neck_radius=0.027,
                      chest_width=0.96, chest_depth=0.93, waist=0.98, pelvis_width=0.97, pecs=0.005, glutes=0.01,
                      deltoid=0.85, arm=0.9, hand=0.88, thigh=0.92, shin=0.9, foot=0.98,
                      # Dark trousers under the waistcoat.
                      thigh_dark=True, shin_dark=True, pelvis_dark=True),
        "clothes": ["waistcoat", "spectacles", "red_string"],
        "trim": "Wool",
        "correctives": ["Seated"],
    },
    "owner": {
        "height": 1.70,
        # The owner's own body (contractor id `you`): the townsfolk's skeleton exactly, so the seated eye and every
        # seat's fit are unchanged, in a charcoal knit with a rolled collar.
        "proportions": dict(legs=1.06, hip_width=0.95, neck=1.6, shoulders=0.93, arms=1.05, hands=0.88),
        "build": dict(head_height=0.235, head_width=0.063, head_front=0.077, head_back=0.086, neck_radius=0.025,
                      chest_width=0.92, chest_depth=0.86, waist=0.9, bust=0.012, pelvis_width=0.92, glutes=0.012,
                      pecs=0.0, deltoid=0.66, arm=0.76, hand=0.85, thigh=0.8, shin=0.82, foot=0.9,
                      # Dark trousers under the knit.
                      thigh_dark=True, shin_dark=True, pelvis_dark=True),
        "clothes": ["sweater"],
        "trim": "Knit",
        "correctives": ["Seated"],
    },
    # The council's figures (DECISIONS 195; era_attire.py): each a build of its own under its own clothes, the
    # legs dark where trousers show; the lenses without any likeness.
    "plato": {
        "height": 1.80,
        # "Platon", the broad: wide shoulders and chest, a strong build.
        "proportions": dict(legs=1.04, hip_width=1.0, neck=1.4, shoulders=1.12, arms=1.04, hands=0.95),
        "build": dict(head_height=0.245, head_width=0.067, head_front=0.082, head_back=0.091, neck_radius=0.03,
                      chest_width=1.06, chest_depth=1.02, waist=1.0, pelvis_width=0.98, pecs=0.006, glutes=0.01,
                      deltoid=1.0, arm=0.95, hand=0.9, thigh=0.95, shin=0.92, foot=1.0),
        "clothes": ["chiton", "himation_cream"],
        "correctives": ["Seated", "Step"],
    },
    "aristotle": {
        "height": 1.72,
        # Slight, with thin legs (Diogenes Laertius), neatly dressed.
        "proportions": dict(legs=1.04, hip_width=0.92, neck=1.4, shoulders=0.9, arms=1.0, hands=0.88),
        "build": dict(head_height=0.235, head_width=0.064, head_front=0.079, head_back=0.088, neck_radius=0.026,
                      chest_width=0.9, chest_depth=0.88, waist=0.88, pelvis_width=0.92, pecs=0.004, glutes=0.01,
                      deltoid=0.76, arm=0.82, hand=0.86, thigh=0.78, shin=0.8, foot=0.94),
        "clothes": ["chiton_dark", "himation_ochre"],
        "correctives": ["Seated", "Step"],
    },
    "nietzsche": {
        "height": 1.73,
        "proportions": dict(legs=1.02, hip_width=0.94, neck=1.3, shoulders=0.95, arms=1.0, hands=0.9),
        "build": dict(head_height=0.245, head_width=0.066, head_front=0.082, head_back=0.09, neck_radius=0.027,
                      chest_width=0.94, chest_depth=0.92, waist=0.92, pelvis_width=0.94, pecs=0.004, glutes=0.01,
                      deltoid=0.82, arm=0.86, hand=0.88, thigh=0.86, shin=0.86, foot=0.96,
                      thigh_dark=True, shin_dark=True, pelvis_dark=True),
        "clothes": ["frock_black", "moustache"],
        "correctives": ["Seated", "Step"],
    },
    "grant": {
        "height": 1.73,
        # Stocky, square in the shoulder.
        "proportions": dict(legs=0.98, hip_width=1.0, neck=1.2, shoulders=1.05, arms=1.0, hands=0.95),
        "build": dict(head_height=0.24, head_width=0.067, head_front=0.082, head_back=0.091, neck_radius=0.03,
                      chest_width=1.02, chest_depth=1.0, waist=1.02, pelvis_width=0.98, pecs=0.005, glutes=0.01,
                      deltoid=0.95, arm=0.95, hand=0.92, thigh=0.95, shin=0.92, foot=1.0,
                      thigh_dark=True, shin_dark=True, pelvis_dark=True),
        "clothes": ["frock_blue", "shoulder_straps", "slouch_hat"],
        "correctives": ["Seated", "Step"],
    },
    "rockefeller": {
        "height": 1.78,
        # Tall and lean, upright.
        "proportions": dict(legs=1.06, hip_width=0.93, neck=1.4, shoulders=0.95, arms=1.03, hands=0.9),
        "build": dict(head_height=0.24, head_width=0.064, head_front=0.08, head_back=0.089, neck_radius=0.026,
                      chest_width=0.92, chest_depth=0.88, waist=0.88, pelvis_width=0.92, pecs=0.004, glutes=0.01,
                      deltoid=0.78, arm=0.84, hand=0.88, thigh=0.84, shin=0.84, foot=0.96,
                      thigh_dark=True, shin_dark=True, pelvis_dark=True),
        "clothes": ["vest_pale", "frock_grey", "watch_chain", "top_hat"],
        "correctives": ["Seated", "Step"],
    },
    "contrarian": {
        "height": 1.80,
        "proportions": dict(legs=1.04, hip_width=0.95, neck=1.35, shoulders=0.98, arms=1.02, hands=0.9),
        "build": dict(head_height=0.24, head_width=0.065, head_front=0.08, head_back=0.089, neck_radius=0.027,
                      chest_width=0.96, chest_depth=0.92, waist=0.94, pelvis_width=0.95, pecs=0.005, glutes=0.01,
                      deltoid=0.85, arm=0.9, hand=0.88, thigh=0.9, shin=0.88, foot=0.98,
                      thigh_dark=True, shin_dark=True, pelvis_dark=True),
        "clothes": ["shirt", "suit_jacket"],
        "correctives": ["Seated"],
    },
    "deployer": {
        "height": 1.78,
        # Wiry: the documented athlete (hours of cross-country skiing).
        "proportions": dict(legs=1.06, hip_width=0.92, neck=1.35, shoulders=0.96, arms=1.02, hands=0.9),
        "build": dict(head_height=0.24, head_width=0.064, head_front=0.079, head_back=0.088, neck_radius=0.026,
                      chest_width=0.92, chest_depth=0.88, waist=0.86, pelvis_width=0.92, pecs=0.004, glutes=0.01,
                      deltoid=0.8, arm=0.84, hand=0.88, thigh=0.86, shin=0.86, foot=0.96,
                      thigh_dark=True, shin_dark=True, pelvis_dark=True),
        "clothes": ["zip_jacket"],
        "correctives": ["Seated"],
    },
    "toolmaker": {
        "height": 1.82,
        # Tall and broad through the shoulders.
        "proportions": dict(legs=1.06, hip_width=0.97, neck=1.35, shoulders=1.06, arms=1.04, hands=0.95),
        "build": dict(head_height=0.245, head_width=0.066, head_front=0.081, head_back=0.09, neck_radius=0.028,
                      chest_width=1.02, chest_depth=0.96, waist=0.98, pelvis_width=0.97, pecs=0.005, glutes=0.01,
                      deltoid=0.95, arm=0.95, hand=0.92, thigh=0.95, shin=0.92, foot=1.0,
                      thigh_dark=True, shin_dark=True, pelvis_dark=True),
        "clothes": ["hoodie"],
        "correctives": ["Seated"],
    },
    "townsfolk": {
        "height": 1.70,
        # Plain, slender and unclothed: the family's base figure.
        "proportions": dict(legs=1.06, hip_width=0.95, neck=1.6, shoulders=0.93, arms=1.05, hands=0.88),
        "build": dict(head_height=0.235, head_width=0.063, head_front=0.077, head_back=0.086, neck_radius=0.025,
                      chest_width=0.92, chest_depth=0.86, waist=0.86, bust=0.026, pelvis_width=0.93, glutes=0.013,
                      pecs=0.0, deltoid=0.82, arm=0.8, hand=0.85, thigh=0.81, shin=0.84, foot=0.9),
        "clothes": [],
    },
}


def proportions(name, spine):
    return Proportions(spine=spine, **CAST[name]["proportions"])


def build(name):
    return Build(**CAST[name]["build"])
