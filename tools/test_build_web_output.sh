#!/usr/bin/env bash
# Checks that tools/build_web.sh never deletes or changes a folder it did not build.
# Everything happens in a new temporary folder, with harmless sentinel files.
#   bash tools/test_build_web_output.sh          refusals only (a few seconds, no export)
#   bash tools/test_build_web_output.sh --full   also builds into a new folder and rebuilds over it
set -euo pipefail
cd "$(dirname "$0")/.."

full=false
[ "${1:-}" = --full ] && full=true

scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT
failures=0
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; failures=$((failures + 1)); }

# A listing of every file with its size and checksum, to prove nothing changed.
# Names are read as data, never run as shell code.
fingerprint() {
	(cd "$1" && find . -print0 | sort -z | while IFS= read -r -d '' name; do
		if [ -L "$name" ]; then
			printf '%s -> %s\n' "$name" "$(readlink -- "$name")"
		elif [ -f "$name" ]; then
			printf '%s %s\n' "$name" "$(cksum <"$name")"
		else
			printf '%s\n' "$name"
		fi
	done)
}

# expect_refused NAME DIR [ARGS...]: the build must fail and leave DIR exactly as it was.
expect_refused() {
	local name="$1" dir="$2"; shift 2
	local before after
	before="$(fingerprint "$dir")"
	if bash tools/build_web.sh "$@" >"$scratch/log" 2>&1; then
		fail "$name: the build ran"
		cat "$scratch/log"
		return
	fi
	after="$(fingerprint "$dir")"
	if [ "$before" != "$after" ]; then
		fail "$name: the folder changed"
		diff <(echo "$before") <(echo "$after") || true
		return
	fi
	pass "$name: refused, nothing changed ($(grep FAILED "$scratch/log" | head -1))"
}

# 1. An unrelated folder with files in it.
mkdir -p "$scratch/notes/sub"
echo "keep me" >"$scratch/notes/sentinel.txt"
echo "keep me too" >"$scratch/notes/sub/sentinel.txt"
# A name that is shell code: it must be read as a name, never run.
echo "keep me" >"$scratch/notes/odd \$(touch ran-as-code) name.txt"
expect_refused "unrelated folder" "$scratch/notes" --out "$scratch/notes"

if [[ "$OSTYPE" == linux* ]]; then
	mkdir "$scratch/unusual-name"
	printf 'keep me\n' >"$scratch/unusual-name/"$'\n'
	expect_refused "folder with a newline-only entry" "$scratch/unusual-name" --out "$scratch/unusual-name"
fi

# 2. A folder with its own build.json that this script did not write.
mkdir -p "$scratch/other-site"
echo '{"commit": "someone else"}' >"$scratch/other-site/build.json"
echo "keep me" >"$scratch/other-site/index.html"
expect_refused "folder with a foreign build.json" "$scratch/other-site" --out "$scratch/other-site"

# 3. A file where the folder should be.
mkdir -p "$scratch/a-file"
echo "keep me" >"$scratch/a-file/site"
expect_refused "a file, not a folder" "$scratch/a-file" --out "$scratch/a-file/site"

# 4. The parent of the project, with a trailing slash and a .. in the path.
mkdir -p "$scratch/parent/project"
echo "keep me" >"$scratch/parent/sentinel.txt"
expect_refused "path with .. and /" "$scratch/parent" --out "$scratch/parent/project/../"

# 5. A link to an unrelated folder (skipped where links cannot be made).
mkdir -p "$scratch/linked"
echo "keep me" >"$scratch/linked/sentinel.txt"
if ln -s "$scratch/linked" "$scratch/link" 2>/dev/null && [ -L "$scratch/link" ]; then
	expect_refused "link to an unrelated folder" "$scratch/linked" --out "$scratch/link"
else
	echo "SKIP  link to an unrelated folder: this system made a copy, not a link"
fi

# 5b. A stamped build.json that is a link to another folder's build (where links work).
mkdir -p "$scratch/stamped" "$scratch/link-stamp"
printf '{\n  "tool": "fighter-jet tools/build_web.sh"\n}\n' >"$scratch/stamped/build.json"
echo "keep me" >"$scratch/link-stamp/sentinel.txt"
if ln -s "$scratch/stamped/build.json" "$scratch/link-stamp/build.json" 2>/dev/null && [ -L "$scratch/link-stamp/build.json" ]; then
	expect_refused "build.json that is a link" "$scratch/link-stamp" --out "$scratch/link-stamp"
