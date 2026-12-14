extends DayBase
## Day 9 - Bait: the pack has tied Ada to a post in the town square and left her
## screaming. The scream carries across town and pulls them in like a bell.
## Main: get past the square to the SCHOOL and search its boiler room.
## Optional (high risk): cut Ada loose. Two of them are lying among the frozen
## bodies in the square, waiting for exactly that.

const SCREAM_RADIUS := 32.0
const SCREAM_GAP := Vector2(15.0, 22.0)     # seconds between screams
const LINGER_RADIUS := 9.0
const LINGER_TWITCH := 6.0                  # a "body" moves
const LINGER_SPRING := 13.0                 # they stop pretending
const TOUCH_RADIUS := 2.2
const CUT_TIME := 5.0
const ADA_NEAR := 20.0                      # Ada counts as with you within this

## Where the two ambushers lie, relative to the square's centre.
const LURK_OFFSETS := [Vector3(-8.0, 0, 7.5), Vector3(9.0, 0, 1.0)]

var square_c := Vector3.ZERO
var post_pos := Vector3.ZERO
var boiler_pos := Vector3.ZERO

var ada: Survivor
var ada_tied := true
var ada_dead := false
var cut_it: Interactable
var boiler_it: Interactable
var _ropes: Array[Node3D] = []
var _scream: AudioStreamPlayer3D
var _scream_t := 3.0
var _seen_call_cd := 0.0
var _first_scream := true

var _lurkers: Array[Dictionary] = []        # {pos, yaw, figure}
var sprung := false
var _linger := 0.0
var _twitched := false
var _clicks: AudioStreamPlayer3D

var _confirm_leave := false
var _near_square_hint := false


func _init() -> void:
	day_number = 9
	day_title = "BAIT"
	subtitle = "14 February. Someone is screaming in the square."


# ---------------------------------------------------------------- setup

func setup_day() -> void:
	GameState.ensure_defaults(day_number)
	# A replay starts from before Ada was found.
	if GameState.survivors.has("Ada"):
		GameState.survivors.erase("Ada")
	GameState.flags.erase("ada_rescued")

	var sq: Dictionary = town.landmarks["TOWN SQUARE"]
	square_c = sq["pos"]
	post_pos = square_c + Vector3(0, 0, 4.8)

	var attic: Dictionary = town.landmarks["ATTIC HOUSE"]
	player_start = (attic["door"] as Vector3) + Vector3(0, 0.1, 0)
	player_yaw = 0.0          # north, up Second Street

	_build_post()
	_build_lurkers()
	_build_boiler_door()

	var sc: Dictionary = town.landmarks["SCHOOL"]
	var sp: Vector3 = sc["pos"]
	map_marks.append({"pos": Vector2(post_pos.x, post_pos.z), "radius": 5.0, "label": "ADA"})
	map_marks.append({"pos": Vector2(sp.x, sp.z), "radius": 10.0, "label": "SCHOOL"})
	map_marks.append({"pos": Vector2(boiler_pos.x, boiler_pos.z), "radius": 2.5, "label": "BOILER"})
	map_legend = "the square, the school"
	briefing = _make_briefing()


func _make_briefing() -> String:
	var source := "Henrik heard it on the radio last night, an old voice from the mine office repeating it until the battery died"
	if not GameState.survivors.has("Henrik"):
		source = "A voice on the radio last night kept repeating it until the battery died"
	return """It started an hour ago and it hasn't stopped. A woman, screaming, somewhere around the town square. Every scream ends and then, a little later, starts again.

It's Ada from the post office. They've tied her to a post in the middle of the square and left her there, alive. They want her to scream, because every one of us who hears it wants to go to her.

%s: the SCHOOL boiler room is stocked. Coal, tins, lamp oil, enough for weeks.

YOUR TASK
•  Get past the TOWN SQUARE to the SCHOOL and search the boiler room (east end of the front wall).
•  Every scream pulls them into the square. Go around, or go between screams.
•  Optional: cut Ada loose (hold E). It's bait. Whatever tied her there is waiting for someone to try.

WASD move  ·  Shift sprint  ·  Ctrl/C crouch  ·  F torch  ·  E use  ·  Q group  ·  X spray  ·  M map""" % source


