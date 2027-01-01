# Technical Design — FIGHTER JET

## 1. Engine and renderer

| Decision | Choice | Reasoning |
|---|---|---|
| Engine | **Godot 4.7.2** | Text-based scenes and GDScript (diffable, scriptable, agent-friendly), 173 MB, exports Windows and macOS from one project, no license or account |
| Renderer | **Mobile** (`rendering/renderer/rendering_method = "mobile"`) | Vulkan 1.3 confirmed working on this laptop's Intel HD 520; visually identical to Forward+ for this art, with a much cheaper frame |
| Browser renderer | **Compatibility** (`rendering_method.web = "gl_compatibility"`), single-threaded | WebGL 2 is the only option Safari on iPhone runs; one thread needs no special server headers. See [WEB.md](WEB.md) |
| View | **3D scene, orthographic top-down camera** | Blender assets are used directly with no bake step; lighting and emissive materials do the "nicer graphics" work for free; banking and explosions are real 3D |
| Resolution | 720 × 1280 portrait, stretch **viewport + keep aspect** | Fixed render target means world bounds never change with window size — gameplay stays fair at any window shape. The window opens at 450 × 800 because 1280 pixels is taller than the laptop display |
| Physics | `Area3D` only | This game needs overlap detection, not simulation. No RigidBody, no CharacterBody |

### Why 3D-with-ortho-camera instead of 2D sprites

Rejected alternative: author in Blender, render sprite sheets, build a 2D scene.

- A sprite pipeline needs an export step, atlas layout, per-frame animation config and a
  re-bake every time art changes. The GLB path needs none of that — save the model, Godot
  reimports, done.
- Lighting, emissive engine glow and real bank/pitch rotation are nearly free in 3D and
  expensive to fake in sprites.
- Cost is a 3D scene graph, which for a fixed camera is a handful of nodes.
- Revisit if the game ever needs hundreds of on-screen objects, where 2D batching wins.

## 2. Project layout

```
fighter-jet/
├── project.godot
├── scenes/
│   ├── main.tscn                 # root: camera, background, player, game, HUD, sound
│   ├── player/player.tscn
│   ├── enemies/{drone,weaver,diver,gunship,cruiser}.tscn
│   ├── fx/{explosion,muzzle_flash}.tscn
│   └── ui/{touch_joystick,fire_button,roll_button,mute_button,hangar}.tscn
├── scripts/
│   ├── game.gd                   # the run: score, lives, order of a tick, hit decisions, restart
│   ├── enemies.gd, enemy.gd, scout.gd, diver.gd   # pooled ships: shared state, the Scout, the Diver, the pools
│   ├── guns.gd, shot.gd          # the jet's guns, twin shots, the shot pool
│   ├── score_chain.gd            # the chain steps and points, plain data (#38)
│   ├── sound_fx.gd, mute_button.gd  # sound effects, one node listening to signals; the mute button (#39, docs/SOUND.md)
│   ├── crystals.gd, effects.gd   # pick-up pool; burst pool
│   ├── flat_material.gd          # the one plain unlit colour
│   ├── levels.gd, planes.gd, catalog.gd    # what the levels, planes and gear are: data only (docs/LEVELS.md)
│   ├── career.gd, missiles.gd     # the saved balance and planes; the missile pool
│   ├── loadout.gd                # the jet of this run: plane + upgrades, and what they add up to
│   ├── mission.gd, boss.gd       # runs the waves of a level; the eye boss
│   ├── hud.gd                    # score, lives, hint, game over; built in code (M2)
│   ├── build_info.gd             # reads the packed version and build time for the footer (see docs/VERSIONING.md)
│   ├── hangar.gd                 # the screen between two levels; draws, and asks Game
│   ├── touch_joystick.gd, fire_button.gd, roll_button.gd
│   ├── player.gd
│   ├── camera_shake.gd
│   ├── self_test.gd              # debug-only: starts the checks in order, counts them, prints the result, see §9
│   ├── check_flight.gd, check_touch.gd, check_combat.gd, check_mission.gd, check_boss.gd   # debug-only: the core checks
│   ├── check_*.gd                # debug-only: the other checks, one file per topic
│   └── screenshot.gd             # debug-only
├── assets/
│   ├── models/*.glb
│   └── materials/*.tres
└── docs/
```

