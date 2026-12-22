class_name CheckRescue
extends RefCounted
## Self-test checks for the rescue in level 2 (#70): the pods ride in the gaps of
## wave 2, the slowest jet can fetch both in either layout without rolling, they
## pay nothing and change no timing, and only both earn the ribbon. self_test.gd is
## the runner; see check_sides.gd.

var _t: Node
var _game: Game
var _player: Player
var _rescue: Rescue
var _hud: Hud
var _hangar: Hangar


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game
	_player = runner._player
	_rescue = runner._game.rescue
	_hud = runner._hud
	_hangar = runner._main.get_node("Hangar/Menu")


func check_data() -> void:
	for variant in 2:
		var wave: Array = Levels.waves(2, variant)[1]
		var rows := Levels.pods(2, variant)
		_t._expect(rows.size() == Rescue.COUNT and rows.all(func(i: int) -> bool: return wave[i]["kind"] == "row"),
				"layout %s: both pods ride in a row %s" % ["AB"[variant], [rows]])
	for level in [1, 3, 4, 5]:
		_t._expect(Levels.pods(level).is_empty() and Levels.pods(level, 1).is_empty(), "level %d has no rescue" % level)


## The slowest jet flies to each pod in turn, in both layouts, with the ships there.
func check_routes() -> void:
	await _t._reset_run()
	var seen: Array[int] = []
	for attempt in 2:
		_game.career.selected = Planes.SPIRIT
		_game.restart()
		_game.set_spawning(true)
		_game.skip_to_level(2)
		var variant := _game.wave_variant
		seen.append(variant)
		var named := "layout %s" % "AB"[variant]
		_game.skip_to_wave(2)
		_t._expect(_game.loadout.plane == Planes.SPIRIT and _rescue.is_running(), "%s: the Spirit starts the rescue" % named)
		var banners: Array[String] = []
		var rolled := false
		var most_ships := 0
		var wave: Array = _game.mission.waves[1]
		for tick in 720:
			if _rescue.taken == Rescue.COUNT:
				break
			_steer(_gap_to_fly(wave, tick / 60.0))
			await _t._ticks(1)
			rolled = rolled or _player.is_rolling()
			most_ships = maxi(most_ships, _game.enemies.alive_count())
			if _hud.banner_text() != "" and not banners.has(_hud.banner_text()):
				banners.append(_hud.banner_text())
		_release()
		await _t._settle()
		banners.append(_hud.banner_text())
		_t._expect(_rescue.taken == Rescue.COUNT and _rescue.rescued and not rolled,
				"%s: both pods are reached without a roll (%d)" % [named, _rescue.taken])
		_t._expect(most_ships >= Mission.ROW_SLOTS - 1, "%s: the rows really are there (%d ships)" % [named, most_ships])
		_t._expect(_game.lives == Game.START_LIVES and _game.score == 0,
				"%s: the way is safe and pays nothing (%d lives, %d CR)" % [named, _game.lives, _game.score])
		_t._expect(banners.has("WAVE 2\nRESCUE THE PODS") and banners.has("POD 1 OF 2") and banners.has("BOTH PODS SAFE"),
				"%s: the screen says what to do and what was done %s" % [named, [banners]])
	seen.sort()
	_t._expect(seen == [0, 1], "both layouts were flown %s" % [seen])
	_game.career.selected = Planes.NIGHTHAWK


func check_rules() -> void:
	# The boss comes on the same tick whether the pods are fetched or left.
	var left := await _ticks_to_boss(false)
	_t._expect(_rescue.taken == 0 and not _rescue.rescued and _game.state == Game.State.PLAYING,
			"missing both pods ends nothing")
	_t._expect(_rescue.pool.all(func(pod: MeshInstance3D) -> bool: return not pod.visible) and not _rescue.is_running(),
			"no pod is left when the boss comes")
	var fetched := await _ticks_to_boss(true)
	_t._expect(_rescue.taken == Rescue.COUNT and left == fetched and left > 0,
			"the boss comes just as late either way (%d, %d ticks)" % [left, fetched])

	# Once each, and the magnet does not pull them.
	await _t._reset_run()
	_game.skip_to_level(2)
	_game.skip_to_wave(2)
	_game._protection = 1000.0
	_game.loadout.upgrade(Catalog.MAGNET)
	await _t._ticks(20)
	var pod := _rescue.pool[0]
	_player.position = Vector3(pod.position.x + 1.6, pod.position.y - 0.4, 0.0)
	var x := pod.position.x
	await _t._ticks(3)
	_t._expect(pod.visible and absf(pod.position.x - x) < 0.3 and _rescue.taken == 0, "the magnet leaves a pod alone")
	var at := Vector2(pod.position.x, pod.position.y)
	_t._expect(_rescue.collect(at, _game._player_radius) == 1 and _rescue.collect(at, _game._player_radius) == 0
			and _rescue.taken == 1 and not _rescue.rescued, "a pod counts once, and one is not a rescue")

	# Fetch the other, and the ribbon shows after the level and nowhere later.
	for tick in 600:
		var other := _rescue.pool[1]
		if other.visible:
			_rescue.collect(Vector2(other.position.x, other.position.y), _game._player_radius)
			break
		await _t._ticks(1)
	_t._expect(_rescue.rescued, "both make a rescue")
	await _t._fell_boss()
	_t._expect(_hangar.subtitle().begins_with("★ RESCUE RIBBON"), "the results after level 2 show the ribbon")
	_game.skip_to_level(3)
	_t._expect(_rescue.rescued and not _hangar.subtitle().contains("RIBBON"), "the ribbon is kept, but not repeated")
	await _t._lose_all_lives()
	_t._expect(_hud.is_ribbon_shown(), "the end of the run shows it too")
	_game.restart()
	await _t._settle()
	_t._expect(not _rescue.rescued and not _rescue.is_running(), "a new run has no ribbon")
	await _t._lose_all_lives()
	_t._expect(not _hud.is_ribbon_shown(), "and its end shows none")


## Flies wave 2 of level 2 to the boss with a jet nothing can hurt, parked in a
## corner. With `fetch` each pod is put on the jet as it appears.
func _ticks_to_boss(fetch: bool) -> int:
	await _t._reset_run()
	# The same layout both times.
	_game.attempts.clear()
	_game.set_spawning(true)
	_game.skip_to_level(2)
	_game.skip_to_wave(2)
	_player.position = Vector3(-4.6, -9.0, 0.0)
	for tick in 3000:
		_game._protection = 10.0
		if _game.mission.phase == Mission.Phase.BOSS:
			return tick
		if fetch:
			for pod in _rescue.pool:
				if pod.visible:
					_rescue.collect(Vector2(pod.position.x, pod.position.y), 0.0)
		await _t._ticks(1)
	return -1


## The gap of the next row that has not yet gone past the jet, `time` seconds into
## the wave: the way a player flies wave 2, pod or no pod.
func _gap_to_fly(wave: Array, time: float) -> float:
	var fall := (Playfield.TOP_Y - Game.PLAYER_START.y + 1.0) / (Scout.SPEED * Levels.pace(2))
	for formation: Dictionary in wave:
		if formation["kind"] == "row" and time < float(formation["delay"]) + fall:
			return Mission.row_gap_x(formation, maxf(time - float(formation["delay"]), 0.0))
	return _player.position.x


func _steer(x: float) -> void:
	_release()
	if absf(x - _player.position.x) > 0.2:
		Input.action_press("move_right" if x > _player.position.x else "move_left")


func _release() -> void:
	Input.action_release("move_left")
	Input.action_release("move_right")
