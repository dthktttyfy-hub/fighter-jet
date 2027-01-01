class_name CheckStorm
extends RefCounted
## Self-test checks for the Storm Run as a mode (#78): how it is reached, its three
## gates and the shield, pause, retry and exit, both ways it ends, and that it saves
## nothing. The loaners (#81), the two new ships (#79) and the two bosses (#80) have
## their own files: check_loaners.gd, check_storm_foes.gd, check_storm_bosses.gd.
## self_test.gd is the runner; see check_sides.gd.

const DIRECTORY := "user://selftest/storm/"
## The most ticks a wave may take in the checks (about 50 s of play; it takes about 20).
const NATURAL_TICKS := 3000
## The jet is steered to a gate until it is this close to the middle of it.
const STEER_DEAD_ZONE := 0.2
## Ticks a picture may hold while a check presses "right after" something. In a slow
## browser a picture holds up to 32 ticks, over half a second of play, so a press meant to
## land inside the menu's lock of 0.5 s lands after it. The checks of timing cap the ticks
## a picture holds, as check_hangar.gd does; the game itself is not changed (#82).
const FEW_TICKS := 4
## The room the jet keeps from the opening screen's buttons (#83), in pixels.
const JET_GAP := 8.0

var _t: Node
var _game: Game
var _player: Player
var _hud: Hud
var _pause: PauseScreen
var _practice: PracticeScreen
var _screen: StormScreen
var _visit: HangarButton
var _usual_steps := 0


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game
	_player = runner._player
	_hud = runner._hud
	_pause = runner._main.get_node("Overlay/Pause")
	_practice = runner._main.get_node("Overlay/Practice")
	_screen = runner._main.get_node("Overlay/Storm")
	_visit = runner._main.get_node("Hangar/Visit")
	_usual_steps = Engine.max_physics_steps_per_frame


func _expect(passed: bool, label: String) -> void:
	_t._expect(passed, label)


# The data.

func check_data() -> void:
	_expect(StormRun.STAGES == 2 and StormRun.GATES_PER_WAVE == 3 and StormRun.GATES_FOR_SHIELD == 2
			and StormRun.GATES_FOR_SHIELD < StormRun.GATES_PER_WAVE,
			"two stages of three gates, and two gates make the shield")
	_expect(Levels.count() == 5 and Boss.NAMES.size() >= 7,
			"the campaign still has five bosses, and the two new ones are named besides them")
	var kinds: Array[String] = []
	for stage in range(1, StormRun.STAGES + 1):
		var wave: Array = StormRun.waves(stage)[0]
		_expect(StormRun.waves(stage).size() == 1, "stage %d is a single wave, then its boss" % stage)
		_expect(StormRun.count_of(stage, "gate") == StormRun.GATES_PER_WAVE,
				"stage %d has exactly three gates" % stage)
		var boss: Dictionary = StormRun.boss(stage)
		kinds.append(boss["kind"])
		_expect(Boss.NAMES.has(boss["kind"]) and int(boss["health"]) > 0,
				"stage %d ends with a named boss that has health" % stage)
		var last_delay := -1.0
		var last_gate := -100.0
		for formation: Dictionary in wave:
			var delay := float(formation["delay"])
			_expect(delay >= last_delay, "stage %d: the wave is in time order" % stage)
			last_delay = delay
			var kind: String = formation["kind"]
			_expect(StormRun.KINDS.has(kind), "stage %d: '%s' is a kind the mode knows" % [stage, kind])
			_expect(StormRun.side_room(formation) >= 0.0, "stage %d: a %s fits between the sides" % [stage, kind])
			if kind == "gate":
				# One gate is in the air at a time: its fall from the top to the jet takes 3 s.
				_expect(delay - last_gate >= 4.0, "stage %d: gates are %.1f s apart" % [stage, delay - last_gate])
				last_gate = delay
	_expect(kinds == ["breakwater", "tempest"], "the bosses are the Breakwater, then the Tempest")
	_expect(StormGates.POOL_SIZE >= 3, "the gates have a pool of their own")


## The boss bar keeps clear of the labels in the corner beside it, with the longest text each
## can show: the level (the Storm Run's "STORM 1 OF 2" among them) and the lance timer (#83).
func _check_bar_clear() -> void:
	var centre: float = _t.get_viewport().get_visible_rect().size.x / 2.0
	var bar := Rect2(Vector2(centre - Hud.BOSS_BAR_SIZE.x / 2.0, Hud.BOSS_BAR_TOP), Hud.BOSS_BAR_SIZE)
	var level_texts: Array[String] = ["PRACTICE", "LEVEL %d" % Levels.count(), "BOSS %d OF %d" % [Levels.count(), Levels.count()]]
	for stage in StormRun.STAGES:
		level_texts.append("STORM %d OF %d" % [stage + 1, StormRun.STAGES])
	var kept := _hud._level.text
	var gap := 1000.0
	for text in level_texts:
		_hud._level.text = text
		var label := Rect2(_hud._level.position, _hud._level.get_combined_minimum_size()).grow(4.0)
		gap = minf(gap, bar.position.x - label.end.x)
		_expect(not label.intersects(bar), "the boss bar stays clear of the level '%s' (%s, bar %s)" % [text, label, bar])
	_hud._level.text = kept
	var kept_lance := _hud._lance.text
	_hud._lance.text = "LANCE 10.0"
	var lance := Rect2(_hud._lance.position, _hud._lance.get_combined_minimum_size()).grow(4.0)
	_hud._lance.text = kept_lance
	_expect(not lance.intersects(bar), "the boss bar stays clear of the lance timer (%s, bar %s)" % [lance, bar])
	print("HUD boss bar %s, clear of the level by %d px and of the lance timer by %d px" % [bar, roundi(gap), roundi(bar.position.x - lance.end.x)])


