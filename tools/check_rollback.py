#!/usr/bin/env python3
"""Puts the last released build (v2.19) back on top of a save that has the Kestrel in it,
and upgrades again (#72).

It runs the real game scene of two builds, this one and v2.19 (taken from git with
`git archive`, so nothing in the repository changes), against one save in a user folder
of its own, and checks what each build finds and leaves:

  1. v2.19 earned the save: it reads, and nothing is set aside.
  2. This build upgrades it, buys the Kestrel in the hangar and equips it.
  3. v2.19 reads that save, flies a run with its guns firing, and saves what it earned.
     It must not call the save damaged, and its CR must be the CR the Kestrel left,
     plus the score of the run.
  4. This build reads it again: the Kestrel is still owned, equipped when v2.19 changed
     nothing and otherwise left to the choice v2.19 made, the CR is what v2.19 saved
     (no CR taken twice, none lost), and the Kestrel is not sold again.

    python tools/check_rollback.py [--godot PATH] [--old REV] [--new REV] [--keep]

--new REV tests that revision of the game instead of the files here, which shows the
check failing on the build before this fix (9525e66). The user's own save is never
touched: APPDATA and XDG_DATA_HOME point at a temporary folder, and the script stops
before it writes anything if Godot would use another one.
"""
import argparse
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
# In a folder with a .gdignore, so that the project does not import it as a game script.
DRIVER = REPO / "tools" / "rollback" / "driver.gd"
V219 = "4e4b935"
GODOT_DEFAULT = Path.home() / "Apps" / "Godot" / "Godot_v4.7.2-stable_win64_console.exe"
# The same rule as tools/check.sh: an engine error or warning in the output is a failure.
PROBLEM = re.compile(r"(^|[^A-Z])(ERROR|WARNING):")
STATE = re.compile(r"^ROLLBACK state (\w+) cr=(-?\d+) owned=(\S*) selected=(\S*) best=(-?\d+) score=(-?\d+) notice=(.*)$")
STEP = re.compile(r"^ROLLBACK step (\S+) ok=(true|false)$")

SEED = {"version": 1, "cr": 9000, "owned": ["nighthawk", "raptor", "spirit"], "selected": "raptor",
        "best_level": 4}
PRICE = 5000

failures: list[str] = []
checks = 0


def expect(condition: bool, label: str) -> None:
    global checks
    checks += 1
    if condition:
        print(f"  ok    {label}")
    else:
        print(f"  FAIL  {label}")
        failures.append(label)


def find_godot(given: str | None) -> str:
    for candidate in (given, os.environ.get("GODOT"), str(GODOT_DEFAULT), shutil.which("godot")):
        if candidate and (Path(candidate).exists() or shutil.which(candidate)):
            return candidate
    sys.exit("Godot was not found: pass --godot PATH or set GODOT.")


def export_tree(revision: str, folder: Path) -> Path:
    """The files of a git revision, without touching the working tree or the index."""
    data = subprocess.run(["git", "archive", "--format=tar", revision], cwd=REPO, check=True,
                          stdout=subprocess.PIPE).stdout
    folder.mkdir(parents=True)
    with tarfile.open(fileobj=io.BytesIO(data)) as archive:
        try:
            archive.extractall(folder, filter="data")
        except TypeError:  # a Python without extraction filters
            archive.extractall(folder)
    return folder


class Build:
    """One project folder, and the way to run the driver in it."""

    def __init__(self, name: str, folder: Path, godot: str) -> None:
        self.name = name
        self.folder = folder
        self.godot = godot

    def run(self, env: dict[str, str], *arguments: str, timeout: int = 900) -> list[str]:
        command = [self.godot, "--headless", "--path", str(self.folder), *arguments]
        done = subprocess.run(command, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                              encoding="utf-8", errors="replace", timeout=timeout)
        lines = done.stdout.splitlines()
        problems = [line for line in lines if PROBLEM.search(line)]
        if done.returncode != 0 or problems:
            print("\n".join(lines[-40:]))
            sys.exit(f"{self.name}: Godot exited with {done.returncode}, {len(problems)} error lines")
        return lines

    def drive(self, env: dict[str, str], mode: str, *more: str) -> tuple[dict, list[tuple[str, bool]]]:
        lines = self.run(env, "--script", str(DRIVER), "--", f"--mode={mode}", *more)
        states = {}
        steps = []
        for line in lines:
            if match := STATE.match(line):
                label, cr, owned, selected, best, score, notice = match.groups()
                states[label] = {"cr": int(cr), "owned": owned.split(",") if owned else [], "selected": selected,
                                 "best": int(best), "score": int(score), "notice": notice}
            elif match := STEP.match(line):
                steps.append((match.group(1), match.group(2) == "true"))
        if "loaded" not in states or "done" not in states:
            print("\n".join(lines[-40:]))
            sys.exit(f"{self.name}: the driver did not finish in mode {mode}")
        return states, steps


