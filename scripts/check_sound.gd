class_name CheckSound
extends RefCounted
## Self-test checks for #39, sound effects and the mute button: the files, the
## sound each event starts, the voices at the busiest moment, the first-input lock,
## and the mute button on the screen, on a final panel and with other fingers down.
## self_test.gd is the runner; it builds this group and reaches its helpers through
## `_t` (see check_sides.gd).
##
## The headless run has no audio device, so these checks prove what the game asks
## its players to do. The real signal in a browser is measured by tools/sound_check.cjs.

const MAX_SECONDS := 1.6
const PEAK_LIMIT_DB := -3.0
const TOTAL_LIMIT_BYTES := 400 * 1024
## A wave file is its samples plus this header; an export only holds the samples.
const WAV_HEADER_BYTES := 44
## A press on the key that is neither a game key nor M.
const NEUTRAL_KEY := KEY_F13

var _t: Node
var _sound: SoundFx


func _init(runner: Node) -> void:
	_t = runner
	_sound = runner._main.get_node("SoundFx")


func _all_plays() -> int:
	var total := 0
	for sound: String in SoundFx.SOUNDS:
		total += _sound.plays(sound) + _sound.dropped(sound)
	return total


## Presses and releases a key and lets the engine deliver both.
func _press_key(code: Key) -> void:
	for pressed in [true, false]:
		var key := InputEventKey.new()
		key.physical_keycode = code
		key.pressed = pressed
		Input.parse_input_event(key)
	await _t._settle()


# --- The files -----------------------------------------------------------------


func check_files() -> void:
	# ResourceLoader lists the sounds the way the game loads them, so this also works in
	# an export, where only the imported copies exist.
	var found: Array[String] = []
	for file in ResourceLoader.list_directory(SoundFx.SOUND_FOLDER):
		if file.ends_with(".wav"):
			found.append(file.get_basename())
	found.sort()
	var wanted: Array = SoundFx.SOUNDS.keys()
	wanted.sort()
	_t._expect(found == wanted, "every sound in the table has a file and every file a row (%s vs %s)" % [found, wanted])
	var total := 0
	for sound: String in SoundFx.SOUNDS:
		var path := "%s%s.wav" % [SoundFx.SOUND_FOLDER, sound]
		var stream := load(path) as AudioStreamWAV
		_t._expect(stream != null, "%s loads as a wave sound" % sound)
		if stream == null:
			continue
		total += stream.data.size() + WAV_HEADER_BYTES
		_t._expect(not stream.stereo and stream.format == AudioStreamWAV.FORMAT_16_BITS,
				"%s is mono and 16-bit" % sound)
		_t._expect(stream.get_length() > 0.04 and stream.get_length() <= MAX_SECONDS,
				"%s is short (%.2f s)" % [sound, stream.get_length()])
		var peak := 0
		var data := stream.data
		for i in range(0, data.size() - 1, 2):
			peak = maxi(peak, absi(data.decode_s16(i)))
		var peak_db := 20.0 * log(float(peak) / 32768.0) / log(10.0)
		_t._expect(peak_db <= PEAK_LIMIT_DB, "%s peaks at %.1f dBFS (limit %.0f)" % [sound, peak_db, PEAK_LIMIT_DB])
		_t._expect(data.decode_s16(0) == 0 and data.decode_s16(data.size() - 2) == 0,
				"%s starts and ends at silence, so it cannot click" % sound)
		var info: Dictionary = SoundFx.SOUNDS[sound]
		_t._expect(float(info["volume_db"]) <= 0.0 and int(info["voices"]) >= 1,
				"%s has a volume and a voice limit in the table" % sound)
	_t._expect(total < TOTAL_LIMIT_BYTES, "all sound files together are %d bytes (limit %d)" % [total, TOTAL_LIMIT_BYTES])
	_t._expect(SoundFx.RESERVED < SoundFx.VOICES, "some voices are left for the quiet sounds")
	print("SOUND %d files, %d bytes in all, %d voices (%d kept for important sounds)" % [
			wanted.size(), total, SoundFx.VOICES, SoundFx.RESERVED])


