"""Builds the Spirit: a flying wing after the B-2 (span 52.4 m).

    blender -b --factory-startup --python-exit-code 1 -P art/planes/spirit.py

Coordinates are metres on the real aircraft, read from its public outline: every edge
runs at one of two angles, which gives the saw-tooth back. At its true proportions the
jet would be a thin line on a phone, so the game's model is drawn deeper than it is
(STRETCH) and two units wide, the widest a plane may be and still stay inside the
picture at the side of the flying area.
"""

from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
from plane_kit import P, export, face, lift, loft, mx, slab, tint

bpy.ops.wm.read_factory_settings(use_empty=True)

STRETCH = 1.45
base = (0.040, 0.047, 0.064)  # Deep blue grey.
panel = (0.062, 0.072, 0.095)
edge = (0.15, 0.175, 0.22)
dark = (0.012, 0.014, 0.018)
gold = (0.17, 0.115, 0.04)
amber = (1.0, 0.36, 0.05)

# The wing: straight leading edge from the nose to the tip, saw-tooth trailing edge.
outline = [P(0, 0, 0), P(25.6, 16.6, 0), P(26.2, 17.3, 0), P(24.4, 18.6, 0), P(14.8, 12.4, 0),
           P(8.6, 16.4, 0), P(5.4, 14.3, 0), P(0, 17.8, 0)]
slab(outline, 0.5, base, tint(base, 0.6), dark)
# Light strip along the leading edge, so the wing reads against the sky and the rows.
face(lift([outline[0], outline[1], outline[1] + P(-0.6, 0.9, 0), P(0, 1.35, 0)], 0.10), edge)
# Panels on the outer wing and the control surfaces along the back.
face(lift([P(10.5, 8.6, 0), P(19.0, 14.0, 0), P(17.6, 14.0, 0), P(10.5, 10.6, 0)], 0.09), panel)
face(lift([P(15.4, 12.5, 0), P(24.1, 18.1, 0), P(24.8, 17.6, 0), P(16.0, 11.95, 0)], 0.09), panel)
face(lift([P(14.2, 12.4, 0), P(8.8, 15.9, 0), P(8.2, 15.5, 0), P(13.6, 12.0, 0)], 0.09), panel)

# The cabin hump down the middle.
loft([
    (1.2, [(0, 0.1), (0.2, 0.1), (0.3, 0.0)]),
    (3.4, [(0, 1.9), (1.5, 1.4), (2.6, 0.0)]),
    (6.5, [(0, 2.9), (2.2, 2.2), (3.8, 0.0)]),
    (11.0, [(0, 2.4), (2.2, 1.8), (3.8, 0.0)]),
    (16.2, [(0, 0.3), (0.5, 0.3), (0.9, 0.0)]),
], shades=[1.9, 1.15], base=base)
# Underside of the body: one shallow keel.
face([P(0, 1.6, -0.5), P(4.6, 8.0, -0.5), P(0, 8.0, -2.0)], tint(base, 0.8), hint=(0.3, 0, -1))
face([P(0, 14.5, -0.5), P(4.6, 8.0, -0.5), P(0, 8.0, -2.0)], tint(base, 0.68), hint=(0.3, 0, -1))

# Cockpit glass wraps around the front of the hump.
face(lift([P(0, 3.3, 1.95), P(1.35, 3.55, 1.45), P(1.75, 4.9, 1.75), P(0, 4.7, 2.40)], 0.12), dark)
face(lift([P(0.12, 3.5, 2.0), P(1.15, 3.7, 1.55), P(1.45, 4.6, 1.78), P(0.12, 4.45, 2.30)], 0.22), tint(gold, 1.2),
     surface="glass")

# Engine humps left and right of the cabin, with a saw-tooth mouth and a glowing trough.
face([P(4.4, 6.4, 0.5), P(6.1, 7.3, 1.2), P(8.0, 6.7, 0.5), P(8.0, 6.7, 0.0), P(4.4, 6.4, 0.0)], dark, hint=(0, -1, 0.3))
face([P(4.4, 6.4, 0.6), P(6.1, 7.3, 1.3), P(5.6, 12.0, 0.9), P(4.3, 12.0, 0.1)], tint(base, 1.5), hint=(-0.3, 0, 1))
face([P(6.1, 7.3, 1.3), P(8.0, 6.7, 0.6), P(8.3, 12.0, 0.1), P(5.6, 12.0, 0.9)], tint(base, 1.75), hint=(0.3, 0, 1))
face([P(4.4, 6.4, 0.6), P(4.4, 6.4, 0.0), P(4.3, 12.0, 0.0), P(4.3, 12.0, 0.1)], tint(base, 0.8), hint=(-1, 0, 0))
face([P(8.0, 6.7, 0.6), P(8.0, 6.7, 0.0), P(8.3, 12.0, 0.0), P(8.3, 12.0, 0.1)], tint(base, 0.8), hint=(1, 0, 0))
face([P(4.4, 6.2, 0.62), P(6.1, 7.1, 1.32), P(6.1, 7.5, 1.34), P(4.4, 6.75, 0.66)], edge)
face([P(8.0, 6.5, 0.62), P(6.1, 7.1, 1.32), P(6.1, 7.5, 1.34), P(8.0, 7.05, 0.66)], edge)
face([P(4.5, 12.0, 0.12), P(8.2, 12.0, 0.12), P(7.6, 14.9, 0.10), P(5.6, 14.0, 0.10)], dark)
face([P(4.9, 12.0, 0.16), P(7.8, 12.0, 0.16), P(7.3, 13.4, 0.14), P(5.5, 13.1, 0.14)], tint(amber, 0.6), surface="glow")
face([P(4.9, 12.0, 0.75), P(7.8, 12.0, 0.45), P(7.8, 12.0, 0.1), P(4.9, 12.0, 0.1)], amber, hint=(0, 1, 0), surface="glow")

# The point of the middle saw tooth is a separate light panel, like the real tail flap.
face(lift([P(0, 17.3, 0), P(1.6, 16.3, 0), P(0, 15.3, 0), mx(P(1.6, 16.3, 0))], 0.40), panel, mirror=False)

export("spirit", "Spirit", scale=2.0 / 52.4, stretch=STRETCH)
