extends DayBase
## Day 2 - The Stranger: arrest the drifter at the gas pumps and walk him back
## to a cell in the police station while he calls out to the dark.

enum Phase { TO_GAS, ARREST, ESCORT, LOCKING, DONE }

const CALL_MIN := 15.0
const CALL_MAX := 25.0
const TELL_TIME := 4.0          # warning before each call; E within 3 m stops it
const CALL_NOISE := 20.0
const ALONE_WARN := 6.0
const ALONE_FAIL := 12.0

const CALLS := [
	"The Stranger:  \"Over here! Two of us, out in the open!\"",
	"The Stranger:  (a wet, rattling laugh that rolls down the empty street)",
	"The Stranger:  \"Officer's walking me home! Come say goodnight!\"",
	"The Stranger:  \"Smell that? Warm blood, going slow!\"",
]
const LINE_ARREST := "The Stranger:  \"No need for the irons, Officer. I'm only waiting. Same as you.\""
const LINE_FINAL := "The Stranger:  \"Lock it tight. Won't matter. This town stopped being yours the night the storm came in.\""
const LINE_MARTA := "Marit:  \"Bolting it now. And Officer - don't you bring him past my window.\""

var phase: Phase = Phase.TO_GAS
var stranger: Day02Stranger
var police: Dictionary
var arrest_it: Interactable
var shut_it: Interactable
var cell_it: Interactable
var marta_it: Interactable
var cell_door: Node3D
var cell_front := Vector3.ZERO
var cell_center := Vector3.ZERO
var call_t := 0.0
var telling := false
var call_index := 0
var alone_t := 0.0
var warned := false
var inside_noted := false
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	day_number = 2
	day_title = "THE STRANGER"
	subtitle = "7 February. The storm hasn't lifted. Nothing flies in or out."
	briefing = """The radio crackles just after six. Old Henrik, whispering: there's a man at the gas station. Sitting against a pump in the cold like he's waiting for a bus. Nobody in town knows him.

Whoever cut our power and our phones had help. I'd bet my badge it was him.

YOUR TASK
•  Go to the GAS station and arrest him.
•  Walk him back to the police station and lock him in the cell.
•  Optional: tell Marit at the DINER to lock up (!).

He'll call out to them on the way. When he draws a breath, get close and press E to shut him up. Don't leave him: if you get more than ten metres away he stops, and if he's left alone long enough he'll slip the cuffs.

WASD move  ·  Shift sprint  ·  Ctrl/C crouch  ·  F torch  ·  E use  ·  X spray  ·  M map"""
	# Front Street dangerous but crossable; nothing within 25 m of the office.
	vampire_spawns = [
		Vector3(3, 0, 44), Vector3(-24, 0, 38), Vector3(25, 0, 30),
		Vector3(2, 0, 4), Vector3(-30, 0, 18), Vector3(40, 0, 52),
	]


func setup_day() -> void:
	GameState.ensure_defaults(day_number)
	_rng.seed = 202
	police = town.landmarks["POLICE"]
	var door: Vector3 = police["door"]
	player_start = door + Vector3(0, 0.1, 0)
	var gas: Dictionary = town.landmarks["GAS"]
	var to_gas: Vector3 = (gas["pos"] as Vector3) - door
	player_yaw = atan2(-to_gas.x, -to_gas.z)

	_build_office()

	# The Stranger, sitting with his back to the west pump, facing up the street.
	var pumps: Vector3 = gas["pumps"]
	stranger = Day02Stranger.new()
	stranger.building = police
	stranger.position = pumps + Vector3(-1.5, 0.05, 0.62)
	stranger.rotation.y = PI
	stranger.follow_distance = 1.8
	add_child(stranger)

	arrest_it = _attach_interactable(stranger, "E  -  arrest him", 1.8)
	arrest_it.interacted.connect(_on_arrest)
	shut_it = _attach_interactable(stranger, "E  -  shut him up", 3.0)
	shut_it.enabled = false
	shut_it.interacted.connect(_on_shut_up)

	# A dying tube light over the pumps so you can see him.
	add_light(pumps + Vector3(0, 4.2, 0), Color(0.75, 0.85, 1.0), 0.9, 9.0, true)

	# Optional: Marit at the diner.
	var diner: Dictionary = town.landmarks["DINER"]
	marta_it = add_interactable((diner["porch"] as Vector3) + Vector3(0, 0.9, 0), "E  -  knock: tell Marit to lock up", 2.0)
	marta_it.interacted.connect(_on_marta)

	map_marks.append({"pos": Vector2(pumps.x, pumps.z), "radius": 8.0, "label": "?"})
	var dd: Vector3 = diner["door"]
	map_marks.append({"pos": Vector2(dd.x, dd.z), "radius": 5.0, "label": "!"})