## On the opening screen every jet, a loaner or a plane of the hangar, stands clear of all the
## buttons by JET_GAP px: the box round its airframe, projected to the screen, touches none
## (#83). The box is larger than the jet's outline, so this is the safe side.
func _check_jet_clear() -> void:
	var buttons: Array[Rect2] = [HangarButton.OPENING_AREA, HangarButton.PRACTICE_OPENING_AREA,
			HangarButton.OPTIONS_OPENING_AREA, HangarButton.STORM_OPENING_AREA]
	var ids: Array[String] = Planes.ids()
	ids.append_array(Loaners.IDS)
	var lowest := 0.0
	var lowest_id := ""
	var top := 100000.0
	var top_id := ""
	for id in ids:
		_player.show_plane(id)
		var box := _player.airframe_box()
		var rect := Rect2()
		for corner in 8:
			var at: Vector2 = _t._camera.unproject_position(box.get_endpoint(corner))
			rect = Rect2(at, Vector2.ZERO) if corner == 0 else rect.expand(at)
		print("MENU JET %s covers y %d to %d, x %d to %d" % [id, roundi(rect.position.y), roundi(rect.end.y), roundi(rect.position.x), roundi(rect.end.x)])
		if rect.position.y < top:
			top = rect.position.y
			top_id = id
		var touched := ""
		for button in buttons:
			if button.grow(JET_GAP).intersects(rect):
				touched = "%s" % button
		_expect(touched == "", "the %s on the opening screen is under no button (%s, %s)" % [id, rect, touched])
	print("MENU JET highest on the opening screen: %s at y %d; the lowest button ends at y %d" % [top_id, roundi(top), roundi(buttons[3].end.y)])
	_player.show_plane(_game.loadout.plane)


# How it is reached.

func check_menu() -> void:
	_few_ticks()
	await _t._reset_run()
	await _t._ticks(10)
	var view := Rect2(Vector2.ZERO, _t.get_viewport().get_visible_rect().size)
	_expect(_game.can_open_storm() and _visit.storm_area() == HangarButton.STORM_OPENING_AREA,
			"a run starts with STORM RUN offered")
	_expect(not _game.storm and not _game.practice and _game.state == Game.State.PLAYING,
			"the menu is not open yet")

	# The layout: every button on screen, big enough and clear of the others.
	var buttons: Array[Rect2] = [HangarButton.STORM_OPENING_AREA]
	var others: Array[Rect2] = [HangarButton.OPENING_AREA, HangarButton.PRACTICE_OPENING_AREA,
			HangarButton.OPTIONS_OPENING_AREA, MuteButton.AREA, PauseScreen.ICON_AREA]
	for button in buttons:
		_expect(view.encloses(button) and button.size.y >= 88.0, "the STORM RUN button is on screen and large (%s)" % button)
		for other in others:
			_expect(not button.intersects(other), "the STORM RUN button has its own place (%s)" % other)
	var areas: Array[Rect2] = [StormScreen.BACK_AREA]
	for index in Loaners.IDS.size():
		areas.append(StormScreen.card_area(index))
	for area in areas:
		_expect(view.encloses(area) and area.size.y >= 88.0 and not area.intersects(MuteButton.AREA),
				"the menu's buttons are on screen, large and clear of the sound button (%s)" % area)
	for i in areas.size():
		for j in range(i + 1, areas.size()):
			_expect(not areas[i].intersects(areas[j]), "the menu's buttons do not overlap (%s, %s)" % [areas[i], areas[j]])
	for box in StormScreen.BOSS_AREAS:
		_expect(view.encloses(box) and not box.intersects(StormScreen.BACK_AREA)
				and not box.intersects(StormScreen.card_area(Loaners.IDS.size() - 1)),
				"the two boss boxes are on screen and clear of the buttons (%s)" % box)

	# The text: every line, as the font measures it, stays inside its own box with room to
	# spare, and each jet's outline stays inside its card, left of the words (#83).
	var widest := 0.0
	var worst_left := 0.0
	var tight := ""
	for line in StormScreen.lines():
		var box: Rect2 = line["box"]
		var inside := box.grow(-StormScreen.TEXT_MARGIN)
		var covered := StormScreen.text_rect(line)
		var room := minf(minf(covered.position.x - inside.position.x, inside.end.x - covered.end.x),
				minf(covered.position.y - inside.position.y, inside.end.y - covered.end.y))
		if tight == "" or room < worst_left:
			tight = "%s (%d px spare)" % [line["text"], roundi(room)]
			worst_left = room
		widest = maxf(widest, covered.size.x)
		_expect(inside.encloses(covered), "the line '%s' stays inside its box (%s in %s)" % [line["text"], covered, box])
	print("MENU TEXT widest line %d px, tightest: %s" % [roundi(widest), tight])
	for index in Loaners.IDS.size():
		var card := StormScreen.card_area(index)
		var bounds := Rect2()
		var first := true
		for part in StormScreen.jet_shapes(Loaners.IDS[index]):
			for point: Vector2 in part["points"]:
				bounds = Rect2(point, Vector2.ZERO) if first else bounds.expand(point)
				first = false
		print("MENU JET %s %s in card %s" % [Loaners.IDS[index], bounds, card])
		_expect(card.grow(-StormScreen.TEXT_MARGIN).encloses(bounds)
				and bounds.end.x <= card.position.x + 210.0 - StormScreen.TEXT_MARGIN,
				"the %s outline stays inside its card and clear of the words (%s)" % [Loaners.IDS[index], bounds])

	_check_bar_clear()
	_check_jet_clear()

	# The keys: T and the gamepad's X, and nothing else uses them.
	var has_key := false
	var has_pad := false
	for event in InputMap.action_get_events("storm"):
		has_key = has_key or (event is InputEventKey and (event as InputEventKey).physical_keycode == KEY_T)
		has_pad = has_pad or (event is InputEventJoypadButton and (event as InputEventJoypadButton).button_index == JOY_BUTTON_X)
	_expect(has_key and has_pad, "the Storm Run has a key and a gamepad button")
	var shared: Array[String] = []
	for action in InputMap.get_actions():
		if action == &"storm" or String(action).begins_with("ui_"):
			continue
		for event in InputMap.action_get_events("storm"):
			if InputMap.action_has_event(action, event):
				shared.append(String(action))
	_expect(shared.is_empty(), "no other action shares the Storm Run's controls (%s)" % [shared])

	# Touch: the button opens the menu, and the tap that opened it starts nothing.
	await _press_at(HangarButton.STORM_OPENING_AREA.get_center())
	_expect(_game.state == Game.State.STORM_MENU and not _game.can_visit_hangar(),
			"a tap on STORM RUN opens the loaner choice")
	_expect(not _player.is_physics_processing() and _game.enemies.alive().is_empty(),
			"and the flight waits behind it")
	_expect(_hud.is_footer_shown(), "the version and build stay on screen in the menu")
	_expect(not _game.start_storm("kestrel") and not _game.start_storm("") and not _game.start_storm("nighthawk"),
			"only a loaner can be chosen")
	await _press_at(StormScreen.card_area(0).get_center())
	_expect(_game.state == Game.State.STORM_MENU, "a press right after opening is ignored")
	await _t._ticks(_lock_ticks())
	await _press_at(Vector2(360.0, 1250.0))
	_expect(_game.state == Game.State.STORM_MENU, "a tap beside the buttons does nothing")
	await _press_at(StormScreen.BACK_AREA.get_center())
	_expect(_game.state == Game.State.PLAYING and not _game.storm and not _game.practice
			and _game.level == 1 and _game.lives == Game.START_LIVES and _hud.level_text() == "LEVEL 1",
			"BACK returns to a fresh run")
	_expect(not _t._fire_button.is_held() and not _t._joystick.is_active(), "no tap steered or fired")

	# Choosing by touch: each card flies its own jet.
	for index in Loaners.IDS.size():
		await _open_menu()
		await _press_at(StormScreen.card_area(index).get_center())
		var id := Loaners.IDS[index]
		_expect(_game.storm and _game.practice and _game.storm_loaner == id and _game.loadout.plane == id
				and _game.state == Game.State.PLAYING and _game.lives == Game.START_LIVES
				and _game.level == 1 and _game.storm_stage == 1,
				"the %s card starts the Storm Run with that jet, three lives, stage 1" % id)
		_expect(not _t._fire_button.is_held(), "the tap on the card did not fire")
		_expect(_hud.level_text() == "STORM 1 OF 2", "the screen says which stage it is (%s)" % _hud.level_text())
		_game.exit_practice()

	# Keys: T opens, up and down move, fire chooses, T or H go back.
	await _t._reset_run()
	await _t._ticks(10)
	await _t._tap_key("storm")
	_expect(_game.state == Game.State.STORM_MENU, "T opens the loaner choice")
	await _t._tap_key("fire")
	_expect(_game.state == Game.State.STORM_MENU, "fire right after opening is ignored")
	await _t._ticks(_lock_ticks())
	await _t._tap_key("storm")
	_expect(_game.state == Game.State.PLAYING and not _game.storm, "T again goes back")
	await _open_menu()
	await _t._tap_key("move_down")
	await _t._tap_key("fire")
	_expect(_game.storm and _game.storm_loaner == Loaners.BASTION, "down, then fire starts the second jet")
	_game.exit_practice()
	await _open_menu()
	await _t._tap_key("fire")
	_expect(_game.storm and _game.storm_loaner == Loaners.DART, "fire on the first card starts the Dart")
	_game.exit_practice()
	await _open_menu()
	for step in Loaners.IDS.size() + 3:
		await _t._tap_key("move_down")
	await _t._tap_key("fire")
	_expect(_game.state == Game.State.PLAYING and not _game.storm, "the cursor stops at BACK, and fire leaves")
	await _open_menu()
	await _t._tap_key("hangar")
	_expect(_game.state == Game.State.PLAYING and not _game.storm, "H goes back too")
	await _open_menu()
	await _t._tap_key("restart")
	_expect(_game.storm and _game.storm_loaner == Loaners.DART, "the restart key chooses the highlighted card")
	_game.exit_practice()

	# It is offered only where the controls are offered: the first seconds of a run.
	await _t._reset_run()
	await _t._ticks(int(Game.OPENING_VISIT * 60.0) + 30)
	_expect(not _game.can_open_storm() and not _game.open_storm_menu() and not _visit.storm_area().has_area(),
			"after the opening seconds there is no Storm Run")
	await _t._tap_key("storm")
	_expect(_game.state == Game.State.PLAYING and not _game.storm, "and T does nothing")
	await _t._start_boss(1, 1)
	_expect(not _game.can_open_storm() and not _game.open_storm_menu(), "not in a boss fight")
	await _t._reset_run()
	_game.lives = 1
	await _t._lose_all_lives()
	await _t._ticks(90)
	_expect(_game.is_over() and not _game.can_open_storm() and not _game.open_storm_menu()
			and not _visit.storm_area().has_area(), "not on the end panel of a run")
	await _t._reset_run()
	await _t._open_hangar(1)
	_expect(not _game.can_open_storm() and not _game.open_storm_menu(), "not in the hangar")
	await _t._reset_run()
	await _t._ticks(10)
	_game.encounters.mark(2)
	_expect(_game.open_practice_menu() and not _game.can_open_storm() and not _game.open_storm_menu(),
			"not from the practice list")
	_game.exit_practice()
	await _t._reset_run()
	_expect(_game.open_options() and not _game.open_storm_menu(), "not behind the controls screen")
	_game.close_options()
	await _t._reset_run()
	_usual_ticks()


