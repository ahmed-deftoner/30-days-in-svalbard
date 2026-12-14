extends DayBase
## Day 14 - Smoke: the pack sets East Lane alight to flush people out. Get the
## Haugen family out of their burning house: cross the lit, smoky lane, break in
## at the back (hold E, loud), find Tor and Liv in the smoke, lead them to the
## GAS station canopy and then home to the ATTIC HOUSE.
## New system: Blaze / SmokeZone (smoke hides you, firelight exposes you, thick
## smoke hurts). Completing the day sets flags.east_lane_burned, so Burned turns
## these houses into charred shells from Day 15 on.
## Fail: you die, both Haugens die, or the house comes down with them inside.

enum Phase { APPROACH, INSIDE, FOUND, OUT, HOME, DONE }

const BURN_TIME := 215.0          # seconds until the Haugen house comes down
const CANOPY_RADIUS := 6.5
const ARRIVE_RADIUS := 15.0
const GRANDMOTHER := "Gunhild Haugen"

var phase := Phase.APPROACH
var burn_left := BURN_TIME
var collapsed := false

var house: Dictionary            # the Haugen house (town building info)
var hroot: Node3D
var hd := 10.0
var hw := 9.0
var hh := 4.0
var hdz := 0.0
var back_dz := 0.0
var floor_top := Town.FLOOR_Y + 0.3
var house_blaze: Blaze
var inner_smoke: SmokeZone
var back_door: Node3D
var break_it: Interactable
var family_it: Interactable
var home_it: Interactable
var family: Array[Survivor] = []
var arrived: Array[String] = []
var lost: Array[String] = []
var _confirm_shut := false

var gas: Dictionary
var attic: Dictionary
var _status: Label
var _clock := 0.0
var _hinted := {}
var _fail_reason := ""


func _init() -> void:
	day_number = 14
	day_title = "SMOKE"
	subtitle = "19 February. East Lane is burning."
	briefing = """They've worked out how to empty a house. Set it alight and wait in the street for whoever runs out.

East Lane has been burning for an hour. Through the binoculars Henrik saw a light still moving in the Haugen house, halfway down the lane on the west side. Tor and Liv Haugen are in there, and maybe Tor's mother, Gunhild. Their front door is a wall of fire.

YOUR TASK
•  Cross East Lane to the Haugen house (circled). The fire lights you up, torch or not. The smoke hides you.
•  Break in through the back door (hold E). It will be loud.
•  Find the family in the smoke and get them out the back.
•  Lead them to the GAS station canopy, then home to the ATTIC HOUSE.

Thick smoke burns your lungs. Crouch to breathe under it. Coughing carries. The house won't stand for long.

WASD move  ·  Ctrl/C crouch  ·  F torch  ·  E use  ·  Q wait/follow  ·  X spray  ·  M map"""
	player_start = Vector3(54.0, 0.1, 30.5)
	player_yaw = PI / 2.0          # facing west along Elm Street
	vampire_spawns = []
	dressing_fires = Vector2i(1, 3)
	aurora_chance = 0.0            # the sky is smoke tonight


# ---------------------------------------------------------------- setup

func setup_day() -> void:
	GameState.ensure_defaults(day_number)
	gas = town.landmarks["GAS"]
	attic = town.landmarks["ATTIC HOUSE"]

	# The burning houses; the Haugens live in the west-side one nearest z = 6.
	var burning := Burned.houses(town)
	var best_d := INF
	for b in burning:
		var p: Vector3 = b["pos"]
		if p.x < 40.0 and absf(p.z - 6.0) < best_d:
			best_d = absf(p.z - 6.0)
			house = b
	if house.is_empty():
		house = burning[0]
	var shadows := 0
	for b in burning:
		Burned.remove_hide_zones(b)
		var bz := Blaze.house(b, true, b == house or shadows < 1)
		if b == house:
			house_blaze = bz
		else:
			shadows += 1

	_build_haugen_house()
	_build_smoke_banks()

	var hp: Vector3 = house["pos"]
	var gp: Vector3 = gas["pos"]
	var ap: Vector3 = attic["pos"]
	map_marks = [
		{"pos": Vector2(hp.x, hp.z), "radius": 7.0, "label": "HAUGENS"},
		{"pos": Vector2(gp.x, gp.z), "radius": 6.0, "label": "CANOPY"},
		{"pos": Vector2(ap.x, ap.z), "radius": 7.0, "label": "ATTIC"},
	]
	for b in burning:
		var p: Vector3 = b["pos"]
		town.map_features.append({"rect": Rect2(p.x - 1.0, p.z - 1.0, 2.0, 2.0), "kind": "fire", "label": ""})

	home_it = add_interactable((attic["door"] as Vector3) + Vector3(0.4, 0.9, 0.0), "E  -  get them inside", 2.2)
	home_it.enabled = false
	home_it.interacted.connect(_on_home_door)