func after_setup() -> void:
	stranger.player = player
	objective("Go to the GAS station. Henrik saw a stranger at the pumps")


func on_day_started() -> void:
	hint("Henrik (radio):  \"He's just sitting there, Officer. Grinning at nothing.\"", 6.0)


# ------------------------------------------------------------------ office

func _build_office() -> void:
	var root := town.make_enterable(police)
	var d: float = police["d"]
	var w: float = police["w"]
	var h: float = police["h"]
	var fy: float = police["floor_top"]
	var wood := Mats.flat(Color(0.26, 0.17, 0.1), 0.8)
	var dark := Mats.flat(Color(0.1, 0.08, 0.06), 0.85)
	var iron := Mats.flat(Color(0.18, 0.18, 0.19), 0.45, 0.7)
	var paper := Mats.flat(Color(0.7, 0.66, 0.55), 0.9)

	# Desk, chair, papers.
	var desk := Vector3(-0.6, fy, -w / 2.0 + 1.6)
	_prop(root, Vector3(0.9, 0.06, 1.8), desk + Vector3(0, 0.78, 0), wood, true)
	for c in [Vector2(-0.38, -0.82), Vector2(0.38, -0.82), Vector2(-0.38, 0.82), Vector2(0.38, 0.82)]:
		_prop(root, Vector3(0.06, 0.75, 0.06), desk + Vector3(c.x, 0.375, c.y), dark, false)
	_prop(root, Vector3(0.85, 0.5, 0.5), desk + Vector3(0, 0.45, 0.6), wood, true)   # drawers
	_prop(root, Vector3(0.3, 0.01, 0.22), desk + Vector3(-0.1, 0.815, -0.3), paper, false)
	_prop(root, Vector3(0.22, 0.01, 0.3), desk + Vector3(0.05, 0.818, 0.05), paper, false)
	var chair := desk + Vector3(0.85, 0, 0)
	_prop(root, Vector3(0.48, 0.06, 0.48), chair + Vector3(0, 0.46, 0), wood, true)
	_prop(root, Vector3(0.06, 0.55, 0.46), chair + Vector3(0.22, 0.75, 0), wood, false)
	for c in [Vector2(-0.2, -0.2), Vector2(0.2, -0.2), Vector2(-0.2, 0.2), Vector2(0.2, 0.2)]:
		_prop(root, Vector3(0.05, 0.45, 0.05), chair + Vector3(c.x, 0.225, c.y), dark, false)

	# The lamp: the only warm light in town tonight.
	var lamp := desk + Vector3(-0.15, 0.81, 0.55)
	_prop(root, Vector3(0.16, 0.04, 0.16), lamp + Vector3(0, 0.02, 0), iron, false)
	_prop(root, Vector3(0.03, 0.34, 0.03), lamp + Vector3(0, 0.2, 0), iron, false)
	_prop(root, Vector3(0.24, 0.14, 0.24), lamp + Vector3(0, 0.4, 0), Mats.glow(Color(1.0, 0.7, 0.35), 1.4), false)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.68, 0.38)
	l.light_energy = 1.4
	l.omni_range = 7.0
	l.shadow_enabled = true
	l.position = lamp + Vector3(0, 0.3, 0)
	root.add_child(l)

	# Gun rack on the back wall.
	var rack := Vector3(d / 2.0 - 0.2, fy, -w / 2.0 + 1.6)
	_prop(root, Vector3(0.06, 1.1, 1.3), rack + Vector3(0, 1.45, 0), wood, false)
	for i in 3:
		var z := -0.4 + i * 0.4
		_prop(root, Vector3(0.07, 0.95, 0.06), rack + Vector3(-0.07, 1.35, z), dark, false)
		_prop(root, Vector3(0.04, 0.5, 0.03), rack + Vector3(-0.07, 2.05, z), iron, false)
	_prop(root, Vector3(0.18, 0.04, 1.3), rack + Vector3(-0.08, 0.92, 0), wood, false)

	# The cell: back corner, bars as thin boxes, a swinging barred door.
	var bh := h - 0.3
	var xb := d / 2.0 - 2.5
	var z1 := w / 2.0 - 0.15
	var z0 := z1 - 3.2
	var cz := (z0 + z1) / 2.0
	var gap0 := cz - 0.5
	var gap1 := cz + 0.5
	var z := z0 + 0.1
	while z < z1:
		if z < gap0 - 0.02 or z > gap1 + 0.02:
			_prop(root, Vector3(0.05, bh, 0.05), Vector3(xb, fy + bh / 2.0, z), iron, true)
		z += 0.2
	var x := xb + 0.2
	while x < d / 2.0 - 0.1:
		_prop(root, Vector3(0.05, bh, 0.05), Vector3(x, fy + bh / 2.0, z0), iron, true)
		x += 0.2
	for y in [0.1, bh - 0.1]:
		_prop(root, Vector3(0.07, 0.07, z1 - z0), Vector3(xb, fy + y, cz), iron, false)
		_prop(root, Vector3(d / 2.0 - xb, 0.07, 0.07), Vector3((xb + d / 2.0) / 2.0, fy + y, z0), iron, false)
	_prop(root, Vector3(1.9, 0.12, 0.7), Vector3(d / 2.0 - 1.1, fy + 0.45, z1 - 0.4), wood, true)   # bunk
	_prop(root, Vector3(0.4, 0.3, 0.4), Vector3(d / 2.0 - 0.4, fy + 0.15, z0 + 0.4), dark, false)  # bucket
	cell_door = Node3D.new()
	cell_door.position = Vector3(xb, fy, gap0)
	cell_door.rotation.y = -PI * 0.45
	root.add_child(cell_door)
	var dzb := 0.1
	while dzb < 1.0:
		_prop(cell_door, Vector3(0.05, 2.2, 0.05), Vector3(0, 1.1, dzb), iron, false)
		dzb += 0.2
	for y in [0.1, 1.2, 2.2]:
		_prop(cell_door, Vector3(0.06, 0.06, 1.0), Vector3(0, y, 0.5), iron, false)

	cell_front = root.to_global(Vector3(xb - 0.7, fy, cz))
	cell_center = root.to_global(Vector3(xb + 1.1, fy, cz))
	cell_it = add_interactable(root.to_global(Vector3(xb - 0.6, fy + 1.0, cz)), "E  -  lock him in", 1.8)
	cell_it.interacted.connect(_on_cell_door)


