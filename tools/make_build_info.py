"""Makes build_info.cfg: the version and the build time that the game shows on screen.

    python tools/make_build_info.py                 write build_info.cfg in the project folder
    python tools/make_build_info.py --field version print one field of the written file
    python tools/make_build_info.py --check-git     only check that a version can be made

Run once by tools/build_web.sh before it exports, so the game and build.json get the same
values. build_info.cfg is made, never edited, and git ignores it.

version      "<series>.<merges>". The series is the number in the VERSION file (change it by
             hand for a big release). <merges> is the number of commits on the first-parent
             line of the current commit, which is the line of main: every merge into main adds
             exactly one, so no two merges share a version and it only goes up. A pull
             request's own checkout is the merge it would make, so it already shows the number
             its merge will get. Needs the whole history, not a shallow copy.
built_at     the time this script ran, with its UTC offset: 2026-12-16T09:41:07-06:00.
commit       the full commit hash.
"""
import argparse
import datetime
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "build_info.cfg"


def git(*args):
    done = subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True)
    if done.returncode != 0:
        sys.exit("FAILED: git %s: %s" % (" ".join(args), done.stderr.strip()))
    return done.stdout.strip()


def make():
    if git("rev-parse", "--is-shallow-repository") == "true":
        sys.exit("FAILED: this is a shallow copy of the repository, so the merges cannot be counted. "
                 "Fetch the whole history (git fetch --unshallow, or fetch-depth: 0 in CI).")
    series = (ROOT / "VERSION").read_text().strip()
    if not series.isdigit():
        sys.exit("FAILED: VERSION must hold one whole number, found %r" % series)
    merges = git("rev-list", "--count", "--first-parent", "HEAD")
    built = datetime.datetime.now().astimezone().replace(microsecond=0).isoformat()
    return {"version": "%s.%s" % (series, merges), "built_at": built, "commit": git("rev-parse", "HEAD")}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--field", help="print this field of the written file and stop")
    parser.add_argument("--check-git", action="store_true", help="make the values, print them, write nothing")
    args = parser.parse_args()
    if args.field:
        values = dict(line.replace('"', "").split("=", 1) for line in OUT.read_text().splitlines() if "=" in line)
        print(values[args.field])
        return
    values = make()
    if args.check_git:
        print(values)
        return
    OUT.write_text("[build]\n" + "".join('%s="%s"\n' % item for item in values.items()))
    print("Wrote %s: version %s, built %s, commit %s" % (OUT.name, values["version"], values["built_at"], values["commit"][:7]))


if __name__ == "__main__":
    main()