This is the target layout; folders appear with their milestones. **M2 decision:** the run
lives in a `Game` node in `main.tscn`, not in a `game_state.gd` autoload. A node can be reset
and tested with the scene, it starts and stops with it, and nothing outside the main scene
needs the score yet. If menus or a second scene ever need it, it can become an autoload then.
M2 shots are simple meshes built in code. Drones use the Vesper Scout model
(`assets/enemies/vesper_scout/`, see `docs/ENEMY_VESPER_SCOUT.md`); the other `enemies/` scenes
and models come with M3 and M4.

Naming: Godot convention — **files and folders `snake_case`**, **nodes `PascalCase`**,
**signals `snake_case` past tense** (`enemy_killed`, `run_ended`).

## 3. Scene tree

```
Main (Node3D)
├── Camera3D                    projection=Orthogonal, size=20, keep_aspect=Height, position (0,0,25)
├── WorldEnvironment            Mobile-friendly: flat daylight-blue sky (#6194d1), ambient 0.45, no SSAO/glow in v1
├── Sun (DirectionalLight3D)    rotated (-14°, -14.4°, 0): upper left, 20° off vertical; shadows off
├── CloudFar (MeshInstance3D)   z=-20, scrolls 1.0 u/s
├── CloudNear (MeshInstance3D)  z=-10, scrolls 2.5 u/s
├── Playfield (Node3D)          gameplay parent, z=0
│   └── Player
├── TouchJoystick (CanvasLayer) movement stick on touch screens (Web 1)
├── Game (Node3D)               the run: hits, score, lives, tick order; scripts/game.gd
│   ├── Scout0..23              pooled Scouts (scripts/enemies.gd), each with a `Ship` child (the Vesper Scout scene)
│   ├── Diver0..3               pooled Divers (scripts/enemies.gd), each with its ring and lane
│   ├── Shot0..63, MuzzleFlash0/1   pooled shots and flashes (scripts/guns.gd)
│   ├── Crystal0..3             pooled crystals (scripts/crystals.gd)
│   ├── Burst0..11              pooled hit flashes (scripts/effects.gd)
│   └── Boss                    the eye and its pulses (scripts/boss.gd)
├── FireButton (CanvasLayer)    hold-to-fire button on touch screens (M2)
├── RollButton (CanvasLayer)    barrel roll on touch screens; after FIRE, so it sees a touch first (#47)
├── Hud (CanvasLayer)           score, lives, level, chain, hint, end panels; scripts/hud.gd
├── Hangar (CanvasLayer)        the shop: gear and planes (#46); scripts/hangar.gd
├── SoundFx (Node)              8 voices, listens to Game and Boss; scripts/sound_fx.gd
└── MuteButton (CanvasLayer)    sound on/off; last, so it sees a touch before the stick and FIRE
```

`CameraShake` comes later. **Node order matters twice.** `Game` comes
after `Playfield`, so it reads the player's position after the player has moved in the same
physics frame. `FireButton` comes after `TouchJoystick` because Godot hands input to later
nodes first: the button sees every new touch before the stick, so it can tell a steering
thumb from a firing thumb and leave steering touches alone.

The camera never moves. `CameraShake` is a script on `Camera3D` that offsets a child
`Node3D` pivot, so the orthographic projection and world bounds are unaffected.

World dimensions live in `scripts/playfield.gd`, so the camera, clouds and player agree:

```gdscript
const VIEW_SIZE := Vector2(11.25, 20.0)
const PLAYER_BOUNDS := Rect2(-4.6, -8.7, 9.2, 14.2)   # x, y, width, height
```

**Axes.** Gameplay is on the plane z = 0. **+X is right, +Y is up the screen, +Z points at
the camera.** Godot's 2D examples have Y pointing down, so check any copied snippet.

## 4. Player

`Player` is an `Area3D` at z = 0 with a `SphereShape3D` of radius **0.22** — much smaller
than the visual jet. This is the single most important feel decision in a shmup: the
player must be able to graze a bullet and live.

Movement is direct, not simulated, and lives in [`scripts/player.gd`](../scripts/player.gd):
read the input, ramp the velocity, move, clamp to the bounds, bank.

```gdscript
# +Y is up, so "down" is the negative direction.
var direction := Input.get_vector("move_left", "move_right", "move_down", "move_up")
```

Firing does not live here: `Game` reads `fire` and the touch FIRE button, and fires two
shots from the jet's position every 0.125 s while either is held (see §5 and §7).

