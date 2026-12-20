# Game version and build time

**The rule:** every merge into `main` produces a game with its own number and its own build
date and time (with the time zone), and anyone can read them on the game's screen.
Nobody types them in. The build works them out.

## What you see

At the bottom of the start screen (while the controls hint shows) and on the game-over and
victory panels:

```
v1.15 · built 2026-12-16 09:41 UTC-06:00 · 082ab39
```

- `v1.15`: the game version. `1` is the series, `15` counts the merges into `main`.
- `built …`: when the build ran, in the builder's local time, with its offset from UTC.
- last part: the first 7 characters of the commit.

The footer is hidden while you fly, so it never covers the action. A build made without the
version file (for example opening the project in the Godot editor) says
`development build, not a release`.

`https://…/build.json` carries the full values: `version`, `built_at` (ISO 8601 with offset)
and `commit` (40 characters). The game also prints `BUILD version=… built_at=… commit=…` to the
browser console at startup.

## How it is made

| Part | Value | Where it comes from |
|---|---|---|
| series | `2` | the `VERSION` file in the repository root; raise it by hand for a big release |
| merges | 15 | `git rev-list --count --first-parent HEAD`; each merge adds exactly one |
| built_at | with offset | the clock when `tools/make_build_info.py` runs, once per build |
| commit | 40 characters | `git rev-parse HEAD` |

`tools/build_web.sh` runs `tools/make_build_info.py` once. It writes `build_info.cfg`
(ignored by git), which Godot packs into `index.pck` (`include_filter` in
`export_presets.cfg`), and the script copies the same values into `build.json`. The game
reads the packed file, so the screen and `build.json` cannot disagree.

The version needs the whole git history. A shallow clone is refused with a clear message
(`actions/checkout` uses `fetch-depth: 0` for that reason). In a pull request, GitHub's checks
build the merge result, so the number shown is the one the merge will get. A branch built on
your computer shows the number for that branch, which is provisional.

## What checks it

- `tools/check_build_info.py <build folder>` (a step in `.github/workflows/checks.yml` for
  `build/web` and `build/web-debug`): fails if `build.json` lacks `version`, `built_at` or
  `commit`; if they have the wrong form; if the time has no UTC offset, is in the future, or is
  before its commit; if the commit is not `HEAD`; if the version is not `VERSION` plus the merge
  count; or if `index.pck` holds different values than `build.json`.
- `python tools/check_build_info.py --self-test` (in `tools/check.sh`): proves the check
  rejects 11 kinds of bad build.
- `scripts/check_build_info.gd` (in the self-test): parsing, broken files fall back to the
  development text, the HUD shows exactly what is packed, hidden while flying, shown on the
  game-over panel, and the footer stays on screen and clear of the stick, fire, roll and mute
  controls.
- `tools/web_check.cjs`: the `BUILD` line the game prints in a real browser must equal
  `build.json`.

## Before sign-off and on release

1. Read `version` and `built_at` in `build/web/build.json` and write them in the review or
   release note.
2. Open the game: the same text is at the bottom of the start screen.
3. After deploying, repeat on the live site (`/build.json` and the screen).

## Series history

- **1** (v1.1 to v1.17): up to and including the credits shop, SR-71, five bosses, Snipers
  and Weavers, weapon drops and the floating stick (#53, #58, #59).
- **2** (from v2.18): raised because builds of the unmerged branches (v1.18, v1.19) were
  published before those changes reached `main`, where the same work counted as only v1.17.
  Series 2 keeps the live number going up. To avoid a repeat, publish builds made from `main`.

## Limits

- The footer shows only on the start hint (first run of a session) and the end panels, not
  during play.
- Two builds of the same commit share a version and differ only in time.
