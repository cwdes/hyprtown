"""Cloth correctives: the clothes draped again over the body in another pose, kept as blend shapes.

Skinning moves cloth rigidly with the bones it follows, which is right for a sleeve and wrong for a long skirt: a
coat that hangs loose in front of the knees rises with the thighs when the body sits (the cloth in front of a knee
ends up above it) and a knee swinging forward pushes through it. So for a few poses the builder drapes the same
garments, by the same rules and with the same vertices, over the body posed that way, and keeps the difference as a
blend shape: for each cloth vertex, where it must sit before skinning so that skinning in that pose puts it where the
drape does. scripts/characters/cloth_fit.gd turns each shape on with its pose (the seated one as the body sits, the
stepping ones with each thigh's swing), so the cloth falls from the lap and the knees as cloth would.

  * Seated: the game's own seated pose for this body (poses.json, dump_poses.gd), an upright chair.
  * StepL / StepR: the stance with one thigh swung forward (STEP degrees, the knee bent KNEE): a walk.
  * LiftL / LiftR: one thigh lifted further (LIFT degrees, the knee bent LIFT_KNEE): a jog, a step up.
A leg swung back gets no shape: draped over a heel behind, a long coat trails out like a train, which a coat in a
stride never does (it swings), so the back of the coat stays as skinning carries it. Nor does an arm raised forward:
draped over it, a poncho tents from the hand and drags its hood along; the poncho's sides ride the upper arms instead.
"""
import copy
import json
import math
import os

from mathutils import Matrix, Vector

import body as body_mod
import clothes
from rig import GODOT_TO_BLENDER, Rig, _matrix
from shapes import Mesh

HERE = os.path.dirname(os.path.abspath(__file__))
STEP, KNEE = 35.0, 30.0
LIFT, LIFT_KNEE = 75.0, 80.0


def _descendants(rig, bone):
    root = rig.id(bone)
    out = {root}
    changed = True
    while changed:
        changed = False
        for i, p in enumerate(rig.parent):
            if p in out and i not in out:
                out.add(i)
                changed = True
    return out


def swung(rig, side, thigh_degrees, knee_degrees):
    """The stance with one leg swung about the hip (forward if positive) and its knee bent, as global matrices."""
    mats = [m.copy() for m in rig.matrix]
    # Forward is -Y in Blender's coordinates: a leg swings forward about +X by a negative angle.
    for bone, degrees in (("thigh." + side, thigh_degrees), ("shin." + side, -knee_degrees)):
        pivot = mats[rig.id(bone)].translation.copy()
        turn = (Matrix.Translation(pivot) @ Matrix.Rotation(math.radians(-degrees), 4, "X")
                @ Matrix.Translation(-pivot))
        for i in _descendants(rig, bone):
            mats[i] = turn @ mats[i]
    return mats


def game_pose(name, pose):
    """A pose from poses.json (Godot's coordinates, the skeleton's space) as Blender global matrices."""
    path = os.path.join(HERE, "poses.json")
    if not os.path.exists(path):
        return None
    with open(path) as f:
        data = json.load(f)
    if name not in data or pose not in data[name]:
        return None
    return [GODOT_TO_BLENDER @ _matrix(m) for m in data[name][pose]]


def poses_for(name, rig, wants):
    out = {}
    if "Seated" in wants:
        seated = game_pose(name, "Seated")
        if seated is not None:
            out["Seated"] = seated
        else:
            print("CORRECTIVE %s: no seated pose in poses.json (build.sh --poses)" % name)
    if "Step" in wants:
        for side in ("L", "R"):
            out["Step" + side] = swung(rig, side, STEP, KNEE)
            out["Lift" + side] = swung(rig, side, LIFT, LIFT_KNEE)
    return out


def _skin(rig, posed, weights):
    """Each bone's skinning matrix (posed @ rest^-1), and a function giving a vertex's blended matrix."""
    skins = {name: posed[i] @ rig.matrix[i].inverted() for i, name in enumerate(rig.names)}

    def blended(w):
        m = Matrix(((0, 0, 0, 0), (0, 0, 0, 0), (0, 0, 0, 0), (0, 0, 0, 0)))
        for bone, amount in w.items():
            m = m + skins[bone] * amount
        return m

    return blended


def shapes(name, rig, build, mesh, body_count, pieces, wants, standing=None):
    """{shape name: [rest-space position per vertex]}: the clothes of `mesh` (vertices from `body_count` on) draped
    again over the body in each pose, carried back through the skinning to where they must sit at rest."""
    result = {}
    for pose_name, posed in poses_for(name, rig, wants).items():
        blended = _skin(rig, posed, None)
        # The body in the pose, skinned as the game skins it; its faces only (the clothes come next).
        bent = Mesh()
        bent.materials = list(mesh.materials)
        for i in range(body_count):
            bent.verts.append(blended(mesh.weights[i]) @ mesh.verts[i])
            bent.weights.append(dict(mesh.weights[i]))
            bent.tint.append(1.0)
        for face, mat, uv, flat in zip(mesh.faces, mesh.face_mat, mesh.face_uv, mesh.flat):
            if max(face) < body_count:
                bent.faces.append(face)
                bent.face_mat.append(mat)
                bent.face_uv.append(uv)
                bent.flat.append(flat)
        posed_rig = copy.copy(rig)
        posed_rig.matrix = posed
        dressed = body_mod.Body(posed_rig, build, bent)
        # The standing drapes' folds and row spacing, replayed over the posed body (clothes.Context).
        dressed.replay = standing._cloth.log if standing is not None and hasattr(standing, "_cloth") else None
        for piece in pieces:
            clothes.wear(dressed, piece)
        if len(bent.verts) != len(mesh.verts):
            raise RuntimeError("%s %s: the posed clothes have %d vertices, the standing ones %d" % (
                name, pose_name, len(bent.verts), len(mesh.verts)))
        shape = [v.copy() for v in mesh.verts]
        for i in range(body_count, len(mesh.verts)):
            m = blended(mesh.weights[i])
            try:
                shape[i] = m.inverted() @ bent.verts[i]
            except ValueError:
                pass
        result[pose_name] = shape
        moved = max((shape[i] - mesh.verts[i]).length for i in range(body_count, len(mesh.verts)))
        print("CORRECTIVE %s %s: cloth moved up to %.3f m at rest" % (name, pose_name, moved))
    return result


def add_shape_keys(ob, shapes_):
    if not shapes_:
        return
    ob.shape_key_add(name="Basis", from_mix=False)
    for name, positions in shapes_.items():
        key = ob.shape_key_add(name=name, from_mix=False)
        flat = []
        for p in positions:
            flat.extend((p.x, p.y, p.z))
        key.data.foreach_set("co", flat)
