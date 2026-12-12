# F-117A Nighthawk player visual

![Blender studio views and a native-scale Godot capture of the Nighthawk](nighthawk-preview.jpg)

The art is an original, stylized F-117A exterior for the top-down player. Broad charcoal facets carry the silhouette at game size. The canopy, intake grilles, control seams, fictional NH 117 markings and exhaust lips add detail for closer views. The exterior reference is the [National Museum of the U.S. Air Force photo collection](https://www.nationalmuseum.af.mil/Upcoming/Photos/igsearch/F-117A/).

## Swap the placeholder after the game loop is ready

1. Open the player scene in Godot. Find the visual child that receives the existing bank and pitch animation.
2. Replace the placeholder geometry beneath that pivot with an instance of [nighthawk_visual.tscn](../../scenes/player/nighthawk_visual.tscn). Set its local position and rotation to zero and its scale to one. If the script currently animates the placeholder mesh directly, point that reference at the visual pivot.
3. Leave the player collision shape, movement bounds, shot origins and input on their existing nodes. The visual scene supplies one mesh. It does not own gameplay behavior.
4. Check a straight flight and a bank in both directions. The nose should point up the screen, the canopy should face the camera, and the plane should bank around the player's center. Compare the graphite edges against both cloud layers before enabling this as the default.

The exported model spans 1.600 Godot units. Blender's nose points along −Y. The GLB imports nose-first along +Z with its dorsal side along +Y. The wrapper maps these to screen-up (+Y) and camera-facing (+Z) in the XY playfield. At the design resolution the wings occupy roughly 102 pixels.

## Edit and export

Open [nighthawk.blend](../../art/nighthawk/nighthawk.blend) in Blender 4.5 LTS. Its six named mesh groups separate the airframe, wings, canopy, grilles, markings and tails. Change the forms or edit the **Paint** vertex colors, then save. From the repository root, run:

```sh
blender -b art/nighthawk/nighthawk.blend --python-exit-code 1 -P art/nighthawk/export.py
```

The exporter joins temporary copies into one runtime mesh and writes [fighter_jet.glb](../../assets/models/fighter_jet.glb). Keep its import settings and [graphite material](../../assets/models/nighthawk_graphite.tres) alongside it. The explicit material binding makes Godot use the body paint from the GLB. The glazing keeps its own reflectivity. The source and review images are excluded from Godot's asset scan.

[build.py](../../art/nighthawk/build.py) reconstructs the original modeled forms, markings and vertex paint. Running it replaces both the Blender master and the GLB. To preserve hand edits, use the export command above.

## Verification

| Checked on this asset | Result |
|---|---|
| Triangle count | 894 of the 3,000 player budget |
| Runtime layout | One mesh, two material surfaces, zero texture images |
| GLB size | 82,968 bytes (81 KiB) |
| Godot import | 4.7.2, wingspan and axes checked on the instantiated visual |
| Gameplay-size image | Godot Mobile renderer, Intel HD 520, 720 × 1280 viewport, orthographic size 20 |

With a Godot project at the root, run:

```sh
godot --headless --editor --path . --import
godot --headless --path . --script res://tests/art/check_nighthawk.gd
```

The check exits successfully when the geometry budget, material bindings, wingspan, orientation and visual-only scene pass. For this standalone art branch, the same paths were imported into a clean Godot project. The studio views use Blender lighting. The gameplay inset uses the real imported asset at native pixel size on a plain background. Cloud contrast, animation in the player scene and full-game frame rate remain integration checks.
