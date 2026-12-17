"""Checks the version and build time of a web build folder (docs/VERSIONING.md).

    python tools/check_build_info.py build/web          check one build
    python tools/check_build_info.py --self-test        prove the check rejects bad folders

A build passes only when build.json has a well formed version, build time (with its UTC
offset) and commit; the commit is the one checked out; the version is the one the merge rule
gives (VERSION series + merges on the first-parent line); the build time is not in the future
and not before its commit; and index.pck holds exactly the same three values, so the number
the game shows is the number in build.json. The browser checks (tools/web_check.cjs) then
compare these with what the running game prints and shows.
"""
import datetime
import json
import pathlib
import re
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
VERSION_RE = re.compile(r"^[0-9]+\.[0-9]+$")
TIME_RE = re.compile(r"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}[+-][0-9]{2}:[0-9]{2}$")
COMMIT_RE = re.compile(r"^[0-9a-f]{40}$")


def git(*args):
    done = subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True)
    return done.stdout.strip() if done.returncode == 0 else None


def expected_version():
    series = (ROOT / "VERSION").read_text().strip()
    merges = git("rev-list", "--count", "--first-parent", "HEAD")
    return "%s.%s" % (series, merges) if merges else None


def problems_in(folder, use_git=True):
    folder = pathlib.Path(folder)
    found = []
    try:
        info = json.loads((folder / "build.json").read_text())
    except (OSError, ValueError) as error:
        return ["build.json cannot be read: %s" % error]
    version, built_at, commit = (info.get(key) for key in ("version", "built_at", "commit"))
    for name, value, pattern in (("version", version, VERSION_RE), ("built_at", built_at, TIME_RE), ("commit", commit, COMMIT_RE)):
        if not isinstance(value, str) or not pattern.match(value):
            found.append("build.json %s is missing or malformed: %r" % (name, value))
    if found:
        return found
    when = datetime.datetime.fromisoformat(built_at)
    if when > datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(minutes=5):
        found.append("built_at %s is in the future" % built_at)
    if use_git:
        if commit != git("rev-parse", "HEAD"):
            found.append("build.json commit %s is not the checked out commit" % commit[:7])
        if version != expected_version():
            found.append("version %s is not the one the merge rule gives (%s)" % (version, expected_version()))
        committed = git("show", "-s", "--format=%cI", "HEAD")
        if committed and when < datetime.datetime.fromisoformat(committed) - datetime.timedelta(minutes=1):
            found.append("built_at %s is before its commit (%s)" % (built_at, committed))
    pack = folder / "index.pck"
    if not pack.is_file():
        found.append("index.pck is missing")
    else:
        data = pack.read_bytes()
        for key, value in (("version", version), ("built_at", built_at), ("commit", commit)):
            if ('%s="%s"' % (key, value)).encode() not in data:
                found.append("index.pck does not hold %s %s: the game would show another value" % (key, value))
    return found


def self_test():
    version, commit = expected_version(), git("rev-parse", "HEAD")
    now = datetime.datetime.now().astimezone().replace(microsecond=0)
    good = {"version": version, "built_at": now.isoformat(), "commit": commit}

    def folder(info, pack=None):
        path = pathlib.Path(tempfile.mkdtemp())
        (path / "build.json").write_text(json.dumps(info))
        values = pack if pack is not None else info
        (path / "index.pck").write_text("".join('%s="%s"\n' % item for item in values.items()))
        return path

    failures = []
    if problems_in(folder(good)):
        failures.append("a good folder was rejected: %s" % problems_in(folder(good)))
    bad = {
        "no version": {k: v for k, v in good.items() if k != "version"},
        "no built_at": {k: v for k, v in good.items() if k != "built_at"},
        "no commit": {k: v for k, v in good.items() if k != "commit"},
        "version with a letter": {**good, "version": "1.x"},
        "time with no offset": {**good, "built_at": now.isoformat()[:19]},
        "time in the future": {**good, "built_at": (now + datetime.timedelta(days=2)).isoformat()},
        "short commit": {**good, "commit": commit[:7]},
        "another commit": {**good, "commit": "0" * 40},
        "version from the wrong merge count": {**good, "version": "1.0"},
    }
    for name, info in bad.items():
        if not problems_in(folder(info)):
            failures.append("accepted: " + name)
    if not problems_in(folder(good, {**good, "version": "9.9"})):
        failures.append("accepted: the game holds another version than build.json")
    if not problems_in(pathlib.Path(tempfile.mkdtemp())):
        failures.append("accepted: no build.json")
    for line in failures:
        print("  FAIL: " + line)
    print("BUILD INFO self-test: %d bad folders, %d failures" % (len(bad) + 2, len(failures)))
    return not failures


def main():
    if sys.argv[1:] == ["--self-test"]:
        sys.exit(0 if self_test() else 1)
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    found = problems_in(sys.argv[1])
    for line in found:
        print("FAILED: " + line)
    if found:
        sys.exit(1)
    info = json.loads((pathlib.Path(sys.argv[1]) / "build.json").read_text())
    print("Build info ok: version %s, built %s, commit %s" % (info["version"], info["built_at"], info["commit"][:7]))


if __name__ == "__main__":
    main()
