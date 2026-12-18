"""SR-71 Blackbird for the game, from the shared high-detail model (sr71_source.glb).

    blender -b --factory-startup --python-exit-code 1 -P art/planes/sr71.py

The source is turned nose-first the kit's way, thinned to the plane triangle limit,
its seven materials become vertex colours on the game's three surfaces, and two
exhaust glows are added behind the engines.
"""

import sys
from pathlib import Path

import bpy
from mathutils import Matrix

sys.path.insert(0, str(Path(__file__).resolve().parent))
from plane_kit import MAX_TRIANGLES, P, export, face  # noqa: E402

# Lifted from the source's near-black, so the jet reads against the sky.
COLOURS = {
    "Iron black": (0.07, 0.085, 0.115),
    "Titanium": (0.21, 0.235, 0.27),
    "Quartz": (0.06, 0.25, 0.38),
    "Carbon": (0.025, 0.03, 0.045),
    "Graphite": (0.12, 0.14, 0.18),
    "Rescue red": (0.68, 0.03, 0.012),
    "Stencil": (0.52, 0.53, 0.50),
}
AMBER = (1.0, 0.36, 0.05)
GLOW_TRIANGLES = 4

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(Path(__file__).with_name("sr71_source.glb")))
plane = next(o for o in bpy.data.objects if o.type == "MESH")
bpy.context.view_layer.objects.active = plane
# The import leaves the nose towards +Y; the kit wants it towards -Y.
plane.data.transform(Matrix.Rotation(3.14159265, 4, "Z"))


def triangles():
    plane.data.calc_loop_triangles()
    return len(plane.data.loop_triangles)


ratio = (MAX_TRIANGLES - GLOW_TRIANGLES) / triangles()
thin = plane.modifiers.new("thin", "DECIMATE")
thin.ratio = ratio * 0.995
bpy.ops.object.modifier_apply(modifier=thin.name)
plane.data.calc_loop_triangles()

vertices = [v.co.copy() for v in plane.data.vertices]
for tri in plane.data.loop_triangles:
    name = plane.data.materials[tri.material_index].name
    points = [vertices[i] for i in tri.vertices]
    normal = tri.normal
    face(points, COLOURS[name], hint=tuple(normal), surface="glass" if name == "Quartz" else "paint",
         mirror=False)

# The engines: the rearmost points well out from the fuselage.
nacelle = [v for v in vertices if 2.5 < v.x < 6.5]
rear = max(v.y for v in nacelle)
ends = [v for v in nacelle if v.y > rear - 0.6]
x = (min(v.x for v in ends) + max(v.x for v in ends)) / 2
z = (min(v.z for v in ends) + max(v.z for v in ends)) / 2 + 0.7
face([P(x - 0.8, rear - 0.5, z), P(x + 0.8, rear - 0.5, z), P(x + 0.45, rear + 0.6, z), P(x - 0.45, rear + 0.6, z)],
     AMBER, surface="glow")
length = max(v.y for v in vertices) - min(v.y for v in vertices)
middle = (max(v.y for v in vertices) + min(v.y for v in vertices)) / 2
SCALE = 1.32 / (2 * max(v.x for v in vertices))
print(f"SR71 glow at x {x * SCALE:.3f} z {-(rear - middle) * SCALE:.3f}, length {length * SCALE:.3f}")
export("sr71", "Blackbird", scale=SCALE)
