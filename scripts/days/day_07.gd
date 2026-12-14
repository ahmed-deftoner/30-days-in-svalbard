extends DayBase
## Day 7 - Dead Air: find a battery, a transmitter valve and an antenna lead
## (one each in HARDWARE, POST OFFICE and POLICE, at random spots drawn from an
## ItemPool), fit them to the set in the RADIO shop and broadcast for help.
## Holding the microphone key is loud. Nobody answers: only static
## (sets GameState.flags["radio_static"]).
## Optional: the shotgun and 4 shells from the POLICE gun locker
## (flags["has_shotgun"], flags["shells"]).

const PART_BUILDINGS := ["HARDWARE", "POST OFFICE", "POLICE"]
const PARTS := [
	{"id": "battery", "label": "battery", "color": Color(0.55, 0.95, 0.6),
		"found": "A heavy 12-volt battery from the back stock. Still holds a charge."},
	{"id": "valve", "label": "valve", "color": Color(1.0, 0.6, 0.25),
		"found": "A boxed transmitter valve, all glass and fine wire. Don't drop it."},
	{"id": "lead", "label": "antenna lead", "color": Color(0.95, 0.78, 0.4),
		"found": "A coil of shielded antenna lead. Enough to reach the roof mast."},
]
const BROADCAST_TIME := 9.0
const BROADCAST_NOISE := 26.0       # radius of every hold-E pulse (0.5 s apart)

var pool: ItemPool
var _carried: Array[String] = []    # part ids picked up, not fitted yet
var _fitted: Array[String] = []
var _radio_root: Node3D
var _radio_ft := 0.0
var _radio_info: Dictionary
var _radio_it: Interactable
var _dial: MeshInstance3D
var _shotgun_it: Interactable
var _shotgun_node: Node3D
var _static: AudioStreamPlayer
var _voice: AudioStreamPlayer
var _ending := false
var _told_radio := false
var _told_broadcast := false
var _shrieked := false


func _init() -> void:
	day_number = 7
	day_title = "DEAD AIR"
	subtitle = "12 February. Twenty-four days of dark left."
	map_legend = "search around here"
	briefing = """The phones have been dead for a week. The set in the radio shop on Front Street could still reach the mainland, but somebody gutted it: no battery, no valve, and the antenna lead is gone.

Somebody in the attic swears there is still stock out there. A battery in the HARDWARE back room, a valve the shop sent to the POST OFFICE for repair, a spool of lead at the POLICE station. Nobody remembers where exactly. I've circled what we know.

The others will wait in the attic. You're the chief. This one's yours.

YOUR TASK
•  Find the battery, the valve and the antenna lead (red circles on the map).
•  Fit them to the transmitter in the RADIO shop.
•  Hold E on the microphone to call for help. It is loud.
•  Optional: the station gun locker still has the shotgun and a few shells (!).

WASD move  ·  Shift sprint  ·  Ctrl/C crouch  ·  F torch  ·  E use  ·  X spray  ·  M map"""


func setup_day() -> void:
	GameState.ensure_defaults(day_number)
	pool = ItemPool.new()

	var attic: Dictionary = town.landmarks["ATTIC HOUSE"]
	player_start = (attic["door"] as Vector3) + Vector3(0, 0.1, 0)
	player_yaw = 0.0
	# Two default patrol homes sit right on top of the hardware store and the
	# attic door; move them onto open ground.
	vampire_spawns = [
		Vector3(20, 0, 42), Vector3(-26, 0, 46), Vector3(-44, 0, -8), Vector3(3, 0, -8),
		Vector3(40, 0, -12), Vector3(-22, 0, -36), Vector3(18, 0, -44), Vector3(0, 0, -58),
	]

	# Interiors and candidate spots, one part per building.
	var areas := {}
	for b in PART_BUILDINGS:
		areas[b] = _build_part_building(b)
	var picks := pool.pick_per_area(areas, 1)
	var order := pool.shuffled(PARTS)
	for i in PART_BUILDINGS.size():
		var b: String = PART_BUILDINGS[i]
		var got: Array = picks[b]
		if got.is_empty():
			push_warning("Day 7: no spot for a part in %s" % b)
			continue
		var part: Dictionary = order[i]
		var pos := ItemPool.pos_of(got[0])
		var it := _add_part(pos, part)
		var mark := pool.rough_mark(pos, 10.0, 6.0, "?")
		map_marks.append(mark)
		it.set_meta("mark", mark)

	_build_radio_shop()
	var rd: Vector3 = _radio_info["door"]
	map_marks.append({"pos": Vector2(rd.x, rd.z), "radius": 5.0, "label": "RADIO"})
	if not GameState.flags.get("has_shotgun", false):
		var pd: Vector3 = town.landmarks["POLICE"]["door"]
		map_marks.append({"pos": Vector2(pd.x, pd.z) + Vector2(0, -3), "radius": 3.0, "label": "!"})


