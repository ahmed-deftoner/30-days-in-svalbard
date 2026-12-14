extends DayBase
## Day 13 - Lost Children: Nora and Sander never came home from the SCHOOL.
## Search the dark classrooms, find them hiding in the locker room (a torch in
## their faces sets them screaming), then lead them home to the ATTIC HOUSE
## hand in hand. Holding hands (H) keeps the torch off; let go and they crouch
## where they are, or crawl under the nearest house.
## Fail: you die, or both children die. One child dying is permanent.
## New system: Child (scripts/child.gd) + LightShy (scripts/light_shy.gd).

enum Step { TO_SCHOOL, SEARCH, FOUND }

const HOLD_SPEED := 0.85          # player speed while holding hands (no sprint)
const HOLD_REACH := 2.6           # how close a child must be to take their hand
const HOME_RADIUS := 7.0          # children count as home within this of the door
const CLUES_NEEDED := 2           # classrooms searched before the locker-room nudge

## School interior, in the school's local frame: the front wall (with the
## entrance) is at x = -6, the back at x = 6; z runs -13 (west) .. 13 (east).
## Corridor along the front, three classrooms and the locker room behind it.
const H_OUT := 4.6
const H_IN := 3.4
const CORR_X := -2.5               # corridor wall
const DIVIDERS := [-6.5, 0.0, 6.5]
const ROOM_DOORS := [-9.6, -3.25, 3.25, 9.6]   # doorways in the corridor wall (z)
const ROOM_CENTRES := [-9.65, -3.25, 3.25]     # classrooms 1-3 (z)
const KID_SPOTS := [Vector3(4.85, 0.05, 9.2), Vector3(4.95, 0.05, 10.15)]

var step := Step.TO_SCHOOL
var school: Dictionary
var attic: Dictionary
var sroot: Node3D
var kids: Array[Child] = []
var holding := false
var clues := 0
var home_it: Interactable
var kid_its: Array[Interactable] = []

var _slowed := false
var _whispered := false
var _light_scream_hint := false
var _panic_hint := false
var _hold_hint := false
var _confirm_leave := false
var _entered_hint := false
var _clock := 0.0

var paint: Material
var dark_paint: Material
var wood: Material
var metal: Material


func _init() -> void:
	day_number = 13
	day_title = "LOST CHILDREN"
	subtitle = "18 February. Two pairs of small boot prints."
	dressing_corpses = Vector2i(1, 4)


# ---------------------------------------------------------------- setup

func setup_day() -> void:
	GameState.ensure_defaults(day_number)
	# A replay starts from before the children were found.
	for k in GameState.KIDS:
		GameState.survivors.erase(k)
	for f in ["kids_found", "nora_alive", "sander_alive"]:
		GameState.flags.erase(f)
	_add_hands_action()

	school = town.landmarks["SCHOOL"]
	attic = town.landmarks["ATTIC HOUSE"]
	var door: Vector3 = attic["door"]
	player_start = door + Vector3(0, 0.1, 1.2)
	var sdoor: Vector3 = school["door"]
	var to_school := sdoor - player_start
	player_yaw = atan2(-to_school.x, -to_school.z)

	# The default patroller behind the school would sit on top of the search.
	vampire_spawns = vampire_spawns.filter(func(p): return (p as Vector3).distance_to(Vector3(18, 0, -46)) > 1.0)
	vampire_spawns.append(Vector3(10, 0, -56))

	_build_school()

	home_it = add_interactable(door + Vector3(0.4, 0.9, 0.0), "E  -  get the children inside", 2.2)
	home_it.interacted.connect(_on_home)

	var sp: Vector3 = school["pos"]
	var ap: Vector3 = attic["pos"]
	map_marks.append({"pos": Vector2(sp.x, sp.z), "radius": 11.0, "label": "SCHOOL"})
	map_marks.append({"pos": Vector2(ap.x, ap.z), "radius": 7.0, "label": "ATTIC"})
	map_legend = "the school, home"
	briefing = _make_briefing()


