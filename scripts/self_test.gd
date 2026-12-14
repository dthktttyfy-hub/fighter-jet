extends Node
## Debug only: flies the real game scene with simulated input and checks the result.
##
## Prints one "SELFTEST ... -> PASS" line and exits with 0, or lists every failure
## and exits with 1. In a browser it only prints, because a page has no exit code
## (tools/web_check.cjs reads the line). Any engine or script error during the run
## also counts as a failure. To add a check, write a _check_* function and call it
## from _run().

## Generous: a browser without a graphics card runs the test at about half speed.
const TIMEOUT_SECONDS := 300.0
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

## Touch layout and safe-area expectations, in viewport units. See the layout
## image in docs/art/touch-layout.png.
const TOUCH_EDGE_CLEARANCE := 24.0
const TOUCH_ZONE_MIN_RADIUS := 160.0
## Touch presses aim this far from the stick centre: beyond any sane travel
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
	await _check_spawner()
	_check_clouds()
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

	var airframe: Node3D = mount.get_node("NighthawkVisual/Airframe")
	var parts := airframe.find_children("*", "MeshInstance3D", true, false)
	_expect(parts.size() == 1, "the airframe is one mesh (got %d)" % parts.size())
	if parts.is_empty():
		return
	var part: MeshInstance3D = parts[0]
	var to_player := _player.global_transform.affine_inverse() * part.global_transform
	var bounds := to_player * part.get_aabb()
	_expect(absf(bounds.size.x - 1.6) < 0.01, "wingspan is 1.6 (got %.3f)" % bounds.size.x)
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

	# The bounds look the same for a jet flying upside down, so check where the canopy is.
	var canopy := _centre(_surface_points(part, "nighthawk_glazing.tres"))
	var middle := bounds.get_center()
	_expect(canopy.z > middle.z + 0.02,
			"the canopy is on the side facing the camera (%.3f above the middle)" % (canopy.z - middle.z))
	_expect(canopy.y > middle.y + 0.2 and absf(canopy.x) < 0.02,
			"the canopy is forward, on the centre line (got %s)" % canopy)


func _check_exhaust_glow() -> void:
	var glow: ExhaustGlow = _player.get_node("BankPivot/ModelMount/NighthawkVisual/ExhaustGlow")
	var airframe := _airframe()
	var exhaust: PackedVector3Array = _surface_points(airframe, "nighthawk_exhaust.tres") if airframe else PackedVector3Array()
	for halo_name: String in ["HaloLeft", "HaloRight"]:
		var halo: MeshInstance3D = glow.get_node(halo_name)
		var at := _player.to_local(halo.global_position)
		_expect(at.y < -0.5, "%s sits behind the jet (y %.2f)" % [halo_name, at.y])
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
		_touch_event(0, at, true)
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
	_touch_event(0, gentle, true)
	await _settle()
	await _ticks(10)
	var before := _player_position()
	await _ticks(10)
	var moved := _player_position() - before
	_touch_event(0, gentle, false)
	var slowed := 9.0 * (0.6 - 0.2) / (1.0 - 0.2)
	_expect(absf(moved.x - slowed * 10.0 / Engine.physics_ticks_per_second) < TOLERANCE,
			"a 60%% push moves at %.1f units/s (moved %.4f)" % [slowed, moved.x])
	_expect(absf(moved.y) < TOLERANCE, "a 60%% push stays on its axis")
	await _ticks(10)

	# A thumb resting near the centre is ignored.
	var resting := centre + Vector2.RIGHT * TouchJoystick.TRAVEL_RADIUS * 0.1
	await _reset_player()
	_touch_event(0, resting, true)
	await _settle()
	await _ticks(5)
	_expect(_joystick.move_vector == Vector2.ZERO, "a touch inside the deadzone steers nothing")
	_expect(_player_position() == Vector2.ZERO, "the jet stays put inside the deadzone")
	_touch_event(0, resting, false)
	await _settle()


func _check_touch_release_and_cancel() -> void:
	var centre := _joystick.base_centre()
	var up := centre + Vector2.UP * TOUCH_TEST_REACH

	# The system may cancel a touch (a call, a gesture): it must let go at once.
	await _reset_player()
	_touch_event(0, up, true)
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
	_touch_event(0, up, true)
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
	_touch_event(0, right, true)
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
	_touch_event(2, up, true)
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
	_expect(_hud.score_text() == "SCORE 0", "the score starts at 0 (%s)" % _hud.score_text())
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
	var shots := _game.active_shots()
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
		most = maxi(most, _game.active_shots().size())
	var volleys := _game.shots_fired / 2
	_expect(volleys >= 31 and volleys <= 33, "holding fire gives 8 volleys a second (%d in 4 s)" % volleys)
	_expect(most <= _game.shot_pool_size(), "shots stay within the pool (most %d)" % most)
	_expect(_game.get_child_count() == nodes, "firing creates no new nodes")
	Input.action_release("fire")
	var fired := _game.shots_fired
	await _ticks(60)
	_expect(_game.shots_fired == fired, "releasing fire stops the guns")
	_expect(_game.active_shots().is_empty(), "shots are recycled after leaving the top")