func _prop(parent: Node, size: Vector3, pos: Vector3, mat: Material, collide: bool) -> Node3D:
	return town._box_m(parent, size, pos, mat, collide, 40.0)


func _attach_interactable(parent: Node3D, prompt: String, radius: float) -> Interactable:
	var it := Interactable.new()
	it.prompt_text = prompt
	var cs := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = radius
	cs.shape = sph
	it.add_child(cs)
	it.position = Vector3(0, 1.0, 0)
	parent.add_child(it)
	return it


# ------------------------------------------------------------------- flow

func day_process(delta: float) -> void:
	match phase:
		Phase.TO_GAS:
			if player.global_position.distance_to(stranger.global_position) < 9.0:
				phase = Phase.ARREST
				objective("Arrest the man sitting against the pump")
				hint("He doesn't look up. His breath doesn't fog.", 4.0)
		Phase.ESCORT:
			_escort_process(delta)


func _escort_process(delta: float) -> void:
	var dp := player.global_position.distance_to(stranger.global_position)
	if dp > Day02Stranger.STALL_DIST:
		alone_t += delta
		hud.set_meter("SLIPPING THE CUFFS", alone_t / ALONE_FAIL)
		if alone_t >= ALONE_WARN and not warned:
			warned = true
			hint("He's stopped walking. He's working at the cuffs - get back to him!", 4.0)
		if alone_t >= ALONE_FAIL:
			_escape()
			return
	else:
		if alone_t > 0.0:
			hud.set_meter("", 0.0)
		alone_t = 0.0
		warned = false

	call_t -= delta
	if call_t <= TELL_TIME and not telling:
		telling = true
		shut_it.enabled = true
		hint("He lifts his chin and draws a long, rattling breath...", TELL_TIME)
	if call_t <= 0.0:
		_call_out()

	if not inside_noted and stranger._in_building(stranger.global_position):
		inside_noted = true
		objective("Lock him in the cell at the back of the office")


