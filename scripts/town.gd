extends Node3D
class_name Town
## The shared town every day is played in. Build it once per day scene:
##     town = Town.new(); add_child(town); town.build()
## then change it (hollow out buildings, add props), then town.bake_navmesh().
##
## Useful data after build():
##   landmarks   {name: info}  storefronts by sign ("DINER", "POLICE", "GENERAL STORE",
##               "RADIO", "PHARMACY", "HOTEL", "HARDWARE", "POST OFFICE", "BAR",
##               "LAUNDROMAT"), plus "ATTIC HOUSE", "CHURCH", "SCHOOL", "GAS",
##               "TOWN SQUARE", "WATER TOWER", "POWER STATION".
##               Every info has "pos" (Vector3) and "door" (a point on the ground just
##               outside the front steps). House/store infos also have root, d, h, w,
##               yaw, dz, porch, footprint, street.
##   buildings   every house/store info
##   alleys      ground points in the gaps between buildings
##   map_features / streets   for the paper map
##
## Houses stand on pilings: floor at FLOOR_Y, a crawlspace underneath you can hide in.
## Steps up to each porch are 0.4 m high; the player can climb them, vampires cannot
## (navmesh max climb 0.25 m), so vampires never enter buildings unless a day adds
## its own navigation inside.

const LAYER_WORLD := 1
const FLOOR_Y := 1.2          # crawlspace height under every house
const SETBACK := 2.5          # gap between a street edge and a facade
const WORLD := Rect2(-66.0, -92.0, 132.0, 174.0)

const STREETS := [
	{"rect": Rect2(-6, -66, 12, 146), "label": "FRONT STREET", "main": true},
	{"rect": Rect2(-46, -54, 9, 114), "label": "SECOND STREET", "main": false},
	{"rect": Rect2(36, -54, 9, 114), "label": "EAST LANE", "main": false},
	{"rect": Rect2(-62, 26, 124, 9), "label": "ELM STREET", "main": false},
	{"rect": Rect2(-62, -24, 124, 9), "label": "ICE ROAD", "main": false},
]

const HOUSE_COLORS := [
	Color(0.5, 0.14, 0.1),    # falu red
	Color(0.58, 0.44, 0.12),  # ochre
	Color(0.16, 0.3, 0.42),   # fjord blue
	Color(0.18, 0.34, 0.24),  # pine green
	Color(0.46, 0.42, 0.36),  # weathered white
	Color(0.36, 0.2, 0.3),    # plum
	Color(0.2, 0.38, 0.38),   # teal
]
## Assigned in this order to the lots on Front Street, so they always exist.
const STORE_NAMES := ["POLICE", "DINER", "GENERAL STORE", "RADIO", "PHARMACY", "HOTEL", "HARDWARE", "POST OFFICE", "BAR", "LAUNDROMAT"]

## Default vampire patrol homes spread across town.
const VAMPIRE_SPAWNS := [
	Vector3(20, 0, 42), Vector3(-26, 0, 46), Vector3(-41, 0, 8), Vector3(12, 0, 2),
	Vector3(40, 0, -12), Vector3(-22, 0, -36), Vector3(18, 0, -46), Vector3(0, 0, -58),
]

var rng := RandomNumberGenerator.new()
var nav_region: NavigationRegion3D
var alleys: Array[Vector3] = []
var map_features: Array = []
var landmarks := {}
var buildings: Array = []
var _taken: Array[Rect2] = []
var _store_names: Array = []
var _lit_lights := 0


func build() -> void:
	rng.seed = 30
	nav_region = NavigationRegion3D.new()
	add_child(nav_region)
	_build_town(nav_region)
	_build_svalbard_props(nav_region)
	_build_bounds(nav_region)
	_build_backdrop()
	_scatter_blood()


func bake_navmesh() -> void:
	_bake_navmesh()


## True if a footprint is free (inside town, off streets, clear of buildings).
func fits(fp: Rect2, margin := 1.2) -> bool:
	return _fits(fp, margin)


## Mark a footprint as used so later placement avoids it.
func reserve(fp: Rect2) -> void:
	_taken.append(fp)


func make_blood_texture(seed_value: int, trail := false) -> ImageTexture:
	return _make_blood_texture(seed_value, trail)


func wire(parent: Node, a: Vector3, b: Vector3) -> void:
	_wire(parent, a, b, Mats.flat(Color(0.03, 0.03, 0.03)))


## Turns a house or storefront into an enterable shell: floor, four walls with
## a doorway, ceiling. Returns the building's root (local frame: facade faces -X,
## floor top at y = FLOOR_Y + 0.3, interior spans x in [-d/2, d/2], z in [-w/2, w/2]).
## Call before bake_navmesh(). Put furniture under the returned node.
func make_enterable(info: Dictionary) -> Node3D:
	var root: Node3D = info["root"]
	if info.get("enterable", false):
		return root
	info["enterable"] = true
	var d: float = info["d"]
	var w: float = info["w"]
	var h: float = info["h"]
	var dz: float = info["dz"]
	var fy := FLOOR_Y
	var floor_top := fy + 0.3
	var t := 0.15
	var siding: Material = info["siding"]
	var lining := Mats.flat(Color(0.32, 0.28, 0.22), 0.9)
	var boards := Mats.flat(Color(0.2, 0.15, 0.1), 0.85)
	for key in ["body", "rim", "door_mesh", "door_trim", "facade"]:
		if info.has(key):
			var n: Node = info[key]
			if is_instance_valid(n):
				n.queue_free()
	# Floor (keeps the crawlspace under it) and ceiling.
	_box_m(root, Vector3(d, 0.3, w), Vector3(0, fy + 0.15, 0), boards, true)
	_box_m(root, Vector3(d, 0.15, w), Vector3(0, fy + h - 0.075, 0), lining, true)
	# Back and side walls.
	_box_m(root, Vector3(t, h, w), Vector3(d / 2.0 - t / 2.0, fy + h / 2.0, 0), siding, true)
	for s in [-1.0, 1.0]:
		_box_m(root, Vector3(d, h, t), Vector3(0, fy + h / 2.0, s * (w / 2.0 - t / 2.0)), siding, true)
	# Front wall with a doorway at dz.
	_wall_with_door(root, -d / 2.0 + t / 2.0, t, h, w, dz, floor_top, siding)
	if info.has("facade"):
		var fh: float = info["facade_h"]
		_wall_with_door(root, -d / 2.0 - 0.12, 0.25, fh, w, dz, floor_top, siding)
	# Inside lining so walls don't look like outside siding.
	_box_m(root, Vector3(0.02, h - 0.3, w - 2 * t), Vector3(d / 2.0 - t - 0.01, floor_top + (h - 0.3) / 2.0, 0), lining, false)
	for s in [-1.0, 1.0]:
		_box_m(root, Vector3(d - 2 * t, h - 0.3, 0.02), Vector3(0, floor_top + (h - 0.3) / 2.0, s * (w / 2.0 - t - 0.01)), lining, false)
	info["floor_top"] = floor_top
	return root


func _wall_with_door(root: Node3D, x: float, t: float, h: float, w: float, dz: float, floor_top: float, mat: Material) -> void:
	var fy := FLOOR_Y
	var gap := 1.2
	var door_h := 2.1
	var left := (dz - gap / 2.0) - (-w / 2.0)
	var right := (w / 2.0) - (dz + gap / 2.0)
	if left > 0.05:
		_box_m(root, Vector3(t, h, left), Vector3(x, fy + h / 2.0, -w / 2.0 + left / 2.0), mat, true)
	if right > 0.05:
		_box_m(root, Vector3(t, h, right), Vector3(x, fy + h / 2.0, w / 2.0 - right / 2.0), mat, true)
	var top_y := floor_top + door_h
	var above := fy + h - top_y
	if above > 0.05:
		_box_m(root, Vector3(t, above, gap), Vector3(x, top_y + above / 2.0, dz), mat, true)
	# Floor-to-sill piece under the doorway (the threshold).
	_box_m(root, Vector3(t, floor_top - fy, gap), Vector3(x, fy + (floor_top - fy) / 2.0, dz), mat, true)


## Box with optional collision. Small detail parts fade out past `fade` metres.