func after_setup() -> void:
	_static = AudioStreamPlayer.new()
	var s := Sfx.get_stream("day07_static")
	if s is AudioStreamWAV:
		var w := s as AudioStreamWAV
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = int(w.get_length() * w.mix_rate)
	_static.stream = s
	_static.volume_db = -20.0
	add_child(_static)
	_voice = AudioStreamPlayer.new()
	_voice.stream = Sfx.get_stream("day07_voice")
	_voice.volume_db = 0.0
	add_child(_voice)
	_update_objective()


func on_day_started() -> void:
	var who: String = "Henrik" if GameState.survivors.has("Henrik") else (GameState.survivors[0] if not GameState.survivors.is_empty() else "")
	if who != "":
		get_tree().create_timer(6.5).timeout.connect(hint.bind(
			"%s (from the attic hatch):  \"If anyone's still listening out there, make them hear us.\"" % who, 5.0))


func day_process(_delta: float) -> void:
	if _radio_root == null or _ending:
		return
	var near_radio := player.global_position.distance_to(_radio_it.global_position) < 4.5
	if near_radio and not _told_radio and _fitted.size() + _carried.size() < PARTS.size():
		_told_radio = true
		hint("The transmitter. Battery bay empty, valve socket empty, no lead to the mast.", 5.0)
	# Keying the mic: static swells while E is held.
	if _radio_it.hold_time > 0.0 and _radio_it.progress > 0.0:
		var k := clampf(_radio_it.progress / BROADCAST_TIME, 0.0, 1.0)
		if not _static.playing:
			_static.play()
		_static.volume_db = lerpf(-16.0, -3.0, k)
		if not _told_broadcast:
			_told_broadcast = true
			hint("\"This is the Svartbyen police. Anyone on this frequency...\"", 4.0)
		if k > 0.45 and not _shrieked:
			_shrieked = true
			_shriek_outside()
	elif _static.playing:
		_static.stop()


func _update_objective() -> void:
	var missing: Array[String] = []
	for p in PARTS:
		var id: String = p["id"]
		if not _carried.has(id) and not _fitted.has(id):
			missing.append(p["label"])
	if not missing.is_empty():
		objective("Find the radio parts (%d/%d): %s" % [PARTS.size() - missing.size(), PARTS.size(), ", ".join(missing)])
	elif not _carried.is_empty():
		objective("Take the parts to the RADIO shop on Front Street")
	else:
		objective("Hold E at the transmitter to call for help")


# ---------------------------------------------------------------- parts

