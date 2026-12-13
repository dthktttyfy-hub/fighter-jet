"""Render review views of the Nighthawk master: top (nose up, as in the game), front,
side, head-on from above and two three-quarter views.

blender -b art/nighthawk/nighthawk.blend --python-exit-code 1 -P art/nighthawk/preview.py -- OUT_DIR [VIEW ...]
"""

from math import radians
from pathlib import Path
import sys

from mathutils import Vector
import bpy

args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else ["preview"]
out_dir = Path(args[0]).resolve()
out_dir.mkdir(parents=True, exist_ok=True)
scene = bpy.context.scene
# Cycles on the CPU renders headless on any machine; EEVEE needs a GPU context.
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 48
scene.cycles.use_denoising = True
scene.render.resolution_x = 1200
scene.render.resolution_y = 800
scene.render.film_transparent = False
scene.view_settings.view_transform = "AgX" if "AgX" in [
    t.identifier for t in scene.view_settings.bl_rna.properties["view_transform"].enum_items
] else "Filmic"

world = bpy.data.worlds.new("Sky")
world.use_nodes = True
world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.42, 0.55, 0.72, 1)
world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.9
scene.world = world

sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
sun.data.energy = 3.5
sun.rotation_euler = (radians(40), radians(-25), radians(30))
scene.collection.objects.link(sun)

cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
scene.collection.objects.link(cam)
scene.camera = cam

# The model sits around the origin with the nose along -Y and spans 1.6 units.
views = {
    "top": dict(loc=(0, 0, 6), ortho=2.7, size=(800, 1200)),
    "front_above": dict(loc=(-1.6, -3.2, 1.7), lens=50),
    # Close to the classic USAF photo taken from a tanker ahead of and above the jet.
    "head_on_above": dict(loc=(0.3, -2.6, 1.15), lens=35),
    "side": dict(loc=(4.2, 0, 0.25), ortho=2.7),
    "rear_above": dict(loc=(1.9, 3.0, 1.6), lens=50),
    "front": dict(loc=(0, -6, 0.35), ortho=1.9),
}
for name, view in views.items():
    if args[1:] and name not in args[1:]:
        continue
    w, h = view.get("size", (1200, 800))
    scene.render.resolution_x, scene.render.resolution_y = w, h
    cam.location = Vector(view["loc"])
    target = Vector((0, 0, 0.05))
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    if name == "top":
        # Nose up the picture, as the player sees it.
        cam.rotation_euler = (0, 0, radians(180))
    if "ortho" in view:
        cam.data.type = "ORTHO"
        cam.data.ortho_scale = view["ortho"]
    else:
        cam.data.type = "PERSP"
        cam.data.lens = view["lens"]
    cam.data.clip_start = 0.01
    scene.render.filepath = str(out_dir / f"{name}.png")
    bpy.ops.render.render(write_still=True)
