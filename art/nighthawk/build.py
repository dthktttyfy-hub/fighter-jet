"""Regenerate the editable Blender master and the runtime GLB using Blender 4.5."""

from pathlib import Path
import runpy
from mathutils import Vector
from mathutils.geometry import intersect_ray_tri, tessellate_polygon
import bpy


HERE = Path(__file__).resolve().parent
SCALE = 1.6 / 10.4
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version = 0


def finish(name, roughness, metallic):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    attr = mat.node_tree.nodes.new("ShaderNodeVertexColor")
    attr.layer_name = "Paint"
    mat.node_tree.links.new(attr.outputs["Color"], shader.inputs["Base Color"])
    return mat


paint = finish("01 | Graphite ceramic", 0.58, 0.19)
glass = finish("02 | Metallized glazing", 0.24, 0.52)
parts = {}
skin = []
base = (0.027, 0.033, 0.039)
edge = (0.055, 0.062, 0.067)
seam = (0.012, 0.017, 0.022)
stencil = (0.33, 0.35, 0.34)
amber = (0.65, 0.33, 0.082)


def tint(color, value):
    return tuple(c * value for c in color)


def face(part, points, color, *, mirror=True, material=paint, deck=False):
    vertices = [Vector(p) for p in points]
    if (vertices[1] - vertices[0]).cross(vertices[2] - vertices[0]).length < 1e-7:
        raise ValueError(f"Collapsed panel on {part}")
    # Triangulate at authoring time so Blender and Godot share the same facets.
    tris = [(0, 1, 2)] if len(vertices) == 3 else tessellate_polygon([vertices])
    for tri in tris:
        vs = [vertices[i] for i in tri]
        parts.setdefault(part, []).append((vs, color, material))
        if deck:
            skin.append(vs)
        if mirror:
            reflected = [Vector((-v.x, v.y, v.z)) for v in reversed(vs)]
            parts[part].append((reflected, color, material))
            if deck:
                skin.append(reflected)


def top(part, points, color):
    vs = [Vector(p) for p in points]
    if (vs[1] - vs[0]).cross(vs[2] - vs[0]).z < 0:
        vs.reverse()
    face(part, vs, color, deck=True)


def on_skin(x, y, lift=0.008):
    origin = Vector((x, y, 4))
    hits = [
        hit.z
        for tri in skin
        if (hit := intersect_ray_tri(*tri, (0, 0, -1), origin, True)) is not None
    ]
    if not hits:
        raise ValueError(f"Marking outside skin at {x}, {y}")
    return (x, y, max(hits) + lift)


def marking(points, color, lift=0.008):
    vs = [Vector(on_skin(x, y, lift)) for x, y in points]
    if (vs[1] - vs[0]).cross(vs[2] - vs[0]).z < 0:
        vs.reverse()
    face("05 | Stencils and access panels", vs, color)


def line(a, b, width, color=seam, lift=0.012):
    a, b = Vector(a), Vector(b)
    direction = (b - a).normalized()
    n = Vector((-direction.y, direction.x)) * width * 0.5
    # Small strips conform across the breaks in the wing skin.
    segments = max(1, round((b - a).length / 0.32))
    for i in range(segments):
        p, q = a.lerp(b, i / segments), a.lerp(b, (i + 1) / segments)
        marking([p + n, p - n, q - n, q + n], color, lift)


# Longitudinal stations of the broad, angular central shell.
# y, shoulder width, chine width, ridge height, shoulder height, edge height
stations = [
    (-6.45, 0.23, 0.45, 0.27, 0.18, 0.035),
    (-3.70, 0.63, 1.20, 0.75, 0.54, 0.080),
    (-1.60, 0.93, 1.66, 0.91, 0.73, 0.125),
    (1.65, 1.12, 1.90, 0.88, 0.64, 0.140),
    (4.45, 1.20, 1.74, 0.52, 0.45, 0.135),
    (5.55, 1.12, 1.57, 0.32, 0.31, 0.140),
]
rings = [
    [(0, y, h), (s, y, sh), (w, y, eh), (w * 0.82, y, -0.25), (0, y, -0.49)]
    for y, s, w, h, sh, eh in stations
]
nose = (0, -7.7, -0.025)
for j in range(4):
    face(
        "01 | Faceted airframe",
        [nose, rings[0][j + 1], rings[0][j]],
        tint(base, [1.12, 0.92, 0.59, 0.68][j]),
        deck=j < 2,
    )
for i, (front, back) in enumerate(zip(rings, rings[1:])):
    for j in range(4):
        a, b, c, d = front[j], front[j + 1], back[j + 1], back[j]
        value = [1.03, 0.87, 0.64, 0.70][j] * [1.03, 0.94, 1.04, 0.93, 1.05][i]
        face("01 | Faceted airframe", [a, b, d], tint(base, value), deck=j < 2)
        face("01 | Faceted airframe", [b, c, d], tint(base, value * 0.93), deck=j < 2)