func _build_haugen_house() -> void:
	hroot = town.make_enterable(house)
	hd = house["d"]
	hw = house["w"]
	hh = house["h"]
	hdz = house["dz"]
	floor_top = house.get("floor_top", Town.FLOOR_Y + 0.3)
	var fy := Town.FLOOR_Y
	var t := 0.15
	var siding: Material = house["siding"]
	var wood := Mats.flat(Color(0.13, 0.1, 0.08), 0.95)
	var boards := Mats.flat(Color(0.24, 0.18, 0.12), 0.85)
	back_dz = clampf(-hw * 0.22, -hw / 2.0 + 1.0, hw / 2.0 - 1.0)

	# Swap the solid back wall (and its inside lining) for one with a doorway.
	for c in hroot.get_children():
		var n := c as Node3D
		if n == null:
			continue
		var p := n.position
		var wall := c is StaticBody3D and absf(p.x - (hd / 2.0 - t / 2.0)) < 0.02 and absf(p.z) < 0.02 and absf(p.y - (fy + hh / 2.0)) < 0.02
		var lining := not (c is StaticBody3D) and absf(p.x - (hd / 2.0 - t - 0.01)) < 0.02 and absf(p.z) < 0.02
		if wall or lining:
			hroot.remove_child(c)
			c.queue_free()
	town._wall_with_door(hroot, hd / 2.0 - t / 2.0, t, hh, hw, back_dz, floor_top, siding)
	# A plain back door, locked and braced from inside.
	back_door = town._box_m(hroot, Vector3(0.12, 2.1, 1.2), Vector3(hd / 2.0 - t / 2.0, floor_top + 1.05, back_dz), boards, true)
	# Back landing and steps (the player climbs 0.45 m steps; vampires can't).
	town._box_m(hroot, Vector3(1.2, 0.15, 1.8), Vector3(hd / 2.0 + 0.6, fy - 0.075, back_dz), wood, true)
	town._box_m(hroot, Vector3(0.4, 0.8, 1.4), Vector3(hd / 2.0 + 1.4, 0.4, back_dz), wood, true)
	town._box_m(hroot, Vector3(0.4, 0.4, 1.4), Vector3(hd / 2.0 + 1.8, 0.2, back_dz), wood, true)

	# The front doorway has fallen in and is burning.
	var beams := Burned.mat("ember")
	town._box_m(hroot, Vector3(0.7, 2.1, 1.35), Vector3(-hd / 2.0 + 0.35, floor_top + 1.05, hdz), beams, true)
	var fallen := town._box_m(hroot, Vector3(0.25, 0.25, 3.2), Vector3(-hd / 2.0 + 1.2, floor_top + 0.7, hdz + 0.4), beams, false)
	fallen.rotation.x = 0.45

	# Inside: fire along the front wall, a dim breathing light, smoke to the ceiling.
	var inner := Blaze.new()
	hroot.add_child(inner)
	inner.add_flames(Vector3(-hd / 2.0 + 0.6, floor_top + 0.5, hdz), Vector3(0.5, 0.6, 1.2), 22, 1.0)
	inner.add_flames(Vector3(-hd / 2.0 + 0.35, floor_top + 1.4, hdz - 2.2 if hdz > -hw / 2.0 + 2.6 else hdz + 2.2), Vector3(0.2, 1.4, 0.8), 18, 0.9)
	inner.add_flames(Vector3(-hd / 2.0 + 1.2, floor_top + 0.6, hdz + 0.4), Vector3(0.6, 0.3, 2.4), 16, 0.8)
	inner.add_embers(Vector3(-hd / 2.0 + 1.0, floor_top + 1.2, 0.0), Vector3(1.5, 1.0, hw * 0.6), 18)
	inner.add_light(Vector3(-hd / 2.0 + 1.4, floor_top + 1.6, hdz * 0.5), 2.6, 11.0, false)
	inner.add_light(Vector3(0.6, floor_top + 2.0, hw * 0.2), 0.9, 7.0, false)

	inner_smoke = SmokeZone.new()
	inner_smoke.size = Vector3(hd - 0.4, hh - 0.35, hw - 0.4)
	inner_smoke.density = 0.7
	inner_smoke.toxic = true
	inner_smoke.toxic_after = 2.5
	inner_smoke.damage_per_sec = 2.4
	inner_smoke.cough_noise = 8.0
	inner_smoke.drift = Vector3(0.0, 0.05, 0.0)
	inner_smoke.position = Vector3(0.0, fy + 0.3 + (hh - 0.35) / 2.0, 0.0)
	hroot.add_child(inner_smoke)

	# Furniture: an overturned table, a sofa, a dresser pulled across a window.
	var dark := Mats.flat(Color(0.12, 0.09, 0.07), 0.9)
	var cloth := Mats.flat(Color(0.2, 0.22, 0.18), 0.95)
	var table := town._box_m(hroot, Vector3(1.4, 0.08, 0.9), Vector3(0.3, floor_top + 0.45, -0.6), dark, false)
	table.rotation.z = 1.35
	town._box_m(hroot, Vector3(0.9, 0.8, 2.1), Vector3(-0.4, floor_top + 0.4, hw / 2.0 - 0.7), cloth, true)
	town._box_m(hroot, Vector3(0.5, 1.2, 1.4), Vector3(hd / 2.0 - 0.45, floor_top + 0.6, -hw / 2.0 + 0.9), dark, true)
	_grandmother(hroot, Vector3(-hd / 2.0 + 2.8, floor_top, -hdz * 0.3 + (1.6 if hdz < 0 else -1.6)), 0.8)

	# Break-in point on the back landing.
	break_it = add_interactable(hroot.to_global(Vector3(hd / 2.0 + 0.9, Town.FLOOR_Y + 0.9, back_dz)), "E  -  force the back door", 1.6, 5.0)
	break_it.hold_noise = 12.0
	break_it.interacted.connect(_on_break_in)


