extends DayBase
## Day 4 - Boarded Up: lead the group from the diner to the attic house on
## Second Street. Teaches group commands (Q wait / follow, hiding together).
## Optional: fetch Jonas from under the porch of the family house on Elm Street.

const DEFAULT_GROUP := ["Marit", "Henrik", "Ingrid", "Ruiz"]
const ARRIVE_RADIUS := 15.0

## Henrik's quiet way through the back lots (numbered marks on the map).
const WAYPOINTS := [Vector3(-13.0, 0, 10.0), Vector3(-22.0, 0, 18.5), Vector3(-31.0, 0, 11.0)]

var start_names: Array[String] = []
var start_count := 0
var start_deaths := 0
var arrived: Array[String] = []
var inside_slots := 0

var door_it: Interactable
var jonah_it: Interactable
var jonah_dummy: Node3D
var jonah_mark: Dictionary = {}
var attic_root: Node3D
var attic_info: Dictionary
var _confirm_shut := false
var _clock := 0.0
var _tips: Array = [
	[6.5, "Torch off (F) out here. The group follows you; keep them close."],
	[13.0, "Q - the group WAITS while you scout ahead.  Q again - they FOLLOW."],
	[20.0, "Crouch under a house or truck with them near, and they hide with you."],
	[27.0, "Numbers 1-2-3 on the map (M): Henrik's way through the back lots."],
]
var _warned_scream := false


func _init() -> void:
	day_number = 4
	day_title = "BOARDED UP"
	subtitle = "9 February. The boards on the diner windows are giving."
	briefing = """Something has been testing the diner's back door all night. The boards won't hold another one.

Henrik knows a house on Second Street with a hidden attic: a hatch in the ceiling you'd never see unless you knew to look. Up there, nothing on the ground can reach us.

YOUR TASK
•  Lead everyone to the ATTIC HOUSE (circled on the map) and get them inside.
•  The streets are watched. Henrik's quiet way through the back lots is marked 1-2-3.
•  Optional: Jonas never made it to the diner. If he's smart, he's under the porch of our house on Elm Street (!).

Stop the group with Q and scout ahead alone. Q again and they come to you. If you crawl under a house, they crawl in with you.

WASD move  ·  Ctrl/C crouch  ·  F torch  ·  Q wait/follow  ·  E use  ·  X spray  ·  M map"""
	vampire_spawns = []


# ---------------------------------------------------------------- setup

func setup_day() -> void:
	GameState.ensure_defaults(4)
	if GameState.survivors.size() < 3:
		for n in DEFAULT_GROUP:
			if not GameState.survivors.has(n):
				GameState.survivors.append(n)

	var diner: Dictionary = town.landmarks["DINER"]
	var door: Vector3 = diner["door"]
	player_start = door + Vector3(1.2, 0.1, 0.0)
	# Face the gap south of the diner (waypoint 1).
	var to_wp: Vector3 = WAYPOINTS[0] - player_start
	player_yaw = atan2(-to_wp.x, -to_wp.z)

	attic_info = town.landmarks["ATTIC HOUSE"]
	attic_root = town.make_enterable(attic_info)
	_build_attic_interior()

	# Cover along the back-lot route.
	town._truck(self, Vector3(-22.0, 0, 19.0), 0.15, Color(0.3, 0.12, 0.1))
	town._shed(self, Vector3(-29.0, 0, 8.6), Vector3(3.2, 2.4, 2.6), Color(0.25, 0.22, 0.18))
	_woodpile(Vector3(-12.0, 0, 8.4))

	door_it = add_interactable((attic_info["door"] as Vector3) + Vector3(0.4, 0.9, 0.0), "E  -  get everyone inside", 2.2)
	door_it.interacted.connect(_on_door_used)

	# Map: the attic house, Henrik's numbered back-lot route, and Jonas.
	var ap: Vector3 = attic_info["pos"]
	map_marks.append({"pos": Vector2(ap.x, ap.z), "radius": 8.0, "label": "ATTIC"})
	for i in WAYPOINTS.size():
		var w: Vector3 = WAYPOINTS[i]
		map_marks.append({"pos": Vector2(w.x, w.z), "radius": 2.2, "label": str(i + 1)})

	if not GameState.flags.get("jonas_joined", false) and not GameState.survivors.has("Jonas"):
		_setup_jonah()