func after_setup() -> void:
	# Ada, tied to the post. She isn't prey while she's the bait: they want her alive.
	ada = spawn_survivor("Ada", post_pos + Vector3(0, 0.1, 0.42), 1)
	ada.set_order(Survivor.Order.HOLD)
	ada.hold_point = ada.position
	ada.rotation.y = PI
	ada.remove_from_group("prey")
	ada.panic_rate = 0.0
	ada.died_signal.connect(_on_ada_died)
	_build_ropes()

	_scream = AudioStreamPlayer3D.new()
	_scream.position = post_pos + Vector3(0, 1.6, 0.4)
	_scream.unit_size = 14.0
	_scream.max_distance = 170.0
	_scream.volume_db = 3.0
	add_child(_scream)
	_clicks = AudioStreamPlayer3D.new()
	_clicks.unit_size = 3.0
	_clicks.max_distance = 25.0
	add_child(_clicks)

	cut_it = add_interactable(post_pos + Vector3(0, 0.9, 0.9), "E (hold)  -  cut Ada loose", 1.6, CUT_TIME)
	cut_it.hold_noise = 4.0
	cut_it.interacted.connect(_on_cut)
	_update_objective()


func on_vampires_spawned() -> void:
	# One walks the Ice Road in front of the school.
	var v := spawn_vampire(Vector3(8.0, 0, -19.5), Vector3(20.0, 0, -19.5))
	var p := Day04Patrol.new()
	add_child(p)
	p.setup(v, [Vector3(8.0, 0, -19.5), Vector3(34.0, 0, -19.5)], [4.0, 3.0])


func on_day_started() -> void:
	_scream_t = 2.5


# ---------------------------------------------------------------- running

func day_process(delta: float) -> void:
	_update_scream(delta)
	_update_ambush(delta)
	if not _near_square_hint and player.global_position.distance_to(post_pos) < 16.0:
		_near_square_hint = true
		hint("The bodies in the square haven't been touched. Everything else in this town has.", 5.0)


func _update_scream(delta: float) -> void:
	if not ada_tied or ada_dead:
		return
	_seen_call_cd -= delta
	# She sees a torch coming and screams for it.
	if _seen_call_cd <= 0.0 and player.flashlight_on and player.global_position.distance_to(post_pos) < 24.0:
		_seen_call_cd = 12.0
		_scream_t = minf(_scream_t, 0.4)
	_scream_t -= delta
	if _scream_t > 0.0:
		return
	_scream_t = randf_range(SCREAM_GAP.x, SCREAM_GAP.y)
	_scream.stream = Sfx.pick(["day09_scream_1", "day09_scream_2", "day09_scream_3"])
	_scream.pitch_scale = randf_range(0.94, 1.06)
	_scream.play()
	get_tree().call_group("vampires", "hear_noise", post_pos, SCREAM_RADIUS)
	if _first_scream:
		_first_scream = false
		hint("The scream comes from the town square. Every one of them heard it too.", 5.0)


func _update_ambush(delta: float) -> void:
	if sprung:
		return
	var pp := player.global_position
	for l in _lurkers:
		var lp: Vector3 = l["pos"]
		if Vector2(pp.x - lp.x, pp.z - lp.z).length() < TOUCH_RADIUS:
			_spring("touched")
			return
	if pp.distance_to(post_pos) < LINGER_RADIUS and not player.is_hidden():
		_linger += delta
	else:
		_linger = maxf(0.0, _linger - delta * 0.5)
	if _linger >= LINGER_TWITCH and not _twitched:
		_twitched = true
		var l0: Dictionary = _lurkers[0]
		var fig: Node3D = l0["figure"]
		if is_instance_valid(fig):
			var t := create_tween()
			t.tween_property(fig, "rotation:z", 0.25, 0.15)
			t.tween_property(fig, "rotation:z", 0.0, 0.4)
		_clicks.position = (l0["pos"] as Vector3) + Vector3(0, 0.4, 0)
		_clicks.stream = Sfx.pick(["clicks_1", "clicks_2"])
		_clicks.play()
	if _linger >= LINGER_SPRING:
		_spring("linger")


func _spring(_why: String) -> void:
	if sprung:
		return
	sprung = true
	for l in _lurkers:
		var fig: Node3D = l["figure"]
		if is_instance_valid(fig):
			fig.queue_free()
		var v := spawn_vampire(l["pos"], l["pos"])
		# Up off the snow, then straight at whoever is nearest.
		var at := player.global_position
		v.hear_noise(at, v.global_position.distance_to(at) * 2.0 + 2.0)
		v.stun(1.1)
	cut_it.hold_noise = 0.0
	hint("The bodies in the snow are getting up.", 4.0)
	_update_objective()


# ---------------------------------------------------------------- Ada

