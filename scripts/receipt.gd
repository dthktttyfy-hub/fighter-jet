class_name Receipt
extends RefCounted
## What happened to the saved balance at the last stop (#67): what it was before
## the flight's CR was paid in, what was paid, what was bought since, and what is
## left. Game writes it from the same events that move the balance; nothing here
## changes a price or a balance, and nothing is saved.
##
## A stop begins each time CR is paid in (a level cleared, the run over) and at the
## start of a run.

const ROW := 32.0
const GOLD := Color(1.0, 0.85, 0.3)
const PAID := Color(0.45, 0.95, 0.55)
const TAKEN := Color(1.0, 0.55, 0.5)
const SOFT := Color(0.72, 0.82, 0.95)

var opening := 0
var banked := 0
## Earned but not added, because the balance is at its limit.
var capped := 0
## What was bought at this stop, by id: x how many, y what they cost together.
var spent: Dictionary[String, Vector2i] = {}


func open(balance: int) -> void:
	opening = balance
	banked = 0
	capped = 0
	spent.clear()


func deposit(earned: int, added: int) -> void:
	banked += added
	capped += earned - added


func spend(id: String, cost: int) -> void:
	spent[id] = spent.get(id, Vector2i.ZERO) + Vector2i(1, cost)


## The receipt as [what, amount, colour] rows, ending with the balance now.
func lines(available: int) -> Array[Array]:
	var found: Array[Array] = [["Balance before", "%d CR" % opening, Color.WHITE],
			["Banked from flight", "+%d CR" % banked, PAID]]
	if capped > 0:
		found.append(["Over the limit, not added", "%d CR" % capped, TAKEN])
	for id in spent:
		# A plane stays; gear is gone when the run ends.
		var what := "%s (%s)" % [Catalog.title(id), "yours to keep" if Planes.TABLE.has(id) else "this run"]
		if spent[id].x > 1:
			what += " x%d" % spent[id].x
		found.append([what, "-%d CR" % spent[id].y, TAKEN])
	if spent.is_empty():
		found.append(["Nothing bought at this stop", "", SOFT])
	found.append(["Available now", "%d CR" % available, GOLD])
	return found


## Draws the receipt into `area`. `notice` is the line about saving, when saving
## does not work.
func draw(canvas: CanvasItem, area: Rect2, available: int, notice: String) -> void:
	var box := StyleBoxFlat.new()
	box.set_corner_radius_all(14)
	box.bg_color = Color(0.04, 0.06, 0.12, 0.98)
	box.border_color = Color(0.45, 0.88, 1.0)
	box.set_border_width_all(3)
	canvas.draw_style_box(box, area)
	var font := ThemeDB.fallback_font
	var left := area.position.x + 24.0
	var width := area.size.x - 48.0
	var baseline := area.position.y + 46.0
	canvas.draw_string(font, Vector2(left, baseline), "RECEIPT", HORIZONTAL_ALIGNMENT_CENTER, width, 30, Color.WHITE)
	baseline += 12.0
	for line in lines(available):
		baseline += ROW
		canvas.draw_string(font, Vector2(left, baseline), line[0], HORIZONTAL_ALIGNMENT_LEFT, -1.0, 21, SOFT)
		canvas.draw_string(font, Vector2(left, baseline), line[1], HORIZONTAL_ALIGNMENT_RIGHT, width, 21, line[2])
	if notice != "":
		canvas.draw_string(font, Vector2(left, baseline + ROW + 8.0), notice,
				HORIZONTAL_ALIGNMENT_CENTER, width, 17, GOLD)
	canvas.draw_string(font, Vector2(left, area.end.y - 16.0), "tap to close",
			HORIZONTAL_ALIGNMENT_CENTER, width, 18, SOFT)
