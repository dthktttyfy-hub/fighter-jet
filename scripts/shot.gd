class_name Shot
extends MeshInstance3D
## One pooled shot of the player's guns. It remembers where it was at the start of
## the tick, so the hit test can follow the whole path it flew and a fast shot can
## never skip through a ship. Only Guns moves it; Game decides what it hit.

## Where the shot was at the start of the current tick, on the gameplay plane.
var from := Vector2.ZERO


func at() -> Vector2:
	return Vector2(position.x, position.y)
