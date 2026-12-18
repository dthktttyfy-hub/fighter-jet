# The Vesper mission: what happens in a level (issues #27, #28, #29)

A level is a short, scripted mission: three waves and a boss. It takes about a minute to clear
(in level 1 the boss arrives at about 35 s). Since #45 a run has **five levels** with a hangar
between them; that, credits and the shop, the planes and the barrel roll are in [LEVELS.md](LEVELS.md).
The wave tables and times below are those of **level 1**, which is the mission as it was first built.

```
GET READY -> WAVE 1 -> breather -> WAVE 2 -> breather -> WAVE 3 -> breather -> BOSS -> HANGAR (last level: MISSION COMPLETE)
                                                                              |
                                          last life lost at any point -> GAME OVER -> restart at level 1
```

## Where things live

| What | File | Tune here |
|---|---|---|
| Waves, formations, enemy speed and boss numbers of every level | `scripts/levels.gd` | the `LEVELS` list |
| Breathers, slots and sway of a row | `scripts/mission.gd` | the constants at the top |
| Alien eye boss, pulse fan, phases | `scripts/boss.gd` | the constants at the top |
| Scout (look, speed, radius, points) and the ship pool | `scripts/scout.gd`, `scripts/enemies.gd` | `Scout.SPEED`, `Scout.RADIUS`, `Scout.POINTS`, `Enemies.SCOUT_POOL_SIZE` |
| Diver (phases, speeds, hover time, radius, points) | `scripts/diver.gd` | `Diver.HOVER_TIME`, `Diver.LOCK_TIME`, `Diver.DIVE_SPEED`, `Diver.HOVER_Y`, `Enemies.DIVER_POOL_SIZE` |
| Guns and twin shots | `scripts/guns.gd` | `Guns.TWIN_TIME`, `Guns.FIRE_INTERVAL`, `Guns.MUZZLE_STEPS` |
| Crystals | `scripts/crystals.gd` | `Crystals.SPEED`, `Crystals.RADIUS` |
| Top and bottom edges of the field | `scripts/playfield.gd` | `Playfield.TOP_Y`, `Playfield.BOTTOM_Y` |
| Chain steps (kills in a row and the multiplier at each) | `scripts/score_chain.gd` | the `ScoreChain.STEPS` table, one row per step |
| Sound volumes, importance, voices; the sounds; the mute button | `scripts/sound_fx.gd`, `tools/make_sounds.py`, `scripts/mute_button.gd` | the `SoundFx.SOUNDS` table; see [SOUND.md](SOUND.md) |
| Win, loss, lives, score rules | `scripts/game.gd` | `START_LIVES`, `PROTECTION_TIME`, `BOSS_SCORE` |
| Wave banner, twin timer, boss bar, victory panel | `scripts/hud.gd` | |
| Checks | `scripts/self_test.gd` and its parts `check_*.gd`; in a browser `tools/play_check.cjs` and `tools/mission_check.cjs` | |

`Mission` knows nothing about nodes. It only emits `scout_requested(at, sway, carrier)`, `diver_requested(x)`,
`wave_started`, `breather_started` and `boss_called`, and `Game` launches the ships from the `Enemies` pool.

## Waves (#27)

The enemies are the Vesper Scout and the Vesper Diver (next section). Scouts come in formations: a V of five
(point leads) or a straight row with one gap the jet can fly through (the gap is at least 1.9 wide, checked by a
self-test that parks the jet in the gap and then one column off it).

