#!/usr/bin/env bash
# Builds the browser version into a folder you can upload to any static web host.
#   bash tools/build_web.sh                  release build in build/web
#   bash tools/build_web.sh --debug          debug build in build/web-debug (can run ?selftest)
#   bash tools/build_web.sh --out DIR        choose the folder
# Needs Godot 4.7.2 and its web export templates; see docs/WEB.md.
set -euo pipefail
cd "$(dirname "$0")/.."

GODOT="${GODOT:-$HOME/Apps/Godot/Godot_v4.7.2-stable_win64_console.exe}"
# Cloudflare Pages refuses files over 25 MiB.
MAX_FILE_BYTES=$((25 * 1024 * 1024))

mode=release
out=""
while [ $# -gt 0 ]; do
	case "$1" in
		--debug) mode=debug ;;
		--out) out="$2"; shift ;;
		*) echo "Unknown option: $1"; exit 2 ;;
	esac
	shift
done
[ -n "$out" ] || out="build/web$([ "$mode" = debug ] && echo -debug || true)"

LOG="$(mktemp)"
trap 'rm -f "$LOG"' EXIT

# Godot can exit with 0 after an error, so read its output as well (as tools/check.sh does).
godot() {
	if ! timeout 300 "$GODOT" --headless --path . "$@" >"$LOG" 2>&1; then
		cat "$LOG"
		echo "FAILED: godot $*"
		exit 1
	fi
	if grep -qE '(^|[^A-Z])(ERROR|WARNING):' "$LOG"; then
		cat "$LOG"
		echo "FAILED: godot $* printed errors or warnings"
		exit 1
	fi
}

echo "== Page shape"
# web/shell.html sizes the canvas to the game's shape, so it must match the project.
width="$(sed -n 's/^window\/size\/viewport_width=//p' project.godot)"
height="$(sed -n 's/^window\/size\/viewport_height=//p' project.godot)"
grep -q "const GAME_SIZE = \[$width, $height\];" web/shell.html || {
	echo "FAILED: set GAME_SIZE in web/shell.html to [$width, $height] to match project.godot"
	exit 1
}

case "$(mkdir -p "$out" && cd "$out" && pwd)/" in
	"$(pwd)/build/"*) ;;
	"$(pwd)/"*) echo "FAILED: build inside build/ or outside the project, or Godot imports the build"; exit 1 ;;
esac
# Keep Godot from importing earlier builds (their icons) into the game.
mkdir -p build
: >build/.gdignore

echo "== Import"
godot --import

echo "== Export ($mode) to $out"
rm -rf "$out"
mkdir -p "$out"
# Godot resolves the export path against the project folder.
godot "--export-$mode" Web "$(cd "$out" && pwd)/index.html"

for file in index.html index.js index.wasm index.pck; do
	[ -s "$out/$file" ] || { echo "FAILED: the export has no $file"; exit 1; }
done

echo "== Compress the engine"
# -n leaves out the time stamp, so the same engine gives the same file.
gzip -9 -n "$out/index.wasm"

# Only what the page loads. The service worker and offline page are for the
# installable-app option, which is off.
rm -f "$out/index.service.worker.js" "$out/index.offline.html" "$out/index.manifest.json"

commit="$(git rev-parse HEAD 2>/dev/null || echo unknown)"
dirty="$([ -n "$(git status --porcelain 2>/dev/null)" ] && echo true || echo false)"
godot_version="$("$GODOT" --version 2>/dev/null | tr -d '\r' | tail -1)"
cat >"$out/build.json" <<EOF
{
  "commit": "$commit",
  "uncommitted_changes": $dirty,
  "mode": "$mode",
  "godot": "$godot_version"
}
EOF

echo "== Files"
too_big=0
total=0
while IFS= read -r -d '' file; do
	size=$(wc -c <"$file")
	total=$((total + size))
	printf '%12d  %s\n' "$size" "${file#"$out"/}"
	if [ "$size" -gt "$MAX_FILE_BYTES" ]; then
		echo "FAILED: ${file#"$out"/} is over 25 MiB, the Cloudflare Pages limit"
		too_big=1
	fi
done < <(find "$out" -type f -print0 | sort -z)
printf '%12d  total download\n' "$total"
[ "$too_big" -eq 0 ] || exit 1

echo "Built $out from $commit"