func _build_town(parent: Node) -> void:
	_box_m(parent, Vector3(200, 1, 200), Vector3(0, -0.5, 0), Mats.snow(), true)

	# Streets (ploughed, darker); Front Street gets tyre ruts.
	var i := 0
	for st in STREETS:
		var r: Rect2 = st["rect"]
		var tint := Color(0.55, 0.57, 0.62) if st["main"] else Color(0.64, 0.66, 0.72)
		_box_m(parent, Vector3(r.size.x, 0.02, r.size.y), Vector3(r.get_center().x, 0.01 + i * 0.003, r.get_center().y), Mats.snow(st["main"], tint), false)
		map_features.append({"rect": r, "kind": "street", "label": st["label"]})
		i += 1

	# Landmarks first, so the rows of houses fill in around them.
	_build_station(parent)
	_church(parent, Vector3(-18.5, 0, 49), PI)
	_school(parent, Vector3(21.5, 0, -37), PI / 2.0)
	_gas_station(parent, Vector3(15.5, 0, 18))
	_town_square(parent, Rect2(-34, -12, 25, 18))
	_water_tower(parent, Vector3(54, 0, 16))

	# Rows of buildings along both sides of every street.
	_store_names = STORE_NAMES.duplicate()
	for st in STREETS:
		var r: Rect2 = st["rect"]
		var main_street: bool = st["main"]
		if r.size.y > r.size.x:
			_row(parent, Vector2(r.position.x, r.end.y), Vector2(0, -1), r.size.y, Vector2(-1, 0), main_street, st["label"])
			_row(parent, Vector2(r.end.x, r.end.y), Vector2(0, -1), r.size.y, Vector2(1, 0), main_street, st["label"])
		else:
			_row(parent, Vector2(r.position.x, r.position.y), Vector2(1, 0), r.size.x, Vector2(0, -1), main_street, st["label"])
			_row(parent, Vector2(r.position.x, r.end.y), Vector2(1, 0), r.size.x, Vector2(0, 1), main_street, st["label"])

	# The hidden-attic house: the Second Street house nearest the middle of town.
	var best: Dictionary = {}
	var best_d := INF
	for b in buildings:
		if b["store"] == "" and b["street"] == "SECOND STREET":
			var dist: float = (b["pos"] as Vector3).distance_to(Vector3(-30, 0, 12))
			if dist < best_d:
				best_d = dist
				best = b
	if not best.is_empty():
		landmarks["ATTIC HOUSE"] = best

	# Sheds and outbuildings in the back yards.
	var placed := 0
	for n in 400:
		if placed >= 34:
			break
		var size := Vector3(rng.randf_range(3.0, 5.0), rng.randf_range(2.2, 3.0), rng.randf_range(3.0, 5.0))
		var pos := Vector3(rng.randf_range(WORLD.position.x + 4, WORLD.end.x - 4), 0, rng.randf_range(-62.0, 70.0))
		var fp := Rect2(pos.x - size.x / 2.0, pos.z - size.z / 2.0, size.x, size.z)
		if _fits(fp, 2.0):
			_shed(parent, pos, size, HOUSE_COLORS[rng.randi() % HOUSE_COLORS.size()])
			_taken.append(fp)
			placed += 1

	_build_street_lamps(parent)
	_build_power_lines(parent)

	# Parked trucks you can crouch under.
	for t in [
		[Vector3(4.3, 0, 52), 0.0], [Vector3(-4.3, 0, 12), 0.0], [Vector3(4.3, 0, -6), 0.0], [Vector3(-4.3, 0, -44), 0.0],
		[Vector3(-39.5, 0, 2), 0.0], [Vector3(-43.5, 0, 44), 0.0], [Vector3(38.5, 0, -36), 0.0], [Vector3(42.5, 0, 6), 0.0],
		[Vector3(22, 0, 28.5), PI / 2.0], [Vector3(-52, 0, -17.5), PI / 2.0], [Vector3(28, 0, -21.5), PI / 2.0],
	]:
		_truck(parent, t[0], t[1], HOUSE_COLORS[rng.randi() % HOUSE_COLORS.size()])

	# Snow banks along the ploughed streets (visual only).
	for st in STREETS:
		var r: Rect2 = st["rect"]
		var vertical := r.size.y > r.size.x
		var count := int((r.size.y if vertical else r.size.x) / 6.0)
		for n in count:
			var mi := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 1.0
			sm.height = 2.0
			mi.mesh = sm
			mi.material_override = Mats.snow()
			var side := 1.0 if rng.randf() < 0.5 else -1.0
			if vertical:
				mi.position = Vector3(r.get_center().x + side * (r.size.x / 2.0 + 0.6), 0.0, rng.randf_range(r.position.y, r.end.y))
				mi.scale = Vector3(rng.randf_range(0.8, 1.4), rng.randf_range(0.25, 0.45), rng.randf_range(1.5, 3.5))
			else:
				mi.position = Vector3(rng.randf_range(r.position.x, r.end.x), 0.0, r.get_center().y + side * (r.size.y / 2.0 + 0.6))
				mi.scale = Vector3(rng.randf_range(1.5, 3.5), rng.randf_range(0.25, 0.45), rng.randf_range(0.8, 1.4))
			mi.visibility_range_end = 70.0
			parent.add_child(mi)


## True if a footprint is inside the town, off the streets and clear of
## everything placed so far.
func _fits(fp: Rect2, margin: float) -> bool:
	if not WORLD.grow(-3.0).encloses(fp):
		return false
	for st in STREETS:
		var r: Rect2 = st["rect"]
		if fp.grow(0.5).intersects(r):
			return false
	for t in _taken:
		if fp.grow(margin).intersects(t):
			return false
	return true


## Fills one side of a street with buildings facing it, leaving alleys and
## the odd empty, fenced lot.
func _row(parent: Node, start: Vector2, along: Vector2, length: float, outward: Vector2, main_street: bool, street: String) -> void:
	var t := 2.0
	var lot := 0
	var yaw := atan2(-outward.y, outward.x)
	while t < length - 6.0:
		var w := rng.randf_range(8.0, 12.5)
		var d := rng.randf_range(8.0, 11.0)
		var edge := start + along * (t + w / 2.0)
		var c := edge + outward * (SETBACK + d / 2.0)
		var fp := Rect2(c.x - d / 2.0, c.y - w / 2.0, d, w) if outward.x != 0.0 else Rect2(c.x - w / 2.0, c.y - d / 2.0, w, d)
		if not _fits(fp, 1.2):
			t += 3.0
			continue
		if rng.randf() < 0.13:
			# Empty lot with a low fence along the street.
			_fence(parent, edge + outward * (SETBACK - 0.5), along, w)
			_taken.append(fp)
			t += w + 1.0
			continue
		var store := ""
		if main_street and not _store_names.is_empty():
			store = _store_names.pop_front()
		lot += 1
		var h := rng.randf_range(3.2, 5.8)
		var info := _house(parent, d, h, w, Vector3(c.x, 0, c.y), yaw, HOUSE_COLORS[rng.randi() % HOUSE_COLORS.size()], store)
		info["street"] = street
		info["footprint"] = fp
		buildings.append(info)
		if store != "":
			landmarks[store] = info
		_taken.append(fp)
		var kind := "store" if store != "" else "house"
		map_features.append({"rect": fp, "kind": kind, "label": store})
		var gap := rng.randf_range(3.2, 5.5)
		var alley := start + along * (t + w + gap / 2.0) + outward * (SETBACK + d * 0.5)
		alleys.append(Vector3(alley.x, 0.6, alley.y))
		t += w + gap


func _fence(parent: Node, start: Vector2, along: Vector2, length: float) -> void:
	var wood := Mats.flat(Color(0.2, 0.16, 0.12), 0.95)
	var posts := int(length / 2.0)
	for p in posts + 1:
		var q := start + along * (p * length / posts)
		if p == posts / 2:
			continue   # gate gap
		_box_m(parent, Vector3(0.12, 1.1, 0.12), Vector3(q.x, 0.55, q.y), wood, true)
	var mid := start + along * (length / 2.0)
	var rail := Vector3(length if along.x != 0.0 else 0.06, 0.08, 0.06 if along.x != 0.0 else length)
	for y in [0.45, 0.9]:
		_box_m(parent, rail, Vector3(mid.x, y, mid.y), wood, false)


