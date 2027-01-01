class_name Loaners
extends RefCounted
## The two free jets of Storm Run (#81), as data. A loaner is flown only in that mode:
## it is not in Planes.TABLE, so the shop, the hangar, the saves, the challenge times
## and the rollback files never see it. Planes.stats() finds its row for the jet.
##
## A row has the same numbers as a plane (see planes.gd) and the same hit circle, so
## neither is easier to hit. What it adds is the pattern of its guns:
##
##   muzzles   where each bolt of one volley leaves, relative to the centre of the jet
##   degrees   how far each of those bolts leans out from straight up, in degrees
##
## Both flew the same number of bolts a second as the Nighthawk to within a few percent,
## so what they trade is where those bolts go and how fast the jet moves.

const DART := "dart"
const BASTION := "bastion"
## The order of the two cards before launch.
const IDS: Array[String] = [DART, BASTION]

const TABLE: Dictionary[String, Dictionary] = {
	DART: {
		"title": "DART", "feel": "agile, narrow stream", "opens_after": 0, "price": 0,
		"tradeoff": "Fast, and rolls again sooner.\nOne thin stream: aim it.",
		"speed": 1.22, "interval": 1.0, "guns": 0, "twin_seconds": 0.0, "roll_seconds": 0.6,
		"muzzles": [Vector2(-0.13, 0.7), Vector2(0.13, 0.7)],
		"degrees": [0.0, 0.0],
		"exhaust_at": Vector3(0.10, 0.03, -0.73), "exhaust_turn": 0.0,
	},
	BASTION: {
		"title": "BASTION", "feel": "slow, wide fan", "opens_after": 0, "price": 0,
		"tradeoff": "Slower, with the usual roll.\nThree shots fan out wide.",
		"speed": 0.85, "interval": 1.45, "guns": 0, "twin_seconds": 0.0, "roll_seconds": 0.0,
		"muzzles": [Vector2(-0.22, 0.62), Vector2(0.0, 0.9), Vector2(0.22, 0.62)],
		"degrees": [-8.0, 0.0, 8.0],
		"exhaust_at": Vector3(0.125, 0.04, -0.82), "exhaust_turn": 0.0,
	},
}


static func has(id: String) -> bool:
	return TABLE.has(id)


## The gun pattern of a loaner for Guns.configure(): the muzzles and, for each, its
## sideways speed in units a second. Empty for a plane of the table.
static func pattern(id: String) -> Dictionary:
	if not TABLE.has(id):
		return {}
	var drifts: Array[float] = []
	for degrees: float in TABLE[id]["degrees"]:
		drifts.append(Guns.SHOT_SPEED * tan(deg_to_rad(degrees)))
	return {"muzzles": TABLE[id]["muzzles"], "drifts": drifts}


## The numbers of a loaner for its card, one short line each. They come from the same
## rows the jet flies with, so the card cannot promise more than the jet does.
static func facts(id: String) -> Array[String]:
	var lines: Array[String] = []
	if not TABLE.has(id):
		return lines
	var row: Dictionary = TABLE[id]
	var degrees: Array = row["degrees"]
	var spread := 0.0
	for lean: float in degrees:
		spread = maxf(spread, absf(lean))
	lines.append("Speed %d%%" % roundi(float(row["speed"]) * 100.0))
	lines.append("Roll ready every %.1f s" % (Player.ROLL_WAIT - float(row["roll_seconds"])))
	lines.append("%d shots, %s" % [degrees.size(), "straight up" if spread == 0.0 else "fanned %d degrees" % roundi(spread)])
	lines.append("A volley every %.2f s" % (Guns.FIRE_INTERVAL * float(row["interval"])))
	return lines