class Save:
    """The user folder one build pair shares."""

    def __init__(self, root: Path) -> None:
        self.root = root
        self.env = dict(os.environ, APPDATA=str(root), XDG_DATA_HOME=str(root), HOME=os.environ.get("HOME", str(root)))
        self.folder: Path | None = None

    def locate(self, build: Build) -> None:
        lines = build.run(self.env, "--script", str(DRIVER), "--", "--mode=where")
        where = next(line for line in lines if line.startswith("ROLLBACK where "))[len("ROLLBACK where "):]
        folder = Path(where.strip()).resolve()
        if not folder.is_relative_to(self.root.resolve()):
            sys.exit(f"Godot would use {folder}, outside the temporary folder {self.root}: stopping before anything is written.")
        self.folder = folder
        folder.mkdir(parents=True, exist_ok=True)

    def path(self, name: str) -> Path:
        assert self.folder is not None
        return self.folder / name

    def read(self, name: str) -> dict | None:
        path = self.path(name)
        return json.loads(path.read_text(encoding="utf-8")) if path.exists() else None

    def text(self, name: str) -> str | None:
        path = self.path(name)
        return path.read_text(encoding="utf-8") if path.exists() else None

    def leftovers(self) -> list[str]:
        return sorted(item.name for item in self.folder.iterdir() if item.suffix in (".bad", ".tmp"))


def first_shape(save: Save, label: str, cr: int, selected: str) -> None:
    """career.json is what v2.19 itself writes: five fields, planes it knows."""
    data = save.read("career.json")
    expect(data is not None and sorted(data) == ["best_level", "cr", "owned", "selected", "version"]
           and data["cr"] == cr and data["selected"] == selected
           and all(plane in ("nighthawk", "raptor", "spirit", "sr71") for plane in data["owned"]),
           f"{label}: career.json has the five fields of v2.19, {cr} CR, {selected} equipped ({data})")


