import bpy
import math
import os
import sys
import tempfile

# Apply small, multi-segment edge bevels and weighted normals to static hard-surface
# assets. Keep the original file intact if a model cannot be safely round-tripped.
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
if not args:
    raise SystemExit("Usage: blender --background --python refine_static_models.py -- <models_dir>")
models_dir = os.path.abspath(args[0])
targets = {
    "main-battle-tank.glb",
    "tracked-ifv.glb",
    "ruined-apartment-shell.glb",
    "military-guard-tower.glb",
    "timber-sandbag-bunker.glb",
}
processed = 0

for filename in sorted(targets):
    source = os.path.join(models_dir, filename)
    if not os.path.isfile(source):
        print("[MODEL-REFINE] Skip missing asset:", filename)
        continue

    bpy.ops.wm.read_factory_settings(use_empty=True)
    try:
        bpy.ops.import_scene.gltf(filepath=source)
        mesh_objects = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
        changed = 0

        for obj in mesh_objects:
            if len(obj.data.polygons) < 12:
                continue
            # Skip skinned objects or any mesh participating in an armature rig.
            if any(mod.type == "ARMATURE" for mod in obj.modifiers):
                continue
            dims = [float(v) for v in obj.dimensions if float(v) > 0.0001]
            if not dims:
                continue
            shortest = min(dims)
            if shortest < 0.003:
                continue
            bevel_width = min(0.018, max(0.0012, shortest * 0.018))
            bevel = obj.modifiers.new(name="MicroBevel_4Segment", type="BEVEL")
            bevel.width = bevel_width
            bevel.segments = 4
            bevel.limit_method = "ANGLE"
            bevel.angle_limit = math.radians(38.0)
            bevel.harden_normals = True
            bevel.clamp_overlap = True

            bpy.ops.object.select_all(action="DESELECT")
            obj.select_set(True)
            bpy.context.view_layer.objects.active = obj
            bpy.ops.object.modifier_apply(modifier=bevel.name)

            weighted = obj.modifiers.new(name="WeightedHardSurfaceNormals", type="WEIGHTED_NORMAL")
            weighted.keep_sharp = True
            weighted.weight = 50
            bpy.ops.object.modifier_apply(modifier=weighted.name)
            changed += 1

        if changed == 0:
            print("[MODEL-REFINE] No eligible mesh parts; keeping source:", filename)
            continue

        fd, temp_path = tempfile.mkstemp(suffix=".glb", dir=models_dir)
        os.close(fd)
        try:
            bpy.ops.object.select_all(action="SELECT")
            bpy.ops.export_scene.gltf(
                filepath=temp_path,
                export_format="GLB",
                export_apply=True,
                export_normals=True,
                export_tangents=True,
                export_materials="EXPORT",
                export_image_format="AUTO",
                export_keep_originals=True,
                export_animations=False,
            )
            if os.path.getsize(temp_path) < 50000:
                raise RuntimeError("refined GLB unexpectedly small")
            os.replace(temp_path, source)
        finally:
            if os.path.exists(temp_path):
                os.remove(temp_path)

        processed += 1
        print("[MODEL-REFINE] Refined", filename, "mesh parts:", changed)
    except Exception as exc:
        print("[MODEL-REFINE] ERROR; preserving original", filename, repr(exc))
        raise

if processed == 0:
    raise SystemExit("No static model assets were refined")
print("[MODEL-REFINE] Completed static model refinement:", processed)
