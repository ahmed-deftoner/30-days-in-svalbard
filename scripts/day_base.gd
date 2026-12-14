extends Node3D
class_name DayBase
## Shared frame for every day. A day script extends this, sets the fields below
## in _init() (or at the top of setup_day()), and overrides the hooks.
##
## Order in _ready():
##   input, environment -> town.build() -> setup_day() -> town.bake_navmesh()
##   -> player, HUD, ambience -> after_setup() -> briefing (paused)
##   -> navmesh sync -> spawn vampires -> on_vampires_spawned()
## When the player closes the briefing: on_day_started().
##
## Ending a day: complete_day("one line"), or fail_day("reason").
## Player death fails the day automatically (on_player_died() hook first).

# --- Fields a day sets --------------------------------------------------------
var day_number := 1
var day_title := "UNTITLED"
var subtitle := ""
var briefing := ""                      # body text shown on the briefing screen
var player_start := Vector3(0, 0.1, 74)
var player_yaw := 0.0                   # radians; 0 = facing north (-Z)
var vampire_spawns: Array = Town.VAMPIRE_SPAWNS.duplicate()
var map_marks: Array = []               # [{pos: Vector2(x, z), radius, label}]
var map_legend := "places to go"        # what the red circles mean
var use_snow := true
## Random set dressing (min, max) per day: blood splatters, small fires, frozen bodies.
## Placement changes every time the day is played.
var dressing_blood := Vector2i(6, 14)
var dressing_fires := Vector2i(0, 4)
var dressing_corpses := Vector2i(0, 5)
## Grim dressing (Gore.scatter_grim): handprints, claw marks, smears, drag
## trails, dropped torches, lost belongings. (-1, -1) = grows with the day
## number, so the town looks worse as the month goes on. (0, 0) turns it off.
var dressing_grim := Vector2i(-1, -1)
## Distant screams and shrieks from elsewhere in town (atmosphere only).
var use_dread := true
var dread: Dread
## Chance of a clear night with northern lights.
var aurora_chance := 0.35
## Spare bear-spray cans left on random porches (min, max). 0 for indoor days.
var spray_refills := Vector2i(0, 2)

# --- Shared objects -----------------------------------------------------------
var town: Town
var player: Player
var hud: GameHud
var ambience: Ambience
var environment: Environment
var day_over := false
var _shown_hide_hint := false


# ------------------------------------------------------------------ hooks

## Build the day: change the town, add objectives, NPCs, props. Town exists,
## navmesh not baked yet, player not spawned yet.
func setup_day() -> void:
	pass

## Player, HUD and ambience exist; set the first objective here.
func after_setup() -> void:
	pass

## Vampires are in the world.
func on_vampires_spawned() -> void:
	pass

## The briefing was closed and the clock is running.
func on_day_started() -> void:
	pass

## Called every frame while the day is running (not after it ends).
func day_process(_delta: float) -> void:
	pass

func on_player_died() -> void:
	pass


# ---------------------------------------------------------------- helpers

func objective(text: String) -> void:
	hud.set_objective(text + "   [M] map")


func hint(text: String, seconds := 4.0) -> void:
	hud.show_hint(text, seconds)


func spawn_vampire(pos: Vector3, home := Vector3.INF) -> Vampire:
	var map := get_world_3d().navigation_map
	var p := NavigationServer3D.map_get_closest_point(map, pos)
	var v := Vampire.new()
	v.position = p + Vector3.UP * 0.1
	v.home = p if home == Vector3.INF else home
	add_child(v)
	v.started_hunt.connect(_on_vampire_hunt)
	return v


func vampires() -> Array:
	return get_tree().get_nodes_in_group("vampires")


func spawn_survivor(survivor_name: String, pos: Vector3, outfit := -1) -> Survivor:
	var s := Survivor.new()
	s.survivor_name = survivor_name
	s.outfit_index = outfit
	s.position = pos
	add_child(s)
	return s


func survivors() -> Array:
	return get_tree().get_nodes_in_group("survivors")


func alive_survivors() -> Array:
	return survivors().filter(func(s): return not s.dead)


## Something the player uses with E. hold_time > 0 means press-and-hold.
func add_interactable(pos: Vector3, prompt: String, radius := 1.6, hold_time := 0.0) -> Interactable:
	var it := Interactable.new()
	it.prompt_text = prompt
	it.hold_time = hold_time
	it.position = pos
	var cs := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = radius
	cs.shape = sph
	it.add_child(cs)
	add_child(it)
	return it


