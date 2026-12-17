class_name BuildInfo
extends RefCounted
## Which build this is: the version, when it was built and from which commit. The values
## come from build_info.cfg, which tools/make_build_info.py writes once for each build and
## the export packs into the game. Without that file (running from the editor) the game
## says it is a development build. The start screen footer shows footer_text().
## docs/VERSIONING.md explains how the numbers are made.

const PATH := "res://build_info.cfg"
## What a development build says instead of a version.
const DEV_TEXT := "development build, not a release"

var version := ""
var built_at := ""
var commit := ""


## Reads the file at `path`. A missing or unreadable file gives an empty (development) result.
static func load_from(path := PATH) -> BuildInfo:
	var info := BuildInfo.new()
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return info
	info.version = str(file.get_value("build", "version", ""))
	info.built_at = str(file.get_value("build", "built_at", ""))
	info.commit = str(file.get_value("build", "commit", ""))
	return info


## True when version, time and commit are all there and well formed.
func is_valid() -> bool:
	return is_valid_version(version) and is_valid_time(built_at) and is_valid_commit(commit)


## "1.15": a series, a dot, the number of merges.
static func is_valid_version(text: String) -> bool:
	var pattern := RegEx.create_from_string("^[0-9]+\\.[0-9]+$")
	return pattern.search(text) != null


## "2026-12-16T09:41:07-06:00": date, time and the offset from UTC.
static func is_valid_time(text: String) -> bool:
	var pattern := RegEx.create_from_string("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}[+-][0-9]{2}:[0-9]{2}$")
	return pattern.search(text) != null


static func is_valid_commit(text: String) -> bool:
	var pattern := RegEx.create_from_string("^[0-9a-f]{40}$")
	return pattern.search(text) != null


## "2026-12-16 09:41 UTC-06:00" from an ISO time with an offset ("" when malformed).
static func readable_time(text: String) -> String:
	if not is_valid_time(text):
		return ""
	return "%s %s UTC%s" % [text.substr(0, 10), text.substr(11, 5), text.substr(19)]


## The line on the start screen.
func footer_text() -> String:
	if not is_valid():
		return DEV_TEXT
	return "v%s · built %s · %s" % [version, readable_time(built_at), commit.substr(0, 7)]


## One line for the browser console and logs, which the browser checks compare with build.json.
func log_line() -> String:
	return "BUILD version=%s built_at=%s commit=%s" % [version, built_at, commit]
