# Levels, hangar, planes and the barrel roll (issues #45, #46, #47)

A run is now five levels. Each one is harder than the last, and between two levels the jet
goes into the hangar, where the player spends credits. A new run starts at level 1 without gear;
the balance and the planes are kept.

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
| Gear: prices and effects | `scripts/catalog.gd` | the `GEAR` table and the constants below it |
| The save | `scripts/career.gd` | |
| The missiles | `scripts/missiles.gd` | the constants at the top |
| The planes | `scripts/planes.gd` | the `TABLE`; models in [art/PLANES.md](art/PLANES.md) |
| What the jet adds up to | `scripts/loadout.gd` | formulas only, no numbers |
| The barrel roll | `scripts/player.gd`, `scripts/roll_button.gd` | `ROLL_TIME`, `ROLL_BOOST`, `ROLL_WAIT` |
| The order of a run, buying | `scripts/game.gd` | `_begin_level`, `_clear_level`, `take_off` |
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
- Snipers join at level 2 and Weavers at level 3, and each level has its own boss (WATCHER, LANCER, FAN,
  SENTINEL, CROWN). See [MISSION.md](MISSION.md).
- Every level has a crystal in wave 1 and one at the end of wave 3 for its boss.
- The boss pays **250 x the level**, times the chain. The chain runs on from level to level.
- The pools did not grow: no level has more than 24 Scouts or 4 Divers in the sky.

The self-test proves these rules for every level: no ship leaves through a side, every row has a
gap the jet can fly through, no Diver dives while a row crosses the jet (at least 0.15 s between
them), every boss fan has a gap that can be reached, and each level is harder than the one before
in every column above. It flies all five levels unarmed, and one whole run from GET READY to
MISSION COMPLETE with a simple automatic pilot (`scripts/auto_pilot.gd`).

## Credits (CR)

Every enemy and boss pays credits, a made-up currency. The amounts are the old points: the enemy's
bounty times the chain, and 250 x the level for a boss, times the chain. A level cleared without a
hit (a shield blocking it counts as a hit) pays 150 CR more. What a run earned is paid into the
balance when a level is cleared and when the run ends, lost or won, and only once.

## The hangar (#46)

It opens after a boss falls, between two levels. Before a run (the CHANGE PLANE button, first five
seconds) and after one (the HANGAR button) it opens for planes only, so starting stays one press.
There are no free picks: choose a tile, then press BUY or EQUIP, then CONTINUE (or FLY).

**Gear lasts for the run it was bought in.**

| Gear | CR | What it does | Most |
|---|---|---|---|
| ENGINE | 400 | 10% more speed | 2 |
| HANDLING | 400 | roll ready 0.8 s sooner, 5% more speed | 1 |
| HEAVY CANNON | 600 | bigger bolts; a hit on the boss counts twice | 1 |
| RAPID FIRE | 500 | 12% less time between two volleys | 2 |
| MISSILES | 750 | a straight missile leaves while you hold fire, one every 1.3 s | 1 |
| HOMING | 650 | the missiles steer to a target; needs MISSILES | 1 |
| SHIELD | 450 | takes one hit: no life and no chain lost | 1 at a time |
| MAGNET | 300 | crystals within 3.5 units fly to the jet | 1 |
| REPAIR | 600 | one life more | up to 5 lives |

**Planes are yours for good.** Switching between owned planes is free.

| Plane | CR | On sale after | Speed | Guns | Extra |
|---|---|---|---|---|---|
| **Nighthawk** | 0 | the start | 9.0 units/s | 2, every 0.125 s | balanced |
| **Raptor** | 1200 | level 1 | x1.15 | 12% slower fire | roll ready 0.5 s sooner |
| **Spirit** | 3000 | level 2 | x0.88 | one gun step more | twin shots 3 s longer |
| **SR-71 Blackbird** | 7500 | level 3 | x1.30 | 30% slower fire | roll ready 1.2 s sooner |
| **Kestrel** | 5000 | level 4 | x1.08 | bursts of 3, 3 and 4 bolts 0.10 s apart, then 0.45 s | tapping is no faster than holding |

The Kestrel's bolts fly down the middle. Over 30 s of held fire it lands within a tenth of the
Nighthawk's bolts; rapid fire shortens the 0.45 s recovery. Planes are saved by their id, and new
ones are added at the end, so older saves keep theirs. A build from before the Kestrel does not
know its id and would set aside a save that owns it.

**Why these prices.** Level 1 pays about 1300 CR to an ordinary pilot (three kills in four, one
hit a level) and at most about 2600 to a perfect one, so the first stop is a real choice: the Raptor
or two or three pieces of gear. Saving everything buys the SR-71 at the stop after level 3 for a good
or perfect pilot and after level 3 or 4 for an ordinary one; a weaker pilot gets there after level 4
or over more than one run, since the balance is kept. Gear lasts one run, so a whole ordinary run
(about 18700 CR) still buys most of it along the way. Nothing has to be bought: the self-test wins a
whole run without a purchase.

| Pilot, saving everything | after L1 | after L2 | after L3 | after L4 |
|---|---|---|---|---|
| perfect (every ship, no hit) | 2610 | 6690 | 11775 | 18000 |
| ordinary (3 in 4 ships, 1 hit a level) | 1280 | 4050 | 7990 | 12760 |
| weak (3 in 5 ships, 2 hits a level) | 985 | 2745 | 5105 | 8225 |

All planes have the same small hit circle (radius 0.22). Planes and gear do not stack with
themselves: the jet is worked out again from the plane and the fitted gear each time.