## A glowing pickup (like the Day 1 fuses).
func add_glow_pickup(pos: Vector3, prompt: String, color := Color(0.95, 0.75, 0.2)) -> Interactable:
	var it := add_interactable(pos, prompt)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.28, 0.14, 0.14)
	mi.mesh = bm
	mi.material_override = Mats.glow(color, 1.2)
	it.add_child(mi)
	it.spin_node = mi
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = 0.5
	l.omni_range = 3.0
	it.add_child(l)
	return it


func add_light(pos: Vector3, color := Color(1.0, 0.65, 0.35), energy := 1.0, light_range := 6.0, flicker := false) -> OmniLight3D:
	var l: OmniLight3D = FlickerLight.new() if flicker else OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = light_range
	l.position = pos
	if flicker:
		(l as FlickerLight).base_energy = energy
	add_child(l)
	return l


## Box prop with optional collision, in world space or under `parent`.
func add_box(size: Vector3, pos: Vector3, mat: Material, collide := true, parent: Node = null) -> Node3D:
	return town._box_m(parent if parent else self, size, pos, mat, collide)


func complete_day(summary: String) -> void:
	if day_over:
		return
	day_over = true
	if day_number >= 6:
		GameState.daily_upkeep()
		summary += "\nSupplies left: food %d  ·  fuel %d" % [GameState.food, GameState.fuel]
	if day_number + 1 <= GameState.LAST_DAY:
		GameState.save_progress(day_number + 1)
	player.frozen = true
	var next := day_number + 1
	var has_next := next <= GameState.LAST_DAY and ResourceLoader.exists(GameState.day_scene(next))
	var tail := "Press ENTER for Day %d   ·   R to replay   ·   Esc for the menu" % next if has_next else "That's all the days so far.   R to replay   ·   Esc for the menu"
	hud.show_message("DAY %d SURVIVED" % day_number, summary + "\n" + tail)


func fail_day(reason: String) -> void:
	if day_over:
		return
	day_over = true
	player.frozen = true
	hud.show_message("YOU DIDN'T MAKE IT", reason + "\nPress R to try Day %d again" % day_number)


# --------------------------------------------------------------- the frame

func _ready() -> void:
	GameState.begin_day(day_number)
	_setup_input()
	_build_environment()
	town = Town.new()
	add_child(town)
	town.build()
	if GameState.flags.get("east_lane_burned", false): Burned.apply(town)
	setup_day()
	_place_spray()
	_scatter_dressing()
	town.bake_navmesh()

	_spawn_player()
	hud = GameHud.new()
	add_child(hud)
	ambience = Ambience.new()
	ambience.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(ambience)
	hud.set_title("DAY %d  -  %s" % [day_number, day_title])
	if use_dread:
		dread = Dread.new()
		dread.player = player
		add_child(dread)
	after_setup()

	get_tree().paused = true
	hud.briefing_closed.connect(_on_briefing_closed)
	hud.show_briefing("DAY %d  -  %s" % [day_number, day_title], subtitle, briefing, town.map_features, map_marks, player, Town.WORLD, map_legend)

	# The navigation map answers with nothing until the baked region is synced.
	var map := get_world_3d().navigation_map
	for i in 180:
		await get_tree().physics_frame
		if NavigationServer3D.map_get_iteration_id(map) > 0 \
				and NavigationServer3D.map_get_closest_point(map, Vector3(30, 0, 30)).length() > 1.0:
			break
	for s in vampire_spawns:
		spawn_vampire(s)
	on_vampires_spawned()


func _scatter_dressing() -> void:
	var r := RandomNumberGenerator.new()
	r.randomize()
	var avoid: Array = [player_start]
	for it in get_tree().get_nodes_in_group("interactables"):
		avoid.append((it as Node3D).global_position if (it as Node3D).is_inside_tree() else (it as Node3D).position)
	for s in survivors():
		avoid.append((s as Node3D).position)
	for m in map_marks:
		var mp: Vector2 = m["pos"]
		avoid.append(Vector3(mp.x, 0, mp.y))
	town.scatter_dressing(r.randi(),
		r.randi_range(dressing_blood.x, dressing_blood.y),
		r.randi_range(dressing_fires.x, dressing_fires.y),
		r.randi_range(dressing_corpses.x, dressing_corpses.y),
		avoid)
	var grim := dressing_grim
	if grim == Vector2i(-1, -1):
		grim = Vector2i(8 + day_number, 12 + day_number * 2)
	if grim.y > 0:
		Gore.scatter_grim(town, self, r.randi(), r.randi_range(grim.x, grim.y), avoid)
	if r.randf() < aurora_chance:
		var a := Aurora.new()
		a.intensity = r.randf_range(0.25, 0.45)
		add_child(a)