## Smoke drifting across the lane and down the alleys either side of the house.
func _build_smoke_banks() -> void:
	var hp: Vector3 = house["pos"]
	var banks := [
		[Vector3(40.5, 2.0, hp.z + 6.4), Vector3(9.0, 4.0, 5.0)],
		[Vector3(40.5, 2.0, hp.z - 7.2), Vector3(9.0, 4.0, 4.0)],
		[Vector3(40.5, 2.0, hp.z + 19.0), Vector3(9.0, 4.0, 3.5)],
		[Vector3(hp.x, 2.0, hp.z + 6.2), Vector3(9.5, 4.0, 2.8)],
		[Vector3(hp.x, 2.0, hp.z - 6.5), Vector3(10.0, 4.0, 3.4)],
	]
	for b in banks:
		_smoke(b[0], b[1], 1.0)


func _smoke(pos: Vector3, size: Vector3, density := 1.0, toxic_after := 9.0) -> SmokeZone:
	var s := SmokeZone.new()
	s.size = size
	s.density = density
	s.toxic = true
	s.toxic_after = toxic_after
	s.damage_per_sec = 1.2
	s.position = pos
	add_child(s)
	return s


## Gunhild, Tor's mother, where the smoke found her.
func _grandmother(parent: Node3D, pos: Vector3, yaw: float) -> void:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	parent.add_child(root)
	var gown := Mats.flat(Color(0.42, 0.38, 0.4), 0.9)
	var skin := Mats.flat(Color(0.55, 0.47, 0.42), 0.7)
	var hair := Mats.flat(Color(0.62, 0.6, 0.58), 0.8)
	var soot := Mats.flat(Color(0.06, 0.055, 0.05), 0.95)
	var parts := [
		[CapsuleMesh.new(), gown, Vector3(0, 0.16, 0), Vector3(90, 0, 0), Vector3(0.95, 1.0, 0.7), 0.2, 0.9],
		[CapsuleMesh.new(), gown, Vector3(0.1, 0.1, 0.75), Vector3(90, 8, 0), Vector3(1, 1, 0.8), 0.11, 0.8],
		[CapsuleMesh.new(), gown, Vector3(-0.1, 0.1, 0.78), Vector3(90, -5, 0), Vector3(1, 1, 0.8), 0.11, 0.8],
		[CapsuleMesh.new(), skin, Vector3(0.3, 0.08, -0.25), Vector3(90, 50, 0), Vector3.ONE, 0.05, 0.5],
		[SphereMesh.new(), skin, Vector3(0, 0.12, -0.55), Vector3.ZERO, Vector3(0.9, 0.8, 1.0), 0.11, 0.0],
		[SphereMesh.new(), hair, Vector3(0, 0.16, -0.5), Vector3.ZERO, Vector3(0.95, 0.75, 1.0), 0.115, 0.0],
		[SphereMesh.new(), soot, Vector3(0, 0.02, -0.2), Vector3.ZERO, Vector3(2.4, 0.05, 3.4), 0.3, 0.0],
	]
	for pdef in parts:
		var mi := MeshInstance3D.new()
		var mesh: PrimitiveMesh = pdef[0]
		if mesh is CapsuleMesh:
			(mesh as CapsuleMesh).radius = pdef[5]
			(mesh as CapsuleMesh).height = pdef[6]
		else:
			(mesh as SphereMesh).radius = pdef[5]
			(mesh as SphereMesh).height = (pdef[5] as float) * 2.0
		mi.mesh = mesh
		mi.material_override = pdef[1]
		mi.position = pdef[2]
		mi.rotation_degrees = pdef[3]
		mi.scale = pdef[4]
		root.add_child(mi)


