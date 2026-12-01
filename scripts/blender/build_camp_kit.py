"""
Blender 5.2 generator script for Combat Urban City - Enemy Camp Modular Kit (Phase 1).
Generates tactical military camp modules (Origin at bottom center Z=0, front -Y in Blender = -Z in Godot):
1. camp_gate_arch.glb       - Concrete gate pillars, overhead military sign/crossbeam, warning lights & raised barrier arm (4.0m clear opening)
2. camp_gate_hut.glb        - Guard booth body (2.0 x 2.0 x 2.4m) with concrete base, doorway, windows & interior desk
3. camp_gate_hut_roof.glb   - Guard booth corrugated roof (for _roof_root toggle)
4. camp_fence_pillar.glb    - Concrete perimeter wall buttress pillar + Y-bracket barbed wire support (2.2m wall ref height)
5. camp_fence_chain_post.glb- Chainlink steel post with angled barbed-wire arm
6. camp_watchtower_legs.glb - 4-post braced timber/steel tower frame + platform deck (3.0 x 3.0m, 3.5m ref height)
7. camp_watchtower_top.glb  - Watchtower guard rails on 3 outer sides (open on -X for ramp)
8. camp_watchtower_roof.glb - Watchtower 4-post corrugated pitched roof (for _roof_root toggle)

Exports:
- d:/ChungPX3/Games/cuc/assets/blender/camp_kit.blend
- d:/ChungPX3/Games/cuc/assets/models/camp/*.glb
"""

import math
import os
import random
import bpy
import bmesh
from mathutils import Vector

OUT_BLEND = r"d:/ChungPX3/Games/cuc/assets/blender/camp_kit.blend"
OUT_DIR_GLB = r"d:/ChungPX3/Games/cuc/assets/models/camp"


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def ensure_collection(name, parent=None):
    col = bpy.data.collections.new(name)
    if parent is None:
        bpy.context.scene.collection.children.link(col)
    else:
        parent.children.link(col)
    return col


def make_mat(name, rgba, roughness=0.85, metallic=0.0, emission=None):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = rgba
        bsdf.inputs["Roughness"].default_value = roughness
        bsdf.inputs["Metallic"].default_value = metallic
        if emission is not None and "Emission Color" in bsdf.inputs:
            bsdf.inputs["Emission Color"].default_value = emission
            bsdf.inputs["Emission Strength"].default_value = 1.6
    return mat


def link_obj(obj, col):
    col.objects.link(obj)
    return obj


def add_box(name, loc, size, mat, col, rot_euler=(0.0, 0.0, 0.0), bevel=0.0):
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
    obj.rotation_euler = rot_euler
    obj.data.materials.append(mat)
    return link_obj(obj, col)


def add_icosphere(name, loc, scale_vec, subdivisions, mat, col, jitter=0.0, seed=1):
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdivisions, radius=0.5)
    if jitter > 0.0:
        rng = random.Random(seed)
        for v in bm.verts:
            f = 1.0 + rng.uniform(-jitter, jitter)
            v.co.x *= f
            v.co.y *= f
            v.co.z *= 1.0 + rng.uniform(-jitter * 0.7, jitter * 0.7)
    bmesh.ops.scale(bm, vec=scale_vec, verts=bm.verts)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    obj.location = loc
    obj.data.materials.append(mat)
    return link_obj(obj, col)


def add_cylinder(name, loc, radius, depth, segments, mat, col, rot_euler=(0.0, 0.0, 0.0), radius2=None):
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm = bmesh.new()
    r2 = radius if radius2 is None else radius2
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=radius,
        radius2=r2,
        depth=depth,
    )
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    obj.location = loc
    obj.rotation_euler = rot_euler
    obj.data.materials.append(mat)
    return link_obj(obj, col)


def add_icosphere(name, loc, scale_vec, subdivisions, mat, col, jitter=0.0, seed=1):
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdivisions, radius=0.5)
    if jitter > 0.0:
        rng = random.Random(seed)
        for v in bm.verts:
            f = 1.0 + rng.uniform(-jitter, jitter)
            v.co.x *= f
            v.co.y *= f
            v.co.z *= 1.0 + rng.uniform(-jitter * 0.7, jitter * 0.7)
    bmesh.ops.scale(bm, vec=scale_vec, verts=bm.verts)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    obj.location = loc
    obj.data.materials.append(mat)
    return link_obj(obj, col)


def add_corrugated_roof(name, loc, width, depth, mat_roof, mat_trim, col, pitch_h=0.28):
    """Low-poly hipped/pitched corrugated metal roof with overhang trim."""
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm = bmesh.new()
    hw = width * 0.5
    hd = depth * 0.5
    t = 0.08
    # Base eave vertices
    b0 = bm.verts.new((-hw, -hd, 0.0))
    b1 = bm.verts.new((hw, -hd, 0.0))
    b2 = bm.verts.new((hw, hd, 0.0))
    b3 = bm.verts.new((-hw, hd, 0.0))
    # Ridge vertices along X
    rw = max(0.2, hw - hd * 0.45)
    r0 = bm.verts.new((-rw, 0.0, pitch_h))
    r1 = bm.verts.new((rw, 0.0, pitch_h))
    # Bottom skirt
    s0 = bm.verts.new((-hw, -hd, -t))
    s1 = bm.verts.new((hw, -hd, -t))
    s2 = bm.verts.new((hw, hd, -t))
    s3 = bm.verts.new((-hw, hd, -t))

    bm.faces.new((b0, b1, r1, r0))
    bm.faces.new((b1, b2, r1))
    bm.faces.new((b2, b3, r0, r1))
    bm.faces.new((b3, b0, r0))
    # Skirt & underside
    bm.faces.new((s0, s1, b1, b0))
    bm.faces.new((s1, s2, b2, b1))
    bm.faces.new((s2, s3, b3, b2))
    bm.faces.new((s3, s0, b0, b3))
    bm.faces.new((s3, s2, s1, s0))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    obj.location = loc
    obj.data.materials.append(mat_roof)
    link_obj(obj, col)

    # Corrugation ribs on front/back slopes for top-down readability
    rib_count = max(4, int(width / 0.42))
    for i in range(rib_count):
        rx = -hw + 0.22 + i * ((width - 0.44) / max(1, rib_count - 1))
        for side_y in (-1.0, 1.0):
            ang = math.atan2(pitch_h, hd)
            rib_len = math.hypot(hd * 0.92, pitch_h * 0.92)
            add_box(
                f"{name}_Rib_{i}_{int(side_y)}",
                (loc[0] + rx, loc[1] + side_y * hd * 0.48, loc[2] + pitch_h * 0.48),
                (0.05, rib_len, 0.03),
                mat_trim,
                col,
                rot_euler=(-side_y * ang, 0.0, 0.0),
            )
    return obj


def export_collection_glb(col, filename):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in col.all_objects:
        obj.select_set(True)
    path = os.path.join(OUT_DIR_GLB, filename)
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
    )
    print(f"EXPORTED {path} ({len(col.all_objects)} objects)")


