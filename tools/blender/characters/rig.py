"""The mannequin's skeleton (rig.json, written by dump_rig.gd) with one character's proportions.

Every Nordic body is skinned to the Quaternius mannequin's 53 bones, with the same names and the same local axes,
so the game's clips (rotation tracks, plus the hips' position) play on it unchanged. What changes per character
is only how far each joint sits from its parent: longer legs, wider shoulders, bigger hands. The hips' height
comes from the clips' position track, so a body whose legs are k times as long plays them with
`Skeleton3D.motion_scale = k` and its feet stay on the floor.

The rest pose the bodies are modelled and bound in is the game's stance: the first frame of "Idle" after
scripts/contractor.gd straightens the chest. Coordinates here are Blender's (Z up, the figure faces -Y, its left
hand at +X); rig.json is in Godot's (Y up, facing +Z), and `GODOT_TO_BLENDER` turns one into the other.
"""
import json
from mathutils import Matrix, Vector

GODOT_TO_BLENDER = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))

LEFT, RIGHT = "L", "R"
FINGERS = ("f_index", "f_middle", "f_ring", "f_pinky", "thumb")


def _matrix(values):
    m = Matrix.Identity(4)
    for r in range(3):
        for c in range(4):
            m[r][c] = values[r * 4 + c]
    return m


class Proportions:
    """How far each joint sits from its parent, relative to the mannequin (1.0 everywhere is the mannequin)."""

    def __init__(self, legs=1.0, hip_width=1.0, spine=1.0, neck=1.0, shoulders=1.0, arms=1.0, hands=1.0, feet=1.0):
        self.legs = legs            # hips height (the clips' motion scale), thigh and shin lengths
        self.hip_width = hip_width  # how far apart the hip joints are
        self.spine = spine          # hips to the base of the neck
        self.neck = neck            # neck to head joint
        self.shoulders = shoulders  # collarbone length: how far out the arms hang
        self.arms = arms            # upper arm and forearm
        self.hands = hands          # palm and fingers
        self.feet = feet            # ankle to toe