func _add_part(pos: Vector3, part: Dictionary) -> Interactable:
	var col: Color = part["color"]
	var it := add_interactable(pos, "E  -  take the %s" % part["label"], 1.6)
	var spin := Node3D.new()
	it.add_child(spin)
	it.spin_node = spin
	var glow := Mats.glow(col, 1.1)
	var dark := Mats.flat(Color(0.08, 0.08, 0.09), 0.6, 0.3)
	match String(part["id"]):
		"battery":
			_mesh(spin, _boxm(Vector3(0.3, 0.2, 0.18)), dark, Vector3.ZERO)
			_mesh(spin, _boxm(Vector3(0.31, 0.05, 0.19)), glow, Vector3(0, 0.03, 0))
			for x in [-0.09, 0.09]:
				_mesh(spin, _cylm(0.025, 0.05), glow, Vector3(x, 0.12, 0))
		"valve":
			_mesh(spin, _cylm(0.06, 0.05), dark, Vector3(0, -0.07, 0))
			_mesh(spin, _cylm(0.05, 0.2), glow, Vector3(0, 0.06, 0))
		_:
			var tm := TorusMesh.new()
			tm.inner_radius = 0.07
			tm.outer_radius = 0.13
			_mesh(spin, tm, glow, Vector3.ZERO)
			var tail := _mesh(spin, _cylm(0.015, 0.25), dark, Vector3(0.12, 0.05, 0))
			tail.rotation.z = 0.9
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = 0.45
	l.omni_range = 3.0
	it.add_child(l)
	it.interacted.connect(_on_part_taken.bind(part))
	return it


func _on_part_taken(source: Interactable, part: Dictionary) -> void:
	_carried.append(String(part["id"]))
	if source.has_meta("mark"):
		map_marks.erase(source.get_meta("mark"))
	source.queue_free()
	hint(String(part["found"]), 4.0)
	_update_objective()


## Hollows out a part building, furnishes it, and returns its candidate spots:
## a few inside, one behind the building, and the alleys either side.
func _build_part_building(b_name: String) -> Array:
	var info: Dictionary = town.landmarks[b_name]
	var root := town.make_enterable(info)
	var d: float = info["d"]
	var w: float = info["w"]
	var dz: float = info["dz"]
	var ft: float = info.get("floor_top", Town.FLOOR_Y + 0.3)
	var out: Array = []
	var wood := Mats.flat(Color(0.24, 0.17, 0.11), 0.85)
	var x0 := -d / 2.0 + 2.0
	var x1 := d / 2.0 - 0.8

	if b_name == "POLICE":
		# One wall of shelving on the side away from the door, a desk, the gun locker.
		var side := -signf(dz) if absf(dz) > 0.01 else 1.0
		_shelf(root, x0, x1, side, w, ft)
		out.append({"pos": root.to_global(Vector3(lerpf(x0, x1, 0.35), ft + 1.12, side * (w / 2.0 - 0.6))), "inside": true})
		var desk := Vector3(-0.4, ft, -side * (w / 2.0 - 1.8))
		_prop(root, Vector3(0.9, 0.06, 1.8), desk + Vector3(0, 0.78, 0), wood, true)
		_prop(root, Vector3(0.85, 0.72, 0.5), desk + Vector3(0, 0.38, 0.6), wood, false)
		out.append({"pos": root.to_global(desk + Vector3(0, 0.92, -0.4)), "inside": true})
		out.append({"pos": root.to_global(Vector3(d / 2.0 - 0.8, ft + 0.15, side * (w / 2.0 - 1.0))), "inside": true})
		_build_gun_locker(root, d, ft)
	else:
		# A shop: shelving down both side walls, a counter across the back.
		for side in [-1.0, 1.0]:
			_shelf(root, x0, x1, side, w, ft)
		var cx := d / 2.0 - 2.6
		_prop(root, Vector3(0.6, 1.0, w * 0.4), Vector3(cx, ft + 0.5, 0), wood, true)
		_prop(root, Vector3(0.7, 0.05, w * 0.4 + 0.1), Vector3(cx, ft + 1.02, 0), Mats.flat(Color(0.15, 0.11, 0.08), 0.7), false)
		out.append({"pos": root.to_global(Vector3(lerpf(x0, x1, 0.7), ft + 1.12, -(w / 2.0 - 0.6))), "inside": true})
		out.append({"pos": root.to_global(Vector3(lerpf(x0, x1, 0.25), ft + 1.12, w / 2.0 - 0.6)), "inside": true})
		out.append({"pos": root.to_global(Vector3(cx, ft + 1.15, w * 0.12)), "inside": true})
		out.append({"pos": root.to_global(Vector3(d / 2.0 - 1.0, ft + 0.15, -w * 0.1)), "inside": true})

	# Outside: behind the back wall and in the alleys beside the building.
	var bz := pool.rng.randf_range(-w * 0.3, w * 0.3)
	var back := root.to_global(Vector3(d / 2.0 + 1.3, 0.0, bz))
	back.y = 0.5
	out.append({"pos": back, "inside": false})
	_crate(back)
	var bp: Vector3 = info["pos"]
	for a in town.alleys:
		if absf(a.x - bp.x) < 3.0 and absf(a.z - bp.z) < w / 2.0 + 6.0:
			var ap := Vector3(a.x, 0.5, a.z)
			out.append({"pos": ap, "inside": false})
	return out


