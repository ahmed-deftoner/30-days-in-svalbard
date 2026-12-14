extends DayBase
## Day 10 - Pharmacy: you start the day hurt and bleeding. Every step leaves blood
## in the snow, and the pack follows it (BloodTrail). Get antibiotics and bandages
## from the PHARMACY's back room, bandage yourself to stop the trail, and get back
## to the ATTIC HOUSE. Optional: painkillers (faster stamina regen for 3 days).
## Ada saved on Day 9 = bandaging is quicker (she shows you how).

enum Step { TO_PHARMACY, SEARCH, BANDAGE, HOME }

const START_HEALTH := 55.0
const BANDAGE_TIME := 7.0
const BANDAGE_TIME_ADA := 3.5
const PAINKILLERS_UNTIL := 13

var step := Step.TO_PHARMACY
var attic: Dictionary
var pharm: Dictionary
var proot: Node3D
var pd := 10.0
var pw := 8.0
var pdz := 0.0
var ft := Town.FLOOR_Y + 0.3

var trail: BloodTrail
var search_it: Interactable
var pills_it: Interactable
var bandage_it: Interactable
var home_it: Interactable
var took_pills := false
var bandaged := false
var _bled_out := false
var _trail_hint := false
var _clock := 0.0
var _tips: Array = [
	[7.0, "Look behind you. That trail is how they'll find you."],
	[16.0, "Sprinting bleeds faster. Standing still leaves a pool."],
]


func _init() -> void:
	day_number = 10
	day_title = "PHARMACY"
	subtitle = "15 February. The wound won't close."
	dressing_blood = Vector2i(3, 8)


# ---------------------------------------------------------------- setup

func setup_day() -> void:
	GameState.ensure_defaults(day_number)
	attic = town.landmarks["ATTIC HOUSE"]
	pharm = town.landmarks["PHARMACY"]

	var door: Vector3 = attic["door"]
	player_start = door + Vector3(0, 0.1, 1.2)
	var to_elm := Vector3(-30.0, 0, 30.5) - player_start
	player_yaw = atan2(-to_elm.x, -to_elm.z)

	proot = town.make_enterable(pharm)
	pd = pharm["d"]
	pw = pharm["w"]
	pdz = pharm["dz"]
	ft = pharm.get("floor_top", Town.FLOOR_Y + 0.3)
	_clear_doorway()
	_furnish_pharmacy()

	home_it = add_interactable(door + Vector3(0.4, 0.9, 0.0), "E  -  get back inside", 2.2)
	home_it.interacted.connect(_on_home)

	var pp: Vector3 = pharm["pos"]
	var ap: Vector3 = attic["pos"]
	map_marks.append({"pos": Vector2(pp.x, pp.z), "radius": 8.0, "label": "PHARMACY"})
	map_marks.append({"pos": Vector2(ap.x, ap.z), "radius": 7.0, "label": "ATTIC"})
	map_legend = "the pharmacy, home"
	briefing = _make_briefing()


func _make_briefing() -> String:
	var need := "Ruiz has been stitching people up with fishing line and boiled water. Two of the cuts are going bad. He needs antibiotics, and real bandages, or he'll be cutting worse than that by the weekend."
	if not GameState.survivors.has("Ruiz"):
		need = "Without Ruiz, nobody up here knows what they're doing. Two of the cuts are going bad. We need antibiotics and real bandages, and we need them before the fever starts."
	var who := "Ada" if GameState.flags.get("ada_rescued", false) and GameState.survivors.has("Ada") else ""
	var ada_line := ""
	if who != "":
		ada_line = "\n\nAda worked a season at the clinic in Longyearbyen. She showed you how to pack and wrap a wound fast. It'll save you time out there."
	return """One of them caught your arm on the way back last night. It's still bleeding through the rag. You leave red on everything you touch.

%s

The PHARMACY is at the south end of Front Street.%s

YOUR TASK
•  Get to the PHARMACY. You're bleeding: they can follow the trail you leave.
•  Search the back room for antibiotics and bandages.
•  Bandage yourself (hold E) to stop the bleeding, then get back to the ATTIC HOUSE.
•  Optional: painkillers. You'll get your breath back faster for a few days.

WASD move  ·  Shift sprint  ·  Ctrl/C crouch  ·  F torch  ·  E use  ·  X spray  ·  M map""" % [need, ada_line]


func after_setup() -> void:
	player.health = minf(player.health, START_HEALTH)
	player.damaged.connect(_on_hurt)
	trail = BloodTrail.new()
	trail.town = town
	trail.can_kill = true
	trail.drain_per_sec = 0.08
	trail.trail_found.connect(_on_trail_found)
	trail.bled_out.connect(_on_bled_out)
	player.add_child(trail)

	var hold := BANDAGE_TIME_ADA if GameState.flags.get("ada_rescued", false) else BANDAGE_TIME
	bandage_it = add_interactable(player.global_position, "E (hold)  -  bandage the wound", 0.8, hold)
	bandage_it.enabled = false
	bandage_it.interacted.connect(_on_bandaged)
	_update_objective()