## Day 1 hands you the first can; any day can leave spares on house porches.
func _place_spray() -> void:
	if day_number == 1:
		var fwd := Vector3(0, 0, -1).rotated(Vector3.UP, player_yaw)
		var side := Vector3(1, 0, 0).rotated(Vector3.UP, player_yaw)
		_add_spray_pickup(Vector3(player_start.x, 0.0, player_start.z) + fwd * 3.0 + side * 1.2, 2, true)
	var r := RandomNumberGenerator.new()
	r.randomize()
	var n := r.randi_range(spray_refills.x, spray_refills.y)
	var porches: Array = []
	for b in town.buildings:
		if b.get("store", "") == "" and b.has("porch"):
			porches.append(b["porch"])
	porches.shuffle()
	for i in mini(n, porches.size()):
		_add_spray_pickup(porches[i] + Vector3(0, 0.25, 0), 2, false)


func _add_spray_pickup(pos: Vector3, uses: int, first: bool) -> void:
	var it := add_interactable(pos + Vector3(0, 0.35, 0), "E  -  take bear spray", 1.5)
	var can := Node3D.new()
	it.add_child(can)
	var body := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.05
	cyl.bottom_radius = 0.05
	cyl.height = 0.24
	body.mesh = cyl
	body.material_override = Mats.glow(Color(0.85, 0.22, 0.08), 0.6)
	can.add_child(body)
	var cap := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.03
	cm.bottom_radius = 0.04
	cm.height = 0.06
	cap.mesh = cm
	cap.position.y = 0.15
	cap.material_override = Mats.flat(Color(0.1, 0.1, 0.1))
	can.add_child(cap)
	it.spin_node = can
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.45, 0.25)
	l.light_energy = 0.4
	l.omni_range = 2.5
	it.add_child(l)
	it.interacted.connect(func(_s):
		if GameState.spray >= GameState.SPRAY_MAX:
			hint("You can't carry any more spray.", 2.5)
			return
		GameState.spray = mini(GameState.SPRAY_MAX, GameState.spray + uses)
		GameState.flags["spray_found"] = true
		it.queue_free()
		if first:
			hint("Bear spray. Press X (or right mouse) to spray a cloud ahead of you.\nVampires caught in it choke and slow down for a few seconds.", 7.0)
		else:
			hint("Bear spray  +%d" % uses, 2.5))


func _on_briefing_closed() -> void:
	get_tree().paused = false
	hint("M opens the map.  Crouch under houses or trucks to hide.", 6.0)
	on_day_started()


func _process(delta: float) -> void:
	if player == null or hud == null:
		return
	var aw := 0.0
	for v in vampires():
		aw = maxf(aw, (v as Vampire).awareness)
	if player.dead or day_over:
		aw = 0.0
	hud.update_status(player.health, player.stamina, player.battery, player.flashlight_on, aw, player.is_hidden())
	ambience.danger = aw

	var prompt := ""
	var progress := -1.0
	if not player.dead and not day_over:
		for it in get_tree().get_nodes_in_group("interactables"):
			var i := it as Interactable
			if i.player_inside and i.enabled:
				prompt = i.prompt_text
				if i.hold_time > 0.0:
					progress = i.progress / i.hold_time
	hud.set_prompt(prompt, progress)

	if not _shown_hide_hint and player.hide_zones > 0:
		_shown_hide_hint = true
		hint("Crouch (Ctrl/C) to stay hidden under here.")

	if not day_over:
		day_process(delta)

	if day_over:
		if Input.is_action_just_pressed("restart"):
			GameState.retry_day()
		elif Input.is_action_just_pressed("pause"):
			GameState.goto_title()
		elif Input.is_action_just_pressed("begin") and not player.dead:
			GameState.goto_day(day_number + 1)


