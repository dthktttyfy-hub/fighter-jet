class_name Enemy
extends Node3D
## What every pooled enemy ship has in common: where it is and was, the size of
## its hit circle, what it is worth and whether it carries a crystal. Each type
## (Scout today, the Diver next) adds its own look, launch and motion; Game never
## moves a ship, it only asks whether one was hit and what that is worth.
##
## Ships are built once by Enemies and reused: launch() shows one, remove() hides it.

## Where the ship was at the start of the current tick, for the swept hit test.
var from := Vector2.ZERO
## Radius of the circle used for every hit.
var radius := 0.0
## Half of the width that is drawn, ring or wings included. Playfield.side_limit()
## uses it to keep the whole ship inside the sides.
var half_width := 0.0
## Score for shooting it down. A ship that breaks up on the jet scores nothing.
var points := 0
## True when destroying it drops a crystal.
var drops_crystal := false


func at() -> Vector2:
	return Vector2(position.x, position.y)


func is_alive() -> bool:
	return visible


## Puts the ship at `start` on the gameplay plane and shows it.
func launch(start: Vector2) -> void:
	position = Vector3(start.x, start.y, 0.0)
	visible = true
	reset_physics_interpolation()
	from = start


func remove() -> void:
	visible = false


## Moves the ship for one physics tick. `jet_at` is where the jet is now; only a
## ship that reacts to the jet (the Diver) looks at it. Each type overrides this.
func step(_delta: float, _jet_at: Vector2) -> void:
	pass