func on_vampires_spawned() -> void:
	# One walks the south end of Front Street; one lingers behind the pharmacy.
	var v := spawn_vampire(Vector3(-1.5, 0, 46.0), Vector3(0, 0, 60.0))
	var p := Day04Patrol.new()
	add_child(p)
	p.setup(v, [Vector3(-1.5, 0, 46.0), Vector3(1.5, 0, 68.0)], [3.0, 5.0])
	var pp: Vector3 = pharm["pos"]
	spawn_vampire(pp + Vector3(pd / 2.0 + 4.0, 0, 6.0))


func on_day_started() -> void:
	_clock = 0.0
	trail.start()
	hint("You're bleeding. Every step leaves a mark, and they can smell it.", 6.0)


# ---------------------------------------------------------------- running

func day_process(delta: float) -> void:
	_clock += delta
	if not _tips.is_empty() and _clock >= _tips[0][0] and trail.is_bleeding():
		var tip: Array = _tips.pop_front()
		hint(tip[1], 5.0)

	if step == Step.TO_PHARMACY:
		var fp: Rect2 = pharm["footprint"]
		var p := player.global_position
		if fp.grow(0.2).has_point(Vector2(p.x, p.z)) and p.y > Town.FLOOR_Y:
			step = Step.SEARCH
			_update_objective()

	# Bandaging can be done anywhere once you have the bandages, as long as no
	# other prompt is in reach.
	if bandage_it != null:
		bandage_it.global_position = player.global_position + Vector3(0, 0.9, 0)
		var other := false
		for it in get_tree().get_nodes_in_group("interactables"):
			if it != bandage_it and (it as Interactable).player_inside and (it as Interactable).enabled:
				other = true
				break
		bandage_it.enabled = step == Step.BANDAGE and not other


func _on_search(_src: Interactable) -> void:
	if step == Step.BANDAGE or step == Step.HOME:
		return
	search_it.enabled = false
	step = Step.BANDAGE
	GameState.flags["pharmacy_raided"] = true
	GameState.flags["antibiotics"] = true
	GameState.flags["bandages"] = true
	hint("Antibiotics, gauze, tape. Now stop the bleeding: hold E.", 5.0)
	_update_objective()


func _on_pills(_src: Interactable) -> void:
	if took_pills:
		return
	took_pills = true
	pills_it.enabled = false
	pills_it.visible = false
	GameState.flags["painkillers_until"] = PAINKILLERS_UNTIL
	player.stamina_regen_mult = maxf(player.stamina_regen_mult, 1.6)
	hint("Painkillers. Two now, the rest for later. Your breath comes easier.", 4.0)
	_update_objective()


func _on_bandaged(_src: Interactable) -> void:
	if bandaged:
		return
	bandaged = true
	trail.stop()
	bandage_it.enabled = false
	step = Step.HOME
	player.health = minf(100.0, player.health + 10.0)
	GameState.flags["bandaged"] = true
	hint("Packed and wrapped tight. No more blood on the snow, but the old trail is still out there.", 6.0)
	_update_objective()


func _on_home(_src: Interactable) -> void:
	if day_over:
		return
	if step == Step.TO_PHARMACY or step == Step.SEARCH:
		hint("Not without the antibiotics.", 3.0)
		return
	if not bandaged:
		hint("Bandage it first (hold E). You'd lead them straight up the ladder.", 4.0)
		return
	_finish()


func _finish() -> void:
	var lines: Array[String] = []
	if GameState.survivors.has("Ruiz"):
		lines.append("Ruiz rewraps your arm properly and starts the antibiotics on whoever's worst.")
	else:
		var someone := ""
		for n in GameState.survivors:
			someone = n
			break
		if someone != "":
			lines.append("%s reads the leaflet twice by candlelight and starts the antibiotics." % someone)
		else:
			lines.append("You read the leaflet twice by candlelight and start the antibiotics.")
	if took_pills:
		lines.append("Painkillers for the next three days.")
	lines.append("20 days until the sun returns.")
	complete_day("\n".join(lines))


func _update_objective() -> void:
	var text := ""
	match step:
		Step.TO_PHARMACY:
			text = "Get to the PHARMACY (south end of Front Street). You're bleeding"
		Step.SEARCH:
			text = "Search the pharmacy's back room for antibiotics and bandages"
		Step.BANDAGE:
			text = "Hold E to bandage the wound and stop the bleeding"
		Step.HOME:
			text = "Get back to the ATTIC HOUSE"
	if not took_pills and step != Step.HOME:
		text += "   ·   optional: painkillers"
	objective(text)


