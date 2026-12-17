class_name SoundFx
extends Node
## Plays the sound effects (#39). It listens to signals from Game and the boss and
## nothing in the game knows it exists, so the game plays the same without it.
## docs/SOUND.md says how to change, add or regenerate a sound.
##
## A fixed set of VOICES players is built once. When they are busy, an important
## sound (a hit, a Diver lock, the boss warning, an ending) takes the voice of a
## quieter one, and quiet sounds (shots) give way: at least RESERVED voices are always
## kept free for the important ones. Nothing is created while playing.
##
## Browsers keep a page silent until the first touch or key, so nothing is played
## (and nothing is queued) before the first press; there is no extra "sound on" step.
## A hidden page or a lost app focus stops every voice and keeps the sounds quiet
## until it is back. Without an audio device the players simply play nothing.

## A sound was muted or unmuted.
signal mute_changed(muted: bool)

enum Priority { LOW, NORMAL, IMPORTANT }

## Every sound: its file in assets/sounds, how loud it is in the game (the files all
## peak at -4 dBFS, so this is the one place to balance them), how important it is
## and how many voices it may use at the same moment.
const SOUNDS := {
	"shot": {"volume_db": -16.0, "priority": Priority.LOW, "voices": 2},
	"explosion": {"volume_db": -6.0, "priority": Priority.NORMAL, "voices": 3},
	"diver_lock": {"volume_db": -3.0, "priority": Priority.IMPORTANT, "voices": 1},
	"roll": {"volume_db": -9.0, "priority": Priority.NORMAL, "voices": 1},
	"player_hit": {"volume_db": -2.0, "priority": Priority.IMPORTANT, "voices": 1},
	"crystal": {"volume_db": -6.0, "priority": Priority.NORMAL, "voices": 2},
	"boss_warning": {"volume_db": -3.0, "priority": Priority.IMPORTANT, "voices": 1},
	"boss_hit": {"volume_db": -7.0, "priority": Priority.NORMAL, "voices": 2},
	"boss_shield": {"volume_db": -14.0, "priority": Priority.LOW, "voices": 1},
	"level_clear": {"volume_db": -4.0, "priority": Priority.IMPORTANT, "voices": 1},
	"upgrade": {"volume_db": -6.0, "priority": Priority.NORMAL, "voices": 2},
	"victory": {"volume_db": -4.0, "priority": Priority.IMPORTANT, "voices": 1},
	"game_over": {"volume_db": -4.0, "priority": Priority.IMPORTANT, "voices": 1},
}

## Players, built once.
const VOICES := 8
## Voices only important sounds may take when every other one is busy.
const RESERVED := 2
const SOUND_FOLDER := "res://assets/sounds/"

@export var game_path := NodePath("../Game")

## True while sound is off. Lasts until the page is reloaded.
var muted := false

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _playing_sound: Array[String] = []
var _started: Array[int] = []
var _serial := 0
var _plays: Dictionary = {}
var _dropped: Dictionary = {}
var _unlocked := false
var _hidden := false
## False in a browser with no Web Audio: the engine then warns on every sample it is asked to play.
var _available := true
## Browser page listeners; kept here so the callbacks stay alive.
var _page_callback: JavaScriptObject


func _ready() -> void:
	for sound: String in SOUNDS:
		_streams[sound] = load("%s%s.wav" % [SOUND_FOLDER, sound])
		_plays[sound] = 0
		_dropped[sound] = 0
	for i in VOICES:
		var player := AudioStreamPlayer.new()
		player.name = "Voice%d" % i
		add_child(player)
		_players.append(player)
		_playing_sound.append("")
		_started.append(0)
	var game := get_node_or_null(game_path) as Game
	if game != null:
		_listen_to(game)
	_available = _has_audio()
	_listen_for_page_hidden()


## Browsers that offer no Web Audio (some embedded WebKit builds) cannot play sound; stay quiet there.
func _has_audio() -> bool:
	if not OS.has_feature("web"):
		return true
	return bool(JavaScriptBridge.eval("typeof AudioContext !== 'undefined' || typeof webkitAudioContext !== 'undefined'", true))


## The first real press (key, touch, click or pad) lets sound start.
func _input(event: InputEvent) -> void:
	if _unlocked:
		return
	if (event is InputEventKey and event.pressed) \
			or (event is InputEventScreenTouch and event.pressed) \
			or (event is InputEventMouseButton and event.pressed) \
			or (event is InputEventJoypadButton and event.pressed):
		_unlocked = true


func _exit_tree() -> void:
	# Let go of what is playing, so nothing is still held when the game quits.
	stop_all()
	for player in _players:
		player.stream = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_set_hidden(true)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		_set_hidden(false)


func set_muted(value: bool) -> void:
	if value == muted:
		return
	muted = value
	if muted:
		stop_all()
	mute_changed.emit(muted)


func toggle_muted() -> void:
	set_muted(not muted)


## How many times this sound was started, for the checks.
func plays(sound: String) -> int:
	return int(_plays[sound])


## How many times this sound was asked for but given no voice.
func dropped(sound: String) -> int:
	return int(_dropped[sound])


