"""Builds the Kestrel: a fictional burst fighter with swept wings and two split fins.

    blender -b --factory-startup --python-exit-code 1 -P art/planes/kestrel.py

It is our own design, not a real aircraft. Coordinates are metres: across the wing,
behind the nose, height. The fins open in a fork (an upper blade and a lower, wider one)
on each side, so the outline cannot be taken for any of the other four planes.
"""

from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
from plane_kit import P, export, face, lift, loft, slab, tint

bpy.ops.wm.read_factory_settings(use_empty=True)

base = (0.20, 0.115, 0.075)  # A warm russet, the bird's own colour, unlike the four greys.
patch = (0.115, 0.062, 0.042)
edge = (0.34, 0.23, 0.15)
dark = (0.018, 0.02, 0.024)
gold = (0.16, 0.11, 0.04)
amber = (1.0, 0.36, 0.05)

# Fuselage: a long sharp nose and a waist in front of the single engine.
loft([
    (0.0, [(0, 0.0)] * 5),
    (2.2, [(0, 0.38), (0.26, 0.28), (0.42, 0.0), (0.24, -0.24), (0, -0.30)]),
    (4.8, [(0, 0.82), (0.55, 0.60), (0.85, 0.06), (0.52, -0.46), (0, -0.52)]),
    (7.6, [(0, 0.94), (0.78, 0.72), (1.18, 0.10), (0.82, -0.56), (0, -0.60)]),
    (10.4, [(0, 0.78), (0.62, 0.62), (0.86, 0.10), (0.64, -0.48), (0, -0.52)]),
    (12.6, [(0, 0.54), (0.62, 0.42), (0.72, 0.08), (0.56, -0.34), (0, -0.38)]),
], shades=[1.12, 0.86, 0.64, 0.56], base=base)

# Swept wings with a notch in the trailing edge.
wing = [P(1.0, 5.8, 0.14), P(5.6, 10.7, 0.08), P(5.6, 11.7, 0.08), P(3.3, 10.7, 0.10),
        P(2.6, 11.6, 0.12), P(0.8, 10.6, 0.14)]
slab(wing, 0.12, tint(base, 1.08), tint(base, 0.6), dark)
face(lift([wing[0], wing[1], wing[1] + P(-0.12, 0.34, 0), wing[0] + P(0, 0.46, 0)], 0.012), edge)
face(lift([P(1.7, 8.2, 0.13), P(3.9, 10.2, 0.11), P(3.0, 10.4, 0.12), P(1.6, 10.2, 0.14)], 0.014), patch)

# The split fins: an upper blade canted up and a lower one that stays nearly flat.
upper = [P(0.55, 9.8, 0.50), P(2.55, 13.2, 1.75), P(2.55, 14.1, 1.75), P(0.60, 12.5, 0.45)]
slab(upper, 0.10, tint(base, 1.22), tint(base, 0.66), edge)
lower = [P(0.70, 11.0, -0.05), P(3.35, 13.7, 0.02), P(3.15, 14.6, 0.02), P(0.60, 12.7, -0.08)]
slab(lower, 0.10, tint(base, 0.90), tint(base, 0.56), edge)

# Two flat nozzles side by side, each with one wide lit slot.
face([P(0.0, 12.6, 0.52), P(0.90, 12.6, 0.38), P(0.98, 13.3, 0.26), P(0.0, 13.3, 0.36)], patch)
face([P(0.08, 13.25, 0.24), P(0.92, 13.25, 0.20), P(0.86, 13.55, 0.08), P(0.10, 13.55, 0.10)], tint(amber, 0.6),
     surface="glow")
face([P(0.08, 13.2, 0.26), P(0.96, 13.2, 0.22), P(0.90, 13.2, -0.14), P(0.08, 13.2, -0.18)], amber,
     hint=(0, 1, 0), surface="glow")
face([P(0.0, 12.6, -0.36), P(0.90, 12.6, -0.28), P(0.92, 13.3, -0.16), P(0.0, 13.3, -0.22)], dark, hint=(0, 0, -1))

# Canopy.
ridge = [P(0, 2.9, 0.62), P(0, 3.9, 1.22), P(0, 5.1, 1.34), P(0, 6.6, 0.98)]
side = [P(0.05, 2.95, 0.60), P(0.30, 3.8, 0.74), P(0.38, 5.0, 0.90), P(0.14, 6.5, 0.96)]
for i, shade in enumerate([1.3, 1.0, 0.75]):
    face([ridge[i], side[i], side[i + 1], ridge[i + 1]], tint(gold, shade), hint=(0.4, 0, 1), surface="glass")

# A gun shroud on each cheek of the nose.
face([P(0.30, 2.4, 0.34), P(0.62, 4.6, 0.50), P(0.74, 4.6, 0.20), P(0.38, 2.4, 0.14)], dark, hint=(1, 0, 0.4))

export("kestrel", "Kestrel", scale=1.55 / 11.2)