func _shelf(root: Node3D, x0: float, x1: float, side: float, w: float, ft: float) -> void:
	var span := x1 - x0
	var cx := (x0 + x1) / 2.0
	var z := side * (w / 2.0 - 0.15 - 0.25)
	var wood := Mats.flat(Color(0.2, 0.15, 0.1), 0.9)
	var body := _prop(root, Vector3(span, 1.9, 0.5), Vector3(cx, ft + 0.95, z), wood, true)
	for c in body.get_children():
		if c is MeshInstance3D:
			(c as MeshInstance3D).visible = false
	_prop(root, Vector3(span, 1.9, 0.04), Vector3(cx, ft + 0.95, z + side * 0.23), wood, false)
	for y in [0.35, 1.0, 1.65]:
		_prop(root, Vector3(span, 0.04, 0.5), Vector3(cx, ft + y, z), wood, false)
	for x in [x0, x1]:
		_prop(root, Vector3(0.05, 1.9, 0.5), Vector3(x, ft + 0.95, z), wood, false)
	# A few boxes and tins so the shelves aren't bare.
	var junk := [Mats.flat(Color(0.35, 0.3, 0.22), 0.9), Mats.flat(Color(0.25, 0.28, 0.3), 0.5, 0.4), Mats.flat(Color(0.4, 0.18, 0.12), 0.8)]
	var n := int(span / 0.7)
	for i in n:
		if pool.rng.randf() < 0.35:
			continue
		var s := Vector3(pool.rng.randf_range(0.2, 0.45), pool.rng.randf_range(0.15, 0.4), pool.rng.randf_range(0.2, 0.35))
		var y: float = [0.35, 1.0, 1.65][pool.rng.randi() % 3]
		var x := x0 + 0.3 + (span - 0.6) * (i + 0.5) / n
		_prop(root, s, Vector3(x, ft + y + 0.02 + s.y / 2.0, z + side * 0.05), junk[pool.rng.randi() % junk.size()], false)


## A wooden crate in the snow so outdoor spots read as "somebody left this here".
func _crate(pos: Vector3) -> void:
	add_box(Vector3(0.7, 0.45, 0.55), Vector3(pos.x, 0.22, pos.z + 0.5), Mats.flat(Color(0.25, 0.19, 0.12), 0.9), false)


# ------------------------------------------------------------ the shotgun

func _build_gun_locker(root: Node3D, d: float, ft: float) -> void:
	var steel := Mats.flat(Color(0.2, 0.22, 0.24), 0.45, 0.7)
	var x := d / 2.0 - 0.3
	_prop(root, Vector3(0.45, 2.0, 1.2), Vector3(x, ft + 1.0, 0), steel, true)
	# Open door swung against the wall.
	var door := _prop(root, Vector3(0.04, 1.9, 1.15), Vector3(x - 0.75, ft + 1.0, 0.85), steel, false)
	door.rotation.y = -1.2
	if GameState.flags.get("has_shotgun", false):
		return
	_shotgun_node = Node3D.new()
	_shotgun_node.position = Vector3(x - 0.25, ft + 1.1, -0.15)
	root.add_child(_shotgun_node)
	var gun_steel := Mats.flat(Color(0.06, 0.06, 0.07), 0.35, 0.8)
	var gun_wood := Mats.flat(Color(0.3, 0.17, 0.08), 0.7)
	town._box_m(_shotgun_node, Vector3(0.05, 0.75, 0.05), Vector3(0, 0.35, 0), gun_steel, false, 30.0)
	town._box_m(_shotgun_node, Vector3(0.06, 0.25, 0.07), Vector3(0, 0.1, 0.0), gun_wood, false, 30.0)
	town._box_m(_shotgun_node, Vector3(0.07, 0.42, 0.11), Vector3(0, -0.3, 0.02), gun_wood, false, 30.0)
	town._box_m(_shotgun_node, Vector3(0.2, 0.1, 0.12), Vector3(-0.05, -0.68, 0.32), Mats.flat(Color(0.55, 0.08, 0.06), 0.8), false, 30.0)
	_shotgun_it = add_interactable(root.to_global(Vector3(x - 0.6, ft + 1.0, 0)), "E  -  take the shotgun and the shells", 1.5)
	_shotgun_it.interacted.connect(_on_shotgun)