func _on_trail_found(_v: Node3D) -> void:
	if _trail_hint or not trail.is_bleeding():
		return
	_trail_hint = true
	hint("Something has found your blood. It's following the trail.", 5.0)


func _on_hurt() -> void:
	if bandaged and player.health > 0.0 and not trail.is_bleeding():
		# A fresh wound opens it again.
		bandaged = false
		trail.start()
		if step == Step.HOME:
			step = Step.BANDAGE
		hint("It tore the bandage open. You're bleeding again: hold E.", 5.0)
		_update_objective()


func _on_bled_out() -> void:
	_bled_out = true


func on_player_died() -> void:
	if _bled_out:
		fail_day("You bled out in the snow. The trail led them straight to you anyway.")


# ---------------------------------------------------------------- the pharmacy

## Local point in the pharmacy's frame (facade at -X) -> world.
func _g(x: float, y: float, z: float) -> Vector3:
	return proot.to_global(Vector3(x, y, z)) if proot.is_inside_tree() else (pharm["pos"] as Vector3) + Vector3(x, y, z).rotated(Vector3.UP, pharm["yaw"])


func _prop(size: Vector3, pos: Vector3, mat: Material, collide := true) -> Node3D:
	return town._box_m(proot, size, pos, mat, collide, 35.0)


