"""Builds the Raptor: a twin-tailed fighter after the F-22 (span 13.6 m, length 18.9 m).

    blender -b --factory-startup --python-exit-code 1 -P art/planes/raptor.py

Coordinates are metres on the real aircraft, read from its public three-view outline and
rounded to large flat panels that read from above, the only view the game has.
"""

from math import cos, radians, sin
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
from plane_kit import P, export, face, lift, loft, mx, slab, tint

bpy.ops.wm.read_factory_settings(use_empty=True)

base = (0.105, 0.125, 0.155)  # Cool mid grey: clearly lighter than the Nighthawk.
patch = (0.062, 0.076, 0.098)  # The darker camouflage patches.
edge = (0.20, 0.225, 0.26)
dark = (0.018, 0.02, 0.024)
gold = (0.16, 0.11, 0.04)
amber = (1.0, 0.36, 0.05)

# Fuselage: spine, shoulder, chine, belly edge and keel at stations along the body.
loft([
    (0.0, [(0, 0.0)] * 5),
    (1.6, [(0, 0.42), (0.32, 0.32), (0.55, 0.0), (0.30, -0.30), (0, -0.38)]),
    (3.3, [(0, 0.72), (0.50, 0.55), (0.92, 0.05), (0.50, -0.45), (0, -0.50)]),
    (5.4, [(0, 0.95), (0.80, 0.80), (1.30, 0.10), (0.90, -0.60), (0, -0.62)]),
    (7.2, [(0, 1.05), (1.15, 0.88), (1.95, 0.18), (1.50, -0.70), (0, -0.72)]),
    (11.0, [(0, 1.05), (1.30, 0.88), (2.15, 0.18), (1.60, -0.65), (0, -0.70)]),
    (14.5, [(0, 0.82), (1.30, 0.70), (2.00, 0.16), (1.50, -0.50), (0, -0.55)]),
    (16.6, [(0, 0.50), (1.32, 0.46), (1.60, 0.12), (1.35, -0.30), (0, -0.30)]),
], shades=[1.12, 0.84, 0.62, 0.55], base=base)

# Air intakes: a slanted box under each shoulder with a dark mouth.
mouth = [P(1.02, 5.2, 0.62), P(1.95, 6.0, 0.42), P(1.90, 6.2, -0.55), P(1.00, 5.5, -0.50)]
face([mouth[0], mouth[1], P(2.02, 7.4, 0.42), P(1.18, 7.4, 0.90)], tint(base, 1.0))
face([mouth[1], mouth[2], P(2.00, 7.4, -0.60), P(2.02, 7.4, 0.42)], tint(base, 0.66), hint=(1, 0, 0))
face(mouth, dark, hint=(0, -1, 0))
face([mouth[0], mouth[1], mouth[1] + P(0, 0.16, 0.02), mouth[0] + P(0, 0.16, 0.02)], edge)

# Main wings, with a light leading edge and a darker patch.
wing = [P(1.95, 7.0, 0.16), P(6.45, 11.05, 0.10), P(6.78, 11.75, 0.10), P(6.78, 12.50, 0.10),
        P(2.00, 14.05, 0.16)]
slab(wing, 0.12, tint(base, 1.06), tint(base, 0.6), dark)
face(lift([wing[0], wing[1], wing[1] + P(-0.10, 0.28, 0), wing[0] + P(0, 0.36, 0)], 0.012), edge)
face(lift([P(3.2, 9.2, 0.14), P(5.2, 10.9, 0.12), P(5.0, 12.4, 0.12), P(2.9, 12.2, 0.15)], 0.014), patch)
face(lift([P(2.3, 13.25, 0.16), P(6.5, 11.98, 0.10), P(6.5, 12.06, 0.10), P(2.3, 13.34, 0.16)], 0.014), dark)

# Tailplanes reach behind the engines.
tail = [P(1.62, 14.5, 0.10), P(4.35, 16.65, 0.06), P(4.40, 17.35, 0.06), P(2.95, 18.92, 0.06), P(1.62, 17.35, 0.10)]
slab(tail, 0.10, tint(base, 0.98), tint(base, 0.58), dark)
face(lift([tail[0], tail[1], tail[1] + P(-0.08, 0.26, 0), tail[0] + P(0, 0.32, 0)], 0.012), edge)

# Fins, canted 28 degrees outwards.
cant = radians(28)


def fin(s, r, side):
    half = 0.07 * side
    return P(1.62 + sin(cant) * r + cos(cant) * half, s, 0.55 + cos(cant) * r - sin(cant) * half)


corners = [(11.3, 0.0), (13.9, 2.9), (15.5, 2.9), (15.9, 0.0)]
outer = [fin(s, r, 1) for s, r in corners]
inner = [fin(s, r, -1) for s, r in corners]
face(outer, tint(base, 0.72), hint=(1, 0, 0))
face(inner, tint(base, 1.28), hint=(-1, 0, 0.2))
face([outer[1], outer[2], inner[2], inner[1]], edge)
face([outer[0], outer[1], inner[1], inner[0]], edge, hint=(0, -1, 0.2))
face([outer[2], outer[3], inner[3], inner[2]], dark, hint=(0, 1, 0.2))

# Two flat nozzles with the glow between their upper and lower lips.
face([P(0.14, 15.5, 0.69), P(1.28, 15.5, 0.62), P(1.28, 16.62, 0.49), P(0.14, 16.62, 0.53)], patch)
face([P(0.14, 16.6, 0.10), P(1.28, 16.6, 0.10), P(1.05, 17.35, 0.06), P(0.37, 17.35, 0.06)], tint(amber, 0.6),
     surface="glow")
face([P(0.14, 16.6, 0.46), P(1.28, 16.6, 0.44), P(1.28, 16.6, 0.10), P(0.14, 16.6, 0.10)], amber,
     hint=(0, 1, 0), surface="glow")
face([P(0.14, 16.6, -0.28), P(1.35, 16.6, -0.28), P(1.05, 17.35, 0.04), P(0.37, 17.35, 0.04)], dark, hint=(0, 0, -1))
face([P(0.0, 15.6, 0.62), P(0.12, 15.6, 0.62), P(0.10, 17.5, 0.22), P(0.0, 17.7, 0.22)], tint(base, 0.8))

# Bubble canopy in a dark frame.
face([P(0, 2.55, 0.62), P(0.42, 3.4, 0.68), P(0.50, 4.7, 0.90), P(0.30, 6.6, 1.06), P(0, 7.0, 1.08)], dark)
ridge = [P(0, 2.80, 0.70), P(0, 3.9, 1.42), P(0, 5.0, 1.50), P(0, 6.5, 1.12)]
side = [P(0.06, 2.85, 0.70), P(0.36, 3.6, 0.80), P(0.42, 4.8, 0.98), P(0.18, 6.4, 1.10)]
for i, shade in enumerate([1.3, 1.0, 0.75]):
    face([ridge[i], side[i], side[i + 1], ridge[i + 1]], tint(gold, shade), hint=(0.4, 0, 1), surface="glass")

# Patches on the spine and the nose, so the top is not one flat colour.
face([P(0.15, 8.2, 1.07), P(1.1, 8.6, 0.93), P(1.15, 11.0, 0.93), P(0.15, 11.9, 1.03)], patch)
face([mx(P(0.16, 0.95, 0.27)), P(0.16, 0.95, 0.27), P(0.0, 1.9, 0.50)], patch, mirror=False)

export("raptor", "Raptor", scale=1.6 / 13.56)