def build():
    clear_scene()
    os.makedirs(os.path.dirname(OUT_BLEND), exist_ok=True)
    os.makedirs(OUT_DIR_GLB, exist_ok=True)

    # Shared military palette matching CampRaid PBR aesthetic
    mat_concrete = make_mat("Camp_Concrete", (0.38, 0.43, 0.44, 1.0), roughness=0.88)
    mat_concrete_dark = make_mat("Camp_ConcreteDark", (0.24, 0.27, 0.28, 1.0), roughness=0.90)
    mat_olive = make_mat("Camp_OliveWall", (0.27, 0.36, 0.30, 1.0), roughness=0.84)
    mat_steel = make_mat("Camp_DarkSteel", (0.18, 0.20, 0.22, 1.0), roughness=0.52, metallic=0.65)
    mat_wire = make_mat("Camp_BarbedWire", (0.42, 0.44, 0.46, 1.0), roughness=0.45, metallic=0.80)
    mat_wood = make_mat("Camp_Timber", (0.36, 0.25, 0.16, 1.0), roughness=0.88)
    mat_wood_plank = make_mat("Camp_WoodPlank", (0.42, 0.30, 0.19, 1.0), roughness=0.86)
    mat_roof = make_mat("Camp_CorrugatedRoof", (0.46, 0.49, 0.51, 1.0), roughness=0.62, metallic=0.35)
    mat_roof_trim = make_mat("Camp_RoofTrim", (0.32, 0.35, 0.37, 1.0), roughness=0.68, metallic=0.35)
    mat_hazard_red = make_mat("Camp_HazardRed", (0.76, 0.14, 0.12, 1.0), roughness=0.55)
    mat_hazard_white = make_mat("Camp_HazardWhite", (0.86, 0.86, 0.84, 1.0), roughness=0.60)
    mat_hazard_yellow = make_mat("Camp_HazardYellow", (0.85, 0.64, 0.12, 1.0), roughness=0.55)
    mat_glass = make_mat("Camp_Glass", (0.16, 0.26, 0.32, 1.0), roughness=0.18, metallic=0.15)
    mat_light_red = make_mat("Camp_BeaconRed", (0.95, 0.15, 0.10, 1.0), roughness=0.30, emission=(0.95, 0.15, 0.10, 1.0))
    mat_rubber = make_mat("Camp_TireRubber", (0.09, 0.09, 0.10, 1.0), roughness=0.92)
    mat_canvas = make_mat("Camp_TruckCanvas", (0.36, 0.40, 0.27, 1.0), roughness=0.90)
    mat_sand_a = make_mat("Camp_SandbagA", (0.60, 0.52, 0.38, 1.0), roughness=0.95)
    mat_sand_b = make_mat("Camp_SandbagB", (0.52, 0.45, 0.33, 1.0), roughness=0.95)
    mat_rust = make_mat("Camp_WreckRust", (0.34, 0.19, 0.13, 1.0), roughness=0.88, metallic=0.25)
    mat_char = make_mat("Camp_Charred", (0.12, 0.11, 0.11, 1.0), roughness=0.95)
    mat_headlight = make_mat("Camp_Headlight", (0.98, 0.92, 0.72, 1.0), roughness=0.20, emission=(0.98, 0.92, 0.72, 1.0))
    mat_bark = make_mat("Camp_TreeBark", (0.28, 0.19, 0.12, 1.0), roughness=0.95)
    mat_leaf_a = make_mat("Camp_LeafPine", (0.15, 0.30, 0.14, 1.0), roughness=0.90)
    mat_leaf_b = make_mat("Camp_LeafBroad", (0.21, 0.36, 0.16, 1.0), roughness=0.90)
    mat_rock = make_mat("Camp_Rock", (0.42, 0.41, 0.38, 1.0), roughness=0.92)
    mat_bed_sheet = make_mat("Camp_BedSheet", (0.25, 0.33, 0.23, 1.0), roughness=0.90)
    mat_pillow = make_mat("Camp_Pillow", (0.78, 0.78, 0.74, 1.0), roughness=0.88)
    mat_screen = make_mat("Camp_Screen", (0.18, 0.48, 0.56, 1.0), roughness=0.25, emission=(0.14, 0.42, 0.50, 1.0))

    # =========================================================================
    # 1. GATE ARCH + RAISED BARRIER (4.0m clear opening: x in [-2.0, +2.0])
    # =========================================================================
    col_gate_arch = ensure_collection("GateArch")
    for sx in (-1.0, 1.0):
        px = sx * 2.30
        # Plinth base
        add_box(f"GatePillarBase_{sx}", (px, 0.0, 0.20), (0.72, 0.78, 0.40), mat_concrete_dark, col_gate_arch, bevel=0.03)
        # Main concrete pillar
        add_box(f"GatePillar_{sx}", (px, 0.0, 1.75), (0.56, 0.62, 2.75), mat_concrete, col_gate_arch, bevel=0.025)
        # Hazard band near base
        add_box(f"GatePillarStripe_{sx}", (px, 0.0, 0.52), (0.58, 0.64, 0.18), mat_hazard_yellow, col_gate_arch)
        # Cap & red beacon light
        add_box(f"GatePillarCap_{sx}", (px, 0.0, 3.20), (0.68, 0.74, 0.16), mat_concrete_dark, col_gate_arch, bevel=0.02)
        add_cylinder(f"GateBeaconBase_{sx}", (px, 0.0, 3.32), 0.10, 0.08, 10, mat_steel, col_gate_arch)
        add_cylinder(f"GateBeacon_{sx}", (px, 0.0, 3.43), 0.08, 0.14, 10, mat_light_red, col_gate_arch)

    # Overhead steel truss beam & military camp sign
    add_box("GateOverheadBeam", (0.0, 0.0, 3.00), (4.70, 0.24, 0.24), mat_steel, col_gate_arch, bevel=0.015)
    add_box("GateSignBoard", (0.0, 0.0, 3.16), (2.20, 0.10, 0.52), mat_olive, col_gate_arch, bevel=0.015)
    add_box("GateSignBorder", (0.0, 0.0, 3.16), (2.26, 0.06, 0.58), mat_hazard_yellow, col_gate_arch)
    # Small star/chevron emblem on sign front & back
    add_box("GateSignEmblem", (0.0, 0.0, 3.16), (0.28, 0.13, 0.28), mat_hazard_yellow, col_gate_arch, rot_euler=(0.0, math.radians(45.0), 0.0))

    # Barrier mechanism on -X side (clear of 4.0m roadway, raised at ~72 deg)
    bx = -2.30
    by = -0.58
    add_box("BarrierPedestal", (bx, by, 0.52), (0.36, 0.36, 1.04), mat_hazard_yellow, col_gate_arch, bevel=0.02)
    add_box("BarrierPedestalBase", (bx, by, 0.06), (0.48, 0.48, 0.12), mat_concrete_dark, col_gate_arch, bevel=0.015)
    add_cylinder("BarrierPivot", (bx, by, 0.96), 0.10, 0.42, 10, mat_steel, col_gate_arch, rot_euler=(math.pi * 0.5, 0.0, 0.0))
    # Raised barrier arm (angled 70 deg up from horizontal along +X)
    arm_ang = math.radians(70.0)
    pivot_pt = Vector((bx, by, 0.96))
    arm_dir = Vector((math.cos(arm_ang), 0.0, math.sin(arm_ang)))
    # Counterweight
    cw_pos = pivot_pt - arm_dir * 0.45
    add_box("BarrierCounterweight", cw_pos, (0.50, 0.14, 0.22), mat_steel, col_gate_arch, rot_euler=(0.0, -arm_ang, 0.0), bevel=0.015)
    # Striped arm segments (6 segments totaling 3.6m)
    seg_len = 0.60
    for s in range(6):
        seg_pos = pivot_pt + arm_dir * (0.35 + s * seg_len)
        seg_mat = mat_hazard_red if s % 2 == 0 else mat_hazard_white
        add_box(f"BarrierArm_{s}", seg_pos, (seg_len - 0.01, 0.07, 0.10), seg_mat, col_gate_arch, rot_euler=(0.0, -arm_ang, 0.0))

    # Double steel security gate leaves swung open inward (+Y in Blender = inward in Godot)
    gate_open_ang = math.radians(102.0)
    for sx in (-1.0, 1.0):
        hinge_x = sx * 1.98
        # Direction from hinge along open leaf
        ang = -sx * gate_open_ang
        leaf_dir = Vector(( -sx * math.cos(gate_open_ang), math.sin(gate_open_ang), 0.0))
        leaf_center = Vector((hinge_x, 0.0, 1.12)) + leaf_dir * 0.94
        rot_z = sx * (math.pi - gate_open_ang)
        # Top, bottom & mid rails
        add_box(f"GateLeafTop_{sx}", (leaf_center.x, leaf_center.y, 2.02), (1.88, 0.07, 0.08), mat_steel, col_gate_arch, rot_euler=(0.0, 0.0, rot_z))
        add_box(f"GateLeafBot_{sx}", (leaf_center.x, leaf_center.y, 0.22), (1.88, 0.07, 0.10), mat_steel, col_gate_arch, rot_euler=(0.0, 0.0, rot_z))
        add_box(f"GateLeafMid_{sx}", (leaf_center.x, leaf_center.y, 1.12), (1.88, 0.06, 0.06), mat_olive, col_gate_arch, rot_euler=(0.0, 0.0, rot_z))
        # Vertical picket bars
        for b in range(6):
            frac = -0.82 + b * (1.64 / 5.0)
            bar_pos = Vector((hinge_x, 0.0, 1.12)) + leaf_dir * (0.94 + frac)
            add_box(f"GateLeafBar_{sx}_{b}", bar_pos, (0.05, 0.05, 1.84), mat_steel, col_gate_arch, rot_euler=(0.0, 0.0, rot_z))

    # =========================================================================
    # 2. GATE GUARD HUT (2.0 x 2.0 x 2.4m) + SEPARATE ROOF
    # =========================================================================
    col_hut = ensure_collection("GateHut")
    # Concrete slab & lower concrete walls (h = 1.05m, open doorway on -Y / front)
    add_box("HutFloor", (0.0, 0.0, 0.05), (2.06, 2.06, 0.10), mat_concrete_dark, col_hut, bevel=0.015)
    add_box("HutWallBackLower", (0.0, 0.90, 0.55), (2.00, 0.20, 1.00), mat_concrete, col_hut)
    add_box("HutWallLeftLower", (-0.90, 0.0, 0.55), (0.20, 2.00, 1.00), mat_concrete, col_hut)
    add_box("HutWallRightLower", (0.90, 0.0, 0.55), (0.20, 2.00, 1.00), mat_concrete, col_hut)
    # Front doorway jambs (leave 0.9m doorway in middle)
    add_box("HutFrontLeft", (-0.72, -0.90, 1.20), (0.56, 0.20, 2.20), mat_olive, col_hut)
    add_box("HutFrontRight", (0.72, -0.90, 1.20), (0.56, 0.20, 2.20), mat_olive, col_hut)
    add_box("HutFrontLintel", (0.0, -0.90, 2.15), (0.90, 0.20, 0.30), mat_olive, col_hut)
    # Corner steel posts & upper headers
    for cx in (-0.90, 0.90):
        for cy in (-0.90, 0.90):
            add_box(f"HutPost_{cx}_{cy}", (cx, cy, 1.22), (0.16, 0.16, 2.34), mat_steel, col_hut)
    add_box("HutHeaderBack", (0.0, 0.90, 2.22), (1.96, 0.18, 0.32), mat_olive, col_hut)
    add_box("HutHeaderLeft", (-0.90, 0.0, 2.22), (0.18, 1.96, 0.32), mat_olive, col_hut)
    add_box("HutHeaderRight", (0.90, 0.0, 2.22), (0.18, 1.96, 0.32), mat_olive, col_hut)
    # Observation windows (3 sides)
    add_box("HutGlassBack", (0.0, 0.90, 1.56), (1.56, 0.05, 0.98), mat_glass, col_hut)
    add_box("HutGlassLeft", (-0.90, 0.0, 1.56), (0.05, 1.56, 0.98), mat_glass, col_hut)
    add_box("HutGlassRight", (0.90, 0.0, 1.56), (0.05, 1.56, 0.98), mat_glass, col_hut)
    # Interior guard desk (visible when roof hidden!)
    add_box("HutDesk", (0.0, 0.56, 0.78), (1.30, 0.48, 0.07), mat_wood_plank, col_hut, bevel=0.01)
    add_box("HutDeskLegL", (-0.56, 0.56, 0.42), (0.08, 0.42, 0.68), mat_steel, col_hut)
    add_box("HutDeskLegR", (0.56, 0.56, 0.42), (0.08, 0.42, 0.68), mat_steel, col_hut)

    col_hut_roof = ensure_collection("GateHutRoof")
    add_corrugated_roof("HutRoof", (0.0, 0.0, 2.42), 2.55, 2.55, mat_roof, mat_roof_trim, col_hut_roof, pitch_h=0.34)

    # =========================================================================
    # 3. FENCE PILLAR (Concrete wall buttress + Y-arm barbed wire) & CHAINLINK POST
    # =========================================================================
    col_fence_pillar = ensure_collection("FencePillar")
    add_box("FencePillarBase", (0.0, 0.0, 0.14), (0.62, 0.62, 0.28), mat_concrete_dark, col_fence_pillar, bevel=0.02)
    add_box("FencePillarCol", (0.0, 0.0, 1.24), (0.50, 0.50, 2.05), mat_concrete, col_fence_pillar, bevel=0.02)
    add_box("FencePillarCap", (0.0, 0.0, 2.30), (0.58, 0.58, 0.12), mat_concrete_dark, col_fence_pillar, bevel=0.015)
    # Y-arm barbed wire bracket
    for side in (-1.0, 1.0):
        add_box(f"FenceWireArm_{side}", (0.0, side * 0.16, 2.50), (0.06, 0.06, 0.38), mat_steel, col_fence_pillar, rot_euler=(side * math.radians(32.0), 0.0, 0.0))

    col_chain_post = ensure_collection("FenceChainPost")
    add_cylinder("ChainPostPole", (0.0, 0.0, 1.15), 0.075, 2.30, 8, mat_steel, col_chain_post)
    add_cylinder("ChainPostFooting", (0.0, 0.0, 0.08), 0.14, 0.16, 8, mat_concrete_dark, col_chain_post)
    # Angled barbed wire arm
    add_box("ChainPostArm", (0.0, 0.14, 2.42), (0.05, 0.05, 0.36), mat_steel, col_chain_post, rot_euler=(math.radians(36.0), 0.0, 0.0))
    add_cylinder("ChainPostWireTip", (0.0, 0.24, 2.55), 0.02, 0.28, 6, mat_wire, col_chain_post, rot_euler=(0.0, math.pi * 0.5, 0.0))

    # =========================================================================
    # 4. WATCHTOWER (3.0 x 3.0m, 3.5m ref height) - LEGS, TOP RAILS, ROOF
    # =========================================================================
    col_tower_legs = ensure_collection("WatchtowerLegs")
    th = 3.50
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            # Concrete footing
            add_box(f"TowerFoot_{sx}_{sy}", (sx * 1.32, sy * 1.32, 0.12), (0.38, 0.38, 0.24), mat_concrete_dark, col_tower_legs, bevel=0.02)
            # Timber/steel main post
            add_box(f"TowerPost_{sx}_{sy}", (sx * 1.32, sy * 1.32, th * 0.5), (0.24, 0.24, th), mat_wood, col_tower_legs, bevel=0.015)

    # Cross bracing on 4 sides (keep -X upper half clear enough / high cross brace)
    brace_len = math.hypot(2.64, th * 0.45)
    brace_ang = math.atan2(th * 0.45, 2.64)
    for sy in (-1.0, 1.0):
        add_box(f"TowerBraceY_A_{sy}", (0.0, sy * 1.32, th * 0.48), (brace_len, 0.10, 0.12), mat_wood, col_tower_legs, rot_euler=(0.0, brace_ang, 0.0))
        add_box(f"TowerBraceY_B_{sy}", (0.0, sy * 1.32, th * 0.48), (brace_len, 0.10, 0.12), mat_wood, col_tower_legs, rot_euler=(0.0, -brace_ang, 0.0))
    # Outer +X side brace
    add_box("TowerBraceX_A", (1.32, 0.0, th * 0.48), (0.10, brace_len, 0.12), mat_wood, col_tower_legs, rot_euler=(brace_ang, 0.0, 0.0))
    add_box("TowerBraceX_B", (1.32, 0.0, th * 0.48), (0.10, brace_len, 0.12), mat_wood, col_tower_legs, rot_euler=(-brace_ang, 0.0, 0.0))
    # Horizontal mid-girts
    for sy in (-1.0, 1.0):
        add_box(f"TowerGirtY_{sy}", (0.0, sy * 1.32, th * 0.5), (2.75, 0.12, 0.14), mat_steel, col_tower_legs)
    add_box("TowerGirtX_Out", (1.32, 0.0, th * 0.5), (0.12, 2.75, 0.14), mat_steel, col_tower_legs)

    # Platform frame & wooden plank deck at Z = th (3.5m)
    add_box("TowerDeckFrame", (0.0, 0.0, th - 0.12), (3.04, 3.04, 0.20), mat_steel, col_tower_legs)
    for p in range(8):
        py = -1.30 + p * (2.60 / 7.0)
        add_box(f"TowerPlank_{p}", (0.0, py, th - 0.01), (2.96, 0.32, 0.05), mat_wood_plank, col_tower_legs, bevel=0.008)

    # Top guard rails (Origin at deck level Z = 0, placed at y = tower_height in Godot)
    col_tower_top = ensure_collection("WatchtowerTop")
    # 3 protected sides: +X (outer), +Y, -Y; leave -X open for ramp entry
    # Lower armor skirt (0.55m) + top steel rail (1.0m)
    add_box("TowerSkirt_Out", (1.42, 0.0, 0.32), (0.12, 2.96, 0.64), mat_olive, col_tower_top, bevel=0.015)
    add_box("TowerSkirt_A", (0.0, 1.42, 0.32), (2.96, 0.12, 0.64), mat_olive, col_tower_top, bevel=0.015)
    add_box("TowerSkirt_B", (0.0, -1.42, 0.32), (2.96, 0.12, 0.64), mat_olive, col_tower_top, bevel=0.015)

    add_box("TowerRail_Out", (1.42, 0.0, 1.00), (0.10, 2.98, 0.08), mat_steel, col_tower_top)
    add_box("TowerRail_A", (0.0, 1.42, 1.00), (2.98, 0.10, 0.08), mat_steel, col_tower_top)
    add_box("TowerRail_B", (0.0, -1.42, 1.00), (2.98, 0.10, 0.08), mat_steel, col_tower_top)

    # Watchtower roof (Origin at deck level Z = 0, placed into _roof_root at y = tower_height)
    col_tower_roof = ensure_collection("WatchtowerRoof")
    for cx in (-1.32, 1.32):
        for cy in (-1.32, 1.32):
            add_box(f"TowerRoofPost_{cx}_{cy}", (cx, cy, 1.25), (0.14, 0.14, 2.50), mat_wood, col_tower_roof, bevel=0.01)
    add_corrugated_roof("TowerRoof", (0.0, 0.0, 2.52), 3.70, 3.70, mat_roof, mat_roof_trim, col_tower_roof, pitch_h=0.45)
    # Searchlight mounted on outer +X eave corner
    add_box("TowerLightBracket", (1.68, 0.0, 2.56), (0.32, 0.16, 0.12), mat_steel, col_tower_roof)
    add_cylinder("TowerFloodLight", (1.82, 0.0, 2.66), 0.16, 0.18, 10, mat_headlight, col_tower_roof, rot_euler=(0.0, math.radians(115.0), 0.0))

    # =========================================================================
    # 5. MILITARY TRUCK (2.45 x 7.2 x 2.75m, front at -Y -> +Z in Godot)
    # =========================================================================
    col_truck = ensure_collection("MilitaryTruck")
    # Steel chassis & bumpers
    add_box("TruckChassis", (0.0, 0.05, 0.62), (1.85, 6.80, 0.26), mat_steel, col_truck, bevel=0.02)
    add_box("TruckFrontBumper", (0.0, -3.46, 0.56), (2.40, 0.22, 0.28), mat_steel, col_truck, bevel=0.02)
    add_box("TruckRearBumper", (0.0, 3.46, 0.56), (2.34, 0.18, 0.24), mat_steel, col_truck, bevel=0.02)
    # 6 wheels (2 front, 4 rear) resting on Z=0
    for wy in (-2.48, 1.25, 2.50):
        for sx in (-1.0, 1.0):
            add_cylinder(f"TruckTire_{wy}_{sx}", (sx * 1.04, wy, 0.48), 0.48, 0.34, 14, mat_rubber, col_truck, rot_euler=(0.0, math.pi * 0.5, 0.0))
            add_cylinder(f"TruckHub_{wy}_{sx}", (sx * 1.06, wy, 0.48), 0.24, 0.36, 10, mat_olive, col_truck, rot_euler=(0.0, math.pi * 0.5, 0.0))
    # Hood & grille (-Y front)
    add_box("TruckHood", (0.0, -2.76, 1.22), (2.08, 1.26, 0.78), mat_olive, col_truck, bevel=0.05)
    add_box("TruckGrille", (0.0, -3.40, 1.16), (1.42, 0.06, 0.52), mat_steel, col_truck)
    for sx in (-0.86, 0.86):
        add_cylinder(f"TruckHeadlight_{sx}", (sx, -3.41, 1.16), 0.11, 0.06, 10, mat_headlight, col_truck, rot_euler=(math.pi * 0.5, 0.0, 0.0))
    # Cab & windshield
    add_box("TruckCab", (0.0, -1.62, 1.54), (2.24, 1.25, 1.44), mat_olive, col_truck, bevel=0.04)
    add_box("TruckWindshield", (0.0, -2.25, 1.82), (1.94, 0.06, 0.60), mat_glass, col_truck)
    for sx in (-1.13, 1.13):
        add_box(f"TruckDoorGlass_{sx}", (sx, -1.62, 1.82), (0.05, 0.82, 0.54), mat_glass, col_truck)
    # Long cargo bed & arched canvas cover (4.4m bed)
    add_box("TruckBed", (0.0, 1.26, 1.12), (2.42, 4.40, 0.72), mat_olive, col_truck, bevel=0.02)
    add_box("TruckCanvasBody", (0.0, 1.26, 1.98), (2.34, 4.32, 1.08), mat_canvas, col_truck, bevel=0.14)
    add_box("TruckCanvasRidge", (0.0, 1.26, 2.58), (1.48, 4.24, 0.26), mat_canvas, col_truck, bevel=0.08)
    for ry in (-0.70, 0.28, 1.26, 2.24, 3.22):
        add_box(f"TruckRib_{ry}", (0.0, ry, 2.00), (2.38, 0.08, 1.12), mat_olive, col_truck, bevel=0.02)

    # =========================================================================
    # 6. WRECK CAR (2.0 x 4.2 x 1.3m, rusted/charred hull)
    # =========================================================================
    col_wreck = ensure_collection("WreckCar")
    add_box("WreckBody", (0.0, 0.0, 0.56), (1.92, 4.10, 0.68), mat_rust, col_wreck, bevel=0.06)
    add_box("WreckCabin", (0.0, 0.20, 1.08), (1.68, 2.05, 0.48), mat_rust, col_wreck, bevel=0.05)
    add_box("WreckRoofChar", (0.0, 0.25, 1.32), (1.50, 1.70, 0.06), mat_char, col_wreck)
    add_box("WreckHoodBent", (0.05, -1.38, 0.94), (1.76, 1.15, 0.10), mat_char, col_wreck, rot_euler=(math.radians(-11.0), math.radians(4.0), 0.0), bevel=0.02)
    add_box("WreckWindowVoid", (0.0, 0.20, 1.08), (1.72, 1.55, 0.34), mat_char, col_wreck)
    for wy in (-1.30, 1.30):
        for sx in (-0.90, 0.90):
            add_cylinder(f"WreckWheel_{wy}_{sx}", (sx, wy, 0.26), 0.32, 0.24, 12, mat_char, col_wreck, rot_euler=(0.0, math.pi * 0.5, 0.0))

    # =========================================================================
    # 7. SANDBAG WALL (3.0 x 0.8 x 0.9m)
    # =========================================================================
    col_sandbag = ensure_collection("SandbagWall")
    for row in range(3):
        rz = 0.14 + row * 0.28
        cols_x = 4 if row % 2 == 0 else 3
        span_x = 2.86
        step_x = span_x / cols_x
        for c in range(cols_x):
            bx = -span_x * 0.5 + step_x * (c + 0.5)
            for depth_row in (-0.19, 0.19):
                smat = mat_sand_a if (row + c) % 2 == 0 else mat_sand_b
                add_box(f"Bag_{row}_{c}_{depth_row}", (bx, depth_row, rz), (step_x * 0.95, 0.38, 0.27), smat, col_sandbag, bevel=0.06)

    # =========================================================================
    # 8. HAZARD BARREL (r = 0.30m, h = 0.90m, Origin at bottom center Z = 0)
    # =========================================================================
    col_barrel = ensure_collection("Barrel")
    add_cylinder("BarrelBody", (0.0, 0.0, 0.45), 0.29, 0.90, 14, mat_hazard_red, col_barrel)
    for rz in (0.03, 0.30, 0.60, 0.87):
        add_cylinder(f"BarrelRib_{rz}", (0.0, 0.0, rz), 0.305, 0.04, 14, mat_steel, col_barrel)
    add_cylinder("BarrelBung", (0.14, 0.08, 0.91), 0.035, 0.03, 8, mat_steel, col_barrel)

    # =========================================================================
    # 9. AMMO CRATE (1.2 x 1.2 x 1.0m, Origin at bottom center Z = 0)
    # =========================================================================
    col_crate = ensure_collection("AmmoCrate")
    add_box("CrateBody", (0.0, 0.0, 0.50), (1.14, 1.14, 0.92), mat_wood_plank, col_crate, bevel=0.02)
    add_box("CrateLid", (0.0, 0.0, 0.95), (1.20, 1.20, 0.10), mat_wood, col_crate, bevel=0.015)
    add_box("CrateBase", (0.0, 0.0, 0.06), (1.20, 1.20, 0.12), mat_wood, col_crate, bevel=0.015)
    add_box("CrateBandX", (0.0, 0.0, 0.50), (1.18, 0.12, 0.96), mat_steel, col_crate)
    add_box("CrateBandY", (0.0, 0.0, 0.50), (0.12, 1.18, 0.96), mat_steel, col_crate)
    add_box("CrateStripe", (0.0, 0.0, 1.005), (0.55, 0.16, 0.02), mat_hazard_yellow, col_crate)

    # =========================================================================
    # 10. BARRACK ROOF (12.8 x 6.8m, Origin at bottom Z = 0, placed at BUILDING_H)
    # =========================================================================
    col_barrack_roof = ensure_collection("BarrackRoof")
    add_corrugated_roof("BarrackRoofMesh", (0.0, 0.0, 0.10), 12.80, 6.80, mat_roof, mat_roof_trim, col_barrack_roof, pitch_h=0.65)
    # Ridge cap & 2 roof vents
    add_box("BarrackRidgeCap", (0.0, 0.0, 0.76), (11.20, 0.26, 0.10), mat_roof_trim, col_barrack_roof)
    for vx in (-3.2, 3.2):
        add_cylinder(f"BarrackVent_{vx}", (vx, 0.8, 0.65), 0.18, 0.42, 8, mat_steel, col_barrack_roof)
        add_cylinder(f"BarrackVentCap_{vx}", (vx, 0.8, 0.88), 0.26, 0.06, 8, mat_roof_trim, col_barrack_roof)

    # =========================================================================
    # 11. HQ ROOF (16.8 x 10.8m, FOB Camo Netting + Lattice Radio Tower + 2 Dishes)
    # =========================================================================
    col_hq_roof = ensure_collection("HQRoof")
    add_corrugated_roof("HQRoofMesh", (0.0, 0.0, 0.10), 16.80, 10.80, mat_roof, mat_roof_trim, col_hq_roof, pitch_h=0.85)
    add_box("HQRidgeCap", (0.0, 0.0, 0.96), (14.40, 0.30, 0.12), mat_roof_trim, col_hq_roof)

    # Organic camo netting canopy draped over HQ roof
    camo_mesh = bpy.data.meshes.new("HQCamoNet_Mesh")
    bm_c = bmesh.new()
    nx, ny = 10, 7
    verts_grid = []
    rng_camo = random.Random(77)
    for iy in range(ny + 1):
        row_v = []
        v_y = -6.0 + (12.0 * iy / ny)
        edge_y = abs(v_y) > 5.1
        for ix in range(nx + 1):
            v_x = -8.8 + (17.6 * ix / nx)
            edge_x = abs(v_x) > 8.0
            # Tent-like height above roof, drooping at eaves
            base_z = 1.15 - (abs(v_y) / 6.0) * 0.65 - (abs(v_x) / 8.8) * 0.25
            if edge_x or edge_y:
                base_z -= 0.75
            base_z += rng_camo.uniform(-0.14, 0.16)
            row_v.append(bm_c.verts.new((v_x, v_y, max(-1.2, base_z))))
        verts_grid.append(row_v)
    for iy in range(ny):
        for ix in range(nx):
            f = bm_c.faces.new((verts_grid[iy][ix], verts_grid[iy][ix + 1], verts_grid[iy + 1][ix + 1], verts_grid[iy + 1][ix]))
            f.material_index = 0 if (ix + iy + rng_camo.randint(0, 1)) % 2 == 0 else 1
    bmesh.ops.recalc_face_normals(bm_c, faces=bm_c.faces)
    bm_c.to_mesh(camo_mesh)
    bm_c.free()
    camo_obj = bpy.data.objects.new("HQCamoNet", camo_mesh)
    camo_obj.data.materials.append(mat_leaf_a)
    camo_obj.data.materials.append(mat_olive)
    link_obj(camo_obj, col_hq_roof)

    # Tall steel lattice radio tower (6.5m above HQ roof) + guy wires
    tx, ty = 4.5, 0.8
    for sx in (-0.36, 0.36):
        for sy in (-0.36, 0.36):
            add_cylinder(f"HQ_TowerLeg_{sx}_{sy}", (tx + sx * 0.6, ty + sy * 0.6, 4.10), 0.045, 6.40, 6, mat_steel, col_hq_roof, radius2=0.025)
    for lz in (1.6, 2.8, 4.0, 5.2, 6.4):
        w = 0.72 * (1.0 - (lz - 1.0) * 0.08)
        add_box(f"HQ_TowerRingA_{lz}", (tx, ty + w * 0.5, lz), (w, 0.04, 0.04), mat_steel, col_hq_roof)
        add_box(f"HQ_TowerRingB_{lz}", (tx, ty - w * 0.5, lz), (w, 0.04, 0.04), mat_steel, col_hq_roof)
        add_box(f"HQ_TowerRingC_{lz}", (tx + w * 0.5, ty, lz), (0.04, w, 0.04), mat_steel, col_hq_roof)
        add_box(f"HQ_TowerRingD_{lz}", (tx - w * 0.5, ty, lz), (0.04, w, 0.04), mat_steel, col_hq_roof)
    add_cylinder("HQ_TowerSpire", (tx, ty, 7.65), 0.025, 1.20, 6, mat_steel, col_hq_roof)
    add_cylinder("HQ_TowerBeacon", (tx, ty, 8.28), 0.07, 0.14, 8, mat_light_red, col_hq_roof)
    # 2 White satellite dishes on HQ roof
    for dx, dy, yaw in ((-2.4, 2.0, 0.5), (1.8, -2.4, -0.6)):
        add_cylinder(f"HQ_DishPed_{dx}", (dx, dy, 1.25), 0.08, 0.70, 8, mat_steel, col_hq_roof)
        add_cylinder(f"HQ_Dish_{dx}", (dx, dy, 1.68), 0.72, 0.18, 14, mat_hazard_white, col_hq_roof, rot_euler=(math.radians(52.0), 0.0, yaw), radius2=0.18)

    # =========================================================================
    # 12. WALL WINDOW FRAME (1.6 x 0.38 x 1.05m, visual insert for building walls)
    # =========================================================================
    col_window = ensure_collection("WallWindow")
    add_box("WinFrameTop", (0.0, 0.0, 0.48), (1.64, 0.40, 0.08), mat_steel, col_window)
    add_box("WinFrameBot", (0.0, 0.0, -0.48), (1.68, 0.44, 0.10), mat_concrete_dark, col_window)
    add_box("WinFrameL", (-0.78, 0.0, 0.0), (0.08, 0.40, 0.96), mat_steel, col_window)
    add_box("WinFrameR", (0.78, 0.0, 0.0), (0.08, 0.40, 0.96), mat_steel, col_window)
    add_box("WinMullion", (0.0, 0.0, 0.0), (0.06, 0.38, 0.92), mat_steel, col_window)
    add_box("WinGlass", (0.0, 0.0, 0.0), (1.48, 0.34, 0.88), mat_glass, col_window)

    # =========================================================================
    # 13. BARRACK BED (0.9 x 2.0 x 0.65m, Origin at bottom Z = 0)
    # =========================================================================
    col_bed = ensure_collection("BarrackBed")
    add_box("BedFrame", (0.0, 0.0, 0.24), (0.88, 1.98, 0.10), mat_steel, col_bed)
    for lx in (-0.40, 0.40):
        for ly in (-0.94, 0.94):
            add_box(f"BedLeg_{lx}_{ly}", (lx, ly, 0.12), (0.06, 0.06, 0.24), mat_steel, col_bed)
    add_box("BedHeadboard", (0.0, -0.95, 0.42), (0.88, 0.06, 0.46), mat_wood, col_bed)
    add_box("BedMattress", (0.0, 0.02, 0.38), (0.82, 1.84, 0.18), mat_bed_sheet, col_bed, bevel=0.03)
    add_box("BedPillow", (0.0, -0.68, 0.51), (0.56, 0.34, 0.10), mat_pillow, col_bed, bevel=0.03)

    # =========================================================================
    # 14. HQ COMMAND DESK (1.8 x 0.7 x 0.8m, Origin at bottom Z = 0)
    # =========================================================================
    col_desk = ensure_collection("HQDesk")
    add_box("DeskTop", (0.0, 0.0, 0.76), (1.80, 0.70, 0.07), mat_wood_plank, col_desk, bevel=0.015)
    add_box("DeskSideL", (-0.82, 0.0, 0.38), (0.08, 0.64, 0.72), mat_steel, col_desk)
    add_box("DeskSideR", (0.82, 0.0, 0.38), (0.08, 0.64, 0.72), mat_steel, col_desk)
    add_box("DeskMap", (-0.28, 0.02, 0.80), (0.68, 0.46, 0.02), mat_hazard_white, col_desk)
    add_box("DeskMonitorBase", (0.45, -0.14, 0.82), (0.24, 0.18, 0.04), mat_steel, col_desk)
    add_box("DeskMonitor", (0.45, -0.18, 0.98), (0.52, 0.05, 0.32), mat_screen, col_desk, rot_euler=(math.radians(10.0), 0.0, 0.0))

    # =========================================================================
    # 15. NATURE: MULTI-TIER PINE, BROADLEAF TREE, BUSH CLUSTER, ROCK
    # =========================================================================
    col_pine = ensure_collection("TreePine")
    add_cylinder("PineTrunk", (0.0, 0.0, 1.35), 0.24, 2.70, 8, mat_bark, col_pine, radius2=0.14)
    add_cylinder("PineTier1", (0.0, 0.0, 2.35), 1.65, 1.85, 9, mat_leaf_a, col_pine, radius2=0.35)
    add_cylinder("PineTier2", (0.0, 0.0, 3.55), 1.30, 1.65, 9, mat_leaf_a, col_pine, radius2=0.22)
    add_cylinder("PineTier3", (0.0, 0.0, 4.65), 0.88, 1.45, 9, mat_leaf_b, col_pine, radius2=0.02)

    col_broad = ensure_collection("TreeBroad")
    add_cylinder("BroadTrunk", (0.0, 0.0, 1.45), 0.26, 2.90, 8, mat_bark, col_broad, radius2=0.17)
    add_icosphere("BroadCanopyMain", (0.0, 0.0, 3.65), (2.7, 2.6, 2.1), 1, mat_leaf_b, col_broad, jitter=0.14, seed=11)
    add_icosphere("BroadCanopySideA", (0.85, 0.55, 3.20), (1.7, 1.7, 1.4), 1, mat_leaf_a, col_broad, jitter=0.15, seed=22)
    add_icosphere("BroadCanopySideB", (-0.80, -0.50, 3.35), (1.6, 1.6, 1.4), 1, mat_leaf_a, col_broad, jitter=0.15, seed=33)

    col_bush = ensure_collection("Bush")
    add_icosphere("BushA", (0.0, 0.0, 0.36), (1.15, 1.05, 0.78), 1, mat_leaf_a, col_bush, jitter=0.18, seed=41)
    add_icosphere("BushB", (0.36, 0.22, 0.28), (0.82, 0.80, 0.60), 1, mat_leaf_b, col_bush, jitter=0.18, seed=42)
    add_icosphere("BushC", (-0.34, -0.18, 0.26), (0.76, 0.74, 0.56), 1, mat_leaf_a, col_bush, jitter=0.18, seed=43)

    col_rock = ensure_collection("Rock")
    add_icosphere("RockMesh", (0.0, 0.0, 0.32), (1.0, 1.0, 0.85), 1, mat_rock, col_rock, jitter=0.22, seed=55)

    # =========================================================================
    # 16. DOOR FRAME + OPEN DOUBLE DOORS (1.5m opening, 2.2m height)
    # =========================================================================
    col_door = ensure_collection("DoorFrame")
    # Steel jambs & lintel frame (0.36m deep to wrap 0.2m & 0.3m walls)
    add_box("DoorJambL", (-0.73, 0.0, 1.10), (0.08, 0.36, 2.20), mat_steel, col_door)
    add_box("DoorJambR", (0.73, 0.0, 1.10), (0.08, 0.36, 2.20), mat_steel, col_door)
    add_box("DoorHeader", (0.0, 0.0, 2.18), (1.56, 0.38, 0.09), mat_steel, col_door)
    add_box("DoorThreshold", (0.0, 0.0, 0.015), (1.50, 0.34, 0.03), mat_concrete_dark, col_door)
    # Small warm bulk-head light above door on both sides
    for sy in (-0.21, 0.21):
        add_box(f"DoorLight_{sy}", (0.0, sy, 2.28), (0.24, 0.06, 0.10), mat_headlight, col_door)
    # Double military metal doors swung wide open (115 deg) into -Y/+Y cleanly
    door_ang = math.radians(115.0)
    for sx in (-1.0, 1.0):
        hx = sx * 0.69
        ldir = Vector((-sx * math.cos(door_ang), -math.sin(door_ang), 0.0))
        dpos = Vector((hx, 0.0, 1.08)) + ldir * 0.34
        rz = sx * (door_ang - math.pi)
        add_box(f"DoorLeaf_{sx}", dpos, (0.68, 0.06, 2.10), mat_olive, col_door, rot_euler=(0.0, 0.0, rz), bevel=0.01)
        hpos = Vector((hx, 0.0, 1.02)) + ldir * 0.56
        add_box(f"DoorHandle_{sx}", hpos, (0.12, 0.11, 0.05), mat_steel, col_door, rot_euler=(0.0, 0.0, rz))

    # =========================================================================
    # 17. JERSEY BARRIER (2.6 x 0.65 x 0.90m, tapered concrete profile)
    # =========================================================================
    col_barrier = ensure_collection("JerseyBarrier")
    bm_jb = bmesh.new()
    # Cross-section in Y-Z extruded along X (-1.3..+1.3)
    prof = [(-0.32, 0.0), (0.32, 0.0), (0.32, 0.16), (0.18, 0.34), (0.11, 0.90), (-0.11, 0.90), (-0.18, 0.34), (-0.32, 0.16)]
    v_left = [bm_jb.verts.new((-1.30, py, pz)) for py, pz in prof]
    v_right = [bm_jb.verts.new((1.30, py, pz)) for py, pz in prof]
    bm_jb.faces.new(list(reversed(v_left)))
    bm_jb.faces.new(v_right)
    n_p = len(prof)
    for i in range(n_p):
        j = (i + 1) % n_p
        bm_jb.faces.new((v_left[i], v_left[j], v_right[j], v_right[i]))
    bmesh.ops.recalc_face_normals(bm_jb, faces=bm_jb.faces)
    jb_mesh = bpy.data.meshes.new("JerseyBarrier_Mesh")
    bm_jb.to_mesh(jb_mesh)
    bm_jb.free()
    jb_obj = bpy.data.objects.new("JerseyBarrierBody", jb_mesh)
    jb_obj.data.materials.append(mat_concrete)
    link_obj(jb_obj, col_barrier)
    add_box("BarrierStripeL", (-1.02, 0.0, 0.72), (0.40, 0.25, 0.16), mat_hazard_yellow, col_barrier)
    add_box("BarrierStripeR", (1.02, 0.0, 0.72), (0.40, 0.25, 0.16), mat_hazard_yellow, col_barrier)

    # =========================================================================
    # 18. CONCERTINA BARBED WIRE SEGMENT (4.0m long along X, Origin at Z = 0)
    # =========================================================================
    col_wire = ensure_collection("ConcertinaWire")
    for i in range(14):
        wx = -1.85 + i * (3.70 / 13.0)
        # Octagonal wire coil ring tilted slightly
        for seg in range(8):
            a0 = seg * (math.tau / 8.0)
            r = 0.22
            py = math.cos(a0) * r
            pz = 0.22 + math.sin(a0) * r
            add_box(f"WireCoil_{i}_{seg}", (wx, py, pz), (0.03, 0.025, 0.18), mat_wire, col_wire, rot_euler=(a0, 0.25, 0.0))

    # =========================================================================
    # 19. HELIPAD PAD (8.0 x 8.0m flat concrete pad with white H & yellow border)
    # =========================================================================
    col_helipad = ensure_collection("Helipad")
    add_box("HelipadSlab", (0.0, 0.0, 0.015), (8.0, 8.0, 0.03), mat_concrete_dark, col_helipad)
    # Yellow perimeter markings
    for s in (-3.75, 3.75):
        add_box(f"HelipadBorderX_{s}", (0.0, s, 0.033), (7.70, 0.18, 0.01), mat_hazard_yellow, col_helipad)
        add_box(f"HelipadBorderY_{s}", (s, 0.0, 0.033), (0.18, 7.70, 0.01), mat_hazard_yellow, col_helipad)
    # White 'H'
    add_box("HelipadH_L", (-1.15, 0.0, 0.035), (0.45, 3.60, 0.01), mat_hazard_white, col_helipad)
    add_box("HelipadH_R", (1.15, 0.0, 0.035), (0.45, 3.60, 0.01), mat_hazard_white, col_helipad)
    add_box("HelipadH_Mid", (0.0, 0.0, 0.035), (2.30, 0.45, 0.01), mat_hazard_white, col_helipad)

    # =========================================================================
    # 20. MILITARY HELICOPTER (Blackhawk-style, ~2.3 x 7.8 x 2.6m)
    # =========================================================================
    col_heli = ensure_collection("Helicopter")
    add_box("HeliFuselage", (0.0, -0.35, 1.15), (1.75, 4.20, 1.25), mat_steel, col_heli, bevel=0.14)
    add_box("HeliNose", (0.0, -2.75, 0.98), (1.42, 1.10, 0.88), mat_steel, col_heli, bevel=0.12)
    add_box("HeliCockpitGlass", (0.0, -2.35, 1.32), (1.36, 0.85, 0.54), mat_glass, col_heli, rot_euler=(math.radians(-22.0), 0.0, 0.0))
    add_box("HeliEnginePod", (0.0, -0.10, 1.92), (1.10, 2.20, 0.52), mat_concrete_dark, col_heli, bevel=0.06)
    add_box("HeliTailBoom", (0.0, 2.75, 1.25), (0.44, 2.90, 0.46), mat_steel, col_heli, bevel=0.04)
    add_box("HeliTailFin", (0.0, 4.05, 1.78), (0.14, 0.65, 1.15), mat_olive, col_heli, rot_euler=(math.radians(-18.0), 0.0, 0.0))
    add_box("HeliTailStab", (0.0, 3.95, 1.32), (1.85, 0.42, 0.08), mat_steel, col_heli)
    # Landing gear skids/wheels
    for sx in (-1.02, 1.02):
        add_box(f"HeliSkid_{sx}", (sx, -0.45, 0.14), (0.12, 3.20, 0.12), mat_steel, col_heli)
        add_box(f"HeliStrutA_{sx}", (sx * 0.88, -1.25, 0.45), (0.08, 0.10, 0.65), mat_steel, col_heli, rot_euler=(0.0, -sx * 0.35, 0.0))
        add_box(f"HeliStrutB_{sx}", (sx * 0.88, 0.45, 0.45), (0.08, 0.10, 0.65), mat_steel, col_heli, rot_euler=(0.0, -sx * 0.35, 0.0))
    # Main 4-blade rotor
    add_cylinder("HeliRotorMast", (0.0, -0.25, 2.28), 0.14, 0.34, 8, mat_steel, col_heli)
    for ba in (20.0, 110.0, 200.0, 290.0):
        rad = math.radians(ba)
        bx = math.cos(rad) * 1.85
        by = -0.25 + math.sin(rad) * 1.85
        add_box(f"HeliBlade_{ba}", (bx, by, 2.42), (3.50, 0.24, 0.04), mat_char, col_heli, rot_euler=(0.0, 0.0, rad))

    # =========================================================================
    # 21. HUMVEE ARMORED VEHICLE (2.3 x 4.8 x 1.95m, slant-back HMMWV profile)
    # =========================================================================
    col_humvee = ensure_collection("Humvee")
    # High-clearance underbody & heavy bumpers
    add_box("HumveeUnderbody", (0.0, 0.0, 0.56), (1.72, 4.40, 0.32), mat_steel, col_humvee)
    add_box("HumveeFrontBumper", (0.0, -2.35, 0.62), (2.22, 0.24, 0.24), mat_steel, col_humvee, bevel=0.02)
    add_box("HumveeBrushGuard", (0.0, -2.44, 0.92), (1.65, 0.08, 0.42), mat_steel, col_humvee)
    add_box("HumveeRearBumper", (0.0, 2.34, 0.62), (2.18, 0.20, 0.22), mat_steel, col_humvee, bevel=0.02)
    # Wide lower hull & wheel arches (fenders)
    add_box("HumveeLowerBody", (0.0, 0.12, 0.86), (2.16, 4.35, 0.42), mat_sand_a, col_humvee, bevel=0.03)
    # Sloped hood & 7-slot grille
    add_box("HumveeHood", (0.0, -1.55, 1.06), (1.98, 1.38, 0.32), mat_sand_b, col_humvee, rot_euler=(math.radians(5.0), 0.0, 0.0), bevel=0.04)
    add_box("HumveeGrille", (0.0, -2.26, 0.98), (1.36, 0.06, 0.36), mat_steel, col_humvee)
    for sx in (-0.82, 0.82):
        add_cylinder(f"HumveeHeadlight_{sx}", (sx, -2.26, 0.98), 0.09, 0.06, 10, mat_headlight, col_humvee, rot_euler=(math.pi * 0.5, 0.0, 0.0))
    # Armored cabin + split angled windshield
    add_box("HumveeCab", (0.0, 0.15, 1.32), (2.00, 2.05, 0.64), mat_sand_a, col_humvee, bevel=0.03)
    add_box("HumveeCabRoof", (0.0, 0.15, 1.66), (1.92, 1.98, 0.08), mat_sand_b, col_humvee, bevel=0.02)
    # Split windshield (left & right panes)
    for sx in (-0.44, 0.44):
        add_box(f"HumveeWindshield_{sx}", (sx, -0.92, 1.36), (0.76, 0.06, 0.42), mat_glass, col_humvee, rot_euler=(math.radians(-22.0), 0.0, 0.0))
    add_box("HumveeWindshieldPost", (0.0, -0.92, 1.36), (0.10, 0.08, 0.46), mat_sand_a, col_humvee, rot_euler=(math.radians(-22.0), 0.0, 0.0))
    # Iconic HMMWV Slant-Back rear armor hatch
    add_box("HumveeSlantBack", (0.0, 1.62, 1.28), (1.90, 1.32, 0.52), mat_sand_b, col_humvee, rot_euler=(math.radians(-30.0), 0.0, 0.0), bevel=0.03)
    # Armored side windows (4 doors) & side mirrors
    for sx in (-1.01, 1.01):
        for wy in (-0.28, 0.52):
            add_box(f"HumveeSideWin_{sx}_{wy}", (sx, wy, 1.38), (0.05, 0.62, 0.32), mat_glass, col_humvee)
        add_box(f"HumveeMirror_{sx}", (sx * 1.12, -0.82, 1.32), (0.14, 0.10, 0.22), mat_steel, col_humvee)
    # Roof gunner turret with armor shield + M2 heavy machine gun
    add_cylinder("HumveeTurretRing", (0.0, 0.15, 1.74), 0.46, 0.14, 12, mat_steel, col_humvee)
    add_box("HumveeGunShieldF", (0.0, -0.26, 1.96), (0.56, 0.06, 0.36), mat_sand_b, col_humvee)
    add_box("HumveeGunShieldL", (-0.30, -0.05, 1.96), (0.06, 0.44, 0.34), mat_sand_b, col_humvee)
    add_box("HumveeGunShieldR", (0.30, -0.05, 1.96), (0.06, 0.44, 0.34), mat_sand_b, col_humvee)
    add_box("HumveeGunBody", (0.0, -0.18, 1.96), (0.14, 0.55, 0.16), mat_char, col_humvee)
    add_cylinder("HumveeGunBarrel", (0.0, -0.78, 1.98), 0.03, 0.85, 8, mat_char, col_humvee, rot_euler=(math.pi * 0.5, 0.0, 0.0))
    # Rear whip antenna
    add_cylinder("HumveeAntenna", (-0.82, 2.05, 1.95), 0.018, 1.40, 6, mat_steel, col_humvee)
    # 4 rugged off-road wheels with deep rims
    for wy in (-1.58, 1.58):
        for sx in (-1.00, 1.00):
            add_cylinder(f"HumveeWheel_{wy}_{sx}", (sx, wy, 0.46), 0.46, 0.36, 14, mat_rubber, col_humvee, rot_euler=(0.0, math.pi * 0.5, 0.0))
            add_cylinder(f"HumveeHub_{wy}_{sx}", (sx * 1.04, wy, 0.46), 0.24, 0.34, 10, mat_sand_b, col_humvee, rot_euler=(0.0, math.pi * 0.5, 0.0))

    # =========================================================================
    # 22. HESCO FUEL DEPOT (5.2 x 4.4 x 1.5m, U-shaped Hesco wall + Fuel Tank)
    # =========================================================================
    col_hesco = ensure_collection("HescoFuel")
    # U-shaped Hesco bastions (back + left + right, open front -Y)
    for hx in (-1.95, -0.65, 0.65, 1.95):
        add_box(f"HescoBack_{hx}", (hx, 1.65, 0.72), (1.24, 1.05, 1.44), mat_sand_a, col_hesco, bevel=0.04)
        add_box(f"HescoBackRim_{hx}", (hx, 1.65, 1.44), (1.26, 1.07, 0.06), mat_wire, col_hesco)
    for sy in (-0.95, 0.35):
        for sx in (-2.05, 2.05):
            add_box(f"HescoSide_{sx}_{sy}", (sx, sy, 0.72), (1.05, 1.24, 1.44), mat_sand_b, col_hesco, bevel=0.04)
            add_box(f"HescoSideRim_{sx}_{sy}", (sx, sy, 1.44), (1.07, 1.26, 0.06), mat_wire, col_hesco)
    # Large horizontal fuel tank inside
    add_cylinder("FuelTankBody", (-0.35, 0.15, 0.82), 0.68, 2.30, 14, mat_olive, col_hesco, rot_euler=(0.0, math.pi * 0.5, 0.0))
    add_box("FuelTankSaddleL", (-1.10, 0.15, 0.25), (0.22, 1.10, 0.50), mat_concrete_dark, col_hesco)
    add_box("FuelTankSaddleR", (0.40, 0.15, 0.25), (0.22, 1.10, 0.50), mat_concrete_dark, col_hesco)
    add_cylinder("FuelBarrel1", (1.15, 0.55, 0.45), 0.29, 0.90, 12, mat_hazard_red, col_hesco)
    add_cylinder("FuelBarrel2", (1.15, -0.35, 0.45), 0.29, 0.90, 12, mat_steel, col_hesco)

    # =========================================================================
    # 23. WATCHTOWER STAIRS (1.2m wide, 28 deg from x=-8.08,z=0 to x=-1.5,z=3.5)
    # =========================================================================
    col_stairs = ensure_collection("WatchtowerStairs")
    st_ang = math.radians(28.0)
    st_run = th / math.tan(st_ang)
    st_hyp = math.hypot(st_run, th)
    x_bot = -1.50 - st_run
    x_mid = -1.50 - st_run * 0.5
    z_mid = th * 0.5
    # Two steel side stringers
    for sy in (-0.56, 0.56):
        add_box(f"StairStringer_{sy}", (x_mid, sy, z_mid - 0.08), (st_hyp, 0.08, 0.18), mat_steel, col_stairs, rot_euler=(0.0, -st_ang, 0.0))
        # Handrail & stanchion posts
        add_box(f"StairRail_{sy}", (x_mid, sy, z_mid + 0.85), (st_hyp, 0.06, 0.06), mat_steel, col_stairs, rot_euler=(0.0, -st_ang, 0.0))
        for p in range(5):
            t_frac = p / 4.0
            px_p = x_bot + st_run * t_frac
            pz_p = th * t_frac + 0.42
            add_box(f"StairPost_{sy}_{p}", (px_p, sy, pz_p), (0.06, 0.06, 0.90), mat_steel, col_stairs)
    # Horizontal timber/steel stair treads (14 steps)
    num_steps = 14
    for s in range(1, num_steps + 1):
        frac = s / float(num_steps)
        sx_step = x_bot + st_run * frac - 0.14
        sz_step = th * frac - 0.03
        add_box(f"StairTread_{s}", (sx_step, 0.0, sz_step), (0.32, 1.06, 0.06), mat_wood_plank, col_stairs, bevel=0.008)

    # Save master .blend and export individual .glb modules
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
    export_collection_glb(col_gate_arch, "camp_gate_arch.glb")
    export_collection_glb(col_hut, "camp_gate_hut.glb")
    export_collection_glb(col_hut_roof, "camp_gate_hut_roof.glb")
    export_collection_glb(col_fence_pillar, "camp_fence_pillar.glb")
    export_collection_glb(col_chain_post, "camp_fence_chain_post.glb")
    export_collection_glb(col_tower_legs, "camp_watchtower_legs.glb")
    export_collection_glb(col_tower_top, "camp_watchtower_top.glb")
    export_collection_glb(col_tower_roof, "camp_watchtower_roof.glb")
    export_collection_glb(col_truck, "camp_military_truck.glb")
    export_collection_glb(col_wreck, "camp_wreck_car.glb")
    export_collection_glb(col_sandbag, "camp_sandbag_wall.glb")
    export_collection_glb(col_barrel, "camp_barrel.glb")
    export_collection_glb(col_crate, "camp_ammo_crate.glb")
    export_collection_glb(col_barrack_roof, "camp_barrack_roof.glb")
    export_collection_glb(col_hq_roof, "camp_hq_roof.glb")
    export_collection_glb(col_window, "camp_wall_window.glb")
    export_collection_glb(col_bed, "camp_barrack_bed.glb")
    export_collection_glb(col_desk, "camp_hq_desk.glb")
    export_collection_glb(col_pine, "camp_tree_pine.glb")
    export_collection_glb(col_broad, "camp_tree_broad.glb")
    export_collection_glb(col_bush, "camp_bush.glb")
    export_collection_glb(col_rock, "camp_rock.glb")
    export_collection_glb(col_door, "camp_door_frame.glb")
    export_collection_glb(col_barrier, "camp_jersey_barrier.glb")
    export_collection_glb(col_wire, "camp_concertina_wire.glb")
    export_collection_glb(col_helipad, "camp_helipad.glb")
    export_collection_glb(col_heli, "camp_helicopter.glb")
    export_collection_glb(col_humvee, "camp_humvee.glb")
    export_collection_glb(col_hesco, "camp_hesco_fuel.glb")
    export_collection_glb(col_stairs, "camp_tower_stairs.glb")
    print("BUILT_CAMP_KIT_ALL_OK")


if __name__ == "__main__":
    build()