func _check_kills() -> void:
	# A drone straight ahead dies to one volley; both shots reach it in the same
	# tick, and it still scores only once.
	await _reset_run()
	var ahead := _player_position() + Vector2(0.0, 6.0)
	_game.spawn_drone(ahead)
	Input.action_press("fire")
	await _ticks(1)
	Input.action_release("fire")
	var burst_shown := false
	for tick in 30:
		await _ticks(1)
		if _game.kills > 0 and not burst_shown:
			burst_shown = _game.active_bursts() > 0
	_expect(burst_shown, "a kill shows a burst")
	_expect(_game.active_bursts() == 0, "the burst fades")
	_expect(_game.score == 10, "one kill scores 10 (got %d)" % _game.score)
	_expect(_game.kills == 1, "a double hit counts one kill (got %d)" % _game.kills)
	_expect(_game.active_drones().is_empty(), "the hit drone is gone")
	_expect(_hud.score_text() == "SCORE 10", "the score shows the kill (%s)" % _hud.score_text())
	_expect(_game.lives == 3, "a kill costs no life")

	# Shots that pass beside a drone do nothing.
	await _reset_run()
	_game.spawn_drone(_player_position() + Vector2(3.0, 6.0))
	Input.action_press("fire")
	await _ticks(1)
	Input.action_release("fire")
	await _ticks(30)
	_expect(_game.score == 0, "a miss scores nothing")
	_expect(_game.active_drones().size() == 1, "a missed drone flies on")

	# Steering while firing aims: the jet slides under a drone and kills it.
	await _reset_run()
	_game.spawn_drone(_player_position() + Vector2(2.5, 9.0))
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
	_game.spawn_drone(Vector2(4.0, -9.5))
	await _ticks(30)
	_expect(_game.active_drones().is_empty(), "a drone that gets past leaves the screen")
	_expect(_game.lives == 3 and _game.score == 0, "an escaped drone costs and scores nothing")


func _check_contact_and_protection() -> void:
	await _reset_run()
	_game.spawn_drone(_player_position() + Vector2(0.0, 1.0))
	await _ticks(5)
	_expect(_game.lives == 2, "flying into a drone costs a life (lives %d)" % _game.lives)
	_expect(_game.score == 0, "a collision scores nothing")
	_expect(_game.active_drones().is_empty(), "the drone breaks up on contact")
	_expect(_game.is_protected(), "a hit gives brief protection")
	_expect(_hud.lives_text() == "LIVES 2", "the lives show the hit (%s)" % _hud.lives_text())
	_expect(_hud.hit_glow() > 0.0, "a hit tints the screen edges")

	# While protected the jet blinks and drones pass through it.
	var hidden_ticks := 0
	_game.spawn_drone(_player_position() + Vector2(0.0, 1.0))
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
	_game.spawn_drone(_player_position() + Vector2(0.0, 1.0))
	await _ticks(5)
	_expect(_game.lives == 1, "after protection a hit costs a life again")