## A house or storefront on pilings. Built in a local frame where the
## facade faces -X, then rotated by `yaw` to face its street.
func _house(parent: Node, d: float, h: float, w: float, pos: Vector3, yaw: float, color: Color, store: String) -> Dictionary:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	parent.add_child(root)

	var fy := FLOOR_Y
	var siding := Mats.siding(color)
	var trim := Mats.flat(color.lightened(0.45).lerp(Color(0.6, 0.6, 0.58), 0.5), 0.8)
	var wood := Mats.flat(Color(0.13, 0.1, 0.08), 0.95)
	var fx := -d / 2.0
	var info := {"root": root, "pos": pos, "yaw": yaw, "d": d, "h": h, "w": w, "store": store, "siding": siding, "trim": trim}

	# Pilings, rim joist, body and corner boards.
	var nx := maxi(2, int(d / 2.6) + 1)
	var nz := maxi(2, int(w / 2.6) + 1)
	for i in nx:
		for j in nz:
			var px := -d / 2.0 + 0.3 + (d - 0.6) * i / float(nx - 1)
			var pz := -w / 2.0 + 0.3 + (w - 0.6) * j / float(nz - 1)
			_box_m(root, Vector3(0.22, fy, 0.22), Vector3(px, fy / 2.0, pz), wood, true)
	info["rim"] = _box_m(root, Vector3(d + 0.06, 0.3, w + 0.06), Vector3(0, fy + 0.15, 0), wood, false)
	info["body"] = _box_m(root, Vector3(d, h, w), Vector3(0, fy + h / 2.0, 0), siding, true)
	for c in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]:
		_box_m(root, Vector3(0.14, h, 0.14), Vector3(c.x * d / 2.0, fy + h / 2.0, c.y * w / 2.0), trim, false, 50.0)

	# Hide zone in the crawlspace.
	var zone := HideZone.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(d - 0.3, 1.1, w - 0.3)
	cs.shape = bs
	zone.add_child(cs)
	zone.position = Vector3(0, 0.55, 0)
	root.add_child(zone)

	if store != "":
		# False-front storefront: tall flat facade with a painted sign.
		var fh := h + 1.6
		info["facade"] = _box_m(root, Vector3(0.25, fh, w), Vector3(fx - 0.12, fy + fh / 2.0, 0), siding, true)
		info["facade_h"] = fh
		_box_m(root, Vector3(0.35, 0.18, w + 0.2), Vector3(fx - 0.12, fy + fh + 0.09, 0), trim, false)
		_box_m(root, Vector3(d, 0.25, w), Vector3(0, fy + h + 0.12, 0), wood, false)
		_box_m(root, Vector3(d - 0.3, 0.2, w - 0.3), Vector3(0, fy + h + 0.33, 0), Mats.snow(), false)
		var board_y := fy + h + 0.65
		_box_m(root, Vector3(0.08, 0.95, w * 0.85), Vector3(fx - 0.28, board_y, 0), Mats.flat(Color(0.14, 0.12, 0.1)), false)
		var sign := Label3D.new()
		sign.text = store
		sign.font_size = 56
		sign.outline_size = 0
		sign.modulate = Color(0.78, 0.72, 0.6)
		sign.position = Vector3(fx - 0.33, board_y, 0)
		sign.rotation_degrees.y = -90.0
		root.add_child(sign)
		fx -= 0.25
	else:
		# Gable roof under snow, with a chimney on some houses.
		var roof_h := rng.randf_range(1.6, 2.4)
		var roof := MeshInstance3D.new()
		var pr := PrismMesh.new()
		pr.size = Vector3(d + 0.8, roof_h, w + 0.6)
		roof.mesh = pr
		roof.material_override = Mats.flat(Color(0.12, 0.11, 0.11), 0.9)
		roof.position = Vector3(0, fy + h + roof_h / 2.0, 0)
		root.add_child(roof)
		var cap := MeshInstance3D.new()
		var pc := PrismMesh.new()
		pc.size = Vector3(d + 0.95, roof_h + 0.05, w + 0.45)
		cap.mesh = pc
		cap.material_override = Mats.snow()
		cap.position = Vector3(0, fy + h + roof_h / 2.0 + 0.09, 0)
		root.add_child(cap)
		if rng.randf() < 0.55:
			var chx := d * 0.18
			var chz := rng.randf_range(-w * 0.3, w * 0.3)
			_box_m(root, Vector3(0.6, roof_h + 0.9, 0.6), Vector3(chx, fy + h + (roof_h + 0.9) / 2.0, chz), Mats.flat(Color(0.2, 0.1, 0.08)), false)
			_box_m(root, Vector3(0.66, 0.12, 0.66), Vector3(chx, fy + h + roof_h + 0.95, chz), Mats.snow(), false, 60.0)

	# Door, porch landing, steps and porch roof.
	var dz := rng.randf_range(-w * 0.25, w * 0.25)
	info["dz"] = dz
	info["door_trim"] = _box_m(root, Vector3(0.1, 2.25, 1.15), Vector3(fx - 0.03, fy + 1.12, dz), trim, false, 60.0)
	info["door_mesh"] = _box_m(root, Vector3(0.1, 2.05, 0.95), Vector3(fx - 0.06, fy + 1.03, dz), wood, false, 60.0)
	info["door"] = root.to_global(Vector3(fx - 2.4, 0.0, dz)) if root.is_inside_tree() else pos + Vector3(fx - 2.4, 0.0, dz).rotated(Vector3.UP, yaw)
	info["porch"] = pos + Vector3(fx - 0.6, FLOOR_Y, dz).rotated(Vector3.UP, yaw)
	_box_m(root, Vector3(1.2, 0.15, 1.8), Vector3(fx - 0.6, fy - 0.075, dz), wood, true)
	_box_m(root, Vector3(0.4, 0.8, 1.4), Vector3(fx - 1.4, 0.4, dz), wood, true)
	_box_m(root, Vector3(0.4, 0.4, 1.4), Vector3(fx - 1.8, 0.2, dz), wood, true)
	_box_m(root, Vector3(1.5, 0.08, 2.1), Vector3(fx - 0.7, fy + 2.5, dz), wood, false, 60.0)
	_box_m(root, Vector3(1.4, 0.06, 2.0), Vector3(fx - 0.7, fy + 2.57, dz), Mats.snow(), false, 60.0)
	for pzo in [-0.95, 0.95]:
		_box_m(root, Vector3(0.1, 2.5, 0.1), Vector3(fx - 1.35, fy + 1.25, dz + pzo), trim, false, 50.0)

	# Windows: framed, some shuttered, a few lit by candles or generators.
	var rows := [fy + 1.45]
	if h > 4.6:
		rows.append(fy + 3.6)
	var count := maxi(1, int(w / 2.8))
	for y in rows:
		for i in count:
			var wz := -w / 2.0 + (i + 0.5) * w / count
			if y < fy + 2.0 and absf(wz - dz) < 1.3:
				continue
			var ww := 2.0 if (store != "" and y < fy + 2.0) else 0.9
			var lit := rng.randf() < 0.06
			_box_m(root, Vector3(0.1, 1.3, ww + 0.25), Vector3(fx - 0.04, y, wz), trim, false, 50.0)
			var glass: Material = Mats.glow(Color(1.0, 0.62, 0.28), 1.6) if lit else Mats.flat(Color(0.02, 0.025, 0.035), 0.08, 0.3)
			_box_m(root, Vector3(0.12, 1.08, ww), Vector3(fx - 0.05, y, wz), glass, false, 70.0)
			_box_m(root, Vector3(0.14, 0.04, ww), Vector3(fx - 0.06, y, wz), trim, false, 40.0)
			_box_m(root, Vector3(0.2, 0.08, ww + 0.35), Vector3(fx - 0.1, y - 0.7, wz), trim, false, 40.0)
			if lit and _lit_lights < 10:
				_lit_lights += 1
				var glowlight := OmniLight3D.new()
				glowlight.light_color = Color(1.0, 0.6, 0.3)
				glowlight.light_energy = 0.8
				glowlight.omni_range = 6.0
				glowlight.position = Vector3(fx - 0.8, y, wz)
				root.add_child(glowlight)
			elif ww < 1.0 and rng.randf() < 0.4:
				for so in [-1.0, 1.0]:
					_box_m(root, Vector3(0.08, 1.3, 0.4), Vector3(fx - 0.06, y, wz + so * (ww / 2.0 + 0.35)), Mats.flat(color.darkened(0.45)), false, 45.0)

	# Side windows so houses read from every direction.
	for sz in [-1.0, 1.0]:
		var sw := rng.randf_range(-d * 0.25, d * 0.25)
		_box_m(root, Vector3(0.9, 1.08, 0.12), Vector3(sw, fy + 1.45, sz * (w / 2.0 + 0.05)), Mats.flat(Color(0.02, 0.025, 0.035), 0.08, 0.3), false, 50.0)
		_box_m(root, Vector3(1.15, 1.3, 0.1), Vector3(sw, fy + 1.45, sz * (w / 2.0 + 0.04)), trim, false, 45.0)
	return info


func _church(parent: Node, pos: Vector3, yaw: float) -> void:
	var d := 15.0
	var w := 9.0
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	parent.add_child(root)
	var white := Mats.siding(Color(0.42, 0.42, 0.4))
	var dark := Mats.flat(Color(0.1, 0.1, 0.1), 0.9)
	_box_m(root, Vector3(d, 0.8, w), Vector3(0, 0.4, 0), Mats.flat(Color(0.2, 0.2, 0.21)), true)
	_box_m(root, Vector3(d, 6.0, w), Vector3(0, 3.8, 0), white, true)
	var roof := MeshInstance3D.new()
	var pr := PrismMesh.new()
	pr.size = Vector3(w + 0.8, 4.0, d + 0.6)
	roof.mesh = pr
	roof.material_override = Mats.snow()
	roof.rotation.y = PI / 2.0
	roof.position = Vector3(0, 6.8 + 2.0, 0)
	root.add_child(roof)
	# Steeple at the street end.
	var tx := -d / 2.0 + 1.6
	_box_m(root, Vector3(3.2, 13.0, 3.2), Vector3(tx, 6.5, 0), white, true)
	_box_m(root, Vector3(3.4, 0.3, 3.4), Vector3(tx, 13.1, 0), dark, false)
	var spire := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 2.2
	cone.height = 6.0
	cone.radial_segments = 4
	spire.mesh = cone
	spire.material_override = Mats.flat(Color(0.12, 0.12, 0.13), 0.8)
	spire.rotation.y = PI / 4.0
	spire.position = Vector3(tx, 16.2, 0)
	root.add_child(spire)
	_box_m(root, Vector3(0.12, 1.4, 0.12), Vector3(tx, 19.8, 0), dark, false)
	_box_m(root, Vector3(0.12, 0.12, 0.8), Vector3(tx, 20.1, 0), dark, false)
	_box_m(root, Vector3(0.12, 2.8, 1.8), Vector3(-d / 2.0 - 0.04, 2.2, 0), Mats.flat(Color(0.18, 0.1, 0.06)), false)
	# Tall windows, one with a candle still burning inside.
	for i in 4:
		var wx := -d / 2.0 + 4.5 + i * 2.8
		for s in [-1.0, 1.0]:
			var m: Material = Mats.glow(Color(0.8, 0.25, 0.1), 0.9) if (i == 2 and s > 0) else Mats.flat(Color(0.03, 0.03, 0.05), 0.1, 0.3)
			_box_m(root, Vector3(0.9, 2.8, 0.12), Vector3(wx, 4.0, s * (w / 2.0 + 0.04)), m, false)
	var fp := _footprint(pos, d, w, yaw)
	_taken.append(fp)
	map_features.append({"rect": fp, "kind": "landmark", "label": "CHURCH"})
	landmarks["CHURCH"] = {"pos": pos, "yaw": yaw, "door": pos + Vector3(-d / 2.0 - 2.0, 0, 0).rotated(Vector3.UP, yaw), "footprint": fp}