func _make_briefing() -> String:
	var dog := ""
	if GameState.flags.get("has_dog", false):
		dog = "\n\nSkygge stays in the attic. One bark out there and the whole street would know."
	return """Jonas came back from the woodpile white in the face. Two pairs of small boot prints in the fresh snow, in and out of the SCHOOL's front door. Hours old, no more.

Nora and her little brother Sander. Eight and five. Their mother walked them to school the morning the sun went down for the last time, and nobody has seen them since. We'd stopped saying their names.

Children who have lasted thirteen days out there will have learned one thing: when a light finds you, it's them. If your torch finds Nora and Sander before your voice does, they'll scream, and everything in town will hear it.%s

YOUR TASK
•  Search the SCHOOL's classrooms for Nora and Sander.
•  Torch OFF before you get close. Find them in the dark, then E.
•  Lead them home to the ATTIC HOUSE hand in hand. H holds or lets go of their hands. While you hold them, the torch stays off.
•  Let go and they crouch where they are, or crawl under the nearest house.
•  If one of them dies, it's for good. If both do, it's over.

WASD move  ·  Ctrl/C crouch  ·  F torch  ·  H hands  ·  E use  ·  X spray  ·  M map""" % dog


func after_setup() -> void:
	var names: Array = GameState.KIDS
	var hats := [Color(0.78, 0.16, 0.3), Color(0.9, 0.68, 0.12)]
	var outfits := [1, 3]
	for i in names.size():
		var k := Child.new()
		k.survivor_name = names[i]
		k.outfit_index = outfits[i % outfits.size()]
		k.hat_color = hats[i % hats.size()]
		k.position = sroot.to_global(KID_SPOTS[i % KID_SPOTS.size()])
		k.rotation.y = sroot.global_rotation.y + PI / 2.0 + (0.3 if i == 0 else -0.4)
		add_child(k)
		k.screamed.connect(_on_kid_screamed)
		k.died_signal.connect(_on_kid_died)
		k.hand_lost.connect(_on_hand_lost)
		kids.append(k)
		var it := Interactable.new()
		it.prompt_text = "E  -  \"Nora? Sander? It's all right. I'm taking you home.\""
		var cs := CollisionShape3D.new()
		var sph := SphereShape3D.new()
		sph.radius = 1.8
		cs.shape = sph
		it.add_child(cs)
		it.position = Vector3(0, 0.6, 0)
		k.add_child(it)
		it.interacted.connect(_on_kid_used.bind(k))
		kid_its.append(it)
	_update_objective()


func on_vampires_spawned() -> void:
	# One walks the Ice Road in front of the school.
	var v := spawn_vampire(Vector3(9.0, 0, -19.5), Vector3(22.0, 0, -19.5))
	var p := Day04Patrol.new()
	add_child(p)
	p.setup(v, [Vector3(9.0, 0, -19.5), Vector3(34.0, 0, -19.5)], [4.0, 3.0])


func on_day_started() -> void:
	_clock = 0.0
	hint("The SCHOOL is across town, on the Ice Road. M for the map.", 5.0)


func _add_hands_action() -> void:
	if InputMap.has_action("hands"):
		return
	InputMap.add_action("hands")
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_H
	InputMap.action_add_event("hands", ev)


# ---------------------------------------------------------------- input

## Runs before the player's _unhandled_input, so F can be refused while both
## hands are full.
func _input(event: InputEvent) -> void:
	if day_over or player == null or player.dead or get_tree().paused:
		return
	if event.is_action_pressed("flashlight") and holding:
		get_viewport().set_input_as_handled()
		hint("Both hands are taken. Let go (H) to use the torch.", 2.5)
	elif event.is_action_pressed("hands") and not event.is_echo():
		get_viewport().set_input_as_handled()
		toggle_hands()


func toggle_hands() -> void:
	if step != Step.FOUND:
		return
	if holding:
		for k in kids:
			if k.is_held():
				k.let_go()
		_refresh_holding()
		hint("You let go. They crouch where they stand, or crawl under the nearest house.\nTorch is yours again (F). Don't point it at them.", 5.0)
		_update_objective()
		return
	if not take_hands():
		var nearest := INF
		for k in kids:
			if not k.dead:
				nearest = minf(nearest, k.global_position.distance_to(player.global_position))
		if nearest < INF:
			hint("Get closer to them first (%d m)." % int(ceil(nearest)), 2.0)


## Takes the hand of every living child within reach. True if anyone took it.
func take_hands() -> bool:
	var reach: Array[Child] = []
	for k in kids:
		if not k.dead and not k.is_held() and k.global_position.distance_to(player.global_position) <= HOLD_REACH:
			reach.append(k)
	if reach.is_empty():
		return false
	# Left hand first, unless the other child already has it.
	var left_taken := false
	for k in kids:
		if k.is_held() and k.hand_side < 0.0:
			left_taken = true
	for k in reach:
		k.take_hand(1.0 if left_taken else -1.0)
		left_taken = true
	player.flashlight_on = false
	_refresh_holding()
	_update_objective()
	return true


# ---------------------------------------------------------------- running

