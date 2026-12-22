#!/usr/bin/env bash
# Runs every automated check. Use it before each push; GitHub runs the same script.
#   bash tools/check.sh
#   GODOT=/path/to/godot bash tools/check.sh
set -euo pipefail
cd "$(dirname "$0")/.."

GODOT="${GODOT:-$HOME/Apps/Godot/Godot_v4.7.2-stable_win64_console.exe}"
# Windows has a "python3" that only opens the Store, so take the first one that really runs.
PYTHON=python3
"$PYTHON" -c "" 2>/dev/null || PYTHON=python
LOG="$(mktemp)"
trap 'rm -f "$LOG"' EXIT

# Godot can exit with 0 after a script or import error, so read its output as well.
run() {
	local name="$1"
	shift
	echo "== $name"
	if ! timeout 1500 "$GODOT" --headless --path . "$@" >"$LOG" 2>&1; then
		cat "$LOG"
		echo "FAILED: $name"
		exit 1
	fi
	cat "$LOG"
	if grep -qE '(^|[^A-Z])(ERROR|WARNING):' "$LOG"; then
		echo "FAILED: $name printed errors or warnings"
		exit 1
	fi
}

# The version and build time the game shows (needs the whole git history, not a shallow copy).
echo "== Build info"
"$PYTHON" tools/make_build_info.py
"$PYTHON" tools/check_build_info.py --self-test || { echo "FAILED: build info check"; exit 1; }
run "Import" --import
run "Self-test" -- --selftest
grep -q '^SELFTEST .* -> PASS' "$LOG" || { echo "FAILED: no PASS line"; exit 1; }
# The score every run reported must equal the score replayed from its own RUN lines.
"$PYTHON" tools/run_total.py "$LOG" || { echo "FAILED: run totals differ"; exit 1; }
# v2.19 put back on a save with the Kestrel in it, and this build again on top (#72). It runs
# the game of both builds on a save in a temporary user folder, so it takes about 5 minutes.
echo "== Rollback to v2.19"
"$PYTHON" tools/check_rollback.py --godot "$GODOT" || { echo "FAILED: rollback check"; exit 1; }
# The sound files must be exactly what tools/make_sounds.py makes, within the limits.
"$PYTHON" tools/make_sounds.py --check || { echo "FAILED: sound files"; exit 1; }

# The same for the landscape atlas.
"$PYTHON" tools/make_landscapes.py --check || { echo "FAILED: landscape atlas"; exit 1; }
echo "All checks passed."
