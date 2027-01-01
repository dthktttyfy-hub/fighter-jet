# FIGHTER JET

A top-down arcade shooter. One jet, four directions of movement, escalating waves of
simple enemies. Galaga's shape, but rendered in 3D with real lighting instead of sprites.

> **Status: five levels, a credit shop, five planes and the Storm Run.** Fly an F-117A Nighthawk over scrolling clouds
> through waves of Vesper Scouts and Divers, grab the crystal a marked carrier drops for twin shots,
> barrel roll past danger and beat the alien eye boss. Then spend the credits it pays on gear in the hangar, save up
> for the Raptor, the Spirit, the Kestrel or the SR-71 Blackbird, and fly the next, harder level. Three lives, five levels, then replay. See
> [docs/LEVELS.md](docs/LEVELS.md) and [docs/MISSION.md](docs/MISSION.md). The Storm Run is a free
> extra mode with two loaner jets, two new ships and two new bosses: [docs/STORM_RUN.md](docs/STORM_RUN.md).
> The larger plan in
> [ROADMAP.md](docs/ROADMAP.md) is still ahead. The game also plays in a browser, including
> Safari on iPhone (Web 1).

## Play it

On the Windows laptop, double-click `play.cmd`. Fly with `WASD`, the arrow keys or a gamepad,
hold `Space` (or the gamepad's `A`) to fire, and close the window to quit.

On another machine, install [Godot 4.7.2](https://godotengine.org/download/archive/4.7.2-stable/),
import `project.godot` and press F5.

**[Play Fighter Jet in your browser](https://nighthawk-flight.pages.dev/)**. On iPhone,
drag the lower-left stick to steer, hold FIRE with your right thumb and tap ROLL to slip past
danger. On a keyboard, steer with WASD or the arrows, hold Space to fire and press E to roll.
After losing all three lives, tap the game-over screen or press R to start again.

[Web build instructions](docs/WEB.md) · [Hosting and release verification](docs/HOSTING.md)

## Work on it

Start with [CONTRIBUTING.md](CONTRIBUTING.md). Before each push, run `bash tools/check.sh`.

## The game in one paragraph

You fly a fighter jet over a scrolling cloud deck. Enemies enter from the top in scripted
waves: drones that fly straight, weavers that snake downward, divers that lock on and
plunge, gunships that shoot back, and a cruiser that anchors the end of every sector.
You move on a fixed 2D plane, fire forward, and try not to get hit. Three lives and no saves: the
jet grows from level to level, and your credits and planes are kept between runs.

## Controls

| Action | Keyboard | Gamepad | Touch (phones) |
|---|---|---|---|
| Move | `WASD` / arrow keys | Left stick / D-pad | Drag the stick in the lower-left corner |
| Fire (hold) | `Space` | `A` / `RT` | Hold the FIRE button, or any spot not on the stick |
| Barrel roll (nothing can hit you for half a second) | `E` or `X` | `B` / `RB` | Tap ROLL, above FIRE |
| In the hangar | Arrows to choose, `Space` or `Enter` to press | Stick or D-pad, `A` | Tap a tile, then BUY or EQUIP |
| Open the hangar (start and end of a run) | `H` | `Y` | Tap CHANGE PLANE or HANGAR |
| Open the Storm Run (start of a run only) | `T` | `X` | Tap STORM RUN (under CONTROLS) |
| Restart after game over | `R` or `Enter` (at once), `Space` (after 0.7 s) | `Start` (at once), `A` (after 0.7 s) | Tap (after 0.7 s) |
| Pause, then resume | `Esc` or `P`; `Enter` resumes | `Start` | Tap the pause icon under the sound button, then RESUME |

The mouse does not fire: on a phone, taps also arrive as clicks, and they would fire from the
steering thumb.

**How a run goes.** Three waves of Scouts arrive in formations, with a short breather after
each. A shot that hits a Scout pays 10 CR (credits). The Scout with the gold ring drops a crystal when shot;
fly into it for 8 s of twin shots. After wave 3 the alien eye boss arrives: dodge its pulse fan
through the green gap, then shoot the eye while it is open. A Scout or pulse that touches the jet
costs a life; the jet then blinks for just over a second. Beating the boss opens the hangar: spend CR on
gear for this run (bigger guns, missiles, a shield) or on planes you keep: Raptor, Spirit and the
SR-71 Blackbird. Each of the five levels is faster and fuller than the last. The
fifth boss shows MISSION COMPLETE; losing the last life shows what the run earned and
your balance. A new run starts without gear. Details: [docs/LEVELS.md](docs/LEVELS.md) and
[docs/MISSION.md](docs/MISSION.md).
[docs/art/combat-21.jpg](docs/art/combat-21.jpg) shows a fight on desktop, on a phone, and the
game over panel.

**Pause.** The flight also pauses by itself when the window or tab loses focus. Nothing moves and
nothing sounds until you press Resume; three beats follow with the field in view. Held controls
are let go, so press again to steer and fire.

**Between levels.** The hangar shows the next boss, its main threat and how to answer it; tap the
card for a diagram. Wave 2 of levels 2 to 5 has two layouts that swap when you fly the level again.
Each level has its own landscape.

**Boss practice.** PRACTICE, under CHANGE PLANE, replays any boss you have met with three lives,
your plane and no bought gear. It earns and costs nothing.

**Storm Run.** STORM RUN, under CONTROLS in the first seconds of a run (`T` on a keyboard, `X` on a
gamepad), is a free extra mode: pick one of two loaner jets (the agile Dart or the slow, wide
Bastion, which are not planes you can buy or keep), fly two short waves of Skimmers and Beacons
through green gates that earn a shield, and beat the Breakwater and then the Tempest with three
lives. It pays no credits, unlocks nothing and saves nothing. See [docs/STORM_RUN.md](docs/STORM_RUN.md).

The full player guide, with every control, the boss cards and what is saved, is
[docs/PLAYING.md](docs/PLAYING.md).

**Touch fire.** Hold the yellow FIRE button in the lower-right corner with your right thumb
while you steer with the left. Any finger that is not on the stick fires, so you do not need
to hit the button exactly. Lifting the thumb, or leaving the page, stops firing.

**Touch stick.** Put your thumb on or near the circle in the lower-left corner and slide it:
the ring moves to where your thumb lands, so the jet only moves once you slide. It flies the way
you push, gently for a small slide and at full speed once the knob reaches the edge of the ring.
Push past the ring and the ring follows your thumb, so sliding back slows the jet at once. Lift
your thumb and the jet stops. Only the first finger on the
stick steers; a second finger is ignored. Switching apps or tabs, or an incoming call, also lets
go of the stick. The stick appears on touch screens; on a desktop, run
`"$GODOT" --path . -- --touch-ui` to see it and the FIRE button (they need a touch screen,
not a mouse).
[docs/art/touch-layout.png](docs/art/touch-layout.png) shows the layout.

## Documentation

| Document | What it decides |
|---|---|
| [CONTRIBUTING.md](CONTRIBUTING.md) | How work moves from issue to merge, and how to test it |
| [docs/LEVELS.md](docs/LEVELS.md) | The five levels, credits and the hangar, the five planes, the save, the barrel roll: numbers, tuning places and checks |
| [docs/STORM_RUN.md](docs/STORM_RUN.md) | The Storm Run: how to open it, the two loaner jets, gates and the shield, the Skimmer, the Beacon, the Breakwater and the Tempest, what is not saved, tests |
| [docs/MISSION.md](docs/MISSION.md) | What happens in a level: waves, crystal and twin shots, the eye boss, actual timings, tuning places and tests |
| [docs/GAME_DESIGN.md](docs/GAME_DESIGN.md) | Core loop, player, touch controls, hits and game over, the five enemy types, waves, scoring, game feel, asset manifest, non-goals |
| [docs/TECHNICAL_DESIGN.md](docs/TECHNICAL_DESIGN.md) | Engine and renderer choice, scene tree, how hits are checked, pooling, input map, Blender→Godot asset pipeline, tests, export |
| [docs/art/PLANES.md](docs/art/PLANES.md) | The Raptor, Spirit, SR-71 and Kestrel models, and the Storm Run's two loaner outlines: how they are made and how to add a plane |
| [docs/ENEMY_VESPER_SCOUT.md](docs/ENEMY_VESPER_SCOUT.md) | The Vesper Scout alien model every drone uses: files, wiring, how to add the next enemy |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Milestones M0–M7 and Web 1 with acceptance criteria |
| [docs/WEB.md](docs/WEB.md) | The browser version: how to build it, test it and what a web host must do |
| [docs/HOSTING.md](docs/HOSTING.md) | Where the browser version is hosted, and how to upload a tested build |

## Repository layout

`resources/`, `assets/` and some scene folders appear as their milestones add them.

```
fighter-jet/
├── project.godot
├── scenes/          main, player, enemies/, fx/, ui/
├── scripts/         gameplay code and the self-test
├── tools/           check.sh, the checks GitHub also runs; build_web.sh; the browser checks (docs/WEB.md)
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