func _on_shotgun(_source: Interactable) -> void:
	GameState.flags["has_shotgun"] = true
	GameState.flags["shells"] = 4
	_shotgun_it.enabled = false
	_shotgun_it.queue_free()
	_shotgun_node.queue_free()
	for m in map_marks.duplicate():
		if m.get("label", "") == "!":
			map_marks.erase(m)
	hint("Pump shotgun, four shells. Four. Not something to waste.", 4.5)


# ------------------------------------------------------------ the radio

func _build_radio_shop() -> void:
	_radio_info = town.landmarks["RADIO"]
	var root := town.make_enterable(_radio_info)
	_radio_root = root
	var d: float = _radio_info["d"]
	var w: float = _radio_info["w"]
	var ft: float = _radio_info.get("floor_top", Town.FLOOR_Y + 0.3)
	_radio_ft = ft
	for side in [-1.0, 1.0]:
		_shelf(root, -d / 2.0 + 2.0, d / 2.0 - 1.6, side, w, ft)
	var wood := Mats.flat(Color(0.22, 0.16, 0.1), 0.85)
	var metal := Mats.flat(Color(0.28, 0.3, 0.27), 0.5, 0.5)
	var bx := d / 2.0 - 0.5
	_prop(root, Vector3(0.8, 0.9, 2.6), Vector3(bx, ft + 0.45, 0), wood, true)
	_prop(root, Vector3(0.5, 0.6, 1.0), Vector3(bx + 0.1, ft + 1.2, 0), metal, false)
	_dial = MeshInstance3D.new()
	var dm := BoxMesh.new()
	dm.size = Vector3(0.02, 0.16, 0.5)
	_dial.mesh = dm
	_dial.material_override = Mats.flat(Color(0.05, 0.05, 0.05), 0.3)
	_dial.position = Vector3(bx - 0.16, ft + 1.3, 0)
	root.add_child(_dial)
	for z in [-0.3, -0.1, 0.1, 0.3]:
		_prop(root, Vector3(0.04, 0.06, 0.06), Vector3(bx - 0.17, ft + 1.05, z), Mats.flat(Color(0.7, 0.7, 0.65), 0.4), false)
	# Desk microphone.
	_prop(root, Vector3(0.14, 0.03, 0.14), Vector3(bx - 0.3, ft + 0.915, -0.75), metal, false)
	_prop(root, Vector3(0.03, 0.22, 0.03), Vector3(bx - 0.3, ft + 1.04, -0.75), metal, false)
	_prop(root, Vector3(0.07, 0.1, 0.07), Vector3(bx - 0.32, ft + 1.17, -0.75), metal, false)
	# One weak battery lamp left on by whoever stripped the set.
	var l := FlickerLight.new()
	l.light_color = Color(0.85, 0.9, 1.0)
	l.base_energy = 0.35
	l.light_energy = 0.35
	l.omni_range = 4.5
	l.position = Vector3(bx - 0.6, ft + 2.0, 0.9)
	root.add_child(l)
	_radio_it = add_interactable(root.to_global(Vector3(bx - 0.9, ft + 1.1, 0)), "E  -  check the transmitter", 1.7)
	_radio_it.interacted.connect(_on_radio)