# The gates.

func check_gates() -> void:
	await _begin(Loaners.DART)
	var gates := _game.gates
	_expect(gates.is_built() and gates.pool_size() == StormGates.POOL_SIZE and gates.flying().is_empty()
			and gates.progress == 0 and _hud.gates_text() == "GATES 0 OF 3",
			"a Storm Run starts with no gate flown (%s)" % _hud.gates_text())
	var lives := _game.lives

	# Flying through one counts once, in a line or weaving across its height.
	await _fly_gate(0.0)
	_expect(gates.progress == 1 and _game.storm_gates_total == 1 and _hud.gates_text() == "GATES 1 OF 3"
			and lives == _game.lives and not _hud.is_boss_bar_shown(),
			"a gate flown through counts one (%s)" % _hud.gates_text())
	_expect(gates.flying().is_empty() and _game.loadout.step(Catalog.SHIELD) == 0,
			"and the gate is gone, with no shield for one")
	await _begin(Loaners.DART)
	gates = _game.gates
	_game.gates.launch(0.0, Playfield.TOP_Y + 0.5)
	var ticks := 0
	while not gates.flying().is_empty() and ticks < 600:
		# The jet weaves up and down across the gate's height: it meets the gate many times.
		_player.position.y = -6.0 + (1.0 if (ticks / 4) % 2 == 0 else 0.0)
		await _t._ticks(1)
		ticks += 1
	_expect(gates.progress == 1 and _game.storm_gates_total == 1,
			"meeting one gate again and again counts it once (%d)" % gates.progress)

	# A miss is harmless: wide of the opening, or entered from the side after it has passed.
	await _begin(Loaners.DART)
	gates = _game.gates
	await _fly_gate(3.6)
	_expect(gates.progress == 0 and _game.lives == Game.START_LIVES and _game.state == Game.State.PLAYING
			and _game.loadout.step(Catalog.SHIELD) == 0 and _game.kills == 0 and not _game.is_protected(),
			"a gate flown past costs nothing and gives nothing")
	gates.launch(3.0, Playfield.TOP_Y + 0.5)
	ticks = 0
	while not gates.flying().is_empty() and gates.flying()[0].y > -6.5 and ticks < 600:
		await _t._ticks(1)
		ticks += 1
	_player.place(Vector3(3.0, -6.0, 0.0))  # into the opening, a moment too late
	while not gates.flying().is_empty() and ticks < 900:
		await _t._ticks(1)
		ticks += 1
	_expect(gates.progress == 0 and _game.lives == Game.START_LIVES, "a gate entered from the side after it passed does not count")
	_player.place(Vector3(0.0, -6.0, 0.0))
	await _t._ticks(2)

	# The opening's edge, and two gates met in the same tick.
	await _begin(Loaners.DART)
	gates = _game.gates
	var inside := StormGates.HALF_WIDTH - 0.05
	var outside := StormGates.HALF_WIDTH + 0.05
	for x: float in [inside, outside, -inside, -outside]:
		gates.launch(x, Playfield.TOP_Y + 0.5)
	await _until_gates_gone()
	_expect(gates.progress == 2 and _game.storm_gates_total == 2 and _game.storm_shields == 1
			and _game.loadout.step(Catalog.SHIELD) == 1,
			"two gates met in one tick count two, inside the opening only, and give one shield (%d, %d)"
			% [gates.progress, _game.storm_shields])
	_expect(_game._shield.visible and _hud.gates_text() == "GATES 2 OF 3  SHIELD",
			"the shield is on the jet and on the screen (%s)" % _hud.gates_text())

	# The third gate counts and gives nothing; the count stops at three.
	await _fly_gate(0.0)
	await _fly_gate(0.0)
	_expect(gates.progress == StormRun.GATES_PER_WAVE and _game.storm_gates_total == 3
			and _game.storm_shields == 1 and _game.loadout.step(Catalog.SHIELD) == 1,
			"a third gate counts, and the shield does not stack (%d, %d)" % [gates.progress, _game.storm_shields])

	# The shield takes one hit; one shield a wave, so flying more gates earns no second.
	_game.enemies.launch_scout(_t._player_position())
	await _t._ticks(3)
	_expect(_game.lives == Game.START_LIVES and _game.loadout.step(Catalog.SHIELD) == 0 and _game.is_protected(),
			"the shield takes a hit and is spent")
	await _t._ticks(90)
	await _fly_gate(0.0)
	_expect(_game.storm_shields == 1 and _game.loadout.step(Catalog.SHIELD) == 0,
			"once it is spent, more gates in the same wave earn no second")

	# A new wave counts its own: the count starts again, and the shield is on offer once more.
	_game.skip_to_wave(1)
	await _t._ticks(2)
	await _t._settle()
	_expect(gates.progress == 0 and _hud.gates_text() == "GATES 0 OF 3",
			"a new wave starts its count again (%s)" % _hud.gates_text())
	await _fly_gate(-0.5)
	await _fly_gate(0.5)
	_expect(gates.progress == 2 and _game.storm_shields == 2 and _game.loadout.step(Catalog.SHIELD) == 1,
			"and two more gates make the next shield")
	# A shield still held is not topped up by the next wave's gates.
	_game.skip_to_wave(1)
	await _t._ticks(2)
	await _fly_gate(-0.5)
	await _fly_gate(0.5)
	_expect(gates.progress == 2 and _game.storm_shields == 2 and _game.loadout.step(Catalog.SHIELD) == 1,
			"a shield that is still held is not doubled")

	# A gate is harmless to the jet and cannot be shot.
	await _begin(Loaners.DART)
	gates = _game.gates
	gates.launch(_player.position.x, _player.position.y + 2.0)
	_game.guns.fire_shot(Vector2(_player.position.x, _player.position.y + 1.0), false)
	await _t._ticks(20)
	var kept := gates.flying().size()
	_expect(kept == 1 and _game.lives == Game.START_LIVES and _game.kills == 0,
			"a shot passes through a gate, and a gate hurts nobody")
	await _until_gates_gone()

	# More gates than the pool holds are skipped and counted, never built.
	await _begin(Loaners.DART)
	gates = _game.gates
	var nodes := _t.get_tree().get_node_count()
	for index in StormGates.POOL_SIZE + 2:
		gates.launch(-4.0 + index, Playfield.TOP_Y + 0.5)
	_expect(gates.flying().size() == StormGates.POOL_SIZE and gates.skipped == 2
			and _t.get_tree().get_node_count() == nodes, "a full pool skips a gate and builds nothing")
	gates.skipped = 0
	await _t._reset_run()


