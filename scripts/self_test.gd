extends Node
## Debug only: flies the real game scene with simulated input and checks the result.
##
## Prints one "SELFTEST ... -> PASS" line and exits with 0, or lists every failure
## and exits with 1. In a browser it only prints, because a page has no exit code
## (tools/web_check.cjs reads the line). Any engine or script error during the run
## also counts as a failure. To add a check, write a _check_* function and call it
## from _run().

## A hang guard, not a check, in game seconds: most of a run goes at four times the real
## speed, so this is about 20 minutes. A run takes about 14 since the #66-#75 checks
## (12 before), and 3000 no longer covered it.
const TIMEOUT_SECONDS := 5000.0
## The scene must stay lean for phones: it was 337 nodes after the Vesper mission and 392
## at 1398e72. The bosses, Snipers, Weavers and weapons of #54-56 are pooled and hidden
## when unused; they brought it to about 503 (507 at v2.19). #69-#73 add about 40 more,
## all built once: 21 boss hull parts that move or go dark on their own (#71), 8 pickup
## badges and the hit marker (#69), two rescue pods (#70) and a few screen and text nodes.
const NODE_BUDGET := 560
## Seconds of twin shot the wave 3 crystal must leave for the first 3 s eye opening.
const MIN_TWIN_AT_FIRST_OPENING := 2.0
const TOLERANCE := 0.001
## Enough physics ticks to cross the whole playfield.
const CROSSING_TICKS := 150
## Where the player may go: x, y of the lower-left and upper-right corners.
const LOW := Vector2(-4.6, -8.7)
const HIGH := Vector2(4.6, 5.5)
## Half the view height: the bottom and top screen edges are at -10 and +10.
const VIEW_HALF_HEIGHT := 10.0
## Triangle budget for the player art.
const MAX_TRIANGLES := 3000
## How wide every plane is, in units (docs/art/PLANES.md).
const WINGSPANS := {"nighthawk": 1.6, "raptor": 1.6, "spirit": 2.0, "sr71": 1.32, "kestrel": 1.55}

## Touch layout and safe-area expectations, in viewport units. See the layout
## image in docs/art/touch-layout.png.
const TOUCH_EDGE_CLEARANCE := 24.0
const TOUCH_ZONE_MIN_RADIUS := 160.0
## Touch presses slide this far from where they land: beyond any sane travel
## radius, so the stick is at full deflection, and well inside its zone.
const TOUCH_TEST_REACH := 100.0
## Screen-space push directions; diagonals are normalised where used.
const TOUCH_SCREEN_DIRECTIONS := [
	Vector2(1.0, 0.0),
	Vector2(-1.0, 0.0),
	Vector2(0.0, -1.0),
	Vector2(0.0, 1.0),
	Vector2(1.0, -1.0),
	Vector2(-1.0, -1.0),
	Vector2(1.0, 1.0),
	Vector2(-1.0, 1.0),
]

const DIRECTIONS := {
	"move_left": Vector2.LEFT,
	"move_right": Vector2.RIGHT,
	# Screen directions in a world where +Y is up.
	"move_up": Vector2(0.0, 1.0),
	"move_down": Vector2(0.0, -1.0),
}


