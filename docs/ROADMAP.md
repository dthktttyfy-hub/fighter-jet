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

## M2 — Shoot and be shot

- Bullet pooling (64 player / 128 enemy)
- Hold-to-fire with two muzzles and muzzle flash
- Drone enemy: straight descent, 1 HP, dies to one bullet, awards 10 points
- Player collision with enemy → lose a life, invulnerability + flicker
- HUD: score, lives

**Done when:** you can shoot drones, drones can kill you, and the score is correct.

## M3 — The five enemies and the run loop

- Weaver, Diver, Gunship with their distinct behaviours (per GAME_DESIGN §5)
- Cruiser boss with its three phases
- `WaveDirector` reading wave resources; the five-wave sector table
- Run summary screen and one-keypress restart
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
- Pause menu

**Done when:** a full run sounds intentional, and the difficulty curve holds a player's
attention across three sectors.

## M6 — Builds

- Export templates installed
- Windows `.exe` build
- Verified running from the editor on the MacBook

**Done when:** the game launches and plays on both machines without the editor open on
Windows.

## Explicitly deferred

Addressed only if the game earns it: power-ups, multiple weapon types, a second boss,
persistent high scores, touch controls, gamepad rumble, glow/bloom post-processing.