func _school(parent: Node, pos: Vector3, yaw: float) -> void:
	var d := 12.0
	var w := 26.0
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	parent.add_child(root)
	var brick := Mats.siding(Color(0.33, 0.17, 0.12))
	_box_m(root, Vector3(d, 4.6, w), Vector3(0, 2.3, 0), brick, true)
	_box_m(root, Vector3(d + 0.4, 0.3, w + 0.4), Vector3(0, 4.75, 0), Mats.flat(Color(0.1, 0.1, 0.1)), false)
	_box_m(root, Vector3(d, 0.3, w), Vector3(0, 5.0, 0), Mats.snow(), false)
	for i in 9:
		var wz := -w / 2.0 + 2.0 + i * 2.75
		if absf(wz) < 1.5:
			continue
		_box_m(root, Vector3(0.12, 1.6, 2.0), Vector3(-d / 2.0 - 0.04, 2.6, wz), Mats.flat(Color(0.02, 0.025, 0.035), 0.08, 0.3), false, 60.0)
	_box_m(root, Vector3(0.12, 2.4, 2.2), Vector3(-d / 2.0 - 0.05, 1.2, 0), Mats.flat(Color(0.12, 0.15, 0.2), 0.5, 0.4), false)
	var sign := Label3D.new()
	sign.text = "SCHOOL"
	sign.font_size = 110
	sign.modulate = Color(0.7, 0.7, 0.68)
	sign.position = Vector3(-d / 2.0 - 0.1, 3.9, 0)
	sign.rotation_degrees.y = -90.0
	root.add_child(sign)
	_box_m(root, Vector3(0.12, 8.0, 0.12), Vector3(-d / 2.0 - 4.0, 4.0, -w / 2.0 + 2.0), Mats.flat(Color(0.5, 0.5, 0.5), 0.3, 0.8), true)
	var fp := _footprint(pos, d, w, yaw)
	_taken.append(fp)
	map_features.append({"rect": fp, "kind": "landmark", "label": "SCHOOL"})
	landmarks["SCHOOL"] = {"pos": pos, "yaw": yaw, "door": pos + Vector3(-d / 2.0 - 2.0, 0, 0).rotated(Vector3.UP, yaw), "footprint": fp}


func _gas_station(parent: Node, pos: Vector3) -> void:
	var metal := Mats.flat(Color(0.35, 0.35, 0.33), 0.4, 0.6)
	var red := Mats.flat(Color(0.42, 0.08, 0.06), 0.6)
	for p in [Vector2(-4, -3), Vector2(4, -3), Vector2(-4, 3), Vector2(4, 3)]:
		_box_m(parent, Vector3(0.3, 4.5, 0.3), pos + Vector3(p.x, 2.25, p.y), metal, true)
	_box_m(parent, Vector3(10, 0.5, 8), pos + Vector3(0, 4.75, 0), red, false)
	_box_m(parent, Vector3(9.8, 0.2, 7.8), pos + Vector3(0, 5.1, 0), Mats.snow(), false)
	for p in [Vector2(-1.5, 0), Vector2(1.5, 0)]:
		_box_m(parent, Vector3(0.7, 1.6, 0.5), pos + Vector3(p.x, 0.8, p.y), red, true)
		_box_m(parent, Vector3(0.5, 0.3, 0.52), pos + Vector3(p.x, 1.25, p.y), Mats.flat(Color(0.7, 0.7, 0.65), 0.3), false)
	_box_m(parent, Vector3(5, 3, 4), pos + Vector3(0, 1.5, -6.5), Mats.siding(Color(0.4, 0.38, 0.34)), true)
	_box_m(parent, Vector3(5.4, 0.2, 4.4), pos + Vector3(0, 3.1, -6.5), Mats.snow(), false)
	_box_m(parent, Vector3(0.25, 7.0, 0.25), pos + Vector3(-5.5, 3.5, 4.5), metal, true)
	_box_m(parent, Vector3(0.2, 1.4, 2.4), pos + Vector3(-5.5, 6.6, 4.5), red, false)
	var sign := Label3D.new()
	sign.text = "GAS"
	sign.font_size = 140
	sign.modulate = Color(0.85, 0.8, 0.7)
	sign.position = pos + Vector3(-5.62, 6.6, 4.5)
	sign.rotation_degrees.y = -90.0
	add_child(sign)
	var fp := Rect2(pos.x - 5.5, pos.z - 8.5, 11.0, 14.0)
	_taken.append(fp)
	map_features.append({"rect": fp, "kind": "landmark", "label": "GAS"})
	landmarks["GAS"] = {"pos": pos, "yaw": 0.0, "door": pos + Vector3(0, 0, -3.5), "pumps": pos, "kiosk": pos + Vector3(0, 0, -6.5), "footprint": fp}


func _town_square(parent: Node, area: Rect2) -> void:
	var c := area.get_center()
	_box_m(parent, Vector3(area.size.x, 0.05, area.size.y), Vector3(c.x, 0.02, c.y), Mats.snow(false, Color(0.7, 0.72, 0.78)), false)
	var stone := Mats.flat(Color(0.3, 0.3, 0.31), 0.9)
	_box_m(parent, Vector3(2.5, 1.2, 2.5), Vector3(c.x, 0.6, c.y), stone, true)
	_box_m(parent, Vector3(0.9, 5.0, 0.9), Vector3(c.x, 3.7, c.y), stone, true)
	_box_m(parent, Vector3(2.2, 0.15, 2.2), Vector3(c.x, 1.27, c.y), Mats.snow(), false)
	var wood := Mats.flat(Color(0.18, 0.13, 0.1), 0.9)
	for b in [Vector2(-7, -4), Vector2(7, -4), Vector2(-7, 4), Vector2(7, 4)]:
		_box_m(parent, Vector3(2.0, 0.5, 0.6), Vector3(c.x + b.x, 0.25, c.y + b.y), wood, true)
		_box_m(parent, Vector3(1.9, 0.06, 0.5), Vector3(c.x + b.x, 0.53, c.y + b.y), Mats.snow(), false)
	_box_m(parent, Vector3(0.12, 9.0, 0.12), Vector3(c.x + 10, 4.5, c.y - 7), Mats.flat(Color(0.5, 0.5, 0.5), 0.3, 0.8), true)
	_box_m(parent, Vector3(0.04, 1.0, 1.6), Vector3(c.x + 10, 8.3, c.y - 6.2), Mats.flat(Color(0.3, 0.06, 0.05)), false)
	_box_m(parent, Vector3(0.15, 1.6, 2.4), Vector3(c.x - 10, 1.4, c.y + 7), wood, true)
	_taken.append(area)
	map_features.append({"rect": area, "kind": "square", "label": "TOWN SQUARE"})
	landmarks["TOWN SQUARE"] = {"pos": Vector3(c.x, 0, c.y), "yaw": 0.0, "door": Vector3(c.x, 0, c.y + 3.0), "footprint": area}