## Counts engine and script errors, which would otherwise only reach the console.
class ErrorCounter:
	extends Logger

	var messages: PackedStringArray = []
	var _mutex := Mutex.new()

	func _log_error(
			_function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		_mutex.lock()
		messages.append("%s (%s:%d)" % [rationale if rationale else code, file, line])
		_mutex.unlock()


var _checks := 0
var _failures: PackedStringArray = []
var _finished := false
var _errors := ErrorCounter.new()

@onready var _main: Node3D = get_parent()
@onready var _camera: Camera3D = _main.get_node("Camera3D")
@onready var _player: Player = _main.get_node("Playfield/Player")
@onready var _bank_pivot: Node3D = _player.get_node("BankPivot")
@onready var _joystick: TouchJoystick = get_tree().get_first_node_in_group("touch_joystick")
@onready var _fire_button: FireButton = get_tree().get_first_node_in_group("fire_button")
@onready var _game: Game = _main.get_node("Game")
@onready var _hud: Hud = _main.get_node("Hud")


func _ready() -> void:
	OS.add_logger(_errors)
	get_tree().create_timer(TIMEOUT_SECONDS).timeout.connect(_on_timeout)
	_run()


func _run() -> void:
	# Let the main scene finish its own _ready() first.
	await get_tree().physics_frame
	# And the warm-up squares (#32) go, so that no count of nodes starts with them in it.
	for frame in Warmup.FRAMES + 2:
		await get_tree().process_frame
	# The flight checks need an empty sky; the combat checks place their own drones.
	_check_hint_at_start()
	_game.set_spawning(false)
	_game.restart()
	await _check_view()
	_check_player_setup()
	_check_exhaust_glow()
	_check_controls()
	await _check_movement()
	await _check_diagonal()
	await _check_bounds()
	await _check_banking()
	_check_touch_layout()
	await _check_touch_movement()
	await _check_touch_precision()
	await _check_touch_release_and_cancel()
	await _check_touch_second_finger()
	await _check_touch_zone_reach()
	_check_combat_controls()
	await _check_firing()
	await _check_kills()
	await _check_escape()
	await _check_contact_and_protection()
	await _check_game_over_and_restart()
	await _check_touch_combat()
	await _check_drone_look()
	# The mission checks run the real waves and the boss, so they go four times
	# faster than real time. The engine hands the game a step of 4 x its length at
	# 4 x the rate, so the game still sees the usual 1/60 s steps, 60 to a game second.
	Engine.physics_ticks_per_second = 240
	Engine.time_scale = 4.0
	# A browser without a graphics card draws about 10 pictures a second. With the usual
	# 8 steps per picture it could not reach the 240 steps a second asked for here.
	var usual_steps := Engine.max_physics_steps_per_frame
	Engine.max_physics_steps_per_frame = 32
	for level in range(1, Levels.count() + 1):
		_check_mission_data(level)
	_check_boss_data()
	var sides := CheckSides.new(self)
	sides.check_data()
	await _check_row_gap_passable()
	await sides.check_edges()
	await sides.check_drawn_widths()
	await sides.check_levels_unarmed()
	var diver := CheckDiver.new(self)
	diver.check_data()
	diver.check_plan()
	await diver.check_phases()
	await diver.check_lock_and_dive()
	await diver.check_sides()
	await diver.check_shots()
	await diver.check_lock_after_game_over()
	await diver.check_pool()
	await diver.check_cleanup()
	var chain := CheckChain.new(self)
	chain.check_data()
	await chain.check_points()
	await chain.check_mixed()
	await chain.check_not_counted()
	await chain.check_same_tick()
	await chain.check_boss_bonus()
	await chain.check_game_over_and_restart()
	await chain.check_readout()
	var sound := CheckSound.new(self)
	sound.check_files()
	await sound.check_first_input()
	await sound.check_events()
	await sound.check_voices()
	await sound.check_hidden_and_mute()
	await sound.check_mute_button()
	await sound.check_layout()
	var build := CheckBuildInfo.new(self)
	build.check_parsing()
	await build.check_shown()
	await build.check_layout()
	await _check_mission_flow()
	await _check_restart_during_breather()
	await _check_crystal_reaches_boss()
	await _check_skip_clears_boss()
	await _check_crystal()
	await _check_boss_cycle()
	await _check_boss_hits_and_pulses()
	await _check_boss_outcomes()
	await _check_repeated_runs()
	var roll := CheckRoll.new(self)
	roll.check_controls()
	await roll.check_turn()
	await roll.check_safety()
	await roll.check_refused()
	await roll.check_button()
	var hangar := CheckHangar.new(self)
	hangar.check_data()
	hangar.check_layout()
	await hangar.check_gear_and_planes()
	await hangar.check_buying()
	hangar.check_save()
	await hangar.check_combat()
	await hangar.check_controls()
	var compare := CheckCompare.new(self)
	await compare.check_numbers()
	await compare.check_preview()
	var kestrel := CheckKestrel.new(self)
	kestrel.check_bursts()
	await kestrel.check_pool()
	await kestrel.check_page()
	var receipt := CheckReceipt.new(self)
	await receipt.check_stop()
	await receipt.check_rows()
	await receipt.check_screen()
	var options := CheckOptions.new(self)
	await options.check_curve()
	options.check_saved()
	await options.check_screen()
	var rollback := CheckRollback.new(self)
	rollback.check_files()
	rollback.check_old_build_between()
	rollback.check_earlier_shape()
	rollback.check_damaged()
	rollback.check_interrupted()
	await rollback.check_purchase()
	rollback.check_settings()
	var pickups := CheckPickups.new(self)
	await pickups.check_badges()
	await pickups.check_marks()
	var rescue := CheckRescue.new(self)
	rescue.check_data()
	await rescue.check_routes()
	await rescue.check_rules()
	var show := CheckBossShow.new(self)
	await show.check_entrance()
	await show.check_timing()
	await show.check_wreck()
	await show.check_interrupted()
	await show.check_choice()
	var story := CheckStory.new(self)
	story.check_words()
	await story.check_beats()
	await story.check_room()
	await story.check_defeat()
	await story.check_timing()
	await story.check_choice()
	var modules := CheckModules.new(self)
	modules.check_layout()
	await modules.check_offer()
	await modules.check_buying()
	await modules.check_width()
	await modules.check_others()
	await modules.check_switch()
	await modules.check_keys()
	var challenge := CheckChallenge.new(self)
	challenge.check_record()
	await challenge.check_locked()
	await challenge.check_victories()
	await challenge.check_defeat()
	var levels := CheckLevels.new(self)
	levels.check_data()
	await levels.check_fans()
	await levels.check_bonus()
	var variety := CheckVariety.new(self)
	variety.check_data()
	await variety.check_sniper()
	await variety.check_weaver()
	await variety.check_boss_windows()
	await variety.check_boss_threat()
	await variety.check_boss_exits()
	await variety.check_lance()
	await variety.check_emp()
	var next := CheckNext.new(self)
	await next.check_layouts()
	await next.check_pause()
	await next.check_card()
	await next.check_landscape()
	next.check_encounters()
	await next.check_practice()
	await levels.check_whole_run(false)
	await levels.check_whole_run(true)
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	Engine.max_physics_steps_per_frame = usual_steps
	_check_clouds()
	CheckWarmup.new(self).check()
	_finish()


func _check_view() -> void:
	var window := get_window()
	var original_size := window.size
	for size: Vector2i in [original_size, Vector2i(900, 400), Vector2i(300, 800)]:
		window.size = size
		await get_tree().process_frame
		await get_tree().process_frame
		var pixels := get_viewport().get_visible_rect().size
		var low := _camera.project_position(Vector2(0.0, pixels.y), _camera.position.z)
		var high := _camera.project_position(Vector2(pixels.x, 0.0), _camera.position.z)
		_expect_near(low, Vector3(-5.625, -10.0, 0.0), "view corner at window %s" % size)
		_expect_near(high, Vector3(5.625, 10.0, 0.0), "view corner at window %s" % size)
	window.size = original_size
	await get_tree().process_frame


func _check_player_setup() -> void:
	var shape: SphereShape3D = _player.get_node("CollisionShape3D").shape
	_expect(is_equal_approx(shape.radius, 0.22), "hitbox radius is 0.22")
	_expect(_player.collision_layer == 1, "player is on collision layer 1")
	_expect(_player.collision_mask == 0,
			"player detects nothing itself; the Game checks its hits")

	var mount: Node3D = _player.get_node("BankPivot/ModelMount")
	_expect_near(mount.global_basis * Vector3.BACK, Vector3.UP, "model nose points up screen")
	_expect_near(mount.global_basis * Vector3.UP, Vector3.BACK, "model top faces the camera")

	_check_model(Planes.NIGHTHAWK)


## The model of a plane: one light mesh about as wide as the Nighthawk, nose up and
## canopy to the camera. Every plane goes through this (check_hangar.gd).
func _check_model(id: String) -> void:
	_player.show_plane(id)
	var airframe: Node3D = _player.get_node("BankPivot/ModelMount/NighthawkVisual/Airframe")
	var parts := airframe.find_children("*", "MeshInstance3D", true, false)
	_expect(parts.size() == 1, "the airframe is one mesh (got %d)" % parts.size())
	if parts.is_empty():
		return
	var part: MeshInstance3D = parts[0]
	var to_player := _player.global_transform.affine_inverse() * part.global_transform
	var bounds := to_player * part.get_aabb()
	var wingspan: float = WINGSPANS[id]
	_expect(absf(bounds.size.x - wingspan) < 0.01, "the %s is %.1f wide (got %.3f)" % [id, wingspan, bounds.size.x])
	_expect(absf(bounds.get_center().x) < 0.01, "model is centred on the jet")
	# A model that brings its own rotation would be turned twice and show its tail.
	_expect(bounds.size.z < bounds.size.y, "model lies flat, seen from above")
	# With the jet at the bottom edge of the playfield, the tail must still show.
	_expect(LOW.y + bounds.position.y >= -VIEW_HALF_HEIGHT,
			"tail stays on screen at the bottom edge (reaches %.2f)" % (LOW.y + bounds.position.y))
	_expect(HIGH.y + bounds.end.y <= VIEW_HALF_HEIGHT, "nose stays on screen at the top edge")

	var mesh := part.mesh
	_expect(mesh.get_surface_count() == 3,
			"airframe has paint, glazing and exhaust surfaces (got %d)" % mesh.get_surface_count())
	var triangles := 0
	var nose := Vector3(0.0, -INF, 0.0)
	for surface in mesh.get_surface_count():
		var material := part.get_active_material(surface) as StandardMaterial3D
		_expect(material != null and material.vertex_color_use_as_albedo
				and material.albedo_texture == null,
				"surface %d uses vertex colour, no textures" % surface)
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		triangles += int((vertices.size() if indices.is_empty() else indices.size()) / 3.0)
		for vertex in vertices:
			var point := to_player * vertex
			if point.y > nose.y:
				nose = point
	_expect(triangles <= MAX_TRIANGLES, "airframe is within %d triangles (got %d)" % [
			MAX_TRIANGLES, triangles])
	# The probes on the nose are the foremost points, on the centre line.
	_expect(absf(nose.x) < 0.05, "the foremost point is the centred nose (got %s)" % nose)

	# The bounds look the same for a jet flying upside down, so check where the canopy is:
	# above the middle of the hull around it (the Raptor's tall fins are further back).
	var canopy := _centre(_surface_points(part, "nighthawk_glazing.tres"))
	var middle := bounds.get_center()
	var hull := AABB(canopy, Vector3.ZERO)
	for surface in mesh.get_surface_count():
		for vertex: Vector3 in mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
			var point := to_player * vertex
			if absf(point.y - canopy.y) < 0.25:
				hull = hull.expand(point)
	var above := canopy.z - hull.get_center().z
	_expect(above > 0.02, "the canopy is on the side facing the camera (%.3f above the middle)" % above)
	_expect(canopy.y > middle.y + 0.2 and absf(canopy.x) < 0.02,
			"the canopy is forward, on the centre line (got %s)" % canopy)


func _check_exhaust_glow() -> void:
	var glow: ExhaustGlow = _player.get_node("BankPivot/ModelMount/NighthawkVisual/ExhaustGlow")
	var airframe := _airframe()
	var exhaust: PackedVector3Array = _surface_points(airframe, "nighthawk_exhaust.tres") if airframe else PackedVector3Array()
	for halo_name: String in ["HaloLeft", "HaloRight"]:
		var halo: MeshInstance3D = glow.get_node(halo_name)
		var at := _player.to_local(halo.global_position)
		_expect(at.y < -0.1, "%s sits behind the middle of the jet (y %.2f)" % [halo_name, at.y])
		# Each halo covers its own slot: the exhaust points on its side of the jet.
		var side := 1.0 if halo_name == "HaloRight" else -1.0
		var slot: PackedVector3Array = []
		for point in exhaust:
			if point.x * side > 0.0:
				slot.append(point)
		var slot_middle := _centre(slot)
		var gap := Vector2(at.x - slot_middle.x, at.y - slot_middle.y).length()
		_expect(not slot.is_empty() and gap < 0.06,
				"%s sits on its own exhaust slot (%.3f away)" % [halo_name, gap])
		# The halo's long side runs along the slot, from its inner to its outer end.
		var along := _long_axis(slot)
		var halo_long := _player.global_basis.inverse() * halo.global_basis.x
		_expect(absf(Vector2(halo_long.x, halo_long.y).normalized().dot(along)) > 0.95,
				"%s lies along its slot" % halo_name)
		_expect(halo.global_basis.y.normalized().dot(Vector3.BACK) > 0.99,
				"%s faces the camera" % halo_name)
		_expect(halo.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
				"%s casts no shadow" % halo_name)
	var material := (glow.get_node("HaloLeft") as MeshInstance3D).material_override \
			as StandardMaterial3D
	_expect(material.blend_mode == BaseMaterial3D.BLEND_MODE_ADD, "the glow adds light")
	_expect(material.albedo_color.r > material.albedo_color.g
			and material.albedo_color.g > material.albedo_color.b, "the glow is amber")
	_expect(_main.find_children("*", "OmniLight3D", true, false).is_empty()
			and _main.find_children("*", "SpotLight3D", true, false).is_empty(),
			"the scene keeps to one directional light")

	var lowest := 1.0
	var highest := 0.0
	for step in 200:
		glow.advance(0.05)
		lowest = minf(lowest, glow.level())
		highest = maxf(highest, glow.level())
	_expect(highest - lowest > 0.02, "the glow flickers (%.2f to %.2f)" % [lowest, highest])
	_expect(lowest > 0.2 and highest < 0.8, "the glow stays subtle (%.2f to %.2f)" % [
			lowest, highest])


func _check_controls() -> void:
	_expect_binding("move_left", KEY_A, KEY_LEFT, JOY_BUTTON_DPAD_LEFT, JOY_AXIS_LEFT_X, -1.0)
	_expect_binding("move_right", KEY_D, KEY_RIGHT, JOY_BUTTON_DPAD_RIGHT, JOY_AXIS_LEFT_X, 1.0)
	_expect_binding("move_up", KEY_W, KEY_UP, JOY_BUTTON_DPAD_UP, JOY_AXIS_LEFT_Y, -1.0)
	_expect_binding("move_down", KEY_S, KEY_DOWN, JOY_BUTTON_DPAD_DOWN, JOY_AXIS_LEFT_Y, 1.0)


func _check_movement() -> void:
	for action: String in DIRECTIONS:
		var direction: Vector2 = DIRECTIONS[action]
		await _reset_player()
		Input.action_press(action)
		await _ticks(10)
		var start := _player_position()
		await _ticks(10)
		var travelled := _player_position() - start
		Input.action_release(action)
		var expected := direction * 9.0 * 10.0 / Engine.physics_ticks_per_second
		_expect(travelled.distance_to(expected) < TOLERANCE,
				"%s travels %s in 10 ticks (got %s)" % [action, expected, travelled])
		await _ticks(10)
		var stopped := _player_position()
		await _ticks(5)
		_expect(_player_position() == stopped, "%s stops after release" % action)


func _check_diagonal() -> void:
	await _reset_player()
	Input.action_press("move_right")
	Input.action_press("move_up")
	await _ticks(10)
	_expect(absf(_player.velocity.length() - 9.0) < TOLERANCE,
			"diagonal speed is 9 (got %.3f)" % _player.velocity.length())
	_release_all()


func _check_bounds() -> void:
	var low := LOW
	var high := HIGH
	for horizontal: String in ["move_left", "move_right"]:
		for vertical: String in ["move_down", "move_up"]:
			await _reset_player()
			Input.action_press(horizontal)
			Input.action_press(vertical)
			var stayed_inside := true
			for tick in CROSSING_TICKS:
				await _ticks(1)
				var at := _player_position()
				if at != at.clamp(low, high):
					stayed_inside = false
			var corner := Vector2(
					low.x if horizontal == "move_left" else high.x,
					low.y if vertical == "move_down" else high.y)
			var label := "%s + %s" % [horizontal, vertical]
			_expect(stayed_inside, "%s stays inside the playfield" % label)
			_expect(_player_position().distance_to(corner) < TOLERANCE,
					"%s reaches corner %s (got %s)" % [label, corner, _player_position()])
			_release_all()

	# At the right edge the jet must turn back on the very next tick.
	await _reset_player()
	Input.action_press("move_right")
	await _ticks(CROSSING_TICKS)
	_release_all()
	Input.action_press("move_left")
	await _ticks(2)
	_expect(_player_position().x < high.x, "jet leaves the edge at once")
	_release_all()


func _check_banking() -> void:
	for action: String in ["move_left", "move_right"]:
		await _reset_player()
		Input.action_press(action)
		await _ticks(20)
		# Away from the camera is -Z, so a dropped wingtip has a negative z.
		var right_wing := _bank_pivot.global_basis * Vector3.RIGHT
		var dropped := -right_wing.z if action == "move_right" else right_wing.z
		_expect(dropped > 0.55, "%s drops the wing on that side (got %.3f)" % [action, dropped])
		_expect(dropped < sin(Player.MAX_BANK) + 0.001, "%s does not over-bank (got %.3f)" % [action, dropped])
		_release_all()
		await _ticks(60)
		_expect(absf(_bank_pivot.rotation.y) < 0.01, "jet levels out after %s" % action)


func _check_clouds() -> void:
	_check_cloud_layer("CloudFar", -20.0, 1.0)
	_check_cloud_layer("CloudNear", -10.0, 2.5)


func _check_cloud_layer(node_name: String, depth: float, speed: float) -> void:
	var layer: CloudLayer = _main.get_node(node_name)
	_expect(is_equal_approx(layer.position.z, depth), "%s is at z %s" % [node_name, depth])

	var sheet := layer.mesh as QuadMesh
	var material := layer.material_override as StandardMaterial3D
	var repeat := sheet.size.y / material.uv1_scale.y

	var step := 0.1
	var covered := true
	var wraps := 0
	for i in int(2.0 * repeat / speed / step):
		var before := layer.position.y
		layer.advance(step)
		var moved := layer.position.y - before
		if moved > 0.0:
			# Jumping by one whole texture repeat is what keeps the seam invisible.
			wraps += 1
			moved -= repeat
		if absf(moved + speed * step) > TOLERANCE:
			_expect(false, "%s drifts down at %s units/s (moved %.4f)" % [node_name, speed, moved])
			return
		if layer.position.y + sheet.size.y / 2.0 < 10.0 - TOLERANCE \
				or layer.position.y - sheet.size.y / 2.0 > -10.0 + TOLERANCE:
			covered = false
	_expect(wraps >= 1, "%s repeats" % node_name)
	_expect(covered and sheet.size.x > 11.25, "%s always fills the view" % node_name)

	var start := layer.position.y
	layer._process(0.01)
	_expect(layer.position.y != start, "%s scrolls on its own" % node_name)


func _check_touch_layout() -> void:
	var view := get_viewport().get_visible_rect().size
	_expect(view == Vector2(720.0, 1280.0),
			"the touch layout is checked at the design view 720x1280 (got %s)" % view)
	var centre := _joystick.base_centre()
	var left_clearance := centre.x - TouchJoystick.BASE_RADIUS
	_expect(left_clearance >= TOUCH_EDGE_CLEARANCE,
			"the stick base clears the left edge by %.0f units (needs %.0f)" % [
					left_clearance, TOUCH_EDGE_CLEARANCE])
	var bottom_clearance := view.y - centre.y - TouchJoystick.BASE_RADIUS
	_expect(bottom_clearance >= TOUCH_EDGE_CLEARANCE,
			"the stick base clears the bottom edge by %.0f units (needs %.0f)" % [
					bottom_clearance, TOUCH_EDGE_CLEARANCE])
	_expect(TouchJoystick.BASE_RADIUS >= 70.0 and TouchJoystick.BASE_RADIUS <= 120.0,
			"the stick base is thumb-sized (radius %.0f)" % TouchJoystick.BASE_RADIUS)
	_expect(TouchJoystick.KNOB_RADIUS + TouchJoystick.TRAVEL_RADIUS
			<= TouchJoystick.BASE_RADIUS + 2.0, "the knob stays on its base")
	_expect(TouchJoystick.ZONE_RADIUS >= TOUCH_ZONE_MIN_RADIUS,
			"the grabbing zone is generous (radius %.0f)" % TouchJoystick.ZONE_RADIUS)
	_expect(centre.x + TouchJoystick.ZONE_RADIUS <= view.x * 0.6,
			"the zone leaves the right half for future buttons")
	_expect(centre.distance_to(Vector2(0.0, view.y)) <= TouchJoystick.ZONE_RADIUS,
			"the lower-left corner is inside the grabbing zone")
	_expect(DisplayServer.is_touchscreen_available() or not _joystick.visible,
			"the stick is hidden on a device without touch")

	# Safe-area maths with made-up sizes: an inset hidden inside the letterbox
	# bars costs nothing, an inset reaching past them pushes the stick inwards.
	var no_bars := TouchJoystick.extra_margin(
			Vector2(720.0, 1280.0), view, Vector2(30.0, 40.0))
	_expect(no_bars.distance_to(Vector2(30.0, 40.0)) < TOLERANCE,
			"an inset passes through when nothing is letterboxed (got %s)" % no_bars)
	var inside_bars := TouchJoystick.extra_margin(
			Vector2(390.0, 844.0), view, Vector2(0.0, 75.0))
	_expect(inside_bars == Vector2.ZERO,
			"an inset inside the bars costs nothing (got %s)" % inside_bars)
	var beyond_bars := TouchJoystick.extra_margin(
			Vector2(390.0, 844.0), view, Vector2(0.0, 100.0))
	_expect(absf(beyond_bars.x) < TOLERANCE and absf(beyond_bars.y - 45.54) < 0.01,
			"an inset past the bars adds 45.5 view units (got %s)" % beyond_bars)
	_expect(TouchJoystick.extra_margin(Vector2.ZERO, view, Vector2(48.0, 48.0)) == Vector2.ZERO,
			"a zero window (headless) means no extra margin")


func _check_touch_movement() -> void:
	var centre := _joystick.base_centre()
	# The first real touch reveals the stick.
	var right := centre + Vector2.RIGHT * TOUCH_TEST_REACH
	_touch_event(0, right, true)
	await _settle()
	_expect(_joystick.visible, "the first touch reveals the stick")
	_touch_event(0, right, false)
	await _settle()

	for screen_dir: Vector2 in TOUCH_SCREEN_DIRECTIONS:
		var aim := screen_dir.normalized()
		var at := centre + aim * TOUCH_TEST_REACH
		await _reset_player()
		await _stick_press(0, at)
		await _settle()
		await _ticks(10)
		var start := _player_position()
		await _ticks(10)
		var travelled := _player_position() - start
		if aim.x != 0.0 and aim.y != 0.0:
			_expect(absf(_player.velocity.length() - 9.0) < TOLERANCE,
					"a diagonal touch keeps the speed at 9 (got %.3f)"
					% _player.velocity.length())
		_touch_event(0, at, false)
		# The screen's +y points down; the game's +y points up the screen.
		var world := Vector2(aim.x, -aim.y)
		var expected := world * 9.0 * 10.0 / Engine.physics_ticks_per_second
		_expect(travelled.distance_to(expected) < TOLERANCE,
				"a touch push %s travels %s in 10 ticks (got %s)" % [
						screen_dir, expected, travelled])
		await _ticks(10)
		var stopped := _player_position()
		await _ticks(5)
		_expect(_player_position() == stopped, "a touch push %s stops after release" % screen_dir)

	# A gentle push moves slower, like a gamepad stick past its deadzone.
	var gentle := centre + Vector2.RIGHT * TouchJoystick.TRAVEL_RADIUS * 0.6
	await _reset_player()
	await _stick_press(0, gentle)
	await _settle()
	await _ticks(10)
	var before := _player_position()
	await _ticks(10)
	var moved := _player_position() - before
	_touch_event(0, gentle, false)
	var slowed := 9.0 * TouchJoystick.strength_for(0.6)
	_expect(absf(moved.x - slowed * 10.0 / Engine.physics_ticks_per_second) < TOLERANCE,
			"a 60%% push moves at %.1f units/s (moved %.4f)" % [slowed, moved.x])
	_expect(absf(moved.y) < TOLERANCE, "a 60%% push stays on its axis")
	await _ticks(10)

	# A thumb resting near the centre is ignored.
	var resting := centre + Vector2.RIGHT * TouchJoystick.TRAVEL_RADIUS * 0.1
	await _reset_player()
	await _stick_press(0, resting)
	await _settle()
	await _ticks(5)
	_expect(_joystick.move_vector == Vector2.ZERO, "a touch inside the deadzone steers nothing")
	_expect(_player_position() == Vector2.ZERO, "the jet stays put inside the deadzone")
	_touch_event(0, resting, false)
	await _settle()


## #57: a thumb that lands off the middle does not jolt the jet, small slides give
## small speeds, and sliding back after a push past the edge slows at once.
func _check_touch_precision() -> void:
	var home := _joystick.base_centre()
	var travel := TouchJoystick.TRAVEL_RADIUS

	# The speed curve: nothing in the deadzone, gentle at first, full at the edge.
	_expect(TouchJoystick.strength_for(TouchJoystick.DEADZONE) == 0.0, "the deadzone gives no speed")
	_expect(TouchJoystick.strength_for(1.0) == 1.0 and TouchJoystick.strength_for(1.5) == 1.0,
			"the edge of the travel and beyond give full speed")
	var half := TouchJoystick.strength_for(0.5)
	_expect(half > 0.25 and half < 0.5, "halfway gives less than half speed (%.3f)" % half)
	var rising := true
	for step in range(1, 21):
		rising = rising and TouchJoystick.strength_for(step / 20.0) >= TouchJoystick.strength_for((step - 1) / 20.0)
	_expect(rising, "the speed never drops as the thumb slides out")

	# Landing anywhere in the zone, even far off the middle, moves nothing; the base
	# goes where the thumb is.
	for landing: Vector2 in [Vector2(100.0, 0.0), Vector2(-60.0, -120.0), Vector2(140.0, -140.0)]:
		await _reset_player()
		_touch_event(0, home + landing, true)
		await _settle()
		await _ticks(10)
		_expect(_joystick.is_active() and _joystick.move_vector == Vector2.ZERO,
				"a thumb landing %s from home holds the stick and steers nothing" % landing)
		_expect(_player_position() == Vector2.ZERO, "the jet stays put after a landing %s from home" % landing)
		_expect(_joystick.middle().distance_to(home + landing) < 0.01, "the stick's middle goes where the thumb landed")
		# A small slide from there steers a little, along the slide only.
		_drag_event(0, home + landing + Vector2(travel * 0.3, 0.0))
		await _settle()
		var small := _joystick.move_vector
		_expect(absf(small.x - TouchJoystick.strength_for(0.3)) < TOLERANCE and absf(small.y) < TOLERANCE,
				"a slide of 30%% of the travel from a landing %s gives %.3f to the right (got %s)" % [
						landing, TouchJoystick.strength_for(0.3), small])
		_touch_event(0, home + landing + Vector2(travel * 0.3, 0.0), false)
		await _settle()
		_expect(_joystick.middle().distance_to(home) < 0.01, "after a release the stick waits at home again")

	# Past the edge the middle follows the thumb, so the way back slows the jet at once.
	await _reset_player()
	_touch_event(0, home, true)
	await _settle()
	_drag_event(0, home + Vector2(travel * 2.0, 0.0))
	await _settle()
	_expect(is_equal_approx(_joystick.move_vector.x, 1.0), "a slide past the edge flies at full speed")
	var turn := home + Vector2(travel * 2.0, 0.0)
	_drag_event(0, turn + Vector2(-travel * 0.25, 0.0))
	await _settle()
	var slower := _joystick.move_vector.x
	_expect(absf(slower - TouchJoystick.strength_for(0.75)) < TOLERANCE,
			"a quarter of the travel back slows the jet at once (%.3f)" % slower)
	_drag_event(0, turn + Vector2(-travel, 0.0))
	await _settle()
	_expect(_joystick.move_vector == Vector2.ZERO, "one travel back stops the jet")
	_drag_event(0, turn + Vector2(-travel * 2.5, 0.0))
	await _settle()
	_expect(is_equal_approx(_joystick.move_vector.x, -1.0), "two travels back and more fly full speed the other way")
	_touch_event(0, turn + Vector2(-travel * 2.5, 0.0), false)
	await _settle()
	_expect(_joystick.move_vector == Vector2.ZERO, "lifting the thumb stops the steering at once")
	await _ticks(10)


func _check_touch_release_and_cancel() -> void:
	var centre := _joystick.base_centre()
	var up := centre + Vector2.UP * TOUCH_TEST_REACH

	# The system may cancel a touch (a call, a gesture): it must let go at once.
	await _reset_player()
	await _stick_press(0, up)
	await _settle()
	await _ticks(6)
	_expect(_joystick.move_vector.y > 0.9, "a touch up steers up")
	_touch_event(0, up, false, true)
	await _settle()
	_expect(_joystick.move_vector == Vector2.ZERO, "a cancelled touch releases the stick")
	await _ticks(10)
	var stopped := _player_position()
	await _ticks(5)
	_expect(_player_position() == stopped, "the jet stops after a cancelled touch")

	# Losing the window focus stops the jet even with the finger still down.
	await _reset_player()
	await _stick_press(0, up)
	await _settle()
	await _ticks(6)
	_joystick.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await _settle()
	_expect(_joystick.move_vector == Vector2.ZERO, "focus loss releases the stick")
	_drag_event(0, up)
	await _settle()
	_expect(_joystick.move_vector == Vector2.ZERO, "a drag from a focus-lost finger is ignored")
	await _ticks(10)
	stopped = _player_position()
	await _ticks(5)
	_expect(_player_position() == stopped, "the jet stays stopped after focus loss")
	_touch_event(0, up, false)
	await _settle()


func _check_touch_second_finger() -> void:
	var centre := _joystick.base_centre()
	var right := centre + Vector2.RIGHT * TOUCH_TEST_REACH
	var up := centre + Vector2.UP * TOUCH_TEST_REACH
	await _reset_player()
	await _stick_press(0, right)
	await _settle()
	await _ticks(4)
	var held := _joystick.move_vector
	_expect(held.x > 0.9 and absf(held.y) < TOLERANCE, "one finger steers while held")

	# A second finger on the stick must not take over or change the vector.
	_touch_event(1, up, true)
	await _settle()
	_expect(_joystick.move_vector.is_equal_approx(held),
			"a second finger pressing does not change the vector")
	_drag_event(1, centre + Vector2.LEFT * TOUCH_TEST_REACH)
	await _settle()
	_expect(_joystick.move_vector.is_equal_approx(held),
			"a second finger dragging does not steer")

	# The second finger started while the stick was held, so lifting the first
	# releases the stick; the second stays inert until it is lifted and touched again.
	_touch_event(0, right, false)
	await _settle()
	_expect(_joystick.move_vector == Vector2.ZERO,
			"lifting the first finger releases the stick even with a second finger down")
	_drag_event(1, up)
	await _settle()
	_expect(_joystick.move_vector == Vector2.ZERO,
			"the held-over second finger cannot steer the free stick")
	_touch_event(1, up, false)
	await _settle()

	# A fresh touch works normally after all of that.
	await _stick_press(2, up)
	await _settle()
	_expect(_joystick.move_vector.y > 0.9, "a fresh touch steers again")
	_touch_event(2, up, false)
	await _settle()


func _check_touch_zone_reach() -> void:
	var centre := _joystick.base_centre()
	var view := get_viewport().get_visible_rect().size
	var far := Vector2(view.x * 0.5, 80.0)
	await _reset_player()
	_touch_event(2, far, true)
	await _settle()
	_expect(not _joystick.is_active(), "a touch outside the zone is not grabbed")
	_drag_event(2, centre)
	await _settle()
	_expect(not _joystick.is_active(), "a drag into the zone does not grab")
	await _ticks(5)
	_expect(_player_position() == Vector2.ZERO, "the jet ignores touches outside the zone")
	_touch_event(2, centre, false)
	await _settle()

	# The natural thumb corner still reaches the stick.
	var corner := Vector2(4.0, view.y - 4.0)
	_touch_event(3, corner, true)
	await _settle()
	_expect(_joystick.is_active(), "a touch in the lower-left corner grabs the stick")
	_expect(absf(_joystick.move_vector.length() - 1.0) < TOLERANCE,
			"the corner gives full deflection (length %.3f)" % _joystick.move_vector.length())
	_touch_event(3, corner, false)
	await _settle()


func _check_hint_at_start() -> void:
	_expect(_hud.is_hint_shown(), "the controls hint shows when the game starts")
	_expect(_hud.is_footer_shown() and _hud.footer_text() != "", "the build footer shows with the hint (%s)" % _hud.footer_text())
	_expect(_hud.score_text() == "RUN CR 0", "the score starts at 0 (%s)" % _hud.score_text())
	_expect(_hud.lives_text() == "LIVES 3", "the jet starts with 3 lives (%s)" % _hud.lives_text())


func _check_combat_controls() -> void:
	var space := InputEventKey.new()
	space.physical_keycode = KEY_SPACE
	_expect(space.is_action("fire"), "fire is bound to Space")
	var pad_a := InputEventJoypadButton.new()
	pad_a.button_index = JOY_BUTTON_A
	_expect(pad_a.is_action("fire"), "fire is bound to gamepad A")
	var trigger := InputEventJoypadMotion.new()
	trigger.axis = JOY_AXIS_TRIGGER_RIGHT
	trigger.axis_value = 1.0
	_expect(trigger.is_action("fire"), "fire is bound to the right trigger")
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	_expect(not mouse.is_action("fire"),
			"the mouse does not fire, so a phone's emulated mouse cannot fire while steering")
	for code: Key in [KEY_R, KEY_ENTER]:
		var key := InputEventKey.new()
		key.physical_keycode = code
		_expect(key.is_action("restart"), "restart is bound to %s" % OS.get_keycode_string(code))
	var start := InputEventJoypadButton.new()
	start.button_index = JOY_BUTTON_START
	_expect(start.is_action("restart"), "restart is bound to gamepad Start")


func _check_firing() -> void:
	await _reset_run()
	var nodes := _game.get_child_count()
	var home := _player_position()
	Input.action_press("fire")
	await _ticks(1)
	var shots := _game.guns.active_shots()
	_expect(shots.size() == 2, "one press fires a volley of 2 shots (got %d)" % shots.size())
	if shots.size() == 2:
		var xs := [shots[0].position.x - home.x, shots[1].position.x - home.x]
		xs.sort()
		_expect(absf(xs[0] + 0.35) < TOLERANCE and absf(xs[1] - 0.35) < TOLERANCE,
				"the guns sit at x -0.35 and +0.35 (got %s)" % [xs])
		_expect(shots[0].position.y > home.y, "shots leave ahead of the jet")
	_expect(_game.get_node("MuzzleFlash0").visible, "a volley shows a muzzle flash")
	var tracked: Node3D = shots[0] if shots else null
	var start_y := tracked.position.y if tracked else 0.0
	await _ticks(5)
	if tracked:
		var travelled := tracked.position.y - start_y
		_expect(absf(travelled - 24.0 * 5.0 / Engine.physics_ticks_per_second) < TOLERANCE,
				"shots fly at 24 units a second (moved %.3f in 5 ticks)" % travelled)
	_expect(not _game.get_node("MuzzleFlash0").visible, "the muzzle flash is brief")

	# Hold for four seconds: 8 volleys a second, and the pool never grows.
	var most := 0
	for tick in 4 * Engine.physics_ticks_per_second - 6:
		await _ticks(1)
		most = maxi(most, _game.guns.active_shots().size())
	var volleys := _game.guns.shots_fired / 2
	_expect(volleys >= 31 and volleys <= 33, "holding fire gives 8 volleys a second (%d in 4 s)" % volleys)
	_expect(most <= _game.guns.shots.size(), "shots stay within the pool (most %d)" % most)
	_expect(_game.get_child_count() == nodes, "firing creates no new nodes")
	Input.action_release("fire")
	var fired := _game.guns.shots_fired
	await _ticks(60)
	_expect(_game.guns.shots_fired == fired, "releasing fire stops the guns")
	_expect(_game.guns.active_shots().is_empty(), "shots are recycled after leaving the top")


func _check_kills() -> void:
	# A drone straight ahead dies to one volley; both shots reach it in the same
	# tick, and it still scores only once.
	await _reset_run()
	var ahead := _player_position() + Vector2(0.0, 6.0)
	_game.enemies.launch_scout(ahead)
	Input.action_press("fire")
	await _ticks(1)
	Input.action_release("fire")
	var burst_shown := false
	for tick in 30:
		await _ticks(1)
		if _game.kills > 0 and not burst_shown:
			burst_shown = _game.effects.active_count() > 0
	_expect(burst_shown, "a kill shows a burst")
	_expect(_game.effects.active_count() == 0, "the burst fades")
	_expect(_game.score == 10, "one kill scores 10 (got %d)" % _game.score)
	_expect(_game.kills == 1, "a double hit counts one kill (got %d)" % _game.kills)
	_expect(_game.enemies.alive().is_empty(), "the hit drone is gone")
	_expect(_hud.score_text() == "RUN CR 10", "the score shows the kill (%s)" % _hud.score_text())
	_expect(_game.lives == 3, "a kill costs no life")

	# Shots that pass beside a drone do nothing.
	await _reset_run()
	_game.enemies.launch_scout(_player_position() + Vector2(3.0, 6.0))
	Input.action_press("fire")
	await _ticks(1)
	Input.action_release("fire")
	await _ticks(30)
	_expect(_game.score == 0, "a miss scores nothing")
	_expect(_game.enemies.alive().size() == 1, "a missed drone flies on")

	# Steering while firing aims: the jet slides under a drone and kills it.
	await _reset_run()
	_game.enemies.launch_scout(_player_position() + Vector2(2.5, 9.0))
	Input.action_press("fire")
	Input.action_press("move_right")
	for tick in 60:
		await _ticks(1)
		if _player_position().x >= 2.5:
			Input.action_release("move_right")
	_release_all()
	Input.action_release("fire")
	_expect(_game.kills == 1, "steering while firing aims at a drone (kills %d)" % _game.kills)


func _check_escape() -> void:
	await _reset_run()
	_game.enemies.launch_scout(Vector2(4.0, -9.5))
	await _ticks(30)
	_expect(_game.enemies.alive().is_empty(), "a drone that gets past leaves the screen")
	_expect(_game.lives == 3 and _game.score == 0, "an escaped drone costs and scores nothing")


func _check_contact_and_protection() -> void:
	await _reset_run()
	_game.enemies.launch_scout(_player_position() + Vector2(0.0, 1.0))
	await _ticks(5)
	_expect(_game.lives == 2, "flying into a drone costs a life (lives %d)" % _game.lives)
	_expect(_game.score == 0, "a collision scores nothing")
	_expect(_game.enemies.alive().is_empty(), "the drone breaks up on contact")
	_expect(_game.is_protected(), "a hit gives brief protection")
	_expect(_hud.lives_text() == "LIVES 2", "the lives show the hit (%s)" % _hud.lives_text())
	_expect(_hud.hit_glow() > 0.0, "a hit tints the screen edges")

	# While protected the jet blinks and drones pass through it.
	var hidden_ticks := 0
	_game.enemies.launch_scout(_player_position() + Vector2(0.0, 1.0))
	for tick in 30:
		await _ticks(1)
		if not _player.visible:
			hidden_ticks += 1
	_expect(hidden_ticks > 5 and hidden_ticks < 25, "the jet blinks while protected (%d)" % hidden_ticks)
	_expect(_game.lives == 2, "a protected jet loses no life")
	await _ticks(roundi(Game.PROTECTION_TIME * Engine.physics_ticks_per_second))
	_expect(not _game.is_protected(), "protection ends")
	_expect(_player.visible, "the jet shows again after protection")
	_game.clear_field()
	_game.enemies.launch_scout(_player_position() + Vector2(0.0, 1.0))
	await _ticks(5)
	_expect(_game.lives == 1, "after protection a hit costs a life again")


func _check_game_over_and_restart() -> void:
	await _reset_run()
	await _lose_all_lives()
	_expect(_game.state == Game.State.GAME_OVER, "the run ends after the last life")
	_expect(not _player.visible, "the jet is gone at game over")
	_expect(_hud.is_game_over_shown(), "the game-over panel shows")
	_expect("EARNED 0 CR" in _hud.game_over_text() and "BALANCE" in _hud.game_over_text(),
			"the panel shows the score and best (%s)" % _hud.game_over_text())

	# Nothing flies, fires or spawns after game over.
	var at := _player_position()
	var fired := _game.guns.shots_fired
	Input.action_press("move_right")
	Input.action_press("fire")
	_game.set_spawning(true)
	await _ticks(10)
	_expect(_player_position() == at, "the jet does not move at game over")
	_expect(_game.guns.shots_fired == fired, "the guns do not fire at game over")
	_expect(_game.state == Game.State.GAME_OVER, "fire held through the end does not restart")
	_release_all()
	Input.action_release("fire")
	await _ticks(60)
	_expect(_game.enemies.alive().is_empty(), "no drones spawn at game over")

	# A fresh fire press restarts once the short lockout is over.
	_expect(_game.restart_unlocked(), "fire unlocks after a moment")
	_game.enemies.launch_scout(Vector2(0.0, 5.0))
	await _tap_action("fire")
	_expect(_game.state == Game.State.PLAYING, "fire restarts the run")
	_expect_fresh_run("fire")

	# The restart key works at once; fire does not.
	await _lose_all_lives()
	await _tap_action("fire")
	_expect(_game.state == Game.State.GAME_OVER, "fire during the lockout does not restart")
	await _tap_action("restart")
	_expect(_game.state == Game.State.PLAYING, "the restart key restarts at once")
	_expect_fresh_run("the restart key")

	# A tap restarts after the lockout, even on the stick.
	await _lose_all_lives()
	var stick := _joystick.base_centre()
	_touch_event(5, stick, true)
	await _settle()
	await _ticks(1)
	_expect(_game.state == Game.State.GAME_OVER, "a tap during the lockout does not restart")
	_touch_event(5, stick, false)
	await _settle()
	await _ticks(roundi(Game.RESTART_LOCKOUT * Engine.physics_ticks_per_second))
	_touch_event(6, stick, true)
	await _settle()
	await _ticks(1)
	_expect(_game.state == Game.State.PLAYING, "a tap restarts the run")
	_expect_fresh_run("a tap")
	_touch_event(6, stick, false)
	await _settle()


func _check_touch_combat() -> void:
	var stick := _joystick.base_centre()
	var button := _fire_button.button_centre()
	var view := get_viewport().get_visible_rect().size
	_expect(stick.distance_to(button) > TouchJoystick.ZONE_RADIUS + FireButton.BUTTON_RADIUS,
			"the fire button is clear of the stick zone")
	_expect(button.x + FireButton.BUTTON_RADIUS <= view.x - TOUCH_EDGE_CLEARANCE
			and button.y + FireButton.BUTTON_RADIUS <= view.y - TOUCH_EDGE_CLEARANCE,
			"the fire button keeps clear of the edges")

	# One thumb steers while the other fires.
	await _reset_run()
	var home := _player_position()
	await _stick_press(0, stick + Vector2.RIGHT * TOUCH_TEST_REACH)
	_touch_event(1, button, true)
	await _settle()
	await _ticks(10)
	_expect(_joystick.is_active() and _fire_button.is_held(), "steering and firing at once")
	_expect(_player_position().x > home.x + 1.0, "the jet steers while firing")
	_expect(_game.guns.shots_fired >= 4, "the guns fire while steering (%d)" % _game.guns.shots_fired)

	# Lifting the fire finger stops the guns; the stick keeps steering.
	_touch_event(1, button, false)
	await _settle()
	var fired := _game.guns.shots_fired
	await _ticks(20)
	_expect(not _fire_button.is_held() and _game.guns.shots_fired == fired, "lifting the finger stops firing")
	_expect(_joystick.is_active(), "lifting the fire finger leaves the stick held")
	_touch_event(0, stick, false)
	await _settle()

	# A touch the stick takes only steers.
	_touch_event(2, stick + Vector2.UP * TOUCH_TEST_REACH, true)
	await _settle()
	_expect(_joystick.is_active() and not _fire_button.is_held(), "a touch on the stick does not fire")
	_touch_event(2, stick, false)
	await _settle()

	# Anywhere else fires, not only the drawn button.
	_touch_event(3, Vector2(view.x * 0.5, view.y * 0.4), true)
	await _settle()
	_expect(_fire_button.is_held(), "a touch away from the stick fires")
	# A cancelled touch stops firing.
	_touch_event(3, Vector2(view.x * 0.5, view.y * 0.4), false, true)
	await _settle()
	_expect(not _fire_button.is_held(), "a cancelled touch stops firing")

	# Losing focus stops touch and key fire.
	_touch_event(4, button, true)
	Input.action_press("fire")
	await _settle()
	_fire_button.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	_expect(not _fire_button.is_held(), "losing focus stops touch fire")
	_expect(not Input.is_action_pressed("fire"), "losing focus releases the fire key")
	_touch_event(4, button, false)
	await _settle()


## Every drone is the alien Vesper Scout, and it fits the hit circle's footprint.
func _check_drone_look() -> void:
	await _reset_run()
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
				self_lit = self_lit or (material != null and material.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED)
	_expect(meshes >= 1, "a drone is built from the Vesper Scout model (%d meshes)" % meshes)
	_expect(self_lit, "the scout's eye glows")
	# Seen from above: wider than it is long, thin, and inside the old placeholder's footprint.
	_expect(box.size.x <= 1.3 + TOLERANCE and box.size.y <= 1.1 + TOLERANCE,
			"the scout fits the 1.3 x 1.1 footprint (%.2f x %.2f)" % [box.size.x, box.size.y])
	_expect(box.size.x > 0.9 and box.size.y > 0.7, "the scout is not shrunken (%.2f x %.2f)" % [box.size.x, box.size.y])
	_expect(box.size.z < 0.5, "the scout is thin seen from above (%.2f)" % box.size.z)
	_expect(drone.get_child_count() == 3 and drone.has_node("Ship") and drone.has_node("Mark")
			and drone.has_node("WeaponMark"),
			"a drone has only its ship and its (hidden) carrier and weapon marks as children")
	await _reset_run()


# --- The mission: waves, the crystal and the boss ---------------------------
#
# The random endless spawner these checks replace (spawn interval and random
# entry points) no longer exists: scouts now come only from scripts/mission.gd.
# The same properties are checked below: scouts stay within the pool, enter only
# where the jet can reach, and creating them allocates no nodes.


func _check_mission_data(level: int) -> void:
	var waves := Levels.waves(level)
	_expect(waves.size() == 3, "level %d has three waves" % level)
	# The top and bottom edges, the scout radius and the pulse exit each have one
	# owner now (Playfield, Scout, Boss), so there is nothing left to keep equal.
	var point := Vector2.ZERO
	if not Mission.layout(waves[0][0]).is_empty():
		point = Mission.layout(waves[0][0])[0]["at"]
	_expect(point.y == Playfield.TOP_Y, "scouts appear exactly at the top edge of the field")
	if level == 1:
		var kinds: Array = []
		for wave: Array in waves:
			kinds.append(wave.map(func(formation: Dictionary) -> String: return formation["kind"]))
		_expect(kinds[0] == ["v", "v", "v"], "wave 1 is Vs of scouts")
		_expect(kinds[1] == ["row", "row", "diver", "diver"], "wave 2 is sweeping rows, then two Divers")
		_expect(kinds[2] == ["v", "row", "diver", "diver", "v", "row", "v"],
				"wave 3 alternates Vs and rows, with two Divers in the first quiet")

	var lifetime := (Playfield.TOP_Y - Playfield.BOTTOM_Y + 2.2) / (Scout.SPEED * Levels.pace(level))
	for number in waves.size():
		var wave: Array = waves[number]
		var last_delay := -1.0
		var most := 0
		for i in wave.size():
			var formation: Dictionary = wave[i]
			_expect(float(formation["delay"]) > last_delay,
					"level %d wave %d formation %d comes after the one before" % [level, number + 1, i + 1])
			last_delay = float(formation["delay"])
			var scouts := Mission.layout(formation)
			if formation["kind"] == "v":
				_expect(scouts.size() == Mission.V_OFFSETS.size(), "a V is %d scouts" % scouts.size())
				var lowest := true
				for scout in scouts:
					lowest = lowest and scouts[0]["at"].y <= scout["at"].y
				_expect(lowest, "the point of a V leads")
			elif formation["kind"] == "row":
				_expect(scouts.size() == Mission.ROW_SLOTS - 1, "a row is every slot but one")
				_check_row_geometry(formation, scouts, Levels.pace(level))
			else:
				_expect(scouts.is_empty(), "a Diver formation brings no scouts")
			var carriers := 0
			for scout in scouts:
				if scout["carrier"]:
					carriers += 1
					_expect(scout == scouts[0] and formation["kind"] == "v",
							"a carrier is the point scout of a V")
			_expect(carriers <= 1, "a formation has at most one carrier")
			# How many scouts can be alive at once: this formation plus any that
			# is still crossing the sky when it appears.
			var alive := scouts.size()
			for j in i:
				if float(formation["delay"]) - float(wave[j]["delay"]) < lifetime:
					alive += Mission.layout(wave[j]).size()
			most = maxi(most, alive)
		_expect(most <= Enemies.SCOUT_POOL_SIZE,
				"level %d wave %d never needs more than the pool (%d of %d)" % [level, number + 1, most, Enemies.SCOUT_POOL_SIZE])
	for number in [0, 2]:
		var carriers: int = waves[number].filter(
				func(formation: Dictionary) -> bool: return formation.get("carrier", false)).size()
		_expect(carriers == 1, "level %d wave %d has one crystal carrier (%d)" % [level, number + 1, carriers])
	_expect(Mission.row_gap_clear_width() >= 4.0 * _player_radius_for_tests(),
			"a row's gap is much wider than the jet (%.2f)" % Mission.row_gap_clear_width())


func _check_boss_data() -> void:
	# The boss fan: every opening is inside the reachable width, with room to fly.
	for entry in Boss.PATTERN:
		var gap := int(entry["gap"])
		_expect(gap > 0 and gap < Boss.FAN_SLOTS - 1, "a fan opening is not at the edge")
		for y in [-2.0, -6.0]:
			var mid := _lane(entry, gap, y)
			var corridor := _lane(entry, gap + 1, y) - _lane(entry, gap - 1, y) \
					- 2.0 * (Boss.PULSE_RADIUS + _player_radius_for_tests())
			_expect(absf(mid) <= HIGH.x, "the fan opening is reachable at y %.0f (x %.2f)" % [y, mid])
			_expect(corridor >= 1.0, "the fan opening is wide enough to fly through at y %.0f (%.2f)" % [y, corridor])
	_expect(Boss.WARNING_TIME >= 1.0, "the warning before a fan lasts a second or more")


func _check_row_geometry(formation: Dictionary, scouts: Array[Dictionary], pace: float) -> void:
	var reachable := HIGH.x
	for y in [-8.0, -6.0, -4.0, 0.0, 4.0]:
		var seconds: float = (Playfield.TOP_Y - y) / (Scout.SPEED * pace)
		var gap_x := Mission.row_gap_x(formation, seconds)
		_expect(absf(gap_x) <= reachable, "a row's gap is reachable at y %.0f (x %.2f)" % [y, gap_x])
		var left := 1000.0
		var right := -1000.0
		for scout in scouts:
			var x: float = scout["at"].x + Scout.sway_offset(scout["sway"], seconds)
			left = minf(left, x)
			right = maxf(right, x)
		# The end scouts' edges reach past what the jet can reach, so there is no
		# lane beside the row (CheckSides also flies a jet against each edge).
		_expect(left - Scout.RADIUS < -reachable and right + Scout.RADIUS > reachable,
				"a row covers the whole reachable width at y %.0f" % y)


func _lane(entry: Dictionary, slot: int, y: float) -> float:
	var angle := (slot - (Boss.FAN_SLOTS - 1) / 2.0) * Boss.ANGLE_STEP
	return float(entry["x"]) + (Boss.HOME_Y - y) * tan(angle)


func _player_radius_for_tests() -> float:
	return (_player.get_node("CollisionShape3D").shape as SphereShape3D).radius


## Flies a real second wave with the jet parked in the gap of the first row, then
## once beside the gap, to show the opening is passable and the check can fail.
func _check_row_gap_passable() -> void:
	var formation: Dictionary = Levels.waves(1)[1][0]
	for offset in [0.0, Mission.ROW_SPACING]:
		await _reset_run()
		_game.skip_to_wave(2)
		_game.set_spawning(true)
		var most := 0
		for tick in 190:
			_player.position.x = Mission.row_gap_x(formation, (tick + 1) / 60.0) + offset
			await _ticks(1)
			most = maxi(most, _game.enemies.alive().size())
		if offset == 0.0:
			_expect(_game.lives == Game.START_LIVES and _game.kills == 0,
					"flying the gap of a row touches no scout (lives %d)" % _game.lives)
			_expect(most == Mission.ROW_SLOTS - 1, "the whole row flew by (%d scouts)" % most)
		else:
			_expect(_game.lives < Game.START_LIVES, "parked on a scout column the row does hit")
	await _reset_run()


## Plays a whole mission up to the boss, shooting the lowest scout, and checks
## the order, the breathers and that nothing piles up.
func _check_mission_flow() -> void:
	await _reset_run()
	_game.lives = 1000
	var nodes := _game.get_child_count()
	var boss_nodes := _game.boss.get_child_count()
	var connections := _connection_count()
	var stages: Array[String] = []
	var stage_times: Array[float] = []
	var called := [0]
	var on_stage := func(text: String) -> void:
		stages.append(text)
		stage_times.append(_game.run_time)
	var on_boss := func() -> void: called[0] += 1
	_game.stage_changed.connect(on_stage)
	_game.mission.boss_called.connect(on_boss)

	_game.set_spawning(true)
	Input.action_press("fire")
	var most := 0
	var breather_clear := true
	var banner_seen := false
	var ticks := 0
	while _game.mission.phase != Mission.Phase.BOSS and ticks < 6000:
		await _ticks(1)
		ticks += 1
		var drones := _game.enemies.alive()
		most = maxi(most, drones.size())
		if _game.mission.phase == Mission.Phase.BREATHER and not drones.is_empty():
			breather_clear = false
		if _hud.banner_text() == "WAVE 2":
			banner_seen = true
		var target: Node3D = null
		for drone in drones:
			if drone.position.y > -4.0 and (target == null or drone.position.y < target.position.y):
				target = drone
		if target != null:
			_player.position.x = clampf(target.position.x, LOW.x, HIGH.x)
	Input.action_release("fire")
	_game.stage_changed.disconnect(on_stage)
	_game.mission.boss_called.disconnect(on_boss)

	_expect(stages == ["WAVE 1", "WAVE 1 CLEAR", "WAVE 2", "WAVE 2 CLEAR", "WAVE 3",
			"WAVE 3 CLEAR", "BOSS"], "the stages come in order: %s" % [stages])
	_expect(called[0] == 1, "the boss is called exactly once (%d)" % called[0])
	_expect(_game.boss.is_active() and _hud.stage_text() == "BOSS", "the boss is on its way after wave 3")
	_expect(breather_clear, "nothing flies during a breather")
	_expect(banner_seen, "the HUD announces the wave")
	_expect(most >= Mission.ROW_SLOTS - 1 and most <= _game.enemies.scout_pool_size(),
			"scouts stay within the pool (most at once %d of %d)" % [most, _game.enemies.scout_pool_size()])
	_expect(_game.ships_skipped == 0, "no ship was refused for lack of room")
	_expect(_game.kills >= 20, "the bot could shoot scouts down (%d)" % _game.kills)
	_expect(_game.get_child_count() == nodes and _game.boss.get_child_count() == boss_nodes,
			"a whole mission creates no new nodes")
	_expect(_connection_count() == connections, "a whole mission adds no signal connections")
	if stages.size() == 7:
		_expect(absf(stage_times[2] - stage_times[1] - Mission.BREATHER_TIME) < 0.05,
				"the breather between waves lasts %.1f s" % Mission.BREATHER_TIME)
		_expect(absf(stage_times[6] - stage_times[5] - Mission.BOSS_BREATHER_TIME) < 0.05,
				"the breather before the boss lasts %.1f s" % Mission.BOSS_BREATHER_TIME)
		print("MISSION times (s into the run): %s" % [stage_times])
	await _reset_run()


## The wave 3 crystal exists to help against the boss, so its twin shots must still
## be running when the eye first opens. A bot plays the whole mission with the jet
## kept at its normal height, picks up every crystal and shoots every scout.
func _check_crystal_reaches_boss() -> void:
	await _reset_run()
	_game.lives = 1000
	_game.set_spawning(true)
	Input.action_press("fire")
	var ticks := 0
	while _game.boss.phase != Boss.Phase.EXPOSED and ticks < 6000:
		await _ticks(1)
		ticks += 1
		var target_x := NAN
		var lowest := 99.0
		for drone in _game.enemies.alive():
			if drone.position.y > -4.0 and drone.position.y < lowest:
				lowest = drone.position.y
				target_x = drone.position.x
		for crystal in _game.crystals.active():
			target_x = crystal.position.x
		if not is_nan(target_x):
			_player.position.x = clampf(target_x, LOW.x, HIGH.x)
	Input.action_release("fire")
	var left := _game.guns.twin_time_left()
	_expect(_game.boss.phase == Boss.Phase.EXPOSED, "the bot reaches the first open eye")
	_expect(left >= MIN_TWIN_AT_FIRST_OPENING,
			"twin shots still have %.2f s (at least %.1f s) when the eye first opens" % [left, MIN_TWIN_AT_FIRST_OPENING])
	print("TWIN left when the eye first opens: %.2f s of %.1f s" % [left, Guns.TWIN_TIME])
	await _reset_run()


## The picture and test hook that jumps ahead leaves no old boss behind.
func _check_skip_clears_boss() -> void:
	await _start_boss(3)
	await _until_phase(Boss.Phase.FAN)
	_expect(not _game.boss.active_pulses().is_empty(), "the boss fires a fan before the jump")
	_game.skip_to_wave(2)
	_expect(not _game.boss.is_active() and _game.boss.active_pulses().is_empty() and not _game.boss.visible,
			"skipping to a wave puts the boss and its pulses away")
	await _reset_run()


## A restart in the middle of a breather leaves no timer behind.
func _check_restart_during_breather() -> void:
	await _reset_run()
	_game.lives = 1000
	_game.skip_to_wave(1)
	_game.set_spawning(true)
	var ticks := 0
	while _game.mission.phase != Mission.Phase.BREATHER and ticks < 3000:
		await _ticks(1)
		ticks += 1
	_expect(_game.mission.phase == Mission.Phase.BREATHER, "wave 1 ends in a breather by itself")
	await _ticks(30)
	_game.restart()
	_expect(_game.mission.phase == Mission.Phase.OPENING and _game.mission.wave == 0,
			"restarting in a breather goes back to the opening")
	await _ticks(int((Mission.OPENING_DELAY - 0.3) * 60.0))
	_expect(_game.mission.wave == 0 and _game.enemies.alive().is_empty(),
			"no wave comes early after a restart in a breather")
	await _ticks(30)
	_expect(_game.mission.wave == 1, "wave 1 comes after the opening delay")
	await _reset_run()


func _connection_count() -> int:
	return _game.mission.scout_requested.get_connections().size() \
			+ _game.mission.diver_requested.get_connections().size() \
			+ _game.mission.wave_started.get_connections().size() \
			+ _game.mission.breather_started.get_connections().size() \
			+ _game.mission.boss_called.get_connections().size() \
			+ _game.boss.phase_changed.get_connections().size() \
			+ _game.stage_changed.get_connections().size() \
			+ _game.twin_changed.get_connections().size() \
			+ _game.victory.get_connections().size()


## Fires with the jet under `drone` until it is gone.
func _shoot_down(drone: Node3D) -> void:
	_player.position.x = clampf(drone.position.x, LOW.x, HIGH.x)
	Input.action_press("fire")
	var ticks := 0
	while drone.visible and ticks < 300:
		await _ticks(1)
		ticks += 1
	Input.action_release("fire")


## Shoots down a carrier above the jet at `x` and flies through its crystal.
func _collect_crystal(x: float) -> void:
	_player.position.x = x
	var carrier := _game.enemies.launch_scout(Vector2(x, 4.0), 0.0, true)
	await _shoot_down(carrier)
	var ticks := 0
	while not _game.crystals.active().is_empty() and ticks < 400:
		await _ticks(1)
		ticks += 1


## Shots in one volley: hold fire just long enough for exactly one.
func _volley_size() -> int:
	await _ticks(10)
	var before := _game.guns.shots_fired
	Input.action_press("fire")
	await _ticks(2)
	Input.action_release("fire")
	return _game.guns.shots_fired - before


func _check_crystal() -> void:
	await _reset_run()
	var twin_events: Array[bool] = []
	var on_twin := func(active: bool) -> void: twin_events.append(active)
	_game.twin_changed.connect(on_twin)

	# Marking: a ring and a gem, only on carriers.
	var plain := _game.enemies.launch_scout(Vector2(3.0, 9.0))
	var marked := _game.enemies.launch_scout(Vector2(-3.0, 9.0), 0.0, true)
	_expect(marked.get_node("Mark").visible and not plain.get_node("Mark").visible,
			"only a carrier shows the mark")
	_expect(marked.drops_crystal and not plain.drops_crystal, "a scout knows whether it carries a crystal")
	_expect(marked.get_node("Mark").get_child_count() == 2, "the mark is a ring and a gem, not only a colour")
	await _reset_run()

	# A plain scout drops nothing.
	var scout := _game.enemies.launch_scout(Vector2(0.0, 4.0))
	await _shoot_down(scout)
	await _ticks(2)
	_expect(_game.kills == 1 and _game.crystals.active().is_empty(), "a plain scout drops no crystal")
	await _reset_run()

	# A carrier that escapes, or that is rammed, drops nothing.
	_player.position.x = -3.0
	var runner := _game.enemies.launch_scout(Vector2(3.5, -10.3), 0.0, true)
	await _ticks(30)
	_expect(not runner.visible and _game.crystals.active().is_empty() and _game.kills == 0,
			"a carrier that escapes drops no crystal")
	await _reset_run()
	var rammer := _game.enemies.launch_scout(Vector2(_player.position.x, _player.position.y + 0.5), 0.0, true)
	await _ticks(3)
	_expect(not rammer.visible and _game.lives == Game.START_LIVES - 1 and _game.crystals.active().is_empty(),
			"a carrier that hits the jet drops no crystal")
	await _reset_run()

	# Shot down: one crystal, score 10, no twin shots yet. Missed: it falls away.
	var carrier := _game.enemies.launch_scout(Vector2(-3.0, 4.0), 0.0, true)
	await _shoot_down(carrier)
	_expect(_game.crystals.active().size() == 1 and _game.score == Scout.POINTS,
			"a shot-down carrier drops one crystal and scores once")
	_expect(absf(_game.crystals.active()[0].position.x + 3.0) < 0.05, "the crystal appears where the carrier died")
	_player.position.x = 4.3
	var ticks := 0
	while not _game.crystals.active().is_empty() and ticks < 600:
		await _ticks(1)
		ticks += 1
	_expect(not _game.guns.twin_active() and twin_events.is_empty(), "a missed crystal gives nothing")
	_expect(await _volley_size() == 2, "normal fire is two shots after a missed crystal")
	await _reset_run()

	# Collected: twin shots for 8 s, four shots a volley, outer pair in its own colour.
	await _collect_crystal(0.0)
	_expect(_game.guns.twin_active() and _game.guns.twin_time_left() > Guns.TWIN_TIME - 3.5 \
			and _game.guns.twin_time_left() <= Guns.TWIN_TIME, "collecting starts twin shots (%.1f s)" % _game.guns.twin_time_left())
	_expect(twin_events == [true], "twin shots start once")
	await _settle()
	_expect(_hud.twin_text().begins_with("TWIN SHOT"), "the HUD shows the twin-shot timer (%s)" % _hud.twin_text())
	_expect(await _volley_size() == 4, "twin shots fire four shots a volley")
	var twin_shots := 0
	for shot in _game.guns.active_shots():
		twin_shots += 1 if shot.material_override != null else 0
	_expect(twin_shots == 2, "the outer pair is drawn in its own colour")

	# Both shots of a pair can hit the same scout in one tick: still scored once.
	await _ticks(20)
	var score := _game.score
	var kills := _game.kills
	var target := _game.enemies.launch_scout(Vector2(_player.position.x, -2.0))
	Input.action_press("fire")
	await _ticks(15)
	Input.action_release("fire")
	_expect(not target.visible and _game.kills == kills + 1 and _game.score == score + Scout.POINTS,
			"a scout hit by several shots scores once")

	# A second crystal refreshes to 8 s; it does not stack and does not restart the effect.
	var before := _game.guns.twin_time_left()
	await _collect_crystal(1.0)
	_expect(_game.guns.twin_time_left() > before and _game.guns.twin_time_left() > Guns.TWIN_TIME - 0.5
			and _game.guns.twin_time_left() <= Guns.TWIN_TIME, "a second crystal refreshes to 8 s (%.1f)" % _game.guns.twin_time_left())
	_expect(twin_events == [true], "a refresh is not a new start")
	_expect(await _volley_size() == 4, "a refresh does not add more guns")

	# It ends on time, with a short note. The note counts drawn-frame time, and a slow browser
	# (7 pictures a second on GitHub) can spend all 1.2 s of it in one frame before the check
	# looks. So the HUD's frames stop here and the test steps them itself, the same at any speed.
	var needed := int(ceil(_game.guns.twin_time_left() * 60.0))
	await _ticks(needed - 5)
	_expect(_game.guns.twin_active(), "twin shots last until the end of the 8 s")
	_hud.set_process(false)
	await _ticks(10)
	_expect(not _game.guns.twin_active() and twin_events == [true, false], "twin shots end by themselves")
	_hud._update_mission_display(1.0 / 60.0)
	_expect(_hud.twin_text() == "TWIN SHOT ENDED", "the HUD says when twin shots end (%s)" % _hud.twin_text())
	_hud._update_mission_display(Hud.TWIN_END_NOTE_TIME - 2.0 / 60.0)
	_expect(_hud.twin_text() == "TWIN SHOT ENDED", "the note stays for its 1.2 s (%s)" % _hud.twin_text())
	_hud._update_mission_display(2.0 / 60.0)
	_expect(_hud.twin_text() == "", "the note goes after 1.2 s (%s)" % _hud.twin_text())
	_hud.set_process(true)
	_expect(await _volley_size() == 2, "fire goes back to two shots")
	_game.twin_changed.disconnect(on_twin)

	# An exhausted shot pool is respected, with and without twin shots.
	await _reset_run()
	for i in 80:
		_game.guns.fire_shot(Vector2(0.0, 0.0), true)
	_expect(_game.guns.active_shots().size() == _game.guns.shots.size() and _game.guns.shots_fired == _game.guns.shots.size(),
			"the shot pool is full and stays full (%d)" % _game.guns.active_shots().size())
	_game.guns.set_twin_time(Guns.TWIN_TIME)
	Input.action_press("fire")
	await _ticks(2)
	Input.action_release("fire")
	_expect(_game.guns.active_shots().size() <= _game.guns.shots.size(), "firing with a full pool creates nothing")

	# A restart and a lost run clear the crystal and the effect.
	await _reset_run()
	var carrier2 := _game.enemies.launch_scout(Vector2(-3.0, 4.0), 0.0, true)
	await _shoot_down(carrier2)
	_game.guns.set_twin_time(5.0)
	_expect(not _game.crystals.active().is_empty() and _game.guns.twin_active(), "a crystal and twin shots are in play")
	_game.restart()
	await _settle()
	_expect(_game.crystals.active().is_empty() and not _game.guns.twin_active() and _hud.twin_text() == "",
			"restart clears crystals and twin shots")
	_game.guns.set_twin_time(5.0)
	await _lose_all_lives()
	_expect(not _game.guns.twin_active(), "losing the run ends twin shots")
	await _reset_run()


## Beats the boss of the level that is flown with one last shot.
func _fell_boss() -> void:
	_game.skip_to_wave(4)
	_player.position = Vector3(-4.6, 5.0, 0.0)  # beside the fan
	# Not every boss leaves this spot alone, and this helper is about what a kill pays.
	_game._protection = 60.0
	await _ticks(1)
	await _until_phase(Boss.Phase.EXPOSED)
	var boss := _game.boss
	boss.health = 1
	_game.guns.fire_shot(Vector2(boss.position.x, boss.position.y - 0.9), false)
	await _ticks(2)


## Clears `level` of a fresh run, or the level that is flown when 0, after `hits`
## hits, and waits until the hangar takes choices.
func _open_hangar(level: int, hits := 0) -> void:
	if level > 0:
		await _reset_run()
		_game.skip_to_level(level)
	for hit in hits:
		_game.enemies.launch_scout(_player_position())
		await _ticks(2)
		_game._protection = 0.0
	await _fell_boss()
	await _ticks(int((Game.HANGAR_DELAY + Hangar.OPEN_LOCK) * 60.0) + 10)  # past the press locks too
	await _settle()


## Starts a fresh run and calls the boss of a level at once.
func _start_boss(lives: int, level := 1) -> void:
	await _reset_run()
	_game.skip_to_level(level)
	_game.lives = lives
	_game.skip_to_wave(4)
	await _ticks(1)


func _until_phase(phase: Boss.Phase, limit := 1200) -> void:
	var ticks := 0
	while _game.boss.phase != phase and ticks < limit:
		await _ticks(1)
		ticks += 1


func _check_boss_cycle() -> void:
	await _reset_run()
	_expect(not _game.boss.visible and _game.boss.phase == Boss.Phase.OFF, "the boss is away until it is called")
	var phases: Array[int] = []
	var times: Array[float] = []
	var on_phase := func(phase: Boss.Phase) -> void:
		phases.append(phase)
		times.append(_game.run_time)
	_game.boss.phase_changed.connect(on_phase)
	_game.lives = 1000
	_game.skip_to_wave(4)
	var warning_alert := false
	var open_alert := false
	var most_pulses := 0
	var ticks := 0
	while phases.size() < 9 and ticks < 1500:
		await _ticks(1)
		ticks += 1
		warning_alert = warning_alert or _hud.alert_text() == "WARNING!"
		open_alert = open_alert or _hud.alert_text() == "EYE OPEN: FIRE!"
		most_pulses = maxi(most_pulses, _game.boss.active_pulses().size())
	_game.boss.phase_changed.disconnect(on_phase)
	var expected: Array[int] = [Boss.Phase.ENTER, Boss.Phase.GUARD, Boss.Phase.WARNING,
			Boss.Phase.FAN, Boss.Phase.EXPOSED, Boss.Phase.GUARD, Boss.Phase.WARNING,
			Boss.Phase.FAN, Boss.Phase.EXPOSED]
	_expect(phases == expected, "the boss cycles enter, guard, warning, fan, exposed, guard...: %s" % [phases])
	if phases.size() >= 9:
		var lengths := [1.6, 1.0, 1.2, 1.0, 3.0]  # level 1, docs/MISSION.md
		for i in 5:
			_expect(absf(times[i + 1] - times[i] - lengths[i]) < 0.03,
					"phase %d lasts %.1f s (%.2f)" % [i, lengths[i], times[i + 1] - times[i]])
		_expect(absf(times[6] - times[5] - 1.0) < 0.03 and absf(times[8] - times[7] - Boss.FAN_TIME) < 0.03,
				"the second cycle repeats the first")
		print("BOSS phase times (s into the run, relative to its entry): %s" % [times.map(func(t: float) -> float: return snappedf(t - times[0], 0.01))])
	_expect(warning_alert and open_alert, "the HUD shows the warning and the open eye")
	_expect(most_pulses == Boss.FAN_SLOTS - 1 and most_pulses <= _game.boss.pulse_pool_size(),
			"a fan is %d pulses from a pool of %d (%d)" % [Boss.FAN_SLOTS - 1, _game.boss.pulse_pool_size(), most_pulses])
	await _reset_run()


func _check_boss_hits_and_pulses() -> void:
	# Shots bounce off the shield, and cost health once the eye is open.
	await _start_boss(1000)
	await _until_phase(Boss.Phase.GUARD)
	_expect(_game.boss.take_hit() == Boss.Hit.SHIELD, "a shot on the shield is turned away")
	await _until_phase(Boss.Phase.WARNING)
	_expect(_game.boss.take_hit() == Boss.Hit.SHIELD and _game.boss.health == 60,
			"the shield holds during the warning")
	_player.position.x = _game.boss.position.x
	Input.action_press("fire")
	await _ticks(30)
	_expect(_game.boss.health == 60 and _game.boss.phase == Boss.Phase.WARNING,
			"shots at the shield cost the boss nothing")
	await _until_phase(Boss.Phase.EXPOSED)
	var window := 0
	while _game.boss.phase == Boss.Phase.EXPOSED and window < 400:
		_player.position.x = _game.boss.position.x
		await _ticks(1)
		window += 1
	Input.action_release("fire")
	var lost := 60 - _game.boss.health
	_expect(lost >= 30 and _game.boss.health > 0,
			"one open eye costs real health, not all of it (lost %d of %d)" % [lost, 60])
	_expect(_game.state == Game.State.PLAYING and _game.score == 0, "a damaged boss gives no score yet")

	# The opening is passable, the pulses next to it are not, and immunity is respected.
	for case in ["gap", "lane", "protected", "body"]:
		await _start_boss(Game.START_LIVES)
		await _until_phase(Boss.Phase.GUARD)
		if case == "body":
			_player.position = Vector3(_game.boss.position.x, _game.boss.position.y - 1.2, 0.0)
			await _ticks(2)
			_expect(_game.lives == Game.START_LIVES - 1, "touching the boss costs a life")
			await _ticks(20)
			_expect(_game.lives == Game.START_LIVES - 1, "the jet is immune just after a hit")
			continue
		# From the warning on, sit in the opening (or the lane beside it) until the
		# fan has been and gone.
		var protect_armed: bool = case == "protected"
		var fan_seen := false
		var ticks := 0
		while ticks < 1200 and not (fan_seen and _game.boss.active_pulses().is_empty()):
			if _game.boss.phase == Boss.Phase.WARNING or _game.boss.phase == Boss.Phase.FAN \
					or _game.boss.phase == Boss.Phase.EXPOSED:
				var slot: int = _game.boss.gap_slot() + (0 if case == "gap" else 1)
				_player.position.x = _game.boss.lane_x(slot, _player.position.y)
			if _game.boss.phase == Boss.Phase.FAN:
				fan_seen = true
				if protect_armed:
					_game._protection = 3.0
					protect_armed = false
			await _ticks(1)
			ticks += 1
		_expect(fan_seen, "the fan came in the %s check" % case)
		match case:
			"gap":
				_expect(_game.lives == Game.START_LIVES, "flying through the opening of the fan takes no hit")
			"lane":
				_expect(_game.lives < Game.START_LIVES, "sitting in a pulse lane does take a hit")
			"protected":
				_expect(_game.lives == Game.START_LIVES, "pulses pass through a jet that is immune")
	await _reset_run()


func _check_boss_outcomes() -> void:
	var wins: Array[int] = []
	var losses: Array[int] = []
	var on_win := func(final: int) -> void: wins.append(final)
	var on_loss := func(final: int) -> void: losses.append(final)
	_game.victory.connect(on_win)
	_game.run_ended.connect(on_loss)

	# Victory: once, with the final score, the fire stops, and replay starts wave 1.
	var last := Levels.count()
	var bonus := 1250 + Catalog.CLEAN_BONUS  # five times the 250 of level 1, and no life lost
	await _start_boss(3, last)
	await _until_phase(Boss.Phase.EXPOSED)
	_game.boss.health = 1
	_player.position.x = _game.boss.position.x
	Input.action_press("fire")
	var wait := 0
	while _game.state == Game.State.PLAYING and wait < 300:
		await _ticks(1)
		wait += 1
	_expect(_game.state == Game.State.VICTORY and wins == [bonus],
			"defeating the boss wins exactly once (%s)" % [wins])
	_expect(not _game.restart_unlocked(), "the victory screen cannot be skipped by a held fire button")
	_expect(_game.boss.phase == Boss.Phase.DEFEATED and _game.boss.active_pulses().is_empty(),
			"a defeated boss leaves no pulses")
	_expect(_hud.is_victory_shown() and _hud.game_over_text().contains("EARNED %d CR" % bonus),
			"the victory panel shows the final score (%s)" % _hud.game_over_text())
	var fired := _game.guns.shots_fired
	await _ticks(30)
	_expect(_game.guns.shots_fired == fired and wins.size() == 1 and losses.is_empty(),
			"combat stops after victory and nothing repeats")
	Input.action_release("fire")
	await _ticks(int(Game.RESTART_LOCKOUT * 60.0) + 5)
	_expect(_game.restart_unlocked() and _hud.game_over_text().contains("fly again"), "replay is offered after a moment")
	await _tap_action("restart")
	await _ticks(2)
	await _expect_fresh_run("replay after victory")
	_expect(_game.state == Game.State.PLAYING and not _hud.is_victory_shown(), "replay starts a run")

	# Loss: touching the boss on the last life ends the run, once.
	await _start_boss(1)
	await _until_phase(Boss.Phase.GUARD)
	_player.position = Vector3(_game.boss.position.x, _game.boss.position.y - 1.2, 0.0)
	await _ticks(5)
	_expect(_game.state == Game.State.GAME_OVER and losses.size() == 1 and wins.size() == 1,
			"losing the last life against the boss ends the run once")
	var pulses_then := _game.boss.active_pulses().size()
	await _ticks(60)
	_expect(_game.boss.active_pulses().size() == pulses_then and _game.lives == 0, "the boss freezes when the run is over")
	await _ticks(int(Game.RESTART_LOCKOUT * 60.0))
	Input.action_press("fire")
	await _ticks(3)
	Input.action_release("fire")
	await _ticks(2)
	await _settle()  # the HUD redraws on render frames, of which a browser runs fewer than ticks
	await _expect_fresh_run("replay after defeat")

	# Both at once: the shot that wins and the contact that kills land in one tick.
	await _start_boss(1, last)
	await _until_phase(Boss.Phase.EXPOSED)
	_game.boss.health = 1
	_player.position = Vector3(_game.boss.position.x, _game.boss.position.y - 1.2, 0.0)
	_game.guns.fire_shot(Vector2(_game.boss.position.x, _game.boss.position.y - 0.9), false)
	await _ticks(2)
	_expect(_game.state == Game.State.VICTORY and _game.lives == 1 and wins.size() == 2 and losses.size() == 1,
			"a winning shot beats a deadly touch in the same tick")
	_game.victory.disconnect(on_win)
	_game.run_ended.disconnect(on_loss)
	await _reset_run()


## Three whole boss fights back to back leave no nodes, signals or pulses behind.
func _check_repeated_runs() -> void:
	await _reset_run()
	var nodes := _game.get_child_count()
	var boss_nodes := _game.boss.get_child_count()
	var connections := _connection_count()
	var most_pulses := 0
	var most_shots := 0
	for run in 3:
		await _start_boss(1000, Levels.count())
		Input.action_press("fire")
		var ticks := 0
		while _game.state == Game.State.PLAYING and ticks < 3600:
			_player.position.x = clampf(_game.boss.position.x, LOW.x, HIGH.x)
			await _ticks(1)
			ticks += 1
			most_pulses = maxi(most_pulses, _game.boss.active_pulses().size())
			most_shots = maxi(most_shots, _game.guns.active_shots().size())
		Input.action_release("fire")
		_expect(_game.state == Game.State.VICTORY, "boss fight %d can be won (%d ticks)" % [run + 1, ticks])
	_expect(most_pulses <= _game.boss.pulse_pool_size() and most_shots <= _game.guns.shots.size(),
			"pulses and shots stay inside their pools (%d, %d)" % [most_pulses, most_shots])
	_expect(_game.get_child_count() == nodes and _game.boss.get_child_count() == boss_nodes,
			"repeated boss fights create no nodes")
	_expect(_connection_count() == connections, "repeated boss fights add no signal connections")
	var total := get_tree().get_node_count()
	print("NODES %d" % total)
	_expect(total < NODE_BUDGET, "the whole scene stays under %d nodes (%d)" % [NODE_BUDGET, total])
	await _reset_run()


## A short key press, as a person makes it: an engine press reaches the game on
## the next physics tick, so hold it for a few.
func _tap_action(action: String) -> void:
	Input.action_press(action)
	await _ticks(3)
	Input.action_release(action)
	await _ticks(1)


## Ends the current run through real collisions.
func _lose_all_lives() -> void:
	while _game.state == Game.State.PLAYING:
		while _game.is_protected():
			await _ticks(1)
		_game.enemies.launch_scout(_player_position() + Vector2(0.0, 1.0))
		await _ticks(5)


func _expect_fresh_run(how: String) -> void:
	_expect(_game.score == 0 and _game.lives == Game.START_LIVES and _game.kills == 0,
			"%s starts a fresh run (score %d, lives %d)" % [how, _game.score, _game.lives])
	_expect(_game.enemies.alive().is_empty(), "%s clears the drones" % how)
	_expect(_player.visible and _player_position().is_equal_approx(Vector2(0.0, -6.0)),
			"%s brings the jet back home" % how)
	_expect(not _hud.is_game_over_shown(), "%s hides the game-over panel" % how)
	_expect(_hud.score_text() == "RUN CR 0" and _hud.lives_text() == "LIVES 3",
			"%s resets the score and lives display" % how)
	_expect(_game.crystals.active().is_empty() and not _game.guns.twin_active(),
			"%s clears crystals and twin shots" % how)
	_expect(_game.mission.phase == Mission.Phase.OPENING and _game.mission.wave == 0,
			"%s goes back to the start of wave 1" % how)
	_expect(not _game.boss.is_active() and _game.boss.active_pulses().is_empty()
			and not _hud.is_boss_bar_shown() and _hud.stage_text() == "GET READY",
			"%s puts the boss and its warning away (stage %s)" % [how, _hud.stage_text()])
	_expect(_game.level == 1 and _hud.level_text() == "LEVEL 1" and _game.loadout.plane == Planes.NIGHTHAWK
			and Catalog.ids().all(func(id: String) -> bool: return _game.loadout.step(id) == 0),
			"%s goes back to level 1 and the Nighthawk without gear" % how)


## A fresh run with no drones, no shots and no input held.
func _reset_run() -> void:
	_release_all()
	Input.action_release("fire")
	Input.action_release("restart")
	Input.action_release("roll")
	_joystick.release()
	_fire_button.release()
	_game.career = Career.new()  # nothing bought or owned, and nothing on disk
	_game.encounters = Encounters.new()
	_game.challenge_times = ChallengeTimes.new()
	_game.attempts.clear()
	_game.set_spawning(false)
	_game.restart()
	await _ticks(1)


func _reset_player() -> void:
	_release_all()
	_joystick.release()
	_player.place(Vector3.ZERO)
	await _ticks(1)


func _release_all() -> void:
	for action: String in DIRECTIONS:
		Input.action_release(action)


## Delivers a screen touch event exactly as a finger would, at `position` in view
## units. Fingers report window pixels, which the window scales to the 720x1280 view.
func _touch_event(index: int, position: Vector2, pressed: bool, canceled := false) -> void:
	var touch := InputEventScreenTouch.new()
	touch.index = index
	touch.position = _to_window(position)
	touch.pressed = pressed
	touch.canceled = canceled
	Input.parse_input_event(touch)


## Delivers a finger drag with the same index as an earlier touch.
func _drag_event(index: int, position: Vector2) -> void:
	var drag := InputEventScreenDrag.new()
	drag.index = index
	drag.position = _to_window(position)
	Input.parse_input_event(drag)


## Window pixels for a point in view units, whatever the window size.
func _to_window(view_position: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * view_position


## A thumb that steers: it lands on the stick's home and slides to `at` (view
## units), the way a player steers. Landing alone never moves the jet (#57).
## Await _settle() after it, as after _touch_event().
func _stick_press(index: int, at: Vector2) -> void:
	_touch_event(index, _joystick.base_centre(), true)
	await _settle()
	_drag_event(index, at)


## Lets the engine deliver the events parsed just now.
func _settle() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().physics_frame


func _player_position() -> Vector2:
	return Vector2(_player.position.x, _player.position.y)


## The airframe's one mesh, or null when it has none or several.
func _airframe() -> MeshInstance3D:
	var airframe: Node3D = _player.get_node("BankPivot/ModelMount/NighthawkVisual/Airframe")
	var parts := airframe.find_children("*", "MeshInstance3D", true, false)
	return parts[0] if parts.size() == 1 else null


## The vertices of the surfaces painted with the material file `file_name`, in player space.
func _surface_points(part: MeshInstance3D, file_name: String) -> PackedVector3Array:
	var to_player := _player.global_transform.affine_inverse() * part.global_transform
	var points: PackedVector3Array = []
	for surface in part.mesh.get_surface_count():
		var material := part.get_active_material(surface)
		if material and material.resource_path.get_file() == file_name:
			var vertices: PackedVector3Array = part.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			for vertex in vertices:
				points.append(to_player * vertex)
	return points


## The average of `points`, or the origin for none.
func _centre(points: PackedVector3Array) -> Vector3:
	var total := Vector3.ZERO
	for point in points:
		total += point
	return total / maxf(points.size(), 1.0)


## The direction, seen from the camera, in which the points are spread out most.
func _long_axis(points: PackedVector3Array) -> Vector2:
	var middle := _centre(points)
	var along_x := 0.0
	var along_y := 0.0
	var together := 0.0
	for point in points:
		var off := point - middle
		along_x += off.x * off.x
		along_y += off.y * off.y
		together += off.x * off.y
	return Vector2.from_angle(atan2(2.0 * together, along_x - along_y) / 2.0)


func _ticks(count: int) -> void:
	for tick in count:
		await get_tree().physics_frame


func _expect_binding(
		action: String, letter: Key, arrow: Key, button: JoyButton, axis: JoyAxis,
		axis_value: float) -> void:
	for code: Key in [letter, arrow]:
		var key := InputEventKey.new()
		key.physical_keycode = code
		_expect(key.is_action(action), "%s is bound to %s" % [action, OS.get_keycode_string(code)])
	var pad := InputEventJoypadButton.new()
	pad.button_index = button
	_expect(pad.is_action(action), "%s is bound to the D-pad" % action)
	var stick := InputEventJoypadMotion.new()
	stick.axis = axis
	stick.axis_value = axis_value
	_expect(stick.is_action(action), "%s is bound to the left stick" % action)


func _expect_near(actual: Vector3, expected: Vector3, label: String) -> void:
	_expect(actual.distance_to(expected) < TOLERANCE,
			"%s: expected %s, got %s" % [label, expected, actual])


func _expect(passed: bool, label: String) -> void:
	_checks += 1
	if not passed:
		_failures.append(label)


func _on_timeout() -> void:
	_failures.append("timed out after %d seconds" % TIMEOUT_SECONDS)
	_finish()


func _finish() -> void:
	if _finished:
		return
	_finished = true
	OS.remove_logger(_errors)
	for message in _errors.messages:
		_failures.append("error logged: %s" % message)
	for failure in _failures:
		print("  FAIL: %s" % failure)
	print("SELFTEST %d checks, %d failed -> %s" % [
			_checks, _failures.size(), "FAIL" if _failures else "PASS"])
	# Quitting in a browser only shuts the engine down, which prints its own messages.
	if not OS.has_feature("web"):
		# The audio server lets go of a stopped voice on its next mix; give it that before quitting.
		_main.get_node("SoundFx").stop_all()
		await get_tree().create_timer(0.2, true, false, true).timeout
		get_tree().quit(1 if _failures else 0)