else
	rm -f -- "$scratch/link-stamp/build.json"
	echo "SKIP  build.json that is a link: this system made a copy, not a link"
fi

# 5c. A folder named build.json that holds a stamp.
mkdir -p "$scratch/dir-stamp/build.json"
printf '"tool": "fighter-jet tools/build_web.sh"\n' >"$scratch/dir-stamp/build.json/x"
echo "keep me" >"$scratch/dir-stamp/sentinel.txt"
expect_refused "build.json that is a folder" "$scratch/dir-stamp" --out "$scratch/dir-stamp"

# 5d. A folder that cannot be read (where permissions apply; not as root, not on Windows).
mkdir -p "$scratch/locked"
echo "keep me" >"$scratch/locked/sentinel.txt"
chmod 000 "$scratch/locked"
if ! ls -A -- "$scratch/locked" >/dev/null 2>&1; then
	if bash tools/build_web.sh --out "$scratch/locked" >"$scratch/log" 2>&1; then
		fail "unreadable folder: the build ran"
	elif grep -q "cannot read" "$scratch/log"; then
		chmod 755 "$scratch/locked"
		grep -q "keep me" "$scratch/locked/sentinel.txt" && pass "unreadable folder: refused ($(grep FAILED "$scratch/log" | head -1))" \
			|| fail "unreadable folder: the sentinel changed"
	else
		fail "unreadable folder: refused for another reason"; cat "$scratch/log"
	fi
else
	echo "SKIP  unreadable folder: this system still lets us read it"
fi
chmod 755 "$scratch/locked"

# 6. Inside the project but outside build/: refused before anything is created.
inside="scripts/build-test-$$-$RANDOM"
expect_refused "inside the project, outside build/" "scripts" --out "$inside"
[ ! -e "$inside" ] && pass "inside the project: no folder created" || { fail "inside the project: $inside was created"; rm -rf -- "$inside"; }

# 7. build/ itself, which holds every build and build/.gdignore.
mkdir -p build
expect_refused "build/ itself" "build" --out build

if [ "$full" = true ]; then
	# 8. A new folder outside the project builds, and a second build replaces the first.
	site="$scratch/new-site"
	if bash tools/build_web.sh --out "$site" >"$scratch/log" 2>&1 && grep -q '"tool": "fighter-jet tools/build_web.sh"' "$site/build.json"; then
		pass "new folder: built and stamped"
	else
		fail "new folder: build failed"; cat "$scratch/log"
	fi
	echo "left over from an earlier build" >"$site/stale.txt"
	if bash tools/build_web.sh --out "$site" >"$scratch/log" 2>&1 && [ ! -e "$site/stale.txt" ] && [ -s "$site/index.wasm.gz" ]; then
		pass "earlier build: rebuilt over it, old files gone"
	else
		fail "earlier build: rebuild failed"; cat "$scratch/log"
	fi
	# 9. An empty folder that already exists.
	mkdir -p "$scratch/empty"
	if bash tools/build_web.sh --out "$scratch/empty" >"$scratch/log" 2>&1 && [ -s "$scratch/empty/index.html" ]; then
		pass "empty folder: built"
	else
		fail "empty folder: build failed"; cat "$scratch/log"
	fi
fi

# The sentinels are still there, unchanged.
[ ! -e "$scratch/notes/ran-as-code" ] || fail "a file name was run as shell code"
for file in notes/sentinel.txt notes/sub/sentinel.txt other-site/index.html a-file/site parent/sentinel.txt linked/sentinel.txt \
		link-stamp/sentinel.txt dir-stamp/sentinel.txt locked/sentinel.txt; do
	grep -q "keep me" "$scratch/$file" || fail "sentinel $file is gone or changed"
done

if [ "$failures" -eq 0 ]; then
	echo "Output folder checks passed."
else
	echo "FAILED: $failures output folder checks"
	exit 1
fi
