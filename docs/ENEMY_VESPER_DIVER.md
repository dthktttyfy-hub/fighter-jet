# Vesper Diver

![The Diver next to a Scout at the game's scale](art/vesper-diver-phone-scale.png)

The second alien enemy. It hovers near the top, takes aim, and dives at where the jet was. Behaviour and
tuning are in `docs/MISSION.md` ("Divers").

| What | Where |
|---|---|
| Blender source and the script that rebuilds it | `art/vesper_diver/vesper_diver.blend`, `art/vesper_diver/build.py` (`.gdignore`, so Godot skips the folder) |
| Game model, 2,568 triangles, 4 materials, no textures, 0.80 wide and 1.23 long | `assets/enemies/vesper_diver/vesper_diver.glb` |
| Wrapper that points the nose to Godot -Y | `assets/enemies/vesper_diver/vesper_diver_visual.tscn` |
| Previews | `art/vesper_diver/preview.png`, `preview_overhead.png` |
| Pictures in the game | `docs/art/diver-aim.png`, `diver-lock.png`, `diver-dive.png` |

Rebuild the model: `blender --background --factory-startup --python build.py -- <output-folder>`.

The triangle budget in `GAME_DESIGN.md` (1,200) was raised to accept 2,568: at most 4 Divers are alive and each
is lighter than a Scout.
