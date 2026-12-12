class_name Player
extends Area3D
## The player's jet: direct movement inside fixed bounds, plus a cosmetic bank.

## Top speed in units per second.
const SPEED := 9.0
## Reaches top speed from rest in 0.06 s: weighty, but never sluggish.
const ACCEL := SPEED / 0.06
## Roll at full sideways speed, in radians.
const MAX_BANK := 0.45
## How quickly the roll follows the movement. Higher is snappier.
const BANK_RESPONSE := 8.0

var velocity := Vector2.ZERO

@onready var _bank_pivot: Node3D = $BankPivot


func _physics_process(delta: float) -> void:
	# +Y is up in the 3D world, so "down" is the negative direction here. This is
	# the reverse of the usual 2D order.
	var direction := Input.get_vector("move_left", "move_right", "move_down", "move_up")
	velocity = velocity.move_toward(direction * SPEED, ACCEL * delta)
	_move(delta)
	_bank(delta)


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
	var target := velocity.x / SPEED * MAX_BANK
	_bank_pivot.rotation.y = lerpf(
			_bank_pivot.rotation.y, target, 1.0 - exp(-BANK_RESPONSE * delta))