func _water_tower(parent: Node, pos: Vector3) -> void:
	var metal := Mats.flat(Color(0.28, 0.3, 0.3), 0.5, 0.6)
	for p in [Vector2(-2.5, -2.5), Vector2(2.5, -2.5), Vector2(-2.5, 2.5), Vector2(2.5, 2.5)]:
		_box_m(parent, Vector3(0.35, 13.0, 0.35), pos + Vector3(p.x, 6.5, p.y), metal, true)
	for y in [4.0, 8.5]:
		_box_m(parent, Vector3(5.2, 0.15, 0.15), pos + Vector3(0, y, -2.5), metal, false)
		_box_m(parent, Vector3(5.2, 0.15, 0.15), pos + Vector3(0, y, 2.5), metal, false)
		_box_m(parent, Vector3(0.15, 0.15, 5.2), pos + Vector3(-2.5, y, 0), metal, false)
		_box_m(parent, Vector3(0.15, 0.15, 5.2), pos + Vector3(2.5, y, 0), metal, false)
	var tank := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 3.6
	cm.bottom_radius = 3.6
	cm.height = 5.0
	tank.mesh = cm
	tank.material_override = Mats.flat(Color(0.32, 0.33, 0.32), 0.5, 0.5)
	tank.position = pos + Vector3(0, 15.5, 0)
	parent.add_child(tank)
	var cap := MeshInstance3D.new()
	var cc := CylinderMesh.new()
	cc.top_radius = 0.2
	cc.bottom_radius = 3.9
	cc.height = 1.8
	cap.mesh = cc
	cap.material_override = Mats.snow()
	cap.position = pos + Vector3(0, 18.9, 0)
	parent.add_child(cap)
	var fp := Rect2(pos.x - 3.6, pos.z - 3.6, 7.2, 7.2)
	_taken.append(fp)
	map_features.append({"rect": fp, "kind": "tank", "label": "WATER TOWER"})
	landmarks["WATER TOWER"] = {"pos": pos, "yaw": 0.0, "door": pos + Vector3(-4.0, 0, 0), "footprint": fp}


func _footprint(pos: Vector3, d: float, w: float, yaw: float) -> Rect2:
	var swap := absf(sin(yaw)) > 0.5
	var sx := w if swap else d
	var sz := d if swap else w
	return Rect2(pos.x - sx / 2.0, pos.z - sz / 2.0, sx, sz)


func _shed(parent: Node, pos: Vector3, size: Vector3, color: Color) -> void:
	_box_m(parent, size, pos + Vector3(0, size.y / 2.0, 0), Mats.siding(color), true)
	var roof := MeshInstance3D.new()
	var pr := PrismMesh.new()
	pr.size = Vector3(size.x + 0.5, 1.0, size.z + 0.4)
	roof.mesh = pr
	roof.material_override = Mats.snow()
	roof.position = pos + Vector3(0, size.y + 0.5, 0)
	parent.add_child(roof)
	_box_m(parent, Vector3(0.08, 1.9, 1.0), pos + Vector3(size.x / 2.0 + 0.03, 0.95, 0), Mats.flat(Color(0.1, 0.08, 0.06)), false, 40.0)
	map_features.append({"rect": Rect2(pos.x - size.x / 2.0, pos.z - size.z / 2.0, size.x, size.z), "kind": "shed", "label": ""})


func _truck(parent: Node, pos: Vector3, yaw: float, color: Color) -> void:
	# Body sits on four wheels, leaving ~1.15 m underneath to crawl into.
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	parent.add_child(root)
	var paint := Mats.flat(color, 0.5, 0.3)
	var rubber := Mats.flat(Color(0.03, 0.03, 0.03), 0.9)
	for wx in [-0.95, 0.95]:
		for wz in [-1.8, 1.8]:
			var wheel := StaticBody3D.new()
			wheel.collision_layer = LAYER_WORLD
			wheel.collision_mask = 0
			var cs := CollisionShape3D.new()
			var cyl := CylinderShape3D.new()
			cyl.radius = 0.5
			cyl.height = 0.35
			cs.shape = cyl
			wheel.add_child(cs)
			var mi := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.5
			cm.bottom_radius = 0.5
			cm.height = 0.35
			mi.mesh = cm
			mi.material_override = rubber
			wheel.add_child(mi)
			wheel.position = Vector3(wx, 0.5, wz)
			wheel.rotation_degrees.z = 90.0
			root.add_child(wheel)
	_box_m(root, Vector3(2.2, 0.9, 5.0), Vector3(0, 1.6, 0), paint, true)
	_box_m(root, Vector3(2.1, 1.0, 1.9), Vector3(0, 2.55, -1.35), paint, true)
	_box_m(root, Vector3(2.12, 0.55, 1.5), Vector3(0, 2.7, -1.35), Mats.flat(Color(0.02, 0.025, 0.035), 0.08, 0.3), false)
	_box_m(root, Vector3(2.0, 0.12, 2.8), Vector3(0, 2.11, 1.0), Mats.snow(), false)
	_box_m(root, Vector3(1.95, 0.1, 1.8), Vector3(0, 3.1, -1.35), Mats.snow(), false)
	_box_m(root, Vector3(2.3, 0.2, 0.2), Vector3(0, 1.3, -2.55), Mats.flat(Color(0.3, 0.3, 0.3), 0.3, 0.8), false, 50.0)
	for hx in [-0.75, 0.75]:
		_box_m(root, Vector3(0.3, 0.2, 0.05), Vector3(hx, 1.75, -2.52), Mats.flat(Color(0.5, 0.5, 0.45), 0.1, 0.5), false, 50.0)
	var zone := HideZone.new()
	var zs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.4, 1.1, 3.0)
	zs.shape = bs
	zone.add_child(zs)
	zone.position = Vector3(0, 0.55, 0)
	root.add_child(zone)
	map_features.append({"rect": _footprint(pos, 2.2, 5.0, yaw), "kind": "truck", "label": ""})


func _build_street_lamps(parent: Node) -> void:
	var metal := Mats.flat(Color(0.1, 0.1, 0.11), 0.6, 0.4)
	for i in 9:
		var lz := 66.0 - i * 15.0
		var lx := 6.8 if i % 2 == 0 else -6.8
		_box_m(parent, Vector3(0.16, 5.5, 0.16), Vector3(lx, 2.75, lz), metal, true)
		_box_m(parent, Vector3(1.2, 0.12, 0.25), Vector3(lx - signf(lx) * 0.5, 5.5, lz), metal, false)
		_box_m(parent, Vector3(0.5, 0.15, 0.35), Vector3(lx - signf(lx) * 1.0, 5.4, lz), metal, false)
		if i == 1 or i == 5:
			var lamp := FlickerLight.new()
			lamp.light_color = Color(1.0, 0.6, 0.25)
			lamp.omni_range = 13.0
			lamp.base_energy = 1.6
			lamp.light_volumetric_fog_energy = 2.0
			lamp.position = Vector3(lx - signf(lx) * 1.0, 5.2, lz)
			add_child(lamp)
			_box_m(parent, Vector3(0.4, 0.06, 0.25), Vector3(lx - signf(lx) * 1.0, 5.31, lz), Mats.glow(Color(1.0, 0.6, 0.25), 2.0), false)


func _build_power_lines(parent: Node) -> void:
	var wood := Mats.flat(Color(0.16, 0.12, 0.09), 0.95)
	var wire_mat := Mats.flat(Color(0.03, 0.03, 0.03))
	# Along Front Street to the station, and along Elm Street.
	var lines: Array = []
	var front: Array[Vector3] = []
	var z := 72.0
	while z > -60.0:
		front.append(Vector3(-7.4, 0, z))
		z -= 20.0 + rng.randf_range(-2.0, 2.0)
	lines.append(front)
	var elm: Array[Vector3] = []
	var x := -58.0
	while x < 60.0:
		if absf(x) > 9.0:
			elm.append(Vector3(x, 0, 36.2))
		x += 20.0
	lines.append(elm)
	for line in lines:
		var tops: Array[Vector3] = []
		for base in line:
			_box_m(parent, Vector3(0.28, 8.5, 0.28), base + Vector3(0, 4.25, 0), wood, true)
			tops.append(base + Vector3(0, 8.05, 0))
		if line == front:
			tops.append(Vector3(-6.0, 7.5, -65.0))   # into the station
		for i in tops.size() - 1:
			var a0 := tops[i]
			var b0 := tops[i + 1]
			var across := (b0 - a0).cross(Vector3.UP).normalized()
			_box_m(parent, Vector3(0.14, 0.14, 2.4) if absf(across.z) > 0.5 else Vector3(2.4, 0.14, 0.14), a0 + Vector3(0, -0.05, 0), wood, false)
			for off in [-1.0, 0.0, 1.0]:
				var a: Vector3 = a0 + across * off + Vector3(0, 0.08, 0)
				var b: Vector3 = b0 + across * off + Vector3(0, 0.08, 0)
				var mid: Vector3 = (a + b) / 2.0 + Vector3(0, -0.7, 0)
				_wire(parent, a, mid, wire_mat)
				_wire(parent, mid, b, wire_mat)


func _wire(parent: Node, a: Vector3, b: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.025, 0.025, a.distance_to(b))
	mi.mesh = bm
	mi.material_override = mat
	mi.transform = Transform3D(Basis.looking_at(b - a, Vector3.UP), (a + b) * 0.5)
	mi.visibility_range_end = 60.0
	parent.add_child(mi)


