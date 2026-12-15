class_name Mission
extends RefCounted
## The first mission: three short waves of Vesper Scouts, each followed by a
## breather, then the boss. This file holds every formation and every wave
## timing, so a designer can change an interval, a gap or a sway here without
## touching combat, input or the HUD.
##
## Game owns one Mission and calls update() every physics tick while the jet is
## flying. The Mission only decides WHEN and WHERE scouts appear (through
## scout_requested); Game launches them from the Enemies pool and does all hit tests.
## Scouts enter at Playfield.TOP_Y, and their hit circle is Scout.RADIUS.
## docs/MISSION.md has the timeline and the rationale.

## One scout to put on screen: where, how far it sways each way (0 flies
## straight), whether it carries the crystal, and the seconds of one sway.
signal scout_requested(at: Vector2, sway: float, carrier: bool, sway_period: float)
## One Diver to put on screen: it comes in above the top edge at `x`.
signal diver_requested(x: float)
signal wave_started(number: int)
## A hazard-free pause began. `next_wave` is 0 when the boss comes next.
signal breather_started(next_wave: int)
## Emitted once per run, when the third wave is done.
signal boss_called

enum Phase { OPENING, WAVE, BREATHER, BOSS }

## Seconds of calm at the start of a run, before wave 1.
const OPENING_DELAY := 1.5
## Seconds with nothing hostile on screen between two waves.
const BREATHER_TIME := 3.0
## The same pause before the boss, a little shorter so the crystal is still useful.
const BOSS_BREATHER_TIME := 2.0

## A V of five scouts, offsets from the point scout. The point is lowest, so it
## arrives first and is the one to shoot. A V's point scout stays at |x| <= 2.25 so
## the outer wings (2.6 further out) stay inside the sides (Playfield.side_limit).
const V_OFFSETS: Array[Vector2] = [
	Vector2(0.0, 0.0), Vector2(-1.3, 1.1), Vector2(1.3, 1.1),
	Vector2(-2.6, 2.2), Vector2(2.6, 2.2)]

## A sweeping row: ROW_SLOTS scouts ROW_SPACING apart, centred on x 0 (x +-4.5),
## with one slot left empty (the gap). The row moves as ONE piece: it falls and
## sways left and right, ROW_SWAY units each way, one full sway every
## ROW_SWAY_PERIOD seconds, so it turns around smoothly and never leaves the sides
## (the outer scouts reach 4.5 + 0.4 = 4.9, the limit for a scout is 4.915). The
## outer slots are never the gap, so there is no free lane beside the row.
const ROW_SPACING := 1.5
const ROW_SLOTS := 7
const ROW_SWAY := 0.4
const ROW_SWAY_PERIOD := 2.4

## Every wave is a list of formations. Keys:
##   kind     "v", "row" or "diver"
##   delay    seconds after the wave starts
##   x        v: x of the point scout; diver: x it comes in at and hovers at
##   gap      row: slot left empty, 1 .. ROW_SLOTS - 2 (3 is the middle)
##   sway     row: 1.0 starts the sway to the right, -1.0 to the left
##   carrier  true: the point scout (v) carries the crystal
## A wave ends when all its formations have appeared and none is left on screen.
const WAVES: Array = [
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
]

var phase := Phase.OPENING
## 1-based; 0 until wave 1 starts.
var wave := 0

var _timer := OPENING_DELAY
var _wave_time := 0.0
var _next_formation := 0
var _boss_called := false


func reset() -> void:
	phase = Phase.OPENING
	wave = 0
	_timer = OPENING_DELAY
	_wave_time = 0.0
	_next_formation = 0
	_boss_called = false


## Jumps straight into a wave (1 to WAVES.size()), or to the boss for a larger
## number. For the automated checks and the picture tool only.
func skip_to(number: int) -> void:
	reset()
	if number > WAVES.size():
		_call_boss()
	elif number >= 1:
		_start_wave(number)


