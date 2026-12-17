# Sound effects and the mute button (#39)

Thirteen short effects, no music and no engine loop. The game plays the same without any of this: `SoundFx` listens to
signals and nothing in `Game` knows it exists.

## What plays when

| Sound | Starts when | Signal it listens to |
|---|---|---|
| `shot` | once per volley (a twin volley is still one sound) | `Game.volley_fired` |
| `explosion` | a ship breaks up from a shot | `Game.ship_destroyed` |
| `diver_lock` | a Diver locks on | `Game.diver_locked` |
| `player_hit` | a life is lost | `Game.player_hit` |
| `crystal` | the jet takes a crystal | `Game.crystal_collected` |
| `boss_warning` | the boss starts to charge | `Boss.phase_changed` (`WARNING`) |
| `boss_hit` | the open eye takes damage | `Boss.damaged` (health above 0) |
| `boss_shield` | a shot hits the shield (duller, quieter) | `Boss.shield_hit` |
| `roll` | the jet rolls | `Game.jet_rolled` |
| `level_clear` | the boss of a level falls and the hangar follows | `Game.level_cleared` |
| `upgrade` | an upgrade or another plane is taken | `Game.loadout_changed` |
| `victory` | the last boss falls | `Game.victory` |
| `game_over` | the last life is lost | `Game.run_ended` |

## Change, add or regenerate a sound

1. **Volume, importance and voices** live in one table: `SoundFx.SOUNDS` in `scripts/sound_fx.gd`
   (`volume_db`, `priority`, `voices`). The files all peak at -4 dBFS, so this table is the only place to balance them.
2. **The sound itself** is made by `tools/make_sounds.py` (Python standard library only, fixed seed, the same bytes
   every run). Change a recipe there, then run `python tools/make_sounds.py` and commit the new `assets/sounds/*.wav`.
   Godot makes the `.wav.import` files; they are set to `compress/mode=0` so the sound stays plain 16-bit.
3. **A new sound**: add a recipe in `make_sounds.py`, a row in `SoundFx.SOUNDS`, and a line that plays it
   (a signal handler in `sound_fx.gd`). The self-test fails if a file has no row or a row has no file.
4. `python tools/make_sounds.py --check` (run by `tools/check.sh`) regenerates into a temporary folder and compares:
   the files must be identical, mono 16-bit, at most 1.6 s each, peak at most -3 dBFS, start and end at silence,
   and all files together under 400 KB (now 319,408 bytes).

## Volumes

Read them in `SoundFx.SOUNDS`; this document does not repeat them so there is one table to keep right.

## How it behaves

- **Voices.** A fixed set of 8 players is built once. The last `RESERVED` (2) free ones are only for important sounds, so a hit,
  a Diver lock or the boss warning finds one; if all are busy an important sound takes the quietest, oldest one.
  Each sound also has its own limit (a shot may use 2 voices). Nothing is created while playing.
- **First input.** Browsers keep a page silent until the first key or touch. Nothing plays, and nothing is queued, before
  that press, so sounds missed earlier do not all play at once. There is no "sound on" step.
- **Background.** A hidden page (or lost focus) stops every voice and keeps the game quiet until it is back.
- **No audio device or a refusing browser.** The players play nothing and nothing is logged as an error.
- **Mute.** A speaker button at the top right (`scenes/ui/mute_button.tscn`, 96 x 96 touch area at the top right, under
  the lives text and clear of the stick and fire button) or the `M` key (the `mute` action in `project.godot`). The icon shows sound waves when on and a
  cross when muted ([on](art/mute-on.png), [muted](art/mute-off.png)). It works on any screen, including the final panels,
  never fires, steers or restarts (even with a finger on the stick or fire), never takes keyboard focus, and lasts until the page reloads.

## Known limits

- **How it sounds is not proven by the tests.** They prove the right sound starts once at the right moment, the signal in a
  real browser, the limits and the mute. Whether the sounds are pleasant and well balanced needs the owner's ears; change
  the table above if not.
- **iPhone silent switch.** Web audio on iPhone follows the ring/silent switch in some cases. Whether the game is heard with
  the switch on silent needs a check on the owner's phone; it cannot be tested here.
- `node tools/sound_check.cjs build/web [--browser webkit --iphone] [--minutes 5]` measures the signal inside a real page (silent before the first input, a signal after firing, silent when muted or hidden). `--minutes` plays on over several runs and checks that as many sounds start at the end as at the beginning and that none is left running when it goes quiet. The WebKit that Playwright ships for Windows has no Web Audio, so there it can only prove the page runs and stays quiet without errors; the CI WebKit (Linux) may measure it.
- Sound is not tested on a physical device; the web checks measure the audio signal inside the page.