func after_setup() -> void:
	# Tor and Liv, huddled in the back corner, a wet blanket thrown off beside them.
	var spots := [Vector3(hd / 2.0 - 1.0, floor_top + 0.05, hw / 2.0 - 1.0), Vector3(hd / 2.0 - 2.1, floor_top + 0.05, hw / 2.0 - 0.9)]
	for i in GameState.HAUGENS.size():
		var n: String = GameState.HAUGENS[i]
		var s := spawn_survivor(n, hroot.to_global(spots[i % spots.size()]), 2 if i == 0 else 1)
		s.set_order(Survivor.Order.HOLD)
		s.hold_point = s.position
		s.agent.path_desired_distance = 1.0
		s.agent.target_desired_distance = 1.0
		s.died_signal.connect(_on_haugen_died)
		family.append(s)
	var blanket := town._box_m(hroot, Vector3(1.9, 0.05, 1.4), Vector3(hd / 2.0 - 2.9, floor_top + 0.03, hw / 2.0 - 1.4), Mats.flat(Color(0.2, 0.26, 0.3), 1.0), false)
	blanket.rotation.y = 0.4
	var mid: Vector3 = hroot.to_global(Vector3(hd / 2.0 - 1.55, floor_top + 0.8, hw / 2.0 - 1.0))
	family_it = add_interactable(mid, "E  -  \"Tor! Liv! Up, out the back. Stay low.\"", 2.4)
	family_it.interacted.connect(_on_family_found)

	# HUD line for smoke / firelight.
	var layer := CanvasLayer.new()
	layer.layer = 11
	add_child(layer)
	_status = Label.new()
	_status.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 0)
	_status.anchor_left = 0.5
	_status.anchor_right = 0.5
	_status.offset_left = -300.0
	_status.offset_right = 300.0
	_status.offset_top = -150.0
	_status.offset_bottom = -120.0
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_font_size_override("font_size", 17)
	_status.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	_status.add_theme_constant_override("shadow_offset_x", 2)
	_status.add_theme_constant_override("shadow_offset_y", 2)
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_status)
	_update_objective()


