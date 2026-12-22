class_name CheckKestrel
extends RefCounted
## Self-test checks for the Kestrel (#72): bursts, damage beside the Nighthawk's, no
## faster by tapping, a shot pool that is large enough, and its page in the hangar.
## self_test.gd is the runner; see check_sides.gd.

const TICK := 1.0 / 60.0

var _t: Node
var _game: Game
var _hangar: Hangar


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game
	_hangar = runner._main.get_node("Hangar/Menu")


func check_bursts() -> void:
	var held := _volleys(Planes.KESTREL, 3.0, func(_tick: int) -> bool: return true)
	var ticks: Array = held.map(func(volley: Array) -> int: return volley[0])
	var gaps: Array = []
	for i in range(1, 7):
		gaps.append(ticks[i] - ticks[i - 1])
	# 0.10 s, 0.10 s, then 0.45 s, at 60 ticks a second.
	_t._expect(absi(gaps[0] - 6) <= 1 and absi(gaps[1] - 6) <= 1 and absi(gaps[2] - 27) <= 1
			and absi(gaps[5] - 27) <= 1, "three volleys 0.10 s apart, then 0.45 s (%s ticks)" % [gaps])

	var kestrel := _bolts(_volleys(Planes.KESTREL, 30.0, func(_tick: int) -> bool: return true))
	var nighthawk := _bolts(_volleys(Planes.NIGHTHAWK, 30.0, func(_tick: int) -> bool: return true))
	_t._expect(absf(float(kestrel) / nighthawk - 1.0) <= 0.10,
			"30 s of held fire lands within a tenth of the Nighthawk's (%d and %d bolts)" % [kestrel, nighthawk])

	# Tapping at any rhythm never beats holding.
	for every: int in [2, 7, 13, 30]:
		var tapped := _bolts(_volleys(Planes.KESTREL, 30.0, func(tick: int) -> bool: return tick % every == 0))
		_t._expect(tapped <= kestrel, "a tap every %d ticks fires no more than holding (%d, %d)" % [every, tapped, kestrel])

	var rapid := _game.loadout.without_gear(Planes.KESTREL)
	rapid.upgrade(Catalog.RAPID)
	_t._expect(is_equal_approx(rapid.fire_interval(), Guns.BURST_RECOVERY * Catalog.RAPID_INTERVAL),
			"rapid fire shortens the recovery between bursts")


## Every upgrade and twin shots at once, from the bottom of the field: no volley is cut
## short by an empty pool.
func check_pool() -> void:
	await _t._reset_run()
	_game.loadout.plane = Planes.KESTREL
	for id: String in [Catalog.RAPID, Catalog.RAPID, Catalog.CANNON]:
		_game.loadout.upgrade(id)
	_game.skip_to_level(2)
	_t._player.position = Vector3(0.0, Playfield.PLAYER_BOUNDS.position.y, 0.0)
	_game.guns.set_twin_time(30.0)
	var most := 0
	Input.action_press("fire")
	for tick in 300:
		await _t._ticks(1)
		most = maxi(most, _game.guns.active_shots().size())
	Input.action_release("fire")
	_t._expect(most > 0 and most < Guns.POOL_SIZE - 6, "the shot pool has room to spare (most in the air %d)" % most)


func check_page() -> void:
	await _t._reset_run()
	_game.career.cr = 100
	_t._expect(Planes.ids().back() == Planes.KESTREL, "the new plane is last, so no other moves")
	_t._expect(_game.visit_hangar(), "the hangar can be visited at the start")
	await _t._ticks(int(Hangar.PRESS_LOCK * 60.0) + 10)
	_t._expect(Hangar.page_count() == 2 and _hangar.page == 0 and _hangar.page_ids().size() == 4,
			"four planes on the first page of two")
	_hangar._press(Hangar.PAGE_ON_AREA.get_center())
	_t._expect(_hangar.page_ids() == [Planes.KESTREL] and _hangar.focus == Planes.KESTREL
			and _hangar.rows().has([Planes.KESTREL]), "MORE turns the page and looks at its first plane")
	_t._expect(_hangar.action_text() == "LOCKED: CLEAR LEVEL 4", "it says why it is not sold (%s)" % _hangar.action_text())
	_hangar._press(Hangar.PAGE_ON_AREA.get_center())
	_t._expect(_hangar.page == 0, "and round to the first again")
	_hangar._press(Hangar.PAGE_BACK_AREA.get_center())
	_t._expect(_hangar.page == 1 and _game.career.cr == 100 and _game.loadout.plane == Planes.NIGHTHAWK,
			"backwards too, spending and equipping nothing")
	_hangar._press(Hangar.TAKE_OFF_AREA.get_center())
	await _t._ticks(2)

	# An equipped Kestrel is found on its own page.
	_game.career.owned.append(Planes.KESTREL)
	_game.career.selected = Planes.KESTREL
	_game.restart()
	await _t._ticks(1)
	_t._expect(_game.visit_hangar() and _hangar.page == 1 and _hangar.focus == Planes.KESTREL,
			"the planes open on the page of the equipped one")
	_game.restart()


## The volleys of plane `id` over `seconds`, as [tick, bolts], with fire held where
## `held` says so.
func _volleys(id: String, seconds: float, held: Callable) -> Array:
	var holder := Node3D.new()
	_t.add_child(holder)
	var guns := Guns.new()
	guns.build(holder)
	var loadout := _game.loadout.without_gear(id)
	guns.configure(loadout.fire_interval(), loadout.gun_step(), loadout.twin_time(), loadout.is_burst())
	var found := []
	var fired := 0
	for tick in int(seconds * 60.0):
		guns.update(TICK, Vector2.ZERO, held.call(tick))
		if guns.shots_fired > fired:
			found.append([tick, guns.shots_fired - fired])
			fired = guns.shots_fired
		guns.clear()
	holder.free()
	return found


func _bolts(volleys: Array) -> int:
	return volleys.reduce(func(total: int, volley: Array) -> int: return total + volley[1], 0)
