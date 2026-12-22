class_name CheckModules
extends RefCounted
## Self-test checks for the weapon modules (#74): on sale after level 2, one a run,
## paid once, gone after a restart, the same number of bolts and the same damage,
## and a measured difference in how wide they land. self_test.gd is the runner;
## see check_sides.gd.

## Units ahead of the jet at which a volley's width is measured.
const AT_RANGE := 8.0

var _t: Node
var _game: Game
var _hangar: Hangar


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game
	_hangar = runner._main.get_node("Hangar/Menu")


func check_offer() -> void:
	await _t._open_hangar(1)
	_game.career.cr = 5000
	_t._expect(_game.why_not(Catalog.FOCUS) == "early" and not _game.buy_module(Catalog.FOCUS)
			and _game.career.cr == 5000, "after level 1 no module is sold")
	_t._expect(_hangar.module_tag() == "LEVEL 2", "and the tile says when (%s)" % _hangar.module_tag())
	await _tap(Hangar.MODULE)
	_t._expect(_hangar.modules_open and _hangar.action_text() == "AFTER LEVEL 2",
			"the pictures can still be looked at (%s)" % _hangar.action_text())
	await _t._open_hangar(2)
	_game.career.cr = 599
	_t._expect(_game.why_not(Catalog.FOCUS) == "short", "599 CR is not enough")
	_game.career.cr = 5000
	_t._expect(Catalog.price(Catalog.FOCUS) == 600 and Catalog.price(Catalog.SPREAD) == 600,
			"each module costs 600 CR")


func check_layout() -> void:
	var view := Rect2(Vector2.ZERO, _t.get_viewport().get_visible_rect().size)
	var screens := [Catalog.ids() + [Hangar.MODULE, Hangar.ACTION, Hangar.TAKE_OFF],
			[Catalog.FOCUS, Catalog.SPREAD, Hangar.MODULE_BACK, Hangar.ACTION, Hangar.TAKE_OFF]]
	for ids: Array in screens:
		for i in ids.size():
			var area: Rect2 = _hangar.areas[ids[i]]
			_t._expect(view.encloses(area) and area.size.y >= 88.0 and not area.intersects(MuteButton.AREA),
					"%s is on the screen, at least 88 high (%s)" % [ids[i], area])
			for j in range(i + 1, ids.size()):
				_t._expect(not area.intersects(_hangar.areas[ids[j]]), "%s and %s do not overlap" % [ids[i], ids[j]])


## Choosing spends nothing; the button buys, once.
func check_buying() -> void:
	await _t._open_hangar(2)
	_game.career.cr = 5000
	await _tap(Hangar.MODULE)
	await _tap(Catalog.SPREAD)
	_t._expect(_hangar.focus == Catalog.SPREAD and _game.career.cr == 5000 and _game.loadout.module == "",
			"a tap on a card only chooses it")
	_t._expect(_hangar.action_text() == "BUY  600 CR", "the button names the price (%s)" % _hangar.action_text())
	await _tap(Hangar.ACTION)
	_t._expect(_game.loadout.module == Catalog.SPREAD and _game.career.cr == 4400, "the button buys it")
	await _tap(Hangar.ACTION)
	_t._expect(not _game.buy_module(Catalog.SPREAD) and _game.career.cr == 4400
			and _hangar.action_text() == "FITTED", "it is not charged twice")
	await _tap(Catalog.FOCUS)
	_t._expect(_game.why_not(Catalog.FOCUS) == "other" and not _game.buy_module(Catalog.FOCUS)
			and _game.career.cr == 4400, "the other one is not sold this run")
	var rows := _game.receipt.lines(_game.career.cr).map(func(row: Array) -> String: return str(row[0]))
	_t._expect(rows.has("SPREAD (this run)"), "the receipt lists it (%s)" % [rows])
	await _tap(Hangar.MODULE_BACK)
	_t._expect(not _hangar.modules_open and _hangar.focus == Catalog.ENGINE, "BACK returns to the gear")
	_game.take_off()
	await _t._settle()
	_t._expect(_game.guns.module == Catalog.SPREAD, "the next level flies with it")
	_game.restart()
	await _t._settle()
	_t._expect(_game.loadout.module == "" and _game.guns.module == "", "a new run starts without it")


## The same bolts with the same damage, landing closer together or further apart.
func check_width() -> void:
	await _t._reset_run()
	for plane: String in Planes.ids():
		var stock := _volley(plane, "")
		var focus := _volley(plane, Catalog.FOCUS)
		var spread := _volley(plane, Catalog.SPREAD)
		_t._expect(focus["bolts"] == stock["bolts"] and spread["bolts"] == stock["bolts"]
				and focus["damage"] == stock["damage"] and spread["damage"] == stock["damage"],
				"the %s fires the same %d bolts and damage with either" % [plane, stock["bolts"]])
		var widths := [focus["width"], stock["width"], spread["width"]]
		print("MODULE width plane=%s focus=%.2f stock=%.2f spread=%.2f" % ([plane] + widths))
		if plane == Planes.KESTREL:
			_t._expect(is_equal_approx(widths[0], widths[1]) and is_equal_approx(widths[2], widths[1]),
					"a single stream is left as it is (%s)" % [widths])
		else:
			_t._expect(widths[0] < widths[1] * 0.6 and widths[2] > widths[1] + 2.0,
					"the %s lands narrower with FOCUS and wider with SPREAD (%s)" % [plane, widths])
	_game.restart()


