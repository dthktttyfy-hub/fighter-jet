# Vesper Scout (first alien enemy)

The Vesper Scout is the model every drone now uses. It replaces the purple prism placeholder from M2.
Movement, hit tests, scoring and the pool are unchanged: only how the drone looks changed.

![The Vesper Scout in the game](art/vesper-scout-in-game.png)

## Where things are

| Item | Path |
|---|---|
| Blender source (editable plates, wings, eye) | `art/vesper_scout/vesper_scout.blend` (`.gdignore`, so Godot skips it) |
| Game model, 3,596 triangles, 4 materials, no textures | `assets/enemies/vesper_scout/vesper_scout.glb` |
| Wrapper that points the nose down-screen and the eye at the camera | `assets/enemies/vesper_scout/vesper_scout_visual.tscn` |
| Preview renders | `art/vesper_scout/preview.png`, `preview_overhead.png` |
| In-game picture at 450 x 800 | `docs/art/vesper-scout-in-game.png` |

## How it is wired in

- `scripts/scout.gd` preloads `vesper_scout_visual.tscn`. `Enemies.build()` makes the 24 pooled `Scout` nodes,
  each with one instance named `Ship`, once, at start. Nothing is created during play.
- The `Scout` node keeps the position, the visible flag and the hit circle (`Scout.RADIUS` 0.55). The ship is
  1.22 wide and 0.93 long, inside the old 1.3 x 1.1 footprint, so the wings reach slightly past the hit circle.
  That is deliberate: shots and contact stay forgiving to the player.
- The self-test (`check_drone_look` in `scripts/check_combat.gd`) checks that a scout has the model, the glowing eye, and the footprint.

## Making the next enemy

Copy the pattern: keep the origin at the ship's centre, export a `.glb`, add a wrapper scene that turns the
nose to Godot -Y and the top to +Z, and add it under `assets/enemies/<name>/` with the `.blend` under `art/<name>/`.
