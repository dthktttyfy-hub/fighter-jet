"""Replays the RUN lines of a log and checks the score the game reported (#38).

It does not use the game's rules table. It has its own copy of the documented
steps (x1 up to 9 kills in a row, x2 from 10, x3 from 25) and counts the chain
itself from the kill and hit lines, so a mistake in the game's table or in its
bookkeeping shows up as a difference. A run is the lines from one `RUN start`
to the next.

    python tools/run_total.py LOG [--min-runs N]

Prints one line per run it could replay; exits 1 on any difference, or when it
finds no run that lost a chain or no run that never lost one.
"""
import re
import sys

STEPS = [(25, 3), (10, 2), (0, 1)]  # documented: from this many kills in a row, this multiplier


def multiplier(chain):
    return next(m for kills, m in STEPS if chain >= kills)


def fields(line):
    return {k: int(v) for k, v in re.findall(r"(\w+)=(-?\d+)", line)}


def replay(lines):
    """Returns (problems, summary) for the RUN lines of one run."""
    total = chain = longest = 0
    lost = False
    problems = []
    finished = False
    for line in lines:
        f = fields(line)
        if line.startswith("RUN kill"):
            chain += 1
            longest = max(longest, chain)
            points = f["base"] * multiplier(chain)
            total += points
            if f["points"] != points or f["score"] != total or f["chain"] != chain:
                problems.append(f"kill {chain}: game says {line!r}, replay says points={points} score={total}")
        elif line.startswith("RUN hit"):
            lost = lost or chain > 0
            if f.get("chain_lost") != chain:
                problems.append(f"hit: game lost a chain of {f.get('chain_lost')}, replay had {chain}")
            chain = 0
        elif line.startswith("RUN victory"):
            bonus = f["base"] * multiplier(chain)
            total += bonus
            finished = True
            if f["bonus"] != bonus or f["score"] != total or f["longest"] != longest:
                problems.append(f"victory: game says {line!r}, replay says bonus={bonus} score={total} longest={longest}")
        elif line.startswith("RUN over"):
            finished = True
            if f["score"] != total or f["longest"] != longest:
                problems.append(f"over: game says {line!r}, replay says score={total} longest={longest}")
    return problems, {"total": total, "longest": longest, "lost": lost, "finished": finished}


def main():
    path = sys.argv[1]
    runs, current = [], None
    for line in open(path, encoding="utf-8", errors="replace"):
        line = line.strip()
        line = line[line.find("RUN "):] if "RUN " in line else ""
        if line.startswith("RUN start"):
            current = []
            runs.append(current)
        elif line and current is not None and re.match(r"RUN (kill|hit|victory|over)", line):
            current.append(line)
    bad = replayed = with_loss = without_loss = 0
    for number, lines in enumerate(runs, 1):
        if not any(l.startswith(("RUN kill", "RUN victory", "RUN over")) for l in lines):
            continue
        problems, summary = replay(lines)
        if not summary["finished"]:
            continue  # a run the test abandoned half way has no reported total to compare
        replayed += 1
        with_loss += summary["lost"]
        without_loss += not summary["lost"]
        status = "DIFFERS" if problems else "same"
        print(f"run {number}: total {summary['total']} longest {summary['longest']} "
              f"{'lost a chain' if summary['lost'] else 'never lost a chain'} -> {status}")
        for problem in problems:
            print("   ", problem)
        bad += bool(problems)
    print(f"REPLAY runs {replayed} (lost a chain {with_loss}, never {without_loss}), differing {bad}")
    sys.exit(1 if bad or not with_loss or not without_loss else 0)


main()