# Skipping ahead, and the gates' own part in a real wave.

func check_skip() -> void:
	await _begin(Loaners.DART)
	_game.set_spawning(true)
	_game._protection = 600.0
	# Skip to the boss of stage 1 in the middle of a wave with gates in the air.
	_game.skip_to_wave(1)
	await _t._ticks(60)
	_game.gates.launch(3.0, Playfield.TOP_Y - 3.0)
	_game.skip_to_wave(2)
	await _t._ticks(2)
	_expect(_game.boss.is_active() and _game.boss.kind == "breakwater" and _game.gates.flying().is_empty()
			and _game.gates.progress == 0, "skipping to the boss puts the gates away")
	_game.skip_to_wave(1)
	await _t._ticks(2)
	_expect(not _game.boss.is_active() and _game.mission.wave == 1 and _game.gates.progress == 0
			and _game.storm and _game.lives == Game.START_LIVES, "and skipping back starts the wave afresh")
	# Jump straight to stage 2, as the calm between the stages does.
	_game.storm_stage = 2
	_game.skip_to_level(2)
	await _t._ticks(2)
	_expect(_game.level == 2 and _hud.level_text() == "STORM 2 OF 2" and _game.gates.progress == 0
			and _game.boss.kind == "tempest" and _game.loadout.plane == Loaners.DART,
			"stage 2 is the Tempest's, flown with the same jet (%s)" % _hud.level_text())
	await _t._reset_run()


# The gates of a real wave, flown for real (#83).

## The third gate of a wave launches last and takes 3 s to reach the jet, and the wave
## used to end and put it away before that. Every wave, flown in both stages with both
## jets, with every ship left alone and with every ship shot the moment it appears.
func check_natural_gates() -> void:
	for stage in range(1, StormRun.STAGES + 1):
		for loaner: String in Loaners.IDS:
			for fast in [false, true]:
				await _fly_wave(stage, loaner, fast, [true, true, true])
	# Gate 1 missed on purpose: gates 2 and 3 make the shield, so it waits for the third.
	for stage in range(1, StormRun.STAGES + 1):
		for fast in [false, true]:
			await _fly_wave(stage, Loaners.DART, fast, [false, true, true])
	await _t._reset_run()