func _setup_jonah() -> void:
	var home := _jonah_house()
	if home.is_empty():
		return
	var porch: Vector3 = home["porch"]
	var door: Vector3 = home["door"]
	var inward := Vector3(porch.x - door.x, 0, porch.z - door.z).normalized()
	var hide_pos := Vector3(porch.x, 0, porch.z) + inward * 1.4
	jonah_dummy = _crouched_figure(hide_pos, atan2(inward.x, inward.z))
	jonah_it = add_interactable(Vector3(door.x, 0.8, door.z) + inward * 0.9, "E  -  \"Jonas. It's me. Come out.\"", 2.0)
	jonah_it.interacted.connect(_on_jonah_found)
	jonah_mark = {"pos": Vector2(door.x, door.z), "radius": 5.0, "label": "!"}
	map_marks.append(jonah_mark)


## The family house: an Elm Street house (the one nearest the attic house).
func _jonah_house() -> Dictionary:
	var best: Dictionary = {}
	var best_d := INF
	var ap: Vector3 = attic_info["pos"]
	for b in town.buildings:
		if b["street"] == "ELM STREET" and b["store"] == "" and b != attic_info:
			var d := (b["pos"] as Vector3).distance_to(ap)
			if d < best_d:
				best_d = d
				best = b
	return best


func after_setup() -> void:
	# The group gathers on the boardwalk outside the diner.
	var offsets := [Vector3(1.4, 0, -1.6), Vector3(2.6, 0, 0.2), Vector3(1.6, 0, 1.8), Vector3(3.2, 0, -1.4), Vector3(3.4, 0, 1.6), Vector3(4.4, 0, 0.0)]
	var i := 0
	for n in GameState.survivors:
		var off: Vector3 = offsets[i % offsets.size()] + Vector3(0.6 * floorf(i / offsets.size()), 0, 0)
		var s := spawn_survivor(n, player_start + off)
		start_names.append(n)
		_watch(s, true)
		i += 1
	start_count = start_names.size()
	_update_objective()


func on_vampires_spawned() -> void:
	# Three watch the obvious routes...
	_patrol([Vector3(-44, 0, 30.5), Vector3(-14, 0, 30.5)], [5.0, 4.0])                        # Elm Street, Front to Second
	_patrol([Vector3(-28, 0, -8), Vector3(-14, 0, -8), Vector3(-14, 0, 2), Vector3(-28, 0, 2)], [2.0, 2.5, 1.5, 2.5])   # town square
	_patrol([Vector3(-41.5, 0, -19.5), Vector3(-41.5, 0, 0.0)], [5.0, 3.0])                    # Second Street from the Ice Road
	# ...one walks Front Street south of the diner...
	_patrol([Vector3(1.5, 0, -32), Vector3(1.5, 0, -3)], [4.0, 3.0])
	# ...and the rest roam further out.
	for p in [Vector3(42, 0, -12), Vector3(18, 0, -48), Vector3(0, 0, -60), Vector3(46, 0, 56)]:
		spawn_vampire(p)
	# Same navmesh-height workaround as the survivors (see _watch).
	for v in vampires():
		(v as Vampire).agent.path_desired_distance = 1.0


func _patrol(route: Array, pauses: Array) -> void:
	var v := spawn_vampire(route[0], (route[0] + route[route.size() - 1]) * 0.5)
	var p := Day04Patrol.new()
	add_child(p)
	p.setup(v, route, pauses)


func on_day_started() -> void:
	_clock = 0.0


# ---------------------------------------------------------------- running

func day_process(delta: float) -> void:
	_clock += delta
	if not _tips.is_empty() and _clock >= _tips[0][0]:
		var tip: Array = _tips.pop_front()
		hint(tip[1], 6.0)


func _watch(s: Survivor, from_start: bool) -> void:
	# The baked navmesh can sit ~0.6 m above the snow in places; with the default
	# 0.5 m waypoint distance the agent never "reaches" its first path point.
	s.agent.path_desired_distance = 1.0
	s.agent.target_desired_distance = 1.0
	s.died_signal.connect(_on_survivor_died.bind(from_start))
	s.screamed.connect(_on_scream)


func _on_scream(_s: Survivor) -> void:
	if not _warned_scream:
		_warned_scream = true
		hint("Panic carries. Get them out of sight, under a house.", 4.0)


func _on_survivor_died(s: Survivor, from_start: bool) -> void:
	if day_over:
		return
	var limit := int(floor(start_count / 2.0))   # losing more than this fails the day
	if from_start:
		start_deaths += 1
		if start_deaths > limit:
			fail_day("Too many of them are gone. %d of %d didn't make it." % [start_deaths, start_count])
			return
		if start_deaths == limit:
			hint("%s is gone. Lose one more and this is over." % s.survivor_name, 5.0)
		else:
			hint("%s is gone. Lose more than half the group and this is over." % s.survivor_name, 5.0)
	else:
		hint("%s is gone. Keep the rest out of sight." % s.survivor_name, 5.0)
	_update_objective()


