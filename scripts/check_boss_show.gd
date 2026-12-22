class_name CheckBossShow
extends RefCounted
## Self-test checks for the boss entrance and wreck (#71): every boss takes its
## shape while it flies in and goes dark from the last hit outward, the fight runs
## on the same ticks with and without it, one kill pays once, and a restart or a
## jump leaves no piece behind. self_test.gd is the runner; see check_sides.gd.

var _t: Node
var _game: Game
var _boss: Boss
var _screen: OptionsScreen


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game
	_boss = runner._game.boss
	_screen = runner._main.get_node("Hangar/Options")


func check_entrance() -> void:
	for level in range(1, 6):
		await _t._start_boss(1000, level)
		var named := _boss.title()
		_t._expect(_boss.phase == Boss.Phase.ENTER, "%s flies in" % named)
		var early := _shape()
		var widest := 0.0
		while _boss.phase == Boss.Phase.ENTER:
			widest = maxf(widest, CheckSides.furthest_drawn_x(_boss.get_node("Ship"), _boss.position.x))
			await _t._ticks(1)
		var done := _shape()
		_t._expect(early != done, "%s looks different on the way in %s / %s" % [named, early, done])
		_t._expect(widest <= Boss.SHIELD_RADIUS, "%s stays inside its shield while it unfolds (%.2f)" % [named, widest])
		_t._expect(_boss._moving.all(_in_place), "%s has every piece in place when the fight starts" % named)
		_t._expect(_boss._lights.all(func(light: MeshInstance3D) -> bool: return light.visible),
				"%s: every node is lit" % named)

		_game.settings.choose("reduced_motion", true)
		await _t._start_boss(1000, level)
		_t._expect(_shape() == done, "%s with less motion has its finished shape at once %s" % [named, _shape()])
		_game.settings.reset()


## The same fight, tick for tick, with the animation on and off.
func check_timing() -> void:
	for level in [2, 5]:
		var full := await _phase_ticks(level, false)
		var less := await _phase_ticks(level, true)
		_t._expect(full == less and full.size() >= 8,
				"level %d: each phase starts on the same tick either way %s / %s" % [level, [full], [less]])
	_game.settings.reset()


func check_wreck() -> void:
	for reduced: bool in [false, true]:
		var named := "less motion" if reduced else "full motion"
		_game.settings.choose("reduced_motion", reduced)
		await _t._start_boss(3, 2)
		var defeats := [0]
		var on_defeat := func() -> void: defeats[0] += 1
		_boss.defeated.connect(on_defeat)
		await _t._fell_boss()
		var paid := _game.score
		var balance := _game.career.cr
		_t._expect(paid > 0 and _game.state == Game.State.HANGAR and not _boss.is_active(),
				"%s: the kill pays at once and the fight is over (%d)" % [named, paid])
		_t._expect(_boss.visible != reduced, "%s: a wreck %s" % [named, "is gone at once" if reduced else "stays"])
		if not reduced:
			await _t._ticks(24)
			var shares := _lit_by_distance()
			_t._expect(shares.x < shares.y - 0.2,
					"the dark starts where the last shot hit (%.2f near, %.2f far)" % [shares.x, shares.y])
			await _t._ticks(int(Boss.DOWN_TIME * 60.0))
		_t._expect(not _boss.visible and Boss.DOWN_TIME < Game.HANGAR_DELAY, "%s: the wreck is gone before the hangar" % named)
		await _t._ticks(int(Game.HANGAR_DELAY * 60.0))
		_t._expect(_game.is_hangar_open() and defeats[0] == 1 and _game.score == paid and _game.career.cr == balance,
				"%s: the hangar opens with one payment (%d, %d)" % [named, _game.score, _game.career.cr])
		_boss.defeated.disconnect(on_defeat)
	_game.settings.reset()


## A restart or a jump in the middle of either animation leaves nothing behind.
func check_interrupted() -> void:
	await _t._start_boss(3, 4)
	await _t._ticks(30)
	_game.restart()
	await _t._ticks(2)
	_t._expect(not _boss.visible and _boss.phase == Boss.Phase.OFF, "restart during the entrance puts the boss away")

	await _t._start_boss(3, 5)
	await _t._fell_boss()
	await _t._ticks(20)
	_t._expect(_boss.visible and _lit_by_distance().x < 0.9, "a wreck is going dark")
	_game.restart()
	await _t._ticks(2)
	_t._expect(not _boss.visible and _all_lit(), "restart takes the wreck away and lights the hull again")

	await _t._start_boss(3, 1)
	await _t._fell_boss()
	await _t._ticks(20)
	_game.skip_to_wave(4)
	await _t._ticks(2)
	_t._expect(_boss.visible and _boss.phase == Boss.Phase.ENTER and _all_lit(), "a jump starts a whole boss")
	var scout := _game.enemies.launch_scout(Vector2(0.0, 0.0))
	var shown: MeshInstance3D = scout.find_children("*", "MeshInstance3D", true, false)[0]
	_t._expect(_boss._parts.all(func(part: Dictionary) -> bool: return part["material"] != shown.get_active_material(0)),
			"the Scouts do not share the boss's materials")


