# Working on Fighter Jet

How a change gets from an idea to `main`. The design documents say *what* to build; this
says *how we work*.

## The flow

```
roadmap milestone ─▶ issue ─▶ branch ─▶ pull request ─▶ checks + review ─▶ owner approves ─▶ merge
```

1. **Milestone.** Each [GitHub milestone](https://github.com/dthktttyfy-hub/fighter-jet/milestones)
   matches a stage in [ROADMAP.md](docs/ROADMAP.md) and ends in something playable.
2. **Issue.** Every change starts with an issue that has a goal, a scope and acceptance
   criteria someone else could check. Put it in a milestone and label it.
3. **Branch.** Branch from an up-to-date `main`. Never commit to `main` directly.
4. **Build.** Add the behaviour and its check (`scripts/check_*.gd`) together.
5. **Pull request.** Open it against `main`, fill in the template and link the issues with
   `Closes #12`.
6. **Review.** Someone other than the author compares the change with each acceptance
   criterion and runs it. Passing checks alone are not a review.
7. **Merge.** Only after the repository owner says so for that pull request. If the code
   changes after approval, run the checks again and say what changed. Every merge gets its
   own game version and build time automatically (see [docs/VERSIONING.md](docs/VERSIONING.md));
   nobody types them in.
8. **Clean up.** Confirm the checks pass on `main`, that the release build's `build.json`
   shows a new `version` and `built_at`, and that the same text shows at the bottom of the
   start screen and the game-over panel. Delete the branch, and close the
   milestone once all its issues are done.

### Who does what

| Role | Responsibility |
|---|---|
| Owner | Decides priorities, plays the result, approves merges and releases |
| Software Architect | Design documents, consequential technical decisions, art pipeline |
| Senior Software Engineer | Issues and acceptance criteria, independent review, integration |
| Software Developer | Implements issues, adds checks, opens pull requests |

Whoever writes a change, someone else reviews it.

## Names

| Thing | Format | Example |
|---|---|---|
| Branch | `type/issue-short-name` | `feat/12-bullet-pool` |
| Branch covering several issues | `type/first-last-short-name` | `feat/2-7-m1-flying-jet` |
| Commit subject | `type: what changed (#issue)` | `feat: add the bullet pool (#12)` |

Types: `feat`, `fix`, `docs`, `art`, `ci`, `chore`. One issue per pull request is the
default. Group issues only when they cannot be tried separately.

## Set up

You need Git (with Git Bash on Windows) and **Godot 4.7.2**, the standard build rather than
.NET. Blender 4.5 LTS is only needed for models.

```bash
git clone https://github.com/dthktttyfy-hub/fighter-jet.git
cd fighter-jet
bash tools/check.sh
```

The scripts look for Godot in the laptop location listed in the [README](README.md). Anywhere
else, set `GODOT` to the program's path:

```bash
GODOT=/path/to/godot bash tools/check.sh
```

On Windows, use the file ending in `_console.exe` for checks; the other one prints nothing.

## Check a change

| What | Command | When |
|---|---|---|
| All automated checks | `bash tools/check.sh` | Before every push |
| Storm Run only | `"$GODOT" --headless --path . -- --selftest --only=storm` (`--only=bosses` for its two bosses, `--only=gates` for the natural third gate, `--max-fps 8` for a slow browser's frame rate) | While working on [docs/STORM_RUN.md](docs/STORM_RUN.md); `check.sh` and GitHub always run everything |
| Browser version | `bash tools/build_web.sh`, then `node tools/web_check.cjs build/web` ([docs/WEB.md](docs/WEB.md)) | Changes to `web/`, the export, rendering, materials or input |
| Play it | `play.cmd`, or F5 in the editor | Any change you can see or feel |
| Save a picture | `"$GODOT" --path . -- --shot=C:/somewhere/shot.png` (add `--hold=move_left` to hold a move action for 0.4 s first, to capture a banked jet) | Any visual change; add it to the PR |
| Fight pictures | add `--combat` to `--shot` for a staged fight (drones, shots, muzzle flash), or `--game-over` for the game over screen; `--touch-ui` shows the stick and FIRE button | Changes to shots, drones, the HUD or touch controls |
| Play the web build | `node tools/play_check.cjs build/web`, and again with `--browser webkit --iphone` ([docs/WEB.md](docs/WEB.md)) | Any gameplay change: firing, drones, scoring, lives, restart, touch |
| Fly the whole mission | `node tools/mission_check.cjs build/web --gpu`, with `--iphone`, and with `--browser webkit` ([docs/WEB.md](docs/WEB.md)) | Changes to a wave, an enemy, the jet, the boss or the score |
| Three fingers at once | `node tools/touch_check.cjs build/web --gpu` | Changes to the stick, FIRE, the mute button or restart |
| Fine steering | `node tools/touch_check.cjs build/web --steering`, and with `--browser webkit` ([docs/WEB.md](docs/WEB.md)) | Changes to the stick, the jet's speed or touch input |
| Frame rate | `"$GODOT" --path . --print-fps --quit-after 900` | Any change that adds models, effects or lights |

A slow frame rate can come from the laptop rather than the game. A nearly flat battery or a
power-saving plan slows the processor a lot. Before you blame a change, measure the same command on
`main` and on an empty Godot project. If they are slow too, the machine is the cause.

`check.sh` imports the project, then runs the self-test: it starts the real game, flies it
with simulated input and compares the result with the design numbers. It then runs
`tools/check_rollback.py`, which plays the last release (v2.19) and this build on one save in a
temporary user folder, to prove a rollback loses no progress. It must end with
`All checks passed.` GitHub runs the same script on every pull request.

### Adding a self-test check

1. Write a `check_something()` function in the `scripts/check_*.gd` file of its topic and call it from
   `_run()` in `scripts/self_test.gd`. A new topic gets a new file.
2. Use numbers from GAME_DESIGN.md, not the constants in the code. Otherwise a wrong constant
   checks itself and passes.
3. Break the behaviour on purpose once and confirm that the check fails. Then undo the break.

### Which test scripts ship with the game

A test that needs the engine is a script in `scripts/` (`self_test.gd` and its
`check_*.gd` parts, `screenshot.gd`). A test
that plays the finished build from outside is a script in `tools/`, which is never exported.

The engine scripts are all in both web packages, because both come from the one export preset
and the debug package must run the self-test in a browser. Only `scripts/main.gd` opens them,
and only in a debug build, so a player can never start one. They cost under 1 % of the
download; a second preset to leave them out would have to be kept equal by hand.

Keep only checks that run in every change. A one-off comparison belongs in the pull request
that needed it, not in the game.

### What the checks cannot see

They run without a display, so they say nothing about how the game looks, feels or performs.
Play it, and state in the pull request what you tried.

## Code conventions

- Files and folders `snake_case`, nodes `PascalCase`, signals past tense (`enemy_killed`).
- Type every variable, parameter and return value.
- Read input through actions such as `move_left`, never raw keys.
- **+X is right, +Y is up the screen, +Z points at the camera.** Most Godot 2D examples have
  Y pointing down.
- Commit the `.uid` and `.import` files that Godot creates next to scripts and assets. Never
  commit `.godot/`.
- Update the design documents in the same pull request when the code departs from them.

## Versions

The version is `config/version` in `project.godot`. Milestone M1 is `0.1.0`, M2 is `0.2.0`,
and so on; fixes between milestones raise the last number. Raise it before merging the pull
request that completes a milestone.
