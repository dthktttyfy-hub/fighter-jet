# Storm Run (issues #78 to #81)

The Storm Run is a free, stand-alone mode with its own two jets, two short waves, two new kinds
of ship, green gates that earn a shield, and two bosses made for it. It is not part of the
campaign. It pays nothing, unlocks nothing and saves nothing.

```
START OF A RUN -> STORM RUN -> pick DART or BASTION -> stage 1: wave, BREAKWATER
                                                    -> stage 2: wave, TEMPEST -> STORM CLEARED
                                        last of three lives lost at any point -> SHOT DOWN
```

For players: [PLAYING.md](PLAYING.md). Numbers and reasons are here.

## How to open it

It is offered where CONTROLS and PRACTICE are: in the first seconds of a run, before the jet
has moved on. The window is the one the hangar has ([LEVELS.md](LEVELS.md)); once a run is on, it is shut.

| Device | Open | Choose | Leave the menu |
|---|---|---|---|
| Keyboard | `T` | `W`/`S` or the arrows, then `Space` or `Enter` | `T` or `H` |
| Gamepad | `X` | Stick or D-pad, then `A` | `X` or `Y` |
| Touch | Tap STORM RUN (under CONTROLS) | Tap a jet's card | Tap BACK |

`storm` is an input action (`project.godot`): `T` and gamepad button 2. During a Storm Run the
pause screen has RESUME, RETRY and EXIT STORM RUN. On the results panel `Enter` or `R`
retries with the same jet and `H` goes back to a fresh run.

## The two jets (#81)

Both are loaners: they are rows in `scripts/loaners.gd`, not in `Planes.TABLE`, so the shop,
the hangar, the saves, the challenge times and the rollback files never see them. They have
the Nighthawk's hit circle, so neither is easier to hit. `Planes.stats(id)` is the one place
that reads either table, and only the flight uses it.

| | DART | BASTION |
|---|---|---|
| Idea | agile, narrow stream | slow, wide fan |
| Speed (of 9 units a second) | 122% | 85% |
| Roll ready every | 2.4 s | 3.0 s |
| Shots in a volley | 2, side by side, straight up | 3, fanned 8 degrees either way |
| A volley every | 0.125 s | 0.18 s |