The player scene keeps movement, banking and art apart:

```
Player (Area3D)            moves; scripts/player.gd
├── CollisionShape3D       0.22 sphere, never banks
└── BankPivot (Node3D)     rolls around Y
    └── ModelMount         fixed rotation for imported models, see §8
        └── NighthawkVisual  the art; see docs/art/NIGHTHAWK.md and docs/art/PLANES.md
            ├── Airframe     fighter_jet.glb, kept in its imported orientation; show_plane() swaps its mesh
            └── ExhaustGlow  two additive amber halos with a gentle flicker
```

- Debris/`area_entered` on the player only reacts to layers `enemy_bullet` and `enemy`.
- Protection after a hit (1.2 s) lives in `Game`, not the player: it counts down and blinks
  the jet at 10 Hz by toggling `visible`. The player script only moves and banks.
- Banking rolls `BankPivot` around **Y**, the axis the nose points along. Positive drops the
  right wing. (Rotating around Z would spin the jet flat on the screen.) It follows actual
  sideways speed, up to 0.70 rad (about 40°), so the jet levels out against an edge.
- The barrel roll (#47) turns the same pivot once around in 0.5 s, on top of the bank. While it lasts
  `is_rolling()` is true and `Game.is_protected()` counts no hit; `Game` still decides everything.
- `configure(speed, roll_wait)` sets the jet's numbers for a level. The player knows nothing about
  planes or upgrades, and neither does `Guns` (`configure` there takes the interval, the muzzles and
  the twin time).
- Planned: the pitch dips 0.1 rad while firing. Not in M2; it waits for the M3 feel pass.

## 5. Collision layers

Fixed, documented in one place so nothing collides by accident.

| Bit | Layer | Collides with |
|---|---|---|
| 1 | `player` | — (nothing detects the player itself) |
| 2 | `player_bullet` | `enemy` |
| 3 | `enemy` | `player`, `player_bullet` |
| 4 | `enemy_bullet` | `player` |
| 5 | `fx` | — |

The table is the plan for M3. **M2 decision: no physics areas for shots and drones.** `Game`
checks hits itself, once per physics frame, with plain circle tests on the z = 0 plane:

- a shot hits a drone when the segment it travelled this frame passes within
  `Guns.SHOT_RADIUS + Scout.RADIUS` (0.12 + 0.55) of the drone's centre. Checking the whole segment
  means a fast shot cannot skip over a drone between two frames, even at a low frame rate;
- the jet touches a drone when their centres are closer than `Scout.RADIUS` plus the jet's
  0.22 radius, read from its `CollisionShape3D`.

Why: every object here is a circle on one plane, a few dozen at most, so this is cheaper than
`Area3D` signals on a phone, deterministic in the self-test, and keeps "who scores, who loses
a life" in one function. The player keeps its collision layer and shape, so M3 can still move
enemy bullets to areas if their shapes stop being circles. `Game` is the one place that changes
score and lives, and it tells the HUD through signals (`score_changed`, `lives_changed`,
`player_hit`, `run_ended`, `run_started`).

## 6. Spawning, waves, and pooling

**Levels are data in one script.** `scripts/levels.gd` holds the waves, the enemy speed and the boss
numbers of every level (#45). `scripts/mission.gd` (a `RefCounted`, no nodes) runs the waves it is
given and says when and where a ship appears; `Game` launches it from the `Enemies` pools.
[MISSION.md](MISSION.md) and [LEVELS.md](LEVELS.md) list them. A script and not resource files: a
level is a short table that reads and compares well in one place, and the self-test checks all of it.

**A run is a loop of levels.** `Game` has the states `PLAYING`, `HANGAR`, `GAME_OVER` and `VICTORY`.
`_begin_level(n)` is the one place that sets up a level: clean sky, the jet's numbers from the
`Loadout`, the pace, the boss, the waves. The hangar screen never changes the run itself; it calls
`buy_gear`, `buy_plane`, `choose_plane` and `take_off`, which refuse what is not allowed, and redraws on
`loadout_changed`. The pools, the scene and its nodes are the same ones in every level, so a new level
costs no memory and loads nothing.

**Bullets are pooled**: 64 player + 128 enemy preallocated up front, recycled on a hit or
when leaving bounds. M2 builds the 64 player shots, 24 drones, 12 hit flashes and 2 muzzle
flashes when `Game` starts; a run never adds or frees a node, and the self-test checks that.
A free slot is simply a hidden node. If every slot is busy, the gun skips that shot or the
spawner skips that drone instead of growing the pool. `scripts/boss.gd` owns the eye boss and its 12-pulse pool; the crystal
pool holds 4. See [MISSION.md](MISSION.md). Rationale is not micro-optimisation — it removes
allocation spikes and, more importantly, makes bullet lifetime a single explicit code
path instead of scattered `queue_free()` calls.

## 7. Input map

Defined in `project.godot`, never read raw keys in gameplay code (so gamepad and remap
support come free):

| Action | Bindings | Added in |
|---|---|---|
| `move_left/right/up/down` | `A`/`D`/`W`/`S`, arrow keys, left stick, D-pad | M1 |
| `fire` | `Space`, `A`, `RT` | M2 |
| `restart` | `R`, `Enter`, `Start` | M2 |
| `roll` | `E`, `X`, `B`, `RB` | #47 |
| `mute` | `M` | M3 |
| `pause` | `Escape`, `P`, `Start` | #62 |
| `hangar` | `H`, `Y` | #46 |
| `storm` | `T`, `X` (gamepad button 2) | #78 |

`Input.get_vector()` handles deadzones and normalisation for both stick and keys — no
per-device branching anywhere.

**Touch (Web 1)** is not an input action. `scripts/touch_joystick.gd` (in
`scenes/ui/touch_joystick.tscn`) turns one finger into a vector in the same convention as
`Input.get_vector()`, and `player.gd` uses it while a finger holds the stick, so speed, bounds
and bank stay in one place. The stick's middle is set where the finger lands and follows the
finger past full travel (#57); `TouchJoystick.direction_for_offset()` and `strength_for()` hold
the deadzone and speed curve, and `--stick-probe` (`?stick-probe` on the web) prints and draws what
the stick reads. In a browser the page keeps the whole view inside the safe area;
native phone builds add the system inset instead. The self-test drives it with synthetic
touches.

**Firing by touch (M2).** `scripts/fire_button.gd` draws a FIRE button mirrored from the stick
in the lower-right corner. Any finger that is not steering fires while it is down, so the
right thumb can rest anywhere on the right side, not only on the button. Each finger is
tracked by its index, so steering and firing work at the same time; lifting, a cancelled
touch, the window losing focus, or the page being hidden lets go of fire.

**No mouse fire.** The left mouse button is not bound to `fire`. On touch screens the browser
turns taps into mouse clicks, and those would fire from the steering thumb. A desktop player
uses `Space` or a gamepad.

**Rolling by touch (#47).** `scripts/roll_button.gd` draws a ROLL button above FIRE. One press is one
roll; the newest finger on it counts. A finger on ROLL does not fire.

**The hangar (#46).** The menu is one `Control` that draws its tiles and works by mouse, touch, keys
and gamepad. It only takes a press that begins after it opened, and none for 0.35 s after opening or
a sale, so a thumb still on FIRE buys nothing. `Game` sells and saves through `Career`.

**Restart.** After game over, `restart` starts a new run at once. `fire` or a tap also
restarts, but only after 0.7 s, so a player still holding fire when the last life goes does
not skip the game over screen by accident.

## 8. Blender → Godot asset pipeline

Authoring happens in Blender 4.5 LTS through the MCP addon (`execute_blender_code`), so
assets are **scripted and regenerable**, not one-off manual work.

### Modeling conventions (must hold, or assets arrive wrong)

| Convention | Value | Why |
|---|---|---|
| Scale | 1 Blender unit = 1 m, `scale = (1,1,1)` applied | Godot imports 1:1 |
| Orientation | **nose toward −Y in Blender** | `export_yup` maps Blender −Y to Godot **+Z**, and Blender +Z (top) to Godot +Y. `ModelMount` expects exactly this, see below |
| Origin | centre of mass, `location = (0,0,0)` | rotation and collision are authored relative to centre |
| Shading | flat / auto-smooth at 30° | matches the faceted art direction |
| Materials | flat vertex colour, plus optional glazing and unshaded glow surfaces | no textures in v1; the Nighthawk uses 3 surfaces (paint, glazing, exhaust) |
| Naming | `fighter_jet`, `drone`, `weaver`, … (matches the scene name) | predictable import paths |

### Export

```python
win = bpy.context.window or bpy.context.window_manager.windows[0]
with bpy.context.temp_override(window=win, scene=bpy.context.scene,
                               view_layer=bpy.context.view_layer,
                               object=obj, active_object=obj, selected_objects=[obj]):
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB',
                              use_selection=True, export_apply=True, export_yup=True)
```

Two traps that will otherwise eat an afternoon: the addon refuses
`bpy.ops.wm.read_factory_settings()` (use `read_homefile(use_empty=True)`), and it runs
code inside a `temp_override` where `bpy.context.active_object` does not exist — the glTF
exporter itself calls that, hence the explicit override above.

### Mounting a model in the game

An imported ship arrives with its nose toward +Z and its top toward +Y. On screen the nose
must point to +Y and the top to +Z, at the camera. A fixed `ModelMount` node does this, so
models need no per-ship correction:

```
ModelMount.transform = Transform3D(-1, 0, 0,  0, 0, 1,  0, 1, 0,  0, 0, 0)
```

To swap the player art, replace the scene under `Player/BankPivot/ModelMount`. Nothing else
changes. Use the `.glb` itself, or a scene that keeps the imported orientation; a scene that
brings its own turn would be rotated twice. `--selftest` checks the mount, the 1.6-unit
wingspan, the centring, that the model lies flat with its nose up the screen, the triangle
budget, the material surfaces, that the canopy faces the camera (so an upside-down model
fails), that the tail stays on screen at the bottom edge, and that each exhaust halo sits
on its own slot. The model's sideways axis is mirrored under `ModelMount`, so check
left and right in player space, not model space.

### Import in Godot

Drop `.glb` into `assets/models/`. Godot writes an `.import` alongside it. Keep defaults;
disable `Meshes > Ensure Tangents` (nothing uses normal maps), leave LOD generation off.

**Collision is not exported from Blender.** Shapes are added in the Godot scenes (a sphere
for the player, a capsule for enemies). Hand-authored convex hulls from Blender are
needless precision for a game whose collisions are circles.

## 9. Verification without a mouse

The project ships two debug-only entry points, gated on user arguments so release builds
are unaffected. Both are the cheapest way to prove a change works in a headless shell.

```bash
G="C:/Users/pullm/Apps/Godot/Godot_v4.7.2-stable_win64_console.exe"

# everything GitHub runs: import, then self-test, failing on any printed error
bash tools/check.sh

# parse + import check, no window
"$G" --headless --path . --import

# drives the real scene with simulated input and checks the result
"$G" --headless --path . -- --selftest

# only the Storm Run's checks (#78 to #81), a few minutes, only its two bosses (#80), or only
# the natural third gate (#83); --max-fps 8 draws as few frames as a slow browser does (#82)
"$G" --headless --path . -- --selftest --only=storm
"$G" --headless --path . -- --selftest --only=bosses
"$G" --headless --path . -- --selftest --only=gates
"$G" --headless --path . --max-fps 8 -- --selftest --only=storm

# saves one frame as a PNG and exits; needs a window, so not --headless
"$G" --path . -- --shot=C:/Users/me/Desktop/shot.png
```

`--only=storm`, `--only=bosses` and `--only=gates` are for whoever works on the Storm Run. `check.sh`, GitHub and a
release check always run everything.

**One owner per role (#34).** `Game` keeps the run state, the score, the lives, the order of one tick
(written at the top of `game.gd`) and every decision between parts. The parts are plain
`RefCounted` objects that build their pooled nodes as children of `Game` (so the scene tree, the
node count and the node names are what they were) and never call back into it:

| Part | Owns | Reports to `Game` by |
|---|---|---|
| `Enemies` (`enemies.gd`) with `Enemy`, `Scout` and `Diver` | the ship pools, each ship's look, hit circle, points, launch and motion | return values; `Game` loops over `ships` |
| `Guns` (`guns.gd`) with `Shot` | the shot pool, rhythm, twin shots and their timer, muzzle flashes | `twin_changed`; `Game` loops over `shots` |
| `Crystals` (`crystals.gd`) | the crystal pool, drop, fall, pick-up circle | `collect()` returns how many were taken |
| `Effects` (`effects.gd`) | the burst pool | nothing (pure looks) |
| `Mission`, `Boss` | the waves; the eye and its pulses | signals |

A shared ship type exists because there are two kinds of ship (Scout and Diver); nothing else has
a base class. Anything that moves keeps `from`, where it was at the start of the tick, and
`Game.sweep_hits` is the one swept test. `Playfield` owns the top and bottom lines of the field, and
`Scout` owns its radius, so nothing has to be kept equal by hand.

Each milestone extends the self-test with the behaviour it adds. `scripts/self_test.gd` is only the runner:
the start, the order of the checks, the helpers they share and the result. The checks are in
`scripts/check_*.gd`, one file per topic: `check_flight.gd` (the jet), `check_touch.gd` (the stick),
`check_combat.gd` (firing, hits, crystals), `check_mission.gd` (the waves), `check_boss.gd` (the first boss),
and one for each feature since. M2 added firing
(rate, muzzles, pool bounds, recycling), kills scored once, misses, escapes, contact and
protection, game over, every restart path, touch steering and firing together, focus loss,
and the whole mission. Most checks stop the mission and place their ships
themselves, so their results never depend on a wave.

The self-test cannot see a real browser. `tools/play_check.cjs` plays the release web build
the way a person does, through key presses or page-level touches, and reads the `RUN ...`
lines the game prints (`RUN start`, `RUN kill score=N`, `RUN hit lives=N`, `RUN over score=N`).
`tools/mission_check.cjs` flies on through the boss and the hangar into level 2. [WEB.md](WEB.md) shows
how to run them.

Most of a self-test run is flying: every level unarmed and one whole run. It goes at four times the
real speed. The whole run took about 14 minutes before the Storm Run; its checks (#78 to #81) add about 4
(`--only=storm` measures them alone). All of `tools/check.sh`, with the import and the rollback
check, took 23 minutes 41 seconds on a four-core Windows machine.

**The Storm Run's parts (#78 to #81).** Its ships (`Skimmer`, `Beacon`), its gates (`StormGates`), the
boss hulls of the Breakwater and the Tempest and its menu are built the first time the
Storm Run menu opens (`Game._ensure_storm_parts`), never in a run and never in a campaign that
does not open it, so the campaign's node count and the budget of `check_boss.gd` are unchanged.
`StormRun` is the data, `Loaners` the two jets (read through `Planes.stats`), and `Game.storm` is
`practice` plus one flag, so nothing of it reaches a save. [STORM_RUN.md](STORM_RUN.md) has the rest.

`--selftest` must print a single `SELFTEST ... -> PASS` line and exit 0. Anything else is
a failure. This is the gate for every milestone in the roadmap, and it is why the
project keeps a debug harness from M1 rather than adding tests later.

Planned for M3: `-- --wave=N` to jump straight to a wave, and `-- --seed=N` for a
reproducible spawn pattern while tuning.

## 10. Performance budget (Intel HD 520, 720 × 1280)

| Metric | Budget |
|---|---|
| Frame time | ≤ 16.6 ms sustained (60 fps), measured with Godot's own monitor |
| Draw calls | < 150 |
| Total triangles on screen | < 150 k |
| Live nodes | < 560 |
| Lights | 1 directional, shadows **off** (engine glow is additive halos, not lights) |
| Post-processing | none in v1 (glow and bloom are the first things to add if there is budget) |

Practical consequences: no shadow maps (fake contact shadow under the player), no SSAO,
no glow in v1, at most three surfaces per ship so instancing stays cheap.

## 11. Running and shipping

**Run from the editor** on either machine — this is the primary loop for a solo project:

```bash
"C:/Users/pullm/Apps/Godot/Godot_v4.7.2-stable_win64.exe" --path "C:/Users/pullm/code/personal/fighter-jet"
```

**Windows build:** install export templates once (`Editor → Manage Export Templates`,
~1.3 GB), then `Project → Export → Windows Desktop` → single `.exe`.

**macOS build:** open the same project in Godot on the MacBook and run or export there.
Godot can emit an unsigned `.app` from Windows, but Gatekeeper on the Mac will refuse it
without an override; signed and notarised distribution requires macOS plus an Apple
Developer ID. For playing locally, running from the editor on the Mac is the path of
least resistance.

**Browser build:** `bash tools/build_web.sh` writes the site to `build/web/`; see [WEB.md](WEB.md).

`export_presets.cfg` is tracked. It holds only the Web preset, with no local paths or
passwords (Godot keeps export passwords in `.godot/export_credentials.cfg`, which is ignored).
