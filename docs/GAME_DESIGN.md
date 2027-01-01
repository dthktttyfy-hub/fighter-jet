# Game Design — FIGHTER JET

## 1. Fantasy and pitch

You are a single fighter jet holding a corridor of sky. Enemies arrive in readable
patterns, you thread between them, and the screen fills with your own tracer fire.
No story and nothing saved between runs: the appeal is a clean, fair, escalating challenge that
lasts exactly as long as you can stay alive. Inside a run both sides grow: every level is harder
than the last, and between two levels the player makes the jet better (#45, #46, #47, see
[LEVELS.md](LEVELS.md)).

**Comparable:** Galaga (wave structure), 1942 (ground-level simplicity), Sky Force
(modern 3D look on a 2D plane).

## 2. View and space

- Fixed top-down camera looking straight down. No camera rotation, no scrolling camera travel.
- The plane of play is flat: enemies, bullets and the player all move on the same XY plane.
  Depth exists only for art (clouds below, exhaust glow above), never for gameplay.
- Playfield is **portrait**: 11.25 × 20 world units (720 × 1280 reference resolution).
  Portrait keeps the classic shmup silhouette and leaves the door open to a phone build later.
- The background scrolls downward continuously to imply forward flight. Two cloud layers
  at different speeds and scales give parallax without any 3D camera motion.

**Why portrait on desktop:** every arcade shooter reads better tall than wide; a narrow
window also sits unobtrusively next to an editor on a laptop screen.

## 3. Core loop

```
spawn wave ──▶ dodge + fire ──▶ clear enemies ──▶ score ──▶ next wave
                    │
                    └──▶ lose a life ──▶ (lives > 0 ? resume : run summary ──▶ retry)
```

A run is five levels of three waves and a boss, with the hangar between them.
Target run length: **5–7 minutes** for all five; the automatic pilot needs 4. Retry must be instant — dying is the most common
event in the game and it must never cost the player more than one keypress.

## 4. Player

| Property | Value | Notes |
|---|---|---|
| Hitbox | sphere, radius **0.22** | deliberately ~1/3 of the visual wingspan; near-misses should feel generous |
| Wingspan | 1.6 units | readable at a glance against a 11.25-wide field |
| Move speed | 9 units/s | crosses the field width in ~1.2s |
| Bounds | x ∈ [−4.6, 4.6], y ∈ [−8.7, 5.5] | clamped, no wrapping |
| Fire rate | 8 shots/s while held | two muzzles at x = ±0.35 |
| Bullet speed | 24 units/s | fast enough to feel hitscan-ish, slow enough to read |
| Damage | 1 per bullet | enemies are balanced in whole HP |
| Lives | 3 | |
| Invulnerability | 1.2s after a hit | flicker at 10Hz; while it lasts, drones pass through the jet |

Movement is instantaneous in all four directions with a short accel ramp (~0.05s) so the
jet feels weighty without feeling sluggish. Rotation is cosmetic: the jet banks toward
horizontal motion and pitches slightly forward while firing (the pitch is not built yet).

**Touch (Web 1, #57).** On phones a stick in the lower-left corner moves the jet. It gives the
same movement as the keys and stick: same speed, bounds and bank, with diagonal speed capped at
9 units/s. The stick's middle goes where the thumb lands, so landing never moves the jet (except within a
travel of the left or bottom edge, where the middle stays inside so full speed is reachable); a slide
of less than 12% of the travel does nothing, and further goes faster on a gentle curve (half the
travel gives 36% speed). Past the edge of the ring the middle follows the thumb, so coming back
slows the jet at once. Measurements: [WEB.md](WEB.md), "Fine steering". Only one finger steers. Lifting it, a cancelled touch or leaving the page stops the jet.
The stick stays clear of the screen edges and the iPhone notch and home bar. Layout:
[art/touch-layout.png](art/touch-layout.png).

**Touch fire (M2).** A round FIRE button sits in the lower-right corner, mirrored from the
stick, so the left thumb steers and the right thumb fires at the same time. Any finger that is
not on the stick fires while it is down, so the right thumb does not have to find the button
exactly. Lifting it, a cancelled touch or leaving the page stops firing. The mouse does not
fire: on a phone the browser turns taps into clicks, and those would fire from the steering
thumb.

**Hits and game over (M2).** A drone that touches the jet breaks up and costs a life, with a
red flash at the screen edges; the player earns nothing for it. Then the jet blinks for 1.2s
and drones pass through it. When the last life goes, the jet disappears, drones keep falling
and a panel shows what the run earned and the balance. `R`, `Enter` or `Start` starts a new run
at once. Fire or a tap also restarts, after 0.7s, so a player still holding fire does not skip
the panel by accident. A short hint shows the controls for the first five seconds of the
first run.