func on_vampires_spawned() -> void:
	var hp: Vector3 = house["pos"]
	# The pack waits in the lane for whoever runs out...
	_patrol([Vector3(40.5, 0, hp.z - 18.0), Vector3(40.5, 0, hp.z - 2.0)], [4.0, 5.0])
	_patrol([Vector3(41.5, 0, hp.z + 3.0), Vector3(41.5, 0, hp.z + 17.0)], [5.0, 4.0])
	# ...one walks the back yards...
	_patrol([Vector3(21.5, 0, hp.z - 20.0), Vector3(22.0, 0, hp.z - 6.0), Vector3(19.0, 0, hp.z + 24.0)], [5.0, 2.0, 6.0])
	# ...and the rest are spread along the way home.
	for p in [Vector3(4, 0, 26), Vector3(-14, 0, 12), Vector3(-40, 0, 34), Vector3(30, 0, -34)]:
		spawn_vampire(p)


func _patrol(route: Array, pauses: Array) -> void:
	var v := spawn_vampire(route[0], (route[0] + route[route.size() - 1]) * 0.5)
	var p := Day04Patrol.new()
	add_child(p)
	p.setup(v, route, pauses)


func on_day_started() -> void:
	_clock = 0.0
	hint("East Lane is burning. The firelight shows you to them. The smoke hides you.", 6.0)


# ---------------------------------------------------------------- running

func day_process(delta: float) -> void:
	_clock += delta
	_update_status()
	_tips()

	if not collapsed:
		burn_left -= delta
		hud.set_meter("THE HAUGEN HOUSE", clampf(burn_left / BURN_TIME, 0.0, 1.0))
		if burn_left <= 0.0:
			_collapse()
			if day_over:
				return
		elif int(burn_left + delta) != int(burn_left):
			_update_objective()

	match phase:
		Phase.FOUND:
			if not _player_in_house():
				_bring_family_out()
		Phase.OUT:
			var gp: Vector3 = gas["pos"]
			var near := false
			for s in family:
				if not s.dead and _flat(s.global_position, gp) < CANOPY_RADIUS:
					near = true
			if near and _flat(player.global_position, gp) < CANOPY_RADIUS + 3.0:
				_reach_canopy()


func _tips() -> void:
	if Blaze.player_lit() and not _hinted.has("lit"):
		_hinted["lit"] = true
		hint("You're in the firelight. Torch or not, they can see you here.", 4.5)
	if SmokeZone.in_smoke(player) and not _hinted.has("smoke"):
		_hinted["smoke"] = true
		hint("In the smoke they can't see you. Don't breathe it for long.", 4.5)
	if SmokeZone.exposure(player) > 3.0 and not _hinted.has("cough"):
		_hinted["cough"] = true
		hint("Your lungs are burning. Crouch, the air is better down low. Coughing carries.", 5.0)


func _update_status() -> void:
	if player.dead or day_over:
		_status.text = ""
		return
	if SmokeZone.in_smoke(player):
		var ex := SmokeZone.exposure(player)
		_status.text = "IN SMOKE   ·   unseen" + ("   ·   choking" if ex > 4.0 else "")
		_status.add_theme_color_override("font_color", Color(0.72, 0.74, 0.78, 0.9))
	elif Blaze.player_lit():
		_status.text = "FIRELIGHT   ·   you can be seen"
		_status.add_theme_color_override("font_color", Color(1.0, 0.6, 0.25, 0.95))
	else:
		_status.text = ""


func _update_objective() -> void:
	var clock := ""
	if not collapsed:
		clock = "   (%d:%02d)" % [int(burn_left) / 60, int(burn_left) % 60]
	match phase:
		Phase.APPROACH:
			objective("Cross East Lane to the Haugen house and get round the back" + clock)
		Phase.INSIDE:
			objective("Find the Haugens in the smoke" + clock)
		Phase.FOUND:
			objective("Out the back door, now" + clock)
		Phase.OUT:
			objective("Lead %s to the gas station canopy" % _names_alive() + clock)
		Phase.HOME:
			objective("Get %s home to the attic house" % _names_alive())
		_:
			pass