for j in range(4):
    # Tapered aft beavertail between the canted fins.
    face(
        "01 | Faceted airframe",
        [rings[-1][j], rings[-1][j + 1], (0, 6.62, 0.015)],
        tint(base, [0.95, 0.79, 0.58, 0.63][j]),
        deck=j < 2,
    )

# Swept wing with a clipped tip, a distinct trailing control edge and a thin lip.
wing = [
    (1.00, -3.65, 0.13),
    (5.20, 3.72, -0.055),
    (5.04, 4.27, -0.07),
    (3.17, 4.82, -0.032),
    (3.04, 4.72, -0.025),
    (1.42, 5.20, 0.105),
    (0.96, 4.67, 0.23),
]
ridge = (2.00, 1.85, 0.265)
for i, (a, b) in enumerate(zip(wing, wing[1:] + wing[:1])):
    top("02 | Swept wings", [a, b, ridge], tint(base, [1.21, 1.0, 0.98, 0.81, 0.88, 1.05, 1.04][i]))
    if i == 0:
        # A narrow steel-grey leading edge preserves the dark silhouette over clouds.
        lip = [
            Vector(a),
            Vector(b),
            Vector(b).lerp(Vector(ridge), 0.065),
            Vector(a).lerp(Vector(ridge), 0.065),
        ]
        top("02 | Swept wings", [v + Vector((0, 0, 0.003)) for v in lip], tint(edge, 1.25))
    low_a = (a[0], a[1], a[2] - 0.085)
    low_b = (b[0], b[1], b[2] - 0.085)
    face("02 | Swept wings", [b, a, low_a, low_b], tint(edge, 0.83))
    face("02 | Swept wings", [low_b, low_a, (2.02, 1.88, -0.17)], tint(base, 0.68))

# Black-framed, copper/smoke glazing with distinct windshield and side facets.
c0 = (0, -5.58, 0.47)
c1 = (0.50, -4.58, 0.53)
c2 = (0.61, -3.35, 0.65)
c3 = (0.47, -2.71, 0.78)
c4 = (0, -2.44, 0.85)
roof0 = (0, -4.69, 1.00)
roof1 = (0.28, -4.14, 1.19)
roof2 = (0.29, -3.46, 1.23)
roof3 = (0, -3.19, 1.17)
glazing = [
    ([c0, c1, roof1, roof0], (0.146, 0.089, 0.047)),
    ([c1, c2, roof2, roof1], (0.080, 0.113, 0.139)),
    ([c2, c3, roof3, roof2], (0.076, 0.087, 0.100)),
    ([roof0, roof1, roof2, roof3], (0.130, 0.146, 0.152)),
]
for pts, color in glazing:
    pts = [Vector(p) for p in pts]
    top("03 | Glazing and frames", pts, tint(edge, 1.05))
    center = sum(pts, Vector()) / len(pts)
    inner = [v.lerp(center, 0.12) + Vector((0, 0, 0.010)) for v in pts]
    face("03 | Glazing and frames", inner, color, material=glass)
top("03 | Glazing and frames", [c3, c4, roof3], base)
for p, q in zip([c0, c1, c2, c3], [c1, c2, c3, c4]):
    low_p = (p[0] * 1.16, p[1], p[2] - 0.24)
    low_q = (q[0] * 1.16, q[1], q[2] - 0.24)
    face("03 | Glazing and frames", [p, low_p, low_q, q], tint(base, 0.83))

# Raised charcoal intake cheeks. The grill strips lie in the slanted front face.
a, b, c, d = map(
    Vector, [(0.76, -2.85, 0.59), (1.34, -2.27, 0.38), (1.39, -1.89, 0.83), (0.80, -2.46, 1.00)]
)
face("04 | Grilles and tailpipes", [a, b, c, d], edge)


def quad_uv(a, b, c, d, u, v):
    return a.lerp(b, u).lerp(d.lerp(c, u), v)


def grille_quad(u0, u1, v0, v1, color, lift):
    vs = [
        quad_uv(a, b, c, d, u, v) + Vector((0, -lift, lift * 0.45))
        for u, v in [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]
    ]
    face("04 | Grilles and tailpipes", vs, color)


grille_quad(0.04, 0.96, 0.06, 0.94, seam, 0.009)
for i in range(10):
    grille_quad(0.08 + i * 0.087, 0.093 + i * 0.087, 0.09, 0.91, tint(edge, 1.40), 0.018)
for v in [0.28, 0.54, 0.80]:
    grille_quad(0.055, 0.945, v, v + 0.027, tint(edge, 0.95), 0.022)
