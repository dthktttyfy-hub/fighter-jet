"""What the plane builders share: materials, flat panels, lofts and the export.

A plane is drawn in metres with P(x, s, z): x to the right wing, s aft from the nose,
z up. A builder adds panels with face() and loft(), then calls export(). The result is
one mesh with the same three surfaces and "Paint" vertex colours as the Nighthawk, so
the game can show it on the same node with the same materials (docs/art/PLANES.md).
Everything is mirrored to the left side unless mirror=False.
"""

from pathlib import Path

from mathutils import Vector
from mathutils.geometry import tessellate_polygon
import bpy

ROOT = Path(__file__).resolve().parents[2]
# Surface names; the .glb.import files map them to the Godot materials.
SURFACES = {"paint": "01 | Graphite ceramic", "glass": "02 | Metallized glazing", "glow": "03 | Exhaust glow"}
MAX_TRIANGLES = 3000

_triangles = []


def P(x, s, z):
    return Vector((x, s, z))


def mx(p):
    return Vector((-p.x, p.y, p.z))


def tint(color, value):
    return tuple(c * value for c in color)


def face(points, color, hint=(0, 0, 1), surface="paint", mirror=True):
    """Adds a flat panel. Its triangles face along `hint`; the mirrored copy faces the other side."""
    vs = [Vector(p) for p in points]
    hint = Vector(hint)
    tris = [(0, 1, 2)] if len(vs) == 3 else tessellate_polygon([vs])
    for side in [1, -1] if mirror else [1]:
        flip = Vector((side, 1, 1))
        for tri in tris:
            t = [vs[i] * flip for i in tri]
            normal = (t[1] - t[0]).cross(t[2] - t[0])
            if normal.length < 1e-9:
                continue  # a loft that closes in a point has such panels
            if normal.dot(hint * flip) < 0:
                t.reverse()
            _triangles.append((t, color, surface))


def loft(sections, shades, base):
    """Skins a half body. `sections` is a list of (s, [(x, z), ...]), each outline from the
    top centre line around the side to the bottom centre line; `shades` has one tint per strip."""
    for (s0, a), (s1, b) in zip(sections, sections[1:]):
        for i, shade in enumerate(shades):
            quad = [P(a[i][0], s0, a[i][1]), P(a[i + 1][0], s0, a[i + 1][1]),
                    P(b[i + 1][0], s1, b[i + 1][1]), P(b[i][0], s1, b[i][1])]
            mid = sum(quad, Vector()) / 4
            centre_z = (a[0][1] + a[-1][1] + b[0][1] + b[-1][1]) / 4
            # Away from the middle of the body; mostly up or down on the flat strips.
            hint = Vector((mid.x * 0.5, 0, mid.z - centre_z))
            face([quad[0], quad[1], quad[2]], tint(base, shade), hint)
            face([quad[0], quad[2], quad[3]], tint(base, shade), hint)


def slab(outline, thickness, top, bottom, edge):
    """A thin flat plate (wing, tail): its outline on the top side, the underside and the walls."""
    down = Vector((0, 0, -thickness))
    face(outline, top)
    face([p + down for p in outline], bottom, hint=(0, 0, -1))
    middle = sum(outline, Vector()) / len(outline)
    for a, b in zip(outline, outline[1:] + outline[:1]):
        if a.x == 0 and b.x == 0:
            continue  # the middle of the plane, where the two halves meet
        away = (a + b) / 2 - middle
        face([a, b, b + down, a + down], edge, hint=(away.x, away.y, 0))


def lift(points, amount):
    return [p + Vector((0, 0, amount)) for p in points]


def _material(name, roughness, metallic):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    shader = material.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    paint = material.node_tree.nodes.new("ShaderNodeVertexColor")
    paint.layer_name = "Paint"
    material.node_tree.links.new(paint.outputs["Color"], shader.inputs["Base Color"])
    return material


def export(name, title, scale, stretch=1.0):
    """Writes assets/models/<name>.glb: centred, `scale` game units a metre, the length times `stretch`."""
    reach = [p.y for tri, _, _ in _triangles for p in tri]
    middle = (min(reach) + max(reach)) / 2
    if len(_triangles) > MAX_TRIANGLES:
        raise ValueError(f"{title} has {len(_triangles)} triangles (limit {MAX_TRIANGLES})")
    coords, lookup, polygons = [], {}, []
    for tri, _, _ in _triangles:
        indices = []
        for p in tri:
            key = (round(p.x * scale, 6), round((p.y - middle) * scale * stretch, 6), round(p.z * scale, 6))
            if key not in lookup:
                lookup[key] = len(coords)
                coords.append(key)
            indices.append(lookup[key])
        polygons.append(indices)
    mesh = bpy.data.meshes.new(title)
    mesh.from_pydata(coords, [], polygons)
    mesh.update()
    mesh.shade_flat()
    order = list(SURFACES)
    for surface, (roughness, metallic) in zip(order, [(0.62, 0.15), (0.12, 0.85), (0.9, 0.0)]):
        mesh.materials.append(_material(SURFACES[surface], roughness, metallic))
    colors = mesh.color_attributes.new(name="Paint", type="FLOAT_COLOR", domain="CORNER")
    for polygon, (_, rgb, surface) in zip(mesh.polygons, _triangles):
        polygon.material_index = order.index(surface)
        for index in polygon.loop_indices:
            colors.data[index].color = (*rgb, 1)
    plane = bpy.data.objects.new(title, mesh)
    bpy.context.collection.objects.link(plane)
    bpy.ops.object.select_all(action="DESELECT")
    plane.select_set(True)
    bpy.context.view_layer.objects.active = plane
    bpy.ops.export_scene.gltf(
        filepath=str(ROOT / f"assets/models/{name}.glb"), export_format="GLB", use_selection=True,
        export_yup=True, export_texcoords=False, export_tangents=False, export_animations=False)
    size = [max(c[i] for c in coords) - min(c[i] for c in coords) for i in range(3)]
    print(f"PLANE {title}: {len(_triangles)} triangles, {size[0]:.2f} wide, {size[1]:.2f} long, "
          f"{size[2]:.2f} high; s = {middle:.2f} m is the centre")