## A browser with no Web Audio (some embedded WebKit builds) cannot play anything: the
## sound stays quiet, nothing is counted and nothing breaks. The checks that need real
## playback are skipped there, and this one runs instead.
func check_unavailable() -> void:
	await _t._reset_run()
	await _press_key(NEUTRAL_KEY)
	var before := _all_plays()
	_t._expect(not _sound.play("player_hit") and not _sound.play("shot") and _all_plays() == before and _sound.voices_busy() == 0,
			"with no Web Audio nothing plays and nothing is counted")
	_t._game.ship_destroyed.emit()
	_t._expect(_all_plays() == before, "with no Web Audio a game event starts nothing")
	print("SOUND skipped the playback checks: this browser has no Web Audio")


# --- First input ----------------------------------------------------------------


## A fresh SoundFx plays nothing and queues nothing until the first press.
func check_first_input() -> void:
	if not _sound.is_available():
		await check_unavailable()
		return
	await _t._reset_run()
	var fresh := SoundFx.new()
	fresh.name = "SoundFxFresh"
	fresh.game_path = NodePath("../Game")
	_t._main.add_child(fresh)
	_t._game.lives = 1000
	_t._game.ship_destroyed.emit()
	_t._game.player_hit.emit(2)
	_t._expect(fresh.plays("explosion") == 0 and fresh.plays("player_hit") == 0 and not fresh.is_unlocked(),
			"nothing plays before the first press")
	await _press_key(NEUTRAL_KEY)
	await _t._ticks(2)
	_t._expect(fresh.is_unlocked() and fresh.plays("explosion") == 0,
			"the first press unlocks sound and does not play what was missed")
	_t._game.ship_destroyed.emit()
	_t._expect(fresh.plays("explosion") == 1, "after the first press sounds play")
	_t._main.remove_child(fresh)
	fresh.free()
	_t._expect(_t._game.ship_destroyed.get_connections().size() == 1, "a removed SoundFx leaves no connection behind")


# --- Each event, one sound --------------------------------------------------------


func _expect_once(label: String, sound: String, trigger: Callable, others := PackedStringArray()) -> void:
	var before := {}
	for name: String in SoundFx.SOUNDS:
		before[name] = _sound.plays(name) + _sound.dropped(name)
	await trigger.call()
	await _t._ticks(2)
	for name: String in SoundFx.SOUNDS:
		var now: int = _sound.plays(name) + _sound.dropped(name) - int(before[name])
		var wanted := 1 if name == sound or others.has(name) else 0
		_t._expect(now == wanted, "%s: %s is asked for %d times (wanted %d)" % [label, name, now, wanted])


