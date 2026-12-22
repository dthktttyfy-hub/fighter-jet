class_name Levels
extends RefCounted
## The five levels of a run, as data (#45). Level 1 is the first mission; every
## next level has faster ships, fuller waves and a tougher boss. To add a level, add
## an entry at the end; to tune one, change its numbers. Nothing else needs to know.
##
## Game reads a level and hands its numbers to the parts: the waves to Mission, the
## pace to Enemies and the boss numbers to Boss. docs/MISSION.md has the rationale,
## and check_levels.gd proves the rules for every level: inside the sides, within the
## pools, no dive while a row crosses the jet, and harder than the level before.
##
## Keys of a level:
##   name   shown in the hangar before the level
##   pace   how fast Scouts fly and Divers dive, as a factor (1.0 is level 1)
##   boss   kind (which fight, see boss.gd), health, pulse_speed (units a second),
##          guard_time and exposed_time (seconds)
##   waves  a list of waves; every wave is a list of formations
##
## Keys of a formation:
##   kind     "v", "row" or "diver"
##   delay    seconds after the wave starts
##   x        v: x of the point scout; diver: x it comes in at and hovers at
##   gap      row: slot left empty, 1 .. Mission.ROW_SLOTS - 2 (3 is the middle)
##   sway     row: 1.0 starts the sway to the right, -1.0 to the left
##   carrier  true: the point scout (v) carries the crystal
##   snipers  v: which places (0 is the point, 1-4 the wings) are Snipers instead
##   weavers  v: the same for Weavers
##   drop     v: the point scout is marked and drops this weapon ("lance" or "emp")
## A wave ends when all its formations have appeared and none is left on screen.
##
## Levels 2 to 5 also have:
##   remix  a second authored wave 2 (#63). Game alternates the two on every new
##          attempt at the level. It sends the same ships, lasts as long and uses
##          the same warnings; only where and in what order they come differs.
##   intel  what the hangar says about this level's boss before it (#61)
##
## A level with a rescue (#70) also has:
##   pods        which formations of wave 2 (rows) carry a beacon pod in their gap
##   remix_pods  the same for the remix