func _build_station(parent: Node) -> void:
	var concrete := Mats.flat(Color(0.22, 0.23, 0.24), 0.95)
	_box_m(parent, Vector3(26, 9, 14), Vector3(0, 4.5, -72), Mats.siding(Color(0.24, 0.25, 0.26)), true)
	_box_m(parent, Vector3(27, 0.4, 15), Vector3(0, 9.2, -72), Mats.flat(Color(0.1, 0.1, 0.1)), false)
	_box_m(parent, Vector3(26.5, 0.3, 14.5), Vector3(0, 9.5, -72), Mats.snow(), false)
	_box_m(parent, Vector3(26.2, 0.6, 14.2), Vector3(0, 0.3, -72), concrete, false)
	_cylinder(parent, 3.0, 7.0, Vector3(-17, 3.5, -70), Color(0.3, 0.28, 0.22))
	_cylinder(parent, 3.0, 7.0, Vector3(17, 3.5, -74), Color(0.3, 0.28, 0.22))
	_box_m(parent, Vector3(1.2, 14, 1.2), Vector3(-8, 7, -76), concrete, true)
	_box_m(parent, Vector3(5, 4.5, 0.12), Vector3(-4, 2.25, -64.94), Mats.flat(Color(0.12, 0.13, 0.12), 0.6, 0.5), false)
	for i in 9:
		_box_m(parent, Vector3(5, 0.04, 0.14), Vector3(-4, 0.3 + i * 0.5, -64.9), Mats.flat(Color(0.08, 0.08, 0.08), 0.6, 0.5), false)
	_box_m(parent, Vector3(0.7, 0.9, 0.2), Vector3(3, 1.5, -64.9), Mats.flat(Color(0.25, 0.3, 0.25), 0.5, 0.5), false)
	_taken.append(Rect2(-21, -80, 42, 16))
	map_features.append({"rect": Rect2(-13, -79, 26, 14), "kind": "station", "label": "POWER STATION"})
	landmarks["POWER STATION"] = {"pos": Vector3(0, 0, -72), "yaw": 0.0, "door": Vector3(3, 0, -62.5), "breaker": Vector3(3, 1.0, -63.6), "footprint": Rect2(-13, -79, 26, 14)}
	map_features.append({"rect": Rect2(-20, -73, 6, 6), "kind": "tank", "label": ""})
	map_features.append({"rect": Rect2(14, -77, 6, 6), "kind": "tank", "label": ""})

	var l := OmniLight3D.new()
	l.light_color = Color(0.4, 1.0, 0.5)
	l.light_energy = 0.5
	l.omni_range = 4.0
	l.position = Vector3(3, 2.2, -64.3)
	add_child(l)

	var sign := Label3D.new()
	sign.text = "POWER STATION"
	sign.font_size = 160
	sign.modulate = Color(0.55, 0.58, 0.62)
	sign.position = Vector3(0, 7.4, -64.85)
	add_child(sign)


func _build_bounds(parent: Node) -> void:
	for b in [
		[Vector3(1, 10, 200), Vector3(WORLD.end.x, 5, 0)],
		[Vector3(1, 10, 200), Vector3(WORLD.position.x, 5, 0)],
		[Vector3(200, 10, 1), Vector3(0, 5, WORLD.end.y)],
		[Vector3(200, 10, 1), Vector3(0, 5, WORLD.position.y)],
	]:
		var body := StaticBody3D.new()
		body.collision_layer = LAYER_WORLD
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = b[0]
		cs.shape = bs
		body.add_child(cs)
		body.position = b[1]
		parent.add_child(body)


func _bake_navmesh() -> void:
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = LAYER_WORLD
	nm.agent_radius = 0.5
	nm.agent_height = 2.0
	nm.agent_max_climb = 0.25
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nav_region.navigation_mesh = nm
	nav_region.bake_navigation_mesh(false)


func _make_blood_texture(seed_value: int, trail: bool) -> ImageTexture:
	var r := RandomNumberGenerator.new()
	r.seed = seed_value
	var size := 256
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := Vector2(size / 2.0, size / 2.0)
	for i in 45:
		var p: Vector2
		var rad: float
		if trail:
			p = Vector2(r.randf_range(20, size - 20), c.y + r.randf_range(-14, 14))
			rad = r.randf_range(3, 13)
		else:
			p = c + Vector2(r.randf_range(-1, 1), r.randf_range(-1, 1)).normalized() * pow(r.randf(), 1.6) * 110.0
			rad = r.randf_range(2, 24) * (1.0 - p.distance_to(c) / 150.0)
		var a := r.randf_range(0.6, 0.95)
		for y in range(maxi(0, int(p.y - rad)), mini(size, int(p.y + rad) + 1)):
			for x in range(maxi(0, int(p.x - rad)), mini(size, int(p.x + rad) + 1)):
				var dd := Vector2(x, y).distance_to(p)
				if dd <= rad:
					var e := clampf((rad - dd) / 2.0, 0.0, 1.0) * a
					var prev := img.get_pixel(x, y)
					img.set_pixel(x, y, Color(0.24, 0.005, 0.01, maxf(prev.a, e)))
	return ImageTexture.create_from_image(img)


func _scatter_blood() -> void:
	var tex := [_make_blood_texture(1, false), _make_blood_texture(2, false), _make_blood_texture(3, true)]
	var spots := [
		[Vector3(1.5, 0, 58), 3.0, 0], [Vector3(2.5, 0, 54), 6.0, 2], [Vector3(-4.0, 0, 12), 2.5, 1],
		[Vector3(5.0, 0, -6), 3.5, 0], [Vector3(-2.0, 0, -28), 7.0, 2], [Vector3(3.0, 0, -50), 3.0, 1],
		[Vector3(-20.0, 0, 30.5), 2.5, 1], [Vector3(30.0, 0, -19.5), 3.0, 0], [Vector3(-41.0, 0, 20), 5.0, 2],
		[Vector3(-22.0, 0, -3), 3.0, 0], [Vector3(40.0, 0, 30), 2.5, 1], [Vector3(15.0, 0, 18), 3.5, 0],
	]
	for s in spots:
		var dc := Decal.new()
		var idx: int = s[2]
		dc.texture_albedo = tex[idx]
		var sz: float = s[1]
		dc.size = Vector3(sz, 2.0, sz * (0.45 if idx == 2 else 1.0))
		var pos: Vector3 = s[0]
		dc.position = pos + Vector3(0, 0.5, 0)
		dc.rotation.y = rng.randf() * TAU
		dc.albedo_mix = 0.95
		add_child(dc)


func _box_m(parent: Node, size: Vector3, pos: Vector3, mat: Material, collide: bool, fade := 0.0) -> Node3D:
	var root: Node3D
	if collide:
		var body := StaticBody3D.new()
		body.collision_layer = LAYER_WORLD
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		body.add_child(cs)
		root = body
	else:
		root = Node3D.new()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	if fade > 0.0:
		mi.visibility_range_end = fade
	root.add_child(mi)
	root.position = pos
	parent.add_child(root)
	return root


func _cylinder(parent: Node, radius: float, height: float, pos: Vector3, color: Color) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = LAYER_WORLD
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shp := CylinderShape3D.new()
	shp.radius = radius
	shp.height = height
	cs.shape = shp
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	mi.mesh = cm
	mi.material_override = Mats.flat(color, 0.6, 0.4)
	body.add_child(mi)
	body.position = pos
	parent.add_child(body)



# ------------------------------------------------------------- Svalbard

const TOWN_NAME := "SVARTBYEN"


## Polar bear warning signs at the edges of town, a welcome sign and parked
## snowmobiles: the things every Svalbard settlement has.
func _build_svalbard_props(parent: Node) -> void:
	for sgn in [[Vector3(-8.2, 0, 70), PI / 2.0], [Vector3(8.2, 0, -60), -PI / 2.0], [Vector3(-60, 0, 22), PI / 2.0], [Vector3(60, 0, -28), -PI / 2.0]]:
		_bear_sign(parent, sgn[0], sgn[1])
	var welcome := Label3D.new()
	welcome.text = "VELKOMMEN TIL " + TOWN_NAME + "\nSVALBARD"
	welcome.font_size = 64
	welcome.modulate = Color(0.75, 0.75, 0.7)
	welcome.position = Vector3(8.0, 2.6, 76)
	welcome.rotation.y = -PI / 2.0
	add_child(welcome)
	_box_m(parent, Vector3(0.15, 2.4, 0.15), Vector3(8.2, 1.2, 74.6), Mats.flat(Color(0.15, 0.12, 0.1)), true)
	_box_m(parent, Vector3(0.15, 2.4, 0.15), Vector3(8.2, 1.2, 77.4), Mats.flat(Color(0.15, 0.12, 0.1)), true)
	_box_m(parent, Vector3(0.08, 1.0, 3.2), Vector3(8.15, 2.6, 76), Mats.flat(Color(0.12, 0.16, 0.22)), false)
	# Snowmobiles parked beside houses.
	var colors := [Color(0.6, 0.08, 0.06), Color(0.1, 0.12, 0.14), Color(0.65, 0.5, 0.05), Color(0.1, 0.2, 0.45)]
	var placed := 0
	for b in buildings:
		if placed >= 16 or rng.randf() > 0.4:
			continue
		var root: Node3D = b["root"]
		var d: float = b["d"]
		var w: float = b["w"]
		var local := Vector3(-d / 2.0 - 1.2, 0, (w / 2.0 - 1.2) * (1.0 if rng.randf() < 0.5 else -1.0))
		var world := root.to_global(local) if root.is_inside_tree() else (b["pos"] as Vector3) + local.rotated(Vector3.UP, b["yaw"])
		var fp := Rect2(world.x - 1.4, world.z - 1.4, 2.8, 2.8)
		var on_street := false
		for st in STREETS:
			if fp.intersects(st["rect"]):
				on_street = true
		if on_street:
			continue
		_snowmobile(parent, world, (b["yaw"] as float) + rng.randf_range(-0.4, 0.4), colors[rng.randi() % colors.size()])
		placed += 1


