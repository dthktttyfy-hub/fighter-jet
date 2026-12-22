class_name CheckCombat
extends RefCounted
## Self-test checks for the fight: firing, kills, hits, game over and restart, the touch
## fire button, the look of a scout, and the crystal with its twin shots.
## self_test.gd is the runner; see check_sides.gd.

var _t: Node
var _player: Player
var _joystick: TouchJoystick
var _fire_button: FireButton
var _game: Game
var _hud: Hud


func _init(runner: Node) -> void:
	_t = runner
	_player = runner._player
	_joystick = runner._joystick
	_fire_button = runner._fire_button
	_game = runner._game
	_hud = runner._hud


func check_controls() -> void:
	var space := InputEventKey.new()
	space.physical_keycode = KEY_SPACE
	_t._expect(space.is_action("fire"), "fire is bound to Space")
	var pad_a := InputEventJoypadButton.new()
	pad_a.button_index = JOY_BUTTON_A
	_t._expect(pad_a.is_action("fire"), "fire is bound to gamepad A")
	var trigger := InputEventJoypadMotion.new()
	trigger.axis = JOY_AXIS_TRIGGER_RIGHT
	trigger.axis_value = 1.0
	_t._expect(trigger.is_action("fire"), "fire is bound to the right trigger")
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	_t._expect(not mouse.is_action("fire"),
			"the mouse does not fire, so a phone's emulated mouse cannot fire while steering")
	for code: Key in [KEY_R, KEY_ENTER]:
		var key := InputEventKey.new()
		key.physical_keycode = code
		_t._expect(key.is_action("restart"), "restart is bound to %s" % OS.get_keycode_string(code))
	var start := InputEventJoypadButton.new()
	start.button_index = JOY_BUTTON_START
	_t._expect(start.is_action("restart"), "restart is bound to gamepad Start")


func check_firing() -> void:
	await _t._reset_run()
	var nodes := _game.get_child_count()
	var home: Vector2 = _t._player_position()
	Input.action_press("fire")
	await _t._ticks(1)
	var shots := _game.guns.active_shots()
	_t._expect(shots.size() == 2, "one press fires a volley of 2 shots (got %d)" % shots.size())
	if shots.size() == 2:
		var xs := [shots[0].position.x - home.x, shots[1].position.x - home.x]
		xs.sort()
		_t._expect(absf(xs[0] + 0.35) < CheckFlight.TOLERANCE and absf(xs[1] - 0.35) < CheckFlight.TOLERANCE,
				"the guns sit at x -0.35 and +0.35 (got %s)" % [xs])
		_t._expect(shots[0].position.y > home.y, "shots leave ahead of the jet")
	_t._expect(_game.get_node("MuzzleFlash0").visible, "a volley shows a muzzle flash")
	var tracked: Node3D = shots[0] if shots else null
	var start_y := tracked.position.y if tracked else 0.0
	await _t._ticks(5)
	if tracked:
		var travelled := tracked.position.y - start_y
		_t._expect(absf(travelled - 24.0 * 5.0 / Engine.physics_ticks_per_second) < CheckFlight.TOLERANCE,
				"shots fly at 24 units a second (moved %.3f in 5 ticks)" % travelled)
	_t._expect(not _game.get_node("MuzzleFlash0").visible, "the muzzle flash is brief")

	# Hold for four seconds: 8 volleys a second, and the pool never grows.
	var most := 0
	for tick in 4 * Engine.physics_ticks_per_second - 6:
		await _t._ticks(1)
		most = maxi(most, _game.guns.active_shots().size())
	var volleys := _game.guns.shots_fired / 2
	_t._expect(volleys >= 31 and volleys <= 33, "holding fire gives 8 volleys a second (%d in 4 s)" % volleys)
	_t._expect(most <= _game.guns.shots.size(), "shots stay within the pool (most %d)" % most)
	_t._expect(_game.get_child_count() == nodes, "firing creates no new nodes")
	Input.action_release("fire")
	var fired := _game.guns.shots_fired
	await _t._ticks(60)
	_t._expect(_game.guns.shots_fired == fired, "releasing fire stops the guns")
	_t._expect(_game.guns.active_shots().is_empty(), "shots are recycled after leaving the top")


