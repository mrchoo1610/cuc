"""Replaces the mesh of an existing weapon .glb with one object taken from a weapon pack .glb.

  blender -b --python scripts/blender/convert_weapon.py -- <ref.glb> <pack.glb> <pack_object_prefix> <out.glb> <NodeName> [dx dz]

The new mesh is rotated/scaled/translated into the reference weapon's frame (long axis = X, muzzle toward the
thinner end the reference uses, same length, same X centre / top height) so the existing hand offsets in
animation_tuning.gd stay roughly valid; fine-tune them with tools/anim_lab.gd afterwards.
"""
import sys

import bpy
import bmesh
from mathutils import Matrix, Vector

_a = sys.argv[sys.argv.index("--") + 1:]
REF, PACK, PREFIX, DST, NODE = _a[:5]
DX = float(_a[5]) if len(_a) > 5 else 0.0  # extra shift so the pistol grip lands where the reference grip was
DZ = float(_a[6]) if len(_a) > 6 else 0.0


def world_points(obj):
    return [obj.matrix_world @ v.co for v in obj.data.vertices]


def bounds(pts):
    mn = Vector([min(p[i] for p in pts) for i in range(3)])
    mx = Vector([max(p[i] for p in pts) for i in range(3)])
    return mn, mx


def thin_end_sign(pts, axis_i, up_i):
    """+1 when the thinner (muzzle) end lies at +axis, -1 otherwise."""
    mn, mx = bounds(pts)
    L = mx[axis_i] - mn[axis_i]
    lo = [p[up_i] for p in pts if p[axis_i] < mn[axis_i] + 0.2 * L]
    hi = [p[up_i] for p in pts if p[axis_i] > mx[axis_i] - 0.2 * L]
    h_lo = (max(lo) - min(lo)) if lo else 0.0
    h_hi = (max(hi) - min(hi)) if hi else 0.0
    return 1.0 if h_hi < h_lo else -1.0


bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=REF)
ref_obj = next(o for o in bpy.data.objects if o.type == "MESH" and o.name not in ("Icosphere",) and not o.name.startswith("Magazine"))
ref_pts = world_points(ref_obj)
rmn, rmx = bounds(ref_pts)
ref_dims = rmx - rmn
ref_axis = 0 if ref_dims.x >= ref_dims.y else 1
ref_sign = thin_end_sign(ref_pts, ref_axis, 2)
print("REF", ref_obj.name, "dims", tuple(round(x, 3) for x in ref_dims), "axis", ref_axis, "thin_end_sign", ref_sign,
      "top_z", round(rmx.z, 3), "xrange", round(rmn.x, 3), round(rmx.x, 3))
root_node = ref_obj.parent
mats_before = set(bpy.data.objects)

# Remove all reference meshes (mesh objects) but keep the RootNode empty/hierarchy.
for o in list(bpy.data.objects):
    if o.type == "MESH":
        bpy.data.objects.remove(o, do_unlink=True)

before = set(bpy.data.objects)
bpy.ops.import_scene.gltf(filepath=PACK)
pack_objs = [o for o in bpy.data.objects if o not in before]
src = next(o for o in pack_objs if o.type == "MESH" and o.name.startswith(PREFIX + "_texture") or (o.type == "MESH" and o.parent and o.parent.name.startswith(PREFIX + "_1")))
print("SRC", src.name)
pts = world_points(src)
mn, mx = bounds(pts)
dims = mx - mn
src_axis = 0 if dims.x >= dims.y else 1
# Rotate so the long axis becomes X.
rot = Matrix.Identity(4)
if src_axis == 1:
    rot = Matrix.Rotation(-1.5707963267948966, 4, "Z")  # (x, y) -> (y, -x)
pts_r = [rot @ p for p in pts]
sign = thin_end_sign(pts_r, 0, 2)
if sign != ref_sign:
    flip = Matrix.Rotation(3.141592653589793, 4, "Z")
    rot = flip @ rot
    pts_r = [rot @ p for p in pts]
rmn2, rmx2 = bounds(pts_r)
scale = ref_dims[ref_axis] / (rmx2.x - rmn2.x)
pts_s = [p * scale for p in pts_r]
smn, smx = bounds(pts_s)
shift = Vector((((rmn.x + rmx.x) - (smn.x + smx.x)) * 0.5, -((smn.y + smx.y) * 0.5), rmx.z - smx.z)) + Vector((DX, 0.0, DZ))
M = Matrix.Translation(shift) @ Matrix.Scale(scale, 4) @ rot @ src.matrix_world

# Bake M into a fresh mesh, expressed in the reference object's local space (world / 100, object scale 100).
me = src.data.copy()
me.transform(M)
me.transform(Matrix.Scale(0.01, 4))
new = bpy.data.objects.new(NODE, me)
bpy.context.scene.collection.objects.link(new)
new.parent = root_node
new.scale = (100.0, 100.0, 100.0)
for o in pack_objs:
    bpy.data.objects.remove(o, do_unlink=True)
print("NEW dims (world)", tuple(round(x, 3) for x in (new.matrix_world @ Vector(c) for c in [new.bound_box[6]]).__next__()))

bpy.ops.object.select_all(action="DESELECT")
bpy.ops.export_scene.gltf(filepath=DST, export_format="GLB", export_animations=False, export_skins=False,
                          export_yup=True, use_selection=False)
print("WROTE", DST)
