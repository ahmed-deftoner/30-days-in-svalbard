extends DayBase
## Day 11 - The Last Dog: for two nights something has been crying under the wind.
## Follow the whimpering to the CHURCH, crawl in through a gap in its foundation,
## coax out the last of Henrik's sled dogs (hold E, costs 1 food; if the stores are
## empty there are fish scraps on a rack nearby) and bring her home to the ATTIC HOUSE.
## New: the Dog companion (scripts/dog.gd): follows you, growls when a vampire is
## close but out of your sight (that growl is a small noise), Q stay/heel, hold E hush.
##
## Flags on success: has_dog = true, dog_name = GameState.DOG_NAME. If she dies the
## day fails (Dog sets dog_dead; a retry restores the snapshot). Food -1 if coaxed
## with food.
##
## The church is solid in town.gd; this day rebuilds its base in the day file: the
## nave now stands on a stone skirt 1.2 m high with a crawlspace (a HideZone) and a
## broken vent on one side.

const COAX_TIME := 3.5
const HOME_RADIUS := 7.0
const CRAWL_H := 1.2
const SKIRT := 0.3
const VENT_HALF := 0.8
const NEST_X := 5.9               # church-local, the back corner away from the vent
const NEST_Z := 3.1

enum Step { FIND, CHURCH, UNDER, HOME, DONE }

var step := Step.FIND
var dog: Dog
var church: Dictionary
var croot: Node3D
var cd := 15.0
var cw := 9.0
var vent_x := 2.6
var vent_side := 1.0              # church-local z sign of the wall with the gap
var attic: Dictionary
var coax_it: Interactable
var scraps_it: Interactable
var home_it: Interactable
var has_scraps := false
var _scraps_pos := Vector3.INF
var _scraps_mark := {}
var _seen_dog := false
var _growl_taught := false
var _henrik := false


func _init() -> void:
	day_number = 11
	day_title = "THE LAST DOG"
	subtitle = "16 February. Something under the church is crying."
	map_legend = "where the crying seems to come from"
	dressing_corpses = Vector2i(1, 4)


# ------------------------------------------------------------------ setup

func setup_day() -> void:
	GameState.ensure_defaults(day_number)
	_henrik = GameState.survivors.has("Henrik")
	church = town.landmarks["CHURCH"]
	attic = town.landmarks["ATTIC HOUSE"]
	croot = _find_church_root()
	if croot == null:
		push_warning("Day 11: church root not found")
		croot = Node3D.new()
		croot.position = church["pos"]
		croot.rotation.y = church["yaw"]
		town.nav_region.add_child(croot)
	_choose_vent()
	_build_crawlspace()

	# Start on the attic house's front step, facing the church.
	var door: Vector3 = attic["door"]
	var cp: Vector3 = church["pos"]
	player_start = door + Vector3(0, 0.1, 0)
	var to := cp - door
	player_yaw = atan2(-to.x, -to.z)

	var nest := _c(NEST_X, 0.0, -vent_side * NEST_Z)
	coax_it = add_interactable(nest + Vector3.UP * 0.4, "E (hold)  -  coax her out with food", 1.4, COAX_TIME)
	coax_it.interacted.connect(_on_coax)
	home_it = add_interactable(door + Vector3.UP * 0.9, "E  -  take her inside, up to the attic", 2.0)
	home_it.enabled = false
	home_it.interacted.connect(_on_home)

	if GameState.food <= 0:
		_place_scraps()

	# A fuzzy circle: the sound is somewhere round here.
	var r := RandomNumberGenerator.new()
	r.randomize()
	var off := Vector2(r.randf_range(-6, 6), r.randf_range(-6, 6))
	map_marks.append({"pos": Vector2(cp.x, cp.z) + off, "radius": 17.0, "label": "?"})
	if not _scraps_mark.is_empty():
		map_marks.append(_scraps_mark)
	briefing = _make_briefing()