func _update_objective() -> void:
	var alive := alive_survivors().size() - arrived.size()
	var text := "Lead the group to the attic house on Second Street  (%d with you)" % maxi(alive, 0)
	if jonah_it != null and is_instance_valid(jonah_it) and jonah_it.enabled:
		text += "   ·   optional: Jonas, Elm Street (!)"
	objective(text)


func _on_jonah_found(_src: Interactable) -> void:
	if GameState.flags.get("jonas_joined", false):
		return
	jonah_it.enabled = false
	var pos := Vector3(jonah_it.global_position.x, 0.1, jonah_it.global_position.z)
	if jonah_dummy:
		jonah_dummy.queue_free()
		jonah_dummy = null
	var j := spawn_survivor("Jonas", pos)
	_watch(j, false)
	if not GameState.survivors.has("Jonas"):
		GameState.survivors.append("Jonas")
	GameState.flags["jonas_joined"] = true
	GameState.flags["has_rifle"] = true
	map_marks.erase(jonah_mark)
	hint("Jonas crawls out with Dad's hunting rifle. You take it. Quiet for now.", 6.0)
	_update_objective()


func _on_door_used(_src: Interactable) -> void:
	if day_over:
		return
	var at: Vector3 = door_it.global_position
	var newly := 0
	for s in alive_survivors():
		var sv := s as Survivor
		if arrived.has(sv.survivor_name):
			continue
		if Vector2(sv.global_position.x - at.x, sv.global_position.z - at.z).length() <= ARRIVE_RADIUS:
			_bring_inside(sv)
			newly += 1
	var outside := alive_survivors().size() - arrived.size()
	_update_objective()
	if outside <= 0 and not arrived.is_empty():
		_finish()
		return
	if arrived.is_empty():
		hint("Nobody's with you. Go back for them.", 3.5)
		return
	if newly == 0 and _confirm_shut:
		_finish()
		return
	_confirm_shut = true
	hint("%d still out there. Bring them here, or E again to shut the door." % outside, 5.0)


func _bring_inside(s: Survivor) -> void:
	arrived.append(s.survivor_name)
	s.remove_from_group("prey")
	for v in vampires():
		if (v as Vampire).target == s:
			(v as Vampire).target = null
	var d: float = attic_info["d"]
	var w: float = attic_info["w"]
	var col := inside_slots % 3
	var row := inside_slots / 3
	inside_slots += 1
	var local := Vector3(-d / 2.0 + 1.6 + row * 1.3, Town.FLOOR_Y + 0.35, -w / 2.0 + 1.6 + col * 1.4)
	s.global_position = attic_root.to_global(local)
	s.velocity = Vector3.ZERO
	s.set_order(Survivor.Order.HOLD)
	s.hold_point = s.global_position


func _finish() -> void:
	var total := arrived.size()
	GameState.survivors.assign(arrived)
	var lost := start_deaths
	var line := "%d made it into the attic house" % total
	if lost > 0:
		line += ", %d lost on the way" % lost
	line += ". Henrik pulls the ladder down.\n26 days until the sun returns."
	complete_day(line)


func on_player_died() -> void:
	pass


# ---------------------------------------------------------------- props