func _on_cut(_src: Interactable) -> void:
	if not ada_tied or ada_dead:
		return
	ada_tied = false
	cut_it.enabled = false
	for r in _ropes:
		if is_instance_valid(r):
			r.queue_free()
	_ropes.clear()
	_scream.stop()
	ada.add_to_group("prey")
	ada.panic_rate = 0.25
	ada.panic = 0.5
	ada.set_order(Survivor.Order.FOLLOW)
	ada.hold_point = Vector3.INF
	var was_sprung := sprung
	_spring("cut")
	if was_sprung:
		hint("Ada is free. \"Go! GO!\"  Get her to the school.", 5.0)
	else:
		hint("The rope parts. Ada gasps \"They're not dead, the bodies, they're not...\"  RUN.", 6.0)
	_update_objective()


func _on_ada_died(_s: Survivor) -> void:
	ada_dead = true
	if cut_it and is_instance_valid(cut_it):
		cut_it.enabled = false
	_scream.stop()
	if not day_over:
		hint("Ada is gone.", 4.0)
		_update_objective()


func _update_objective() -> void:
	var text := "Get past the square to the SCHOOL boiler room"
	if ada_dead:
		pass
	elif ada_tied:
		text += "   ·   optional: cut Ada loose (a trap)"
	else:
		text += "   ·   bring Ada with you"
	objective(text)


# ---------------------------------------------------------------- the school

func _on_boiler(_src: Interactable) -> void:
	if day_over:
		return
	var ada_with := false
	if ada != null and not ada_tied and not ada_dead:
		var ap := ada.global_position
		ada_with = ap.distance_to(player.global_position) <= ADA_NEAR or ap.distance_to(boiler_pos) <= ADA_NEAR
		if not ada_with and not _confirm_leave:
			_confirm_leave = true
			hint("Ada isn't with you. Wait for her, or E again to go down without her.", 5.0)
			return
	_finish(ada_with)


func _finish(ada_with: bool) -> void:
	GameState.flags["school_reached"] = true
	GameState.food += 4
	GameState.fuel += 2
	var lines: Array[String] = ["The boiler room door gives. Coal, tinned fish, two cans of lamp oil, dry blankets."]
	if ada_with:
		if not GameState.survivors.has("Ada"):
			GameState.survivors.append("Ada")
		GameState.flags["ada_rescued"] = true
		lines.append("Ada sits against the warm boiler and doesn't let go of your sleeve for an hour.")
	else:
		GameState.flags["ada_rescued"] = false
		if ada_dead:
			lines.append("Nobody screams in the square any more.")
		elif ada_tied:
			lines.append("Behind you, across town, the screaming starts again.")
		else:
			lines.append("Ada never made it to the door.")
	lines.append("+4 food, +2 fuel.  21 days until the sun returns.")
	complete_day("\n".join(lines))


func on_player_died() -> void:
	pass


# ---------------------------------------------------------------- props

func _build_post() -> void:
	var wood := Mats.flat(Color(0.2, 0.15, 0.1), 0.9)
	add_box(Vector3(0.24, 2.7, 0.24), post_pos + Vector3(0, 1.35, 0), wood, true)
	add_box(Vector3(1.1, 0.12, 0.12), post_pos + Vector3(0, 2.3, 0), wood, false)
	# A road flare jammed in the snow so the whole town can see her.
	var flare := add_box(Vector3(0.05, 0.3, 0.05), post_pos + Vector3(0.6, 0.15, 0.8), Mats.glow(Color(1.0, 0.18, 0.08), 3.0), false)
	flare.rotation.z = 0.3
	var l := add_light(post_pos + Vector3(0.6, 0.5, 0.8), Color(1.0, 0.25, 0.12), 1.4, 9.0, true)
	l.shadow_enabled = true
	# Trampled, bloodied snow around her feet.
	var dc := Decal.new()
	dc.texture_albedo = town.make_blood_texture(909, false)
	dc.size = Vector3(3.0, 2.0, 3.0)
	dc.position = post_pos + Vector3(0, 0.5, 0.3)
	dc.albedo_mix = 0.9
	add_child(dc)


func _build_ropes() -> void:
	var rope := Mats.flat(Color(0.42, 0.34, 0.22), 0.95)
	for y in [0.35, 1.0, 1.32]:
		var mi := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.33
		tm.outer_radius = 0.37
		tm.rings = 16
		tm.ring_segments = 6
		mi.mesh = tm
		mi.material_override = rope
		mi.position = post_pos + Vector3(0, y, 0.22)
		mi.scale = Vector3(0.85, 1.0, 1.0)
		add_child(mi)
		_ropes.append(mi)