**Every ship stays inside the sides (#36).** The camera is 11.25 wide, so the sides are at x +-5.625.
`Playfield.side_limit(half_width)` is the one place that gives the limit for a ship's centre: half the
view, minus half the drawn width, minus a 0.1 margin. That is about 4.91 for a Scout (drawn half
width 0.61) and about 4.66 for a carrier (its ring reaches 0.86). A row has 7 slots (x -4.5 to 4.5,
spacing 1.5) with one empty, and moves as one piece, swaying `ROW_SWAY` 0.4 with `sin` over
`Scout.SWAY_PERIOD` 2.4 s, with a starting direction (the formation's `sway` sign). Nothing bounces
and nothing is clamped at run time; `Mission.side_room(formation)` and the self-test fail a
formation that would leave a side. A V's point is at x -2.25, 0 or 2.25 (its outer wings reach 2.6
further out). The boss and its shield dome (`Boss.SHIELD_RADIUS` 1.9) stay inside as well. Shots and
pulses may leave through the sides.

| Wave | Formations (delay after wave start) |
|---|---|
| 1 | V at x -2.25 (0 s), V at x 2.25 with the crystal carrier (2.0 s), V at x 0 (4.0 s) |
| 2 | Row with slot 1 empty, swaying right first (0 s), row with slot 5 empty, swaying left first (3.5 s), Diver at x -3 (6.0 s), Diver at x 3 (6.9 s) |
| 3 | V at x 0 (0 s), row gap 3 (2.6 s), Diver at x 3 (4.0 s), Diver at x -3 (4.7 s), V at x -2.25 (5.2 s), row gap 2 (7.8 s), V at x 2.25 with the carrier (10.4 s) |

A wave ends when its last formation has spawned and no enemy ship is left (killed or escaped).
Then a breather runs with no hazards: 3.0 s after waves 1 and 2, 2.0 s before the boss. The
opening delay is 1.5 s. Restarting during a breather starts a clean run.

Measured by the self-test with a shooting bot (seconds into the run):

```
WAVE 1 1.53 | WAVE 1 CLEAR 7.18 | WAVE 2 10.20 | WAVE 2 CLEAR 17.67
WAVE 3 20.68 | WAVE 3 CLEAR 32.80 | BOSS 34.82
```

A human who misses shots takes longer, because a wave waits for its ships to die or leave.

## Divers (#37)

The Vesper Diver is the one enemy that reacts to the jet (`scripts/diver.gd`, a pooled `Enemy` like the
Scout; the model kit is described in `docs/ENEMY_VESPER_DIVER.md`). A fixed pool of 4 is built once.

| Phase | What happens | Value (in `diver.gd`) |
|---|---|---|
| Enter | Comes in over the top edge at its x, stops at hover height | 7 units/s, stops at y 7.0 (0.57 s) |
| Aim | Hovers; a red ring pulses around it and the ship shakes | `HOVER_TIME` 1.5 s in all, minus the lock |
| Lock | The nose turns to where the jet is **at that moment**; the ring becomes a red lane along the path | `LOCK_TIME` 0.5 s |
| Dive | Straight along that path, never steering again, then out under the bottom edge | `DIVE_SPEED` 14 units/s |

- It stays inside the sides for the whole dive. When the straight line through the jet would leave through
  a side (`Diver.plan_dive`), the dive is made steeper, ending at the side limit. The model turns, so its
  drawn half width is half its diagonal, 0.74 (`Diver.DRAWN_HALF_WIDTH`); while aiming the ring is the widest
  part: radius 0.85, pulsing up to 1.2 times that, so 1.02 (`Diver.AIM_HALF_WIDTH`).
- One shot destroys it for 35 points. It drops no crystal. Getting past costs nothing. Touching the jet costs
  one life and breaks it up, as with a Scout, and the blink protection after a hit works the same.
- The warning is shape and movement as well as colour (a pulsing ring, a shaking ship, then a thin lane), and
  nothing flashes the whole screen.
- Where they come from is data in `levels.gd`: `{"kind": "diver", "delay": s, "x": x}`. Wave 1 has none. Wave 2
  has two (x -3 at 6.0 s, x 3 at 6.9 s), after the second row has passed the jet. Wave 3 has two between its
  rows (x 3 at 4.0 s, x -3 at 4.7 s) and none after the last carrier V (10.4 s), so the crystal still reaches the boss.
- **A Diver never dives while a row is crossing the jet's area.** The data check measures this for every Diver
  with the jet at any corner of its area (the line may be steepened, so the longest dive counts): at least 0.15 s
  must be left, and level 1 has 0.30 s. The suggested wave 3 times in the issue (4.0 s and 4.9 s) left
  0.10 s, so the second Diver comes at 4.7 s.
- At most 4 Divers are alive at once in the mission data; a fifth launch is refused (`ships_skipped`).
- Phone-size pictures: [aiming](art/diver-aim.png), [locked](art/diver-lock.png), [diving](art/diver-dive.png).

## Scoring chain (#38)

Kills in a row without losing a life multiply the points. The steps live in one table, `ScoreChain.STEPS` in
`scripts/score_chain.gd`; change a row there and the game, the screen and the tests' step table (the numbers in
`scripts/check_chain.gd` `DOCUMENTED` and `_expected`, and `tools/run_total.py` `STEPS`) are the only other places to
update, on purpose, because they are the independent copy.

| Kills in a row | Multiplier |
|---|---|
| 1 to 9 | x1 |
| 10 to 24 | x2 |
| 25 and more | x3 |