## Advances the mission. `scouts_alive` is how many scouts are still flying.
func update(delta: float, scouts_alive: int) -> void:
	match phase:
		Phase.OPENING:
			_timer -= delta
			if _timer <= 0.0:
				_start_wave(1)
		Phase.WAVE:
			_wave_time += delta
			var formations: Array = WAVES[wave - 1]
			var spawned := false
			while _next_formation < formations.size() \
					and _wave_time >= float(formations[_next_formation]["delay"]):
				_spawn_formation(formations[_next_formation])
				_next_formation += 1
				spawned = true
			# `scouts_alive` was counted before this tick's spawns, so it only
			# counts as "none left" on a tick that spawned nothing.
			if not spawned and _next_formation >= formations.size() and scouts_alive == 0:
				_start_breather()
		Phase.BREATHER:
			_timer -= delta
			if _timer <= 0.0:
				if wave < WAVES.size():
					_start_wave(wave + 1)
				else:
					_call_boss()
		Phase.BOSS:
			pass


## Short text for the HUD: the current wave, what is coming, or the boss.
func status_text() -> String:
	match phase:
		Phase.OPENING:
			return "GET READY"
		Phase.WAVE:
			return "WAVE %d" % wave
		Phase.BREATHER:
			return "WAVE %d CLEAR" % wave
		_:
			return "BOSS"


## Where every scout of a formation starts, as {"at", "sway", "carrier"} entries.
## "sway" is how far it sways each way (0 for a V); a row sways as one piece.
static func layout(formation: Dictionary) -> Array[Dictionary]:
	var scouts: Array[Dictionary] = []
	if formation["kind"] == "diver":
		return scouts
	if formation["kind"] == "v":
		for i in V_OFFSETS.size():
			scouts.append({
				"at": Vector2(float(formation["x"]) + V_OFFSETS[i].x, Playfield.TOP_Y + V_OFFSETS[i].y),
				"sway": 0.0,
				"carrier": i == 0 and bool(formation.get("carrier", false)),
			})
	else:
		for slot in ROW_SLOTS:
			if slot == int(formation["gap"]):
				continue
			scouts.append({
				"at": Vector2(row_slot_x(slot), Playfield.TOP_Y),
				"sway": float(formation["sway"]) * ROW_SWAY,
				"carrier": false,
			})
	return scouts


static func row_slot_x(slot: int) -> float:
	return (slot - (ROW_SLOTS - 1) / 2.0) * ROW_SPACING


## Free width in the gap of a row, between the edges of the two scouts beside it.
static func row_gap_clear_width() -> float:
	return 2.0 * ROW_SPACING - 2.0 * Scout.RADIUS


## Where a row's gap is `seconds` after the row appeared.
static func row_gap_x(formation: Dictionary, seconds: float) -> float:
	return row_slot_x(int(formation["gap"])) \
			+ Scout.sway_offset(float(formation["sway"]) * ROW_SWAY, ROW_SWAY_PERIOD, seconds)


## How much room is left between the sides and the furthest any ship of this
## formation ever gets: the smallest distance from a scout's furthest centre
## (its start x plus its whole sway) to Playfield.side_limit() for that ship. A
## formation fits by design when this is not negative; the self-test fails the
## mission data when it is.
static func side_room(formation: Dictionary) -> float:
	var room := INF
	if formation["kind"] == "diver":
		return Playfield.side_limit(Diver.AIM_HALF_WIDTH) - absf(float(formation["x"]))
	for scout in layout(formation):
		var furthest := absf(scout["at"].x) + absf(scout["sway"])
		room = minf(room, Playfield.side_limit(Scout.drawn_half_width(scout["carrier"])) - furthest)
	return room


func _start_wave(number: int) -> void:
	phase = Phase.WAVE
	wave = number
	_wave_time = 0.0
	_next_formation = 0
	wave_started.emit(wave)


func _start_breather() -> void:
	phase = Phase.BREATHER
	var last := wave >= WAVES.size()
	_timer = BOSS_BREATHER_TIME if last else BREATHER_TIME
	breather_started.emit(0 if last else wave + 1)


func _call_boss() -> void:
	phase = Phase.BOSS
	if _boss_called:
		return
	_boss_called = true
	boss_called.emit()


func _spawn_formation(formation: Dictionary) -> void:
	if formation["kind"] == "diver":
		diver_requested.emit(float(formation["x"]))
		return
	for scout in layout(formation):
		scout_requested.emit(scout["at"], scout["sway"], scout["carrier"], ROW_SWAY_PERIOD)
