# Roadmap — FIGHTER JET

Each milestone is playable at the end of it. No milestone depends on a later one.

Work is tracked in [GitHub milestones](https://github.com/dthktttyfy-hub/fighter-jet/milestones).
See [CONTRIBUTING.md](../CONTRIBUTING.md) for how an item here becomes a merged change.

## M0 — Design (done)

- [x] Repository created
- [x] Game design document
- [x] Technical design document
- [x] Roadmap

**Done when:** the design set describes every enemy, every number that matters, and the
build order, and it can be implemented without further design decisions.

## M1 — A jet that flies

- Godot project at the repo root, Mobile renderer, 720×1280 viewport with keep-aspect
- Orthographic top-down camera
- Two scrolling cloud layers
- Player scene with 4-direction movement, bounds clamping, banking
- `--selftest` harness that boots the scene, moves the player, asserts bounds hold

**Done when:** the jet moves smoothly in all four directions, stays inside the playfield
at any window size, and `--selftest` prints PASS.

## Web 1 — Fly on iPhone

Added after M1 at the owner's request: the M1 game, playable in a browser and on an iPhone.
Same project and scenes as the desktop game; only the export differs (see [WEB.md](WEB.md)).

- Browser export: Compatibility renderer (WebGL 2), single-threaded, files small enough for
  Cloudflare Pages, built and tested in GitHub's checks
- A page that fills the screen inside the iPhone safe area, without scrolling or zooming
- A touch stick for movement, sharing speed, bounds and banking with keyboard and gamepad;
  it lets go on release, cancellation, a second finger and leaving the page
- Player and contributor docs for touch and the web build
- A review deployment, then validation on a physical iPhone. The review build is at
  <https://web1-review.nighthawk-flight.pages.dev> (Cloudflare Pages project `nighthawk-flight`,
  see [HOSTING.md](HOSTING.md)); the main address follows the owner's approval

**Done when:** the M1 jet flies by touch in Safari on a physical iPhone, at a playable frame
rate, through rotation, tab switches and reloads, and desktop play is unchanged. Results from
emulated browsers and from a real iPhone are reported separately.

## M2 — Shoot and be shot

- Bullet pooling (64 player / 128 enemy); M2 builds the 64 player shots, enemy bullets come
  with the Gunship in M3
- Hold-to-fire with two muzzles and muzzle flash, on keyboard, gamepad and a touch FIRE button
  used together with the stick
- Drone enemy: straight descent, 1 HP, dies to one bullet, awards 10 points; until M3's waves
  a timer drops them faster over the first minute
- Player collision with enemy → lose a life, invulnerability + flicker
- HUD: score, lives
- Brought forward from M3 at the owner's request, for a complete loop: a game over panel with
  the score and the session's best, and a one-press restart (`R`, `Enter`, `Start`, or fire or
  a tap after 0.7 s)

**Done when:** you can shoot drones, drones can kill you, and the score is correct.

## Vesper mission (done, issues #27 #28 #29)

A small approved slice that stands in for part of M3: three Scout waves with breathers, crystal
carrier and eight-second twin shots, the alien eye boss with victory, defeat and replay. Timings,
tests and limits are in [MISSION.md](MISSION.md). It replaced the random drone spawner.

## M7 — Levels, hangar and new planes (issues #45 #46 #47)

Asked for by the owner: every level harder, and a jet that gets better from one to the next.

- Five levels as data, each harder than the last in speed, waves and boss
- The hangar between two levels: six upgrades, two picks after a clean level
- The barrel roll, and two more planes: the Raptor and the Spirit

**Done when:** a whole five-level run ends in the victory panel with the right score, a player
can pick an upgrade by touch and by keyboard and fly the next level with it, and a roll carries
the jet unhurt through a ship. Details: [LEVELS.md](LEVELS.md).

## Credits, shop and SR-71

Asked for by the owner: earn money instead of points and buy upgrades and planes. Built; numbers in
[LEVELS.md](LEVELS.md).

## M3 — The five enemies and the run loop

- Weaver, Diver, Gunship with their distinct behaviours (per GAME_DESIGN §5)
- Cruiser boss with its three phases
- `WaveDirector` reading wave resources; the five-wave sector table
- Run summary screen (M2 has a simple game over panel and restart)
- Chain multiplier (×2 at 10 kills, ×3 at 25, reset on hit)
- Screen shake and hitstop

**Done when:** a run plays start to finish with all five enemy types, scores correctly, and
restarts in under two seconds.

## M4 — Art pass in Blender

- All ships modelled through Blender MCP per the pipeline conventions
- Explosion fragments and engine trail
- Cloud textures
- Palette and lighting pass against GAME_DESIGN §9

**Done when:** every enemy is identifiable by silhouette alone at gameplay zoom, and the
scene reads as one coherent art direction rather than placeholder primitives.

## M5 — Audio and tuning

- Five sounds: thruster loop, shot, enemy hit, explosion, player death
- Difficulty curve tuning against real playthroughs
- Pause menu (done in #62: pause, auto-pause on focus loss and a resume countdown)

**Done when:** a full run sounds intentional, and the difficulty curve holds a player's
attention across three sectors.

## M6 — Builds

- Export templates installed
- Windows `.exe` build
- Verified running from the editor on the MacBook

**Done when:** the game launches and plays on both machines without the editor open on
Windows.

## Explicitly deferred

Addressed only if the game earns it: multiple weapon types, a second boss,
gamepad rumble, glow/bloom post-processing.