## Two of them lie face-down in the square among the frozen dead. Pale, black-haired:
## look closely and they're not townspeople.
func _build_lurkers() -> void:
	var yaws := [0.6, -2.2]
	for i in LURK_OFFSETS.size():
		var pos: Vector3 = square_c + (LURK_OFFSETS[i] as Vector3)
		var fig := _prone_figure(pos, yaws[i])
		_lurkers.append({"pos": pos, "yaw": yaws[i], "figure": fig})


func _prone_figure(pos: Vector3, yaw: float) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	add_child(root)
	var coat := Mats.flat(Color(0.05, 0.05, 0.06), 0.85)
	var skin := Mats.skin()
	var hair := Mats.flat(Color(0.012, 0.012, 0.016), 0.6)
	var parts := [
		[_capsule(0.2, 0.9), coat, Vector3(0, 0.18, 0), Vector3(90, 0, 0)],          # torso
		[_capsule(0.08, 0.85), Mats.flat(Color(0.07, 0.07, 0.08), 0.9), Vector3(-0.1, 0.1, 0.85), Vector3(90, 0, 4)],
		[_capsule(0.08, 0.85), Mats.flat(Color(0.07, 0.07, 0.08), 0.9), Vector3(0.12, 0.1, 0.82), Vector3(90, 0, -6)],
		[_capsule(0.055, 0.8), coat, Vector3(-0.32, 0.1, -0.55), Vector3(90, 0, 25)],   # arms reaching
		[_capsule(0.055, 0.8), coat, Vector3(0.3, 0.1, -0.5), Vector3(90, 0, -15)],
		[_sphere(0.11), skin, Vector3(0, 0.15, -0.62), Vector3.ZERO],                   # head
		[_sphere(0.115), hair, Vector3(0, 0.2, -0.6), Vector3.ZERO],
		[_sphere(0.03), skin, Vector3(-0.5, 0.06, -0.92), Vector3.ZERO],                # long pale hands
		[_sphere(0.03), skin, Vector3(0.42, 0.06, -0.88), Vector3.ZERO],
	]
	for p in parts:
		var mi := MeshInstance3D.new()
		mi.mesh = p[0]
		mi.material_override = p[1]
		mi.position = p[2]
		mi.rotation_degrees = p[3]
		mi.visibility_range_end = 45.0
		root.add_child(mi)
	# A dusting of snow over the back.
	var snow := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.36, 0.04, 0.7)
	snow.mesh = bm
	snow.material_override = Mats.snow()
	snow.position = Vector3(0, 0.38, 0.05)
	root.add_child(snow)
	return root


## Slanted cellar doors against the school's front wall, east end.
func _build_boiler_door() -> void:
	var sc: Dictionary = town.landmarks["SCHOOL"]
	var fp: Rect2 = sc["footprint"]
	# The front wall faces the Ice Road (south, +Z).
	boiler_pos = Vector3(fp.end.x - 4.5, 0, fp.end.y + 0.9)
	var pivot := Node3D.new()
	pivot.position = boiler_pos + Vector3(0, 0.45, 0)
	pivot.rotation.x = deg_to_rad(35.0)
	add_child(pivot)
	var steel := Mats.flat(Color(0.18, 0.2, 0.2), 0.5, 0.6)
	var frame := Mats.flat(Color(0.25, 0.22, 0.2), 0.9)
	town._box_m(pivot, Vector3(0.78, 0.06, 1.6), Vector3(-0.4, 0, 0), steel, false)
	town._box_m(pivot, Vector3(0.78, 0.06, 1.6), Vector3(0.4, 0, 0), steel, false)
	town._box_m(pivot, Vector3(1.8, 0.1, 0.1), Vector3(0, 0.04, -0.82), frame, false)
	add_box(Vector3(1.9, 0.2, 1.4), boiler_pos + Vector3(0, 0.1, -0.1), frame, true)
	# A caged bulb that still glows on the boiler's own circuit.
	var bulb := add_box(Vector3(0.14, 0.14, 0.14), boiler_pos + Vector3(0, 2.6, -0.75), Mats.glow(Color(1.0, 0.7, 0.4), 2.0), false)
	(bulb.get_child(0) as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_light(boiler_pos + Vector3(0, 2.4, -0.4), Color(1.0, 0.65, 0.35), 0.8, 6.0, true)
	boiler_it = add_interactable(boiler_pos + Vector3(0, 0.9, 1.0), "E (hold)  -  force the boiler room doors", 2.0, 3.0)
	boiler_it.hold_noise = 6.0
	boiler_it.interacted.connect(_on_boiler)


func _capsule(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = h
	m.radial_segments = 10
	m.rings = 3
	return m


func _sphere(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 12
	m.rings = 6
	return m