func check_events() -> void:
	if not _sound.is_available():
		await check_unavailable()
		return
	await _press_key(NEUTRAL_KEY)
	await _t._ticks(2)
	_t._expect(_sound.is_unlocked() and not _sound.muted, "sound is unlocked and on for the event checks")
	var game: Game = _t._game
	var jet: Vector2 = _t._player_position()

	await _t._reset_run()
	game.lives = 1000
	_t._player.position.x = -4.0
	await _expect_once("a volley", "shot", func() -> void:
		game.guns.update(0.0, Vector2(-4.0, -6.0), true))
	game.guns.reset()
	game.guns.start_twin()
	var volleys := [0]
	var count_volleys := func(_twin: bool) -> void: volleys[0] += 1
	game.volley_fired.connect(count_volleys)
	var shots_before := game.guns.shots_fired
	await _expect_once("a twin volley", "shot", func() -> void:
		game.guns.update(0.0, Vector2(-4.0, -6.0), true))
	game.volley_fired.disconnect(count_volleys)
	_t._expect(volleys[0] == 1 and game.guns.shots_fired - shots_before > 2,
			"a twin volley is one sound for %d shots" % (game.guns.shots_fired - shots_before))

	await _t._reset_run()
	game.lives = 1000
	await _expect_once("a ship shot down", "explosion", func() -> void:
		var ship := game.enemies.launch_scout(Vector2(3.0, 3.0))
		game.guns.fire_shot(ship.at(), false))

	await _t._reset_run()
	game.lives = 1000
	await _expect_once("a Diver locking on", "diver_lock", func() -> void:
		var diver := game.enemies.launch_diver(3.0)
		var ticks := 0
		while diver.phase != Diver.Phase.LOCK and ticks < 400:
			await _t._ticks(1)
			ticks += 1)

	await _t._reset_run()
	game.lives = 1000
	await _expect_once("a life lost", "player_hit", func() -> void:
		game.enemies.launch_scout(jet))

	await _t._reset_run()
	game.lives = 1000
	await _expect_once("a crystal collected", "crystal", func() -> void:
		game.crystals.drop(jet))

	await _t._reset_run()
	game.lives = 1000
	await _expect_once("the boss charging", "boss_warning", func() -> void:
		game.skip_to_wave(4)
		await _t._until_phase(Boss.Phase.WARNING))

	await _t._until_phase(Boss.Phase.EXPOSED)
	var boss: Boss = game.boss
	boss.health = 5
	_t._player.position.x = boss.position.x
	await _expect_once("a shot on the open eye", "boss_hit", func() -> void:
		game.guns.fire_shot(Vector2(boss.position.x, boss.position.y - 0.9), false))

	await _t._until_phase(Boss.Phase.GUARD)
	await _expect_once("a shot on the shield", "boss_shield", func() -> void:
		game.guns.fire_shot(Vector2(boss.position.x, boss.position.y - 0.9), false))

	await _t._until_phase(Boss.Phase.EXPOSED)
	boss.health = 1
	await _expect_once("the boss falling", "level_clear", func() -> void:
		game.guns.fire_shot(Vector2(boss.position.x, boss.position.y - 0.9), false))
	await _t._ticks(int(Game.HANGAR_DELAY * 60.0) + 5)
	game.career.cr = 1000
	await _expect_once("an upgrade picked", "upgrade", func() -> void:
		game.buy_gear(Catalog.ENGINE))

	await _t._start_boss(1000, Levels.count())
	await _t._until_phase(Boss.Phase.EXPOSED)
	boss.health = 1
	await _expect_once("the last boss falling", "victory", func() -> void:
		game.guns.fire_shot(Vector2(boss.position.x, boss.position.y - 0.9), false))

	await _t._reset_run()
	await _expect_once("a barrel roll", "roll", func() -> void:
		_t._player.roll(0.0))

	await _t._reset_run()
	game.lives = 1
	await _expect_once("the last life lost", "game_over", func() -> void:
		game.enemies.launch_scout(jet), PackedStringArray(["player_hit"]))
	await _t._reset_run()


# --- The busiest moment --------------------------------------------------------------


func check_voices() -> void:
	if not _sound.is_available():
		await check_unavailable()
		return
	await _t._reset_run()
	var nodes: int = _t.get_tree().get_node_count()
	var children := _sound.get_child_count()
	_sound.stop_all()
	# Everything quiet at once, more than there are voices.
	for i in 12:
		_sound.play("shot")
		_sound.play("explosion")
		_sound.play("crystal")
		_sound.play("boss_hit")
	_t._expect(_sound.voices_busy() <= SoundFx.VOICES - SoundFx.RESERVED,
			"quiet sounds never take the last %d voices (%d busy of %d)" % [SoundFx.RESERVED, _sound.voices_busy(), SoundFx.VOICES])
	var before := {}
	for name: String in ["diver_lock", "player_hit", "boss_warning"]:
		before[name] = _sound.plays(name)
	_t._expect(_sound.play("diver_lock") and _sound.play("player_hit") and _sound.play("boss_warning"),
			"the Diver lock, a hit and the boss warning still play at the busiest moment")
	for name: String in before:
		_t._expect(_sound.plays(name) == int(before[name]) + 1, "%s played once more" % name)
	# Even with every voice taken, an important sound takes a quiet one.
	for i in 12:
		_sound.play("player_hit")
		_sound.play("diver_lock")
		_sound.play("boss_warning")
		_sound.play("victory")
		_sound.play("game_over")
	_t._expect(_sound.play("player_hit"), "an important sound plays even with every voice taken")
	_t._expect(_sound.get_child_count() == children and _sound.voice_count() == SoundFx.VOICES
			and _t.get_tree().get_node_count() == nodes, "the set of players did not grow (%d voices)" % _sound.voice_count())
	_t._expect(_sound.dropped("shot") > 0, "shots gave way (%d dropped)" % _sound.dropped("shot"))
	_sound.stop_all()
	_t._expect(_sound.voices_busy() == 0, "stopping leaves no voice playing")


