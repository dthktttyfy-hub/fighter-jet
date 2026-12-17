class_name CheckBuildInfo
extends RefCounted
## Self-test checks for the version and build time footer (docs/VERSIONING.md): what a
## good and a bad build_info.cfg look like, the text on screen, when it shows, and that it
## stays clear of every control. self_test.gd is the runner; it reaches its helpers through
## `_t` (see check_sides.gd). The numbers themselves are checked on the built folder by
## tools/check_build_info.py and tools/web_check.cjs.

const SAMPLE_COMMIT := "082ab39b35cc01e57312fc8517df00216b2edf60"
const SAMPLE_TIME := "2026-12-16T09:41:07-06:00"

var _t: Node


func _init(runner: Node) -> void:
	_t = runner


func _write(text: String) -> String:
	var path := "user://check_build_info.cfg"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
	return path


## Parsing and wording, with files made here, so no real build is needed.
func check_parsing() -> void:
	var good := BuildInfo.load_from(_write('[build]\nversion="1.15"\nbuilt_at="%s"\ncommit="%s"\n' % [SAMPLE_TIME, SAMPLE_COMMIT]))
	_t._expect(good.is_valid(), "a complete build_info file is valid")
	_t._expect(good.footer_text() == "v1.15 · built 2026-12-16 09:41 UTC-06:00 · 082ab39",
			"the footer reads version, local build time with its offset and commit (%s)" % good.footer_text())
	_t._expect(good.log_line() == "BUILD version=1.15 built_at=%s commit=%s" % [SAMPLE_TIME, SAMPLE_COMMIT],
			"the log line carries the three full values (%s)" % good.log_line())
	_t._expect(BuildInfo.readable_time("2026-01-02T03:04:05+05:30") == "2026-01-02 03:04 UTC+05:30",
			"a positive offset reads as UTC+05:30")
	_t._expect(BuildInfo.readable_time("2026-01-02T03:04:05Z") == "", "a time with no numeric offset is refused")
	var broken := {
		"no version": '[build]\nbuilt_at="%s"\ncommit="%s"\n' % [SAMPLE_TIME, SAMPLE_COMMIT],
		"no time": '[build]\nversion="1.15"\ncommit="%s"\n' % SAMPLE_COMMIT,
		"no commit": '[build]\nversion="1.15"\nbuilt_at="%s"\n' % SAMPLE_TIME,
		"version with a letter": '[build]\nversion="1.x"\nbuilt_at="%s"\ncommit="%s"\n' % [SAMPLE_TIME, SAMPLE_COMMIT],
		"version with three parts": '[build]\nversion="1.2.3"\nbuilt_at="%s"\ncommit="%s"\n' % [SAMPLE_TIME, SAMPLE_COMMIT],
		"time without offset": '[build]\nversion="1.15"\nbuilt_at="2026-12-16T09:41:07"\ncommit="%s"\n' % SAMPLE_COMMIT,
		"short commit": '[build]\nversion="1.15"\nbuilt_at="%s"\ncommit="082ab39"\n' % SAMPLE_TIME,
	}
	for name: String in broken:
		var info := BuildInfo.load_from(_write(broken[name]))
		_t._expect(not info.is_valid() and info.footer_text() == BuildInfo.DEV_TEXT,
				"a build_info file with %s shows the development text, not half a version" % name)
	var missing := BuildInfo.load_from("user://does_not_exist.cfg")
	_t._expect(not missing.is_valid() and missing.footer_text() == BuildInfo.DEV_TEXT,
			"no build_info file means a development build")


## The footer the game really shows comes from the packed file, and a file that is there
## has to be complete.
func check_shown() -> void:
	await _t._reset_run()
	var packed := BuildInfo.load_from()
	_t._expect(_t._hud.footer_text() == packed.footer_text(),
			"the HUD footer is the packed build info (%s)" % _t._hud.footer_text())
	if FileAccess.file_exists(BuildInfo.PATH) or ResourceLoader.exists(BuildInfo.PATH):
		_t._expect(packed.is_valid(), "the packed build_info.cfg is complete: %s" % packed.log_line())
	# After the hint has gone, play is clear of the footer.
	await _t._ticks(2)
	await _t._settle()
	if not _t._hud.is_hint_shown():
		_t._expect(not _t._hud.is_footer_shown(), "the footer is hidden while flying")
	# The game-over panel is a place to look it up at any time.
	await _t._lose_all_lives()
	await _t._settle()
	_t._expect(_t._hud.is_game_over_shown() and _t._hud.is_footer_shown(), "the footer shows on the game-over panel")
	await _t._reset_run()


## The footer sits inside the screen and clear of the stick, fire button, roll button, mute
## button and every HUD text, with the longest text (a 4-digit offset and a 3-digit merge count).
func check_layout() -> void:
	await _t._reset_run()
	var view: Vector2 = _t.get_viewport().get_visible_rect().size
	var hud: Hud = _t._hud
	var rect := hud.footer_rect()
	_t._expect(view == Vector2(720.0, 1280.0), "the footer layout is checked at 720x1280 (got %s)" % view)
	_t._expect(Rect2(Vector2.ZERO, view).encloses(rect), "the footer %s is inside the screen" % rect)
	_t._expect(rect.size.x <= view.x - 2.0 * Hud.MARGIN, "the footer text is not wider than the screen minus margins (%.0f)" % rect.size.x)
	_t._expect(rect.size.y >= float(Hud.FOOTER_SIZE), "the footer is at least %d px tall (%.0f)" % [Hud.FOOTER_SIZE, rect.size.y])
	_t._expect(Hud.FOOTER_SIZE >= 20, "the footer text is at least 20 px")
	var circles := [
		["stick", _t._joystick.base_centre(), TouchJoystick.BASE_RADIUS],
		["fire button", _t._fire_button.button_centre(), FireButton.BUTTON_RADIUS],
		["roll button", RollButton.CENTRE, RollButton.RADIUS],
	]
	for circle: Array in circles:
		var nearest := Vector2(clampf(circle[1].x, rect.position.x, rect.end.x), clampf(circle[1].y, rect.position.y, rect.end.y))
		_t._expect(nearest.distance_to(circle[1]) > float(circle[2]), "the footer is clear of the %s" % circle[0])
	_t._expect(not rect.intersects(MuteButton.AREA), "the footer is clear of the mute button")
	for name in ["Score", "Lives", "Level", "Stage", "Twin", "Hint", "BossBar", "Banner", "Alert", "GameOver"]:
		var node: Control = hud.find_child(name, true, false)
		if node != null and name != "GameOver":
			_t._expect(not rect.intersects(node.get_global_rect()), "the footer is clear of %s" % name)
