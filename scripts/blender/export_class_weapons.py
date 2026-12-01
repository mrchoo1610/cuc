"""Exports class-specific weapons (shotgun_1, lmg_1, dmr_1, pistol_1) from low_poly_guns.glb.

Each weapon combines its body, magazine, and scope meshes from the pack and aligns them into
ar_1.glb's frame (long axis +X = muzzle, Z = up) so existing WeaponAttachment hand/sling profiles work cleanly.

Usage:
  blender --factory-startup -b --python scripts/blender/export_class_weapons.py
"""
from pathlib import Path
import bmesh
import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
WEAP_DIR = ROOT / "assets" / "models" / "weapons"
REF_GLB = WEAP_DIR / "ar_1.glb"
PACK_GLB = WEAP_DIR / "low_poly_guns.glb"

EXPORTS = [
    {
        "out": WEAP_DIR / "shotgun_1.glb",
        "node": "Shotgun_1",
        "parts": ["shotgun_1_texture_0", "shotgun_charguer_1_texture_0"],
        "ref_scale": 0.85,
        "dx": 0.05,
        "dz": 0.0,
    },
    {
        "out": WEAP_DIR / "lmg_1.glb",
        "node": "LMG_1",
        "parts": ["fusil_4_texture_0", "fusil_charguer_4_texture_0", "fusil_scope_4_texture_0"],
        "ref_scale": 1.02,
        "dx": 0.0,
        "dz": 0.0,
    },
    {
        "out": WEAP_DIR / "dmr_1.glb",
        "node": "DMR_1",
        "parts": ["sniper_1_texture_0", "sniper_charger_1_texture_0", "sniper_scope_1_texture_0"],
        "ref_scale": 1.10,
        "dx": 0.08,
        "dz": 0.0,
    },
    {
        "out": WEAP_DIR / "pistol_1.glb",
        "node": "Pistol_1",
        "parts": ["pistol_1_texture_0", "pistol_charger_1_texture_0"],
        "ref_scale": 0.34,
        "dx": -0.10,
        "dz": 0.02,
    },
]


def world_points(objs):
    pts = []
    for o in objs:
        pts.extend(o.matrix_world @ v.co for v in o.data.vertices)
    return pts


def bounds(pts):
    mn = Vector([min(p[i] for p in pts) for i in range(3)])
    mx = Vector([max(p[i] for p in pts) for i in range(3)])
    return mn, mx


def thin_end_sign(pts, axis_i, up_i):
    mn, mx = bounds(pts)
    length = mx[axis_i] - mn[axis_i]
    lo = [p[up_i] for p in pts if p[axis_i] < mn[axis_i] + 0.2 * length]
    hi = [p[up_i] for p in pts if p[axis_i] > mx[axis_i] - 0.2 * length]
    h_lo = (max(lo) - min(lo)) if lo else 0.0
    h_hi = (max(hi) - min(hi)) if hi else 0.0
    return 1.0 if h_hi < h_lo else -1.0


def export_one(spec):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(REF_GLB))
    ref_obj = next(o for o in bpy.data.objects if o.type == "MESH")
    ref_pts = world_points([ref_obj])
    rmn, rmx = bounds(ref_pts)
    ref_dims = rmx - rmn
    ref_axis = 0 if ref_dims.x >= ref_dims.y else 1
    ref_sign = thin_end_sign(ref_pts, ref_axis, 2)
    root_node = ref_obj.parent

    for o in list(bpy.data.objects):
        if o.type == "MESH":
            bpy.data.objects.remove(o, do_unlink=True)

    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(PACK_GLB))
    pack_objs = [o for o in bpy.data.objects if o not in before]

    part_objs = [o for o in pack_objs if o.type == "MESH" and o.name in spec["parts"]]
    if not part_objs:
        raise RuntimeError(f"No matching parts found for {spec['node']}: {spec['parts']}")

    pts = world_points(part_objs)
    mn, mx = bounds(pts)
    dims = mx - mn
    src_axis = 0 if dims.x >= dims.y else 1
    rot = Matrix.Identity(4)
    if src_axis == 1:
        rot = Matrix.Rotation(-1.5707963267948966, 4, "Z")
    pts_r = [rot @ p for p in pts]
    if thin_end_sign(pts_r, 0, 2) != ref_sign:
        rot = Matrix.Rotation(3.141592653589793, 4, "Z") @ rot
        pts_r = [rot @ p for p in pts]

    rmn2, rmx2 = bounds(pts_r)
    scale = (ref_dims[ref_axis] * spec["ref_scale"]) / max(0.001, (rmx2.x - rmn2.x))
    pts_s = [p * scale for p in pts_r]
    smn, smx = bounds(pts_s)
    shift = Vector((((rmn.x + rmx.x) - (smn.x + smx.x)) * 0.5, -((smn.y + smx.y) * 0.5), rmx.z - smx.z)) + Vector((spec["dx"], 0.0, spec["dz"]))
    align_m = Matrix.Translation(shift) @ Matrix.Scale(scale, 4) @ rot

    # Merge all selected meshes into a single clean mesh in ar_1's local frame (scale 100 -> 0.01 inverse).
    merged_bm = bmesh.new()
    mat_ref = part_objs[0].data.materials[0] if part_objs[0].data.materials else None
    for src in part_objs:
        tmp = src.data.copy()
        tmp.transform(Matrix.Scale(0.01, 4) @ align_m @ src.matrix_world)
        merged_bm.from_mesh(tmp)
        bpy.data.meshes.remove(tmp)

    new_mesh = bpy.data.meshes.new(spec["node"] + "_Mesh")
    merged_bm.to_mesh(new_mesh)
    merged_bm.free()
    if mat_ref:
        new_mesh.materials.append(mat_ref)

    new_obj = bpy.data.objects.new(spec["node"], new_mesh)
    bpy.context.scene.collection.objects.link(new_obj)
    new_obj.parent = root_node
    new_obj.scale = (100.0, 100.0, 100.0)

    for o in pack_objs:
        bpy.data.objects.remove(o, do_unlink=True)

    bpy.ops.object.select_all(action="DESELECT")
    bpy.ops.export_scene.gltf(
        filepath=str(spec["out"]),
        export_format="GLB",
        export_animations=False,
        export_skins=False,
        export_yup=True,
        use_selection=False,
    )
    print("WROTE", spec["out"].name)


for s in EXPORTS:
    export_one(s)
