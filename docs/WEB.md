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