## One wave of `stage` with `loaner`, from the start of the stage to its boss, with a pilot
## that flies through the gates of `wanted` (true for each of the three, in the order they
## launch) and around the rest. Ships are shot down at once when `fast`.
func _fly_wave(stage: int, loaner: String, fast: bool, wanted: Array) -> void:
	var how := "stage %d, %s, %s, gates %s" % [stage, loaner, "every ship shot at once" if fast else "no kill",
			",".join(wanted.map(func(flown: bool) -> String: return "flown" if flown else "missed"))]
	await _begin(loaner)
	if stage == 2:
		_game.storm_stage = 2
		_game.skip_to_level(2)
	_game.set_spawning(true)
	_game._protection = 600.0
	var gates := _game.gates
	var gate_x: Array[float] = []
	for formation: Dictionary in StormRun.waves(stage)[0]:
		if formation["kind"] == "gate":
			gate_x.append(float(formation["x"]))
	var expected := wanted.count(true)
	var progress_seen: Array[int] = []
	var shield_at := -1  # the count the shield came with
	var last_flying := 0
	var called_over_a_gate := false
	var ticks := 0
	while ticks < NATURAL_TICKS and not _game.boss.is_active() and _game.state == Game.State.PLAYING:
		if fast:
			for ship in _game.enemies.alive():
				_game._kill_ship(ship)
		_steer(_gate_to_fly(gates, gate_x, wanted))
		await _t._ticks(1)
		ticks += 1
		if progress_seen.is_empty() and gates.progress > 0 or not progress_seen.is_empty() and gates.progress != progress_seen.back():
			progress_seen.append(gates.progress)
			if shield_at < 0 and _game.storm_shields > 0:
				shield_at = gates.progress
		if _game.boss.is_active():
			# The boss is called on the tick that follows a calm with no gate in the air.
			called_over_a_gate = last_flying > 0
		last_flying = gates.flying().size()
	_steer(NAN)
	var want: Array[int] = []
	for count in range(1, expected + 1):
		want.append(count)
	print("GATES %s: boss after %d ticks, counts %s, shield with %d" % [how, ticks, progress_seen, shield_at])
	_expect(_game.boss.is_active() and ticks < NATURAL_TICKS,
			"%s: the wave ends in its boss, with no stall (%d ticks)" % [how, ticks])
	_expect(progress_seen == want and _game.storm_gates_total == expected,
			"%s: every gate flown counts, the last one included (%s, %d)" % [how, progress_seen, _game.storm_gates_total])
	_expect(not called_over_a_gate, "%s: the boss is not called while a gate is in the air" % how)
	_expect(shield_at == StormRun.GATES_FOR_SHIELD and _game.storm_shields == 1 and _game.loadout.step(Catalog.SHIELD) == 1,
			"%s: the shield comes with the second gate flown, once (at %d, %d)" % [how, shield_at, _game.storm_shields])
	_expect(_game.lives == Game.START_LIVES and _game.state == Game.State.PLAYING,
			"%s: and the jet was never hit" % how)


## Where the jet is sent: the lowest gate still above it when the pilot means to fly it,
## else far from that gate, and the middle when no gate is in the air.
func _gate_to_fly(gates: StormGates, gate_x: Array[float], wanted: Array) -> float:
	var lowest := Vector2(0.0, INF)
	for gate: Vector2 in gates.flying():
		if gate.y > _player.position.y and gate.y < lowest.y:
			lowest = gate
	if lowest.y == INF:
		return 0.0
	var nearest := 0
	for index in gate_x.size():
		if absf(gate_x[index] - lowest.x) < absf(gate_x[nearest] - lowest.x):
			nearest = index
	return lowest.x if wanted[nearest] else -signf(lowest.x) * 3.5


## Holds the keys that move the jet to x, or lets go of them for NAN.
func _steer(x: float) -> void:
	var gap := 0.0 if is_nan(x) else x - _player.position.x
	for action: String in ["move_left", "move_right"]:
		var wanted := gap < -STEER_DEAD_ZONE if action == "move_left" else gap > STEER_DEAD_ZONE
		if wanted:
			Input.action_press(action)
		else:
			Input.action_release(action)


# Pause.

func check_pause() -> void:
	await _begin(Loaners.BASTION)
	_game.gates.launch(2.0, Playfield.TOP_Y - 1.0)
	await _t._ticks(30)
	var before := _field()
	_expect(_pause.pause() and _t.get_tree().paused, "a Storm Run can be paused")
	await _t._ticks(200)
	_expect(_field() == before and _pause.mode == PauseScreen.Mode.PAUSED,
			"nothing moves while it is paused: gates, count and lives stay (%s)" % [before])
	_pause.start_countdown()
	await _t._ticks(100)
	_expect(_pause.mode == PauseScreen.Mode.COUNTDOWN and _field() == before, "and not during the beats either")
	await _t._ticks(60)
	_expect(not _t.get_tree().paused and _pause.mode == PauseScreen.Mode.OFF, "then the flight goes on")
	await _t._ticks(20)
	_expect(_field() != before and _game.storm, "the gate falls on afterwards")

	# Through a pause during a boss: the warning does not run.
	_game.skip_to_wave(2)
	await _t._until_phase(Boss.Phase.WARNING)
	await _t._ticks(10)
	before = _field()
	var boss_time := _game.boss.phase_time()
	_expect(_pause.pause(), "a boss fight of the Storm Run can be paused")
	await _t._ticks(120)
	_expect(_game.boss.phase_time() == boss_time and _field() == before, "the boss's warning waits too")

	# RETRY and EXIT of the pause screen, by touch: they are those of the Storm Run.
	await _press_at(PauseScreen.EXIT_AREA.get_center() + Vector2(0.0, 0.0))
	_expect(not _t.get_tree().paused and _pause.mode == PauseScreen.Mode.OFF and not _game.storm
			and not _game.practice and _game.level == 1, "EXIT STORM RUN of the pause screen returns to a fresh run")
	await _begin(Loaners.DART)
	_game.storm_stage = 2
	_game.skip_to_level(2)
	_game.loadout.upgrade(Catalog.SHIELD)
	await _t._ticks(5)
	_expect(_pause.pause(), "paused in stage 2 with a shield")
	await _press_at(PauseScreen.RETRY_AREA.get_center())
	_expect(not _t.get_tree().paused and _pause.mode == PauseScreen.Mode.OFF and _game.storm
			and _game.storm_stage == 1 and _game.level == 1 and _game.storm_loaner == Loaners.DART
			and _game.lives == Game.START_LIVES and _game.loadout.step(Catalog.SHIELD) == 0
			and _game.gates.progress == 0 and _game.storm_shields == 0 and not _game.boss.is_active(),
			"RETRY of the pause screen starts stage 1 again with the same jet, no shield")
	await _t._reset_run()
	await _t._ticks(3)
	_expect(not _game.storm and not _t.get_tree().paused, "a fresh run after all of it")
	await _t._reset_run()