func check_kills() -> void:
	# A drone straight ahead dies to one volley; both shots reach it in the same
	# tick, and it still scores only once.
	await _t._reset_run()
	var ahead: Vector2 = _t._player_position() + Vector2(0.0, 6.0)
	_game.enemies.launch_scout(ahead)
	Input.action_press("fire")
	await _t._ticks(1)
	Input.action_release("fire")
	var burst_shown := false
	for tick in 30:
		await _t._ticks(1)
		if _game.kills > 0 and not burst_shown:
			burst_shown = _game.effects.active_count() > 0
	_t._expect(burst_shown, "a kill shows a burst")
	_t._expect(_game.effects.active_count() == 0, "the burst fades")
	_t._expect(_game.score == 10, "one kill scores 10 (got %d)" % _game.score)
	_t._expect(_game.kills == 1, "a double hit counts one kill (got %d)" % _game.kills)
	_t._expect(_game.enemies.alive().is_empty(), "the hit drone is gone")
	_t._expect(_hud.score_text() == "RUN CR 10", "the score shows the kill (%s)" % _hud.score_text())
	_t._expect(_game.lives == 3, "a kill costs no life")

	# Shots that pass beside a drone do nothing.
	await _t._reset_run()
	_game.enemies.launch_scout(_t._player_position() + Vector2(3.0, 6.0))
	Input.action_press("fire")
	await _t._ticks(1)
	Input.action_release("fire")
	await _t._ticks(30)
	_t._expect(_game.score == 0, "a miss scores nothing")
	_t._expect(_game.enemies.alive().size() == 1, "a missed drone flies on")

	# Steering while firing aims: the jet slides under a drone and kills it.
	await _t._reset_run()
	_game.enemies.launch_scout(_t._player_position() + Vector2(2.5, 9.0))
	Input.action_press("fire")
	Input.action_press("move_right")
	for tick in 60:
		await _t._ticks(1)
		if _t._player_position().x >= 2.5:
			Input.action_release("move_right")
	_t._release_all()
	Input.action_release("fire")
	_t._expect(_game.kills == 1, "steering while firing aims at a drone (kills %d)" % _game.kills)


func check_escape() -> void:
	await _t._reset_run()
	_game.enemies.launch_scout(Vector2(4.0, -9.5))
	await _t._ticks(30)
	_t._expect(_game.enemies.alive().is_empty(), "a drone that gets past leaves the screen")
	_t._expect(_game.lives == 3 and _game.score == 0, "an escaped drone costs and scores nothing")


func check_contact_and_protection() -> void:
	await _t._reset_run()
	_game.enemies.launch_scout(_t._player_position() + Vector2(0.0, 1.0))
	await _t._ticks(5)
	_t._expect(_game.lives == 2, "flying into a drone costs a life (lives %d)" % _game.lives)
	_t._expect(_game.score == 0, "a collision scores nothing")
	_t._expect(_game.enemies.alive().is_empty(), "the drone breaks up on contact")
	_t._expect(_game.is_protected(), "a hit gives brief protection")
	_t._expect(_hud.lives_text() == "LIVES 2", "the lives show the hit (%s)" % _hud.lives_text())
	_t._expect(_hud.hit_glow() > 0.0, "a hit tints the screen edges")

	# While protected the jet blinks and drones pass through it.
	var hidden_ticks := 0
	_game.enemies.launch_scout(_t._player_position() + Vector2(0.0, 1.0))
	for tick in 30:
		await _t._ticks(1)
		if not _player.visible:
			hidden_ticks += 1
	_t._expect(hidden_ticks > 5 and hidden_ticks < 25, "the jet blinks while protected (%d)" % hidden_ticks)
	_t._expect(_game.lives == 2, "a protected jet loses no life")
	await _t._ticks(roundi(Game.PROTECTION_TIME * Engine.physics_ticks_per_second))
	_t._expect(not _game.is_protected(), "protection ends")
	_t._expect(_player.visible, "the jet shows again after protection")
	_game.clear_field()
	_game.enemies.launch_scout(_t._player_position() + Vector2(0.0, 1.0))
	await _t._ticks(5)
	_t._expect(_game.lives == 1, "after protection a hit costs a life again")


