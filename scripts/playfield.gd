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

## Ships enter just above the view and leave just below it. Shots, pulses and
## crystals are put away at the same lines.
const TOP_Y := 11.0
const BOTTOM_Y := -11.0

## Half the width the camera shows: the sides of the picture are at x = +-HALF_VIEW_X.
const HALF_VIEW_X := VIEW_SIZE.x / 2.0
## Air between a ship's drawn edge and the side of the picture.
const SIDE_MARGIN := 0.1


## How far from the middle the CENTRE of an enemy ship may ever be, so that the
## whole drawn ship, from its top entry to its exit under the bottom, stays inside
## the sides. `half_width` is half of what is drawn, ring or shield included.
## Shots and boss pulses may leave through a side; ships may not.
static func side_limit(half_width: float) -> float:
	return HALF_VIEW_X - half_width - SIDE_MARGIN
