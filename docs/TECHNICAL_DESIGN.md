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
│   ├── main.tscn                 # root: camera, background, player, spawner, HUD
│   ├── player/player.tscn
│   ├── enemies/{drone,weaver,diver,gunship,cruiser}.tscn
│   ├── fx/{explosion,muzzle_flash}.tscn
│   └── ui/{hud,run_summary}.tscn
├── scripts/
│   ├── game_state.gd             # autoload: score, lives, wave, signals
│   ├── player.gd
│   ├── enemy_base.gd             # shared HP / death / scoring
│   ├── enemies/{drone,weaver,diver,gunship,cruiser}.gd
│   ├── bullet_pool.gd
│   ├── wave_director.gd
│   ├── camera_shake.gd
│   └── self_test.gd              # debug-only, see §9
├── resources/
│   ├── enemies/*.tres            # EnemyStats
│   └── waves/*.tres              # WaveDef
├── assets/
│   ├── models/*.glb
│   └── materials/*.tres
└── docs/
```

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
│   ├── Player
│   ├── Enemies                 spawned at runtime
│   └── Bullets                 pooled children
├── WaveDirector (Node)
└── HUD (CanvasLayer)
```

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

Firing joins this function in M2:

```gdscript
if Input.is_action_pressed("fire") and _fire_cooldown <= 0.0:
    _fire(); _fire_cooldown = 1.0 / FIRE_RATE
_fire_cooldown -= delta
```

The player scene keeps movement, banking and art apart:

```
Player (Area3D)            moves; scripts/player.gd
├── CollisionShape3D       0.22 sphere, never banks
└── BankPivot (Node3D)     rolls around Y
    └── ModelMount         fixed rotation for imported models, see §8
        └── NighthawkVisual  the F-117A art; see docs/art/NIGHTHAWK.md
            ├── Airframe     fighter_jet.glb, kept in its imported orientation
            └── ExhaustGlow  two additive amber halos with a gentle flicker
```

- Debris/`area_entered` on the player only reacts to layers `enemy_bullet` and `enemy`.
- Invulnerability is a bool plus a `Timer`; the flicker is `visible = fmod(t*20,2) < 1`.
- Banking rolls `BankPivot` around **Y**, the axis the nose points along. Positive drops the
  right wing. (Rotating around Z would spin the jet flat on the screen.) It follows actual
  sideways speed, up to 0.70 rad (about 40°), so the jet levels out against an edge.
- From M2, the pitch dips 0.1 rad while firing.

## 5. Collision layers

Fixed, documented in one place so nothing collides by accident.

| Bit | Layer | Collides with |
|---|---|---|
| 1 | `player` | — (nothing detects the player itself) |
| 2 | `player_bullet` | `enemy` |
| 3 | `enemy` | `player`, `player_bullet` |
| 4 | `enemy_bullet` | `player` |
| 5 | `fx` | — |

Every bullet and enemy is an `Area3D`. On overlap the **bullet** is the one that frees
itself (single direction of responsibility); the enemy takes damage and emits
`enemy_killed(type, points)` if HP reaches zero. `GameState` adds the score in response,
so score logic lives in exactly one place.

## 6. Spawning, waves, and pooling

**Waves are resources**, so tuning never touches code:

```gdscript
class_name WaveDef extends Resource
@export var entries: Array[WaveEntry]    # type, count, x, delay, spacing
@export var is_boss: bool
```

`WaveDirector` walks the entry list with a `Timer`, spawns from the matching scene, and
emits `wave_cleared` when `get_tree().get_nodes_in_group("enemies")` is empty.

**Bullets are pooled**: 64 player + 128 enemy preallocated up front, recycled on
`area_entered` or when leaving bounds. Rationale is not micro-optimisation — it removes
allocation spikes and, more importantly, makes bullet lifetime a single explicit code
path instead of scattered `queue_free()` calls.

## 7. Input map

Defined in `project.godot`, never read raw keys in gameplay code (so gamepad and remap
support come free):

| Action | Bindings | Added in |
|---|---|---|
| `move_left/right/up/down` | `A`/`D`/`W`/`S`, arrow keys, left stick, D-pad | M1 |
| `fire` | `Space`, left mouse button, `RT`, `A` | M2 |
| `restart` | `R`, `Start` | M3 |
| `pause` | `Escape`, `Start` (hold) | M5 |

`Input.get_vector()` handles deadzones and normalisation for both stick and keys — no
per-device branching anywhere.

**Touch (Web 1)** is not an input action. `scripts/touch_joystick.gd` (in
`scenes/ui/touch_joystick.tscn`) turns one finger into a vector in the same convention as
`Input.get_vector()`, and `player.gd` uses it while a finger holds the stick, so speed, bounds
and bank stay in one place. In a browser the page keeps the whole view inside the safe area;
native phone builds add the system inset instead. The self-test drives it with synthetic
touches.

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

# saves one frame as a PNG and exits; needs a window, so not --headless
"$G" --path . -- --shot=C:/Users/me/Desktop/shot.png
```

Each milestone extends `scripts/self_test.gd` with the behaviour it adds. From M2 that means
spawning enemies, firing, scoring and cleanup.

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
| Live nodes | < 400 |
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