func _on_radio(_source: Interactable) -> void:
	if _ending:
		return
	if _fitted.size() == PARTS.size():
		_broadcast_done()
		return
	if not _carried.is_empty():
		var names: Array[String] = []
		for id in _carried:
			names.append(_label_of(id))
			_fit_visual(id)
		_fitted.append_array(_carried)
		_carried.clear()
		hint("You fit the %s." % " and the ".join(names), 3.0)
	if _fitted.size() == PARTS.size():
		_dial.material_override = Mats.glow(Color(1.0, 0.75, 0.35), 1.6)
		_radio_it.prompt_text = "Hold E  -  key the microphone and call for help"
		_radio_it.hold_time = BROADCAST_TIME
		_radio_it.hold_noise = BROADCAST_NOISE
		hint("The dial lamps warm up. It's live. Every one of them will hear this.", 4.0)
	else:
		var missing: Array[String] = []
		for p in PARTS:
			if not _fitted.has(String(p["id"])):
				missing.append(p["label"])
		get_tree().create_timer(3.0 if _fitted.size() > 0 else 0.0).timeout.connect(
			hint.bind("The set still needs: %s." % ", ".join(missing), 3.5))
	_update_objective()


func _label_of(id: String) -> String:
	for p in PARTS:
		if p["id"] == id:
			return p["label"]
	return id


func _fit_visual(id: String) -> void:
	var d: float = _radio_info["d"]
	var bx := d / 2.0 - 0.5
	var ft := _radio_ft
	for p in PARTS:
		if p["id"] != id:
			continue
		var col: Color = p["color"]
		match id:
			"battery":
				_prop(_radio_root, Vector3(0.3, 0.2, 0.18), Vector3(bx, ft + 1.0, 0.8), Mats.flat(Color(0.08, 0.08, 0.09), 0.6), false)
			"valve":
				var mi := _mesh(_radio_root, _cylm(0.05, 0.2), Mats.glow(col, 1.4), Vector3(bx + 0.1, ft + 1.6, 0.2))
				mi.visibility_range_end = 40.0
			_:
				town.wire(_radio_root, Vector3(bx + 0.2, ft + 1.4, -0.3), Vector3(bx + 0.3, ft + 3.2, -0.6))


func _shriek_outside() -> void:
	var door: Vector3 = _radio_info["door"]
	var v := AudioStreamPlayer3D.new()
	v.stream = Sfx.get_stream("shriek")
	v.unit_size = 12.0
	v.max_distance = 80.0
	v.volume_db = 4.0
	v.position = door + Vector3(-6.0 if door.x < 0.0 else 6.0, 1.6, 4.0)
	add_child(v)
	v.play()


func _broadcast_done() -> void:
	if _ending:
		return
	_ending = true
	_radio_it.enabled = false
	objective("Listen")
	get_tree().call_group("vampires", "hear_noise", _radio_it.global_position, BROADCAST_NOISE * 1.5)
	_static.volume_db = -2.0
	if not _static.playing:
		_static.play()
	hint("\"...survivors in the attic on Second Street. We need help. Over.\"", 3.5)
	var tw := create_tween()
	tw.tween_interval(3.5)
	tw.tween_callback(_answer)
	tw.tween_interval(4.8)
	tw.tween_callback(hint.bind("Then nothing but the hiss. You try again. And again.", 3.5))
	tw.tween_interval(3.5)
	tw.tween_callback(_finish)


func _answer() -> void:
	if day_over:
		return
	_voice.play()
	hint("Static. Then, under it:  \"...kssh... -byen, do you... khhh... -peat your... ssshhh...\"", 4.5)


func _finish() -> void:
	if day_over or player.dead:
		return
	_static.stop()
	GameState.flags["radio_static"] = true
	complete_day("You called for help. Only static answered, and something that might have been a voice.")


# --------------------------------------------------------------- helpers

func _prop(parent: Node, size: Vector3, pos: Vector3, mat: Material, collide: bool) -> Node3D:
	return town._box_m(parent, size, pos, mat, collide, 40.0)


func _mesh(parent: Node, mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _boxm(size: Vector3) -> BoxMesh:
	var bm := BoxMesh.new()
	bm.size = size
	return bm


func _cylm(r: float, h: float) -> CylinderMesh:
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 10
	return cm