func _make_briefing() -> String:
	var who := "Henrik doesn't say anything. He sits by the hatch with his coat on, listening." if _henrik \
		else "Henrik would have known what it was. Henrik isn't here to tell us."
	var food_line := "Hold E to coax her out with food (1 from the stores, %d left)." % GameState.food
	if GameState.food <= 0:
		food_line = "The stores are empty. There were fish drying on a rack near the church (marked); scraps might do."
	return """For two nights there's been a sound under the wind. Thin and high, coming and going. Ruiz says it's the power lines. %s

It's a dog. When we counted the dead in the kennel yard by the station, one collar was empty.

YOUR TASK
•  Follow the crying. It's south of here, past Elm Street, somewhere in the circle on the map.
•  Find where she's hiding and get close. She's starving and half wild with fear. %s
•  Bring her home to the ATTIC HOUSE on Second Street.

A dog hears and smells them long before you see them. That can save you. Her growl can also give you both away.

WASD move  ·  Shift sprint  ·  Ctrl/C crouch  ·  F torch  ·  E use (hold to coax / hush)  ·  Q dog stay / heel  ·  X spray  ·  M map""" % [who, food_line]


func after_setup() -> void:
	dog = Dog.new()
	dog.dog_name = GameState.DOG_NAME
	var nest := _c(NEST_X, 0.05, -vent_side * NEST_Z)
	dog.position = nest
	var to_vent := _c(vent_x, 0.0, vent_side * cw / 2.0) - nest
	dog.rotation.y = atan2(-to_vent.x, -to_vent.z)
	add_child(dog)
	dog.set_mode(Dog.Mode.HIDING)
	dog.set_huntable(false)            # nothing reaches her under there until you bring her out
	dog.set_whimpering(true)
	dog.died.connect(_on_dog_died)
	dog.growl_started.connect(_on_growl)
	objective("Follow the crying. Somewhere south, past Elm Street")


func on_day_started() -> void:
	hint("Listen. Under the wind, south of here: a thin, high whine.", 6.0)


# -------------------------------------------------------- the church base

func _c(x: float, y: float, z: float) -> Vector3:
	return croot.to_global(Vector3(x, y, z))


func _find_church_root() -> Node3D:
	var pos: Vector3 = church["pos"]
	for c in town.nav_region.get_children():
		if c.get_class() == "Node3D" and (c as Node3D).position.distance_to(pos) < 0.01:
			return c as Node3D
	return null


## The gap goes in whichever long wall has open ground in front of it.
func _choose_vent() -> void:
	var pos: Vector3 = church["pos"]
	var yaw: float = church["yaw"]
	for side in [1.0, -1.0]:
		for vx in [2.6, 0.2, 4.6, -1.8]:
			var c := pos + Vector3(vx, 0.0, side * (cw / 2.0 + 1.3)).rotated(Vector3.UP, yaw)
			var fp := Rect2(c.x - 1.0, c.z - 1.0, 2.0, 2.0)
			if town.fits(fp, 0.0):
				vent_side = side
				vent_x = vx
				return


