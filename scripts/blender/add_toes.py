"""Adds Toes.L / Toes.R bones to the unit models and re-skins the foot mesh onto them.

  blender -b --python scripts/blender/add_toes.py -- <in.glb> <out.glb>

Why: mocap clips animate LeftToes/RightToes, but the units had no toe bones, so feet never rolled.
Run once per unit; keep the original .glb as a backup. Bone names follow the Quaternius naming already used
by assets/animations/bonemap_quaternius.tres (map LeftToes -> Toes.L, RightToes -> Toes.R).
"""
import sys

import bpy
from mathutils import Vector

args = sys.argv[sys.argv.index("--") + 1:]
SRC, DST = args[0], args[1]

BALL_FRACTION = 0.62   # ball-of-foot position along heel -> toe tip
BLEND_HALF = 0.030     # metres: half-width of the foot -> toe weight ramp
TOE_Z = 0.020          # metres above ground for the toe joint
BONE_LEN = 0.02        # metres (local units are scaled by the armature)


def smoothstep(x):
    x = max(0.0, min(1.0, x))
    return x * x * (3.0 - 2.0 * x)


bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)

# Remove importer helpers that were not in the source file (bone shape + leaf-bone empties).
for o in list(bpy.data.objects):
    if o.name == "Icosphere" or (o.type == "EMPTY" and o.name.endswith("_end")):
        bpy.data.objects.remove(o, do_unlink=True)

arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
M = arm.matrix_world
Minv = M.inverted()
feet_meshes = [o for o in bpy.data.objects if o.type == "MESH" and "Feet" in o.name]
assert feet_meshes, "no Feet mesh found"


def foot_vertices(side):
    """World-space positions (and owning mesh/vertex) of vertices mostly weighted to Foot.<side>."""
    out = []
    for mesh in feet_meshes:
        vg = mesh.vertex_groups.get("Foot." + side)
        if vg is None:
            continue
        for v in mesh.data.vertices:
            w = 0.0
            for g in v.groups:
                if g.group == vg.index:
                    w = g.weight
            if w > 0.5:
                out.append((mesh, v, mesh.matrix_world @ v.co))
    return out


layout = {}
for side in ("L", "R"):
    pts = foot_vertices(side)
    assert pts, "no foot vertices for " + side
    ys = [p.y for _, _, p in pts]
    heel_y, tip_y = max(ys), min(ys)  # unit faces -Y in Blender
    ball_y = heel_y + (tip_y - heel_y) * BALL_FRACTION
    foot_head = M @ arm.data.bones["Foot." + side].head_local
    layout[side] = {"ball_y": ball_y, "tip_y": tip_y, "x": foot_head.x, "pts": pts}
    print("TOES", side, "heel_y=%.3f ball_y=%.3f tip_y=%.3f x=%.3f" % (heel_y, ball_y, tip_y, foot_head.x))

bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode="EDIT")
for side in ("L", "R"):
    foot = arm.data.edit_bones["Foot." + side]
    lay = layout[side]
    eb = arm.data.edit_bones.new("Toes." + side)
    head_w = Vector((lay["x"], lay["ball_y"], TOE_Z))
    eb.head = Minv @ head_w
    # Same orientation as the foot bone so the retargeted rest pose keeps a neutral local rotation.
    eb.tail = eb.head + (foot.tail - foot.head).normalized() * (BONE_LEN / M.to_scale().x) if (foot.tail - foot.head).length > 1e-9 else eb.head + Vector((0, BONE_LEN / M.to_scale().x, 0))
    eb.roll = foot.roll
    eb.parent = foot
    eb.use_connect = False
bpy.ops.object.mode_set(mode="OBJECT")

# Re-skin: move the toe-side share of every Foot weight onto the new bone.
for side in ("L", "R"):
    lay = layout[side]
    for mesh in feet_meshes:
        if "Toes." + side not in mesh.vertex_groups:
            mesh.vertex_groups.new(name="Toes." + side)
    moved = 0
    for mesh, v, p in lay["pts"]:
        foot_vg = mesh.vertex_groups["Foot." + side]
        toe_vg = mesh.vertex_groups["Toes." + side]
        w = 0.0
        for g in v.groups:
            if g.group == foot_vg.index:
                w = g.weight
        # t = 0 behind the ball line, 1 in front of it.
        t = smoothstep((lay["ball_y"] - p.y) / (2.0 * BLEND_HALF) + 0.5)
        if t <= 0.001:
            continue
        foot_vg.add([v.index], w * (1.0 - t), "REPLACE")
        toe_vg.add([v.index], w * t, "REPLACE")
        moved += 1
    print("TOES", side, "reweighted vertices:", moved)

# Armature modifier on the feet mesh must still reference the same armature (unchanged); export.
bpy.ops.object.select_all(action="DESELECT")
bpy.ops.export_scene.gltf(
    filepath=DST,
    export_format="GLB",
    export_animations=False,
    export_skins=True,
    export_yup=True,
    use_selection=False,
)
print("WROTE", DST)