func day_process(delta: float) -> void:
	_clock += delta
	_refresh_holding()
	if holding:
		player.flashlight_on = false
		player.flashlight.visible = false
		player.can_sprint = false
		player.speed_mult = HOLD_SPEED
		_slowed = true
	elif _slowed:
		_slowed = false
		player.can_sprint = true
		player.speed_mult = 1.0

	for i in kids.size():
		var k := kids[i]
		var it := kid_its[i]
		it.enabled = not k.dead and not k.is_held()
		if step == Step.FOUND:
			it.prompt_text = "E  -  take %s's hand" % k.survivor_name

	var lp := sroot.to_local(player.global_position)
	if step == Step.TO_SCHOOL and _in_school(lp):
		step = Step.SEARCH
		_update_objective()
		if not _entered_hint:
			_entered_hint = true
			hint("Dark. Chalk dust and cold. Somewhere deeper in, very quietly, someone is crying.", 6.0)
	if step != Step.FOUND and not _whispered and player.flashlight_on and _in_locker_room(lp) \
			and _nearest_kid_dist() < 8.0:
		_whispered = true
		hint("A tiny voice from behind the lockers: \"...turn it off... please turn it off...\"", 5.0)

	if step == Step.FOUND:
		var fear := 0.0
		for k in kids:
			if not k.dead:
				fear = maxf(fear, k.panic)
		hud.set_meter("THEIR FEAR", fear)


func _refresh_holding() -> void:
	holding = false
	for k in kids:
		if k.is_held():
			holding = true


func _in_school(lp: Vector3) -> bool:
	return absf(lp.x) < 5.8 and absf(lp.z) < 12.8 and lp.y < 3.0


func _in_locker_room(lp: Vector3) -> bool:
	return lp.x > CORR_X and lp.z > 6.5 and lp.z < 12.8 and lp.x < 5.8


func _nearest_kid_dist() -> float:
	var best := INF
	for k in kids:
		if not k.dead:
			best = minf(best, k.global_position.distance_to(player.global_position))
	return best


func _update_objective() -> void:
	match step:
		Step.TO_SCHOOL:
			objective("Find Nora and Sander at the SCHOOL")
		Step.SEARCH:
			if clues >= CLUES_NEEDED:
				objective("Check the LOCKER ROOM (east end). Torch OFF before you get close")
			else:
				objective("Search the classrooms (%d/3)  ·  torch off near the children" % clues)
		Step.FOUND:
			var names: Array[String] = []
			for k in kids:
				if not k.dead:
					names.append(k.survivor_name)
			var who := " and ".join(names)
			if holding:
				objective("Lead %s home to the ATTIC HOUSE  ·  H let go" % who)
			else:
				objective("Lead %s home to the ATTIC HOUSE  ·  H hold hands" % who)


# ---------------------------------------------------------------- children

func _on_kid_used(_src: Interactable, k: Child) -> void:
	if k.dead or day_over:
		return
	if step != Step.FOUND:
		if player.flashlight_on:
			k.scream("light")
			hint("Not with a torch in their faces. Switch it off (F).", 3.5)
			return
		_on_found()
		return
	take_hands()


func _on_found() -> void:
	step = Step.FOUND
	for k in kids:
		k.sobbing = false
	var took := take_hands()
	if took:
		var names: Array[String] = []
		for k in kids:
			if k.is_held():
				names.append(k.survivor_name)
		hint("Two small hands, ice cold, grab yours and won't let go. %s.\nNo torch while you hold them. H lets go; they'll crouch and wait for you." % " and ".join(names), 7.0)
	_update_objective()


func _on_kid_screamed(k: Survivor) -> void:
	var c := k as Child
	if c == null or day_over:
		return
	if c.last_scream == "light":
		if not _light_scream_hint:
			_light_scream_hint = true
			hint("%s screams at the light. Every one of them heard that.\nTorch OFF (F). Then go to them in the dark." % c.survivor_name, 6.0)
	elif not _panic_hint:
		_panic_hint = true
		hint("%s screams. They're too close. Hold them (H) or get them under cover." % c.survivor_name, 5.0)


func _on_hand_lost(k: Child) -> void:
	_refresh_holding()
	if not day_over and not k.dead:
		hint("%s's hand slips out of yours. Go back for them." % k.survivor_name, 3.5)
		_update_objective()


func _on_kid_died(s: Survivor) -> void:
	_refresh_holding()
	if day_over:
		return
	var alive := kids.filter(func(k): return not k.dead)
	if alive.is_empty():
		fail_day("Nora and Sander are gone.")
		return
	var other: Child = alive[0]
	var line := "%s is gone. Don't lose %s too."
	if other.is_held():
		line = "%s is gone. %s is still holding on. Get them home."
	hint(line % [s.survivor_name, other.survivor_name], 5.0)
	_update_objective()


