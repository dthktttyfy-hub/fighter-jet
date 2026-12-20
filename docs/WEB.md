# The browser version

The same Godot project also runs in a web page, so the game can be played in Safari on an
iPhone. There is one project and one set of scenes; only the export differs.

| | Desktop | Browser |
|---|---|---|
| Renderer | Mobile (Vulkan) | Compatibility (WebGL 2) |
| Threads | Yes | No, so no special server headers are needed |
| Output | `play.cmd`, or a Windows `.exe` | A folder of static files, `build/web/` |
| Oldest supported | — | iOS 16.4, and current Chrome, Firefox and Edge |

## Build it

Install the web export templates once. In the editor: **Editor → Manage Export Templates →
Download and Install**. Or download `Godot_v4.7.2-stable_export_templates.tpz` from the
Godot release, check it against `SHA512-SUMS.txt`, and copy `templates/version.txt`,
`templates/web_nothreads_release.zip` and `templates/web_nothreads_debug.zip` into
`%APPDATA%/Godot/export_templates/4.7.2.stable/` (Windows) or
`~/.local/share/godot/export_templates/4.7.2.stable/` (Linux).

```bash
bash tools/build_web.sh            # the site, in build/web
bash tools/build_web.sh --debug    # a debug site in build/web-debug, which can run the self-test
```

