class_name Catalog
extends RefCounted
## The one place to tune the shop: what gear and planes cost, and what gear does.
## Prices are fictional credits (CR). Plane flight numbers are in planes.gd.
##
## Gear lasts for the current run only; planes are kept for good.
##
##   title, effect  shown on its tile; the effect is what ONE level does
##   price          CR for one level
##   steps          how many levels one run can hold
##   needs          gear that has to be bought first

const ENGINE := "engine"
const HANDLING := "handling"
const CANNON := "cannon"
const RAPID := "rapid"
const RACK := "rack"
const HOMING := "homing"
const SHIELD := "shield"
const MAGNET := "magnet"
const REPAIR := "repair"

## In the order of the tiles, left to right and top to bottom.
const GEAR: Dictionary[String, Dictionary] = {
	ENGINE: {"title": "ENGINE", "effect": "+10% speed", "price": 400, "steps": 2},
	HANDLING: {"title": "HANDLING", "effect": "quicker roll, +5% speed", "price": 400, "steps": 1},
	CANNON: {"title": "HEAVY CANNON", "effect": "big bolts, 2x boss hit", "price": 600, "steps": 1},
	RAPID: {"title": "RAPID FIRE", "effect": "fires 12% faster", "price": 500, "steps": 2},
	RACK: {"title": "MISSILES", "effect": "auto while firing", "price": 750, "steps": 1},
	HOMING: {"title": "HOMING", "effect": "missiles seek", "price": 650, "steps": 1, "needs": RACK},
	SHIELD: {"title": "SHIELD", "effect": "blocks one hit", "price": 450, "steps": 1},
	MAGNET: {"title": "MAGNET", "effect": "pulls crystals in", "price": 300, "steps": 1},
	# Not held as a level: every purchase is one life, while there is room.
	REPAIR: {"title": "REPAIR", "effect": "+1 life", "price": 600, "steps": 1},
}

## A weapon module (#74): one a run, one of two, on sale once this level is cleared.
## It moves only the guns off the middle of the jet and changes neither how many bolts
## leave nor what one does. The lance and the missiles are left alone.
const FOCUS := "focus"
const SPREAD := "spread"
const MODULE_OPENS_AFTER := 2
## FOCUS brings the outer guns this much of the way in; SPREAD tilts their bolts out.
const FOCUS_SCALE := 0.4
const SPREAD_DEGREES := 9.0
const MODULES: Dictionary[String, Dictionary] = {
	FOCUS: {"title": "FOCUS", "effect": "outer guns close in", "use": "for a boss", "price": 600},
	SPREAD: {"title": "SPREAD", "effect": "outer guns angle out", "use": "for crossing waves", "price": 600},
}

## Paid on top of the boss bounty for a level with no life lost.
const CLEAN_BONUS := 150
const MAX_LIVES := 5

const ENGINE_SPEED := 0.10
const HANDLING_SPEED := 0.05
const HANDLING_ROLL_SECONDS := 0.8
const RAPID_INTERVAL := 0.88
const CANNON_RADIUS := 0.2
const CANNON_BOSS_DAMAGE := 2
const MAGNET_RANGE := 3.5
## How fast a crystal in range flies to the jet.
const MAGNET_SPEED := 8.0


static func ids() -> Array[String]:
	return GEAR.keys()


static func price(id: String) -> int:
	return int(_row(id)["price"])


static func title(id: String) -> String:
	return _row(id)["title"]


static func _row(id: String) -> Dictionary:
	if Planes.TABLE.has(id):
		return Planes.TABLE[id]
	return MODULES[id] if MODULES.has(id) else GEAR[id]