top("04 | Grilles and tailpipes", [d, c, (1.55, 0.15, 0.62), (0.93, 0.50, 0.88)], tint(base, 1.20))
face("04 | Grilles and tailpipes", [b, (1.55, 0.15, 0.45), (1.55, 0.15, 0.62), c], tint(base, 0.72))
top(
    "04 | Grilles and tailpipes",
    [(1.55, 0.15, 0.62), (0.93, 0.50, 0.88), (1.08, 1.97, 0.66), (1.55, 1.35, 0.41)],
    tint(base, 1.08),
)
face(
    "04 | Grilles and tailpipes",
    [(1.55, 0.15, 0.62), (1.55, 0.15, 0.45), (1.55, 1.35, 0.41)],
    tint(base, 0.84),
)
face("04 | Grilles and tailpipes", [a, d, (0.93, 0.50, 0.88), (0.73, 0.16, 0.69)], base)

# Trailing slots with a dark throat, worn lip and narrow separator vanes.
ex = [
    Vector(p)
    for p in [(0.46, 5.99, 0.20), (1.40, 5.65, 0.18), (1.40, 5.65, 0.31), (0.46, 5.99, 0.33)]
]
face("04 | Grilles and tailpipes", list(reversed(ex)), seam)
for i in range(9):
    u = 0.046 + i * 0.112
    vs = [
        quad_uv(*ex, s, t) + Vector((0, 0.008, 0))
        for s, t in [(u, 0.12), (u + 0.020, 0.12), (u + 0.020, 0.90), (u, 0.90)]
    ]
    face("04 | Grilles and tailpipes", list(reversed(vs)), edge)
top(
    "04 | Grilles and tailpipes",
    [tuple(ex[2]), tuple(ex[3]), (0.46, 5.32, 0.39), (1.40, 5.22, 0.36)],
    tint(edge, 0.82),
)
face(
    "04 | Grilles and tailpipes",
    [ex[1], (1.40, 5.22, 0.18), (1.40, 5.22, 0.36), ex[2]],
    tint(base, 0.72),
)
face(
    "04 | Grilles and tailpipes",
    [ex[0], ex[3], (0.46, 5.32, 0.39), (0.46, 5.32, 0.18)],
    tint(base, 0.72),
)


# Twin outward-canted tail fins; local two-dimensional coordinates place the stencils.
def fin(u, v, side=1):
    return Vector((1.03 + 0.96 * v + 0.042 * side, 2.60 + 2.85 * u + 1.45 * v, 0.41 + 1.64 * v))


outline = [(0, 0), (0.65, 1), (0.96, 1), (1.0, 0.04), (0.95, 0)]
for side in [-1, 1]:
    pts = [fin(u, v, side) for u, v in outline]
    face(
        "06 | Canted tails",
        pts if side < 0 else list(reversed(pts)),
        tint(base, 1.16 if side > 0 else 0.90),
    )
for i, p in enumerate(outline):
    q = outline[(i + 1) % len(outline)]
    face("06 | Canted tails", [fin(*p, -1), fin(*q, -1), fin(*q, 1), fin(*p, 1)], edge)


def fin_stripe(u1, v1, u2, v2, width, color, word_center=None):
    a, b = Vector((u1, v1)), Vector((u2, v2))
    direction = (b - a).normalized()
    n = Vector((-direction.y, direction.x)) * width * 0.5
    for side in [-1, 1]:
        for wing_side in [-1, 1]:
            pts = []
            for p in [a + n, a - n, b - n, b + n]:
                u = (
                    2 * word_center - p.x
                    if word_center is not None and side * wing_side < 0
                    else p.x
                )
                point = fin(u, p.y, side * 1.14)
                point.x *= wing_side
                pts.append(point)
            if (pts[1] - pts[0]).cross(pts[2] - pts[0]).x * side * wing_side < 0:
                pts.reverse()
            face("06 | Canted tails", pts, color, mirror=False)


fin_stripe(0.65, 0.90, 0.94, 0.90, 0.022, stencil)
fin_stripe(0.64, 0.87, 0.94, 0.87, 0.013, amber)
fin_stripe(0.86, 0.10, 0.87, 0.79, 0.014, seam)
# Individual stencil strokes for the fictional aircraft code.
glyphs = {
    "N": [(0, 0, 0, 1), (0, 1, 1, 0), (1, 0, 1, 1)],
    "H": [(0, 0, 0, 1), (0, 0.5, 1, 0.5), (1, 0, 1, 1)],
    "1": [(0.15, 0.78, 0.58, 1), (0.58, 1, 0.58, 0)],
    "7": [(0, 1, 1, 1), (1, 1, 0.2, 0)],
}
for word, u, v, w, h in [("NH", 0.55, 0.54, 0.092, 0.16), ("117", 0.53, 0.41, 0.053, 0.075)]:
    for i, ch in enumerate(word):
        for x, y, xx, yy in glyphs[ch]:
            left = u + i * w * 1.36
            center = u + (1 + (len(word) - 1) * 1.36) * w * 0.5
            fin_stripe(
                left + x * w,
                v + y * h,
                left + xx * w,
                v + yy * h,
                0.012 if word == "NH" else 0.008,
                stencil,
                center,
            )