func voice_count() -> int:
	return _players.size()


func voices_busy() -> int:
	var busy := 0
	for player in _players:
		if player.playing:
			busy += 1
	return busy


## False when the browser has no Web Audio at all (see _has_audio).
func is_available() -> bool:
	return _available


func is_unlocked() -> bool:
	return _unlocked


## Starts `sound` if sound is allowed and a voice is free or may be taken. Returns
## whether it started.
func play(sound: String) -> bool:
	if muted or _hidden or not _unlocked or not _available:
		return false
	var info: Dictionary = SOUNDS[sound]
	var voice := _free_voice(sound, info)
	if voice < 0:
		_dropped[sound] = int(_dropped[sound]) + 1
		return false
	var player := _players[voice]
	player.stream = _streams[sound]
	player.volume_db = float(info["volume_db"])
	player.play()
	_playing_sound[voice] = sound
	_serial += 1
	_started[voice] = _serial
	_plays[sound] = int(_plays[sound]) + 1
	return true


func stop_all() -> void:
	for i in _players.size():
		_players[i].stop()
		_playing_sound[i] = ""


## The voice for a new sound, or -1. A sound already at its own voice limit replaces
## its oldest voice if it matters; shots just give way.
func _free_voice(sound: String, info: Dictionary) -> int:
	var priority: int = info["priority"]
	var same := 0
	var oldest_same := -1
	var free: Array[int] = []
	for i in _players.size():
		if not _players[i].playing:
			free.append(i)
		elif _playing_sound[i] == sound:
			same += 1
			if oldest_same < 0 or _started[i] < _started[oldest_same]:
				oldest_same = i
	if same >= int(info["voices"]):
		return oldest_same if priority > Priority.LOW else -1
	if priority < Priority.IMPORTANT:
		return free[0] if free.size() > RESERVED else -1
	if not free.is_empty():
		return free[0]
	return _quietest_voice()


## The oldest voice of the lowest priority playing: what an important sound takes.
func _quietest_voice() -> int:
	var best := 0
	var best_priority := 99
	for i in _players.size():
		var priority: int = SOUNDS[_playing_sound[i]]["priority"] if _playing_sound[i] != "" else -1
		if priority < best_priority or (priority == best_priority and _started[i] < _started[best]):
			best = i
			best_priority = priority
	return best


## Every connection is a method of this node, so a SoundFx that is freed lets go of them.
func _listen_to(game: Game) -> void:
	game.volley_fired.connect(_on_volley_fired)
	game.ship_destroyed.connect(_on_ship_destroyed)
	game.diver_locked.connect(_on_diver_locked)
	game.jet_rolled.connect(_on_jet_rolled)
	game.player_hit.connect(_on_player_hit)
	game.crystal_collected.connect(_on_crystal_collected)
	game.level_cleared.connect(_on_level_cleared)
	game.loadout_changed.connect(_on_loadout_changed)
	game.victory.connect(_on_victory)
	game.run_ended.connect(_on_run_ended)
	game.run_started.connect(stop_all)
	game.boss.phase_changed.connect(_on_boss_phase_changed)
	game.boss.damaged.connect(_on_boss_damaged)
	game.boss.shield_hit.connect(_on_boss_shield_hit)


func _on_volley_fired(_twin: bool) -> void:
	play("shot")


func _on_ship_destroyed() -> void:
	play("explosion")


func _on_diver_locked() -> void:
	play("diver_lock")


func _on_jet_rolled() -> void:
	play("roll")


func _on_player_hit(_lives: int) -> void:
	play("player_hit")


func _on_crystal_collected() -> void:
	play("crystal")


func _on_level_cleared(_number: int) -> void:
	play("level_clear")


func _on_loadout_changed(_what: String) -> void:
	play("upgrade")


func _on_victory(_score: int) -> void:
	play("victory")


func _on_run_ended(_score: int) -> void:
	play("game_over")


func _on_boss_phase_changed(phase: Boss.Phase) -> void:
	if phase == Boss.Phase.WARNING:
		play("boss_warning")


## The last hit ends the level or the run, which have their own sounds.
func _on_boss_damaged(health: int) -> void:
	if health > 0:
		play("boss_hit")


func _on_boss_shield_hit() -> void:
	play("boss_shield")


func _set_hidden(hidden: bool) -> void:
	_hidden = hidden
	if hidden:
		stop_all()


## In a browser the engine reports no focus loss when the player switches tabs or
## apps, so the page tells us directly.
func _listen_for_page_hidden() -> void:
	if not OS.has_feature("web"):
		return
	var window := JavaScriptBridge.get_interface("window")
	var document := JavaScriptBridge.get_interface("document")
	if window == null or document == null:
		return
	_page_callback = JavaScriptBridge.create_callback(_on_page_changed)
	window.addEventListener("pagehide", _page_callback)
	window.addEventListener("pageshow", _page_callback)
	document.addEventListener("visibilitychange", _page_callback)


func _on_page_changed(_args: Array) -> void:
	var document := JavaScriptBridge.get_interface("document")
	_set_hidden(bool(document.hidden))
