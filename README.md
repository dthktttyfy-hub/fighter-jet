# FIGHTER JET

A top-down arcade shooter. One jet, four directions of movement, escalating waves of
simple enemies. Galaga's shape, but rendered in 3D with real lighting instead of sprites.

> **Status: M1, a jet that flies.** You can fly an F-117A Nighthawk over scrolling clouds.
> Shooting and enemies come next; see [ROADMAP.md](docs/ROADMAP.md) for the build order.

## Play it

On the Windows laptop, double-click `play.cmd`. Fly with `WASD`, the arrow keys or a gamepad,
and close the window to quit.

On another machine, install [Godot 4.7.2](https://godotengine.org/download/archive/4.7.2-stable/),
import `project.godot` and press F5.

## Work on it

Start with [CONTRIBUTING.md](CONTRIBUTING.md). Before each push, run `bash tools/check.sh`.

## The game in one paragraph

You fly a fighter jet over a scrolling cloud deck. Enemies enter from the top in scripted
waves: drones that fly straight, weavers that snake downward, divers that lock on and
plunge, gunships that shoot back, and a cruiser that anchors the end of every sector.
You move on a fixed 2D plane, fire forward, and try not to get hit. Three lives, no saves,
no upgrades — a run lasts three to five minutes and the score is the only thing you keep.

## Controls

Movement works today. The other actions arrive with their milestones.

| Action | Keyboard | Gamepad |
|---|---|---|
| Move | `WASD` / arrow keys | Left stick / D-pad |
| Fire (hold) | `Space` or left mouse | `RT` / `A` |
| Restart | `R` | `Start` |
| Pause | `Esc` | `Start` (hold) |

## Documentation

| Document | What it decides |
|---|---|
| [CONTRIBUTING.md](CONTRIBUTING.md) | How work moves from issue to merge, and how to test it |
| [docs/GAME_DESIGN.md](docs/GAME_DESIGN.md) | Core loop, player, the five enemy types, waves, scoring, game feel, asset manifest, non-goals |
| [docs/TECHNICAL_DESIGN.md](docs/TECHNICAL_DESIGN.md) | Engine and renderer choice, scene tree, collision layers, pooling, input map, Blender→Godot asset pipeline, export |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Milestones M0–M6 with acceptance criteria |

## Repository layout

`resources/`, `assets/` and some scene folders appear as their milestones add them.

```
fighter-jet/
├── project.godot
├── scenes/          main, player, enemies/, fx/, ui/
├── scripts/         gameplay code and the self-test
├── tools/           check.sh, the checks GitHub also runs
├── resources/       enemy stats + wave definitions as .tres
├── assets/models/   .glb exported from Blender
├── assets/materials/
└── docs/            this design set
```

## Local toolchain on this machine

| Tool | Path |
|---|---|
| Godot 4.7.2 | `C:\Users\pullm\Apps\Godot\Godot_v4.7.2-stable_win64.exe` |
| Blender 4.5.10 LTS | `C:\Users\pullm\Apps\Blender\blender-4.5.10-windows-x64\blender.exe` |
| Blender MCP addon | `%APPDATA%\Blender Foundation\Blender\4.5\scripts\addons\blender_mcp.py` (socket 9876) |

Blender 4.5 LTS rather than 5.x: this laptop's GPU is Intel HD 520 (Skylake), below the
Kaby Lake minimum that Blender 5.x requires.

## License

Not chosen yet.
