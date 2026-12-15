#!/usr/bin/env bash
# Runs every automated check. Use it before each push; GitHub runs the same script.
#   bash tools/check.sh
#   GODOT=/path/to/godot bash tools/check.sh
set -euo pipefail
cd "$(dirname "$0")/.."

GODOT="${GODOT:-$HOME/Apps/Godot/Godot_v4.7.2-stable_win64_console.exe}"
LOG="$(mktemp)"
trap 'rm -f "$LOG"' EXIT

# Godot can exit with 0 after a script or import error, so read its output as well.
run() {
	local name="$1"
	shift
	echo "== $name"
	if ! timeout 420 "$GODOT" --headless --path . "$@" >"$LOG" 2>&1; then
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

run "Import" --import
run "Self-test" -- --selftest
grep -q '^SELFTEST .* -> PASS' "$LOG" || { echo "FAILED: no PASS line"; exit 1; }
echo "All checks passed."
