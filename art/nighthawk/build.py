"""Regenerate the editable Blender master and the runtime GLB using Blender 4.5.

The shapes follow public U.S. Air Force photos and fact-sheet dimensions of the
F-117A (span 13.2 m, length about 20 m with the nose probes, wing leading edge
swept 67.5 degrees). See docs/art/NIGHTHAWK.md for the reference list.

Authoring units are metres on the real aircraft, written with P(x, s, z):
  x  to the right wing,
  s  distance aft from the nose apex,
  z  up from the plane of the wing leading edges.
Blender's nose points along -Y. The exporter writes the GLB with the nose along +Z.
"""

from math import cos, radians, sin
from pathlib import Path
import runpy

from mathutils import Vector
from mathutils.geometry import tessellate_polygon
import bpy


HERE = Path(__file__).resolve().parent
SPAN = 13.2
SCALE = 1.6 / SPAN  # Godot units per metre: the jet spans 1.6 units in game.
S_MID = 9.55  # Halfway between the probe tips (s = -0.55) and the tail tips (s = 19.65).

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version = 0


def finish(name, roughness, metallic, emission=0.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    attr = mat.node_tree.nodes.new("ShaderNodeVertexColor")
    attr.layer_name = "Paint"
    mat.node_tree.links.new(attr.outputs["Color"], shader.inputs["Base Color"])
    if emission:
        mat.node_tree.links.new(attr.outputs["Color"], shader.inputs["Emission Color"])
        shader.inputs["Emission Strength"].default_value = emission
    return mat


paint = finish("01 | Graphite ceramic", 0.62, 0.15)
glass = finish("02 | Metallized glazing", 0.12, 0.85)
glow = finish("03 | Exhaust glow", 0.9, 0.0, emission=3.0)
MATERIALS = [paint, glass, glow]

# Radar-absorbent paint reads as a very dark, slightly blue grey.
base = (0.034, 0.037, 0.041)
dark = (0.016, 0.018, 0.021)
frame = (0.024, 0.026, 0.029)
grille = (0.07, 0.073, 0.078)
gold = (0.12, 0.085, 0.035)  # Dark, smoky glass with a gold sheen from its metal coating.
tile = (0.15, 0.11, 0.07)  # Heat-shield tiles on the exhaust lips.
amber = (1.0, 0.34, 0.04)  # Linear; shows as a warm amber on screen.
stencil = (0.17, 0.18, 0.19)
parts = {}


def tint(color, value):
    return tuple(c * value for c in color)


def P(x, s, z):
    return Vector((x, s - S_MID, z))


def face(part, points, color, hint=(0, 0, 1), material=paint, mirror=True):
    """Add a flat panel. Each triangle faces along `hint`; mirrored copies face the other side."""
    vs = [Vector(p) for p in points]
    hint = Vector(hint)
    tris = [(0, 1, 2)] if len(vs) == 3 else tessellate_polygon([vs])
    if not tris:
        raise ValueError(f"Could not triangulate a panel on {part}")
    for side in [1, -1] if mirror else [1]:
        flip = Vector((side, 1, 1))
        for tri in tris:
            t = [vs[i] * flip for i in tri]
            normal = (t[1] - t[0]).cross(t[2] - t[0])
            if normal.length < 1e-9:
                raise ValueError(f"Collapsed panel on {part}")
            if normal.dot(hint * flip) < 0:
                t.reverse()
            parts.setdefault(part, []).append((t, color, material))


def mx(p):
    return Vector((-p.x, p.y, p.z))


def lerp(a, b, t):
    return a.lerp(b, t)


def lift(points, normal, amount):
    n = Vector(normal).normalized() * amount
    return [Vector(p) + n for p in points]


# ---------------------------------------------------------------- key points
# Planform. The leading edge runs straight from the nose to a clipped tip.
N = P(0.0, 0.0, 0.0)
T1 = P(6.60, 15.93, 0.02)  # Wingtip leading corner.
T2 = P(6.05, 16.75, 0.03)  # Wingtip trailing corner.
T1b = P(6.60, 15.93, -0.02)
T2b = P(6.05, 16.75, -0.01)
Q = P(2.65, 13.35, 0.12)  # Root notch where the forward-swept trailing edge meets the aft V.
Qb = P(2.65, 13.35, -0.06)
B = P(0.00, 16.95, 0.34)  # Tip of the aft fuselage between the tails.
Bb = P(0.00, 16.95, 0.16)
L1 = P(6.60 * 4.6 / 15.93, 4.6, 0.0)  # Points on the straight leading edge.
L2 = P(6.60 * 7.4 / 15.93, 7.4, 0.0)

# Line where the fuselage meets the wing.
G1 = P(1.55, 4.6, 0.42)
G2 = P(2.30, 7.4, 0.42)
G3 = P(2.55, 9.6, 0.40)
G4 = P(2.65, 11.7, 0.30)
WR = P(6.20, 15.90, 0.06)  # Outer end of the chordwise break on the upper wing.

# Canopy: one flat windscreen and two side panes on each side.
CW0 = P(0.40, 3.30, 0.82)
CW1 = P(0.22, 4.55, 1.56)
CS0 = P(0.78, 4.35, 1.06)
CS1 = P(0.95, 5.75, 1.26)
CR = P(0.25, 6.15, 1.68)

# The broad, flat roof runs from the canopy back to the exhaust slots. Its two
# facets meet on a shallow crease (RM). Steep flanks drop from its edges to the wing.
R1 = P(0.0, 6.70, 1.72)
D1 = P(0.55, 6.60, 1.66)
RE1 = P(1.15, 7.60, 1.62)
RE2 = P(1.75, 10.4, 1.30)
RM = P(0.0, 10.6, 1.34)
R2 = P(0.0, 14.7, 0.66)

# Large intake grille set into each flank, facing forward and outward.
I1 = CS1
I3 = P(2.08, 6.35, 0.44)
I4 = P(1.12, 5.35, 0.64)
# The real grille is flat. Put the upper outboard corner on the plane of the other
# three so the bars sit evenly on it instead of sinking into a twisted panel.
_in = (I3 - I4).cross(I1 - I4).normalized()
I2 = P(1.95, 6.55, 1.10)
I2 = I2 - _in * (I2 - I4).dot(_in)

# Underside: a shallow faceted keel.
K1 = P(0.0, 4.0, -0.58)
K2 = P(0.0, 12.2, -0.56)
P1 = P(1.70, 5.0, -0.28)
P2 = P(2.62, 9.8, -0.30)

# Exhaust: a long slot along each side of the aft V. The roof stops short,
# so a ceramic-tiled lower lip (the "platypus") shows behind the slot from above.
TE_OUT, TE_IN = Vector((2.65, 13.35)), Vector((0.55, 16.20))
edge = (TE_IN - TE_OUT).normalized()
out = Vector((edge.y, -edge.x))  # Points aft and outboard, away from the jet.
if out.dot(Vector((0.0, 1.0))) < 0:
    out = -out
OUT3 = Vector((out.x, out.y, 0.0))
LIP_DEPTH = 0.40


def on_trailing_edge(t, z):
    p = TE_OUT.lerp(TE_IN, t)
    return P(p.x, p.y, z)


S0 = on_trailing_edge(0.08, 0.14)  # Lip trailing corners.
E = on_trailing_edge(1.0, 0.22)
S0u = S0 - OUT3 * LIP_DEPTH + Vector((0, 0, 0.30))  # Roof edge above the slot.
S1u = E - OUT3 * LIP_DEPTH + Vector((0, 0, 0.34))
S0l = S0u - Vector((0, 0, 0.30))  # Lip surface under the roof edge.
S1l = S1u - Vector((0, 0, 0.34))
S0b = S0 - Vector((0, 0, 0.06))
Eb = E - Vector((0, 0, 0.06))


# ---------------------------------------------------------------- airframe
AF = "01 | Faceted airframe"
# Nose top and the four nose facets that run back to the wing.
face(AF, [N, CW0, mx(CW0)], tint(base, 1.08), mirror=False)
face(AF, [N, G1, CS0], tint(base, 0.92))
face(AF, [N, CS0, CW0], tint(base, 1.0))
face(AF, [N, L1, G1], tint(base, 1.12))
# Cheek ahead of the intake.
face(AF, [CS0, G1, I4], tint(base, 0.74))
face(AF, [CS0, I4, I1], tint(base, 0.8))
face(AF, [G1, I3, I4], tint(base, 0.66))
face(AF, [I3, G2, I2], tint(base, 0.62), hint=(1, 0, 0.4))
# Canopy fairing and roof.
face(AF, [CS1, RE1, D1], tint(base, 1.0))
face(AF, [CS1, D1, CR], tint(base, 0.97))
face(AF, [CR, D1, R1], tint(base, 1.08))
face(AF, [CR, R1, mx(CR)], tint(base, 1.1), mirror=False)
face(AF, [R1, D1, RE1, RE2, RM], tint(base, 1.16))
face(AF, [RM, RE2, S0u, S1u, R2], tint(base, 0.96))
face(AF, [R2, S1u, B], tint(base, 0.9))
# Flanks over the engine ducts, from the roof edge down to the wing root. They are
# steeper and darker than the roof, so the shoulder reads as a sharp break.
face(AF, [I1, I2, RE1], tint(base, 0.82))
face(AF, [I2, G2, G3, RE2, RE1], tint(base, 0.72))
face(AF, [RE2, G3, G4, Q, S0u], tint(base, 0.68))
# Underside.
face(AF, [N, K1, P1], tint(base, 0.7), hint=(0, 0, -1))
face(AF, [N, P1, L1], tint(base, 0.74), hint=(0, 0, -1))
face(AF, [K1, K2, P2, P1], tint(base, 0.66), hint=(0, 0, -1))
face(AF, [P2, K2, Bb, Eb, S0b, Qb], tint(base, 0.62), hint=(0, 0, -1))
face(AF, [E, B, Bb, Eb], tint(base, 0.7), hint=(out.x, out.y, 0))

# ---------------------------------------------------------------- wings
WG = "02 | Swept wings"
face(WG, [L1, L2, G2, G1], tint(base, 1.14))
face(WG, [L2, T1, WR, G3, G2], tint(base, 1.1))
face(WG, [G3, WR, T2, Q, G4], tint(base, 0.98))
face(WG, [T1, T2, WR], tint(base, 1.04))
face(WG, [L1, P1, P2, L2], tint(base, 0.72), hint=(0, 0, -1))
face(WG, [L2, P2, Qb, T2b, T1b], tint(base, 0.7), hint=(0, 0, -1))
face(WG, [T2, Q, Qb, T2b], dark, hint=(-0.7, 0.7, 0))
face(WG, [T1, T2, T2b, T1b], dark, hint=(0.85, 0.5, 0))
# Thin, slightly lighter leading-edge strip keeps the silhouette readable over dark sky.
for a, b in [(N, L1), (L1, L2), (L2, T1)]:
    inner_a = a + (G1 - N).normalized() * 0.10 if a == N else a + Vector((-0.10, 0.03, 0.03))
    face(WG, [a, b, b + Vector((-0.10, 0.03, 0.03)), inner_a], tint(base, 1.5))

# ---------------------------------------------------------------- canopy
CP = "03 | Glazing and frames"
FRAME_LIFT = 0.012


def pane(points, color, shade=1.0, mirror=True):
    """Glass inset in a thick dark frame, as on the real canopy."""
    pts = [Vector(p) for p in points]
    face(CP, pts, frame, mirror=mirror)
    center = sum(pts, Vector()) / len(pts)
    normal = Vector()
    for a, b in zip(pts, pts[1:] + pts[:1]):
        normal += Vector((a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x))
    normal = normal.normalized()
    if normal.z < 0:
        normal = -normal
    inner = [p.lerp(center, 0.16) + normal * FRAME_LIFT for p in pts]
    face(CP, inner, tint(color, shade), material=glass, mirror=mirror)


pane([CW0, mx(CW0), mx(CW1), CW1], gold, 1.0, mirror=False)
pane([CW0, CS0, CW1], gold, 0.85)
pane([CS0, CS1, CR, CW1], gold, 0.75)
face(CP, [CW1, mx(CW1), mx(CR), CR], frame, mirror=False)  # Solid canopy roof.
# FLIR window in its recess just ahead of the windscreen.
flir = [P(0.17, 2.70, 0.65), P(-0.17, 2.70, 0.65), P(-0.19, 3.22, 0.79), P(0.19, 3.22, 0.79)]
face(CP, lift(flir, (0, -0.2, 1), 0.01), frame, mirror=False)
face(CP, lift([p.lerp(sum(flir, Vector()) / 4, 0.25) for p in flir], (0, -0.2, 1), 0.02),
     (0.05, 0.06, 0.07), material=glass, mirror=False)

# ---------------------------------------------------------------- grilles and exhausts
GX = "04 | Grilles and tailpipes"
intake = [I4, I3, I2, I1]  # Corners in grille (u, v) order: u outboard, v upward.
in_normal = (I3 - I4).cross(I1 - I4).normalized()
if in_normal.z < 0:
    in_normal = -in_normal


def grille_uv(u, v):
    return lerp(lerp(I4, I3, u), lerp(I1, I2, u), v)


def grille_quad(u0, u1, v0, v1, color, height):
    pts = [grille_uv(u, v) + in_normal * height for u, v in [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]]
    face(GX, pts, color, hint=in_normal)


grille_quad(0.0, 1.0, 0.0, 1.0, dark, 0.004)
for i in range(9):
    u = 0.07 + i * 0.106
    grille_quad(u, u + 0.018, 0.05, 0.95, grille, 0.012)
for v in [0.33, 0.66]:
    grille_quad(0.03, 0.97, v, v + 0.03, grille, 0.016)

# Lip, throat and glow strip of each slot exhaust.
face(GX, [S0, E, S1l, S0l], tile)
for t in [0.2, 0.4, 0.6, 0.8]:
    a, b = S0l.lerp(S1l, t), S0.lerp(E, t)
    d = (S1l - S0l).normalized() * 0.03
    face(GX, lift([a - d, a + d, b + d, b - d], (0, 0, 1), 0.006), tint(tile, 0.55))
face(GX, [S0u, S1u, S1l, S0l], tint(amber, 0.3), hint=(out.x, out.y, 0), material=glow)
glow_strip = [S0l, S1l, S1l + OUT3 * 0.16, S0l + OUT3 * 0.16]
face(GX, lift(glow_strip, (0, 0, 1), 0.012), tint(amber, 0.55), material=glow)
face(GX, [Q, S0u, S0l, S0], dark, hint=(edge.x, edge.y, 0))
face(GX, [S1u, E, S1l], dark, hint=(-edge.x, -edge.y, 0))
face(GX, [S1u, B, E], tint(base, 0.8), hint=(out.x, out.y, 0.4))
face(GX, [S0, E, Eb, S0b], dark, hint=(out.x, out.y, 0))
face(GX, [Q, S0, S0b, Qb], dark, hint=(out.x, out.y, 0))

# Nose probes: four thin pitot booms ahead of the apex.
for x, z in [(0.09, 0.07), (0.15, -0.02)]:
    root, tip, r = P(x, 0.75, z), P(x * 0.7, -0.55, z * 0.7), 0.028
    ring = [Vector((0, 0, r)), Vector((r, 0, -r * 0.5)), Vector((-r, 0, -r * 0.5))]
    for a, b in zip(ring, ring[1:] + ring[:1]):
        mid = (a + b) / 2
        face(GX, [root + a, root + b, tip], tint(base, 1.6), hint=(mid.x, 0, mid.z))

# Air-refuelling receptacle door on the spine.
face(GX, lift([P(0.16, 7.6, 1.64), P(-0.16, 7.6, 1.64), P(-0.16, 8.2, 1.58), P(0.16, 8.2, 1.58)],
              (0, 0.1, 1), 0.012), tint(base, 1.5), mirror=False)

# ---------------------------------------------------------------- tails
TL = "06 | Canted tails"
CANT = radians(44)  # Outward from vertical.
FIN_X, FIN_SPAN = 0.30, 2.65
fin_up = Vector((sin(CANT), 0, cos(CANT)))
fin_out = Vector((cos(CANT), 0, -sin(CANT)))
# (s, r): r runs from the root (0) to the tip (FIN_SPAN) along the canted fin.
fin_outline = [(12.9, 0.0), (15.7, 0.0), (19.65, FIN_SPAN), (17.65, FIN_SPAN)]


def fin_point(s, r, side):
    root_z = 0.95 - (s - 12.9) * 0.45 / 2.8 - 0.06
    half = 0.07 * (1 - 0.55 * r / FIN_SPAN)
    return P(FIN_X, s, root_z) + fin_up * r + fin_out * half * side


outer = [fin_point(s, r, 1) for s, r in fin_outline]
inner = [fin_point(s, r, -1) for s, r in fin_outline]
face(TL, outer, tint(base, 0.95), hint=fin_out)
face(TL, inner, tint(base, 1.06), hint=-fin_out)
fin_mid = sum(outer + inner, Vector()) / 8
for i in range(1, 4):  # Leading, tip and trailing edges; the root is buried.
    a, b = i, (i + 1) % 4
    wall = [outer[a], outer[b], inner[b], inner[a]]
    face(TL, wall, dark, hint=sum(wall, Vector()) / 4 - fin_mid)


def fin_s(r, along):
    """Chordwise position `along` (0 leading edge, 1 trailing edge) at span distance r."""
    (le0, _), (te0, _), (te1, _), (le1, _) = fin_outline
    k = r / FIN_SPAN
    le, te = le0 + (le1 - le0) * k, te0 + (te1 - te0) * k
    return le + (te - le) * along


GLYPHS = {
    "N": [(0, 0, 0, 1), (0, 1, 1, 0), (1, 0, 1, 1)],
    "H": [(0, 0, 0, 1), (0, 0.5, 1, 0.5), (1, 0, 1, 1)],
}


def fin_stroke(points, width, side):
    """Low-visibility grey stroke on the outboard face of one fin."""
    (s0, r0), (s1, r1) = points
    d = Vector((s1 - s0, r1 - r0)).normalized()
    n = Vector((-d.y, d.x)) * width / 2
    corners = [(s0 + n.x, r0 + n.y), (s0 - n.x, r0 - n.y), (s1 - n.x, r1 - n.y), (s1 + n.x, r1 + n.y)]
    pts = [fin_point(s, r, 1) + fin_out * 0.006 for s, r in corners]
    if side < 0:
        pts = [mx(p) for p in pts]
    face(TL, pts, stencil, hint=fin_out * Vector((side, 1, 1)), mirror=False)


# Fictional tail code "NH". A viewer outboard of the right fin reads toward the tail;
# on the left fin the letters run toward the nose.
SWEEP = (fin_outline[3][0] - fin_outline[0][0]) / FIN_SPAN
for side in [1, -1]:
    for index, letter in enumerate("NH"):
        slot = index if side > 0 else 1 - index
        for a, b, c, d in GLYPHS[letter]:
            if side < 0:
                a, c = 1 - a, 1 - c
            ends = []
            for u, v in [(a, b), (c, d)]:
                r = 1.0 + v * 0.75
                ends.append((fin_s(1.0, 0.30) + (slot * 0.62 + u * 0.42) + (r - 1.0) * SWEEP, r))
            fin_stroke(ends, 0.08, side)


# ---------------------------------------------------------------- mesh
def make_mesh(name, triangles):
    # Weld by position. Flat shading and per-corner paint keep every facet crisp.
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
    if hasattr(mesh, "shade_flat"):
        mesh.shade_flat()
    for material in MATERIALS:
        mesh.materials.append(material)
    colors = mesh.color_attributes.new(name="Paint", type="FLOAT_COLOR", domain="CORNER")
    for polygon, (_, rgb, material) in zip(mesh.polygons, triangles):
        polygon.material_index = MATERIALS.index(material)
        for idx in polygon.loop_indices:
            colors.data[idx].color = (*rgb, 1)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


for name in sorted(parts):
    make_mesh(name, parts[name])
bpy.ops.wm.save_as_mainfile(filepath=str(HERE / "nighthawk.blend"))
runpy.run_path(str(HERE / "export.py"))
