"""
Blender 5.2 generator script for Combat Urban City - Training Ground Demo.
Builds low-poly stylized urban tactical firing range:
- Concrete range floor with tactical lane markings & team pads
- Perimeter concrete walls with pillars and corner range shelters
- Stacked 3D sandbag walls (Alpha cover & mid-south cover)
- Jersey concrete barriers with hazard stripes (Bravo cover & mid-north cover)
- Military barrels & tire stacks along range sides

Exports:
- d:/Games/CUC/assets/blender/training_range.blend
- d:/Games/CUC/assets/models/environment/training_range.glb
"""

import math
import os
import random
import bpy
import bmesh
from mathutils import Vector

OUT_BLEND = r"d:/Games/CUC/assets/blender/training_range.blend"
OUT_GLB = r"d:/Games/CUC/assets/models/environment/training_range.glb"

RANGE_W = 28.0
RANGE_D = 16.0


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def ensure_collection(name, parent=None):
    col = bpy.data.collections.new(name)
    if parent is None:
        bpy.context.scene.collection.children.link(col)
    else:
        parent.children.link(col)
    return col


def make_mat(name, rgba, roughness=0.85, metallic=0.0):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = rgba
        bsdf.inputs["Roughness"].default_value = roughness
        bsdf.inputs["Metallic"].default_value = metallic
    return mat


def link_obj(obj, col):
    col.objects.link(obj)
    return obj


def add_box(name, loc, size, mat, col, rot_z=0.0, bevel=0.0):
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=size, verts=bm.verts)
    if bevel > 0.0:
        bmesh.ops.bevel(
            bm,
            geom=list(bm.edges),
            offset=bevel,
            segments=1,
            affect="EDGES",
        )
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    obj.location = loc
    obj.rotation_euler = (0.0, 0.0, rot_z)
    obj.data.materials.append(mat)
    return link_obj(obj, col)


def add_cylinder(name, loc, radius, depth, segments, mat, col, rot_euler=(0.0, 0.0, 0.0)):
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm = bmesh.new()
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=radius,
        radius2=radius,
        depth=depth,
    )
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    obj.location = loc
    obj.rotation_euler = rot_euler
    obj.data.materials.append(mat)
    return link_obj(obj, col)


def add_sandbag_wall(prefix, center_xy, length_y, height, mat_a, mat_b, col, rng):
    """Build staggered 3D low-poly sandbags along the Y axis (Blender Z-up)."""
    rows = 4
    bag_h = height / rows
    bag_len = 0.68
    bag_w = 0.44
    cols_per_row = max(2, int(round(length_y / bag_len)))

    for r in range(rows):
        z = (r + 0.5) * bag_h
        stagger = (bag_len * 0.45) if (r % 2 == 1) else 0.0
        count = cols_per_row - (1 if (r % 2 == 1 and cols_per_row > 2) else 0)
        start_y = center_xy[1] - (count - 1) * bag_len * 0.5
        for c in range(count):
            y = start_y + c * bag_len + rng.uniform(-0.02, 0.02)
            # Double-thick bottom 2 rows for sturdy military bunker look
            x_offsets = [-0.18, 0.18] if r < 2 else [0.0]
            for xi, x_off in enumerate(x_offsets):
                mesh = bpy.data.meshes.new(f"{prefix}_Bag_{r}_{c}_{xi}_M")
                bm = bmesh.new()
                bmesh.ops.create_cube(bm, size=1.0)
                bmesh.ops.scale(
                    bm,
                    vec=(bag_w, bag_len * 0.94, bag_h * 0.96),
                    verts=bm.verts,
                )
                bmesh.ops.bevel(
                    bm,
                    geom=list(bm.edges),
                    offset=0.06,
                    segments=2,
                    affect="EDGES",
                )
                bm.to_mesh(mesh)
                bm.free()

                obj = bpy.data.objects.new(f"{prefix}_Bag_{r}_{c}_{xi}", mesh)
                obj.location = (
                    center_xy[0] + x_off + rng.uniform(-0.015, 0.015),
                    y + (stagger * 0.15 if r % 2 == 1 else 0.0),
                    z,
                )
                obj.rotation_euler = (
                    rng.uniform(-0.03, 0.03),
                    rng.uniform(-0.03, 0.03),
                    rng.uniform(-0.06, 0.06),
                )
                obj.data.materials.append(mat_a if (r + c + xi) % 2 == 0 else mat_b)
                link_obj(obj, col)