class Rig:
    def __init__(self, path, proportions=None):
        with open(path) as f:
            data = json.load(f)
        self.data = data
        self.p = proportions or Proportions()
        self.names = [b["name"] for b in data["bones"]]
        self.index = {n: i for i, n in enumerate(self.names)}
        self.parent = [b["parent"] for b in data["bones"]]
        stance = [_matrix(b["stance"]) for b in data["bones"]]
        rest_local = [_matrix(b["rest_local"]) for b in data["bones"]]
        # The T-pose, only to read which local axis faces forward on each bone.
        tpose = []
        for i, local in enumerate(rest_local):
            tpose.append(local if self.parent[i] < 0 else tpose[self.parent[i]] @ local)
        self.tpose = tpose
        # The stance with this character's proportions, in Godot coordinates.
        godot = []
        for i, name in enumerate(self.names):
            above = self.parent[i]
            if above < 0:
                godot.append(stance[i].copy())
                continue
            local = stance[above].inverted() @ stance[i]
            local.translation = self._offset(name, local.translation)
            godot.append(godot[above] @ local)
        self.godot = godot
        self.matrix = [GODOT_TO_BLENDER @ m for m in godot]

    def _offset(self, name, t):
        """A joint's offset from its parent (in the parent's axes), scaled for this character."""
        p = self.p
        short = name.replace("DEF-", "")
        base = short.rsplit(".", 1)[0] if short.endswith((".L", ".R")) else short
        if short == "hips":
            # The clips place the hips; Skeleton3D.motion_scale = legs scales that, so the stance does too.
            return t * p.legs
        if base == "thigh":
            # In the hips' axes: X across the pelvis, Y up the spine, Z forward.
            return Vector((t.x * p.hip_width, t.y * p.legs, t.z * p.legs))
        if base in ("shin", "foot"):
            return t * p.legs
        if base == "toe":
            return t * p.feet
        if short.startswith("spine") or short == "neck":
            return t * p.spine
        if short == "head":
            return t * p.neck
        if base == "shoulder":
            # From the top of the chest: across by the shoulders, up by the spine.
            return Vector((t.x * p.shoulders, t.y * p.spine, t.z * p.spine))
        if base == "upper_arm":
            return t * p.shoulders
        if base in ("forearm", "hand"):
            return t * p.arms
        if base.startswith(FINGERS):
            return t * p.hands
        return t

    @property
    def motion_scale(self):
        return self.p.legs

    # ---- reading the skeleton -------------------------------------------------------------

    def id(self, bone):
        return self.index[self.full(bone)]

    @staticmethod
    def full(bone):
        return bone if bone == "root" or bone.startswith("DEF-") else "DEF-" + bone

    def head(self, bone):
        """Where a joint is in the stance (Blender coordinates)."""
        return self.matrix[self.id(bone)].translation.copy()

    def axes(self, bone):
        """The bone's frame in the stance: origin, `along` (the bone's own Y, toward its child), `front` (the local
        axis that faces forward in the T-pose; for the feet and toes, the one that faces up) and `side` (along x
        front)."""
        i = self.id(bone)
        m = self.matrix[i].to_3x3()
        t = self.tpose[i].to_3x3()
        along = m.col[1].normalized()
        forward = Vector((0, 0, 1))
        up = Vector((0, 1, 0))
        tpose_along = t.col[1].normalized()
        target = up if abs(tpose_along.dot(forward)) > 0.7 else forward
        best, best_axis = -2.0, None
        for col in (0, 2):
            for sign in (1, -1):
                score = t.col[col].normalized().dot(target) * sign
                if score > best:
                    best, best_axis = score, m.col[col].normalized() * sign
        front = best_axis
        side = along.cross(front).normalized()
        return self.matrix[i].translation.copy(), along, front, side

    def child_head(self, bone, child):
        return self.head(child)

    def length(self, bone, child):
        return (self.head(child) - self.head(bone)).length

    def to_local(self, bone, point):
        return self.matrix[self.id(bone)].inverted() @ point

    def bone_lengths(self):
        """A display length for every bone: to its first child, or a sensible stub for the ends."""
        lengths = []
        stubs = {"root": 0.3, "DEF-head": 0.12, "DEF-toe.L": 0.06, "DEF-toe.R": 0.06}
        for i, name in enumerate(self.names):
            children = [j for j, p in enumerate(self.parent) if p == i]
            if name in stubs:
                lengths.append(stubs[name])
            elif children:
                # The child that continues the chain (for the hand, the middle finger).
                pick = children[0]
                for j in children:
                    if "middle" in self.names[j] or "spine" in self.names[j] or "neck" in self.names[j]:
                        pick = j
                lengths.append(max(0.01, (self.matrix[pick].translation - self.matrix[i].translation).length))
            else:
                lengths.append(0.025)
        return lengths

    # ---- the armature -------------------------------------------------------------------

    def build_armature(self, bpy, name="Rig"):
        """An armature whose rest pose is the stance, bone for bone the mannequin's (names, parents, local axes)."""
        arm_data = bpy.data.armatures.new(name)
        arm = bpy.data.objects.new(name, arm_data)
        bpy.context.scene.collection.objects.link(arm)
        bpy.context.view_layer.objects.active = arm
        bpy.ops.object.mode_set(mode="EDIT")
        lengths = self.bone_lengths()
        edit = []
        for i, bone_name in enumerate(self.names):
            eb = arm_data.edit_bones.new(bone_name)
            eb.head = (0, 0, 0)
            eb.tail = (0, 1, 0)
            eb.matrix = self.matrix[i]
            eb.length = lengths[i]
            edit.append(eb)
        for i, eb in enumerate(edit):
            if self.parent[i] >= 0:
                eb.parent = edit[self.parent[i]]
                eb.use_connect = False
        bpy.ops.object.mode_set(mode="OBJECT")
        return arm