def scenario(name: str, old: Build, new: Build, root: Path, v219_chooses: str | None) -> None:
    print(f"\n== {name}")
    save = Save(root)
    save.locate(new)
    save.path("career.json").write_text(json.dumps(SEED, separators=(",", ":")), encoding="utf-8")

    # 1. A save v2.19 can read.
    states, _ = old.drive(save.env, "state")
    first = states["done"]
    expect(first["cr"] == 9000 and first["owned"] == SEED["owned"] and first["selected"] == "raptor"
           and first["notice"] == "" and not save.leftovers(), "v2.19 reads the starting save and sets nothing aside")

    # 2. This build: upgrade, buy and equip.
    states, steps = new.drive(save.env, "hangar", "--steps=buy:kestrel,choose:kestrel")
    bought = states["done"]
    expect(steps[0] == ("visit", True) and ("buy:kestrel", True) in steps and ("choose:kestrel", True) in steps,
           f"this build visits the hangar, buys and equips the Kestrel ({steps})")
    expect(states["loaded"] == first, "this build reads the starting save as v2.19 does")
    expect(bought["cr"] == 9000 - PRICE and "kestrel" in bought["owned"] and bought["selected"] == "kestrel",
           f"it has the Kestrel equipped and {9000 - PRICE} CR left")
    first_shape(save, "after the purchase", 9000 - PRICE, "raptor")
    more = save.text("career_more.json")
    expect(more is not None and "kestrel" in more and not save.leftovers(),
           f"the Kestrel is kept in a second file, with nothing set aside or left half written ({more})")

    # 3. v2.19 again, and it flies and saves.
    if v219_chooses is not None:
        states, steps = old.drive(save.env, "hangar", f"--steps=choose:{v219_chooses}")
        expect(("choose:" + v219_chooses, True) in steps, f"v2.19 equips the {v219_chooses}")
    states, _ = old.drive(save.env, "play", "--seconds=25")
    loaded, played = states["loaded"], states["done"]
    expect(loaded["cr"] == 9000 - PRICE and loaded["notice"] == "" and "kestrel" not in loaded["owned"]
           and loaded["selected"] == (v219_chooses or "raptor"),
           f"v2.19 reads the save with the Kestrel in it: {loaded['cr']} CR, {loaded['selected']}, no notice")
    expect(played["score"] > 0, f"v2.19's run earned a score ({played['score']})")
    expect(played["cr"] == 9000 - PRICE + played["score"],
           f"v2.19 banked the run: {9000 - PRICE} + {played['score']} = {played['cr']} CR")
    expect(not [item for item in save.leftovers()], f"v2.19 set nothing aside ({save.leftovers()})")
    expect(save.text("career_more.json") == more, "and the second file is as this build left it")
    saved = (v219_chooses or "raptor")
    first_shape(save, "after v2.19", played["cr"], saved)

    # 4. This build once more.
    states, steps = new.drive(save.env, "hangar", "--steps=buy:kestrel")
    again = states["loaded"]
    expect(again["cr"] == played["cr"] and again["notice"] == "" and again["owned"].count("kestrel") == 1
           and sorted(again["owned"]) == sorted(SEED["owned"] + ["kestrel"]),
           f"this build finds the Kestrel owned once, with v2.19's {played['cr']} CR (found {again['cr']})")
    expect(again["selected"] == (v219_chooses or "kestrel"),
           f"and {(v219_chooses or 'the Kestrel')} equipped: v2.19's choice wins, else the Kestrel (found {again['selected']})")
    expect(("buy:kestrel", False) in steps and states["done"]["cr"] == played["cr"],
           "the Kestrel is not sold twice and no CR is taken")
    if v219_chooses is not None:
        states, steps = new.drive(save.env, "hangar", "--steps=choose:kestrel")
        expect(("choose:kestrel", True) in steps and states["done"]["selected"] == "kestrel",
               "the Kestrel can be equipped again")
        first_shape(save, "after equipping it again", played["cr"], v219_chooses)
        states, _ = old.drive(save.env, "state")
        back = states["done"]
        expect(back["cr"] == played["cr"] and back["notice"] == "" and back["selected"] == v219_chooses
               and not save.leftovers(), "and v2.19 still reads the save, with the same CR and its own plane")
        states, _ = new.drive(save.env, "state")
        expect(states["done"]["selected"] == "kestrel" and states["done"]["cr"] == played["cr"]
               and "kestrel" in states["done"]["owned"], "and so does this build, with the Kestrel equipped")
    else:
        first_shape(save, "at the end", played["cr"], "raptor")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--godot")
    parser.add_argument("--old", default=V219, help="the build to put back (default: v2.19)")
    parser.add_argument("--new", help="a git revision to test instead of the files here")
    parser.add_argument("--keep", action="store_true", help="keep the temporary folder")
    given = parser.parse_args()
    godot = find_godot(given.godot)

    work = Path(tempfile.mkdtemp(prefix="fj_rollback_"))
    print(f"working in {work}")
    try:
        old = Build(f"v2.19 ({given.old})", export_tree(given.old, work / "old"), godot)
        new = Build("this build" if not given.new else f"build {given.new}", REPO if not given.new
                    else export_tree(given.new, work / "new"), godot)
        for build in (old, new):
            if build.folder != REPO or not (REPO / ".godot").exists():
                build.run(dict(os.environ, APPDATA=str(work / "import"), XDG_DATA_HOME=str(work / "import")),
                          "--import", timeout=1500)
        scenario("v2.19 plays on, nothing changed in the hangar", old, new, work / "user_a", None)
        scenario("v2.19 equips another plane", old, new, work / "user_b", "spirit")
    finally:
        if given.keep:
            print(f"kept {work}")
        else:
            shutil.rmtree(work, ignore_errors=True)
    print(f"\n{checks} checks, {len(failures)} failed")
    for label in failures:
        print(f"  FAIL  {label}")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
