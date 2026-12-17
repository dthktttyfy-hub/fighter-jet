# Levels, hangar, planes and the barrel roll (issues #45, #46, #47)

A run is now five levels. Each one is harder than the last, and between two levels the jet
goes into the hangar, where the player makes it better. Everything starts again with the next
run: nothing is saved.

```
LEVEL 1 -> boss -> HANGAR -> LEVEL 2 -> boss -> HANGAR -> ... -> LEVEL 5 -> boss -> MISSION COMPLETE
                                  |
                     last life lost at any point -> GAME OVER -> a new run at level 1
```

[MISSION.md](MISSION.md) describes what happens inside a level: waves, Divers, crystals, the
chain and the boss. Its wave tables and times are those of level 1.

## Where things live

| What | File | Tune here |
|---|---|---|
| The levels: names, speed, boss, waves | `scripts/levels.gd` | the `LEVELS` list; a new entry at the end is a new level |
| What an upgrade does and how often it can be taken | `scripts/upgrades.gd` | the `TABLE` and the constants below it |
| The planes | `scripts/planes.gd` | the `TABLE`; models in [art/PLANES.md](art/PLANES.md) |
| What the jet adds up to | `scripts/loadout.gd` | formulas only, no numbers |
| The barrel roll | `scripts/player.gd`, `scripts/roll_button.gd` | `ROLL_TIME`, `ROLL_BOOST`, `ROLL_WAIT` |
| The order of a run, the picks | `scripts/game.gd` | `_begin_level`, `_clear_level`, `take_off` |
| The hangar screen | `scripts/hangar.gd` | it draws and asks `Game`; it decides nothing |
| Checks | `scripts/check_levels.gd`, `check_hangar.gd`, `check_roll.gd`, `check_sides.gd`, `check_diver.gd`; `tools/mission_check.cjs` in a browser | |

## The levels (#45)

| Level | Name | Enemy speed | Boss health | Boss pulses | Shield time | Eye open |
|---|---|---|---|---|---|---|
| 1 | FIRST CONTACT | x1.00 | 60 | 5.0 units/s | 1.0 s | 3.0 s |
| 2 | CROSSWIND | x1.08 | 85 | 5.4 units/s | 0.9 s | 2.8 s |
| 3 | THE SWARM | x1.16 | 110 | 5.8 units/s | 0.8 s | 2.6 s |
| 4 | GAUNTLET | x1.24 | 140 | 6.2 units/s | 0.7 s | 2.4 s |
| 5 | THE HIVE | x1.32 | 180 | 6.6 units/s | 0.6 s | 2.2 s |

- The speed factor counts for falling Scouts and diving Divers. The time a Diver hovers and
  locks on stays the same, so its warning never gets shorter.
- The waves get fuller: rows follow each other faster, their gaps move further, and Divers come
  from level 2's first wave on.
- Every level has a crystal in wave 1 and one at the end of wave 3 for its boss.
- The boss pays **250 x the level**, times the chain. The chain runs on from level to level.
- The pools did not grow: no level has more than 24 Scouts or 4 Divers in the sky.

The self-test proves these rules for every level: no ship leaves through a side, every row has a
gap the jet can fly through, no Diver dives while a row crosses the jet (at least 0.15 s between
them), every boss fan has a gap that can be reached, and each level is harder than the one before
in every column above. It flies all five levels unarmed, and one whole run from GET READY to
MISSION COMPLETE with a simple automatic pilot (`scripts/auto_pilot.gd`).

## The hangar (#46)

After a boss falls, the hangar opens. The player picks **two** upgrades after a level without a
lost life and **one** otherwise, may change the plane, and takes off.

| Upgrade | One step | Steps |
|---|---|---|
| ENGINE | 8% more speed | 3 |
| RAPID FIRE | a tenth less time between two volleys | 3 |
| EXTRA GUNS | 3 shots a volley instead of 2, then 5 | 2 |
| EXTRA LIFE | one life more, at once | 3 |
| LONG TWIN | twin shots last 3 s longer | 2 |
| QUICK ROLL | the barrel roll is ready 0.6 s sooner | 2 |

- Four hangars with at most two picks are 8 picks, and there are 15 steps, so every run has to
  choose.
- TAKE OFF stays locked until the picks are used, so none is lost by mistake.
- **Touch or mouse:** tap a tile. **Keyboard or gamepad:** the arrows or the stick move the white
  frame, fire or Enter takes what is in it.
- A fire button still held from the fight picks nothing: the menu takes presses that begin after
  it opened.

## The planes (#47)

| Plane | Opens | Speed | Guns | Extra |
|---|---|---|---|---|
| **Nighthawk** | from the start | 9.0 units/s | 2, every 0.125 s | balanced |
| **Raptor** | after level 1 | x1.15 | 12% slower fire | roll ready 0.5 s sooner |
| **Spirit** | after level 3 | x0.88 | one gun step more | twin shots 3 s longer |

Upgrades belong to the pilot, not to the plane: they stay when the plane changes. All planes have
the same small hit circle (radius 0.22), so a wide one is not easier to hit. Five shots is the most
any jet fires, so the Spirit has its guns full after one EXTRA GUNS, and the tile says so.

## The barrel roll (#47)

Press `E` or `X`, `B` or `RB` on a gamepad, or the round ROLL button above FIRE.

- A full turn in 0.5 s towards the side the jet flies to. **Nothing hits the jet while it rolls**:
  it flies through ships and pulses, and they stay in the sky.
- The jet can fly 1.5 times as fast while it rolls.
- The next roll is ready 3.0 s after the last one began. The ring around the button fills up.
- It does not hide the jet from crystals, and the guns go on firing.

## Seeing it

```
"$GODOT" --path . --resolution 720x1280 -- --shot=out.png --level=5 --plane=raptor --guns=2 --wave=2
```

Further stages: `--hangar` (after the boss of `--level`), `--hangar-ready`, `--roll`, `--victory`.
Pictures: [the hangar](art/hangar.png), [ready to take off](art/hangar-ready.png),
[a barrel roll](art/roll.png), [the touch layout](art/touch-layout.png).

## Known limits

- The numbers are tuned with the automatic pilot and by flying on a computer. How hard level 5
  feels under real thumbs on a real phone is not known yet; `scripts/levels.gd` is the place to change it.
- The browser check flies level 1, the hangar and the start of level 2. Levels 3 to 5 and the final
  panel are flown by the self-test, in the same browsers.
