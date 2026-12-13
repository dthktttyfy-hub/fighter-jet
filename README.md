# FIGHTER JET

A top-down arcade shooter. One jet, four directions of movement, escalating waves of
simple enemies. Galaga's shape, but rendered in 3D with real lighting instead of sprites.

> **Status: M1, a jet that flies.** You can fly an F-117A Nighthawk over scrolling clouds.
> Shooting and enemies come next; see [ROADMAP.md](docs/ROADMAP.md) for the build order.
> The **Web 1** milestone, in progress, makes the same game playable in a browser, including
> Safari on iPhone.

## Play it

On the Windows laptop, double-click `play.cmd`. Fly with `WASD`, the arrow keys or a gamepad,
and close the window to quit.

On another machine, install [Godot 4.7.2](https://godotengine.org/download/archive/4.7.2-stable/),
import `project.godot` and press F5.

**In a browser or on an iPhone:** a **review build** is at
<https://web1-review.nighthawk-flight.pages.dev>. It is for testing Web 1 before merging, not a
release, and it can change; [docs/HOSTING.md](docs/HOSTING.md) says what it holds. The main
public address comes after the owner approves a release. To run it yourself, build with
`bash tools/build_web.sh` and serve `build/web/`; [docs/WEB.md](docs/WEB.md) has the steps and
the browser tests. On a phone, steer with the touch stick (see [Controls](#controls)).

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

| Action | Keyboard | Gamepad | Touch (phones) |
|---|---|---|---|
| Move | `WASD` / arrow keys | Left stick / D-pad | Drag the stick in the lower-left corner |
| Fire (hold) | `Space` or left mouse | `RT` / `A` | Not designed yet |
| Restart | `R` | `Start` | Not designed yet |
| Pause | `Esc` | `Start` (hold) | Not designed yet |

**Touch stick.** Put your thumb on or near the circle in the lower-left corner and slide it:
the jet flies the way you push, faster the further you push, and at full speed once the knob
reaches the edge of the ring. Lift your thumb and the jet stops. Only the first finger on the
stick steers; a second finger is ignored. Switching apps or tabs, or an incoming call, also lets
go of the stick. The stick appears on touch screens; on a desktop, run
`"$GODOT" --path . -- --touch-ui` to see it (it needs a touch screen to drag, not a mouse).
[docs/art/touch-layout.png](docs/art/touch-layout.png) shows the layout.

## Documentation

| Document | What it decides |
|---|---|
| [CONTRIBUTING.md](CONTRIBUTING.md) | How work moves from issue to merge, and how to test it |
| [docs/GAME_DESIGN.md](docs/GAME_DESIGN.md) | Core loop, player, the five enemy types, waves, scoring, game feel, asset manifest, non-goals |
| [docs/TECHNICAL_DESIGN.md](docs/TECHNICAL_DESIGN.md) | Engine and renderer choice, scene tree, collision layers, pooling, input map, Blender→Godot asset pipeline, export |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Milestones M0–M6 and Web 1 with acceptance criteria |
| [docs/WEB.md](docs/WEB.md) | The browser version: how to build it, test it and what a web host must do |
| [docs/HOSTING.md](docs/HOSTING.md) | Where the browser version is hosted, and how to upload a tested build |

## Repository layout

`resources/`, `assets/` and some scene folders appear as their milestones add them.

```
fighter-jet/
├── project.godot
├── scenes/          main, player, enemies/, fx/, ui/
├── scripts/         gameplay code and the self-test
├── tools/           check.sh, the checks GitHub also runs; build_web.sh and web_check.cjs
├── web/             shell.html, the page that hosts the browser version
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