func _bear_sign(parent: Node, pos: Vector3, yaw: float) -> void:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	parent.add_child(root)
	_box_m(root, Vector3(0.1, 2.6, 0.1), Vector3(0, 1.3, 0), Mats.flat(Color(0.5, 0.5, 0.5), 0.4, 0.7), true)
	for layer in [[Vector3(1.3, 1.15, 0.04), Color(0.7, 0.06, 0.05), 0.0], [Vector3(1.0, 0.86, 0.05), Color(0.85, 0.84, 0.8), 0.02]]:
		var tri := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = layer[0]
		tri.mesh = pm
		tri.material_override = Mats.flat(layer[1], 0.6)
		tri.position = Vector3(0, 2.75 if layer[2] == 0.0 else 2.7, -0.06 - layer[2])
		root.add_child(tri)
	# A bear walking left, in black, built from a few shapes.
	var black := Mats.flat(Color(0.03, 0.03, 0.03), 0.8)
	_box_m(root, Vector3(0.36, 0.14, 0.02), Vector3(0.02, 2.58, -0.1), black, false)
	_box_m(root, Vector3(0.1, 0.09, 0.02), Vector3(-0.2, 2.64, -0.1), black, false)
	for lx in [-0.1, 0.12]:
		_box_m(root, Vector3(0.05, 0.1, 0.02), Vector3(lx, 2.47, -0.1), black, false)
	var txt := Label3D.new()
	txt.text = "ISBJØRNFARE\nPOLAR BEARS"
	txt.font_size = 36
	txt.modulate = Color(0.85, 0.84, 0.8)
	txt.position = Vector3(0, 1.85, -0.07)
	txt.rotation.y = PI
	root.add_child(txt)


func _snowmobile(parent: Node, pos: Vector3, yaw: float, color: Color) -> void:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	parent.add_child(root)
	var paint := Mats.flat(color, 0.35, 0.3)
	var dark := Mats.flat(Color(0.04, 0.04, 0.04), 0.8)
	_box_m(root, Vector3(1.0, 0.5, 2.6), Vector3(0, 0.45, 0), dark, true)          # track tunnel
	_box_m(root, Vector3(0.95, 0.45, 1.0), Vector3(0, 0.75, -0.9), paint, false)    # hood
	_box_m(root, Vector3(0.5, 0.2, 1.1), Vector3(0, 0.82, 0.45), Mats.flat(Color(0.08, 0.07, 0.07), 0.9), false)  # seat
	_box_m(root, Vector3(0.7, 0.35, 0.04), Vector3(0, 1.1, -0.55), Mats.flat(Color(0.2, 0.25, 0.3), 0.05, 0.3), false)  # windshield
	_box_m(root, Vector3(0.8, 0.05, 0.08), Vector3(0, 1.05, -0.35), dark, false)    # handlebar
	for sx in [-0.4, 0.4]:
		_box_m(root, Vector3(0.12, 0.05, 1.1), Vector3(sx, 0.08, -1.3), dark, false)  # skis
	_box_m(root, Vector3(0.9, 0.08, 1.9), Vector3(0, 0.95, 0.1), Mats.snow(), false, 50.0)


## Flat-topped Arctic mountains ringing the valley. Mostly lost in the fog in
## play; visible on the title screen and in the intro.
func _build_backdrop() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 78
	for i in 18:
		var a := TAU * i / 18.0 + r.randf_range(-0.1, 0.1)
		var dist := r.randf_range(170.0, 240.0)
		var m := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		var base := r.randf_range(45.0, 80.0)
		cm.bottom_radius = base
		cm.top_radius = base * r.randf_range(0.3, 0.55)
		cm.height = r.randf_range(40.0, 75.0)
		cm.radial_segments = 7
		cm.rings = 2
		m.mesh = cm
		m.material_override = Mats.snow(false, Color(0.55, 0.6, 0.7))
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.position = Vector3(cos(a) * dist, cm.height / 2.0 - 4.0, sin(a) * dist)
		m.rotation.y = r.randf() * TAU
		add_child(m)


# ------------------------------------------------------------- dressing

## Random set dressing so each day (and each play) looks different:
## blood on the snow, small fires, frozen bodies. Avoids buildings, the given
## points (objectives, start) and keeps fires to `fires` lights.
## Call after the day has placed its objectives and before bake_navmesh().
func scatter_dressing(seed_value: int, blood: int, fires: int, corpses: int, avoid: Array) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = seed_value
	var tex := [_make_blood_texture(seed_value + 11, false), _make_blood_texture(seed_value + 12, false), _make_blood_texture(seed_value + 13, true)]
	var used: Array[Vector3] = []
	for i in blood:
		var p := _random_spot(r, avoid + used, 1.0, true)
		if p == Vector3.INF:
			continue
		var dc := Decal.new()
		var idx := r.randi() % 3
		dc.texture_albedo = tex[idx]
		var sz := r.randf_range(2.0, 6.5)
		dc.size = Vector3(sz, 2.0, sz * (0.45 if idx == 2 else 1.0))
		dc.position = p + Vector3(0, 0.5, 0)
		dc.rotation.y = r.randf() * TAU
		dc.albedo_mix = 0.95
		add_child(dc)
	for i in fires:
		var p := _random_spot(r, avoid + used, 3.0, r.randf() < 0.5)
		if p == Vector3.INF:
			continue
		used.append(p)
		_fire(nav_region, p, r)
	for i in corpses:
		var p := _random_spot(r, avoid + used, 2.0, true)
		if p == Vector3.INF:
			continue
		used.append(p)
		_frozen_body(self, p, r.randf() * TAU, r.randi() % 4, r)
		if r.randf() < 0.6:
			var dc := Decal.new()
			dc.texture_albedo = tex[r.randi() % 2]
			dc.size = Vector3(2.2, 2.0, 2.2)
			dc.position = p + Vector3(0, 0.5, 0)
			dc.modulate = Color(0.6, 0.6, 0.7)
			add_child(dc)


func _random_spot(r: RandomNumberGenerator, avoid: Array, clearance: float, allow_street: bool) -> Vector3:
	for attempt in 60:
		var p: Vector3
		var pick := r.randf()
		if pick < 0.45 and not alleys.is_empty():
			p = alleys[r.randi() % alleys.size()] + Vector3(r.randf_range(-1.5, 1.5), 0, r.randf_range(-1.5, 1.5))
		elif pick < 0.75 and allow_street:
			var st: Dictionary = STREETS[r.randi() % STREETS.size()]
			var rect: Rect2 = st["rect"]
			p = Vector3(r.randf_range(rect.position.x + 1, rect.end.x - 1), 0, r.randf_range(rect.position.y + 1, rect.end.y - 1))
		else:
			p = Vector3(r.randf_range(WORLD.position.x + 6, WORLD.end.x - 6), 0, r.randf_range(WORLD.position.y + 20, WORLD.end.y - 6))
		p.y = 0.0
		var fp := Rect2(p.x - clearance, p.z - clearance, clearance * 2.0, clearance * 2.0)
		var ok := WORLD.grow(-4.0).encloses(fp)
		if ok and not allow_street:
			for st in STREETS:
				if fp.intersects(st["rect"]):
					ok = false
		if ok:
			for t in _taken:
				if fp.intersects(t):
					ok = false
					break
		if ok:
			for a in avoid:
				if Vector2(p.x - a.x, p.z - a.z).length() < clearance + 3.0:
					ok = false
					break
		if ok:
			return p
	return Vector3.INF


