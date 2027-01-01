class_name Player
extends Area3D
## The player's jet: direct movement inside fixed bounds, a cosmetic bank, the
## barrel roll and the model of the plane that is flown.
##
## It knows nothing about levels, upgrades or lives. Game hands it its numbers
## (configure()) and asks whether it is rolling before it counts a hit.

## A barrel roll started.
signal rolled

## Top speed in units per second, without upgrades.
const SPEED := 9.0
## Seconds to top speed from rest: weighty, but never sluggish.
const TIME_TO_SPEED := 0.05
## Roll at full sideways speed, in radians.
const MAX_BANK := 0.70
## How quickly the roll follows the movement. Higher is snappier.
const BANK_RESPONSE := 10.0
## The barrel roll (#47): one full turn in this many seconds. Nothing hits the jet
## while it turns.
const ROLL_TIME := 0.5
## How much faster the jet can fly during a roll. The player still steers.
const ROLL_BOOST := 1.5
## Seconds from the start of a roll until the next one, without upgrades.
const ROLL_WAIT := 3.0

var velocity := Vector2.ZERO
## What this jet can do, from its plane and upgrades; see configure().
var top_speed := SPEED
var roll_wait := ROLL_WAIT

## The lean into a turn; the barrel roll turns on top of it.
var _bank_angle := 0.0
var _roll_left := 0.0
var _roll_wait_left := 0.0
## 1.0 rolls to the right, -1.0 to the left.
var _roll_side := 1.0
var _touch: TouchJoystick
var _roll_button: RollButton
## --stick-probe (?stick-probe on the web page): one "STICK ..." line every tick, so a
## browser check can follow a touch through to the jet (tools/stick_check.cjs).
var _probe := false
var _meshes: Dictionary[String, Mesh] = {}

@onready var _bank_pivot: Node3D = $BankPivot
@onready var _visual: Node3D = $BankPivot/ModelMount/NighthawkVisual
@onready var _airframe := _find_mesh(_visual.get_node("Airframe"))


func _ready() -> void:
	_probe = OS.get_cmdline_user_args().has("--stick-probe")
	# Every model is read once, at the start, so a change of plane loads nothing.
	for id in Planes.ids():
		var scene: Node = (load(Planes.TABLE[id]["mesh"]) as PackedScene).instantiate()
		_meshes[id] = _find_mesh(scene).mesh
		scene.free()


func _physics_process(delta: float) -> void:
	_roll_left = maxf(_roll_left - delta, 0.0)
	_roll_wait_left = maxf(_roll_wait_left - delta, 0.0)
	var direction := _movement_direction()
	if _roll_asked():
		roll(direction.x)
	var speed := top_speed * (ROLL_BOOST if is_rolling() else 1.0)
	velocity = velocity.move_toward(direction * speed, speed / TIME_TO_SPEED * delta)
	_move(delta)
	_bank(delta)
	if _probe:
		print("STICK f=%d held=%d mv=%.4f,%.4f v=%.4f,%.4f p=%.4f,%.4f top=%.2f" % [
				Engine.get_physics_frames(), int(_touch != null and _touch.is_active()),
				direction.x, direction.y, velocity.x, velocity.y, position.x, position.y,
				top_speed])


## Takes the jet's numbers: units a second, and seconds from roll to roll.
func configure(speed: float, seconds_between_rolls: float) -> void:
	top_speed = speed
	roll_wait = seconds_between_rolls


## Shows another plane: its model on the same mesh node, and its exhaust glow.
func show_plane(id: String) -> void:
	if not _meshes.has(id):
		# A Storm Run loaner (#81): built in code the first time, and kept.
		_meshes[id] = LoanerArt.mesh(id)
	_airframe.mesh = _meshes[id]
	var stats := Planes.stats(id)
	var at: Vector3 = stats["exhaust_at"]
	var turn: float = stats["exhaust_turn"]
	# The model faces the camera, so its left is on the positive side.
	_place_exhaust("HaloLeft", at, turn)
	_place_exhaust("HaloRight", Vector3(-at.x, at.y, at.z), -turn)


