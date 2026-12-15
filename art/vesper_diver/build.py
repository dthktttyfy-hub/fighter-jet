"""Builds the Vesper Diver: Blender source, game model (.glb) and preview renders.

Run:  blender --background --factory-startup --python build.py -- <output-folder>

Same conventions as the Vesper Scout: the nose points to Blender -Y, the top to +Z,
the origin is the ship's centre, four plain materials and no textures.
"""
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector

OUT = Path(sys.argv[sys.argv.index("--") + 1]).resolve()
GAME = OUT / "game" / "vesper_diver"
GAME.mkdir(parents=True, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.world = bpy.data.worlds.new("Midnight studio")
parts = []


def material(name, rgb, metal, rough, emission=0.0):
    made = bpy.data.materials.new(name)
    made.diffuse_color = (*rgb, 1)
    made.use_nodes = True
    shader = made.node_tree.nodes.get("Principled BSDF")
    for prop, value in [("Base Color", (*rgb, 1)), ("Metallic", metal), ("Roughness", rough),
                        ("Emission Color", (*rgb, 1)), ("Emission Strength", emission)]:
        shader.inputs[prop].default_value = value
    return made


armor = material("Crimson ceramic", (.50, .018, .022), .50, .32)
joint = material("Midnight titanium", (.036, .029, .062), .65, .35)
trim = material("Brushed pale brass", (.62, .32, .105), .72, .32)
light = material("Ember", (1.0, .30, .03), .15, .24, 1.0)


def mesh(name, verts, faces, mat):
    data = bpy.data.meshes.new(name)
    data.from_pydata(verts, [], faces)
    data.materials.append(mat)
    bm = bmesh.new()
    bm.from_mesh(data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(data)
    bm.free()
    obj = bpy.data.objects.new(name, data)
    scene.collection.objects.link(obj)
    parts.append(obj)
    return obj


# One closed ring of points per row; rows are (x, y, z, half-width, half-height).
SECTION = [(0, 1), (.63, .78), (.95, .35), (1, 0), (.83, -.48), (0, -.8),
           (-.83, -.48), (-1, 0), (-.95, .35), (-.63, .78)]


def plate(name, rows, mat, side=1):
    verts, faces = [], []
    n = len(SECTION)
    for i, (x, y, z, w, h) in enumerate(rows):
        before, after = rows[max(0, i - 1)], rows[min(len(rows) - 1, i + 1)]
        tx, ty = after[0] - before[0], after[1] - before[1]
        length = math.hypot(tx, ty)
        for u, v in SECTION:
            verts.append((side * (x + u * w * ty / length), y - u * w * tx / length, z + v * h))
        if i:
            for j in range(n):
                a, b = (i - 1) * n + j, (i - 1) * n + (j + 1) % n
                faces.append((a, b, b + n, a + n))
    faces += [tuple(range(n)), tuple(range((len(rows) - 1) * n, len(rows) * n))]
    return mesh(name, verts, faces, mat)


def oval(name, x, y, z, rx, ry, rings, mat, side=1, n=20):
    verts, faces = [], []
    for i, (radius, height) in enumerate(rings):
        for j in range(n):
            t = math.tau * j / n
            verts.append((side * (x + rx * radius * math.cos(t)), y + ry * radius * math.sin(t), z + height))
            if i:
                a, b = (i - 1) * n + j, (i - 1) * n + (j + 1) % n
                faces.append((a, b, b + n, a + n))
    faces += [tuple(range(n)), tuple(range((len(rings) - 1) * n, len(rings) * n))]
    return mesh(name, verts, faces, mat)


# A long lance of a body: needle nose, narrow waist, wide engine block at the back.
plate("Keel", [(0, -.64, 0, .008, .010), (0, -.46, 0, .050, .045), (0, -.22, 0, .105, .080),
               (0, .05, 0, .118, .092), (0, .30, 0, .125, .085), (0, .46, 0, .085, .055)], joint)
plate("Lance shield", [(0, -.60, .014, .006, .010), (0, -.44, .034, .040, .042), (0, -.28, .048, .078, .070),
                       (0, -.13, .054, .094, .086), (0, -.05, .056, .070, .078)], armor)
for j, (y, w, h) in enumerate([(.06, .098, .086), (.19, .104, .078), (.32, .092, .062)]):
    plate(f"Dorsal scute {j + 1}", [(0, y - .07, .056, w * .55, h * .72), (0, y - .02, .058, w, h),
                                    (0, y + .045, .054, w * .92, h * .84), (0, y + .09, .050, w * .40, h * .5)], armor)
    plate(f"Dorsal inlay {j + 1}", [(0, y - .018, .058 + h, .003, .002), (0, y + .006, .059 + h * .95, .010, .003),
                                    (0, y + .045, .054 + h * .84, .004, .003)], trim)

for side, label in [(1, "Starboard"), (-1, "Port")]:
    def p(name, rows, mat):
        return plate(f"{label} {name}", rows, mat, side)

    # Blades folded back along the body, like a diving falcon.
    p("blade spar", [(.06, -.06, -.006, .040, .030), (.16, .06, 0, .075, .038), (.27, .23, 0, .080, .036),
                     (.345, .40, 0, .052, .026), (.385, .56, 0, .005, .006)], joint)
    p("blade", [(.085, -.085, .016, .022, .026), (.18, .035, .026, .058, .046), (.285, .205, .026, .066, .046),
                (.357, .385, .020, .042, .032), (.398, .585, .012, .004, .006)], armor)
    p("blade light", [(.165, .115, .052, .004, .004), (.215, .195, .058, .014, .010),
                      (.268, .300, .052, .014, .010), (.312, .415, .038, .004, .004)], light)
    p("blade edge", [(.175, -.028, .060, .003, .003), (.268, .098, .068, .008, .004),
                     (.345, .245, .058, .007, .004), (.389, .420, .036, .003, .003)], trim)
    # Two short canards make the nose read as an arrow at phone size.
    p("canard", [(.055, -.335, .012, .022, .022), (.115, -.285, .016, .038, .026), (.178, -.205, .012, .024, .016),
                 (.225, -.110, .008, .003, .004)], armor)
    p("brow", [(.030, -.395, .060, .004, .006), (.060, -.30, .082, .014, .018), (.078, -.19, .096, .016, .020),
               (.070, -.095, .092, .005, .008)], joint)
    oval(f"{label} engine", .070, .455, .010, .050, .052, [(.80, -.040), (1, -.010), (1, .030), (.80, .045)], joint, side, 16)
    oval(f"{label} engine light", .070, .462, .052, .032, .034, [(1, -.006), (1, .004), (.70, .010)], light, side, 16)

# The eye sits further forward and is a slit, so it reads as a hunter next to the round-eyed Scout.
oval("Eye socket", 0, -.215, .122, .052, .096, [(.83, -.020), (1, -.008), (.98, 0), (.84, .010)], joint)
oval("Eye bezel", 0, -.215, .131, .043, .084, [(1, -.006), (1, 0), (.90, .007)], trim)
oval("Ember lens", 0, -.215, .139, .035, .072, [(1, -.004), (.97, 0), (.78, .010), (.43, .017), (.05, .019)], light)
oval("Eye slit", 0, -.215, .157, .007, .044, [(.70, -.004), (1, 0), (.72, .003)], joint, n=12)

bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(OUT / "vesper_diver.blend"), compress=True)

for obj in parts:
    obj.select_set(True)
bpy.context.view_layer.objects.active = parts[0]
bpy.ops.object.join()
ship = bpy.context.object
ship.name, ship.data.name = "VesperDiver", "VesperDiverHull"
bpy.ops.export_scene.gltf(filepath=str(GAME / "vesper_diver.glb"), export_format="GLB", use_selection=True,
                          export_texcoords=False, export_tangents=False, export_animations=False)
print("SIZE", tuple(round(v, 3) for v in ship.dimensions))


def aim(obj, point):
    obj.rotation_euler = (Vector(point) - obj.location).to_track_quat("-Z", "Y").to_euler()


def area(name, pos, power, color, size):
    data = bpy.data.lights.new(name, "AREA")
    data.energy, data.color, data.shape, data.size = power, color, "DISK", size
    obj = bpy.data.objects.new(name, data)
    scene.collection.objects.link(obj)
    obj.location = pos
    aim(obj, (0, 0, 0))


scene.world.use_nodes = True
background = scene.world.node_tree.nodes["Background"]
background.inputs[0].default_value = (.20, .24, .34, 1)
background.inputs[1].default_value = .40
area("Softbox", (-1.3, -1.4, 2.1), 100, (.92, .91, 1), 1.8)
area("Warm bounce", (1.6, -.8, 1.2), 65, (1, .76, .61), 1.15)
area("Rim", (.15, 1.5, 1.2), 100, (.54, .82, 1), 1.2)
bpy.ops.mesh.primitive_plane_add(size=200, location=(0, 0, -.17))
bpy.context.object.data.materials.append(material("Studio slate", (.021, .029, .053), .10, .59))
lens = bpy.data.cameras.new("Portrait")
lens.type = "ORTHO"
camera = bpy.data.objects.new("Portrait", lens)
scene.collection.objects.link(camera)
scene.camera = camera
scene.render.resolution_percentage = 100
scene.cycles.samples = 16
scene.cycles.use_denoising = True
scene.render.image_settings.file_format = "PNG"
for name, pos, scale, w, h in [("preview", (.76, -1.62, 1.72), 1.60, 980, 760),
                               ("preview_overhead", (0, .00001, 2), 1.45, 650, 650)]:
    camera.location = pos
    aim(camera, (0, 0, .02))
    lens.ortho_scale = scale
    scene.render.resolution_x, scene.render.resolution_y = w, h
    scene.render.filepath = str(OUT / f"{name}.png")
    bpy.ops.render.render(write_still=True)