func _build_crawlspace() -> void:
	# Take out the solid plinth and nave; keep the steeple, roof, windows and door.
	var white: Material = Mats.siding(Color(0.42, 0.42, 0.4))
	var doomed: Array[Node] = []
	for c in croot.get_children():
		if c is StaticBody3D:
			var p := (c as Node3D).position
			if p.distance_to(Vector3(0, 0.4, 0)) < 0.01:
				doomed.append(c)
			elif p.distance_to(Vector3(0, 3.8, 0)) < 0.01:
				for m in c.get_children():
					if m is MeshInstance3D and (m as MeshInstance3D).material_override:
						white = (m as MeshInstance3D).material_override
				doomed.append(c)
	for n in doomed:
		croot.remove_child(n)
		n.queue_free()

	var stone := Mats.flat(Color(0.2, 0.2, 0.21), 0.95)
	var dirt := Mats.flat(Color(0.07, 0.055, 0.045), 1.0)
	var rotten := Mats.flat(Color(0.13, 0.1, 0.075), 0.95)
	var top := 6.8
	# The nave, now sitting on the skirt with a crawlspace under it.
	town._box_m(croot, Vector3(cd, top - CRAWL_H, cw), Vector3(0, (top + CRAWL_H) / 2.0, 0), white, true)
	town._box_m(croot, Vector3(cd + 0.12, 0.22, cw + 0.12), Vector3(0, CRAWL_H + 0.06, 0), stone, false, 70.0)
	# Stone skirt all round, with the gap on the vent side.
	var h := CRAWL_H
	town._box_m(croot, Vector3(SKIRT, h, cw), Vector3(cd / 2.0 - SKIRT / 2.0, h / 2.0, 0), stone, true)
	town._box_m(croot, Vector3(SKIRT, h, cw), Vector3(-cd / 2.0 + SKIRT / 2.0, h / 2.0, 0), stone, true)
	town._box_m(croot, Vector3(cd, h, SKIRT), Vector3(0, h / 2.0, -vent_side * (cw / 2.0 - SKIRT / 2.0)), stone, true)
	var zv := vent_side * (cw / 2.0 - SKIRT / 2.0)
	var a0 := -cd / 2.0
	var a1 := vent_x - VENT_HALF
	var b0 := vent_x + VENT_HALF
	var b1 := cd / 2.0
	town._box_m(croot, Vector3(a1 - a0, h, SKIRT), Vector3((a0 + a1) / 2.0, h / 2.0, zv), stone, true)
	town._box_m(croot, Vector3(b1 - b0, h, SKIRT), Vector3((b0 + b1) / 2.0, h / 2.0, zv), stone, true)
	# Broken vent lattice: slats hanging off the sill, some kicked into the snow.
	var rng := RandomNumberGenerator.new()
	rng.seed = 1101
	for i in 4:
		var sx := vent_x - VENT_HALF + 0.2 + i * 0.4
		var slat := town._box_m(croot, Vector3(0.05, rng.randf_range(0.25, 0.5), 0.03), Vector3(sx, h - 0.2, zv + vent_side * 0.12), rotten, false, 40.0)
		slat.rotation.z = rng.randf_range(-0.6, 0.6)
	for i in 3:
		var slat := town._box_m(croot, Vector3(0.05, 0.03, rng.randf_range(0.5, 0.9)), Vector3(vent_x + rng.randf_range(-1.0, 1.0), 0.03, zv + vent_side * rng.randf_range(0.6, 1.6)), rotten, false, 40.0)
		slat.rotation.y = rng.randf_range(-1.2, 1.2)
	# Claw marks round the gap: something else has tried to get in.
	for i in 3:
		town._box_m(croot, Vector3(0.02, 0.35, 0.012), Vector3(b0 + 0.12 + i * 0.05, 0.6, zv + vent_side * (SKIRT / 2.0 + 0.008)), Mats.flat(Color(0.05, 0.05, 0.05)), false, 25.0).rotation.z = 0.25

	# Inside: frozen dirt, stone piers, junk, her nest in the far corner.
	town._box_m(croot, Vector3(cd - 0.7, 0.02, cw - 0.7), Vector3(0, 0.012, 0), dirt, false, 40.0)
	for px in [-2.0, 1.2, 4.4]:
		for pz in [-1.8, 1.8]:
			town._box_m(croot, Vector3(0.45, h, 0.45), Vector3(px, h / 2.0, pz), stone, true)
	var nz := -vent_side * NEST_Z
	town._box_m(croot, Vector3(1.0, 0.04, 0.7), Vector3(NEST_X, 0.03, nz), Mats.flat(Color(0.25, 0.2, 0.16), 1.0), false, 30.0)
	town._box_m(croot, Vector3(0.5, 0.03, 0.4), Vector3(NEST_X - 0.5, 0.05, nz + 0.2), Mats.flat(Color(0.3, 0.1, 0.08), 1.0), false, 30.0)
	var bone := Mats.flat(Color(0.7, 0.66, 0.58), 0.6)
	for i in 4:
		var b := MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = 0.02
		cm.height = rng.randf_range(0.14, 0.24)
		b.mesh = cm
		b.material_override = bone
		b.position = Vector3(NEST_X - 0.9 + rng.randf_range(-0.3, 0.3), 0.03, nz + rng.randf_range(-0.5, 0.5))
		b.rotation = Vector3(PI / 2.0, rng.randf() * TAU, 0)
		b.visibility_range_end = 25.0
		croot.add_child(b)
	town._box_m(croot, Vector3(1.6, 0.06, 0.25), Vector3(-0.6, 0.05, 0.6), rotten, false, 30.0).rotation.y = 0.4
	town._box_m(croot, Vector3(0.5, 0.4, 0.4), Vector3(-3.2, 0.2, -vent_side * 3.4), rotten, true, 30.0)
	town._box_m(croot, Vector3(0.4, 0.3, 0.35), Vector3(-2.7, 0.15, -vent_side * 3.7), rotten, false, 30.0)
	# Pale light leaking through the gap.
	var leak := OmniLight3D.new()
	leak.light_color = Color(0.45, 0.55, 0.8)
	leak.light_energy = 0.25
	leak.omni_range = 3.0
	leak.position = Vector3(vent_x, 0.6, zv - vent_side * 0.6)
	croot.add_child(leak)

	# The whole crawlspace hides you, like the houses' do.
	var zone := HideZone.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(cd - 2.0 * SKIRT, 1.1, cw - 2.0 * SKIRT)
	cs.shape = bs
	zone.add_child(cs)
	zone.position = Vector3(0, 0.55, 0)
	croot.add_child(zone)


