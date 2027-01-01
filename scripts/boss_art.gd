class_name BossArt
extends RefCounted
## Flat drawings of the bosses for the hangar card (#61), Boss practice (#65) and the
## Storm Run (#80): a silhouette of the hull and a small picture of its attack. Screen
## coordinates, y down. The shapes follow the hulls and attacks in boss.gd.

const HULL := Color(0.75, 0.84, 1.0)
const DANGER := Color(1.0, 0.36, 0.34)
const SAFE := Color(0.35, 1.0, 0.45)
const JET := Color(1.0, 1.0, 1.0)


## The boss seen head-on, about 100 x 90 at scale 1, centred on `at`.
static func silhouette(canvas: CanvasItem, kind: String, at: Vector2, scale := 1.0, colour := HULL) -> void:
	canvas.draw_set_transform(at, 0.0, Vector2(scale, scale))
	# The ship they all share: the scaled Scout with its eye.
	canvas.draw_colored_polygon(PackedVector2Array([Vector2(0, 34), Vector2(-22, -14), Vector2(-9, -30),
			Vector2(9, -30), Vector2(22, -14)]), colour)
	match kind:
		"lancer":
			canvas.draw_colored_polygon(PackedVector2Array([Vector2(-9, 20), Vector2(9, 20), Vector2(0, 52)]), colour)
			canvas.draw_line(Vector2(-16, -10), Vector2(-48, 22), colour, 9.0)
			canvas.draw_line(Vector2(16, -10), Vector2(48, 22), colour, 9.0)
		"fan":
			for i in 5:
				var direction := Vector2.from_angle(deg_to_rad(-90.0 + (i - 2) * 48.0))
				canvas.draw_line(direction * 14.0, direction * 46.0, colour, 11.0)
		"sentinel":
			for y: float in [-16.0, 8.0]:
				canvas.draw_rect(Rect2(-46.0, y, 92.0, 9.0), colour)
			for x: float in [-52.0, 38.0]:
				canvas.draw_rect(Rect2(x, -26.0, 14.0, 52.0), colour)
		"crown":
			canvas.draw_rect(Rect2(-46.0, -24.0, 92.0, 12.0), colour)
			for i in 5:
				var x := (i - 2) * 21.0
				canvas.draw_colored_polygon(PackedVector2Array([Vector2(x - 8, -22), Vector2(x, -46),
						Vector2(x + 8, -22)]), colour)
		"breakwater":
			# A sea wall: a long bar below, square teeth above and a post at each side.
			canvas.draw_rect(Rect2(-56.0, 22.0, 112.0, 11.0), colour)
			for i in 5:
				canvas.draw_rect(Rect2((i - 2) * 26.0 - 8.0, -46.0, 16.0, 20.0), colour)
			for x: float in [-66.0, 54.0]:
				canvas.draw_rect(Rect2(x, -28.0, 12.0, 60.0), colour)
		"tempest":
			# Four blades out along the diagonals and a short bar above.
			for i in 4:
				var direction := Vector2.from_angle(deg_to_rad(45.0 + i * 90.0))
				canvas.draw_line(direction * 14.0, direction * 52.0, colour, 12.0)
			canvas.draw_rect(Rect2(-16.0, -50.0, 32.0, 7.0), colour)
		_:
			canvas.draw_line(Vector2(-18, -4), Vector2(-40, -20), colour, 8.0)
			canvas.draw_line(Vector2(18, -4), Vector2(40, -20), colour, 8.0)
	canvas.draw_circle(Vector2(0, -4), 8.0, Color(0.05, 0.07, 0.14))
	canvas.draw_set_transform(Vector2.ZERO)