func _call_out() -> void:
	telling = false
	shut_it.enabled = false
	call_t = _rng.randf_range(CALL_MIN, CALL_MAX)
	hint(CALLS[call_index % CALLS.size()], 4.5)
	call_index += 1
	var v: AudioStreamPlayer3D = stranger._voice
	v.stream = Sfx.get_stream("day02_laugh")
	v.pitch_scale = _rng.randf_range(0.85, 1.05)
	v.unit_size = 12.0
	v.play()
	get_tree().call_group("vampires", "hear_noise", stranger.global_position, CALL_NOISE)


func _on_arrest(_src: Interactable) -> void:
	if phase != Phase.ARREST and phase != Phase.TO_GAS:
		return
	phase = Phase.ESCORT
	arrest_it.enabled = false
	arrest_it.queue_free()
	stranger.set_cuffed(true)
	stranger.mode = Day02Stranger.Mode.CUFFED
	stranger.rotation.y = 0.0
	call_t = _rng.randf_range(CALL_MIN, CALL_MAX)
	hint(LINE_ARREST, 5.0)
	objective("Walk him back to the police station. Stay close to him")
	# Swap the gas mark for the office.
	var door: Vector3 = police["door"]
	map_marks[0] = {"pos": Vector2(door.x, door.z), "radius": 6.0, "label": "?"}


func _on_shut_up(_src: Interactable) -> void:
	if phase != Phase.ESCORT or not telling:
		return
	telling = false
	shut_it.enabled = false
	call_t = _rng.randf_range(CALL_MIN, CALL_MAX)
	hint("You grip his collar.  \"Not one word.\"  He swallows it, smiling.", 3.0)


func _on_marta(_src: Interactable) -> void:
	GameState.flags["marit_warned"] = true
	marta_it.enabled = false
	marta_it.queue_free()
	hint(LINE_MARTA, 5.0)
	for i in range(map_marks.size() - 1, -1, -1):
		if map_marks[i]["label"] == "!":
			map_marks.remove_at(i)


func _on_cell_door(_src: Interactable) -> void:
	if phase == Phase.LOCKING or phase == Phase.DONE:
		return
	if phase != Phase.ESCORT:
		hint("The cell is empty. Bring him in first.", 3.0)
		return
	if not stranger._in_building(stranger.global_position) \
			or stranger.global_position.distance_to(cell_front) > 5.0:
		hint("He isn't here. Bring him to the cell.", 3.0)
		return
	phase = Phase.LOCKING
	cell_it.enabled = false
	shut_it.enabled = false
	telling = false
	hud.set_meter("", 0.0)
	objective("Lock him in")
	stranger.scripted_path.assign([cell_front, cell_center])
	stranger.mode = Day02Stranger.Mode.JAILING
	stranger.reached_cell.connect(_on_in_cell, CONNECT_ONE_SHOT)


func _on_in_cell() -> void:
	stranger.look_at(Vector3(cell_front.x, stranger.global_position.y, cell_front.z), Vector3.UP)
	var t := create_tween()
	t.tween_property(cell_door, "rotation:y", 0.0, 0.6)
	var clank := AudioStreamPlayer3D.new()
	clank.stream = Sfx.get_stream("hit")
	clank.pitch_scale = 0.6
	cell_door.add_child(clank)
	clank.play()
	GameState.flags["stranger_jailed"] = true
	await get_tree().create_timer(1.2).timeout
	if day_over:
		return
	hint(LINE_FINAL, 6.0)
	await get_tree().create_timer(5.0).timeout
	if day_over:
		return
	phase = Phase.DONE
	complete_day("He's behind bars, still smiling. Something on the roof answers him.")


func _escape() -> void:
	phase = Phase.DONE
	hud.set_meter("", 0.0)
	stranger.set_cuffed(false)
	# Run for the darkest alley away from the player.
	var best := stranger.global_position + Vector3(0, 0, -30)
	var best_d := 0.0
	for a in town.alleys:
		var da: float = a.distance_to(stranger.global_position)
		if da > 15.0 and da < 40.0:
			var away: float = a.distance_to(player.global_position)
			if away > best_d:
				best_d = away
				best = a
	stranger.run_target = best
	stranger.mode = Day02Stranger.Mode.ESCAPED
	fail_day("The Stranger got away.")