- Scout (10) and Diver (35) each add 1. The kill that reaches 10 or 25 already counts at the new step.
- The boss bonus (`BOSS_SCORE` 250 x the level) is multiplied by the chain at that moment. Hits on the boss add nothing.
- A level cleared without a hit adds 150 CR. On screen all points are called CR.
- The chain goes on through the hangar into the next level.
- A lost life sets the chain to 0. A ship that breaks up on the jet scores nothing and adds nothing. A ship that gets past
  is no hit and no kill. A new run starts at 0.
- **Same tick:** the shots are resolved first, then contacts. A kill and a hit in one tick therefore count the kill at the
  chain it had, and then the hit ends the chain (pinned in `CheckChain.check_same_tick`, written in the `game.gd` header).
- Where it lives: `ScoreChain` is plain data. `Game` asks it for points and tells it about kills, hits and restarts; it
  emits `chain_changed(chain, multiplier, next_at)` and `chain_lost(length)`. The HUD only listens.
- On screen: under the score, `x2` or `x3` in gold with a short pop (nothing at x1), and the progress (`7/10`, `25 MAX`).
  A lost chain shows `CHAIN LOST` in a calm blue-white for a moment (`Hud.CHAIN_LOST_NOTE_TIME`), no screen effect. The
  game-over and victory panels show `LONGEST CHAIN n`. The readout sits at x 32, y 98 (`Hud.CHAIN_TOP`) and a check
  proves it clears score, lives, wave text, twin timer and the boss bar at 720x1280 with a 4-digit score.
- `RUN` lines: `RUN kill score=S points=P base=B mult=M chain=N`, `RUN hit lives=L chain_lost=N`,
  `RUN level_clear level=N score=S bonus=P base=B mult=M clean=N`, `RUN victory score=S bonus=P base=B mult=M clean=N longest=N`,
  `RUN over score=S longest=N`. The script
  `python tools/run_total.py LOG` replays them with its own copy of the steps and fails when a score differs;
  `tools/check.sh` runs it on the self-test log, which must hold runs with and without a lost chain and one run
  through all five levels.

Pictures: [4 kills](art/chain-4.png), [x2](art/chain-10.png), [x3](art/chain-25.png), [chain lost](art/chain-lost.png)
(the start hint and the wave banner in them come from the staging, not from the chain).

## Crystal carrier and twin shots (#28)

- One Scout in wave 1 and one in wave 3 carries a marked crystal: a gold ring and gem on the ship.
- Only a **shot** kill drops the crystal. Ramming it or letting it escape drops nothing.
- The crystal falls at 3.0 units/s. Flying the jet into it starts **twin shots for 8.0 s**.
  Collecting another one during that time resets the timer to 8.0 s; it never stacks.
- Twin shots end on timer, at the end of a level, game over and restart. The HUD shows `TWIN SHOT n.n`,
  blinks under 2 s and shows `TWIN SHOT ENDED` for 1.2 s.
- The jet already fired two guns, so twin shots add a second, outer pair (four shots per
  volley, drawn in cyan). Cadence is unchanged. The Architect accepted this reading.
- **The wave 3 crystal is for the boss.** A bot that keeps the jet at its normal height and picks
  the crystal up leaves **2.37 s** of twin shot when the eye first opens (needs at least 2.0 s of
  the 3.0 s opening; the check is `_check_crystal_reaches_boss`). Before the retune it left 0.40 s.
  Three timings produce this: the crystal falls at 3.0 (was 3.5), the boss enters in 1.6 s (was
  2.5) and the breather before it is 2.0 s (was 2.5).

## Alien eye boss (#29)

The boss is the Scout model scaled 2.4x with a large eye on top. It enters, then repeats a
6.2 s cycle. Times below were measured by the self-test from boss entry:

| Phase | Duration | What you see | Can it be hurt? |
|---|---|---|---|
| ENTER | 1.6 s | Slides in from the top | No |
| GUARD | 1.0 s | Shield dome up, eye closed | No |
| WARNING | 1.2 s | Eye swells, flashes red and shakes, `WARNING!` | No |
| FAN | 1.0 s | A fan of 9 pulses, with one gap shown by a green lane bar | No |
| EXPOSED | 3.0 s | Eye wide open, shield down, `EYE OPEN: FIRE!` | **Yes** |