const LEVELS: Array[Dictionary] = [
	{
		"name": "FIRST CONTACT",
		"story": "A faint distress call from Station Wisła. Follow the signal.",
		"pace": 1.0,
		"boss": {"kind": "eye", "health": 60, "pulse_speed": 5.0, "guard_time": 1.0, "exposed_time": 3.0},
		"waves": [
			# Wave 1: three Vs. The second V's point scout carries the crystal.
			[
				{"kind": "v", "delay": 0.0, "x": -2.25},
				{"kind": "v", "delay": 2.0, "x": 2.25, "carrier": true},
				{"kind": "v", "delay": 4.0, "x": 0.0},
			],
			# Wave 2: two swaying rows, starting in opposite directions, then two Divers.
			[
				{"kind": "row", "delay": 0.0, "gap": 1, "sway": 1.0},
				{"kind": "row", "delay": 3.5, "gap": 5, "sway": -1.0},
				# Two Divers, one from each side, once the second row has passed the jet.
				{"kind": "diver", "delay": 6.0, "x": -3.0},
				{"kind": "diver", "delay": 6.9, "x": 3.0},
			],
			# Wave 3: V, row, two Divers, V, row, V. The last V's point scout carries a crystal for the boss.
			[
				{"kind": "v", "delay": 0.0, "x": 0.0},
				{"kind": "row", "delay": 2.6, "gap": 3, "sway": 1.0},
				# Two Divers between the rows: they dive in the quiet after the first row has
				# left the jet's area and before the second one reaches it.
				{"kind": "diver", "delay": 4.0, "x": 3.0},
				{"kind": "diver", "delay": 4.7, "x": -3.0},
				{"kind": "v", "delay": 5.2, "x": -2.25},
				{"kind": "row", "delay": 7.8, "gap": 2, "sway": -1.0},
				{"kind": "v", "delay": 10.4, "x": 2.25, "carrier": true},
			],
		],
	},
	{
		"name": "CROSSWIND",
		"story": "Two relays fix the call: Station Wisła, out past the wind farms.",
		"pace": 1.08,
		"boss": {"kind": "lancer", "health": 85, "pulse_speed": 5.4, "guard_time": 0.9, "exposed_time": 2.8},
		"intel": {"threat": "It dashes down a dashed lane.", "counter": "Move sideways when the line appears."},
		# The first and the last row carry a pod; in the remix the last two.
		"pods": [0, 2],
		"remix_pods": [1, 2],
		# Central feint: the gaps start in the middle and the first Diver comes down the centre.
		"remix": [
			{"kind": "row", "delay": 0.0, "gap": 3, "sway": 1.0},
			{"kind": "row", "delay": 2.8, "gap": 5, "sway": -1.0},
			{"kind": "row", "delay": 5.6, "gap": 2, "sway": 1.0},
			{"kind": "diver", "delay": 7.0, "x": 0.0},
			{"kind": "diver", "delay": 7.6, "x": -3.2},
			{"kind": "diver", "delay": 8.2, "x": 3.2},
		],
		"waves": [
			# Wave 1: the Vs come closer together, with a Diver through the middle.
			[
				{"kind": "v", "delay": 0.0, "x": 2.25, "snipers": [3], "drop": "lance"},
				{"kind": "v", "delay": 1.7, "x": -2.25, "carrier": true},
				{"kind": "diver", "delay": 2.4, "x": 0.0},
				{"kind": "v", "delay": 3.4, "x": 0.0, "snipers": [1, 2]},
			],
			# Wave 2: three rows whose gaps walk across the sky, then three Divers.
			[
				{"kind": "row", "delay": 0.0, "gap": 4, "sway": -1.0},
				{"kind": "row", "delay": 2.8, "gap": 3, "sway": 1.0},
				{"kind": "row", "delay": 5.6, "gap": 1, "sway": -1.0},
				{"kind": "diver", "delay": 7.0, "x": 3.2},
				{"kind": "diver", "delay": 7.6, "x": 0.0},
				{"kind": "diver", "delay": 8.2, "x": -3.2},
			],
			# Wave 3: row, two Divers, V, row, V with the crystal.
			[
				{"kind": "row", "delay": 0.0, "gap": 2, "sway": 1.0},
				{"kind": "diver", "delay": 1.2, "x": -3.0},
				{"kind": "diver", "delay": 1.9, "x": 3.0},
				{"kind": "v", "delay": 3.0, "x": 2.25, "snipers": [4]},
				{"kind": "row", "delay": 5.6, "gap": 4, "sway": -1.0},
				{"kind": "v", "delay": 8.0, "x": -2.25, "snipers": [3], "drop": "lance"},
				{"kind": "v", "delay": 9.8, "x": 0.0, "carrier": true},
			],
		],
	},
	{
		"name": "THE SWARM",
		"story": "Not one raider. A whole swarm has Station Wisła surrounded.",
		"pace": 1.16,
		"boss": {"kind": "fan", "health": 110, "pulse_speed": 5.8, "guard_time": 0.8, "exposed_time": 2.6},
		"intel": {"threat": "A wide fan with one narrow opening.", "counter": "Slip into the two-slot gap early."},
		# Staggered flanks: the gaps start on the left and the first Diver takes the middle.
		"remix": [
			{"kind": "row", "delay": 0.0, "gap": 1, "sway": -1.0},
			{"kind": "diver", "delay": 1.0, "x": 0.0},
			{"kind": "diver", "delay": 1.5, "x": 3.2},
			{"kind": "row", "delay": 4.8, "gap": 3, "sway": 1.0},
			{"kind": "diver", "delay": 5.8, "x": -3.2},
			{"kind": "diver", "delay": 6.4, "x": 3.2},
			{"kind": "row", "delay": 9.6, "gap": 4, "sway": -1.0},
		],
		"waves": [
			# Wave 1: four Vs in quick turns from side to side.
			[
				{"kind": "v", "delay": 0.0, "x": -2.25, "weavers": [1, 2], "drop": "lance"},
				{"kind": "v", "delay": 1.5, "x": 2.25, "carrier": true},
				{"kind": "v", "delay": 3.0, "x": -2.25, "snipers": [3], "drop": "emp"},
				{"kind": "v", "delay": 4.5, "x": 2.25, "weavers": [1, 2]},
			],
			# Wave 2: rows and Divers take turns.
			[
				{"kind": "row", "delay": 0.0, "gap": 3, "sway": 1.0},
				{"kind": "diver", "delay": 1.0, "x": 3.2},
				{"kind": "diver", "delay": 1.5, "x": -3.2},
				{"kind": "row", "delay": 4.8, "gap": 5, "sway": -1.0},
				{"kind": "diver", "delay": 5.8, "x": 0.0},
				{"kind": "diver", "delay": 6.4, "x": -3.2},
				{"kind": "row", "delay": 9.6, "gap": 2, "sway": 1.0},
			],
			# Wave 3: rows between Vs, then three Divers and the crystal.
			[
				{"kind": "v", "delay": 0.0, "x": 0.0, "weavers": [3, 4], "drop": "lance"},
				{"kind": "row", "delay": 2.0, "gap": 4, "sway": 1.0},
				{"kind": "v", "delay": 4.0, "x": -2.25, "weavers": [1, 2], "drop": "emp"},
				{"kind": "row", "delay": 6.0, "gap": 1, "sway": -1.0},
				{"kind": "diver", "delay": 7.2, "x": 3.2},
				{"kind": "diver", "delay": 7.7, "x": -3.2},
				{"kind": "diver", "delay": 8.2, "x": 0.0},
				{"kind": "v", "delay": 9.6, "x": 2.25, "carrier": true},
			],
		],
	},
	{
		"name": "GAUNTLET",
		"story": "The Sentinel holds the only road to the station. Break through.",
		"pace": 1.24,
		"boss": {"kind": "sentinel", "health": 140, "pulse_speed": 6.2, "guard_time": 0.7, "exposed_time": 2.4},
		"intel": {"threat": "A pulse wall, then armour on that side.", "counter": "Cross over; hit the core or bare side."},
		# Outside in: the gaps work from the right and the Divers open with the centre.
		"remix": [
			{"kind": "row", "delay": 0.0, "gap": 4, "sway": 1.0},
			{"kind": "row", "delay": 2.2, "gap": 2, "sway": -1.0},
			{"kind": "row", "delay": 4.4, "gap": 3, "sway": 1.0},
			{"kind": "row", "delay": 6.6, "gap": 5, "sway": -1.0},
			{"kind": "diver", "delay": 7.6, "x": 0.0},
			{"kind": "diver", "delay": 8.0, "x": -3.2},
			{"kind": "diver", "delay": 8.4, "x": 3.2},
		],
		"waves": [
			# Wave 1: Vs with Divers between them.
			[
				{"kind": "v", "delay": 0.0, "x": 2.25, "snipers": [3], "drop": "lance"},
				{"kind": "diver", "delay": 0.6, "x": -3.2},
				{"kind": "v", "delay": 1.6, "x": -2.25, "carrier": true, "weavers": [1, 2]},
				{"kind": "diver", "delay": 2.4, "x": 3.2},
				{"kind": "v", "delay": 3.4, "x": 0.0, "snipers": [4], "drop": "emp"},
				{"kind": "v", "delay": 4.8, "x": 2.25, "weavers": [1, 2]},
			],
			# Wave 2: four rows, close together.
			[
				{"kind": "row", "delay": 0.0, "gap": 2, "sway": -1.0},
				{"kind": "row", "delay": 2.2, "gap": 4, "sway": 1.0},
				{"kind": "row", "delay": 4.4, "gap": 2, "sway": -1.0},
				{"kind": "row", "delay": 6.6, "gap": 3, "sway": 1.0},
				{"kind": "diver", "delay": 7.6, "x": -3.2},
				{"kind": "diver", "delay": 8.0, "x": 3.2},
				{"kind": "diver", "delay": 8.4, "x": 0.0},
			],
			# Wave 3: Divers in pairs around two rows, and the crystal.
			[
				{"kind": "diver", "delay": 0.0, "x": -3.2},
				{"kind": "diver", "delay": 0.4, "x": 3.2},
				{"kind": "row", "delay": 3.3, "gap": 5, "sway": -1.0},
				{"kind": "v", "delay": 4.8, "x": 0.0, "weavers": [1, 2], "drop": "lance"},
				{"kind": "row", "delay": 6.6, "gap": 1, "sway": 1.0},
				{"kind": "diver", "delay": 7.6, "x": 3.2},
				{"kind": "diver", "delay": 8.1, "x": 0.0},
				{"kind": "v", "delay": 9.4, "x": -2.25, "snipers": [3, 4], "drop": "emp"},
				{"kind": "v", "delay": 10.9, "x": 2.25, "carrier": true, "weavers": [1, 2]},
			],
		],
	},
	{
		"name": "THE HIVE",
		"story": "The swarm answers to the Crown. Disable it and the station is free.",
		"pace": 1.32,
		"boss": {"kind": "crown", "health": 180, "pulse_speed": 6.6, "guard_time": 0.6, "exposed_time": 2.2},
		"intel": {"threat": "Marked lanes and staggered fans.", "counter": "Leave the lanes, then find the gap."},
		# Mirrored flanks: the gaps come from the right and the Divers feint through the centre.
		"remix": [
			{"kind": "row", "delay": 0.0, "gap": 5, "sway": -1.0},
			{"kind": "row", "delay": 2.0, "gap": 3, "sway": 1.0},
			{"kind": "diver", "delay": 2.9, "x": 0.0},
			{"kind": "diver", "delay": 3.3, "x": -3.2},
			{"kind": "row", "delay": 6.2, "gap": 2, "sway": -1.0},
			{"kind": "row", "delay": 8.2, "gap": 4, "sway": 1.0},
			{"kind": "diver", "delay": 9.1, "x": 3.2},
			{"kind": "diver", "delay": 9.5, "x": -3.2},
			{"kind": "diver", "delay": 9.9, "x": 0.0},
		],
		"waves": [
			# Wave 1: five Vs without a pause.
			[
				{"kind": "v", "delay": 0.0, "x": 0.0, "snipers": [3, 4], "drop": "lance"},
				{"kind": "v", "delay": 1.3, "x": -2.25, "weavers": [1, 2]},
				{"kind": "v", "delay": 2.6, "x": 2.25, "carrier": true, "weavers": [3, 4]},
				{"kind": "v", "delay": 3.9, "x": -2.25, "snipers": [1, 2], "drop": "emp"},
				{"kind": "v", "delay": 5.2, "x": 2.25, "weavers": [1, 2, 3, 4]},
			],
			# Wave 2: rows and pairs of Divers take turns, faster than ever.
			[
				{"kind": "row", "delay": 0.0, "gap": 1, "sway": 1.0},
				{"kind": "row", "delay": 2.0, "gap": 3, "sway": -1.0},
				{"kind": "diver", "delay": 2.9, "x": 3.2},
				{"kind": "diver", "delay": 3.3, "x": -3.2},
				{"kind": "row", "delay": 6.2, "gap": 5, "sway": 1.0},
				{"kind": "row", "delay": 8.2, "gap": 3, "sway": -1.0},
				{"kind": "diver", "delay": 9.1, "x": -3.2},
				{"kind": "diver", "delay": 9.5, "x": 3.2},
				{"kind": "diver", "delay": 9.9, "x": 0.0},
			],
			# Wave 3: everything at once, with the crystal for the last boss.
			[
				{"kind": "v", "delay": 0.0, "x": 2.25, "weavers": [1, 2], "drop": "lance"},
				{"kind": "row", "delay": 1.8, "gap": 4, "sway": -1.0},
				{"kind": "diver", "delay": 2.7, "x": 0.0},
				{"kind": "diver", "delay": 3.1, "x": 3.2},
				{"kind": "v", "delay": 4.4, "x": -2.25, "weavers": [3, 4], "drop": "emp"},
				{"kind": "row", "delay": 6.0, "gap": 2, "sway": 1.0},
				{"kind": "diver", "delay": 6.9, "x": -3.2},
				{"kind": "diver", "delay": 7.3, "x": 3.2},
				{"kind": "diver", "delay": 7.7, "x": 0.0},
				{"kind": "v", "delay": 8.6, "x": 0.0, "snipers": [1, 2]},
				{"kind": "v", "delay": 10.0, "x": -2.25, "carrier": true, "snipers": [3, 4]},
			],
		],
	},
]