## Lance and missiles do not lean, twin bolts do, and a resting module comes back.
func check_others() -> void:
	await _t._reset_run()
	_game.loadout.module = Catalog.SPREAD
	_game._fit_jet()
	_game.guns.clear()
	_game.guns.reset()
	_game.guns.start_lance()
	_game.guns.start_twin()
	_game.guns.update(1.0 / 60.0, Vector2.ZERO, true)
	var lances := _game.guns.lances.filter(func(lance: Shot) -> bool: return lance.visible)
	_t._expect(not lances.is_empty() and lances.all(func(lance: Shot) -> bool: return lance.drift == 0.0),
			"the lance still flies straight")
	var leaning := _game.guns.active_shots().filter(func(shot: Shot) -> bool: return shot.drift != 0.0)
	_t._expect(leaning.size() == 4, "all four side bolts lean, twin ones too (%d)" % leaning.size())
	_game.restart()


func check_switch() -> void:
	await _t._open_hangar(2)
	_game.career.cr = 5000
	_game.career.owned.append(Planes.KESTREL)
	_game.buy_module(Catalog.FOCUS)
	_game.choose_plane(Planes.KESTREL)
	_t._expect(_hangar.module_tag() == "RESTING", "on a single stream it rests (%s)" % _hangar.module_tag())
	_game.take_off()
	await _t._settle()
	_t._expect(_game.guns.module == "" and _game.loadout.module == Catalog.FOCUS and _game.career.cr == 4400,
			"the KESTREL flies as it always does, and nothing is charged")
	await _t._open_hangar(0)
	_game.choose_plane(Planes.NIGHTHAWK)
	_game.take_off()
	await _t._settle()
	_t._expect(_game.guns.module == Catalog.FOCUS, "back on two streams it works again")
	await _t._open_hangar(2)
	_game.choose_plane(Planes.KESTREL)
	_game.career.owned.append(Planes.KESTREL)
	_game.choose_plane(Planes.KESTREL)
	_game.career.cr = 5000
	_t._expect(_game.why_not(Catalog.SPREAD) == "single" and not _game.buy_module(Catalog.SPREAD)
			and _hangar.module_tag() == "ONE STREAM", "none is sold for a single stream")
	_game.restart()


## With keys alone: to the tile, into the panel, to a card and to the button.
func check_keys() -> void:
	await _t._open_hangar(2)
	_game.career.cr = 5000
	_hangar._cursor = Catalog.MAGNET
	_hangar._show_cursor = true
	await _press("move_down")
	_t._expect(_hangar.selected() == Hangar.MODULE, "down from MAGNET is MODULE (%s)" % _hangar.selected())
	await _press("fire")
	_t._expect(_hangar.modules_open and _hangar.selected() == Catalog.FOCUS, "fire opens the panel on FOCUS")
	await _press("move_right")
	await _press("fire")
	_t._expect(_hangar.selected() == Hangar.ACTION and _game.loadout.module == "", "fire chooses SPREAD")
	await _press("fire")
	_t._expect(_game.loadout.module == Catalog.SPREAD and _game.career.cr == 4400, "and fire again buys it")
	_game.restart()


## One volley of a plane, followed until it is AT_RANGE ahead.
func _volley(plane: String, module: String) -> Dictionary:
	_game.loadout.reset(plane)
	_game.loadout.module = module
	_game._fit_jet()
	_game.guns.clear()
	_game.guns.reset()
	_game.guns.update(1.0 / 60.0, Vector2.ZERO, true)
	var bolts := _game.guns.active_shots()
	for tick in ceili(AT_RANGE / Guns.SHOT_SPEED * 60.0):
		_game.guns.move(1.0 / 60.0)
	var xs := bolts.map(func(shot: Shot) -> float: return shot.position.x)
	return {"bolts": bolts.size(), "width": float(xs.max() - xs.min()), "damage": _game.loadout.boss_damage()}


func _tap(id: String) -> void:
	var at: Vector2 = _hangar.areas[id].get_center()
	_t._touch_event(8, at, true)
	_t._touch_event(8, at, false)
	await _t._ticks(int(Hangar.PRESS_LOCK * 60.0) + 4)
	await _t._settle()


func _press(action: String) -> void:
	Input.action_press(action)
	await _t._settle()
	Input.action_release(action)
	await _t._ticks(int(Hangar.PRESS_LOCK * 60.0) + 4)
	await _t._settle()
