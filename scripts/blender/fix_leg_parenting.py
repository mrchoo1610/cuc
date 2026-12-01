"""Re-parents UpperLeg.L/R under Hips (the soldier's legs hang off Root, so crouching/bandage poses leave the legs behind).

  blender -b --python scripts/blender/fix_leg_parenting.py -- <in.glb> <out.glb>

Rest pose, skin weights and bone names are unchanged; only the hierarchy changes.
"""
import sys

import bpy

SRC, DST = sys.argv[sys.argv.index("--") + 1:][:2]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
for o in list(bpy.data.objects):
    if o.name == "Icosphere" or (o.type == "EMPTY" and o.name.endswith("_end")):
        bpy.data.objects.remove(o, do_unlink=True)
arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode="EDIT")
hips = arm.data.edit_bones["Hips"]
for side in ("L", "R"):
    eb = arm.data.edit_bones["UpperLeg." + side]
    print("LEGPARENT", side, "was", eb.parent.name if eb.parent else None)
    eb.parent = hips
    eb.use_connect = False
bpy.ops.object.mode_set(mode="OBJECT")
bpy.ops.object.select_all(action="DESELECT")
bpy.ops.export_scene.gltf(filepath=DST, export_format="GLB", export_animations=False, export_skins=True,
                          export_yup=True, use_selection=False)
print("WROTE", DST)