# Restrained panel lines and painted service markings, visible primarily in close-up.
for a, b in [
    ((2.02, 4.42), (4.96, 3.67)),
    ((2.52, 4.30), (2.63, 4.79)),
    ((3.80, 3.97), (3.94, 4.45)),
    ((1.88, 1.15), (3.56, 3.94)),
    ((1.84, 1.20), (2.18, 3.99)),
    ((0.45, 0.36), (0.68, 1.76)),
    ((0.68, 1.76), (0.50, 2.20)),
    ((0.50, 2.20), (0.16, 2.18)),
    ((0.16, 2.18), (0.15, 0.45)),
    ((0.15, 0.45), (0.45, 0.36)),
]:
    line(a, b, 0.019)
for j in range(4):
    line((0.84, 2.54 + j * 0.14), (1.12, 2.60 + j * 0.14), 0.045, tint(edge, 0.62))
for y in [-3.34, -3.22]:
    line((0.79, y), (0.94, y + 0.10), 0.030, stencil)
for a, b in [
    ((0.85, -3.70), (0.96, -3.48)),
    ((0.96, -3.48), (0.74, -3.54)),
    ((0.74, -3.54), (0.85, -3.70)),
]:
    line(a, b, 0.029, amber)
for j in range(3):
    line((3.71 + j * 0.093, 2.62 + j * 0.15), (3.79 + j * 0.093, 2.59 + j * 0.15), 0.031, stencil)
line((4.92, 3.74), (5.08, 3.90), 0.047, stencil)
# Flush service covers and small, low-contrast inspection marks.
for y in [-5.85, -2.20, 3.10]:
    x = 0.24 if y < -5 else 0.37
    for a, b in [
        ((x, y - 0.14), (x + 0.15, y - 0.04)),
        ((x + 0.15, y - 0.04), (x + 0.14, y + 0.16)),
        ((x + 0.14, y + 0.16), (x - 0.05, y + 0.14)),
        ((x - 0.05, y + 0.14), (x, y - 0.14)),
    ]:
        line(a, b, 0.012, tint(base, 0.48))
for a, b in [
    ((0.27, -6.1), (0.48, -5.67)),
    ((1.88, 0.49), (3.47, 3.16)),
    ((3.47, 3.16), (4.49, 3.70)),
    ((1.64, 1.85), (1.51, 3.98)),
]:
    line(a, b, 0.013, tint(edge, 0.92))
for i in range(6):
    line(
        (1.86 + i * 0.23, 4.58 - i * 0.052),
        (1.88 + i * 0.23, 4.62 - i * 0.052),
        0.026,
        tint(edge, 1.06),
    )
# A subdued original wing badge: an arrowhead enclosed by open bars.
marking([(2.62, 2.75), (2.79, 2.95), (2.65, 2.91)], tint(stencil, 0.58))
for a, b in [
    ((2.45, 2.94), (2.60, 2.91)),
    ((2.80, 2.86), (2.94, 2.83)),
    ((2.46, 2.98), (2.60, 2.95)),
    ((2.81, 2.90), (2.95, 2.87)),
]:
    line(a, b, 0.018, tint(stencil, 0.58))


def make_mesh(name, triangles):
    # Weld by position. Per-corner paint preserves the hard tonal transitions.
    coords, lookup, polygons = [], {}, []
    for tri, _, _ in triangles:
        idx = []
        for point in tri:
            key = tuple(round(v * SCALE, 7) for v in point)
            if key not in lookup:
                lookup[key] = len(coords)
                coords.append(key)
            idx.append(lookup[key])
        polygons.append(idx)
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(coords, [], polygons)
    mesh.update()
    mesh.materials.append(paint)
    mesh.materials.append(glass)
    colors = mesh.color_attributes.new(name="Paint", type="FLOAT_COLOR", domain="CORNER")
    for polygon, (_, rgb, material) in zip(mesh.polygons, triangles):
        polygon.material_index = int(material == glass)
        for idx in polygon.loop_indices:
            colors.data[idx].color = (*rgb, 1)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


for name, triangles in parts.items():
    make_mesh(name, triangles)
for area in bpy.context.screen.areas:
    if area.type == "VIEW_3D":
        area.spaces.active.region_3d.view_distance = 3.8
        area.spaces.active.shading.color_type = "VERTEX"
        area.spaces.active.clip_start = 0.01
bpy.ops.wm.save_as_mainfile(filepath=str(HERE / "nighthawk.blend"))
runpy.run_path(str(HERE / "export.py"))
