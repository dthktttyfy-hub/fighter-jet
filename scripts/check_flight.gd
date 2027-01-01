class_name CheckFlight
extends RefCounted
## Self-test checks for the jet itself: the view, the plane's model and exhaust glow,
## keys and gamepad, movement, the edges of the field, banking, and the clouds behind it.
## self_test.gd is the runner; see check_sides.gd.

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
const WINGSPANS := {"nighthawk": 1.6, "raptor": 1.6, "spirit": 2.0, "sr71": 1.32, "kestrel": 1.55, "dart": 1.2, "bastion": 2.1}
const DIRECTIONS := {
	"move_left": Vector2.LEFT,
	"move_right": Vector2.RIGHT,
	# Screen directions in a world where +Y is up.
	"move_up": Vector2(0.0, 1.0),
	"move_down": Vector2(0.0, -1.0),
}

var _t: Node
var _main: Node3D
var _camera: Camera3D
var _player: Player
var _bank_pivot: Node3D


func _init(runner: Node) -> void:
	_t = runner
	_main = runner._main
	_camera = runner._camera
	_player = runner._player
	_bank_pivot = runner._bank_pivot


func check_view() -> void:
	var window := _t.get_window()
	var original_size := window.size
	for size: Vector2i in [original_size, Vector2i(900, 400), Vector2i(300, 800)]:
		window.size = size
		await _t.get_tree().process_frame
		await _t.get_tree().process_frame
		var pixels := _t.get_viewport().get_visible_rect().size
		var low := _camera.project_position(Vector2(0.0, pixels.y), _camera.position.z)
		var high := _camera.project_position(Vector2(pixels.x, 0.0), _camera.position.z)
		_expect_near(low, Vector3(-5.625, -10.0, 0.0), "view corner at window %s" % size)
		_expect_near(high, Vector3(5.625, 10.0, 0.0), "view corner at window %s" % size)
	window.size = original_size
	await _t.get_tree().process_frame


func check_player_setup() -> void:
	var shape: SphereShape3D = _player.get_node("CollisionShape3D").shape
	_t._expect(is_equal_approx(shape.radius, 0.22), "hitbox radius is 0.22")
	_t._expect(_player.collision_layer == 1, "player is on collision layer 1")
	_t._expect(_player.collision_mask == 0,
			"player detects nothing itself; the Game checks its hits")

	var mount: Node3D = _player.get_node("BankPivot/ModelMount")
	_expect_near(mount.global_basis * Vector3.BACK, Vector3.UP, "model nose points up screen")
	_expect_near(mount.global_basis * Vector3.UP, Vector3.BACK, "model top faces the camera")

	check_model(Planes.NIGHTHAWK)


