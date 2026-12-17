class_name Upgrades
extends RefCounted
## The upgrades the hangar offers between levels, as data (#46). To tune one, change
## its numbers; to add one, add a row here and use its total in loadout.gd.
##
##   title, effect  shown on its tile; the effect is what ONE step does
##   steps          how often it can be picked in one run

const ENGINE := "engine"
const RAPID := "rapid"
const GUNS := "guns"
const LIFE := "life"
const TWIN := "twin"
const ROLL := "roll"

## In the order of the tiles, left to right and top to bottom.
const TABLE: Dictionary[String, Dictionary] = {
	ENGINE: {"title": "ENGINE", "effect": "+8% speed", "steps": 3},
	RAPID: {"title": "RAPID FIRE", "effect": "fires faster", "steps": 3},
	GUNS: {"title": "EXTRA GUNS", "effect": "more shots", "steps": 2},
	LIFE: {"title": "EXTRA LIFE", "effect": "+1 life now", "steps": 3},
	TWIN: {"title": "LONG TWIN", "effect": "+3 s twin shot", "steps": 2},
	ROLL: {"title": "QUICK ROLL", "effect": "ready sooner", "steps": 2},
}

## What one step adds, for the upgrades that change a number.
const ENGINE_SPEED := 0.08
## Every step takes a tenth off the time between two volleys.
const RAPID_INTERVAL := 0.9
const TWIN_SECONDS := 3.0
const ROLL_SECONDS := 0.6


static func ids() -> Array[String]:
	return TABLE.keys()


static func steps(id: String) -> int:
	return int(TABLE[id]["steps"])