# ---------------------------------------------------------------- home

func _on_home(_src: Interactable) -> void:
	if day_over:
		return
	if step != Step.FOUND:
		hint("Not without the children.", 2.5)
		return
	var door: Vector3 = attic["door"]
	var home: Array[Child] = []
	var behind: Array[Child] = []
	for k in kids:
		if k.dead:
			continue
		if k.global_position.distance_to(door) <= HOME_RADIUS or k.global_position.distance_to(player.global_position) <= HOME_RADIUS:
			home.append(k)
		else:
			behind.append(k)
	if home.is_empty():
		hint("They're not with you.", 2.5)
		return
	if not behind.is_empty() and not _confirm_leave:
		_confirm_leave = true
		hint("%s isn't with you. Go back, or E again to go up without them." % behind[0].survivor_name, 5.0)
		return
	_finish(home, behind)


func _finish(home: Array[Child], behind: Array[Child]) -> void:
	GameState.flags["kids_found"] = true
	var home_names: Array[String] = []
	for k in home:
		home_names.append(k.survivor_name)
		if not GameState.survivors.has(k.survivor_name):
			GameState.survivors.append(k.survivor_name)
	for n in GameState.KIDS:
		GameState.flags["%s_alive" % (n as String).to_lower()] = home_names.has(n)
	var lines: Array[String] = []
	var carer := "Someone"
	for n in ["Marit", "Ruiz", "Henrik", "Ada", "Jonas"]:
		if GameState.survivors.has(n):
			carer = n
			break
	if home.size() == 2:
		lines.append("Nora goes up the ladder first and reaches down for her brother. %s wraps them both in every blanket in the attic." % carer)
	else:
		lines.append("%s climbs the ladder alone. %s wraps a blanket round a child who won't stop shaking." % [home_names[0], carer])
	for k in kids:
		if k.dead:
			lines.append("%s didn't come home. Nobody says the name out loud." % k.survivor_name)
	for k in behind:
		lines.append("%s is still out there in the dark." % k.survivor_name)
	if GameState.flags.get("has_dog", false):
		lines.append("Skygge noses at their mittens, then lies down across their feet and won't move.")
	lines.append("17 days until the sun returns.")
	complete_day("\n".join(lines))


func on_player_died() -> void:
	pass


# ---------------------------------------------------------------- the school

func _b(size: Vector3, pos: Vector3, mat: Material, collide := true) -> Node3D:
	return town._box_m(sroot, size, pos, mat, collide)


## Swaps the solid school block for an interior. Everything goes under the
## navigation region so children (and the pack) can walk the corridors.
func _build_school() -> void:
	var sp: Vector3 = school["pos"]
	var root: Node3D = null
	for c in town.nav_region.get_children():
		if c is Node3D and (c as Node3D).position.is_equal_approx(sp) and not (c is StaticBody3D):
			root = c
			break
	if root == null:
		push_error("Day 13: school root not found")
		return
	# Remove the solid brick block and the painted front door; keep the rest.
	for c in root.get_children():
		var n := c as Node3D
		if n == null:
			continue
		var bm := _first_box_mesh(n)
		if bm == null:
			continue
		if bm.size.is_equal_approx(Vector3(12, 4.6, 26)) or bm.size.is_equal_approx(Vector3(0.12, 2.4, 2.2)):
			root.remove_child(n)
			n.free()
	sroot = Node3D.new()
	sroot.name = "SchoolInterior"
	root.add_child(sroot)

	paint = Mats.flat(Color(0.36, 0.4, 0.34), 0.9)
	dark_paint = Mats.flat(Color(0.16, 0.2, 0.18), 0.9)
	wood = Mats.flat(Color(0.36, 0.26, 0.15), 0.8)
	metal = Mats.flat(Color(0.2, 0.28, 0.34), 0.45, 0.5)
	_shell()
	_inner_walls()
	_corridor()
	for i in ROOM_CENTRES.size():
		_classroom(i, ROOM_CENTRES[i])
	_locker_room()


func _first_box_mesh(n: Node3D) -> BoxMesh:
	for c in n.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh is BoxMesh:
			return (c as MeshInstance3D).mesh as BoxMesh
	return null