## The model of a plane: one light mesh about as wide as the Nighthawk, nose up and
## canopy to the camera. Every plane goes through this (check_hangar.gd).
func check_model(id: String) -> void:
	_player.show_plane(id)
	var airframe: Node3D = _player.get_node("BankPivot/ModelMount/NighthawkVisual/Airframe")
	var parts := airframe.find_children("*", "MeshInstance3D", true, false)
	_t._expect(parts.size() == 1, "the airframe is one mesh (got %d)" % parts.size())
	if parts.is_empty():
		return
	var part: MeshInstance3D = parts[0]
	var to_player := _player.global_transform.affine_inverse() * part.global_transform
	var bounds := to_player * part.get_aabb()
	var wingspan: float = WINGSPANS[id]
	_t._expect(absf(bounds.size.x - wingspan) < 0.01, "the %s is %.1f wide (got %.3f)" % [id, wingspan, bounds.size.x])
	_t._expect(absf(bounds.get_center().x) < 0.01, "model is centred on the jet")
	# A model that brings its own rotation would be turned twice and show its tail.
	_t._expect(bounds.size.z < bounds.size.y, "model lies flat, seen from above")
	# With the jet at the bottom edge of the playfield, the tail must still show.
	_t._expect(LOW.y + bounds.position.y >= -VIEW_HALF_HEIGHT,
			"tail stays on screen at the bottom edge (reaches %.2f)" % (LOW.y + bounds.position.y))
	_t._expect(HIGH.y + bounds.end.y <= VIEW_HALF_HEIGHT, "nose stays on screen at the top edge")

	var mesh := part.mesh
	_t._expect(mesh.get_surface_count() == 3,
			"airframe has paint, glazing and exhaust surfaces (got %d)" % mesh.get_surface_count())
	var triangles := 0
	var nose := Vector3(0.0, -INF, 0.0)
	for surface in mesh.get_surface_count():
		var material := part.get_active_material(surface) as StandardMaterial3D
		_t._expect(material != null and material.vertex_color_use_as_albedo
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
	_t._expect(triangles <= MAX_TRIANGLES, "airframe is within %d triangles (got %d)" % [
			MAX_TRIANGLES, triangles])
	# The probes on the nose are the foremost points, on the centre line.
	_t._expect(absf(nose.x) < 0.05, "the foremost point is the centred nose (got %s)" % nose)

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
	_t._expect(above > 0.02, "the canopy is on the side facing the camera (%.3f above the middle)" % above)
	_t._expect(canopy.y > middle.y + 0.2 and absf(canopy.x) < 0.02,
			"the canopy is forward, on the centre line (got %s)" % canopy)


func check_exhaust_glow() -> void:
	var glow: ExhaustGlow = _player.get_node("BankPivot/ModelMount/NighthawkVisual/ExhaustGlow")
	var part := airframe()
	var exhaust: PackedVector3Array = _surface_points(part, "nighthawk_exhaust.tres") if part else PackedVector3Array()
	for halo_name: String in ["HaloLeft", "HaloRight"]:
		var halo: MeshInstance3D = glow.get_node(halo_name)
		var at := _player.to_local(halo.global_position)
		_t._expect(at.y < -0.1, "%s sits behind the middle of the jet (y %.2f)" % [halo_name, at.y])
		# Each halo covers its own slot: the exhaust points on its side of the jet.
		var side := 1.0 if halo_name == "HaloRight" else -1.0
		var slot: PackedVector3Array = []
		for point in exhaust:
			if point.x * side > 0.0:
				slot.append(point)
		var slot_middle := _centre(slot)
		var gap := Vector2(at.x - slot_middle.x, at.y - slot_middle.y).length()
		_t._expect(not slot.is_empty() and gap < 0.06,
				"%s sits on its own exhaust slot (%.3f away)" % [halo_name, gap])
		# The halo's long side runs along the slot, from its inner to its outer end.
		var along := _long_axis(slot)
		var halo_long := _player.global_basis.inverse() * halo.global_basis.x
		_t._expect(absf(Vector2(halo_long.x, halo_long.y).normalized().dot(along)) > 0.95,
				"%s lies along its slot" % halo_name)
		_t._expect(halo.global_basis.y.normalized().dot(Vector3.BACK) > 0.99,
				"%s faces the camera" % halo_name)
		_t._expect(halo.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
				"%s casts no shadow" % halo_name)
	var material := (glow.get_node("HaloLeft") as MeshInstance3D).material_override \
			as StandardMaterial3D
	_t._expect(material.blend_mode == BaseMaterial3D.BLEND_MODE_ADD, "the glow adds light")
	_t._expect(material.albedo_color.r > material.albedo_color.g
			and material.albedo_color.g > material.albedo_color.b, "the glow is amber")
	_t._expect(_main.find_children("*", "OmniLight3D", true, false).is_empty()
			and _main.find_children("*", "SpotLight3D", true, false).is_empty(),
			"the scene keeps to one directional light")

	var lowest := 1.0
	var highest := 0.0
	for step in 200:
		glow.advance(0.05)
		lowest = minf(lowest, glow.level())
		highest = maxf(highest, glow.level())
	_t._expect(highest - lowest > 0.02, "the glow flickers (%.2f to %.2f)" % [lowest, highest])
	_t._expect(lowest > 0.2 and highest < 0.8, "the glow stays subtle (%.2f to %.2f)" % [
			lowest, highest])


func check_controls() -> void:
	_expect_binding("move_left", KEY_A, KEY_LEFT, JOY_BUTTON_DPAD_LEFT, JOY_AXIS_LEFT_X, -1.0)
	_expect_binding("move_right", KEY_D, KEY_RIGHT, JOY_BUTTON_DPAD_RIGHT, JOY_AXIS_LEFT_X, 1.0)
	_expect_binding("move_up", KEY_W, KEY_UP, JOY_BUTTON_DPAD_UP, JOY_AXIS_LEFT_Y, -1.0)
	_expect_binding("move_down", KEY_S, KEY_DOWN, JOY_BUTTON_DPAD_DOWN, JOY_AXIS_LEFT_Y, 1.0)


func check_movement() -> void:
	for action: String in DIRECTIONS:
		var direction: Vector2 = DIRECTIONS[action]
		await _t._reset_player()
		Input.action_press(action)
		await _t._ticks(10)
		var start: Vector2 = _t._player_position()
		await _t._ticks(10)
		var travelled: Vector2 = _t._player_position() - start
		Input.action_release(action)
		var expected := direction * 9.0 * 10.0 / Engine.physics_ticks_per_second
		_t._expect(travelled.distance_to(expected) < TOLERANCE,
				"%s travels %s in 10 ticks (got %s)" % [action, expected, travelled])
		await _t._ticks(10)
		var stopped: Vector2 = _t._player_position()
		await _t._ticks(5)
		_t._expect(_t._player_position() == stopped, "%s stops after release" % action)


func check_diagonal() -> void:
	await _t._reset_player()
	Input.action_press("move_right")
	Input.action_press("move_up")
	await _t._ticks(10)
	_t._expect(absf(_player.velocity.length() - 9.0) < TOLERANCE,
			"diagonal speed is 9 (got %.3f)" % _player.velocity.length())
	_t._release_all()


func check_bounds() -> void:
	var low := LOW
	var high := HIGH
	for horizontal: String in ["move_left", "move_right"]:
		for vertical: String in ["move_down", "move_up"]:
			await _t._reset_player()
			Input.action_press(horizontal)
			Input.action_press(vertical)
			var stayed_inside := true
			for tick in CROSSING_TICKS:
				await _t._ticks(1)
				var at: Vector2 = _t._player_position()
				if at != at.clamp(low, high):
					stayed_inside = false
			var corner := Vector2(
					low.x if horizontal == "move_left" else high.x,
					low.y if vertical == "move_down" else high.y)
			var label := "%s + %s" % [horizontal, vertical]
			_t._expect(stayed_inside, "%s stays inside the playfield" % label)
			_t._expect(_t._player_position().distance_to(corner) < TOLERANCE,
					"%s reaches corner %s (got %s)" % [label, corner, _t._player_position()])
			_t._release_all()

	# At the right edge the jet must turn back on the very next tick.
	await _t._reset_player()
	Input.action_press("move_right")
	await _t._ticks(CROSSING_TICKS)
	_t._release_all()
	Input.action_press("move_left")
	await _t._ticks(2)
	_t._expect(_t._player_position().x < high.x, "jet leaves the edge at once")
	_t._release_all()


func check_banking() -> void:
	for action: String in ["move_left", "move_right"]:
		await _t._reset_player()
		Input.action_press(action)
		await _t._ticks(20)
		# Away from the camera is -Z, so a dropped wingtip has a negative z.
		var right_wing := _bank_pivot.global_basis * Vector3.RIGHT
		var dropped := -right_wing.z if action == "move_right" else right_wing.z
		_t._expect(dropped > 0.55, "%s drops the wing on that side (got %.3f)" % [action, dropped])
		_t._expect(dropped < sin(Player.MAX_BANK) + 0.001, "%s does not over-bank (got %.3f)" % [action, dropped])
		_t._release_all()
		await _t._ticks(60)
		_t._expect(absf(_bank_pivot.rotation.y) < 0.01, "jet levels out after %s" % action)


func check_clouds() -> void:
	_check_cloud_layer("CloudFar", -20.0, 1.0)
	_check_cloud_layer("CloudNear", -10.0, 2.5)


func _check_cloud_layer(node_name: String, depth: float, speed: float) -> void:
	var layer: CloudLayer = _main.get_node(node_name)
	_t._expect(is_equal_approx(layer.position.z, depth), "%s is at z %s" % [node_name, depth])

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
			_t._expect(false, "%s drifts down at %s units/s (moved %.4f)" % [node_name, speed, moved])
			return
		if layer.position.y + sheet.size.y / 2.0 < 10.0 - TOLERANCE \
				or layer.position.y - sheet.size.y / 2.0 > -10.0 + TOLERANCE:
			covered = false
	_t._expect(wraps >= 1, "%s repeats" % node_name)
	_t._expect(covered and sheet.size.x > 11.25, "%s always fills the view" % node_name)

	var start := layer.position.y
	layer._process(0.01)
	_t._expect(layer.position.y != start, "%s scrolls on its own" % node_name)


## The airframe's one mesh, or null when it has none or several.
func airframe() -> MeshInstance3D:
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


func _expect_binding(
		action: String, letter: Key, arrow: Key, button: JoyButton, axis: JoyAxis,
		axis_value: float) -> void:
	for code: Key in [letter, arrow]:
		var key := InputEventKey.new()
		key.physical_keycode = code
		_t._expect(key.is_action(action), "%s is bound to %s" % [action, OS.get_keycode_string(code)])
	var pad := InputEventJoypadButton.new()
	pad.button_index = button
	_t._expect(pad.is_action(action), "%s is bound to the D-pad" % action)
	var stick := InputEventJoypadMotion.new()
	stick.axis = axis
	stick.axis_value = axis_value
	_t._expect(stick.is_action(action), "%s is bound to the left stick" % action)


func _expect_near(actual: Vector3, expected: Vector3, label: String) -> void:
	_t._expect(actual.distance_to(expected) < TOLERANCE,
			"%s: expected %s, got %s" % [label, expected, actual])
