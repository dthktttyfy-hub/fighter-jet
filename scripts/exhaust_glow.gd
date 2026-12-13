class_name ExhaustGlow
extends Node3D
## A faint amber heat glow behind the Nighthawk's exhaust slots, with a gentle,
## uneven flicker. Purely cosmetic: no collision and no gameplay effect.
##
## The real F-117A hides its exhaust heat, so keep this subtle. The halos share
## one additive material, so a single alpha change drives both sides. There is no
## light here on purpose: the performance budget allows one directional light.

## Average halo strength, from 0 (off) to 1.
@export_range(0.0, 1.0) var strength := 0.4
## How far the strength wanders either side of the average.
@export_range(0.0, 0.5) var flicker := 0.1
## How quickly the flicker changes. Higher is busier.
@export var flicker_speed := 6.0

var _time := 0.0
var _noise := FastNoiseLite.new()

@onready var _material: StandardMaterial3D = ($HaloRight as MeshInstance3D).material_override


func _ready() -> void:
	_noise.frequency = 1.0
	advance(0.0)


func _process(delta: float) -> void:
	advance(delta)


## Moves the flicker on by [param delta] seconds. The self-test calls this directly.
func advance(delta: float) -> void:
	_time += delta
	var value := clampf(strength + flicker * _noise.get_noise_1d(_time * flicker_speed), 0.0, 1.0)
	_material.albedo_color.a = value


## The current halo strength, from 0 to 1.
func level() -> float:
	return _material.albedo_color.a
