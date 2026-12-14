extends Control
class_name TownMap
## Paper map of the town, drawn from the layout main.gd records.
## features: [{rect: Rect2 (world x, z, size x, size z), kind: String, label: String}]
## marks:    [{pos: Vector2 (world x, z), radius: float, label: String}]

const PAPER := Color(0.82, 0.77, 0.64)
const INK := Color(0.2, 0.15, 0.1)
const RED_INK := Color(0.62, 0.07, 0.04)

var features: Array = []
var marks: Array = []
var player: Node3D
var title := "TOWN MAP"
var legend := "fuses dumped around here"
var world := Rect2(-66.0, -92.0, 132.0, 174.0)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	if is_visible_in_tree():
		queue_redraw()


func _draw() -> void:
	var font := ThemeDB.fallback_font
	var top := 56.0
	var pad := 22.0
	var avail := size - Vector2(pad * 2.0, top + pad + 40.0)
	var s := minf(avail.x / world.size.x, avail.y / world.size.y)
	var map_size := world.size * s
	var origin := Vector2((size.x - map_size.x) / 2.0, top)

	# Paper sheet with a slightly darker edge.
	var sheet := Rect2(origin - Vector2(18, 46), map_size + Vector2(36, 100))
	draw_rect(sheet.grow(4), Color(0.5, 0.44, 0.33))
	draw_rect(sheet, PAPER)
	for i in 12:
		var y := sheet.position.y + sheet.size.y * (i + 0.5) / 12.0
		draw_line(Vector2(sheet.position.x, y), Vector2(sheet.end.x, y), Color(0.7, 0.65, 0.52, 0.35), 1.0)
	draw_string(font, origin + Vector2(0, -18), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, INK)

	for f in features:
		var r: Rect2 = f["rect"]
		var mr := Rect2(_to_map(r.position, origin, s), r.size * s)
		var kind: String = f["kind"]
		match kind:
			"street":
				draw_rect(mr, Color(0.72, 0.68, 0.57))
			"house":
				draw_rect(mr, Color(0.55, 0.47, 0.38))
				draw_rect(mr, INK, false, 1.0)
			"store":
				draw_rect(mr, Color(0.46, 0.36, 0.28))
				draw_rect(mr, INK, false, 1.5)
			"station":
				draw_rect(mr, Color(0.42, 0.42, 0.44))
				draw_rect(mr, INK, false, 2.0)
			"truck":
				draw_rect(mr, INK)
			"fire":
				draw_circle(mr.get_center(), 3.0, Color(0.85, 0.35, 0.05))
			"landmark":
				draw_rect(mr, Color(0.38, 0.33, 0.3))
				draw_rect(mr, INK, false, 2.0)
			"square":
				draw_rect(mr, Color(0.78, 0.74, 0.63))
				draw_rect(mr, Color(INK, 0.5), false, 1.0)
			"shed":
				draw_rect(mr, Color(0.64, 0.58, 0.47))
				draw_rect(mr, Color(INK, 0.6), false, 1.0)
			"tank":
				draw_circle(mr.get_center(), mr.size.x / 2.0, Color(0.5, 0.48, 0.42))
				draw_arc(mr.get_center(), mr.size.x / 2.0, 0, TAU, 24, INK, 1.0)
		var label: String = f["label"]
		if kind == "street":
			if mr.size.y > mr.size.x:
				draw_set_transform(mr.get_center() + Vector2(4, 0), -PI / 2.0)
			else:
				draw_set_transform(mr.get_center() + Vector2(0, 4), 0.0)
			draw_string(font, Vector2(-80, 0), label, HORIZONTAL_ALIGNMENT_CENTER, 160, 10, Color(INK, 0.6))
			draw_set_transform(Vector2.ZERO, 0.0)
		elif label != "":
			var fs := 13 if kind == "station" else (11 if kind in ["landmark", "square"] else 9)
			draw_string(font, Vector2(mr.position.x - 50, mr.get_center().y + 4), label, HORIZONTAL_ALIGNMENT_CENTER, mr.size.x + 100, fs, Color(0.08, 0.06, 0.04))

	for m in marks:
		var c := _to_map(m["pos"], origin, s)
		var radius: float = m["radius"] * s
		draw_arc(c, radius, 0.0, TAU, 40, RED_INK, 2.0)
		draw_arc(c, radius + 2.5, 0.4, TAU - 0.3, 40, Color(RED_INK, 0.5), 1.0)
		draw_string(font, c + Vector2(-5, 6), m["label"], HORIZONTAL_ALIGNMENT_LEFT, -1, 18, RED_INK)

	# North arrow.
	var na := origin + Vector2(map_size.x - 18, 24)
	draw_line(na + Vector2(0, 16), na + Vector2(0, -10), INK, 2.0)
	draw_colored_polygon(PackedVector2Array([na + Vector2(0, -16), na + Vector2(-6, -6), na + Vector2(6, -6)]), INK)
	draw_string(font, na + Vector2(-5, 32), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, INK)

	# Legend.
	var ly := origin.y + map_size.y + 24
	draw_arc(Vector2(origin.x + 8, ly - 5), 7, 0, TAU, 20, RED_INK, 2.0)
	draw_string(font, Vector2(origin.x + 22, ly), legend, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, INK)
	draw_colored_polygon(_arrow(Vector2(origin.x + 8, ly + 18), Vector2(0, -1)), RED_INK)
	draw_string(font, Vector2(origin.x + 22, ly + 23), "you", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, INK)

	# Player.
	if player and is_instance_valid(player):
		var p := _to_map(Vector2(player.global_position.x, player.global_position.z), origin, s)
		var fwd := -player.global_transform.basis.z
		var dir := Vector2(fwd.x, fwd.z)
		if dir.length() < 0.01:
			dir = Vector2(0, -1)
		draw_circle(p, 9.0, Color(RED_INK, 0.2))
		draw_colored_polygon(_arrow(p, dir.normalized()), RED_INK)


func _arrow(p: Vector2, dir: Vector2) -> PackedVector2Array:
	var perp := Vector2(-dir.y, dir.x)
	return PackedVector2Array([p + dir * 9.0, p - dir * 6.0 + perp * 5.5, p - dir * 3.0, p - dir * 6.0 - perp * 5.5])


func _to_map(world_pos: Vector2, origin: Vector2, s: float) -> Vector2:
	return origin + (world_pos - world.position) * s