func _check_game_over_and_restart() -> void:
	await _reset_run()
	await _lose_all_lives()
	_expect(_game.state == Game.State.GAME_OVER, "the run ends after the last life")
	_expect(not _player.visible, "the jet is gone at game over")
	_expect(_hud.is_game_over_shown(), "the game-over panel shows")
	_expect("SCORE 0" in _hud.game_over_text() and "BEST" in _hud.game_over_text(),
			"the panel shows the score and best (%s)" % _hud.game_over_text())

	# Nothing flies, fires or spawns after game over.
	var at := _player_position()
	var fired := _game.shots_fired
	Input.action_press("move_right")
	Input.action_press("fire")
	_game.set_spawning(true)
	await _ticks(10)
	_expect(_player_position() == at, "the jet does not move at game over")
	_expect(_game.shots_fired == fired, "the guns do not fire at game over")
	_expect(_game.state == Game.State.GAME_OVER, "fire held through the end does not restart")
	_release_all()
	Input.action_release("fire")
	await _ticks(60)
	_expect(_game.active_drones().is_empty(), "no drones spawn at game over")

	# A fresh fire press restarts once the short lockout is over.
	_expect(_game.restart_unlocked(), "fire unlocks after a moment")
	_game.spawn_drone(Vector2(0.0, 5.0))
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
	_touch_event(0, stick + Vector2.RIGHT * TOUCH_TEST_REACH, true)
	_touch_event(1, button, true)
	await _settle()
	await _ticks(10)
	_expect(_joystick.is_active() and _fire_button.is_held(), "steering and firing at once")
	_expect(_player_position().x > home.x + 1.0, "the jet steers while firing")
	_expect(_game.shots_fired >= 4, "the guns fire while steering (%d)" % _game.shots_fired)

	# Lifting the fire finger stops the guns; the stick keeps steering.
	_touch_event(1, button, false)
	await _settle()
	var fired := _game.shots_fired
	await _ticks(20)
	_expect(not _fire_button.is_held() and _game.shots_fired == fired, "lifting the finger stops firing")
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
	var drone := _game.spawn_drone(Vector2(0.0, 5.0))
	var box := AABB()
	var meshes := 0
	var emissive := false
	var stack: Array[Node] = [drone]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		stack.append_array(node.get_children())
		if node is MeshInstance3D and node.mesh != null:
			var to_drone: Transform3D = drone.global_transform.affine_inverse() * node.global_transform
			var part: AABB = to_drone * node.mesh.get_aabb()
			box = part if meshes == 0 else box.merge(part)
			meshes += 1
			for s in node.mesh.get_surface_count():
				var material := node.mesh.surface_get_material(s) as BaseMaterial3D
				emissive = emissive or (material != null and material.emission_enabled)
	_expect(meshes >= 1, "a drone is built from the Vesper Scout model (%d meshes)" % meshes)
	_expect(emissive, "the scout's eye glows")
	# Seen from above: wider than it is long, thin, and inside the old placeholder's footprint.
	_expect(box.size.x <= 1.3 + TOLERANCE and box.size.y <= 1.1 + TOLERANCE,
			"the scout fits the 1.3 x 1.1 footprint (%.2f x %.2f)" % [box.size.x, box.size.y])
	_expect(box.size.x > 0.9 and box.size.y > 0.7, "the scout is not shrunken (%.2f x %.2f)" % [box.size.x, box.size.y])
	_expect(box.size.z < 0.5, "the scout is thin seen from above (%.2f)" % box.size.z)
	_expect(drone.get_child_count() == 1, "a drone has only its ship as a child")
	await _reset_run()


func _check_spawner() -> void:
	_expect(is_equal_approx(Game.spawn_interval(0.0), 1.0), "drones come every 1 s at first")
	_expect(is_equal_approx(Game.spawn_interval(30.0), 0.725), "drones come faster over time")
	_expect(is_equal_approx(Game.spawn_interval(600.0), 0.45), "drones never come faster than 0.45 s")

	# At the fastest rate, the drones stay within the pool and creates no nodes.
	await _reset_run()
	var nodes := _game.get_child_count()
	_game.rng.seed = 7
	_game.lives = 1000
	_game.run_time = 600.0
	_game.set_spawning(true)
	var most := 0
	var inside := true
	var seen := 0
	for tick in 6 * Engine.physics_ticks_per_second:
		await _ticks(1)
		var drones := _game.active_drones()
		most = maxi(most, drones.size())
		for drone in drones:
			if absf(drone.position.x) > Game.SPAWN_X_RANGE + TOLERANCE:
				inside = false
		seen = maxi(seen, _game.kills + drones.size())
	_game.set_spawning(false)
	_expect(most >= 4, "drones keep coming (most at once %d)" % most)
	_expect(most <= _game.drone_pool_size(), "drones stay within the pool (most %d)" % most)
	_expect(inside, "drones enter across the reachable width only")
	_expect(_game.get_child_count() == nodes, "spawning creates no new nodes")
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
		_game.spawn_drone(_player_position() + Vector2(0.0, 1.0))
		await _ticks(5)


func _expect_fresh_run(how: String) -> void:
	_expect(_game.score == 0 and _game.lives == Game.START_LIVES and _game.kills == 0,
			"%s starts a fresh run (score %d, lives %d)" % [how, _game.score, _game.lives])
	_expect(_game.active_drones().is_empty(), "%s clears the drones" % how)
	_expect(_player.visible and _player_position().is_equal_approx(Vector2(0.0, -6.0)),
			"%s brings the jet back home" % how)
	_expect(not _hud.is_game_over_shown(), "%s hides the game-over panel" % how)
	_expect(_hud.score_text() == "SCORE 0" and _hud.lives_text() == "LIVES 3",
			"%s resets the score and lives display" % how)


## A fresh run with no drones, no shots and no input held.
func _reset_run() -> void:
	_release_all()
	Input.action_release("fire")
	Input.action_release("restart")
	_joystick.release()
	_fire_button.release()
	_game.set_spawning(false)
	_game.restart()
	await _ticks(1)


func _reset_player() -> void:
	_release_all()
	_joystick.release()
	_player.position = Vector3.ZERO
	_player.velocity = Vector2.ZERO
	_bank_pivot.rotation = Vector3.ZERO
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


## The direction, seen from the camera, between the two points furthest apart.
func _long_axis(points: PackedVector3Array) -> Vector2:
	var longest := Vector2.ZERO
	for a in points:
		for b in points:
			var between := Vector2(b.x - a.x, b.y - a.y)
			if between.length_squared() > longest.length_squared():
				longest = between
	return longest.normalized()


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
		get_tree().quit(1 if _failures else 0)
