class_name Playfield
extends RefCounted
## Fixed world dimensions shared by the camera, the player and the background.
##
## Gameplay happens on the plane z = 0 with +X right and +Y up on screen.

## World area the camera shows: 720 x 1280 pixels at 64 pixels per unit.
const VIEW_SIZE := Vector2(11.25, 20.0)

## Where the centre of the player's jet may go. The bottom keeps the Nighthawk's
## tail fins (1.23 units behind the centre) inside the view.
const PLAYER_BOUNDS := Rect2(-4.6, -8.7, 9.2, 14.2)