func check_game_over_and_restart() -> void:
	await _t._reset_run()
	await _t._lose_all_lives()
	_t._expect(_game.state == Game.State.GAME_OVER, "the run ends after the last life")
	_t._expect(not _player.visible, "the jet is gone at game over")
	_t._expect(_hud.is_game_over_shown(), "the game-over panel shows")
	_t._expect("EARNED 0 CR" in _hud.game_over_text() and "BALANCE" in _hud.game_over_text(),
			"the panel shows the score and best (%s)" % _hud.game_over_text())

	# Nothing flies, fires or spawns after game over.
	var at: Vector2 = _t._player_position()
	var fired := _game.guns.shots_fired
	Input.action_press("move_right")
	Input.action_press("fire")
	_game.set_spawning(true)
	await _t._ticks(10)
	_t._expect(_t._player_position() == at, "the jet does not move at game over")
	_t._expect(_game.guns.shots_fired == fired, "the guns do not fire at game over")
	_t._expect(_game.state == Game.State.GAME_OVER, "fire held through the end does not restart")
	_t._release_all()
	Input.action_release("fire")
	await _t._ticks(60)
	_t._expect(_game.enemies.alive().is_empty(), "no drones spawn at game over")

	# A fresh fire press restarts once the short lockout is over.
	_t._expect(_game.restart_unlocked(), "fire unlocks after a moment")
	_game.enemies.launch_scout(Vector2(0.0, 5.0))
	await _t._tap_action("fire")
	_t._expect(_game.state == Game.State.PLAYING, "fire restarts the run")
	_t._expect_fresh_run("fire")

	# The restart key works at once; fire does not.
	await _t._lose_all_lives()
	await _t._tap_action("fire")
	_t._expect(_game.state == Game.State.GAME_OVER, "fire during the lockout does not restart")
	await _t._tap_action("restart")
	_t._expect(_game.state == Game.State.PLAYING, "the restart key restarts at once")
	_t._expect_fresh_run("the restart key")

	# A tap restarts after the lockout, even on the stick.
	await _t._lose_all_lives()
	var stick := _joystick.base_centre()
	_t._touch_event(5, stick, true)
	await _t._settle()
	await _t._ticks(1)
	_t._expect(_game.state == Game.State.GAME_OVER, "a tap during the lockout does not restart")
	_t._touch_event(5, stick, false)
	await _t._settle()
	await _t._ticks(roundi(Game.RESTART_LOCKOUT * Engine.physics_ticks_per_second))
	_t._touch_event(6, stick, true)
	await _t._settle()
	await _t._ticks(1)
	_t._expect(_game.state == Game.State.PLAYING, "a tap restarts the run")
	_t._expect_fresh_run("a tap")
	_t._touch_event(6, stick, false)
	await _t._settle()