func _shell() -> void:
	var brick := Mats.siding(Color(0.33, 0.17, 0.12))
	# Outer walls, the front one with the entrance in the middle.
	_b(Vector3(0.3, H_OUT, 26.0), Vector3(5.85, H_OUT / 2.0, 0), brick)
	for s in [-1.0, 1.0]:
		_b(Vector3(12.0, H_OUT, 0.3), Vector3(0, H_OUT / 2.0, s * 12.85), brick)
		_b(Vector3(0.3, H_OUT, 12.0), Vector3(-5.85, H_OUT / 2.0, s * 7.0), brick)
	_b(Vector3(0.3, H_OUT - 2.6, 2.0), Vector3(-5.85, 2.6 + (H_OUT - 2.6) / 2.0, 0), brick)
	# Floor, ceiling, painted inside faces.
	_b(Vector3(11.4, 0.03, 25.4), Vector3(0, 0.015, 0), Mats.flat(Color(0.2, 0.19, 0.16), 0.55), false)
	_b(Vector3(11.4, 0.1, 25.4), Vector3(0, H_IN + 0.05, 0), Mats.flat(Color(0.26, 0.26, 0.24), 0.95), false)
	_b(Vector3(0.02, H_IN, 25.4), Vector3(5.69, H_IN / 2.0, 0), paint, false)
	for s in [-1.0, 1.0]:
		_b(Vector3(11.4, H_IN, 0.02), Vector3(0, H_IN / 2.0, s * 12.69), paint, false)
		_b(Vector3(0.02, H_IN, 11.7), Vector3(-5.69, H_IN / 2.0, s * 6.85), paint, false)
	# Frosted windows along the front: the only light is what the snow gives back.
	var glass := Mats.glow(Color(0.16, 0.2, 0.32), 0.35)
	for i in 9:
		var wz := -13.0 + 2.0 + i * 2.75
		if absf(wz) < 1.5:
			continue
		_b(Vector3(0.04, 1.6, 2.0), Vector3(-5.68, 2.6, wz), glass, false)
		_b(Vector3(0.1, 0.08, 2.1), Vector3(-5.66, 1.78, wz), wood, false)
	# The front door hangs open against the inside wall.
	var leaf := _b(Vector3(0.9, 2.3, 0.06), Vector3(-5.2, 1.15, 1.05), Mats.flat(Color(0.12, 0.15, 0.2), 0.5, 0.4), false)
	leaf.rotation.y = 0.2


func _inner_walls() -> void:
	# Corridor wall with a doorway into each room.
	_wall_along_z(CORR_X, -12.7, 12.7, ROOM_DOORS, 1.8)
	# Dividers between the rooms; classrooms 1-2 and 3-locker room connect at the back.
	for z in DIVIDERS:
		var doors: Array = [3.5] if absf(z) > 1.0 else []
		_wall_along_x(z, CORR_X + 0.1, 5.7, doors, 1.6)


func _wall_along_z(x: float, z0: float, z1: float, doors: Array, gap: float) -> void:
	var cuts: Array = [z0]
	for d in doors:
		cuts.append(float(d) - gap / 2.0)
		cuts.append(float(d) + gap / 2.0)
	cuts.append(z1)
	for i in range(0, cuts.size(), 2):
		var a: float = cuts[i]
		var b: float = cuts[i + 1]
		if b - a > 0.05:
			_b(Vector3(0.2, H_IN, b - a), Vector3(x, H_IN / 2.0, (a + b) / 2.0), paint)
	for d in doors:
		_b(Vector3(0.2, H_IN - 2.3, gap), Vector3(x, 2.3 + (H_IN - 2.3) / 2.0, float(d)), paint)
		_b(Vector3(0.24, 0.08, gap + 0.1), Vector3(x, 2.3, float(d)), wood, false)


func _wall_along_x(z: float, x0: float, x1: float, doors: Array, gap: float) -> void:
	var cuts: Array = [x0]
	for d in doors:
		cuts.append(float(d) - gap / 2.0)
		cuts.append(float(d) + gap / 2.0)
	cuts.append(x1)
	for i in range(0, cuts.size(), 2):
		var a: float = cuts[i]
		var b: float = cuts[i + 1]
		if b - a > 0.05:
			_b(Vector3(b - a, H_IN, 0.2), Vector3((a + b) / 2.0, H_IN / 2.0, z), paint)
	for d in doors:
		_b(Vector3(gap, H_IN - 2.3, 0.2), Vector3(float(d), 2.3 + (H_IN - 2.3) / 2.0, z), paint)