**Controls.** Touch or mouse: tap a tile, then the button. Keyboard or gamepad: arrows or stick move
the white frame; fire or Enter on a tile jumps to the button, and on the button it presses it. `H`
or the gamepad's Y button opens the hangar where the button is shown. The menu takes no press for
0.35 s after it opens or sells, so a held or double press buys nothing by accident. Between two
levels the two buttons at the bottom wait 1 s after the menu opens (they are drawn dim until then):
they lie under FIRE and the stick, and a tap still meant for the fight must not skip the shop.

## Variety and practice (#61 to #65)

- **Next-boss card:** `intel` in `scripts/levels.gd` holds each boss's threat and counter; the
  diagrams are drawn in `scripts/boss_art.gd`. Not shown on the opening hangar visit or after CROWN.
- **Alternate waves:** `remix` in `scripts/levels.gd` is the second layout of wave 2 for levels 2 to 5,
  with the same enemy counts and bounties. It alternates with each new try at the level. The run
  log records the variant.
- **Landscapes:** dawn coast, wind farms, river delta, volcanic ridges and night citadel, in that
  order. One atlas, made by `tools/make_landscapes.py`; the boss landmark appears from wave 3.
- **Boss practice:** bosses met are kept in `user://encounters.json`, apart from the career save.
  A save from before counts every cleared level's boss as met.
- **Five-boss challenge (#75):** practice rules through all five bosses, opened by a best level of 5.
  `CHALLENGE_BREAK` in `scripts/game.gd` is the calm between fights. Times are combat ticks, kept
  per plane in `user://challenge.json` (`scripts/challenge_times.gd`).
- **Pause:** `scripts/pause_screen.gd`.
- **Storm Run (#78 to #81):** a free mode on the same practice rules, with two loaner jets that are
  in no plane table, two new ships, green gates and two bosses of its own. It writes to none of the
  saves below. Everything is in [STORM_RUN.md](STORM_RUN.md).
- **For players:** [PLAYING.md](PLAYING.md).

## The save

`user://career.json` (in a browser: the site's own storage) keeps the balance, the owned planes, the
chosen plane and the highest level cleared. It is written at a cleared level, at the end of a run and
after a purchase or a change of plane, through a temporary file. A damaged file is set aside as
`career.json.bad` and the game starts fresh with a notice. A file from a newer version is left
alone. If nothing can be written, the game keeps the numbers until it is closed and says so.
The self-test and screenshots never touch the real save.

**Going back to v2.19 (#72).** v2.19 sets a `career.json` aside as damaged when it names a plane it
does not know, and rewrites the file with only the fields it knows. So `career.json` keeps the shape
v2.19 wrote: the CR, the planes that build knows (Nighthawk, Raptor, Spirit, SR-71), one of them as the
equipped plane, and the best level. The planes added later (the Kestrel) are owned in
`user://career_more.json`, which v2.19 never opens; it also records the plane `career.json` showed when
it was written. The CR lives only in `career.json`, so a rollback and a second upgrade neither take it
twice nor lose it. On load the later plane is equipped only when `career.json` still shows that plane;
if v2.19 chose another one in between, that choice stands. The planes v2.19 knows are listed in
`FIRST_SAVE_PLANES` (`scripts/planes.gd`); any plane added after them goes to the second file with no
other change. Both files are written through a temporary file, the second one first: a stop between them can leave a plane that was
not paid for yet, never CR taken for a plane that is missing. A damaged `career_more.json` is set aside as
`career_more.json.bad` and costs only the later planes. `tools/check_rollback.py` runs the real v2.19 game
and this one on the same save (upgrade, buy and equip, v2.19 flies and saves, upgrade again).

## Where the numbers are

Prices and effects: `scripts/catalog.gd`. Planes: `scripts/planes.gd`. What the jet adds up to:
`scripts/loadout.gd`. Missiles: `scripts/missiles.gd`. The save: `scripts/career.gd`.

## The barrel roll (#47)

Press `E` or `X`, `B` or `RB` on a gamepad, or the round ROLL button above FIRE.

- A full turn in 0.5 s towards the side the jet flies to. **Nothing hits the jet while it rolls**:
  it flies through ships and pulses, and they stay in the sky.
- The jet can fly 1.5 times as fast while it rolls.
- The next roll is ready 3.0 s after the last one began. The ring around the button fills up.
- It does not hide the jet from crystals, and the guns go on firing.

## Seeing it

```
"$GODOT" --path . --resolution 720x1280 -- --shot=out.png --level=5 --plane=sr71 --gear=rack,homing --wave=2
```

Further stages: `--hangar` (after the boss of `--level`), `--hangar-ready`, `--hangar-planes`, `--visit`,
`--cr=2000`, `--roll`, `--victory`, `--card` (next boss diagram), `--pause`, `--practice`,
`--practice-over` and `--landmark`.
Pictures: [the gear shop](art/hangar.png), [the planes](art/hangar-ready.png),
[a barrel roll](art/roll.png), [the touch layout](art/touch-layout.png).

## Known limits

- The numbers are tuned with the automatic pilot and by flying on a computer. How hard level 5
  feels under real thumbs on a real phone is not known yet; `scripts/levels.gd` is the place to change it.
- The browser check flies level 1, the hangar and the start of level 2. Levels 3 to 5 and the final
  panel are flown by the self-test, in the same browsers.
- Checked only by people, not yet done (#61 to #65): whether five first-time players can name the
  next danger from the boss card; whether players can tell the five landscapes apart without labels;
  pause on a real phone when switching apps, locking the screen or taking a call; a real gamepad's
  Start button; and whether the paler volcanic and night landscapes still read as their names.