## A burning oil drum or a burning debris pile: flames, smoke, warm light, crackle.
func _fire(parent: Node, pos: Vector3, r: RandomNumberGenerator) -> void:
	var drum := r.randf() < 0.55
	var flame_y := 1.0
	if drum:
		_cylinder(parent, 0.32, 0.95, pos + Vector3(0, 0.475, 0), Color(0.18, 0.12, 0.08))
	else:
		flame_y = 0.4
		for i in 5:
			var b := _box_m(parent, Vector3(r.randf_range(0.6, 1.4), 0.15, r.randf_range(0.15, 0.3)), pos + Vector3(r.randf_range(-0.4, 0.4), 0.1 + i * 0.07, r.randf_range(-0.4, 0.4)), Mats.flat(Color(0.05, 0.035, 0.03), 0.95), i == 0)
			b.rotation.y = r.randf() * TAU
	# Flames.
	var flames := GPUParticles3D.new()
	flames.amount = 40
	flames.lifetime = 0.65
	flames.position = pos + Vector3(0, flame_y, 0)
	flames.visibility_aabb = AABB(Vector3(-2, -1, -2), Vector3(4, 5, 4))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.25 if drum else 0.45
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 12.0
	pm.initial_velocity_min = 0.35
	pm.initial_velocity_max = 0.9
	pm.gravity = Vector3(0, 0.4, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.2
	var grad := Gradient.new()
	# Set all stops explicitly: add_point() then set_color(1) would recolour
	# the middle stop and leave the default white end (flames blew out white).
	grad.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	grad.colors = PackedColorArray([Color(0.9, 0.6, 0.25, 0.9), Color(0.85, 0.3, 0.06, 0.7), Color(0.4, 0.06, 0.02, 0.0)])
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.6))
	sc.add_point(Vector2(0.3, 1.0))
	sc.add_point(Vector2(1, 0.1))
	var sct := CurveTexture.new()
	sct.curve = sc
	pm.scale_curve = sct
	flames.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.4, 0.55)
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	fm.vertex_color_use_as_albedo = true
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.albedo_texture = _soft_dot()
	q.material = fm
	flames.draw_pass_1 = q
	add_child(flames)
	# Smoke.
	var smoke := GPUParticles3D.new()
	smoke.amount = 16
	smoke.lifetime = 4.0
	smoke.position = pos + Vector3(0, flame_y + 0.6, 0)
	smoke.visibility_aabb = AABB(Vector3(-4, -1, -4), Vector3(8, 10, 8))
	var sp := ParticleProcessMaterial.new()
	sp.direction = Vector3(0.2, 1, 0)
	sp.spread = 15.0
	sp.initial_velocity_min = 0.6
	sp.initial_velocity_max = 1.0
	sp.gravity = Vector3(0.3, 0.2, 0)
	sp.scale_min = 1.0
	sp.scale_max = 2.5
	var sg := Gradient.new()
	sg.set_color(0, Color(0.1, 0.09, 0.08, 0.5))
	sg.set_color(1, Color(0.1, 0.1, 0.1, 0.0))
	var sgt := GradientTexture1D.new()
	sgt.gradient = sg
	sp.color_ramp = sgt
	smoke.process_material = sp
	var sq := QuadMesh.new()
	sq.size = Vector2(1.0, 1.0)
	var sm := StandardMaterial3D.new()
	sm.albedo_texture = _soft_dot()
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.vertex_color_use_as_albedo = true
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sq.material = sm
	smoke.draw_pass_1 = sq
	add_child(smoke)
	# Light and sound.
	var l := FireLight.new()
	l.light_color = Color(1.0, 0.55, 0.2)
	l.base_energy = 2.2
	l.omni_range = 9.0
	l.light_volumetric_fog_energy = 1.5
	l.shadow_enabled = true
	l.position = pos + Vector3(0, flame_y + 0.5, 0)
	add_child(l)
	var snd := AudioStreamPlayer3D.new()
	var st := (Sfx.get_stream("fire_crackle") as AudioStreamWAV).duplicate() as AudioStreamWAV
	st.loop_mode = AudioStreamWAV.LOOP_FORWARD
	st.loop_begin = 0
	st.loop_end = int(st.get_length() * st.mix_rate)
	snd.stream = st
	snd.unit_size = 3.0
	snd.max_distance = 25.0
	snd.autoplay = true
	snd.position = pos + Vector3(0, 0.8, 0)
	add_child(snd)
	map_features.append({"rect": Rect2(pos.x - 0.8, pos.z - 0.8, 1.6, 1.6), "kind": "fire", "label": ""})


static var _dot: GradientTexture2D

## Soft round sprite for flames and smoke.
static func _soft_dot() -> GradientTexture2D:
	if _dot == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		_dot = GradientTexture2D.new()
		_dot.gradient = g
		_dot.fill = GradientTexture2D.FILL_RADIAL
		_dot.fill_from = Vector2(0.5, 0.5)
		_dot.fill_to = Vector2(0.5, 0.0)
		_dot.width = 64
		_dot.height = 64
	return _dot


## A townsperson frozen where they fell, under a crust of frost and drifted snow.
## Poses: 0 face down, 1 curled on the side, 2 sitting slumped, 3 half buried.
func _frozen_body(parent: Node, pos: Vector3, yaw: float, pose: int, r: RandomNumberGenerator) -> void:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	parent.add_child(root)
	var frost := Color(0.72, 0.78, 0.86)
	var coat_colors := [Color(0.5, 0.14, 0.1), Color(0.16, 0.3, 0.42), Color(0.2, 0.2, 0.18), Color(0.58, 0.44, 0.12), Color(0.18, 0.34, 0.24)]
	var coat := Mats.flat((coat_colors[r.randi() % coat_colors.size()] as Color).lerp(frost, 0.4), 0.55)
	var pants := Mats.flat(Color(0.12, 0.13, 0.16).lerp(frost, 0.35), 0.6)
	var skin := Mats.flat(Color(0.6, 0.66, 0.74), 0.35)
	var hair := Mats.flat(Color(0.2, 0.17, 0.14).lerp(frost, 0.5), 0.6)
	var snow := Mats.snow()
	var parts := []
	match pose:
		0:  # face down, one arm reaching forward
			parts = [
				[_cap(0.18, 0.7), coat, Vector3(0, 0.16, 0), Vector3(90, 0, 0)],
				[_cap(0.07, 0.85), pants, Vector3(-0.1, 0.1, 0.75), Vector3(90, 0, 4)],
				[_cap(0.07, 0.85), pants, Vector3(0.12, 0.1, 0.72), Vector3(90, 0, -8)],
				[_sph(0.11), hair, Vector3(0, 0.14, -0.5), Vector3.ZERO],
				[_cap(0.055, 0.6), coat, Vector3(-0.3, 0.08, -0.65), Vector3(90, 20, 0)],
				[_cap(0.055, 0.55), coat, Vector3(0.28, 0.08, -0.1), Vector3(90, -30, 0)],
			]
		1:  # curled on the side
			parts = [
				[_cap(0.18, 0.65), coat, Vector3(0, 0.2, 0), Vector3(0, 0, 90)],
				[_cap(0.07, 0.5), pants, Vector3(0.35, 0.12, -0.25), Vector3(0, 50, 90)],
				[_cap(0.07, 0.5), pants, Vector3(0.45, 0.25, -0.15), Vector3(0, 60, 90)],
				[_sph(0.11), skin, Vector3(-0.45, 0.2, -0.12), Vector3.ZERO],
				[_sph(0.115), hair, Vector3(-0.47, 0.23, -0.05), Vector3.ZERO],
				[_cap(0.055, 0.45), coat, Vector3(-0.15, 0.3, -0.2), Vector3(0, -40, 90)],
			]
		2:  # sitting slumped, head on chest
			parts = [
				[_cap(0.18, 0.62), coat, Vector3(0, 0.42, 0.05), Vector3(-20, 0, 0)],
				[_cap(0.07, 0.8), pants, Vector3(-0.1, 0.1, -0.35), Vector3(90, 0, 0)],
				[_cap(0.07, 0.8), pants, Vector3(0.12, 0.1, -0.38), Vector3(90, 8, 0)],
				[_sph(0.11), skin, Vector3(0, 0.74, -0.06), Vector3.ZERO],
				[_sph(0.115), hair, Vector3(0, 0.79, 0.0), Vector3.ZERO],
				[_cap(0.055, 0.5), coat, Vector3(-0.24, 0.35, -0.08), Vector3(-30, 0, 10)],
				[_cap(0.055, 0.5), coat, Vector3(0.24, 0.35, -0.08), Vector3(-30, 0, -10)],
			]
		_:  # half buried: shoulder, head and one arm out of a drift
			parts = [
				[_cap(0.17, 0.5), coat, Vector3(0, 0.12, 0), Vector3(90, 0, 20)],
				[_sph(0.11), hair, Vector3(0.05, 0.16, -0.38), Vector3.ZERO],
				[_cap(0.055, 0.6), coat, Vector3(0.35, 0.18, -0.35), Vector3(60, -35, 0)],
			]
	for prt in parts:
		var mi := MeshInstance3D.new()
		mi.mesh = prt[0]
		mi.material_override = prt[1]
		mi.position = prt[2]
		mi.rotation_degrees = prt[3]
		mi.visibility_range_end = 60.0
		root.add_child(mi)
	# Drifted snow over part of the body.
	var drift := MeshInstance3D.new()
	var dm := SphereMesh.new()
	dm.radius = 1.0
	dm.height = 2.0
	drift.mesh = dm
	drift.material_override = snow
	drift.scale = Vector3(0.6, 0.18 if pose != 3 else 0.32, 0.8)
	drift.position = Vector3(r.randf_range(-0.2, 0.2), 0.0, 0.5 if pose == 0 else 0.0)
	root.add_child(drift)
	map_features.append({"rect": Rect2(pos.x - 0.5, pos.z - 0.5, 1.0, 1.0), "kind": "body", "label": ""})


func _cap(radius: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = radius
	m.height = h
	m.radial_segments = 10
	m.rings = 3
	return m


func _sph(radius: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = 12
	m.rings = 6
	return m