# --- Hidden page and mute ----------------------------------------------------------------


func check_hidden_and_mute() -> void:
	if not _sound.is_available():
		await check_unavailable()
		return
	await _t._reset_run()
	_sound.stop_all()
	_sound.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	var before := _all_plays()
	_t._expect(not _sound.play("player_hit") and _all_plays() == before and _sound.voices_busy() == 0,
			"a page in the background plays nothing")
	_sound.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	_t._expect(_sound.play("player_hit"), "sound works again when the page returns")
	_sound.stop_all()

	_t._game.lives = 1000
	_sound.play("game_over")
	_sound.set_muted(true)
	_t._expect(_sound.muted and _sound.voices_busy() == 0, "muting stops what is playing")
	var muted_before := _all_plays()
	await _t._ticks(1)
	_t._game.guns.update(0.0, Vector2(0.0, -6.0), true)
	_t._game.player_hit.emit(2)
	_t._game.ship_destroyed.emit()
	_t._expect(_all_plays() == muted_before, "events start no sound while muted")
	_sound.set_muted(false)
	_t._game.ship_destroyed.emit()
	_t._expect(not _sound.muted and _sound.plays("explosion") > 0 and _sound.voices_busy() == 1, "unmuting brings sound back")
	_sound.stop_all()


func _mute_centre() -> Vector2:
	return MuteButton.AREA.get_center()


func check_mute_button() -> void:
	var button: MuteButton = _t.get_tree().get_first_node_in_group("mute_button")
	_t._expect(button != null and button.focus_mode == Control.FOCUS_NONE, "the mute button never takes keyboard focus")
	await _t._reset_run()
	_sound.set_muted(false)
	_t._game.lives = 1000

	# Touch during play.
	await _t._touch_event(5, _mute_centre(), true)
	await _t._settle()
	_t._expect(_sound.muted and button.is_muted(), "a touch on the button mutes")
	await _t._touch_event(5, _mute_centre(), false)
	await _t._settle()
	await _t._touch_event(5, _mute_centre(), true)
	await _t._settle()
	_t._expect(not _sound.muted, "a second touch unmutes")
	await _t._touch_event(5, _mute_centre(), false)
	await _t._settle()
	_t._expect(_t.get_viewport().gui_get_focus_owner() == null, "no control took the keyboard focus")

	# The M key, and no repeat while held.
	await _press_key(KEY_M)
	await _t._ticks(2)
	_t._expect(_sound.muted, "the M key mutes")
	var echo := InputEventKey.new()
	echo.physical_keycode = KEY_M
	echo.pressed = true
	echo.echo = true
	Input.parse_input_event(echo)
	await _t._ticks(2)
	_t._expect(_sound.muted, "a held M key does not flicker the sound")
	await _press_key(KEY_M)
	await _t._ticks(2)
	_t._expect(not _sound.muted, "the M key unmutes")

	# With a finger on the stick and another on the fire zone.
	await _t._reset_run()
	_t._game.lives = 1000
	var stick: Vector2 = _t._joystick.base_centre() + Vector2(40.0, 0.0)
	await _t._touch_event(1, stick, true)
	await _t._touch_event(2, Vector2(560.0, 900.0), true)
	await _t._settle()
	_t._expect(_t._joystick.is_active() and _t._fire_button.is_held(), "a finger holds the stick and one the fire zone")
	var fired: int = _t._game.guns.shots_fired
	var kills: int = _t._game.kills
	await _t._touch_event(3, _mute_centre(), true)
	await _t._settle()
	_t._expect(_sound.muted, "the button mutes with two fingers already down")
	await _t._ticks(10)
	_t._expect(_t._joystick.is_active() and _t._fire_button.is_held() and _t._game.state == Game.State.PLAYING,
			"the stick and the fire finger are untouched")
	_t._expect(_t._game.guns.shots_fired > fired, "the jet kept firing")
	await _t._touch_event(2, Vector2(560.0, 900.0), false)
	await _t._settle()
	_t._expect(not _t._fire_button.is_held(), "the mute finger fires nothing: fire stops with the fire finger")
	await _t._touch_event(3, _mute_centre(), false)
	await _t._touch_event(1, stick, false)
	await _t._settle()
	_t._expect(_sound.muted and _t._game.kills == kills, "lifting the mute finger changes nothing")
	_sound.set_muted(false)

	# On a final panel: it mutes and never restarts, even after the restart lock.
	await _t._reset_run()
	_t._game.lives = 1
	_t._game.enemies.launch_scout(_t._player_position())
	await _t._ticks(3)
	_t._expect(_t._game.state == Game.State.GAME_OVER, "the run is over for the panel checks")
	await _t._ticks(int(Game.RESTART_LOCKOUT * 60.0) + 5)
	_t._expect(_t._game.restart_unlocked(), "a tap would restart now")
	await _t._touch_event(4, _mute_centre(), true)
	await _t._settle()
	await _t._touch_event(4, _mute_centre(), false)
	await _t._ticks(3)
	_t._expect(_sound.muted and _t._game.state == Game.State.GAME_OVER, "on the game-over panel the button mutes and does not restart")
	await _press_key(KEY_M)
	await _t._ticks(2)
	_t._expect(not _sound.muted and _t._game.state == Game.State.GAME_OVER, "the M key works on the game-over panel")
	await _t._reset_run()
	_sound.set_muted(false)