def add_jersey_barrier(name, center_xy, length, height, along_x, mat_concrete, mat_stripe, col):
    """Build tapered Jersey concrete barrier with hazard stripe cap."""
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm = bmesh.new()

    hl = length * 0.5
    # Profile in (width_axis, z): wide base -> sloped knee -> narrow top
    prof = [
        (-0.42, 0.0),
        (0.42, 0.0),
        (0.36, 0.18),
        (0.20, 0.42),
        (0.16, height),
        (-0.16, height),
        (-0.20, 0.42),
        (-0.36, 0.18),
    ]

    v_front = []
    v_back = []
    for w_val, z_val in prof:
        if along_x:
            v_front.append(bm.verts.new((-hl, w_val, z_val)))
            v_back.append(bm.verts.new((hl, w_val, z_val)))
        else:
            v_front.append(bm.verts.new((w_val, -hl, z_val)))
            v_back.append(bm.verts.new((w_val, hl, z_val)))

    bm.faces.new(v_front)
    bm.faces.new(list(reversed(v_back)))
    n = len(prof)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new([v_front[i], v_front[j], v_back[j], v_back[i]])

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    obj.location = (center_xy[0], center_xy[1], 0.0)
    obj.data.materials.append(mat_concrete)
    link_obj(obj, col)

    # Top hazard stripe strip
    stripe_sz = (length * 0.92, 0.34, 0.04) if along_x else (0.34, length * 0.92, 0.04)
    add_box(f"{name}_Stripe", (center_xy[0], center_xy[1], height + 0.015), stripe_sz, mat_stripe, col, bevel=0.008)