func _corridor() -> void:
	# Exit sign over the entrance and two emergency lamps on their last battery.
	var sign := Label3D.new()
	sign.text = "UTGANG"
	sign.font_size = 40
	sign.modulate = Color(0.35, 1.0, 0.45)
	sign.position = Vector3(-5.6, 2.85, 0)
	sign.rotation_degrees.y = 90.0
	sroot.add_child(sign)
	_b(Vector3(0.06, 0.22, 0.7), Vector3(-5.64, 2.85, 0), Mats.glow(Color(0.1, 0.45, 0.15), 0.8), false)
	_local_light(Vector3(-5.2, 2.8, 0), Color(0.3, 1.0, 0.4), 0.35, 4.0, false)
	_local_light(Vector3(-4.2, 3.1, -11.6), Color(1.0, 0.2, 0.12), 0.55, 7.0, true)
	_local_light(Vector3(-4.2, 3.1, 11.6), Color(1.0, 0.25, 0.15), 0.3, 5.0, true)
	for z in [-11.6, 11.6]:
		_b(Vector3(0.2, 0.12, 0.3), Vector3(-4.2, 3.32, z), Mats.glow(Color(1.0, 0.25, 0.15), 0.6), false)

	# Coat pegs along the corridor wall; a few coats nobody came back for.
	_b(Vector3(0.06, 0.08, 24.0), Vector3(CORR_X - 0.14, 1.45, 0), wood, false)
	var coat_cols := [Color(0.55, 0.12, 0.12), Color(0.12, 0.25, 0.5), Color(0.5, 0.45, 0.1), Color(0.2, 0.35, 0.2), Color(0.4, 0.2, 0.4)]
	var r := RandomNumberGenerator.new()
	r.seed = 1313
	for i in 11:
		var z := -12.0 + i * 2.3 + r.randf_range(-0.3, 0.3)
		var near_door := false
		for d in ROOM_DOORS:
			if absf(z - float(d)) < 1.3:
				near_door = true
		if near_door or r.randf() < 0.3:
			continue
		var coat := _b(Vector3(0.14, 0.65, 0.4), Vector3(CORR_X - 0.2, 1.08, z), Mats.flat(coat_cols[r.randi() % coat_cols.size()], 0.95), false)
		coat.rotation.x = r.randf_range(-0.08, 0.08)
	# A bench and a dropped boot on the corridor floor (keeps the lane clear).
	_b(Vector3(0.4, 0.42, 2.2), Vector3(CORR_X - 0.45, 0.21, -6.5), wood)
	_b(Vector3(0.14, 0.22, 0.28), Vector3(-4.4, 0.11, -1.9), Mats.flat(Color(0.5, 0.1, 0.12), 0.8), false)
	# Notice board opposite the entrance.
	_b(Vector3(0.05, 1.1, 1.8), Vector3(CORR_X - 0.13, 1.7, 0), Mats.flat(Color(0.45, 0.33, 0.2), 0.95), false)
	var pins := [Color(0.85, 0.82, 0.7), Color(0.7, 0.8, 0.9), Color(0.9, 0.75, 0.6), Color(0.8, 0.85, 0.7)]
	for i in 6:
		var p := _b(Vector3(0.02, 0.28, 0.22), Vector3(CORR_X - 0.16, 1.5 + (i % 2) * 0.4, -0.6 + floorf(i / 2.0) * 0.55), Mats.flat(pins[i % pins.size()], 0.95), false)
		p.rotation.x = r.randf_range(-0.15, 0.15)
	# Something was dragged out of classroom 1.
	var west := sroot.to_global(Vector3(-4.0, 0.0, -9.6))
	Gore.wall(self, sroot.to_global(Vector3(CORR_X - 0.12, 1.1, -8.4)), _wdir(Vector3(-1, 0, 0)), Vector2(0.9, 1.3), "hand")
	Gore.wall(self, sroot.to_global(Vector3(-5.66, 1.2, -4.0)), _wdir(Vector3(1, 0, 0)), Vector2(1.6, 1.0), "smear")
	Gore.ground(self, west, Vector2(3.6, 1.2), Gore.tex("drag", 0), sroot.global_rotation.y + PI / 2.0)


func _wdir(local_dir: Vector3) -> Vector3:
	return sroot.global_transform.basis * local_dir


func _local_light(pos: Vector3, color: Color, energy: float, rng_m: float, flicker: bool) -> void:
	var l: OmniLight3D = FlickerLight.new() if flicker else OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = rng_m
	l.position = pos
	if flicker:
		(l as FlickerLight).base_energy = energy
	sroot.add_child(l)