func _names_alive() -> String:
	var names := PackedStringArray()
	for s in family:
		if not s.dead and not arrived.has(s.survivor_name):
			names.append(s.survivor_name.split(" ")[0])
	if names.is_empty():
		return "them"
	return " and ".join(names)


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _player_in_house() -> bool:
	var fp: Rect2 = house["footprint"]
	var p := player.global_position
	return fp.grow(-0.1).has_point(Vector2(p.x, p.z)) and p.y > Town.FLOOR_Y - 0.1


# ---------------------------------------------------------------- events

func _on_break_in(_src: Interactable) -> void:
	if phase != Phase.APPROACH:
		return
	phase = Phase.INSIDE
	break_it.enabled = false
	if is_instance_valid(back_door):
		back_door.queue_free()
	var at := break_it.global_position
	_one_shot("day14_splinter", at, 4.0, 8.0)
	get_tree().call_group("vampires", "hear_noise", at, 16.0)
	# Smoke rolls out of the open door and hangs in the yard.
	var out := hroot.to_global(Vector3(hd / 2.0 + 2.6, 2.0, back_dz))
	_smoke(Vector3(out.x, 2.0, out.z), Vector3(5.0, 4.0, 6.0), 1.2, 7.0)
	hint("The door gives. Smoke pours out over you. They're in there somewhere. Stay low.", 5.0)
	_update_objective()


func _on_family_found(_src: Interactable) -> void:
	if phase != Phase.INSIDE:
		return
	phase = Phase.FOUND
	family_it.enabled = false
	for s in family:
		if not s.dead:
			s.set_order(Survivor.Order.FOLLOW)
			s.hold_point = Vector3.INF
	hint("Tor: \"Mor wouldn't wake up. I tried, I tried...\"\nGunhild is gone. Get the other two out.", 6.0)
	_update_objective()


## The interior floor isn't joined to the street navmesh, so once the player is
## out the back the family climbs down after them.
func _bring_family_out() -> void:
	phase = Phase.OUT
	var i := 0
	for s in family:
		if s.dead:
			continue
		var spot := hroot.to_global(Vector3(hd / 2.0 + 2.4 + i * 0.6, 0.1, back_dz + (0.9 if i % 2 == 0 else -0.9)))
		s.global_position = spot
		s.velocity = Vector3.ZERO
		s.set_order(Survivor.Order.FOLLOW)
		i += 1
	hint("They tumble down the steps after you, coughing. Q - wait / follow.", 4.5)
	_update_objective()


func _reach_canopy() -> void:
	phase = Phase.HOME
	home_it.enabled = true
	if not collapsed:
		_collapse()
		hint("Behind you the Haugen house comes down. Every one of them turns to look.\nGo. Now. Quietly.", 6.0)
	else:
		hint("Under the canopy. Breathe. Then home, the long way round if you have to.", 5.0)
	_update_objective()


