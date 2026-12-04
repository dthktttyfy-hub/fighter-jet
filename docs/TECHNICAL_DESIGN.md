# Technical Design — FIGHTER JET

## 1. Engine and renderer

| Decision | Choice | Reasoning |
|---|---|---|
| Engine | **Godot 4.7.2** | Text-based scenes and GDScript (diffable, scriptable, agent-friendly), 173 MB, exports Windows and macOS from one project, no license or account |
| Renderer | **Mobile** (`rendering/renderer/rendering_method = "mobile"`) | Vulkan 1.3 confirmed working on this laptop's Intel HD 520; visually identical to Forward+ for this art, with a much cheaper frame |
| View | **3D scene, orthographic top-down camera** | Blender assets are used directly with no bake step; lighting and emissive materials do the "nicer graphics" work for free; banking and explosions are real 3D |
| Resolution | 720 × 1280 portrait, stretch **viewport + keep aspect** | Fixed render target means world bounds never change with window size — gameplay stays fair at any window shape |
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
├── WorldEnvironment            Mobile-friendly: flat navy sky, ambient 0.35, no SSAO/glow in v1
├── Sun (DirectionalLight3D)    rotated (-50°, -30°, 0), shadows off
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

Playfield world bounds, matching the design doc:

```gdscript
const BOUNDS := Rect2(-4.6, -9.2, 9.2, 14.7)   # x, y, width, height
```

## 4. Player

`Player` is an `Area3D` at z = 0 with a `SphereShape3D` of radius **0.22** — much smaller
than the visual jet. This is the single most important feel decision in a shmup: the
player must be able to graze a bullet and live.

```gdscript
# scripts/player.gd — movement is direct, not simulated
func _physics_process(delta: float) -> void:
    var dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
    velocity = velocity.move_toward(dir * SPEED, ACCEL * delta)
    global_position += velocity * delta
    global_position.x = clampf(global_position.x, BOUNDS.position.x, BOUNDS.end.x)
    global_position.y = clampf(global_position.y, BOUNDS.position.y, BOUNDS.end.y)
    _apply_cosmetic_tilt(dir, delta)
    if Input.is_action_pressed("fire") and _fire_cooldown <= 0.0:
        _fire(); _fire_cooldown = 1.0 / FIRE_RATE
    _fire_cooldown -= delta
```

- Debris/`area_entered` on the player only reacts to layers `enemy_bullet` and `enemy`.
- Invulnerability is a bool plus a `Timer`; the flicker is `visible = fmod(t*20,2) < 1`.
- Banking: `rotation.z = lerp(rotation.z, -dir.x * 0.45, 8*delta)`; pitch dips 0.1 rad while firing.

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

| Action | Bindings |
|---|---|
| `move_left/right/up/down` | `A`/`D`/`W`/`S`, arrow keys, left stick, D-pad |
| `fire` | `Space`, left mouse button, `RT`, `A` |
| `restart` | `R`, `Start` |
| `pause` | `Escape`, `Start` (hold) |

`Input.get_vector()` handles deadzones and normalisation for both stick and keys — no
per-device branching anywhere.

## 8. Blender → Godot asset pipeline

Authoring happens in Blender 4.5 LTS through the MCP addon (`execute_blender_code`), so
assets are **scripted and regenerable**, not one-off manual work.

### Modeling conventions (must hold, or assets arrive wrong)

| Convention | Value | Why |
|---|---|---|
| Scale | 1 Blender unit = 1 m, `scale = (1,1,1)` applied | Godot imports 1:1 |
| Orientation | **nose toward −Y in Blender** | `export_yup` maps Blender −Y to Godot −Z, which is "forward" for `Node3D` |
| Origin | centre of mass, `location = (0,0,0)` | rotation and collision are authored relative to centre |
| Shading | flat / auto-smooth at 30° | matches the faceted art direction |
| Materials | one per object, flat base colour + optional emission | no textures in v1 |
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

# parse + import check, no window
"$G" --headless --path . --import

# scripted smoke test: spawns every enemy type, fires, asserts scoring and cleanup
"$G" --path . -- --selftest

# renders one frame to a PNG and exits — the visual regression check
"$G" --path . -- --shot
```

`--selftest` must print a single `SELFTEST ... -> PASS` line and exit 0. Anything else is
a failure. This is the gate for every milestone in the roadmap, and it is why the
project keeps a debug harness from M1 rather than adding tests later.

Also supported: `-- --wave=N` to jump straight to a wave, and `-- --seed=N` for a
reproducible spawn pattern while tuning.

## 10. Performance budget (Intel HD 520, 720 × 1280)

| Metric | Budget |
|---|---|
| Frame time | ≤ 16.6 ms sustained (60 fps), measured with Godot's own monitor |
| Draw calls | < 150 |
| Total triangles on screen | < 150 k |
| Live nodes | < 400 |
| Lights | 1 directional, shadows **off** |
| Post-processing | none in v1 (glow and bloom are the first things to add if there is budget) |

Practical consequences: no shadow maps (fake contact shadow under the player), no SSAO,
no glow in v1, one material per ship so instancing stays cheap.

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

`export_presets.cfg` is gitignored — presets are per-machine and contain local paths.
