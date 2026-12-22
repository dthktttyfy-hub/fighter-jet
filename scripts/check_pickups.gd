class_name CheckPickups
extends RefCounted
## Self-test checks for readable pickups and damage (#69): every pickup has its own
## badge, the pick-up circle is what it was, each hit leaves one mark that says
## what struck and from where, and a restart leaves none. self_test.gd is the
## runner; see check_sides.gd.

var _t: Node
var _game: Game
var _player: Player
var _marks: HitMarks


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game
	_player = runner._player
	_marks = (runner._hud as Hud).hit_marks()


func check_badges() -> void:
	await _t._reset_run()
	var corners: Array = Crystals.BADGE_CORNERS.values()
	_t._expect(corners.size() == 3 and corners.all(func(n: int) -> bool: return corners.count(n) == 1),
			"the three pickups have three shapes %s" % [corners])
	_t._expect(_badge(_game.crystals.pool[0]) == _game.crystals._badges["crystal"][0], "crystals wear the diamond")
	for kind: String in [Crystals.LANCE, Crystals.EMP]:
		_game.crystals.drop_weapon(Vector2(3.0, 5.0), kind)
		var weapon: MeshInstance3D = _game.crystals.active_weapons()[-1]
		_t._expect(_badge(weapon) == _game.crystals._badges[kind][0], "the %s wears its own badge" % kind)

	# The badge is looks only: the pick-up circle is the pickup's and the jet's.
	_game.crystals.clear()
	var reach := Crystals.RADIUS + _game._player_radius
	var at: Vector2 = _t._player_position()
	_game.crystals.drop(at + Vector2(reach + 0.02, 0.0))
	_t._expect(_game.crystals.collect(at, _game._player_radius) == 0, "just outside the circle is missed")
	_game.crystals.clear()
	_game.crystals.drop(at + Vector2(reach - 0.02, 0.0))
	_t._expect(_game.crystals.collect(at, _game._player_radius) == 1, "just inside it is taken")

	_game.crystals.drop(Vector2(0.0, 5.0))
	await _t._ticks(10)
	var badge := _game.crystals.pool[0].get_node("Badge") as MeshInstance3D
	_t._expect(is_zero_approx(_game.crystals.pool[0].rotation.y + badge.rotation.y)
			and _game.crystals.pool[0].rotation.y > 0.0, "the crystal spins and its badge does not")
	_game.settings.choose("bold_symbols", true)
	await _t._ticks(10)
	_t._expect(_badge(_game.crystals.pool[0]) == _game.crystals._badges["crystal"][1]
			and _game.crystals.pool[0].rotation.y == 0.0, "bold badges are thicker and stand still")
	_game.settings.reset()


func check_marks() -> void:
	# A hit from straight ahead lines all three up: they must not run into each other.
	# The square is the symbol that reaches furthest from its middle.
	for bold: bool in [false, true]:
		var grow := HitMarks.BOLD_GROW if bold else 1.0
		var edge := HitMarks.BOLD_EDGE if bold else HitMarks.EDGE
		var symbol := HitMarks.SYMBOL_RADIUS * grow * sqrt(2.0) + edge
		var shield := HitMarks.SHIELD_RADIUS * grow + edge
		_t._expect(HitMarks.ARROW_AT + HitMarks.ARROW_LONG + edge <= HitMarks.SYMBOL_AT - symbol
				and HitMarks.SYMBOL_AT + symbol <= HitMarks.SHIELD_AT - shield,
				"arrow, symbol and broken shield keep apart (bold %s)" % bold)

	await _t._reset_run()
	_game.lives = 3
	_t._expect(not _marks.is_showing(), "a run starts with no mark")

	# A lance beside a shot: the pickup is taken and the shot still marks the hit.
	var at: Vector2 = _t._player_position()
	_game.crystals.drop_weapon(at, Crystals.LANCE)
	_put_bolt(at + Vector2(0.25, 0.0))
	_game._resolve_contacts()
	_t._expect(_game.guns.lance_active() and _game.lives == 2 and _marks.source == HitMarks.SHOT
			and _marks.side.x > 0.9 and not _marks.absorbed, "a shot from the right is marked on the right")

	# While the jet cannot be hurt nothing more is marked.
	var left := _marks._left
	_put_pulse(at + Vector2(-0.25, 0.0))
	_game._resolve_contacts()
	_t._expect(_game.lives == 2 and _marks.source == HitMarks.SHOT and _marks.side.x > 0.9
			and _marks._left == left, "no second mark while immune")
	# Both are still lying on the jet. A slow browser runs more game time below than
	# the immunity lasts, and they would hit again.
	_game.enemies.clear_bolts()
	_game.boss.clear_pulses()
	await _t._ticks(int(HitMarks.TIME * 60.0) + 10)
	await _t._settle()
	_t._expect(not _marks.is_showing(), "the mark goes by itself")

	# An EMP among pulses clears them, and no mark comes of it.
	_game._protection = 0.0
	at = _t._player_position()
	_put_pulse(at + Vector2(0.0, 0.3))
	_game.crystals.drop_weapon(at, Crystals.EMP)
	_game._resolve_contacts()
	_t._expect(_game.lives == 2 and not _marks.is_showing() and _game.boss.active_pulses().is_empty(),
			"the EMP takes the pulse before it hits")
	_put_pulse(at + Vector2(0.0, 0.3))
	_game._resolve_contacts()
	_t._expect(_marks.source == HitMarks.PULSE and _marks.side.y < -0.9 and _game.lives == 1,
			"a pulse from ahead is marked above the jet")

	# The shield takes a ram: the broken shield shows, and no life is lost.
	await _t._reset_run()
	_game.loadout.upgrade(Catalog.SHIELD)
	at = _t._player_position()
	var ship := _game.enemies.launch_scout(at + Vector2(0.0, 3.0))
	ship.position = Vector3(at.x - 0.3, at.y, 0.0)
	_game._resolve_contacts()
	_t._expect(_marks.absorbed and _marks.source == HitMarks.SHIP and _marks.side.x < -0.9
			and _game.lives == Game.START_LIVES and _game.loadout.step(Catalog.SHIELD) == 0,
			"the shield breaks: marked, from the left, no life lost")

	_game.settings.choose("bold_symbols", true)
	_game._protection = 0.0
	_put_bolt(_t._player_position())
	_game._resolve_contacts()
	await _t._ticks(int(HitMarks.TIME * 60.0) + 10)
	_t._expect(_marks.is_showing() and _marks.strength() == 1.0 and not _marks.absorbed,
			"a bold mark stays solid for longer")
	_game.restart()
	_t._expect(not _marks.is_showing(), "a restart leaves no mark")
	_game.settings.reset()


func _badge(pickup: Node3D) -> Mesh:
	return (pickup.get_node("Badge") as MeshInstance3D).mesh


func _put_bolt(at: Vector2) -> void:
	var bolt := _game.enemies._bolts[0]
	bolt.position = Vector3(at.x, at.y, 0.0)
	bolt.visible = true


func _put_pulse(at: Vector2) -> void:
	var pulse := _game.boss._pulses[0]
	pulse.position = Vector3(at.x, at.y, 0.0)
	pulse.visible = true