# --- Where the button is --------------------------------------------------------------------


func check_layout() -> void:
	await _t._reset_run()
	var view: Vector2 = _t.get_viewport().get_visible_rect().size
	var area := MuteButton.AREA
	_t._expect(view == Vector2(720.0, 1280.0), "the mute layout is checked at 720x1280 (got %s)" % view)
	_t._expect(area.size.x >= 88.0 and area.size.y >= 88.0, "the touch area is %s, at least 88 x 88" % area.size)
	_t._expect(Rect2(Vector2.ZERO, view).encloses(area), "the button is inside the screen")
	_t._expect(area.position.y < 200.0, "the button is at the top of the screen")
	# Longest texts: a 4-digit score, the twin timer, a x3 chain, the wave text; the boss bar and panel are measured by their own rectangles.
	var game: Game = _t._game
	game.score_changed.emit(9999)
	game.chain_changed.emit(30, 3, 0)
	game.guns.start_twin()
	game.stage_changed.emit("WAVE 3 CLEAR")
	await _t._ticks(3)
	await _t._settle()
	var hud: Hud = _t._hud
	_t._expect(hud.score_text() == "RUN CR 9999" and hud.twin_text().begins_with("TWIN SHOT"),
			"the layout is measured with a 4-digit score and the twin timer (%s, %s)" % [hud.score_text(), hud.twin_text()])
	var others := {"chain": hud.chain_rect()}
	for name in ["Score", "Lives", "Level", "Stage", "Twin", "Hint", "BossBar", "Banner", "Alert", "GameOver"]:
		var node: Control = hud.find_child(name, true, false)
		_t._expect(node != null, "the HUD has %s" % name)
		if node != null:
			others[name] = node.get_global_rect()
	for name: String in others:
		var rect: Rect2 = others[name]
		_t._expect(not area.intersects(rect), "the mute button %s does not overlap %s %s" % [area, name, rect])
	var stick_centre: Vector2 = _t._joystick.base_centre()
	var fire_centre: Vector2 = _t._fire_button.button_centre()
	for circle: Array in [["stick", stick_centre, TouchJoystick.ZONE_RADIUS], ["fire button", fire_centre, FireButton.BUTTON_RADIUS]]:
		var nearest := Vector2(clampf(circle[1].x, area.position.x, area.end.x), clampf(circle[1].y, area.position.y, area.end.y))
		_t._expect(nearest.distance_to(circle[1]) > float(circle[2]),
				"the mute button is clear of the %s" % circle[0])
	await _t._reset_run()