func _in_crawl(p: Vector3) -> bool:
	var l := croot.to_local(p)
	return l.y < CRAWL_H and absf(l.x) < cd / 2.0 - SKIRT and absf(l.z) < cw / 2.0 - SKIRT


# ------------------------------------------------------------- the scraps

## Only when the stores are empty: a fish-drying rack with a few scraps left.
func _place_scraps() -> void:
	var cp: Vector3 = church["pos"]
	var vent := _c(vent_x, 0.0, vent_side * (cw / 2.0 + 1.0))
	var best := Vector3.INF
	var best_d := INF
	for ring in range(9, 26, 2):
		for k in 24:
			var a := k * TAU / 24.0
			var p := cp + Vector3(cos(a), 0.0, sin(a)) * float(ring)
			if town.fits(Rect2(p.x - 1.4, p.z - 0.8, 2.8, 1.6), 0.5):
				var dd := p.distance_to(vent)
				if dd < best_d:
					best_d = dd
					best = p
	if best == Vector3.INF:
		best = vent + (vent - cp).normalized() * 3.0
	best.y = 0.0
	_scraps_pos = best
	town.reserve(Rect2(best.x - 1.4, best.z - 0.8, 2.8, 1.6))
	var wood := Mats.flat(Color(0.17, 0.13, 0.1), 0.95)
	var fish := Mats.flat(Color(0.42, 0.36, 0.28), 0.7)
	for s in [-1.0, 1.0]:
		add_box(Vector3(0.12, 1.9, 0.12), best + Vector3(s * 1.1, 0.95, 0), wood, true)
	add_box(Vector3(2.4, 0.1, 0.1), best + Vector3(0, 1.85, 0), wood, false)
	for i in 3:
		var f := add_box(Vector3(0.12, 0.5, 0.03), best + Vector3(-0.6 + i * 0.55, 1.55, 0), fish, false)
		f.rotation.z = randf_range(-0.15, 0.15)
	scraps_it = add_glow_pickup(best + Vector3(0, 0.5, 0.5), "E  -  take the fish scraps", Color(0.75, 0.6, 0.35))
	scraps_it.interacted.connect(_on_scraps)
	_scraps_mark = {"pos": Vector2(best.x, best.z), "radius": 3.0, "label": "SCRAPS"}


func _on_scraps(_src: Interactable) -> void:
	has_scraps = true
	scraps_it.queue_free()
	scraps_it = null
	map_marks.erase(_scraps_mark)
	hint("Dried cod, mostly skin and bone. She won't care.", 3.0)


# -------------------------------------------------------------- the steps

func day_process(_delta: float) -> void:
	var p := player.global_position
	match step:
		Step.FIND:
			var cp: Vector3 = church["pos"]
			if Vector2(p.x - cp.x, p.z - cp.z).length() < 22.0 or _in_crawl(p):
				step = Step.CHURCH
				var side := "north" if _c(0, 0, vent_side).z < croot.global_position.z else "south"
				objective("It's under the CHURCH. Find a way in (the %s side)" % side)
				hint("It's coming from under the church. The stone skirt is broken somewhere along the %s side." % side, 5.0)
		Step.CHURCH:
			if _in_crawl(p):
				step = Step.UNDER
				objective("Crawl to her and coax her out (hold E)")
				hint("Stay low. Dirt, frost and the smell of something that's been here for days.", 4.0)
		Step.UNDER:
			if not _seen_dog and dog.global_position.distance_to(p) < 3.5:
				_seen_dog = true
				hint("A sled dog, flat on her belly, a red harness still on. She shows you her teeth, then the whites of her eyes.", 6.0)
			_update_coax_prompt()
		Step.HOME:
			if dog and not dog.dead:
				var far := dog.global_position.distance_to(p) > HOME_RADIUS
				home_it.prompt_text = "E  -  take %s inside, up to the attic" % dog.dog_name if not far else "E  -  go inside (%s isn't with you)" % dog.dog_name