func _classroom(idx: int, zc: float) -> void:
	# Blackboard on the back wall, chalk still on it.
	_b(Vector3(0.06, 1.2, 3.6), Vector3(5.65, 1.65, zc), Mats.flat(Color(0.07, 0.13, 0.1), 0.95), false)
	_b(Vector3(0.12, 0.05, 3.6), Vector3(5.6, 1.03, zc), wood, false)
	var chalk: String = ["LEKSER: LES SIDE 12-14", "DAGER TIL SOLA KOMMER: 16", "IKKE SKRU PÅ LYSET"][idx]
	var lbl := Label3D.new()
	lbl.text = chalk
	lbl.font_size = 40 if idx < 2 else 54
	lbl.modulate = Color(0.85, 0.85, 0.8, 0.85)
	lbl.position = Vector3(5.6, 1.75, zc)
	lbl.rotation_degrees.y = -90.0
	if idx == 2:
		lbl.rotation_degrees.z = 3.0
	sroot.add_child(lbl)
	# Teacher's desk.
	_b(Vector3(0.8, 0.76, 1.5), Vector3(4.4, 0.38, zc), wood)
	# Two columns of pupils' desks, three rows; a few knocked over.
	var r := RandomNumberGenerator.new()
	r.seed = 77 + idx
	for row in 3:
		for col in [-1.1, 1.1]:
			var x := 0.0 + row * 1.5
			var z: float = zc + float(col)
			if r.randf() < 0.22:
				var fallen := _b(Vector3(0.5, 0.72, 0.7), Vector3(x - 0.2, 0.25, z + r.randf_range(-0.2, 0.2)), wood)
				fallen.rotation = Vector3(0, r.randf_range(-0.5, 0.5), PI / 2.0)
				continue
			var desk := _b(Vector3(0.5, 0.72, 0.7), Vector3(x, 0.36, z), wood)
			desk.rotation.y = r.randf_range(-0.12, 0.12)
			var chair := _b(Vector3(0.38, 0.45, 0.38), Vector3(x - 0.55, 0.225, z + r.randf_range(-0.1, 0.1)), metal, false)
			chair.rotation.y = r.randf_range(-0.3, 0.3)
	# Pupils' drawings along the side walls.
	var cols := [Color(0.9, 0.85, 0.6), Color(0.8, 0.88, 0.95), Color(0.95, 0.8, 0.75), Color(0.85, 0.95, 0.8)]
	for i in 4:
		var side := -1.0 if i < 2 else 1.0
		var zw := zc + side * 2.95
		if absf(zw - 6.5) < 0.3 or absf(zw + 6.5) < 0.3 or absf(zw) < 0.3:
			zw -= side * 0.1
		var pic := _b(Vector3(0.45, 0.35, 0.02), Vector3(0.6 + (i % 2) * 1.6, 1.9, zw), Mats.flat(cols[(i + idx) % cols.size()], 0.95), false)
		pic.rotation.z = r.randf_range(-0.1, 0.1)

	# The clue in this room.
	var it: Interactable
	match idx:
		0:
			# Nora's school bag on a desk.
			_b(Vector3(0.18, 0.34, 0.3), Vector3(1.5, 0.89, zc - 1.1), Mats.flat(Color(0.75, 0.2, 0.35), 0.9), false)
			it = _clue(Vector3(1.5, 0.95, zc - 1.1), "E  -  look at the school bag",
				"A pink school bag, NORA stitched on the strap. The lunchbox inside is empty and licked clean.\nSomeone has been living in here.")
		1:
			# A nest under the teacher's desk.
			for j in 4:
				var c := _b(Vector3(0.6, 0.12, 0.5), Vector3(4.6 + r.randf_range(-0.2, 0.3), 0.08 + j * 0.05, zc + r.randf_range(-0.5, 0.5)), Mats.flat([Color(0.3, 0.3, 0.45), Color(0.6, 0.55, 0.4), Color(0.45, 0.15, 0.15)][j % 3], 0.95), false)
				c.rotation.y = r.randf()
			it = _clue(Vector3(3.8, 0.6, zc), "E  -  look under the desk",
				"A nest of gym towels and coats under the teacher's desk. Biscuit wrappers, a crayon, a drawing of a big yellow sun.\nSmall enough for two children. Cold now.")
		2:
			# A crayon drawing taped to the board.
			_b(Vector3(0.03, 0.42, 0.56), Vector3(5.6, 1.6, zc - 1.25), Mats.flat(Color(0.92, 0.9, 0.82), 0.95), false)
			_b(Vector3(0.035, 0.2, 0.06), Vector3(5.59, 1.55, zc - 1.32), Mats.flat(Color(0.5, 0.5, 0.55)), false)
			_b(Vector3(0.035, 0.2, 0.06), Vector3(5.59, 1.55, zc - 1.2), Mats.flat(Color(0.5, 0.5, 0.55)), false)
			_b(Vector3(0.035, 0.3, 0.08), Vector3(5.59, 1.6, zc - 1.05), Mats.flat(Color(0.05, 0.05, 0.05)), false)
			it = _clue(Vector3(5.0, 1.4, zc - 1.25), "E  -  look at the drawing",
				"A crayon drawing: two little figures inside a tall grey box. Outside it, a long black shape holding a torch.\nUnder it, in big careful letters: IKKE SKRU PÅ LYSET. Don't turn on the light.")