## The attack and the way out of it, inside `area` (made for about 640 x 520).
static func diagram(canvas: CanvasItem, kind: String, area: Rect2) -> void:
	var top := Vector2(area.get_center().x, area.position.y + 70.0)
	var floor_y := area.end.y - 70.0
	silhouette(canvas, kind, top, 1.1)
	match kind:
		"lancer":
			var y := top.y + 80.0
			while y < floor_y - 60.0:
				canvas.draw_rect(Rect2(top.x - 6.0, y, 12.0, 24.0), DANGER)
				y += 40.0
			_jet(canvas, Vector2(top.x, floor_y), Color(1, 1, 1, 0.35))
			_arrow(canvas, Vector2(top.x + 28.0, floor_y), Vector2(top.x + 150.0, floor_y))
			_jet(canvas, Vector2(top.x + 190.0, floor_y), JET)
		"fan":
			_spread(canvas, top, floor_y, 11, 9.0, [3, 4])
			var gap_x := top.x + (floor_y - top.y) * tan(deg_to_rad(-13.5))
			canvas.draw_line(Vector2(lerpf(top.x, gap_x, 0.2), top.y + 70.0), Vector2(gap_x, floor_y - 40.0), SAFE, 5.0)
			_jet(canvas, Vector2(gap_x, floor_y), JET)
		"sentinel":
			# The wall comes down the left; the plate armours that side.
			for i in 5:
				for row in 3:
					canvas.draw_circle(Vector2(top.x - 40.0 - i * 40.0, top.y + 110.0 + row * 70.0), 11.0, DANGER)
			canvas.draw_rect(Rect2(top.x - 66.0, top.y + 30.0, 46.0, 14.0), Color(1.0, 0.85, 0.3))
			_arrow(canvas, Vector2(top.x + 110.0, floor_y - 50.0), Vector2(top.x + 14.0, top.y + 70.0))
			_jet(canvas, Vector2(top.x + 130.0, floor_y), JET)
		"crown":
			for x: float in [top.x - 120.0, top.x]:
				var y := top.y + 80.0
				while y < floor_y - 30.0:
					canvas.draw_circle(Vector2(x, y), 11.0, DANGER)
					y += 52.0
			_arrow(canvas, Vector2(top.x - 20.0, floor_y), Vector2(top.x + 80.0, floor_y))
			_jet(canvas, Vector2(top.x + 120.0, floor_y), JET)
		"breakwater":
			# Two walls, each with one open column, the second opening further along.
			for row in 2:
				var gap := 3 if row == 0 else 7
				for column in 10:
					if column != gap:
						canvas.draw_circle(Vector2(top.x + (column - 4.5) * 44.0, top.y + 110.0 + row * 80.0), 13.0, DANGER)
			var gap_x := top.x + (7 - 4.5) * 44.0
			canvas.draw_rect(Rect2(gap_x - 14.0, top.y + 70.0, 28.0, floor_y - top.y - 90.0), Color(SAFE, 0.35))
			_arrow(canvas, Vector2(top.x - 66.0, floor_y), Vector2(gap_x - 20.0, floor_y))
			_jet(canvas, Vector2(gap_x, floor_y), JET)
		"tempest":
			# Two marked zones, each hit by three pulses abreast, again and again.
			for x: float in [top.x - 150.0, top.x + 90.0]:
				for rail: float in [x - 42.0, x + 42.0]:
					canvas.draw_rect(Rect2(rail - 2.0, top.y + 70.0, 4.0, floor_y - top.y - 90.0), Color(DANGER, 0.6))
				for row in 3:
					for across: float in [-26.0, 0.0, 26.0]:
						canvas.draw_circle(Vector2(x + across, top.y + 110.0 + row * 80.0), 11.0, DANGER)
			_arrow(canvas, Vector2(top.x - 100.0, floor_y), Vector2(top.x - 56.0, floor_y))
			_jet(canvas, Vector2(top.x - 30.0, floor_y), JET)
		_:
			_spread(canvas, top, floor_y, 9, 10.0, [3])
	canvas.draw_string(ThemeDB.fallback_font, Vector2(area.position.x, area.end.y - 8.0),
			"red: danger     green: way through", HORIZONTAL_ALIGNMENT_CENTER, area.size.x, 22,
			Color(0.72, 0.82, 0.95))


## A fan of pulses from the boss with the slots in `gaps` left out.
static func _spread(canvas: CanvasItem, from: Vector2, floor_y: float, slots: int, step: float, gaps: Array) -> void:
	for slot in slots:
		if slot in gaps:
			continue
		var direction := Vector2.from_angle(deg_to_rad(90.0 - (slot - (slots - 1) / 2.0) * step))
		for reach: float in [150.0, 250.0]:
			var at := from + direction * reach
			if at.y < floor_y - 10.0:
				canvas.draw_circle(at, 10.0, DANGER)


static func _jet(canvas: CanvasItem, at: Vector2, colour: Color) -> void:
	canvas.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -28), at + Vector2(20, 18),
			at + Vector2(0, 8), at + Vector2(-20, 18)]), colour)


static func _arrow(canvas: CanvasItem, from: Vector2, to: Vector2) -> void:
	var along := (to - from).normalized()
	canvas.draw_line(from, to, SAFE, 6.0)
	canvas.draw_colored_polygon(PackedVector2Array([to + along * 14.0, to + along.orthogonal() * 12.0,
			to - along.orthogonal() * 12.0]), SAFE)