def build():
    clear_scene()
    rng = random.Random(42)

    col_env = ensure_collection("TrainingRange_Environment")
    col_covers = ensure_collection("TrainingRange_Covers")
    col_props = ensure_collection("TrainingRange_Props")

    # Materials (Stylized Low-Poly Palette)
    mat_floor = make_mat("ConcreteFloor", (0.19, 0.21, 0.24, 1.0), roughness=0.92)
    mat_curb = make_mat("ConcreteCurb", (0.36, 0.38, 0.42, 1.0), roughness=0.86)
    mat_alpha_pad = make_mat("AlphaPad", (0.16, 0.24, 0.34, 1.0), roughness=0.85)
    mat_bravo_pad = make_mat("BravoPad", (0.34, 0.19, 0.18, 1.0), roughness=0.85)
    mat_yellow = make_mat("RangeStripeYellow", (0.90, 0.72, 0.14, 1.0), roughness=0.55)
    mat_white = make_mat("RangeStripeWhite", (0.85, 0.87, 0.90, 1.0), roughness=0.60)
    mat_wall = make_mat("WallConcrete", (0.42, 0.44, 0.48, 1.0), roughness=0.84)
    mat_pillar = make_mat("WallPillar", (0.30, 0.32, 0.36, 1.0), roughness=0.80)
    mat_steel = make_mat("DarkSteel", (0.15, 0.17, 0.20, 1.0), roughness=0.45, metallic=0.6)
    mat_canopy = make_mat("ShelterRoof", (0.25, 0.31, 0.28, 1.0), roughness=0.72, metallic=0.15)
    mat_sand_a = make_mat("SandbagA", (0.64, 0.54, 0.38, 1.0), roughness=0.95)
    mat_sand_b = make_mat("SandbagB", (0.55, 0.46, 0.32, 1.0), roughness=0.95)
    mat_jersey = make_mat("JerseyConcrete", (0.58, 0.60, 0.62, 1.0), roughness=0.84)
    mat_barrel_red = make_mat("BarrelRed", (0.72, 0.20, 0.18, 1.0), roughness=0.52, metallic=0.25)
    mat_barrel_olive = make_mat("BarrelOlive", (0.28, 0.36, 0.24, 1.0), roughness=0.58, metallic=0.2)
    mat_rubber = make_mat("TireRubber", (0.09, 0.10, 0.11, 1.0), roughness=0.92)

    # 1. Floor & Tactical Firing Pads (Blender: X = Godot X, Y = -Godot Z, Z = Godot Y)
    add_box("Range_Floor", (0.0, 0.0, -0.25), (RANGE_W, RANGE_D, 0.5), mat_floor, col_env)
    add_box("Alpha_FiringPad", (-7.6, 0.35, 0.012), (3.8, 5.4, 0.025), mat_alpha_pad, col_env, bevel=0.01)
    add_box("Bravo_FiringPad", (7.6, -0.35, 0.012), (3.8, 5.4, 0.025), mat_bravo_pad, col_env, bevel=0.01)

    # Firing & Center Line Markings
    add_box("Line_Center", (0.0, 0.0, 0.018), (0.16, RANGE_D - 1.6, 0.015), mat_yellow, col_env)
    add_box("Line_AlphaFiring", (-5.5, 0.0, 0.018), (0.14, 8.6, 0.015), mat_white, col_env)
    add_box("Line_BravoFiring", (5.5, 0.0, 0.018), (0.14, 8.6, 0.015), mat_white, col_env)
    for d_x in [-4.0, -2.0, 2.0, 4.0]:
        add_box(f"Dash_{d_x}", (d_x, 0.0, 0.018), (0.9, 0.12, 0.012), mat_white, col_env)

    # 2. Perimeter Range Walls + Pillars
    wh = 2.1
    wt = 0.75
    add_box("Wall_North", (0.0, RANGE_D * 0.5 + wt * 0.5, wh * 0.5), (RANGE_W + wt * 2, wt, wh), mat_wall, col_env, bevel=0.04)
    add_box("Wall_South", (0.0, -RANGE_D * 0.5 - wt * 0.5, wh * 0.5), (RANGE_W + wt * 2, wt, wh), mat_wall, col_env, bevel=0.04)
    add_box("Wall_West", (-RANGE_W * 0.5 - wt * 0.5, 0.0, wh * 0.5), (wt, RANGE_D, wh), mat_wall, col_env, bevel=0.04)
    add_box("Wall_East", (RANGE_W * 0.5 + wt * 0.5, 0.0, wh * 0.5), (wt, RANGE_D, wh), mat_wall, col_env, bevel=0.04)

    # Wall Pillars & Trim Caps
    for px in range(-12, 13, 6):
        add_box(f"Pillar_N_{px}", (float(px), RANGE_D * 0.5 + 0.15, (wh + 0.25) * 0.5), (0.55, 0.95, wh + 0.25), mat_pillar, col_env, bevel=0.03)
        add_box(f"Pillar_S_{px}", (float(px), -RANGE_D * 0.5 - 0.15, (wh + 0.25) * 0.5), (0.55, 0.95, wh + 0.25), mat_pillar, col_env, bevel=0.03)

    # Tactical Shelters behind the outer back walls (framing spawn corners without blocking camera)
    for side, sx in [("Alpha", -11.8), ("Bravo", 11.8)]:
        for py in [-3.4, 3.4]:
            add_cylinder(f"ShelterPost_{side}_{py}", (sx, py, 1.45), 0.10, 2.9, 8, mat_steel, col_env)
        add_box(f"ShelterRoof_{side}", (sx, 0.0, 2.95), (2.4, 7.6, 0.14), mat_canopy, col_env, bevel=0.03)

    # 3. Primary Combat Covers (Blender Y = -Godot Z)
    # Alpha Cover (Godot: x=-6.4, z=-0.35 -> Blender: x=-6.4, y=0.35)
    add_sandbag_wall("Alpha_Sandbag", (-6.4, 0.35), 2.8, 0.98, mat_sand_a, mat_sand_b, col_covers, rng)

    # Bravo Cover (Godot: x=6.4, z=0.35 -> Blender: x=6.4, y=-0.35)
    add_jersey_barrier("Bravo_Jersey", (6.4, -0.35), 2.8, 0.98, False, mat_jersey, mat_yellow, col_covers)

    # Mid-North Cover (Godot: x=-1.6, z=-3.1 -> Blender: x=-1.6, y=3.1)
    add_jersey_barrier("Mid_North_Jersey", (-1.6, 3.1), 2.4, 0.95, True, mat_jersey, mat_yellow, col_covers)

    # Mid-South Cover (Godot: x=1.6, z=3.1 -> Blender: x=1.6, y=-3.1)
    add_box("Mid_South_Curb", (1.6, -3.1, 0.08), (2.5, 0.92, 0.16), mat_curb, col_covers, bevel=0.02)
    add_sandbag_wall("Mid_South_Sandbag", (1.6, -3.1), 2.2, 0.92, mat_sand_a, mat_sand_b, col_covers, rng)
    # Rotate Mid_South_Sandbag 90 deg around Z? Better: build barrier along X directly using rotated parent or boxes
    # Actually let's adjust Mid_South_Sandbag objects to align along X!
    for o in list(col_covers.objects):
        if o.name.startswith("Mid_South_Sandbag_"):
            rel = Vector((o.location.x - 1.6, o.location.y + 3.1, 0.0))
            o.location.x = 1.6 - rel.y
            o.location.y = -3.1 + rel.x
            o.rotation_euler.z += math.pi * 0.5

    # 4. Military Props (Barrels & Tire Stacks along flanks)
    for bname, bx, by, bmat in [
        ("Barrel_1", -9.2, -5.2, mat_barrel_olive),
        ("Barrel_2", -8.4, -5.6, mat_barrel_red),
        ("Barrel_3", 9.2, 5.2, mat_barrel_red),
        ("Barrel_4", 8.5, 5.7, mat_barrel_olive),
    ]:
        add_cylinder(bname, (bx, by, 0.52), 0.34, 1.04, 12, bmat, col_props)

    for tx, ty in [(-3.6, -6.2), (3.6, 6.2)]:
        for i in range(3):
            add_cylinder(f"Tire_{tx}_{i}", (tx + (0.04 if i == 1 else 0.0), ty, 0.14 + i * 0.27), 0.44, 0.26, 14, mat_rubber, col_props)

    # Save .blend and export .glb
    os.makedirs(os.path.dirname(OUT_BLEND), exist_ok=True)
    os.makedirs(os.path.dirname(OUT_GLB), exist_ok=True)

    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
    bpy.ops.export_scene.gltf(
        filepath=OUT_GLB,
        export_format="GLB",
        export_yup=True,
        export_apply=True,
    )
    print(f"BUILT_TRAINING_RANGE_OK blend={OUT_BLEND} glb={OUT_GLB}")


if __name__ == "__main__":
    build()
