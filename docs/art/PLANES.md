# The planes: Raptor, Spirit, SR-71 and Kestrel (issues #47, #72)

The player can fly five planes. The F-117A Nighthawk has its own page, [NIGHTHAWK.md](NIGHTHAWK.md).
The two new ones are low-poly models made by scripts, so they can be changed and made again:

| Plane | After | Wide in the game | Triangles | Script | Model |
|---|---|---|---|---|---|
| Raptor | F-22 (span 13.6 m, length 18.9 m) | 1.6 units | 263 | `art/planes/raptor.py` | `assets/models/raptor.glb` |
| Spirit | B-2 flying wing (span 52.4 m) | 2.0 units | 156 | `art/planes/spirit.py` | `assets/models/spirit.glb` |
| SR-71 Blackbird | SR-71 (length 32.7 m) | 1.32 units | 2985 | `art/planes/sr71.py` | `assets/models/sr71.glb` |
| Kestrel | our own design (span 11.2 m, split fins) | 1.55 units | 200 | `art/planes/kestrel.py` | `assets/models/kestrel.glb` |

The SR-71 is not built from panels: `sr71.py` takes the owner's model `art/planes/sr71_source.glb`,
turns it, reduces it to under 3000 triangles, scales it and gives it the three surfaces. It is kept
narrow and long, so the whole jet stays on screen.

The shapes follow the outlines of the real aircraft, rounded to large flat panels that read from
above. They carry no markings. The Raptor is a clearly lighter grey than the Nighthawk and the
Spirit is a wide, tailless wing, so each plane is known by its outline as well as its colour.

## The Storm Run's loaners

The Dart and the Bastion of the [Storm Run](../STORM_RUN.md) are not planes: they are not in
`Planes.TABLE` and cannot be bought, owned or saved. They have no model file either. Their
outlines are built in code by `scripts/loaner_art.gd` (a narrow dart with a single fin; a wide
armoured wedge with three gun ports) from the same `Shapes` helpers as the enemies, and are
our own designs, not drawn after any aircraft. Their numbers are in `scripts/loaners.gd`.

## Make a model again

```
blender -b --factory-startup --python-exit-code 1 -P art/planes/raptor.py
```

Blender 4.5 LTS. `art/planes/plane_kit.py` holds what both scripts share: mirrored faces, wings with
an edge, a fuselage from cross sections, the three materials and the export. Coordinates are metres
on the real aircraft: across the wing, behind the nose, height.

## Add a plane

1. Write `art/planes/<name>.py` with the kit. Keep three surfaces named like the Nighthawk's (paint,
   glazing, exhaust), the nose towards -Y and the origin in the middle.
2. Import the `.glb` and set the three materials to the files in `assets/materials/`, as
   `raptor.glb.import` does.
3. Add a row to `Planes.TABLE` in `scripts/planes.gd`. `exhaust_at` is the middle of the exhaust slot
   on the positive side; the glow is mirrored to the other side.
4. Add its numbers to the tables in `scripts/check_hangar.gd` and `WINGSPANS` in `scripts/check_flight.gd`.
   The self-test then checks its size, triangles, surfaces, that it flies nose up and canopy to the
   camera, and that the glow sits on its exhaust.

The hangar shows planes four to a page and adds pages by itself.