func _update_coax_prompt() -> void:
	if coax_it == null:
		return
	if has_scraps:
		coax_it.prompt_text = "E (hold)  -  hold out the fish scraps"
		coax_it.hold_time = COAX_TIME
	elif GameState.food > 0:
		coax_it.prompt_text = "E (hold)  -  coax her out with food  (food %d)" % GameState.food
		coax_it.hold_time = COAX_TIME
	else:
		coax_it.prompt_text = "E  -  you have nothing to give her"
		coax_it.hold_time = 0.0


func _on_coax(_src: Interactable) -> void:
	if step != Step.UNDER and step != Step.CHURCH:
		return
	if not has_scraps and GameState.food <= 0:
		if scraps_it == null and _scraps_pos == Vector3.INF:
			_place_scraps()
		if not map_marks.has(_scraps_mark) and scraps_it != null:
			map_marks.append(_scraps_mark)
		hint("Nothing to give her. There was a fish rack near the church; scraps might do (M).", 5.0)
		return
	var fed := ""
	if has_scraps:
		has_scraps = false
		fed = "the scraps"
	else:
		GameState.food -= 1
		fed = "a strip of dried meat from the stores"
	coax_it.enabled = false
	coax_it.queue_free()
	coax_it = null
	step = Step.HOME
	dog.set_whimpering(false)
	dog.set_mode(Dog.Mode.FOLLOW)
	dog.set_huntable(true)
	var name_line := "Henrik's dog. The tag on the harness says %s." % dog.dog_name if not _henrik \
		else "%s. Henrik used to say she was the only one with any sense." % dog.dog_name
	hint("You hold out %s and wait. A long time. Then she creeps out on her belly and takes it from your glove.\n%s" % [fed, name_line], 7.0)
	objective("Bring %s home to the ATTIC HOUSE on Second Street" % dog.dog_name)
	var ap: Vector3 = attic["pos"]
	map_marks.clear()
	map_marks.append({"pos": Vector2(ap.x, ap.z), "radius": 6.0, "label": "HOME"})
	map_legend = "home"
	home_it.enabled = true
	get_tree().create_timer(8.0, false).timeout.connect(func():
		if not day_over and dog and not dog.dead:
			hint("She'll keep close. Q tells her to stay or come. If she growls, something is near that you haven't seen.", 7.0))


func _on_growl() -> void:
	if _growl_taught or step != Step.HOME:
		return
	_growl_taught = true
	hint("Her hackles go up. Something's close and you can't see it.\nHold E beside her to cover her muzzle, or her growl will bring it to you.", 7.0)


func _on_home(_src: Interactable) -> void:
	if step != Step.HOME or dog == null or dog.dead:
		return
	if dog.global_position.distance_to(player.global_position) > HOME_RADIUS:
		hint("Not without %s. (If you told her to stay, go back for her: Q calls her.)" % dog.dog_name, 4.0)
		return
	_finish()


func _finish() -> void:
	step = Step.DONE
	dog.active = false
	GameState.flags["has_dog"] = true
	GameState.flags["dog_name"] = dog.dog_name
	GameState.flags.erase("dog_dead")
	var lines: Array[String] = []
	if _henrik:
		lines.append("Henrik gets down on his knees on the attic boards and she walks straight into him. Nobody says anything for a while.")
	else:
		lines.append("The others make room for her by the stove. She lies down with her back to the wall, facing the hatch.")
	lines.append("%s is with you now. One more mouth to feed." % dog.dog_name)
	lines.append("19 days until the sun returns.")
	complete_day("\n".join(lines))


func _on_dog_died(_d: Dog) -> void:
	if step == Step.DONE or day_over:
		return
	get_tree().create_timer(1.8, false).timeout.connect(func():
		fail_day("%s is dead. You couldn't keep her alive across one street." % dog.dog_name))
