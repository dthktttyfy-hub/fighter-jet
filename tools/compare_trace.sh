#!/usr/bin/env bash
# Proves that a refactor changed no gameplay. Plays the same scripted mission in this
# checkout and in another one (for example a worktree of main) and compares what
# happened: every kill, hit, pickup and stage change with its time and place, plus a
# digest of every ship, shot and pulse once a second. See scripts/mission_trace.gd.
#   bash tools/compare_trace.sh ../fighter-jet-main
# The other checkout needs scripts/mission_trace.gd and the --trace lines of
# scripts/main.gd; copy those two files into an older one first.
set -euo pipefail
cd "$(dirname "$0")/.."

GODOT="${GODOT:-$HOME/Apps/Godot/Godot_v4.7.2-stable_win64_console.exe}"
other="${1:-}"
[ -d "$other" ] || { echo "Usage: bash tools/compare_trace.sh <other checkout>"; exit 2; }
[ -f "$other/scripts/mission_trace.gd" ] || { echo "$other has no scripts/mission_trace.gd"; exit 2; }
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT

for place in "$other" .; do
	name="$([ "$place" = . ] && echo this || echo other)"
	(cd "$place" && timeout 300 "$GODOT" --headless --path . --import >/dev/null 2>&1 || true)
	(cd "$place" && timeout 300 "$GODOT" --headless --path . -- --trace="$out/$name.txt") | tail -n 1
done
if cmp -s "$out/this.txt" "$out/other.txt"; then
	echo "IDENTICAL: $(wc -l < "$out/this.txt") lines, the mission played the same."
else
	diff "$out/other.txt" "$out/this.txt" | head -40
	echo "DIFFERENT: see the lines above (< other checkout, > this one)."
	exit 1
fi