## The box round the jet's airframe in the world, as it stands now. The checks project it
## to the screen to see what the jet covers (#83).
func airframe_box() -> AABB:
	return _airframe.global_transform * _airframe.get_aabb()


## Puts the jet somewhere at rest and level, ready to roll, `size` times as large
## as it flies (the hangar shows it larger).
func place(at: Vector3, size := 1.0) -> void:
	position = at
	velocity = Vector2.ZERO
	_bank_angle = 0.0
	_roll_left = 0.0
	_roll_wait_left = 0.0
	_roll_asked()  # a press on the touch button from before is forgotten
	_bank_pivot.rotation = Vector3.ZERO
	_bank_pivot.scale = Vector3.ONE * size
	visible = true
	reset_physics_interpolation()


## Turns the parked jet round its length, for the hangar to show off a plane.
func turn(angle: float) -> void:
	_bank_pivot.rotation.y = angle


## Starts a barrel roll towards `side` (its sign; 0 rolls to the right). False when
## the last one is too short ago.
func roll(side: float) -> bool:
	if _roll_wait_left > 0.0:
		return false
	_roll_side = -1.0 if side < 0.0 else 1.0
	_roll_left = ROLL_TIME
	_roll_wait_left = roll_wait
	rolled.emit()
	return true


func is_rolling() -> bool:
	return _roll_left > 0.0


## From 0 (a roll just started) to 1 (ready for the next one).
func roll_readiness() -> float:
	return 1.0 - _roll_wait_left / roll_wait


func _roll_asked() -> bool:
	if _roll_button == null or not is_instance_valid(_roll_button):
		_roll_button = get_tree().get_first_node_in_group("roll_button") as RollButton
	# Both are asked every tick, so a press on the button is never kept for later.
	var touched := _roll_button != null and _roll_button.take_press()
	return Input.is_action_just_pressed("roll") or touched


## The touch stick wins while a finger holds it; otherwise the keyboard or gamepad.
func _movement_direction() -> Vector2:
	if _touch == null or not is_instance_valid(_touch):
		# The stick may not be in the tree yet on the first frame, or at all when
		# the player scene runs on its own.
		_touch = get_tree().get_first_node_in_group("touch_joystick") as TouchJoystick
	if _touch != null and _touch.is_active():
		return _touch.move_vector
	# +Y is up in the 3D world, so "down" is the negative direction here. This is
	# the reverse of the usual 2D order.
	return Input.get_vector("move_left", "move_right", "move_down", "move_up")


func _move(delta: float) -> void:
	var bounds := Playfield.PLAYER_BOUNDS
	var target := Vector2(position.x, position.y) + velocity * delta
	var clamped := target.clamp(bounds.position, bounds.end)
	# Drop the speed going into an edge so the jet levels out against it and
	# leaves at once when the player turns back.
	if clamped.x != target.x:
		velocity.x = 0.0
	if clamped.y != target.y:
		velocity.y = 0.0
	position = Vector3(clamped.x, clamped.y, 0.0)


func _bank(delta: float) -> void:
	# The nose points along +Y, so a roll is a rotation around Y. A positive angle
	# drops the right wing away from the camera.
	var target := clampf(velocity.x / top_speed, -1.0, 1.0) * MAX_BANK
	_bank_angle = lerpf(_bank_angle, target, 1.0 - exp(-BANK_RESPONSE * delta))
	var turned := 0.0
	if is_rolling():
		# Eased, so the roll starts and ends softly and lands exactly level.
		turned = smoothstep(0.0, 1.0, 1.0 - _roll_left / ROLL_TIME) * TAU * _roll_side
	_bank_pivot.rotation.y = _bank_angle + turned


func _place_exhaust(halo_name: String, at: Vector3, turn: float) -> void:
	var halo := _visual.get_node("ExhaustGlow/" + halo_name) as Node3D
	halo.transform = Transform3D(Basis(Vector3.UP, turn), at)


static func _find_mesh(scene: Node) -> MeshInstance3D:
	if scene is MeshInstance3D:
		return scene as MeshInstance3D
	return scene.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
