class_name Planes
extends RefCounted
## The planes the player can fly, as data (#47). To tune a plane, change its
## numbers; to add one, add a row here and its model (docs/art/PLANES.md).
##
##   title, feel   shown in the hangar
##   price         CR to own it for good; 0 is given
##   opens_after   the highest level ever cleared that puts it on sale
##   speed         factor on the jet's speed
##   interval      factor on the time between volleys: more is slower fire
##   guns          extra gun steps it brings along (see Guns.MUZZLE_STEPS)
##   twin_seconds  how much longer twin shots last
##   roll_seconds  how much sooner the barrel roll is ready again
##   burst         true when holding fire gives three-volley bursts (Guns.BURST_VOLLEYS);
##                 rapid fire then shortens the recovery between bursts
##   mesh          the model: one mesh with the Nighthawk's three surfaces
##   exhaust_at    where its exhaust glow sits on the positive side (x to the side,
##                 z along the body, negative is behind the centre)
##   exhaust_turn  how far that glow is turned; the other side mirrors both
##
## The hit circle is the same for every plane, so none is easier to hit.

const NIGHTHAWK := "nighthawk"
const RAPTOR := "raptor"
const SPIRIT := "spirit"
const BLACKBIRD := "sr71"
const KESTREL := "kestrel"

## The planes that the first save file (v2.19) knows. That build sets a career.json that
## names any other plane aside as damaged, so Career keeps the later planes in a file of
## their own (career_more.json). A plane added below is saved there with no change here.
const FIRST_SAVE_PLANES: Array[String] = [NIGHTHAWK, RAPTOR, SPIRIT, BLACKBIRD]

const TABLE: Dictionary[String, Dictionary] = {
	NIGHTHAWK: {
		"title": "NIGHTHAWK", "feel": "balanced", "opens_after": 0, "price": 0,
		"speed": 1.0, "interval": 1.0, "guns": 0, "twin_seconds": 0.0, "roll_seconds": 0.0,
		"mesh": "res://assets/models/fighter_jet.glb",
		"exhaust_at": Vector3(0.177, 0.04, -0.642), "exhaust_turn": -0.936,
	},
	RAPTOR: {
		"title": "RAPTOR", "feel": "fast, slower guns", "opens_after": 1, "price": 1200,
		"speed": 1.15, "interval": 1.12, "guns": 0, "twin_seconds": 0.0, "roll_seconds": 0.5,
		"mesh": "res://assets/models/raptor.glb",
		"exhaust_at": Vector3(0.09, 0.04, -0.86), "exhaust_turn": 0.0,
	},
	SPIRIT: {
		"title": "SPIRIT", "feel": "more guns, slower", "opens_after": 2, "price": 3000,
		"speed": 0.88, "interval": 1.0, "guns": 1, "twin_seconds": 3.0, "roll_seconds": 0.0,
		"mesh": "res://assets/models/spirit.glb",
		"exhaust_at": Vector3(0.243, 0.06, -0.19), "exhaust_turn": 0.0,
	},
	BLACKBIRD: {
		"title": "SR-71 BLACKBIRD", "feel": "fastest, light guns", "opens_after": 3, "price": 7500,
		"speed": 1.3, "interval": 1.3, "guns": 0, "twin_seconds": 0.0, "roll_seconds": 1.2,
		"mesh": "res://assets/models/sr71.glb",
		"exhaust_at": Vector3(0.36, 0.04, -1.165), "exhaust_turn": 0.0,
	},
	# New planes are added at the end: a save file knows each by its id.
	KESTREL: {
		"title": "KESTREL", "feel": "three-shot bursts", "opens_after": 4, "price": 5000,
		"speed": 1.08, "interval": 1.0, "guns": 0, "twin_seconds": 0.0, "roll_seconds": 0.0, "burst": true,
		"mesh": "res://assets/models/kestrel.glb",
		"exhaust_at": Vector3(0.07, 0.04, -0.84), "exhaust_turn": 0.0,
	},
}


static func ids() -> Array[String]:
	return TABLE.keys()


## The numbers of a plane of the table or of a Storm Run loaner (loaners.gd). Only the
## flight reads loaners this way; the shop, the hangar and the saves use TABLE.
static func stats(id: String) -> Dictionary:
	return TABLE[id] if TABLE.has(id) else Loaners.TABLE[id]


## True when the plane is on sale to someone whose best is `levels_cleared` levels.
static func is_open(id: String, levels_cleared: int) -> bool:
	return levels_cleared >= int(TABLE[id]["opens_after"])