# Both ways it ends, retry, exit.

func check_outcomes() -> void:
	var saved := _Watch.new(_game)
	# Victory, flown for real by the pilot, with the jet protected so that the run is about
	# the mode, not the dodging: the bosses' dodge routes are in check_storm_bosses.gd.
	await _begin(Loaners.DART)
	_game.set_spawning(true)
	_game._protection = 600.0
	var pilot := AutoPilot.new(_game, _player)
	var seen := {"kinds": [], "break": false, "banner": ""}
	var ticks := 0
	var protection_stage := 1
	while _game.state == Game.State.PLAYING and ticks < 14000:
		if _game.storm_stage != protection_stage:
			protection_stage = _game.storm_stage
			_game._protection = 600.0
		var kinds: Array = seen["kinds"]
		if _game.boss.is_active() and (kinds.is_empty() or kinds.back() != _game.boss.kind):
			kinds.append(_game.boss.kind)
		if _game._break_left > 0.0 and not seen["break"]:
			seen["break"] = true
			_expect(not _game.boss.is_active() and _game.gates.flying().is_empty() and _game.lives == Game.START_LIVES
					and _game.boss.active_pulses().is_empty() and _game.enemies.bolts().is_empty(),
					"the calm between the stages is a clear sky")
		if _game._break_left > 0.0 and seen["banner"] == "":
			seen["banner"] = _hud.banner_text()  # the screen reads it on the picture after
		var wanted := NAN
		var gates := _game.gates.flying()
		for gate: Vector2 in gates:
			if gate.y > _player.position.y:
				wanted = gate.x
				break
		if is_nan(wanted):
			wanted = pilot.best_target()
		Input.action_press("fire")
		pilot.fly(wanted)
		await _t._ticks(1)
		ticks += 1
	Input.action_release("fire")
	await _t._ticks(3)
	_expect(_game.state == Game.State.PRACTICE_OVER and _practice_won(), "the Storm Run is won in %d ticks" % ticks)
	_expect(seen["kinds"] == ["breakwater", "tempest"], "the bosses came in order (%s)" % [seen["kinds"]])
	_expect(seen["break"] and String(seen["banner"]).begins_with("STAGE 1 CLEAR"),
			"the stage ends with a clear banner (%s)" % String(seen["banner"]).replace("\n", " / "))
	_expect(_game.storm_stage == 2 and _game.lives == Game.START_LIVES, "it ended in stage 2 with every life")
	_expect(_game.storm_gates_total >= 2 and _game.gates.skipped == 0 and _game.enemies.aimed_skipped == 0
			and _game.boss.pulses_skipped == 0 and _game.ships_skipped == 0,
			"%d gates flown, and no pool ever ran out (%d, %d, %d, %d)" % [_game.storm_gates_total,
			_game.gates.skipped, _game.enemies.aimed_skipped, _game.boss.pulses_skipped, _game.ships_skipped])
	_expect(_practice.storm_headline() == "STORM CLEARED" and _practice.storm_lines()[0] == "BREAKWATER and TEMPEST down"
			and _practice.storm_lines()[1].ends_with("Nothing was saved."),
			"the result says it was won (%s)" % [_practice.storm_lines()])
	var flown := _game.storm_gates_total
	var earned := _game.storm_shields
	var wordings := {[0, 0]: "0 gates, 0 shields.", [1, 0]: "1 gate, 0 shields.", [1, 1]: "1 gate, 1 shield.",
			[6, 2]: "6 gates, 2 shields."}
	for counts: Array in wordings:
		_game.storm_gates_total = counts[0]
		_game.storm_shields = counts[1]
		_expect(_practice.storm_lines()[1].begins_with(wordings[counts]),
				"the result says '%s' for %s (%s)" % [wordings[counts], counts, _practice.storm_lines()[1]])
	_game.storm_gates_total = flown
	_game.storm_shields = earned
	_expect(saved.same(_game), "winning changes no balance, record or plane (%s)" % saved.text(_game))
	_expect(_game.is_over() == false and not _game.can_open_storm(), "the result panel is not the run's end panel")

	# Retry by keys: the same jet, stage 1, three lives, nothing carried over. What follows
	# is timing (a tap right after the end, a lock), so a picture holds few ticks.
	_few_ticks()
	await _t._ticks(40)
	await _t._tap_key("restart")
	_expect_retried(Loaners.DART, "a retry with R after the win")
	_expect(_hud.gates_text() == "GATES 0 OF 3", "a retry counts its gates afresh")

	# Defeat in stage 1: three real hits.
	await _lose_lives()
	_expect(_game.state == Game.State.PRACTICE_OVER and not _practice_won() and _game.storm_stage == 1
			and _game.lives <= 0, "three hits end the Storm Run")
	_expect(_practice.storm_headline() == "SHOT DOWN" and _practice.storm_lines()[0] == "Shot down in stage 1 of 2",
			"the result says where (%s)" % [_practice.storm_lines()])
	_expect(saved.same(_game), "losing changes no balance, record or plane (%s)" % saved.text(_game))
	_expect(not _player.visible, "the jet is gone")

	# Retry by touch, after the press lock; a tap during the lock does nothing.
	await _press_at(PracticeScreen.RETRY_AREA.get_center())
	_expect(_game.state == Game.State.PRACTICE_OVER, "a tap right after the end does nothing")
	await _t._ticks(_lock_ticks())
	await _press_at(PracticeScreen.RETRY_AREA.get_center())
	_expect_retried(Loaners.DART, "a tap on RETRY")

	# Defeat in stage 2, with the shield going first, then exit by touch.
	_game.storm_stage = 2
	_game.skip_to_level(2)
	_game.loadout.upgrade(Catalog.SHIELD)
	await _t._ticks(5)
	_game._protection = 0.0
	_game.enemies.launch_scout(_t._player_position())
	await _t._ticks(3)
	_expect(_game.lives == Game.START_LIVES and _game.loadout.step(Catalog.SHIELD) == 0, "the shield of stage 2 takes the first hit")
	await _lose_lives()
	_expect(_game.state == Game.State.PRACTICE_OVER and _practice.storm_lines()[0] == "Shot down in stage 2 of 2",
			"a defeat in stage 2 says so (%s)" % [_practice.storm_lines()])
	await _t._ticks(_lock_ticks())
	await _press_at(PracticeScreen.EXIT_AREA.get_center())
	_expect_fresh_campaign("EXIT on the result panel")
	_expect(saved.same(_game), "exit leaves balance, records and plane as they were (%s)" % saved.text(_game))

	# Exit by key, from a win; and a retry after a win, by touch.
	await _begin(Loaners.BASTION)
	_game._protection = 600.0
	_game.storm_stage = 2
	_game.skip_to_level(2)
	_game._protection = 600.0
	_game.skip_to_wave(_game.mission.waves.size() + 1)
	await _t._until_phase(Boss.Phase.EXPOSED)
	_game.boss.health = 1
	_game.guns.fire_shot(Vector2(_game.boss.position.x, _game.boss.position.y - 0.9), false)
	await _t._ticks(3)
	_expect(_game.state == Game.State.PRACTICE_OVER and _practice_won(), "a last shot on the Tempest wins")
	await _t._ticks(_lock_ticks())
	await _press_at(PracticeScreen.RETRY_AREA.get_center())
	_expect_retried(Loaners.BASTION, "a tap on RETRY after the win")
	await _lose_lives()
	await _t._ticks(_lock_ticks())
	await _t._tap_key("hangar")
	_expect_fresh_campaign("H on the result panel")
	_expect(saved.same(_game), "and still nothing changed (%s)" % saved.text(_game))
	_usual_ticks()

	# The campaign goes on as before, after all of it: its first boss, its hangar, its record.
	await _t._reset_run()
	_game.career.cr = 100
	_game.skip_to_level(1)
	await _t._fell_boss()
	await _t._ticks(int((Game.HANGAR_DELAY + Hangar.OPEN_LOCK) * 60.0) + 10)
	await _t._settle()
	_expect(_game.state == Game.State.HANGAR and _game.level == 1 and _game.encounters.has(1, _game.career)
			and not _game.encounters.has(2, _game.career) and not _game.storm and not _game.practice,
			"the campaign's first boss still opens the hangar after a Storm Run (state %d, level %d, storm %s)" % [_game.state, _game.level, _game.storm])
	await _t._reset_run()