func _unhandled_input(event: InputEvent) -> void:
	# Debug (or "Unlock all days" in Settings): F1-F10 jump to days 1-10,
	# Shift+F1-F10 to days 11-20.
	var jumps := OS.is_debug_build() or bool(GameState.settings.get("unlock_all", false))
	if jumps and event is InputEventKey and event.pressed and not event.echo:
		var ke := event as InputEventKey
		var k := ke.keycode
		if k >= KEY_F1 and k <= KEY_F10:
			var n := k - KEY_F1 + 1 + (10 if ke.shift_pressed else 0)
			if n <= GameState.LAST_DAY:
				GameState.start_fresh(n)


func _setup_input() -> void:
	var map := {
		"move_forward": [KEY_W, KEY_UP],
		"move_back": [KEY_S, KEY_DOWN],
		"move_left": [KEY_A, KEY_LEFT],
		"move_right": [KEY_D, KEY_RIGHT],
		"sprint": [KEY_SHIFT],
		"crouch": [KEY_CTRL, KEY_C],
		"flashlight": [KEY_F],
		"interact": [KEY_E],
		"restart": [KEY_R],
		"pause": [KEY_ESCAPE],
		"map": [KEY_M, KEY_TAB],
		"begin": [KEY_SPACE, KEY_ENTER],
		"command": [KEY_Q],
		"breath": [KEY_V],
		"spray": [KEY_X],
	}
	for action in map:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for key in map[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)


func _build_environment() -> void:
	environment = Environment.new()
	var env := environment
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.008, 0.01, 0.018)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.3, 0.36, 0.5)
	env.ambient_light_energy = 0.07
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.04, 0.05, 0.08)
	env.fog_density = 0.03
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.025
	env.volumetric_fog_albedo = Color(0.8, 0.85, 0.95)
	env.volumetric_fog_length = 48.0
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.ssao_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var moon := DirectionalLight3D.new()
	moon.light_color = Color(0.55, 0.65, 0.9)
	moon.light_energy = 0.07
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 60.0
	moon.rotation_degrees = Vector3(-35.0, 30.0, 0.0)
	add_child(moon)


func _make_snow() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 3000
	p.lifetime = 7.0
	p.preprocess = 7.0
	p.visibility_aabb = AABB(Vector3(-25, -15, -25), Vector3(50, 30, 50))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(22.0, 1.0, 22.0)
	pm.direction = Vector3(0.3, -1.0, 0.1)
	pm.spread = 15.0
	pm.initial_velocity_min = 1.0
	pm.initial_velocity_max = 2.0
	pm.gravity = Vector3(0.5, -0.5, 0.0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.4
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.05, 0.05)
	var m := StandardMaterial3D.new()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.albedo_color = Color(0.85, 0.88, 0.95)
	q.material = m
	p.draw_pass_1 = q
	p.position = Vector3(0.0, 12.0, 0.0)
	return p


func _spawn_player() -> void:
	player = Player.new()
	player.position = player_start
	player.rotation.y = player_yaw
	add_child(player)
	player.died.connect(_on_player_died)
	player.damaged.connect(_on_player_damaged)
	if use_snow:
		player.add_child(_make_snow())
	# Carry-over effects from earlier days.
	if GameState.flags.get("hungry", false):
		player.health -= 15.0
	if GameState.flags.get("cold", false):
		player.health -= 15.0
	if day_number <= int(GameState.flags.get("painkillers_until", 0)):
		player.stamina_regen_mult = 1.6


func _on_player_died() -> void:
	var at := player.global_position
	Gore.burst(self, at + Vector3(0, 0.6, 0), Vector3.ZERO, 1.8)
	Gore.pool(self, at, 2.8, 8.0)
	hud.blood_splatter(6, 1.0)
	on_player_died()
	fail_day("They got you.")


func _on_player_damaged() -> void:
	hud.damage_flash()
	if player.dead:
		return
	# Thrown out of the side the hit came from: the nearest vampire, if any.
	var at := player.global_position
	var dir := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1))
	var best := 3.0
	for v in vampires():
		var d := (v as Node3D).global_position.distance_to(at)
		if d < best:
			best = d
			dir = at - (v as Node3D).global_position
	Gore.burst(self, at + Vector3(0, 1.2, 0), dir, 1.0)


var _shown_run_hint := false

func _on_vampire_hunt() -> void:
	hud.on_spotted()
	if not _shown_run_hint and not day_over and not player.is_hidden():
		_shown_run_hint = true
		var spray := "  or spray it (X)" if GameState.spray > 0 else ""
		hint("RUN. Shift to sprint for the nearest house and crouch under it%s." % spray, 5.0)