Measured phase starts: ENTER 0.0, GUARD 1.62, WARNING 2.62, FAN 3.82, EXPOSED 4.82, then the next GUARD at 7.83, WARNING 8.83, FAN 10.03, EXPOSED 11.03.
The fan gap moves in a fixed pattern (gap 3 at x -2, gap 5 at x 2, gap 4 at x 0), so it can be
learned. Pulses fly at 5.0 and are removed when they touch the jet; they pass through a blinking
(protected) jet. Boss health is 60. A normal volley does 1 damage per shot, so one exposed window
is about 48 hits with normal fire and more with twin shots: expect one to two windows. Shots on the
shield do nothing.

Victory is checked before contacts in the same tick, so killing the boss on the tick the jet is hit
still wins. When the run ends the boss and its pulses freeze. The boss of the last level shows
`MISSION COMPLETE`, and restart uses the same lockout as game over, so a held fire button cannot skip
the screen. Replay starts a fresh run from level 1.

## Tests

```
export GODOT="$HOME/Apps/Godot/Godot_v4.7.2-stable_win64_console.exe"
bash tools/check.sh                       # import + self-test, about 2200 checks, 7 minutes
bash tools/build_web.sh                   # build/web
bash tools/build_web.sh --debug           # build/web-debug (self-test hook)
node tools/web_check.cjs build/web-debug --selftest
node tools/play_check.cjs build/web --shots ev/shots
node tools/play_check.cjs build/web --browser webkit --iphone --shots ev/shots
node tools/sound_check.cjs build/web      # the audio signal in the page
```

The self-test covers formation data, the top edge, a passable row gap, the full wave flow, restart in a breather,
crystal rules, boss phase timing, shield versus damage, pulse gap and lane cases, victory, loss,
victory-over-loss precedence, the crystal still helping at the first opening, a wave skip that clears the boss, and three repeated boss fights with no growth in nodes, signal
connections or pools. It replaces the old random-spawner check, which tested code that no longer
exists; its pool, bounds and no-new-node properties are re-checked by the mission checks.

The browser check (`play_check`) plays the normal build with real input: first game over, restart,
then fights until `RUN stage=WAVE 2`. It stops as wave 2 starts, so it does not check the crystal or
reach the boss. The normal build itself can be played to victory with real key and touch events;
only this script stops early.

Console lines used by the browser check: `RUN start`, `RUN stage=<text>`, `RUN kill score=N ...`,
`RUN hit lives=N ...`, `RUN over score=N ...`, `RUN victory score=N ...` (the fields after the first are in the
chain section above), `RUN twin on|off`,
`RUN crystal dropped|collected`, `RUN boss <phase>`, `RUN roll`, `RUN level=N plane=.. speed=.. interval=.. guns=.. twin=.. roll=..`
(the jet at the start of every level), `RUN hangar level=N cr=N visit=0|1`, `RUN buy item=<id> cost=N cr=N lives=N`, `RUN shield lives=N`, `RUN plane <id>`.

## Pictures

```
"$HOME/Apps/Godot/Godot_v4.7.2-stable_win64.exe" --path . --resolution 720x1280 -- --shot=out.png --wave=2
```

Stages: `--wave=1|2|3`, `--diver-aim`, `--diver-lock`, `--diver-dive`, `--chain=4|10|25`, `--chain-lost`, `--muted` (sound off, with any stage), `--crystal`, `--twin`, `--boss-warning`, `--boss-open`, `--victory`, and those in [LEVELS.md](LEVELS.md).
The debug hook `Game.skip_to_wave(n)` (n above 3 calls the boss) exists for these and for tests.

Phone-size (720x1280) pictures from those stages: [wave 1](art/mission-wave1.png), [wave 2](art/mission-wave2.png), [wave 3](art/mission-wave3.png),
[marked carriers](art/mission-crystal.png), [twin shots](art/mission-twin.png),
[boss warning](art/mission-boss-warning.png), [boss eye open](art/mission-boss-open.png),
[victory](art/mission-victory.png).

## Known limits

- The browser self-test takes about 7 minutes in Chromium and 7 in WebKit on GitHub, where the whole browser job takes about 17 of its 45 minutes.
- Boss health, the 3 s window and the fan gaps are untested on a real phone; they are values to tune.
- `play_check` stops as wave 2 starts; `mission_check` flies on through the boss and the hangar into level 2. GitHub runs neither: its computers have no graphics card and draw too slowly to play on.
- The five-wave plan, the other enemy types and the cruiser in `GAME_DESIGN.md` are future work.