**One move: the barrel roll (#47).** The first plan had no second ability. The owner asked for more
moves, so the jet can roll: half a second in which nothing hits it, then about three seconds of
waiting. It is a way out, not a way through: the wait is longer than the time between two threats, so
positioning and target priority still decide. Still no bombs. The numbers are in
[LEVELS.md](LEVELS.md).

**The jet grows during a run (#46, #47).** Between two levels the player spends credits (CR) on gear for this run
and on planes that are kept: the balanced Nighthawk, the fast Raptor, the slow Spirit with more guns,
the SR-71 Blackbird, the fastest with light guns, and the Kestrel (#72), which fires three-volley
bursts. Prices and rules are in [LEVELS.md](LEVELS.md).

> **Current build (see [MISSION.md](MISSION.md) and [LEVELS.md](LEVELS.md)).** Sections 5 and 6
> describe the larger five-enemy plan, which is future work. What is built: five levels, each with
> three waves of Vesper Scouts and Divers with breathers, marked crystal carriers that drop twin
> shots, and an alien eye boss with a telegraphed pulse fan and a punish window; the hangar between
> them; victory or defeat and replay. Beside the campaign stands the free Storm Run (#78 to #81): two
> loaner jets, the Skimmer and the Beacon, green gates that give a shield, and the Breakwater and
> the Tempest, each telegraphed before it is dangerous. It is in [STORM_RUN.md](STORM_RUN.md) and saves nothing.

## 5. Enemies

Five types. Each must be identifiable in silhouette within one frame, and each must
demand a different response.

| Enemy | Look | HP | Speed | Behaviour | Points | Answer to it |
|---|---|---|---|---|---|---|
| **Drone** | violet delta wing, bright cyan core (M2) | 1 | 7 down | flies straight down, no shots | 10 | ignore or clear |
| **Weaver** | teal, swept-back wings | 2 | 5 down | descends while sine-sweeping ±3 units horizontally, period 1.8s | 25 | lead your shots |
| **Diver** | red, narrow fuselage | 1 | 14 dive | enters, hovers 1.5s with a telegraph flash, then dives at the player's position | 35 | move after it locks |
| **Gunship** | orange, twin engine pods | 6 | 2.5 down | slow descent, fires an aimed shot every 1.6s; bullet speed 6 | 100 | kill early, or stay moving |
| **Cruiser** | violet, wide hull | 40 | 1.5 down | sector boss: three-phase pattern, see below | 1000 | survive the pattern, punish the gaps |

### Cruiser pattern (one boss, three phases, ~25s)

1. **Spread** — fires 7-shot fan (60° arc) every 1.4s while drifting horizontally.
2. **Lanes** — stops firing, telegraphs three vertical lanes for 1s, then fills them with bullets.
3. **Enrage** — below 15 HP: fan fire rate doubles and it descends faster.

The drone was planned pale grey. Against the lighter sky from #20, grey nearly vanished, so M2
made it a dark violet wedge with a glowing cyan core; it stays the only dark object on screen
and reads at a glance. Its hit circle is 0.55 units, a little smaller than the wedge.

All enemy bullets are slow (6–8 units/s), large-ish (radius 0.12), and bright — the
player must be able to trace a path through the pattern at a glance.

## 6. Waves and difficulty

*Future plan. The five levels that are built are the data table in `scripts/levels.gd`.*

Waves are **data, not code**: each wave is a resource listing spawn events
(enemy type, count, entry x-position, delay). The director reads the table and spawns.

Sector structure:

| Wave | Composition | Purpose |
|---|---|---|
| 1 | 8 Drones | teach movement and firing |
| 2 | 6 Drones + 4 Weavers | teach leading a moving target |
| 3 | 4 Weavers + 4 Divers | teach respect for the telegraph |
| 4 | 2 Gunships + 6 Drones | teach target priority under fire |
| 5 | Cruiser + 4 Drones (escorts) | test everything at once |

After wave 5, the sector loops: wave table repeats with **+8% enemy speed** and **+5%
faster enemy fire**, capping at +40%. The wave counter keeps climbing (wave 6 = wave 1 of
sector 2) so the HUD reads as continuous escalation.

Rule of thumb for every wave after the first: never introduce a new enemy type in the
same wave as a new wave mechanic. One new idea at a time.

## 7. Scoring

- Base points per kill, per the table above.
- **Chain multiplier:** consecutive kills without being hit raise a multiplier at
  10 kills (×2) and 25 kills (×3). Any hit resets it to ×1.
- Chain is displayed as a small number next to the score, and it is the main reason to
  play aggressively rather than camp the bottom corner.
- Points are shown as credits (CR). The balance and owned planes are saved on the device.

## 8. Game feel checklist

These are not polish extras — they are the difference between "prototype" and "game",
and they are cheap. Each item is a few lines of code and belongs in the milestone noted.

- [x] Muzzle flash on each volley, 40ms (M2; a small glowing sphere at each muzzle)
- [ ] Enemy flashes white for 50ms when hit (M2 drones die to one shot, so they show an orange
  burst for 0.3s instead; the white flash arrives with M3's tougher enemies)
- [ ] Hitstop: 40ms global freeze on enemy death, 90ms on player death (M3)
- [ ] Screen shake with trauma decay: +0.25 on player hit, +0.1 on enemy death, +0.6 on death (M3)
- [ ] Explosion: 6–10 low-poly fragments + expanding emissive quad, 0.5s (M4)
- [ ] Engine trail: 2 quads with additive material, oscillating scale (M4)
- [x] Cloud parallax: 2 layers, 1.0 and 2.5 units/s (M1)
- [x] Audio: ten generated effects with a mute button and no music or engine loop (#39, docs/SOUND.md); the thruster loop was dropped
- [ ] Damage numbers off, always. The screen is already busy.

## 9. Art direction

- **Low-poly, flat-shaded, hard silhouettes.** 1–3k tris per ship. Detail comes from the
  silhouette and one accent material, not from texture.
- **No texture maps in v1.** Flat base colours plus emissive accents. This keeps the
  Blender→Godot pipeline to a single GLB per asset, and it is what makes the game look
  coherent rather than like an asset flip.
- **Palette:** player = warm white/amber (the only warm object on screen at all times);
  enemies = cool teal, violet, red; background = deep navy cloud deck; player bullets =
  warm yellow; enemy bullets = hot magenta. Colour alone tells you what will hurt you.
- **Lighting:** one directional light from upper-left, ~20° off vertical, soft ambient.
  No shadow maps in v1 — a cheap fake contact shadow under the player only.
- **Camera:** orthographic, `size = 20`, `keep_aspect = height`.

## 10. Asset manifest

| Asset | Source | Tris (budget) | Notes |
|---|---|---|---|
| `fighter_jet.glb` | Blender | 3000 | nose toward −Y, origin at centre |
| `raptor.glb`, `spirit.glb` | Blender | 3000 each | the other two planes, [art/PLANES.md](art/PLANES.md) |
| `drone.glb` | Blender | 800 | |
| `weaver.glb` | Blender | 1000 | |
| `vesper_diver.glb` | Blender | 2568 (accepted; at most 4 alive, each lighter than a Scout) | `docs/ENEMY_VESPER_DIVER.md` |
| `gunship.glb` | Blender | 1500 | |
| `cruiser.glb` | Blender | 6000 | boss |
| `bullet_player.glb` | Blender or mesh primitive | 40 | capsule, emissive |
| `bullet_enemy.glb` | Blender or mesh primitive | 40 | sphere, emissive |
| `explosion_fragment.glb` | Blender | 60 | reused ×10 per explosion |
| `cloud_layer.png` | Blender render or procedural | — | tileable, 1024², two layers |

Everything above is authored or scripted through Blender MCP, so the whole set can be
regenerated from a script rather than hand-modelled once.

## 11. Non-goals (v1)

Explicitly out of scope. Each one is a real game's worth of work.

- Real money or online accounts: credits are fictional and saved on the device only
- Levels with different biomes (the five levels share one sky)
- Any camera movement beyond a fixed top-down view
- Multiplayer, leaderboards, online anything
- Touch controls beyond the movement stick (Web 1), FIRE (M2) and ROLL (#47)
- Story, cutscenes, voice
- A level editor or data-driven mod support

## 12. Definition of done

The game is done when a stranger can sit down, understand it in ten seconds without
being told the controls, and want a second run after dying. Concretely:

1. All five enemy types, including the cruiser, appear in a normal run.
2. A whole run lasts 5–7 minutes for an average player.
3. Restart takes one keypress and under 2 seconds.
4. Holds 60 fps at 720 × 1280 on the integrated GPU.
5. No dead ends: no wave can stall with no enemies alive, no enemy can escape and soft-lock.