The card for each jet prints these numbers from the same rows the jet flies with
(`Loaners.facts`), so a card cannot promise more than the jet does. Each has its own outline
(`scripts/loaner_art.gd`, drawn from code, not copied from any plane) and its own exhaust.
The Bastion is the slower jet, so the bosses are tested against it first
([Tests](#tests)).

## A run

Three lives, two stages. A stage is one short wave, then a boss. There is no shop, no hangar,
no gear and no weapon module. The jet is the loaner; `Loadout.reset(loaner)` starts it with
nothing else.

| Stage | Name | Pace | Wave | Boss |
|---|---|---|---|---|
| 1 | OPEN WATER | 1.00 | Skimmers alone, then one Beacon alone | BREAKWATER, 54 health |
| 2 | THE STORM | 1.08 | Beacons and Skimmers together | TEMPEST, 66 health |

- **Three seconds of calm** follow the first boss (`StormRun.STAGE_BREAK`): every shot, bolt and
  pulse is cleared, the jet's protection ends and the next stage's banner shows.
- **The wave ends** when its last ship is gone (or left by itself); the boss is then called
  exactly as in the campaign.
- **The HUD** reads `STORM 1 OF 2`, the lives, the score and, between bosses, `GATES n OF 3`
  with `SHIELD` while the jet has one. The boss bar shows only while a boss is there; the
  Tempest's has a mark at half.
- **The results panel** says `STORM CLEARED` (with both bosses' names) or `SHOT DOWN` (with the stage),
  the gates flown and the shields earned, and `Nothing was saved.`

## Gates (#78)

Each wave has three gates: a green frame with an opening that falls down the screen (5.5 units a
second). A gate is never dangerous. It cannot be shot, it does not touch the jet, and a gate that is
missed simply falls off the bottom.

- **Counting.** A gate counts once, on the tick when the jet and the gate pass the same height
  with the jet's middle within 1.1 of the gate's. It does not matter whether the jet or the gate moved,
  and touching it twice, or going back, counts nothing more.
- **The shield.** Two gates in a wave give one shield (`StormRun.GATES_FOR_SHIELD`). It is
  the campaign's shield: it absorbs one hit and then the jet blinks for 1.2 s. It does not stack: a
  jet that still has a shield when the second gate is flown gets nothing more, and the third gate
  of a wave gives nothing. The count starts again with the next wave.
- **Skipping is free.** A missed gate costs nothing. It is the only thing a wave waits for
  besides its ships: see the next point.
- **The wave waits for its gates (#83).** A wave ends 2 s after its last ship is gone and its last gate
  has left the screen (`Game._update_mission` counts `StormGates.flying_count()` with the ships). The
  third gate leaves the top at 9.5 s, and before this a wave whose ships fell quickly ended about
  2 s after the last one, and the boss was called while that gate was still falling toward the jet:
  it was lost in 9 of the 12 waves the check flies, and in stage 2 every time. A gate falls off the
  bottom by itself in about 4 s, so the wait is at most that, and a wave can never be held up by a gate for longer.
  `check_natural_gates` flies both stages, both jets, with ships that fall at once and with none shot.
- **Colour.** The posts, the beam and the chevrons are green, and nothing that hurts is green.

## Skimmer and Beacon (#79)

Both are ships of the same `Enemies` and `Enemy` the campaign uses, with the same kill, points and
hit-circle rules. Their pools are built with the Storm Run (below) and a run never creates or
frees a node.

| | Skimmer (`skimmer.gd`) | Beacon (`beacon.gd`) |
|---|---|---|
| Looks | a flat teal dart | an orange ring on a needle |
| Mark | a dashed amber lane across the whole width, with chevrons in the direction of travel | a red reticle where the jet was, with a dashed line to it |
| Warning | 1.4 s (never under 1.2 s) | 1.2 s (never under 1.2 s) |
| Then | crosses that lane once, fast (12 units a second), and is put away at the far side | three bolts 0.22 s apart along the marked line, twice, then climbs away |
| Moves after the mark? | no: the lane never moves and the ship never turns | no: the mark never follows the jet |
| Shot down | it is gone; a Skimmer is worth points only while it crosses | it is gone at once: the bolts it had not yet fired are never fired |

- A Skimmer or Beacon that is not shot still leaves by itself, so it can never hold a wave up.
- A Beacon's bolts already in the air keep flying along their line. They are cleared with the
  wave (when the boss is called), on a stage's end and when the run ends.
- One step up or down is always enough to leave a Skimmer's lane, and a Beacon's line is
  never aimed at a place the jet cannot reach (the mark is held inside the field).
- The drawn lane is 0.8 either side of its middle line (`Skimmer.LANE_HALF_HEIGHT`), a little wider
  than the danger: a jet is hit when its middle is within 0.72 (`Skimmer.DANGER_HALF_HEIGHT`: the
  Skimmer's hit circle, 0.5, and the jet's, 0.22). Outside the drawn lane no jet is hit, and
  `check_skimmer_escape` also keeps the band between two lanes that are up together wider than the jet
  (#83; it was 0.62, narrower than the danger).

## Breakwater and Tempest (#80)

Both use the campaign's `Boss` (`scripts/boss.gd`), its phases and its pulse pool. The phases are
the same as the five bosses': ENTER, GUARD, WARNING, attack, EXPOSED. Only EXPOSED can be hurt. The
warning names the attack and shows where the danger will be, 1.2 s before the first pulse.
The opening is unobscured: when the boss opens, nothing is at its hull.

| | BREAKWATER (stage 1) | TEMPEST (stage 2) |
|---|---|---|
| Health | 54 | 66 |
| Guard / exposed | 0.8 s / 3.2 s | 0.8 s / 3.0 s |
| Attack | three walls of fire, 1.6 s apart, each swept across ten columns from one side (from the left on one wall and from the right on the next); each wall has one open column | a strike: two zones marked by four rails, three rows of six pulses each; below half health, every other cycle is a radial volley: 15 pulses all round it with two marked openings |
| The cue | a green lane down the open column of the wall that reaches the jet next; it moves on when that wall has fallen clear of the jet | rails at the edges of both strike zones; two lane strips at the two openings of a radial volley |
| Warning text | `WARNING: WALL` | `WARNING: STRIKE` or `WARNING: RADIAL` |
| Second half | none | below half health (exactly half is not below half); entered once |

**The Breakwater's lane follows the height the jet flies at.** The lane moves to the next open
column once the last column of a wall has fallen `WALL_CLEARANCE` (0.6, a pulse's radius and the
jet's, with a little over) below the jet. A first draft moved it at one fixed height, so a jet
that flew low moved late and a jet that flew high moved early, and it was hit in the lane's own
column. `check_lane_heights` found that before it left the branch, and it is the test that keeps it
fixed: it follows the lane at the lowest, the starting and a high height and must never be hit.

**Tuned for the slower jet.** Two walls in a row are never more than four columns apart: the Bastion
(7.65 units a second) needs 0.52 s to cross them and always has more than a second. The strike
zones and the radial openings are reachable from the Bastion's place at the bottom edge of the field.

## What is not written

`Game.storm` is `practice` with one more flag. The mode is free, so it:

- never changes credits (`_bank` does nothing in practice), planes, gear, the best level or the
  settings;
- never marks an encounter (`Encounters.mark` is for a boss called outside practice, so the
  Breakwater and the Tempest are not listed in BOSS PRACTICE, and the five are as they were);
- never writes a challenge time (`challenge.json`) and never unlocks the challenge.

It reads a loaner, gives a shield, and the results are shown and forgotten.

## Where things live

| What | File | Tune here |
|---|---|---|
| The two stages: waves, pace, bosses | `scripts/storm_run.gd` | `DATA`, `STAGE_BREAK`, `GATES_PER_WAVE`, `GATES_FOR_SHIELD` |
| The two jets | `scripts/loaners.gd`, `scripts/loaner_art.gd` | the `TABLE` |
| Gun patterns | `scripts/guns.gd` | `configure` takes a loaner's pattern |
| Gates | `scripts/storm_gates.gd` | `FALL_SPEED`, `HALF_WIDTH` |
| Skimmer, Beacon | `scripts/skimmer.gd`, `scripts/beacon.gd`, `scripts/enemies.gd` | the constants at the top |
| Breakwater, Tempest | `scripts/boss.gd` | `WALL_*`, `STRIKE_*`, `RADIAL_*`; hulls in `scripts/boss_art.gd` |
| The menu and the results | `scripts/storm_screen.gd`, `scripts/practice_screen.gd`, `scripts/hud.gd`, `scripts/pause_screen.gd`, `scripts/hangar_button.gd` | |
| The order of a run | `scripts/game.gd` | `open_storm_menu`, `start_storm`, `_step_storm`, `_on_gate_flown` |

**Built once, and only when opened.** The Storm Run's ships, gates and boss hulls are built the
first time the menu opens (`_ensure_storm_parts`), never while a run is flown, and never in a
campaign that does not open it. So the campaign's node count is what it was (`check_boss.gd`'s
budget is unchanged), and the extra nodes are counted by `check_storm.gd`.

**Cleared when a run ends.** At the results panel and when the boss is called nothing of the storm flies
on: no lane, mark, bolt, pulse or gate (`_end_practice`, `_on_boss_called`, `_calm`).

## Layout (#83)

Every line of text is in `StormScreen.lines()`, and the screen draws that list, so a check measures
what is really drawn: each line, with the font's own ascent and descent, stays 8 px inside its
box (the card, the boss box, the screen strip or the BACK button), and each jet's outline stays
inside its card and left of the words. Details that used to overflow: the boss boxes are 330 px wide
(BREAKWATER, "Sweeping walls of fire," and "rings of fire with gaps." did not fit in 290), and a card's
four facts end 12 px above its border. On the opening screen the four buttons are 88 px high, 94 px
apart (the last, STORM RUN, ends at y 930), and the box round every plane's and loaner's airframe,
projected to the screen, stays 8 px clear of them (it was under the button). The boss bar is 280 px wide, so it
stops short of "STORM 1 OF 2" and the lance timer beside it.

## Tests

All run in `bash tools/check.sh` (the self-test). Commands used while working:

```bash
G="C:/Users/me/Apps/Godot/Godot_v4.7.2-stable_win64_console.exe"
"$G" --headless --path . -- --selftest --only=storm     # only the Storm Run, a few minutes
"$G" --headless --path . -- --selftest --only=bosses    # only Breakwater and Tempest, under two minutes
"$G" --headless --path . -- --selftest --only=gates     # only the natural third gate, about a minute
"$G" --headless --path . --max-fps 8 -- --selftest --only=storm   # a slow browser's frame rate (#82)
"$G" --headless --path . -- --selftest                  # everything, as CI does
```

| File | What it checks |
|---|---|
| `check_loaners.gd` | what each card promises is what the jet flies (speed, roll, where the bolts go); that neither out-damages the Nighthawk by holding, tapping or twin shots; the temporary weapons; retry and return; that neither is a plane of the shop or a save |
| `check_storm.gd` | the menu through keyboard, gamepad and touch; the text of the menu inside its boxes, each jet clear of the words and of the opening screen's buttons, the boss bar clear of its corner; three lives; the stages; gates counted once; one shield that does not stack; **the third gate reaching the jet in both stages, with every ship shot at once and with none shot, and the shield from gates 2 and 3 (`check_natural_gates`)**; the HUD and banners; the results ("1 gate, 0 shields"); retry and exit; the run's nothing-saved rule (career, encounters, challenge times, settings) |
| `check_storm_foes.gd` | Skimmer and Beacon: a mark at least 1.2 s before any danger, a mark that does not follow, one crossing, bursts along the mark, a kill cancels what was pending, nothing left (ship, bolt, lane, mark or gate) at a wave's end or a death, the look |
| `check_storm_bosses.gd` | both bosses: every phase and its length, a warning at least 1.2 s before the first pulse and exactly where the danger will be, a clear sky at the warning and none of the boss's body in the way at the opening, the Breakwater's lane at three heights, the Tempest over eight cycles (half health is not below half; entered once; strike and radial alternate), dodging with both jets (the slower one too), a jet that stands still being hit, the same fight twice giving the same pulses, defeat (one `defeated`, one stage cleared, nothing left in the air), the last life lost in the middle of a fight (the pulses in the air go with the jet and nothing is fired behind the results), the campaign's five bosses and records unchanged |

**Slow frames (#82).** A browser that draws few frames a second runs up to 32 ticks per picture, more
than the menu's lock of 0.5 s, and menu keys are read once a picture. These checks press with
`_tap_key` (the key stays down across a picture) and the checks of timing ("right after") cap the ticks
a picture holds, as `check_hangar.gd` does (`FEW_TICKS`); HUD text is read after a picture. The game is
not changed. With `--max-fps 8` the Storm Run checks failed 23 of 623 before this, and all 745 pass now (the
extra checks are the ones added for #83).

`tools/check_rollback.py` (part of `check.sh`) does not change: the Storm Run adds no file to the save.

## Known limits

- Checked only by people, not yet done (#78 to #81): real thumbs on a phone choosing a jet, the
  `X` button on a real gamepad, how the Skimmer's 1.4 s warning and the Breakwater's lane feel at a
  phone's size, and whether the green gates, the amber lanes and the red marks can be told apart by
  a colour-blind player (they differ in shape too: posts, dashes and a reticle).
- The Storm Run is offered only in the first seconds of a run, like CONTROLS. A later version
  may add it to the end panel.