static func count() -> int:
	return LEVELS.size()


static func is_last(number: int) -> bool:
	return number >= LEVELS.size()


## The level with this number, 1 to count().
static func level(number: int) -> Dictionary:
	return LEVELS[clampi(number, 1, LEVELS.size()) - 1]


## The waves of a level. An odd `variant` swaps in the level's other wave 2.
static func waves(number: int, variant := 0) -> Array:
	var authored: Array = level(number)["waves"]
	if variant % 2 == 0 or not level(number).has("remix"):
		return authored
	return [authored[0], level(number)["remix"], authored[2]]


## How many layouts of wave 2 a level has.
static func variants(number: int) -> int:
	return 2 if level(number).has("remix") else 1


## The rows of wave 2 that carry a rescue pod, for the layout `variant`; most
## levels have none.
## The story (#73): one caption before each level and one reply at the end, none
## longer than STORY_LIMIT characters.
const STORY_END := "Station Wisła: \"We hear you. All lights on. Thank you, pilot.\""
const STORY_LIMIT := 90


## The caption shown before level `number` is flown.
static func story(number: int) -> String:
	return level(number)["story"]


static func pods(number: int, variant := 0) -> Array:
	var key := "remix_pods" if variant % 2 == 1 else "pods"
	return level(number).get(key, [])


static func pace(number: int) -> float:
	return float(level(number)["pace"])


static func boss(number: int) -> Dictionary:
	return level(number)["boss"]


static func title(number: int) -> String:
	return String(level(number)["name"])
