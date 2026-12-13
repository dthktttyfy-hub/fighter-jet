# F-117A Nighthawk player visual

![The model beside public US Air Force photos, and in the game](nighthawk-preview.jpg)

*Photos: US Air Force, public domain, via Wikimedia Commons: [from below](<https://commons.wikimedia.org/wiki/File:F-117s_tailing_a_KC-135.jpg>) (cropped to one jet) and
[ahead and above](<https://commons.wikimedia.org/wiki/File:F-117_Flying_Over_Persian_Gulf,_030414-F-0365G-002.jpg>).
The photo from below is mirrored left to right compared with a view from above; the jet is symmetric.*

The player flies a low-poly F-117A Nighthawk. The model is built to the real aircraft's
proportions so it reads as the Nighthawk from above, which is the only view the game uses.
Only the tail markings are invented ("NH").

## What the model is based on

The shapes were measured from public-domain US Air Force photos on
[Wikimedia Commons](https://commons.wikimedia.org/wiki/Category:Lockheed_F-117_Nighthawk):
a planform from below, a front-above view, a side view and a head-on view. The wingspan comes from the US Air Force
[museum fact sheet](https://www.nationalmuseum.af.mil/Visit/Museum-Exhibits/Fact-Sheets/Display/Article/198056/).

| Feature | Real aircraft | Model |
|---|---|---|
| Wingspan | 13.2 m | 13.2 m, scaled to 1.6 game units |
| Length | 19.4 to 20.1 m, depending on the source | 20.2 m including the four nose probes |
| Leading-edge sweep | about 67.5° | 67.5° |
| Trailing edge | W-shape: forward-swept inboard, notch at the exhaust | same, notch 13.35 m behind the nose |
| Tails | two ruddervators in a V, canted outward | canted 44° from vertical, roots close together |
| Canopy | five dark panes with a gold sheen, faceted frame | windscreen plus two side panes each side, dark metallic gold glass |
| Shoulders | broad, nearly flat roof; steep flanks that fall into shadow | roof within 5° of flat, flanks about 47°, shaded darker |
| Intakes | large gridded inlets on the shoulders | gridded inlets, 9 vertical and 2 horizontal bars |
| Exhaust | long flat slots with ceramic tile lips, ahead of a "beavertail" | same, with a faint amber glow added for the game |

The coordinates live at the top of [build.py](../../art/nighthawk/build.py). Each point is
written as distance across the wing, distance behind the nose and height, in metres, so it
can be checked against a photo with a ruler.

## How it sits in the game

```
Player/BankPivot/ModelMount        turns any model nose-up, top toward the camera
└── NighthawkVisual                scenes/player/nighthawk_visual.tscn
    ├── Airframe                   fighter_jet.glb, no extra rotation
    └── ExhaustGlow                scripts/exhaust_glow.gd
        ├── HaloLeft, HaloRight    additive amber halos on the pilot's left and right slots
```

- The GLB arrives nose toward +Z and top toward +Y. `ModelMount` does the only turn. A
  second turn here would show the jet tail-first; the self-test catches that.
- The jet is 2.45 units long, so the bottom of the playfield is y = −8.7. At that edge the
  tail fins still end inside the view.
- Known differences from the real jet: the paint reads a little lighter so the jet stands
  out against the night sky. At 290 triangles the flanks are single flat panels, where the
  real jet breaks them into several smaller facets; from above the game cannot show that.
- The glow is deliberately faint: the real F-117 hides its exhaust heat. Change
  `strength`, `flicker` and `flicker_speed` on `ExhaustGlow` to tune it. There is no light
  source, which keeps to the one-directional-light budget.

## Materials

The mesh has no textures. Every face carries a **Paint** vertex colour, and three surfaces
pick how it is lit. Godot uses the materials beside the GLB, set in
`fighter_jet.glb.import`:

| Surface in Blender | Godot material | Look |
|---|---|---|
| 01 \| Graphite ceramic | [nighthawk_graphite.tres](../../assets/models/nighthawk_graphite.tres) | dark charcoal, slightly rough |
| 02 \| Metallized glazing | [nighthawk_glazing.tres](../../assets/models/nighthawk_glazing.tres) | gold, reflective |
| 03 \| Exhaust glow | [nighthawk_exhaust.tres](../../assets/models/nighthawk_exhaust.tres) | unshaded amber |

## Change the model

Edit [build.py](../../art/nighthawk/build.py), then from the repository root run:

```sh
blender -b --factory-startup --python-exit-code 1 -P art/nighthawk/build.py
```

It rebuilds [nighthawk.blend](../../art/nighthawk/nighthawk.blend) and writes
[fighter_jet.glb](../../assets/models/fighter_jet.glb). To export hand edits made in the
`.blend` instead, run [export.py](../../art/nighthawk/export.py) on it; running `build.py`
afterwards would overwrite those edits.

To look at the result without starting Godot, render studio views (about 3 minutes on the
CPU for all six):

```sh
blender -b art/nighthawk/nighthawk.blend --python-exit-code 1 -P art/nighthawk/preview.py -- OUT_DIR top head_on_above front_above side rear_above front
```

Then run `bash tools/check.sh` and look at the game with `godot --path . -- --shot`.

## Verification

| Checked | Result |
|---|---|
| Triangles | 290 of the 3,000 player budget |
| Surfaces | 3 (paint, glazing, exhaust), no textures |
| GLB size | 30,520 bytes |
| Self-test | wingspan 1.6, centred, lies flat, nose up the screen, canopy toward the camera, tail on screen at the bottom edge, each halo on its own slot and along it, glow flickers but stays subtle |
| Renderer | Godot 4.7.2 Mobile, 720 × 1280, orthographic size 20 |