## The choice on the CONTROLS screen.
func check_choice() -> void:
	await _t._reset_run()
	_t._expect(not _game.settings.reduced_motion and not _boss.reduced_motion, "motion is full to begin with")
	_t._expect(_game.open_options(), "the controls screen opens")
	await _t._settle()
	var at: Vector2 = _screen.areas[OptionsScreen.MOTION].get_center()
	_t._touch_event(8, at, true)
	_t._touch_event(8, at, false)
	await _t._settle()
	_t._expect(_game.settings.reduced_motion and _boss.reduced_motion, "a tap asks for less motion")
	_game.close_options()
	_game.settings.reset()
	_t._expect(not _boss.reduced_motion, "Reset brings the motion back")

	var path := "user://selftest/motion.json"
	DirAccess.remove_absolute(path)
	var kept := Settings.new(path)
	kept.choose("fine", true)
	_t._expect(not FileAccess.get_file_as_string(path).contains("reduced_motion"),
			"an unmade choice is not written, so the system's preference stays in charge")
	kept.choose("reduced_motion", true)
	_t._expect(Settings.new(path).reduced_motion and Settings.new(path).fine, "a made choice is kept")
	DirAccess.remove_absolute(path)


## The ticks, counted from the boss being called, on which each phase starts.
func _phase_ticks(level: int, reduced: bool) -> Array[String]:
	_game.settings.choose("reduced_motion", reduced)
	await _t._start_boss(1000, level)
	var seen: Array[String] = []
	var last := _boss.phase
	for tick in 900:
		_game._protection = 10.0
		await _t._ticks(1)
		if _boss.phase != last:
			last = _boss.phase
			seen.append("%d %s" % [tick, Boss.Phase.keys()[last]])
	return seen


func _in_place(piece: Dictionary) -> bool:
	var node: Node3D = piece["node"]
	return Vector2(node.position.x, node.position.y).is_equal_approx(piece["to"]) \
			and is_equal_approx(node.rotation.z, piece["to_turn"])


## Where the pieces are, the crown's lights and how wide open the eye is.
func _shape() -> String:
	var found := PackedStringArray()
	for piece in _boss._moving:
		var node: Node3D = piece["node"]
		if node.is_visible_in_tree():
			found.append("%.1f,%.1f,%.1f" % [node.position.x, node.position.y, node.rotation.z])
	if _boss.kind == "crown":
		found.append(str(_boss._lights.filter(func(light: MeshInstance3D) -> bool: return light.visible).size()))
	if _boss.kind == "eye":
		var eye: Node3D = _boss.get_node("Ship/Eye")
		found.append("eye %s" % ("shut" if eye.scale.y < eye.scale.x * 0.5 else "open"))
	return " ".join(found)


## How much of its colour is left, on average, near the last hit and far from it.
func _lit_by_distance() -> Vector2:
	var near: Array[float] = []
	var far: Array[float] = []
	var ship: Node3D = _boss.get_node("Ship")
	for part in _boss._parts:
		var node: MeshInstance3D = part["node"]
		var colour: Color = part["colour"]
		if not node.is_visible_in_tree() or colour.v == 0.0:
			continue
		var at := ship.global_transform.affine_inverse() * node.global_transform * node.mesh.get_aabb().get_center()
		var left: float = part["material"].albedo_color.v / colour.v
		(near if Vector2(at.x, at.y).distance_to(_boss._impact) < Boss.RADIUS else far).append(left)
	return Vector2(_mean(near), _mean(far))


static func _mean(values: Array[float]) -> float:
	var sum := 0.0
	for value in values:
		sum += value
	return sum / maxi(values.size(), 1)


func _all_lit() -> bool:
	# The eye's colour belongs to the phase.
	var eye := _boss.get_node("Ship/Eye")
	return _boss._parts.all(func(part: Dictionary) -> bool:
			return part["node"] == eye or part["material"].albedo_color.is_equal_approx(part["colour"]))