func check_touch_combat() -> void:
	var stick := _joystick.base_centre()
	var button := _fire_button.button_centre()
	var view := _t.get_viewport().get_visible_rect().size
	_t._expect(stick.distance_to(button) > TouchJoystick.ZONE_RADIUS + FireButton.BUTTON_RADIUS,
			"the fire button is clear of the stick zone")
	_t._expect(button.x + FireButton.BUTTON_RADIUS <= view.x - CheckTouch.TOUCH_EDGE_CLEARANCE
			and button.y + FireButton.BUTTON_RADIUS <= view.y - CheckTouch.TOUCH_EDGE_CLEARANCE,
			"the fire button keeps clear of the edges")

	# One thumb steers while the other fires.
	await _t._reset_run()
	var home: Vector2 = _t._player_position()
	await _t._stick_press(0, stick + Vector2.RIGHT * CheckTouch.TOUCH_TEST_REACH)
	_t._touch_event(1, button, true)
	await _t._settle()
	await _t._ticks(10)
	_t._expect(_joystick.is_active() and _fire_button.is_held(), "steering and firing at once")
	_t._expect(_t._player_position().x > home.x + 1.0, "the jet steers while firing")
	_t._expect(_game.guns.shots_fired >= 4, "the guns fire while steering (%d)" % _game.guns.shots_fired)

	# Lifting the fire finger stops the guns; the stick keeps steering.
	_t._touch_event(1, button, false)
	await _t._settle()
	var fired := _game.guns.shots_fired
	await _t._ticks(20)
	_t._expect(not _fire_button.is_held() and _game.guns.shots_fired == fired, "lifting the finger stops firing")
	_t._expect(_joystick.is_active(), "lifting the fire finger leaves the stick held")
	_t._touch_event(0, stick, false)
	await _t._settle()

	# A touch the stick takes only steers.
	_t._touch_event(2, stick + Vector2.UP * CheckTouch.TOUCH_TEST_REACH, true)
	await _t._settle()
	_t._expect(_joystick.is_active() and not _fire_button.is_held(), "a touch on the stick does not fire")
	_t._touch_event(2, stick, false)
	await _t._settle()

	# Anywhere else fires, not only the drawn button.
	_t._touch_event(3, Vector2(view.x * 0.5, view.y * 0.4), true)
	await _t._settle()
	_t._expect(_fire_button.is_held(), "a touch away from the stick fires")
	# A cancelled touch stops firing.
	_t._touch_event(3, Vector2(view.x * 0.5, view.y * 0.4), false, true)
	await _t._settle()
	_t._expect(not _fire_button.is_held(), "a cancelled touch stops firing")

	# Losing focus stops touch and key fire.
	_t._touch_event(4, button, true)
	Input.action_press("fire")
	await _t._settle()
	_fire_button.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_t._expect(not _fire_button.is_held(), "losing focus stops touch fire")
	_t._expect(not Input.is_action_pressed("fire"), "losing focus releases the fire key")
	_t._touch_event(4, button, false)
	await _t._settle()


## Every drone is the alien Vesper Scout, and it fits the hit circle's footprint.
func check_drone_look() -> void:
	await _t._reset_run()
	var drone := _game.enemies.launch_scout(Vector2(0.0, 5.0))
	var box := AABB()
	var meshes := 0
	var self_lit := false
	var stack: Array[Node] = [drone]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		# The carrier mark is hidden here and measured by its own check.
		if node.name == &"Mark":
			continue
		stack.append_array(node.get_children())
		if node is MeshInstance3D and node.mesh != null:
			var to_drone: Transform3D = drone.global_transform.affine_inverse() * node.global_transform
			var part: AABB = to_drone * node.mesh.get_aabb()
			box = part if meshes == 0 else box.merge(part)
			meshes += 1
			for s in node.mesh.get_surface_count():
				var material := node.mesh.surface_get_material(s) as BaseMaterial3D
				# Unshaded, not "emission on": that does nothing on an unshaded material
				# and the exported game drops it (#32).
				self_lit = self_lit or (material != null and material.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED
						and material.resource_name == "Ion mint" and material.albedo_color.v > 0.9)
	_t._expect(meshes >= 1, "a drone is built from the Vesper Scout model (%d meshes)" % meshes)
	_t._expect(self_lit, "the scout's eye glows mint")
	# Seen from above: wider than it is long, thin, and inside the old placeholder's footprint.
	_t._expect(box.size.x <= 1.3 + CheckFlight.TOLERANCE and box.size.y <= 1.1 + CheckFlight.TOLERANCE,
			"the scout fits the 1.3 x 1.1 footprint (%.2f x %.2f)" % [box.size.x, box.size.y])
	_t._expect(box.size.x > 0.9 and box.size.y > 0.7, "the scout is not shrunken (%.2f x %.2f)" % [box.size.x, box.size.y])
	_t._expect(box.size.z < 0.5, "the scout is thin seen from above (%.2f)" % box.size.z)
	_t._expect(drone.get_child_count() == 3 and drone.has_node("Ship") and drone.has_node("Mark")
			and drone.has_node("WeaponMark"),
			"a drone has only its ship and its (hidden) carrier and weapon marks as children")
	await _t._reset_run()