func _build_attic_interior() -> void:
	var d: float = attic_info["d"]
	var w: float = attic_info["w"]
	var h: float = attic_info["h"]
	var fy := Town.FLOOR_Y
	var floor_top := fy + 0.3
	var ceil_y := fy + h - 0.15
	var wood := Mats.flat(Color(0.16, 0.12, 0.09), 0.9)
	var trim := Mats.flat(Color(0.3, 0.26, 0.2), 0.85)
	var dark := Mats.flat(Color(0.02, 0.02, 0.025), 1.0)
	var r := attic_root
	# Ceiling hatch near the back, a dark opening with a frame and a pull cord.
	var hx := d * 0.18
	var hz := -w * 0.15
	town._box_m(r, Vector3(1.1, 0.02, 0.8), Vector3(hx, ceil_y - 0.01, hz), dark, false, 30.0)
	for s in [-1.0, 1.0]:
		town._box_m(r, Vector3(1.24, 0.06, 0.07), Vector3(hx, ceil_y - 0.03, hz + s * 0.43), trim, false, 30.0)
		town._box_m(r, Vector3(0.07, 0.06, 0.86), Vector3(hx + s * 0.59, ceil_y - 0.03, hz), trim, false, 30.0)
	# Hatch panel swung down on its hinge (towards the back wall).
	var panel := Node3D.new()
	panel.position = Vector3(hx + 0.55, ceil_y - 0.04, hz)
	panel.rotation.z = deg_to_rad(-75.0)
	r.add_child(panel)
	town._box_m(panel, Vector3(1.05, 0.05, 0.76), Vector3(-0.53, 0, 0), wood, false, 30.0)
	# Folding ladder from the hatch's front edge down to the floor.
	var top := Vector3(hx - 0.5, ceil_y - 0.05, hz)
	var bottom := Vector3(hx - 1.6, floor_top, hz)
	var v := top - bottom
	var length := v.length()
	var ladder := Node3D.new()
	ladder.position = (top + bottom) * 0.5
	ladder.rotation.z = atan2(-v.x, v.y)
	r.add_child(ladder)
	for s in [-1.0, 1.0]:
		town._box_m(ladder, Vector3(0.07, length, 0.06), Vector3(0, 0, s * 0.24), wood, false, 30.0)
	var rungs := int(length / 0.32)
	for i in rungs:
		var y := -length / 2.0 + 0.25 + i * 0.32
		town._box_m(ladder, Vector3(0.1, 0.04, 0.46), Vector3(0, y, 0), trim, false, 30.0)
	# Pull cord.
	town._box_m(r, Vector3(0.015, 0.7, 0.015), Vector3(hx - 0.45, ceil_y - 0.4, hz + 0.3), Mats.flat(Color(0.5, 0.45, 0.35)), false, 20.0)
	# A few things left behind: crates, a cot, a lantern.
	town._box_m(r, Vector3(0.7, 0.6, 0.7), Vector3(d / 2.0 - 0.6, floor_top + 0.3, w / 2.0 - 0.7), wood, true, 40.0)
	town._box_m(r, Vector3(0.6, 0.45, 0.6), Vector3(d / 2.0 - 0.65, floor_top + 0.85, w / 2.0 - 0.75), trim, false, 40.0)
	town._box_m(r, Vector3(1.9, 0.35, 0.8), Vector3(0.0, floor_top + 0.18, w / 2.0 - 0.6), Mats.flat(Color(0.25, 0.27, 0.22), 0.95), true, 40.0)
	town._box_m(r, Vector3(0.14, 0.22, 0.14), Vector3(d / 2.0 - 0.6, floor_top + 0.71, w / 2.0 - 0.7), Mats.glow(Color(1.0, 0.6, 0.25), 1.4), false, 40.0)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.6, 0.3)
	lamp.light_energy = 0.7
	lamp.omni_range = 5.0
	lamp.position = Vector3(d / 2.0 - 0.6, floor_top + 1.0, w / 2.0 - 0.7)
	r.add_child(lamp)


func _woodpile(pos: Vector3) -> void:
	var wood := Mats.flat(Color(0.2, 0.14, 0.09), 0.95)
	town._box_m(self, Vector3(3.0, 1.1, 1.2), pos + Vector3(0, 0.55, 0), wood, true, 70.0)
	town._box_m(self, Vector3(2.9, 0.08, 1.1), pos + Vector3(0, 1.14, 0), Mats.snow(), false, 60.0)


## A small hunched shape hugging its knees under the porch.
func _crouched_figure(pos: Vector3, yaw: float) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	add_child(root)
	var coat := Mats.flat(Color(0.18, 0.22, 0.3), 0.85)
	var skin := Mats.flat(Color(0.72, 0.56, 0.46), 0.6)
	var hair := Mats.flat(Color(0.25, 0.16, 0.08), 0.8)
	var torso := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.2
	cap.height = 0.7
	torso.mesh = cap
	torso.material_override = coat
	torso.position = Vector3(0, 0.38, 0)
	torso.rotation_degrees.x = 25.0
	torso.visibility_range_end = 40.0
	root.add_child(torso)
	var legs := MeshInstance3D.new()
	var lb := BoxMesh.new()
	lb.size = Vector3(0.36, 0.3, 0.45)
	legs.mesh = lb
	legs.material_override = Mats.flat(Color(0.1, 0.1, 0.13), 0.9)
	legs.position = Vector3(0, 0.15, -0.25)
	legs.visibility_range_end = 40.0
	root.add_child(legs)
	for part in [[0.11, skin, Vector3(0, 0.82, -0.1)], [0.118, hair, Vector3(0, 0.86, -0.06)]]:
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = part[0]
		sm.height = part[0] * 2.0
		mi.mesh = sm
		mi.material_override = part[1]
		mi.position = part[2]
		mi.visibility_range_end = 40.0
		root.add_child(mi)
	return root
