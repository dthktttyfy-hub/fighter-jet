class_name StormRun
extends RefCounted
## The data of the Storm Run (#78): a free, standalone mode with three lives and two
## stages. A stage is one short wave followed by a boss. Stage 1 brings the Skimmer,
## then the Beacon, each on its own, and ends with the Breakwater. Stage 2 brings
## both together and ends with the Tempest.
##
## Every wave holds three gates (storm_gates.gd): fly through two of them for one
## shield. The shield does not stack, and a gate that is missed costs nothing.
##
## The Storm Run uses the same Mission, Enemies and Boss as the campaign. Its waves
## are data, in the shape of levels.gd, with three more kinds of formation:
##   skimmer  y, side (-1 comes in from the left, 1 from the right)
##   beacon   x
##   gate     x (the middle of its opening)
## It never writes to the career, the encounters or the challenge times: the mode
## only reads a loaner (loaners.gd) and gives a shield, and the results are shown
## and forgotten. docs/STORM_RUN.md has the rules and the reasoning.

const STAGES := 2
const GATES_PER_WAVE := 3
## Gates that earn the shield.
const GATES_FOR_SHIELD := 2
## The calm between the first boss and the second stage, in seconds.
const STAGE_BREAK := 3.0

const STAGE_NAMES: Array[String] = ["OPEN WATER", "THE STORM"]

## The kinds of formation only the Storm Run has.
const KINDS: Array[String] = ["skimmer", "beacon", "gate"]

## Each stage: its ships' pace, its boss numbers in the shape of levels.gd, and its wave.
const DATA: Array[Dictionary] = [
	{
		"pace": 1.0,
		"boss": {"kind": "breakwater", "health": 54, "pulse_speed": 6.0, "guard_time": 0.8, "exposed_time": 3.2},
		"wave": [
			{"kind": "gate", "delay": 0.5, "x": -2.5},
			# Skimmers alone: a lane, then a crossing, and never two lanes close together.
			{"kind": "skimmer", "delay": 1.0, "y": -5.0, "side": 1},
			{"kind": "skimmer", "delay": 3.0, "y": -1.0, "side": -1},
			{"kind": "gate", "delay": 4.5, "x": 2.5},
			{"kind": "skimmer", "delay": 5.0, "y": -6.5, "side": 1},
			{"kind": "skimmer", "delay": 5.0, "y": -3.5, "side": -1},
			# A Beacon alone, once the last Skimmer is gone.
			{"kind": "beacon", "delay": 8.5, "x": -2.0},
			{"kind": "gate", "delay": 9.5, "x": 0.0},
		],
	},
	{
		"pace": 1.08,
		"boss": {"kind": "tempest", "health": 66, "pulse_speed": 6.0, "guard_time": 0.8, "exposed_time": 3.0},
		"wave": [
			{"kind": "gate", "delay": 0.5, "x": 2.5},
			# Both together: the Beacon's line and a Skimmer's lane at the same time.
			{"kind": "beacon", "delay": 1.0, "x": 2.5},
			{"kind": "skimmer", "delay": 1.6, "y": -5.5, "side": -1},
			{"kind": "skimmer", "delay": 3.6, "y": -2.0, "side": 1},
			{"kind": "gate", "delay": 5.0, "x": -2.5},
			{"kind": "beacon", "delay": 5.5, "x": -3.0},
			{"kind": "skimmer", "delay": 6.0, "y": -6.0, "side": 1},
			{"kind": "skimmer", "delay": 7.6, "y": -3.0, "side": -1},
			{"kind": "gate", "delay": 9.5, "x": 0.5},
		],
	},
]


static func waves(stage: int) -> Array:
	return [DATA[stage - 1]["wave"]]


static func boss(stage: int) -> Dictionary:
	return DATA[stage - 1]["boss"]


static func pace(stage: int) -> float:
	return DATA[stage - 1]["pace"]


static func stage_name(stage: int) -> String:
	return STAGE_NAMES[stage - 1]


## Where a formation of the Storm Run appears, for Mission.layout: a Skimmer waits
## just outside the side it crosses from, a Beacon and a gate come in above the top.
static func start_of(formation: Dictionary) -> Vector2:
	match formation["kind"]:
		"skimmer":
			return Vector2(float(formation["side"]) * Skimmer.PARK_X, float(formation["y"]))
		"beacon":
			return Vector2(float(formation["x"]), Playfield.TOP_Y + 0.8)
	return Vector2(float(formation["x"]), Playfield.TOP_Y + 0.5)


## How much room is left between the sides and the furthest a formation's ship goes,
## as Mission.side_room measures it. A Skimmer comes in from outside on purpose.
static func side_room(formation: Dictionary) -> float:
	match formation["kind"]:
		"beacon":
			return Playfield.side_limit(Beacon.DRAWN_HALF_WIDTH) - absf(float(formation["x"]))
		"gate":
			return Playfield.side_limit(StormGates.DRAWN_HALF_WIDTH) - absf(float(formation["x"]))
	return INF


## How many formations of `kind` a stage's wave has.
static func count_of(stage: int, kind: String) -> int:
	var count := 0
	for formation: Dictionary in DATA[stage - 1]["wave"]:
		if formation["kind"] == kind:
			count += 1
	return count