func _furnish_pharmacy() -> void:
	var h: float = pharm["h"]
	var wall_h := h - 0.3
	var siding: Material = pharm["siding"]
	var lining := Mats.flat(Color(0.55, 0.58, 0.56), 0.9)
	var wood := Mats.flat(Color(0.22, 0.17, 0.12), 0.85)
	var white := Mats.flat(Color(0.7, 0.72, 0.7), 0.6)
	var steel := Mats.flat(Color(0.4, 0.42, 0.44), 0.4, 0.6)
	var box_mat := Mats.flat(Color(0.62, 0.58, 0.48), 0.95)

	# Back room behind a partition with a doorway near one side wall.
	var back := clampf(pd * 0.32, 2.8, 3.6)
	var xp := pd / 2.0 - back
	var dzb := pw / 2.0 - 1.4
	var gap := 1.2
	var t := 0.12
	var left := (dzb - gap / 2.0) + pw / 2.0
	_prop(Vector3(t, wall_h, left), Vector3(xp, ft + wall_h / 2.0, -pw / 2.0 + left / 2.0), siding)
	var right := pw / 2.0 - (dzb + gap / 2.0)
	if right > 0.05:
		_prop(Vector3(t, wall_h, right), Vector3(xp, ft + wall_h / 2.0, pw / 2.0 - right / 2.0), siding)
	_prop(Vector3(t, wall_h - 2.1, gap), Vector3(xp, ft + 2.1 + (wall_h - 2.1) / 2.0, dzb), siding)
	for s in [-1.0, 1.0]:
		_prop(Vector3(0.02, wall_h - 0.1, left - 0.2), Vector3(xp + s * 0.07, ft + wall_h / 2.0, -pw / 2.0 + left / 2.0 + 0.1), lining, false)

	# Front room: shelves down both side walls, an aisle shelf, the counter.
	for s in [-1.0, 1.0]:
		var z: float = s * (pw / 2.0 - 0.45)
		_shelf(Vector3(-pd / 2.0 + 0.9, 0, z), Vector3(xp - 1.4 - (-pd / 2.0 + 0.9), 1.9, 0.5), wood, white)
	var aisle_z := pdz - 1.9 if pdz > -pw / 2.0 + 2.6 else pdz + 1.9
	_shelf(Vector3(-pd / 2.0 + 2.2, 0, aisle_z), Vector3(2.4, 1.5, 0.5), wood, white)
	var cx := xp - 1.0
	var cz0 := -pw / 2.0 + 0.15
	var cz1 := dzb - 1.3
	_prop(Vector3(0.6, 1.0, cz1 - cz0), Vector3(cx, ft + 0.5, (cz0 + cz1) / 2.0), wood)
	_prop(Vector3(0.7, 0.05, cz1 - cz0 + 0.1), Vector3(cx, ft + 1.02, (cz0 + cz1) / 2.0), white, false)
	# Till knocked over, papers and pills on the floor.
	_prop(Vector3(0.35, 0.18, 0.3), Vector3(cx, ft + 1.14, cz0 + 0.6), steel, false)
	for i in 10:
		var px := randf_range(-pd / 2.0 + 1.0, xp - 0.3)
		var pz := randf_range(-pw / 2.0 + 1.0, pw / 2.0 - 1.0)
		_prop(Vector3(randf_range(0.08, 0.2), 0.04, randf_range(0.05, 0.14)), Vector3(px, ft + 0.02, pz), white if i % 2 == 0 else box_mat, false)

	# Painkillers: a box the looters missed, on the counter.
	pills_it = add_interactable(_g(cx, ft + 1.15, cz0 + 1.4), "E  -  take the painkillers", 1.4)
	var pm := MeshInstance3D.new()
	var pb := BoxMesh.new()
	pb.size = Vector3(0.16, 0.08, 0.1)
	pm.mesh = pb
	pm.material_override = Mats.glow(Color(0.65, 0.85, 1.0), 0.9)
	pills_it.add_child(pm)
	pills_it.spin_node = pm
	var pl := OmniLight3D.new()
	pl.light_color = Color(0.6, 0.8, 1.0)
	pl.light_energy = 0.35
	pl.omni_range = 2.5
	pills_it.add_child(pl)
	pills_it.interacted.connect(_on_pills)

	# Back room: steel cabinets on the back wall, a table, boxes, one bad bulb.
	var bx := pd / 2.0 - 0.45
	for i in 3:
		var z := -pw / 2.0 + 1.0 + i * (pw - 2.0) / 2.0
		_prop(Vector3(0.5, 2.0, 1.1), Vector3(bx, ft + 1.0, z), steel)
		_prop(Vector3(0.02, 1.7, 0.02), Vector3(bx - 0.26, ft + 1.0, z), Mats.flat(Color(0.1, 0.1, 0.1)), false)
	_prop(Vector3(1.0, 0.08, 1.6), Vector3(xp + back / 2.0 - 0.2, ft + 0.85, -pw / 2.0 + 1.3), steel)
	for i in 4:
		var by := ft + 0.2 + (0.4 if i == 3 else 0.0)
		_prop(Vector3(0.5, 0.4, 0.45), Vector3(xp + 0.5 + (i % 3) * 0.55, by, pw / 2.0 - 0.5 if i < 3 else pw / 2.0 - 0.55), box_mat)
	var bulb := _prop(Vector3(0.1, 0.1, 0.1), Vector3(xp + back / 2.0, ft + wall_h - 0.25, 0), Mats.glow(Color(0.85, 0.95, 1.0), 1.6), false)
	(bulb.get_child(0) as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_light(_g(xp + back / 2.0, ft + wall_h - 0.45, 0), Color(0.8, 0.9, 1.0), 0.6, 5.0, true)

	search_it = add_interactable(_g(bx - 0.9, ft + 1.0, 0.0), "E (hold)  -  search the cabinets", 1.6, 3.5)
	search_it.hold_noise = 5.0
	search_it.interacted.connect(_on_search)

	# A green cross on the facade, still lit on a battery.
	var cross_x := -pd / 2.0 - 0.4
	var cz := pdz + (1.4 if pdz < pw / 2.0 - 2.0 else -1.4)
	var green := Mats.glow(Color(0.2, 0.9, 0.35), 1.4)
	_prop(Vector3(0.08, 0.6, 0.18), Vector3(cross_x, ft + 2.6, cz), green, false)
	_prop(Vector3(0.08, 0.18, 0.6), Vector3(cross_x, ft + 2.6, cz), green, false)
	add_light(_g(cross_x - 0.4, ft + 2.6, cz), Color(0.3, 1.0, 0.45), 0.5, 5.0, true)


func _shelf(at: Vector3, size: Vector3, wood: Material, stock: Material) -> void:
	# `at` is the shelf's front-left foot (x start, z centre); size.x runs along +X.
	var c := Vector3(at.x + size.x / 2.0, ft, at.z)
	_prop(Vector3(size.x, size.y, size.z), c + Vector3(0, size.y / 2.0, 0), wood)
	var rows := 3
	for r in rows:
		var y := ft + 0.4 + r * (size.y - 0.4) / rows
		var n := int(size.x / 0.4)
		for i in n:
			if randf() < 0.55:
				continue          # looted
			_prop(Vector3(0.18, 0.2, 0.14), Vector3(at.x + 0.25 + i * 0.4, y + 0.1, at.z + signf(-at.z) * (size.z / 2.0 + 0.05)), stock, false)


## make_enterable() can leave the door-frame trim standing in the doorway.
func _clear_doorway() -> void:
	for c in proot.get_children():
		if c is StaticBody3D or c.get_child_count() == 0:
			continue
		var mi := c.get_child(0) as MeshInstance3D
		if mi and mi.mesh is BoxMesh and (mi.mesh as BoxMesh).size.is_equal_approx(Vector3(0.1, 2.25, 1.15)):
			c.visible = false