# Nothing is saved.

func check_saves() -> void:
	_clean()
	DirAccess.make_dir_recursive_absolute(DIRECTORY)
	var career := Career.new(DIRECTORY + "career.json")
	career.cr = 4321
	career.owned.append(Planes.KESTREL)
	career.selected = Planes.KESTREL
	career.best_level = 4
	_expect(career.save(), "the test career is saved")
	var encounters := Encounters.new(DIRECTORY + "encounters.json")
	encounters.mark(2)
	encounters.mark(3)
	var times := ChallengeTimes.new(DIRECTORY + "challenge.json")
	times.record(Planes.KESTREL, 3600)
	# A trailing blank line in each file: any save of the game would write it away, and
	# the files would no longer be byte for byte what they are now.
	for name in _names():
		var file := FileAccess.open(DIRECTORY + name, FileAccess.READ_WRITE)
		file.seek_end()
		file.store_string("\n\n")
		file.close()
	var before := _files()
	_expect(before.size() >= 4, "there are files to protect (%s)" % [before.keys()])
	_expect(Career.new(DIRECTORY + "career.json").owns(Planes.KESTREL), "the marked file still loads")

	await _t._reset_run()
	_game.career = Career.new(DIRECTORY + "career.json")
	_game.encounters = Encounters.new(DIRECTORY + "encounters.json")
	_game.challenge_times = ChallengeTimes.new(DIRECTORY + "challenge.json")
	_game.restart()
	await _t._ticks(10)
	var plane := _game.loadout.plane
	_expect(plane == Planes.KESTREL and _game.career.cr == 4321, "the run opens on the equipped Kestrel")
	await _open_menu()
	_game.start_storm(Loaners.BASTION)
	await _t._ticks(5)
	_expect(_game.loadout.plane == Loaners.BASTION and _game.career.selected == Planes.KESTREL
			and _game.career.owns(Planes.KESTREL), "the Storm Run flies a loaner; the career keeps the Kestrel")
	_game.set_spawning(true)
	_game._protection = 600.0
	# Win: stage 1's boss falls at once, a break, stage 2's boss falls at once.
	await _win_fast()
	_expect(_game.state == Game.State.PRACTICE_OVER and _practice_won(), "a Storm Run was won")
	await _t._ticks(_lock_ticks())
	await _t._tap_key("restart")
	_expect(_game.storm and _game.storm_stage == 1, "and retried")
	await _lose_lives()
	_expect(_game.state == Game.State.PRACTICE_OVER and not _practice_won(), "and lost")
	await _t._ticks(_lock_ticks())
	await _t._tap_key("hangar")
	_expect_fresh_campaign("exit")
	# Buying and choosing are not reachable inside it either.
	await _open_menu()
	_game.start_storm(Loaners.DART)
	_expect(not _game.buy_plane(Planes.RAPTOR) and not _game.buy_gear(Catalog.SHIELD) and not _game.choose_plane(Planes.NIGHTHAWK)
			and not _game.visit_hangar(), "nothing can be bought or chosen inside a Storm Run")
	_game.exit_practice()

	var after := _files()
	_expect(after == before, "no save file was written, touched or added (%s)" % [_difference(before, after)])
	_expect(_game.loadout.plane == Planes.KESTREL and _game.career.selected == Planes.KESTREL and _game.career.cr == 4321
			and _game.career.owns(Planes.KESTREL) and _game.career.best_level == 4,
			"the Kestrel is owned and equipped when the run is over")
	# A restart of the game reads the same.
	var reloaded := Career.new(DIRECTORY + "career.json")
	_expect(reloaded.owns(Planes.KESTREL) and reloaded.selected == Planes.KESTREL and reloaded.cr == 4321
			and reloaded.owned == _game.career.owned and reloaded.best_level == 4 and reloaded.notice == "",
			"and a reload finds the same career (%s)" % reloaded.notice)
	var met: Array[int] = [2, 3]
	_expect(Encounters.new(DIRECTORY + "encounters.json").met == met
			and ChallengeTimes.new(DIRECTORY + "challenge.json").ticks(Planes.KESTREL) == 3600,
			"and the same encounters and challenge time")
	await _t._reset_run()
	_clean()


# Runs after runs.