The script stops with `FAILED` if Godot prints an error or warning, or if any file is too big
for Cloudflare Pages. It ends by listing every file and the total download, then
`Built build/web: version <v>, <time>, commit <commit>`. `build/web/build.json` records the
game `version`, the `built_at` time with its UTC offset, the commit and whether there
were uncommitted changes (see [VERSIONING.md](VERSIONING.md)). Two builds of the same commit on
the same machine differ only in their build time, which is in `build.json` and in the game file
`index.pck`. On a fresh checkout (as in GitHub's checks) `index.pck` also differs in random IDs
that Godot gives scene nodes when it first imports them. So release the folder that was tested;
do not build it again.

`build/web/` is the whole site: upload that folder as it is. Builds must go in `build/` or
outside the project, because `build/.gdignore` stops Godot from importing them.

Each build replaces everything in its folder, so `--out DIR` only accepts a folder that does
not exist yet, is empty, or holds an earlier build from this script (its `build.json` says so).
Any other folder is refused before anything in it is touched, as are links and `build/` itself.
`bash tools/test_build_web_output.sh` checks this with harmless files in a temporary folder;
add `--full` to also build into a new folder and rebuild over it.

## Test it

The test loads the built site in a real browser engine, waits for the game, and fails on any
error. It needs Playwright, installed once outside the project:

```bash
npm install --prefix ../tools-web playwright@1.65.1
npx --prefix ../tools-web playwright install chromium webkit
export NODE_PATH=../tools-web/node_modules

node tools/web_check.cjs build/web                       # Chromium, 450 x 800 window
node tools/web_check.cjs build/web --browser webkit --iphone --safe-area 47,0,34,0
node tools/web_check.cjs build/web-debug --selftest      # all self-test checks, in the browser
node tools/web_check.cjs build/web --shot shot.png       # also save a picture
```

Other options: `--landscape` (with `--iphone`), `--viewport 1280x720`, `--headed` (show the
window). It prints the load time, renderer, canvas size, frame rate and whether the picture
has real content, then `"problems": []` when everything passed.

**Play test (M2).** `web_check` proves the page loads; `play_check` proves the game can be
played. It fights until three drones are down, stops firing until the last life is lost,
restarts the way a player would and checks the new run starts at score 0 and scores its
first kill as 10. On a desktop it holds `Space` and taps the arrow keys; with `--iphone` it
uses two fingers at once, one on the stick and one on FIRE, and restarts with a tap. If the
first restart press comes before the 0.7 s lockout has passed in game time (a browser without a
graphics card can run the game at a third of real speed), it presses again, up to four times,
and reports the count as `presses`.

```bash
node tools/play_check.cjs build/web
node tools/play_check.cjs build/web --browser webkit --iphone --shots play/   # also save pictures
node tools/play_check.cjs https://example.pages.dev --browser webkit --iphone  # a deployed build
```

It prints each step, then `"problems": []` and `"pass": true` when everything passed; otherwise
it exits with 1. It takes about 30 seconds, because it waits for the drones to win. It is not
part of GitHub's checks yet, so run it before merging a gameplay change.

**Full mission.** `mission_check` writes a small test save (1000 CR) into the empty browser
storage, flies level 1 from the start to its boss, checks that the hangar holds the save plus what
the run paid in, buys the Raptor and gear with the normal input (and is refused HOMING
without the rack), equips the Raptor, takes off, rolls through a ship in level 2, loses the run on
purpose and starts again in the Raptor without the gear. Then it loads the page twice more to see
the balance and the chosen plane come back from the browser's storage, changing plane in the hangar
visit each time. Every browser it opens starts with empty storage, so it never meets a real save.
It sees the jet in the drawn picture and presses normal keys or
touches; the place to be in every stage is in its `ROUTES` table, with the reason beside it, so
a changed wave needs its route changed there. Two things end it with an error besides a failed
step: a hit in the unarmed wave 2, and a ship or Diver ring drawn against a side.

WebKit draws only about ten pictures a second on a computer without Apple's graphics, so its pilot
sometimes meets a ship in wave 2 that the faster Chromium one avoids. `mission_check` already tries up
to three times. If only that step fails in WebKit, run it once more; a second failure, or any other one,
is real.

```bash
node tools/mission_check.cjs build/web --gpu --log mission.log            # keyboard
node tools/mission_check.cjs build/web --gpu --iphone --shots play/       # two thumbs, with pictures
node tools/mission_check.cjs build/web --browser webkit --iphone          # Safari's engine
python tools/run_total.py --any mission.log                               # recompute the scores
```

**Three fingers.** `touch_check` puts the stick, FIRE and mute down in every order and lifts them
in every order, starts with mute as the very first touch, and mutes on the game-over panel.

```bash
node tools/touch_check.cjs build/web --gpu
node tools/touch_check.cjs build/web --browser webkit
```

**Fine steering (#57).** `touch_check --steering` measures the left stick the way a thumb uses it, in
CSS points (the unit of an iPhone screen; on an iPhone 13 one point is 2.2 view units). It reads the
game's own numbers, not the picture: with `?stick-probe` in the address, any build prints a
`STICK f=… held=… mv=… v=… p=… top=…` line every physics tick (the stick's vector, the jet's speed
and place, its top speed) and draws the thumb's distance and the share of full speed above the
stick. It measures:

- a thumb landing 0 to 30 pt off the middle and staying still,
- a slide from the middle, 1 pt at a time,
- a sloppy landing (8 pt right, 6 pt down) and small slides from there,
- diagonals at 30, 45 and 60 degrees,
- a push 45 pt right, then back 2 pt at a time,
- full speed, and the stop when the thumb lifts.

It prints the numbers and `"problems"`. It exits with 1 when a landing moves the jet, a slide needs
more than 5 pt to start, a diagonal is off by more than a degree, the jet keeps full speed for more
than 4 pt after the thumb comes back, full deflection is short of top speed, or the jet takes more
than 3 ticks to stop. A crash cuts a part short; that part is measured again in a new run.

```bash
node tools/touch_check.cjs build/web --steering
node tools/touch_check.cjs build/web --steering --browser webkit
```

Emulated iPhone 13 (390 x 664, safe area 47/34), the same in Chromium and WebKit:

| Measure | Before (1398e72) | After (#57) |
|---|---|---|
| Thumb lands 6 / 10 / 15 / 20 pt off the middle | 6% / 26% / 51% / 77% of full speed | 0 (the middle moves to the thumb) |
| Sloppy landing 8 pt right, 6 pt down | 26% at once | 0; 1% after a 4 pt slide |
| Slide: first movement / full speed | 5 pt / 25 pt (20 pt of range) | 4 pt / 30 pt (26 pt of range) |
| Slide 10 / 15 / 20 pt | 26% / 51% / 77% | 16% / 33% / 53% |
| Diagonals 30 / 45 / 60 degrees | exact | exact |
| Back from 45 pt right: slows / stops / turns / full left | 22 / 42 / 50 / 70 pt | 2 / 26 / 34 / 58 pt |
| Full deflection | 9 units/s | 9 units/s |
| Thumb lifts | stops in 2 ticks, 0.05 units | stops in 2 ticks, 0.05 units |

What changed: the stick's middle goes where the thumb lands, so landing never moves the jet; past full
travel the middle follows the thumb, so sliding back slows the jet at once; the travel grew from about
25 to 29 pt and the dead middle shrank from 20% to 12%; and a curve gives finer control at low speed
(half travel gives 36% speed instead of 43%). The ring is drawn where the thumb landed and goes back
home when it lifts. Near the left and bottom edges the middle stays a full travel (about 29 pt) inside,
so a thumb in the corner still reaches full speed both ways. The price: a thumb landing closer than that
to the left or bottom edge (the outer rim of the drawn ring, or beyond it) starts the jet gently away
from the middle, as the old stick did everywhere.

**Fine steering on a real iPhone.** The emulator proves the arithmetic, not the feel. It sends perfect
touch points at the frame rate the computer runs, in a desktop browser engine, and it cannot show:
how much a real thumb's contact point jitters, how often Safari reports a moving touch (an iPhone can
show 120 pictures a second while the game reads input 60 times), iOS edge swipes (Back, Home, Control
Centre) taking a touch near the corner, or the real Safari address bar and safe areas. Check these on
the phone with the release you test, one change at a time:

1. Open the build with `?stick-probe` added to the address (for example `…/index.html?stick-probe`).
   The numbers above the stick show the thumb's distance from the middle in view units and the share of
   full speed.
2. Put the thumb down anywhere on the stick and hold it still: the share stays 0% and the jet stays put.
3. Slide very slowly right: the share starts within a few points (about the width of a pencil line)
   and rises smoothly to 100%. Note any jump of more than about 10% between two looks.
4. Push hard past the ring, then come back a little: the jet slows at once.
5. Try diagonals and a full circle: the jet follows without sticking to the axes.
6. Start a touch in the far lower-left corner: no iOS gesture takes it, and full speed is reachable
   both ways.
7. Hold FIRE with the right thumb and tap ROLL and mute while steering: each finger keeps its job.
8. Lift the thumb at full speed: the jet stops at once.
9. Open the address without `?stick-probe` and play a level: the steering feels the same, and the
   version footer still shows on the start screen.

Write down the iPhone model, iOS version, Safari or home-screen app, and what each step showed. A
problem that the emulator measurement does not show is a physical one (touch sampling, contact jitter
or a gesture), and the probe's numbers on the phone tell which.

**Sound.** `sound_check` measures the audio signal, see [SOUND.md](SOUND.md).

**One at a time, on a quiet computer.** The pilot reacts in real time, so a second check, an export or
a self-test beside it makes the mission and touch checks fail without a fault in the game, and
WebKit can lose its drawing context. After a failure, first look for other work on the computer,
then run the same check on the release folder and on the live address in turns: a fault in the
game or the upload shows up again and again, a busy computer does not.

These checks share `tools/browser_play.cjs`: the web server, opening the game, and the keys and
thumbs. GitHub runs `web_check` and `sound_check`. It does not run the others, because its
computers have no graphics card and draw too slowly to play a whole mission on.

GitHub runs the same builds and tests on every pull request, in the **Browser build** job.
The finished site is attached to the run as the `fighter-jet-web` artifact, with screenshots
in `web-screenshots`.

**Emulated is not real.** `--iphone` gives WebKit an iPhone 13's screen size, pixel ratio and
touch, on a PC. It does not test Safari's memory limits, a real GPU, battery, or how the game
feels. Frame rates on a PC without a graphics card (Chromium here uses a software renderer)
say nothing about a phone. Report emulated and physical iPhone results separately, and name
the iPhone model and iOS version for a physical test.

To try it by hand, serve the folder and open the address:

```bash
python -m http.server 8000 --directory build/web
```

Browsers allow some features only on `https://` addresses or on this computer itself, so for
a test on a real iPhone use the review deployment rather than this local server.

## How the page works

`web/shell.html` is Godot 4.7.2's default page (`godot.html` inside
`web_nothreads_release.zip`) with three changes. When Godot is upgraded, compare it with the
new default page and carry over fixes.

1. **The engine is compressed.** Godot's engine file, `index.wasm`, is 39.5 MB, and Cloudflare
   Pages refuses files over 25 MiB. The build packs it to `index.wasm.gz` (about 10 MB), and
   the page unpacks it in the browser (`DecompressionStream`, iOS 16.4 or later). If the
   server already unpacks it, or only `index.wasm` is there, the page still works. A host
   must serve `index.wasm.gz` as it is, not unpacked or re-packed.
2. **The page owns the screen edges.** The canvas is the largest 9:16 rectangle that fits
   inside the iPhone's safe area (clear of the notch, the rounded corners and the home bar),
   centred, with the sky colour (#6194d1, the same as `web/shell.html`) around it. So the whole 720 × 1280 game view is always safe,
   and the game itself does not need to know about safe areas. The canvas size is a whole
   number of 9 × 16 screen-pixel steps, so Godot adds no black lines.
3. **The page does not move.** No scrolling, zooming, pull-to-refresh, text selection or
   long-press menu.

If the game's size in `project.godot` changes, change `GAME_SIZE` in `web/shell.html` to match;
`build_web.sh` checks this.

### Test switches

| Add to the address | Effect |
|---|---|
| `?safe-area=47,0,34,0` | Pretend the safe-area insets are 47, 0, 34, 0 px (top, right, bottom, left), as on an iPhone 13 in portrait |
| `?selftest` | Run the self-test in the page (debug builds only; release builds ignore it) |

## Size

A release build is about 11.2 MB to download, almost all of it the engine:

| File | Bytes |
|---|---|
| `index.wasm.gz` | 10,084,286 |
| `index.js` | 279,815 |
| `index.pck` (the game) | 798,580 |
| everything else | 60,416 |