## The roof falls in: anyone still inside dies, and the crash pulls the pack in.
func _collapse() -> void:
	if collapsed:
		return
	collapsed = true
	burn_left = 0.0
	hud.set_meter("", 0.0)
	var hp: Vector3 = house["pos"]
	_one_shot("day14_collapse", hp + Vector3(0, 3, 0), 16.0, 6.0)
	get_tree().call_group("vampires", "hear_noise", hp, 45.0)
	for c in hroot.get_children():
		var mi := c as MeshInstance3D
		if mi != null and mi.mesh is PrismMesh:
			var t := create_tween()
			t.tween_property(mi, "position:y", Town.FLOOR_Y + 0.6, 0.9).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			t.parallel().tween_property(mi, "rotation:x", 0.35, 0.9)
	var burst := Blaze.make_embers(Vector3(hd, 1.5, hw), 140, 2.0)
	burst.one_shot = true
	burst.explosiveness = 0.8
	burst.position = Vector3(0, Town.FLOOR_Y + 3.0, 0)
	hroot.add_child(burst)
	burst.emitting = true
	if is_instance_valid(house_blaze):
		house_blaze.add_flames(Vector3(0, Town.FLOOR_Y + 1.5, 0), Vector3(hd * 0.7, 1.0, hw * 0.7), 60, 2.0)
	# The back doorway is choked with burning wreckage now.
	town._box_m(hroot, Vector3(0.6, 2.1, 1.35), Vector3(hd / 2.0 - 0.3, floor_top + 1.05, back_dz), Burned.mat("ember"), true)
	if inner_smoke and is_instance_valid(inner_smoke):
		inner_smoke.damage_per_sec = 30.0
		inner_smoke.toxic_after = 0.0

	var inside := phase == Phase.APPROACH or phase == Phase.INSIDE or phase == Phase.FOUND
	if inside:
		var names := _names_alive()
		_fail_reason = "The Haugen house came down with %s inside." % names
		if _player_in_house():
			_fail_reason = "The roof came down on all of you."
		fail_day(_fail_reason)
		for s in family:
			if not s.dead:
				s.take_damage(999.0)
		if _player_in_house():
			player.take_damage(999.0)


func _on_haugen_died(s: Survivor) -> void:
	if not lost.has(s.survivor_name):
		lost.append(s.survivor_name)
	if day_over:
		return
	var alive := family.filter(func(f): return not f.dead)
	if alive.is_empty() and arrived.is_empty():
		fail_day("Tor and Liv Haugen are dead. The fire didn't get them. The pack did.")
		return
	hint("%s is gone. Get the other one home." % s.survivor_name.split(" ")[0], 5.0)
	_update_objective()


func _on_home_door(_src: Interactable) -> void:
	if day_over or phase != Phase.HOME:
		return
	var at: Vector3 = home_it.global_position
	var newly := 0
	for s in family:
		if s.dead or arrived.has(s.survivor_name):
			continue
		if _flat(s.global_position, at) <= ARRIVE_RADIUS:
			arrived.append(s.survivor_name)
			s.remove_from_group("prey")
			for v in vampires():
				if (v as Vampire).target == s:
					(v as Vampire).target = null
			s.visible = false
			s.process_mode = Node.PROCESS_MODE_DISABLED
			s.global_position = Vector3(s.global_position.x, -20.0, s.global_position.z)
			newly += 1
	var outside := family.filter(func(f): return not f.dead and not arrived.has(f.survivor_name)).size()
	if outside == 0 and not arrived.is_empty():
		_finish()
		return
	if arrived.is_empty():
		hint("They're not with you. Go back for them.", 3.5)
		return
	if newly == 0 and _confirm_shut:
		_finish()
		return
	_confirm_shut = true
	hint("One of them is still out there. Bring them here, or E again to shut the door.", 5.0)
	_update_objective()


func _finish() -> void:
	phase = Phase.DONE
	for n in arrived:
		if not GameState.survivors.has(n):
			GameState.survivors.append(n)
	GameState.flags["east_lane_burned"] = true
	if not arrived.is_empty():
		GameState.flags["haugens_rescued"] = true
	var firsts := PackedStringArray()
	for n in arrived:
		firsts.append(n.split(" ")[0])
	var who := " and ".join(firsts)
	var line := "%s Haugen %s in the attic, black with soot." % [who, "are" if arrived.size() > 1 else "is"]
	line += " Gunhild didn't wake up."
	if arrived.size() < GameState.HAUGENS.size():
		line += " Neither did one of the others."
	line += "\nEast Lane burns until morning. 16 days until the sun returns."
	complete_day(line)


func on_player_died() -> void:
	if player.get_meta("smoke_death", false):
		fail_day("The smoke took you before they could.")


# ---------------------------------------------------------------- helpers

func _one_shot(sound: String, pos: Vector3, unit := 6.0, db := 0.0) -> void:
	var a := AudioStreamPlayer3D.new()
	a.stream = Sfx.get_stream(sound)
	a.unit_size = unit
	a.volume_db = db
	a.max_distance = 90.0
	add_child(a)
	a.global_position = pos
	a.play()
	a.finished.connect(a.queue_free)