func check_crystal() -> void:
	await _t._reset_run()
	var twin_events: Array[bool] = []
	var on_twin := func(active: bool) -> void: twin_events.append(active)
	_game.twin_changed.connect(on_twin)

	# Marking: a ring and a gem, only on carriers.
	var plain := _game.enemies.launch_scout(Vector2(3.0, 9.0))
	var marked := _game.enemies.launch_scout(Vector2(-3.0, 9.0), 0.0, true)
	_t._expect(marked.get_node("Mark").visible and not plain.get_node("Mark").visible,
			"only a carrier shows the mark")
	_t._expect(marked.drops_crystal and not plain.drops_crystal, "a scout knows whether it carries a crystal")
	_t._expect(marked.get_node("Mark").get_child_count() == 2, "the mark is a ring and a gem, not only a colour")
	await _t._reset_run()

	# A plain scout drops nothing.
	var scout := _game.enemies.launch_scout(Vector2(0.0, 4.0))
	await _shoot_down(scout)
	await _t._ticks(2)
	_t._expect(_game.kills == 1 and _game.crystals.active().is_empty(), "a plain scout drops no crystal")
	await _t._reset_run()

	# A carrier that escapes, or that is rammed, drops nothing.
	_player.position.x = -3.0
	var runner := _game.enemies.launch_scout(Vector2(3.5, -10.3), 0.0, true)
	await _t._ticks(30)
	_t._expect(not runner.visible and _game.crystals.active().is_empty() and _game.kills == 0,
			"a carrier that escapes drops no crystal")
	await _t._reset_run()
	var rammer := _game.enemies.launch_scout(Vector2(_player.position.x, _player.position.y + 0.5), 0.0, true)
	await _t._ticks(3)
	_t._expect(not rammer.visible and _game.lives == Game.START_LIVES - 1 and _game.crystals.active().is_empty(),
			"a carrier that hits the jet drops no crystal")
	await _t._reset_run()

	# Shot down: one crystal, score 10, no twin shots yet. Missed: it falls away.
	var carrier := _game.enemies.launch_scout(Vector2(-3.0, 4.0), 0.0, true)
	await _shoot_down(carrier)
	_t._expect(_game.crystals.active().size() == 1 and _game.score == Scout.POINTS,
			"a shot-down carrier drops one crystal and scores once")
	_t._expect(absf(_game.crystals.active()[0].position.x + 3.0) < 0.05, "the crystal appears where the carrier died")
	_player.position.x = 4.3
	var ticks := 0
	while not _game.crystals.active().is_empty() and ticks < 600:
		await _t._ticks(1)
		ticks += 1
	_t._expect(not _game.guns.twin_active() and twin_events.is_empty(), "a missed crystal gives nothing")
	_t._expect(await _volley_size() == 2, "normal fire is two shots after a missed crystal")
	await _t._reset_run()

	# Collected: twin shots for 8 s, four shots a volley, outer pair in its own colour.
	await _collect_crystal(0.0)
	_t._expect(_game.guns.twin_active() and _game.guns.twin_time_left() > Guns.TWIN_TIME - 3.5 \
			and _game.guns.twin_time_left() <= Guns.TWIN_TIME, "collecting starts twin shots (%.1f s)" % _game.guns.twin_time_left())
	_t._expect(twin_events == [true], "twin shots start once")
	await _t._settle()
	_t._expect(_hud.twin_text().begins_with("TWIN SHOT"), "the HUD shows the twin-shot timer (%s)" % _hud.twin_text())
	_t._expect(await _volley_size() == 4, "twin shots fire four shots a volley")
	var twin_shots := 0
	for shot in _game.guns.active_shots():
		twin_shots += 1 if shot.material_override != null else 0
	_t._expect(twin_shots == 2, "the outer pair is drawn in its own colour")

	# Both shots of a pair can hit the same scout in one tick: still scored once.
	await _t._ticks(20)
	var score := _game.score
	var kills := _game.kills
	var target := _game.enemies.launch_scout(Vector2(_player.position.x, -2.0))
	Input.action_press("fire")
	await _t._ticks(15)
	Input.action_release("fire")
	_t._expect(not target.visible and _game.kills == kills + 1 and _game.score == score + Scout.POINTS,
			"a scout hit by several shots scores once")

	# A second crystal refreshes to 8 s; it does not stack and does not restart the effect.
	var before := _game.guns.twin_time_left()
	await _collect_crystal(1.0)
	_t._expect(_game.guns.twin_time_left() > before and _game.guns.twin_time_left() > Guns.TWIN_TIME - 0.5
			and _game.guns.twin_time_left() <= Guns.TWIN_TIME, "a second crystal refreshes to 8 s (%.1f)" % _game.guns.twin_time_left())
	_t._expect(twin_events == [true], "a refresh is not a new start")
	_t._expect(await _volley_size() == 4, "a refresh does not add more guns")

	# It ends on time, with a short note. The note counts drawn-frame time, and a slow browser
	# (7 pictures a second on GitHub) can spend all 1.2 s of it in one frame before the check
	# looks. So the HUD's frames stop here and the test steps them itself, the same at any speed.
	var needed := int(ceil(_game.guns.twin_time_left() * 60.0))
	await _t._ticks(needed - 5)
	_t._expect(_game.guns.twin_active(), "twin shots last until the end of the 8 s")
	_hud.set_process(false)
	await _t._ticks(10)
	_t._expect(not _game.guns.twin_active() and twin_events == [true, false], "twin shots end by themselves")
	_hud._update_mission_display(1.0 / 60.0)
	_t._expect(_hud.twin_text() == "TWIN SHOT ENDED", "the HUD says when twin shots end (%s)" % _hud.twin_text())
	_hud._update_mission_display(Hud.TWIN_END_NOTE_TIME - 2.0 / 60.0)
	_t._expect(_hud.twin_text() == "TWIN SHOT ENDED", "the note stays for its 1.2 s (%s)" % _hud.twin_text())
	_hud._update_mission_display(2.0 / 60.0)
	_t._expect(_hud.twin_text() == "", "the note goes after 1.2 s (%s)" % _hud.twin_text())
	_hud.set_process(true)
	_t._expect(await _volley_size() == 2, "fire goes back to two shots")
	_game.twin_changed.disconnect(on_twin)

	# An exhausted shot pool is respected, with and without twin shots.
	await _t._reset_run()
	for i in 80:
		_game.guns.fire_shot(Vector2(0.0, 0.0), true)
	_t._expect(_game.guns.active_shots().size() == _game.guns.shots.size() and _game.guns.shots_fired == _game.guns.shots.size(),
			"the shot pool is full and stays full (%d)" % _game.guns.active_shots().size())
	_game.guns.set_twin_time(Guns.TWIN_TIME)
	Input.action_press("fire")
	await _t._ticks(2)
	Input.action_release("fire")
	_t._expect(_game.guns.active_shots().size() <= _game.guns.shots.size(), "firing with a full pool creates nothing")

	# A restart and a lost run clear the crystal and the effect.
	await _t._reset_run()
	var carrier2 := _game.enemies.launch_scout(Vector2(-3.0, 4.0), 0.0, true)
	await _shoot_down(carrier2)
	_game.guns.set_twin_time(5.0)
	_t._expect(not _game.crystals.active().is_empty() and _game.guns.twin_active(), "a crystal and twin shots are in play")
	_game.restart()
	await _t._settle()
	_t._expect(_game.crystals.active().is_empty() and not _game.guns.twin_active() and _hud.twin_text() == "",
			"restart clears crystals and twin shots")
	_game.guns.set_twin_time(5.0)
	await _t._lose_all_lives()
	_t._expect(not _game.guns.twin_active(), "losing the run ends twin shots")
	await _t._reset_run()


## Fires with the jet under `drone` until it is gone.
func _shoot_down(drone: Node3D) -> void:
	_player.position.x = clampf(drone.position.x, CheckFlight.LOW.x, CheckFlight.HIGH.x)
	Input.action_press("fire")
	var ticks := 0
	while drone.visible and ticks < 300:
		await _t._ticks(1)
		ticks += 1
	Input.action_release("fire")


## Shoots down a carrier above the jet at `x` and flies through its crystal.
func _collect_crystal(x: float) -> void:
	_player.position.x = x
	var carrier := _game.enemies.launch_scout(Vector2(x, 4.0), 0.0, true)
	await _shoot_down(carrier)
	var ticks := 0
	while not _game.crystals.active().is_empty() and ticks < 400:
		await _t._ticks(1)
		ticks += 1


## Shots in one volley: hold fire just long enough for exactly one.
func _volley_size() -> int:
	await _t._ticks(10)
	var before := _game.guns.shots_fired
	Input.action_press("fire")
	await _t._ticks(2)
	Input.action_release("fire")
	return _game.guns.shots_fired - before