func check_repeats() -> void:
	await _begin(Loaners.DART)
	_game.set_spawning(true)
	_game._protection = 600.0
	await _t._ticks(400)
	var nodes := _t.get_tree().get_node_count()
	var connections: int = _t._connection_count()
	var pools := [_game.gates.pool_size(), _game.enemies.aimed_pool_size(), _game.boss.pulse_pool_size()]
	for round in 3:
		_game.exit_practice()
		await _open_menu()
		_game.start_storm(Loaners.IDS[round % 2])
		_game.set_spawning(true)
		_game._protection = 600.0
		await _t._ticks(400)
		_game.retry_practice()
		await _t._ticks(200)
	_expect(_t.get_tree().get_node_count() == nodes, "Storm Runs after Storm Runs build and free no node (%d, %d)"
			% [_t.get_tree().get_node_count(), nodes])
	_expect(_t._connection_count() == connections, "and connect nothing twice")
	_expect([_game.gates.pool_size(), _game.enemies.aimed_pool_size(), _game.boss.pulse_pool_size()] == pools,
			"and no pool changes its size")
	await _t._reset_run()


# Helpers.

## A fresh run, the menu, and the Storm Run with `loaner`, spawning off.
func _begin(loaner: String) -> void:
	await _t._reset_run()
	await _open_menu()
	_game.start_storm(loaner)
	await _t._ticks(3)
	await _t._settle()  # the screen reads the count and the stage on the next picture


## Few ticks to a picture from here until `_usual_ticks()`.
func _few_ticks() -> void:
	Engine.max_physics_steps_per_frame = FEW_TICKS


func _usual_ticks() -> void:
	Engine.max_physics_steps_per_frame = _usual_steps


func _open_menu() -> void:
	await _t._ticks(3)
	_game.open_storm_menu()
	await _t._ticks(_lock_ticks())


func _lock_ticks() -> int:
	return int(StormScreen.PRESS_LOCK * 60.0) + 6


## A tap as a finger makes it.
func _press_at(at: Vector2) -> void:
	_t._touch_event(8, at, true)
	_t._touch_event(8, at, false)
	await _t._settle()


func _until_gates_gone() -> void:
	var ticks := 0
	while not _game.gates.flying().is_empty() and ticks < 600:
		await _t._ticks(1)
		ticks += 1
	await _t._settle()  # the screen reads the count on the next picture


func _fly_gate(x: float) -> void:
	_game.gates.launch(x, Playfield.TOP_Y + 0.5)
	await _until_gates_gone()


## Everything a pause must freeze.
func _field() -> Array:
	var gates: Array = []
	for gate: Vector2 in _game.gates.flying():
		gates.append(gate)
	return [gates, _game.gates.progress, _game.lives, _game.run_time, _t._player_position(), _game.boss.phase_time()]


func _practice_won() -> bool:
	return _practice._won


## Hits from a Scout each time the jet can be hit, until the Storm Run is over.
func _lose_lives() -> void:
	var guard := 0
	while _game.state == Game.State.PLAYING and guard < 40:
		_game._protection = 0.0
		_game.enemies.launch_scout(_t._player_position() + Vector2(0.0, 0.5))
		await _t._ticks(4)
		guard += 1


## Both bosses fall at once: a last shot in each one's open window.
func _win_fast() -> void:
	var guard := 0
	while _game.state == Game.State.PLAYING and guard < 2000:
		if _game.boss.is_active() and _game.boss.phase == Boss.Phase.EXPOSED:
			_game.boss.health = 1
			_game.guns.fire_shot(Vector2(_game.boss.position.x, _game.boss.position.y - 0.9), false)
		elif _game.mission.phase == Mission.Phase.WAVE and _game.storm_stage > 0 and not _game.boss.is_active():
			_game.skip_to_wave(_game.mission.waves.size() + 1)
		_game._protection = 600.0
		await _t._ticks(3)
		guard += 1


func _expect_retried(loaner: String, how: String) -> void:
	_expect(_game.state == Game.State.PLAYING and _game.storm and _game.storm_stage == 1 and _game.level == 1
			and _game.storm_loaner == loaner and _game.loadout.plane == loaner and _game.lives == Game.START_LIVES
			and _game.loadout.step(Catalog.SHIELD) == 0 and _game.gates.progress == 0 and _game.storm_shields == 0
			and _game.storm_gates_total == 0 and not _game.boss.is_active() and _game.gates.flying().is_empty()
			and _game.enemies.alive().is_empty() and _game.enemies.bolts().is_empty() and _player.visible
			and _game.boss.active_pulses().is_empty() and _game.enemies.aimed_bolts().is_empty()
			and not _hud.is_boss_bar_shown() and not _hud.is_game_over_shown(),
			"%s starts the same Storm Run again: same jet, stage 1, three lives, no shield, a clear sky" % how)


func _expect_fresh_campaign(how: String) -> void:
	_expect(_game.state == Game.State.PLAYING and not _game.storm and not _game.practice and not _game.challenge
			and _game.level == 1 and _game.lives == Game.START_LIVES and _game.score == 0
			and _game.loadout.plane == _game.career.selected and not _game.boss.is_active()
			and _game.gates.flying().is_empty() and _game.enemies.aimed_bolts().is_empty()
			and _hud.level_text() == "LEVEL 1" and _hud.gates_text() == ""
			and _game.mission.waves == Levels.waves(1, 0) and _game.enemies.pace == Levels.pace(1)
			and _player.visible and not _t.get_tree().paused,
			"%s goes back to a fresh campaign run on the equipped plane" % how)


func _names() -> Array[String]:
	var names: Array[String] = []
	var directory := DirAccess.open(DIRECTORY)
	if directory == null:
		return names
	for name in directory.get_files():
		names.append(name)
	names.sort()
	return names


## Every file of the test directory, with its bytes' hash.
func _files() -> Dictionary:
	var found := {}
	for name in _names():
		found[name] = FileAccess.get_md5(DIRECTORY + name)
	return found


func _difference(before: Dictionary, after: Dictionary) -> String:
	var lines: Array[String] = []
	for name: String in after:
		if not before.has(name):
			lines.append("new %s" % name)
		elif before[name] != after[name]:
			lines.append("changed %s" % name)
	for name: String in before:
		if not after.has(name):
			lines.append("gone %s" % name)
	return ", ".join(lines)


func _clean() -> void:
	for name in _names():
		DirAccess.remove_absolute(DIRECTORY + name)


## What a Storm Run must leave alone: the career, the encounters and the challenge times.
class _Watch:
	extends RefCounted

	var _before := ""

	func _init(game: Game) -> void:
		_before = text(game)

	func same(game: Game) -> bool:
		return text(game) == _before

	func text(game: Game) -> String:
		return "%d CR, owned %s, plane %s, best %d, met %s, times %s" % [game.career.cr,
				game.career.owned, game.career.selected, game.career.best_level,
				game.encounters.met, game.challenge_times.best]