func _clue(local_pos: Vector3, prompt: String, text: String) -> Interactable:
	var it := add_interactable(sroot.to_global(local_pos), prompt, 1.4)
	it.interacted.connect(func(_s):
		if not it.enabled:
			return
		it.enabled = false
		clues += 1
		if step == Step.TO_SCHOOL:
			step = Step.SEARCH
		var tail := ""
		if clues == CLUES_NEEDED and step != Step.FOUND:
			tail = "\nThe crying is coming from the east end. The locker room."
		hint(text + tail, 8.0)
		_update_objective())
	return it


func _locker_room() -> void:
	var door_mat := Mats.flat(Color(0.24, 0.33, 0.4), 0.45, 0.55)
	var slot := Mats.flat(Color(0.05, 0.06, 0.07), 0.6)
	# Lockers along the east wall.
	_lockers(Vector3(1.7, 0, 12.45), Vector3(7.0, 1.9, 0.5), Vector3(1, 0, 0), -1.0, door_mat, slot)
	# A free-standing double row down the middle: the children are behind its far end.
	_lockers(Vector3(1.8, 0, 9.65), Vector3(4.0, 1.9, 0.9), Vector3(1, 0, 0), 0.0, door_mat, slot)
	# Bench against the divider, a shelf of gym bags at the back.
	_b(Vector3(3.0, 0.42, 0.4), Vector3(0.0, 0.21, 6.95), wood)
	_b(Vector3(0.4, 1.6, 1.6), Vector3(5.45, 0.8, 7.9), wood)
	_b(Vector3(0.35, 0.3, 0.5), Vector3(5.42, 1.75, 7.6), Mats.flat(Color(0.2, 0.3, 0.55), 0.9), false)
	_b(Vector3(0.35, 0.25, 0.45), Vector3(5.42, 1.72, 8.25), Mats.flat(Color(0.55, 0.2, 0.15), 0.9), false)
	# One locker hangs open, empty. Two small coats folded on the floor by the
	# children; a star-shaped night-light, its battery nearly gone.
	var open_door := _b(Vector3(0.6, 1.7, 0.03), Vector3(-1.2, 0.95, 12.05), door_mat, false)
	open_door.rotation.y = 0.9
	_b(Vector3(0.4, 0.08, 0.3), Vector3(5.25, 0.06, 9.7), Mats.flat(Color(0.55, 0.12, 0.2), 0.95), false)
	_b(Vector3(0.35, 0.08, 0.3), Vector3(5.3, 0.1, 9.75), Mats.flat(Color(0.7, 0.55, 0.12), 0.95), false)
	var star := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.05
	sm.height = 0.1
	star.mesh = sm
	star.material_override = Mats.glow(Color(1.0, 0.85, 0.4), 1.2)
	star.position = Vector3(5.45, 0.2, 9.65)
	sroot.add_child(star)
	_local_light(Vector3(5.35, 0.4, 9.65), Color(1.0, 0.8, 0.4), 0.35, 2.8, true)


## A block of lockers centred at c (floor level) with the given size, door
## lines on the faces (face = -1: only the -z face; 0: both z faces).
func _lockers(c: Vector3, size: Vector3, _along: Vector3, face: float, door_mat: Material, slot: Material) -> void:
	_b(size, c + Vector3(0, size.y / 2.0, 0), metal)
	var n := int(size.x / 0.5)
	var faces: Array = [-1.0] if face < 0.0 else [-1.0, 1.0]
	for f in faces:
		var fz := c.z + float(f) * (size.z / 2.0 + 0.01)
		for i in n:
			var x := c.x - size.x / 2.0 + 0.25 + i * 0.5
			_b(Vector3(0.44, size.y - 0.1, 0.02), Vector3(x, size.y / 2.0, fz), door_mat, false)
			for v in 3:
				_b(Vector3(0.22, 0.025, 0.025), Vector3(x, size.y - 0.25 - v * 0.05, fz + float(f) * 0.01), slot, false)
