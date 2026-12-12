"""Export artist edits from the open Blender master. The saved master stays editable."""

from pathlib import Path
import bpy


root = Path(__file__).resolve().parents[2]
parts = sorted(
    (obj for obj in bpy.context.scene.objects if obj.type == "MESH"), key=lambda obj: obj.name
)
if not parts:
    raise ValueError("Open the Nighthawk Blender master before exporting")

# Join a temporary copy of each mesh so the six named authoring groups survive.
bpy.ops.object.select_all(action="DESELECT")
copies = []
for part in parts:
    copy = part.copy()
    copy.data = part.data.copy()
    bpy.context.collection.objects.link(copy)
    copy.select_set(True)
    copies.append(copy)
bpy.context.view_layer.objects.active = copies[0]
bpy.ops.object.join()
runtime = bpy.context.object
runtime.name = "FighterJet"
runtime.data.name = "Nighthawk"
bpy.ops.export_scene.gltf(
    filepath=str(root / "assets/models/fighter_jet.glb"),
    export_format="GLB",
    use_selection=True,
    export_yup=True,
    export_texcoords=False,
    export_tangents=False,
    export_animations=False,
)
bpy.data.objects.remove(runtime, do_unlink=True)
