extends Node3D
## Day 1 prototype ("Last Light").
## Builds the town in code, bakes a navmesh, spawns the player, three vampires
## and the objective: find 3 fuses, restart the power station.
## Houses stand on pilings (permafrost), so you can crawl under them to hide.

const LAYER_WORLD := 1
const FUSES_NEEDED := 3
const FLOOR_Y := 1.2          # crawlspace height under every house

const HOUSE_COLORS := [
	Color(0.36, 0.2, 0.14),   # barn red
	Color(0.2, 0.25, 0.3),    # faded blue
	Color(0.32, 0.3, 0.24),   # khaki
	Color(0.18, 0.24, 0.2),   # dull green
	Color(0.4, 0.38, 0.34),   # weathered white
	Color(0.3, 0.22, 0.12),   # brown
]
const STORE_NAMES := ["DINER", "GENERAL STORE", "HARDWARE", "POST OFFICE", "HOTEL", "BAR", "PHARMACY", "LAUNDROMAT"]

const BRIEFING := """An hour after sunset the whole town went dark. The phones are dead, the radio is static, and somebody pulled the main fuses out of the breaker box at the power station.

Old Henley swears he saw a stranger dumping something in the alleys off Front Street. I've circled the spots on the map.

YOUR TASK
•  Find the 3 fuses in the alleys (red circles).
•  Fit them into the breaker box at the POWER STATION, north end of town.

Keep your torch low and your steps quiet. If something sees you, get under a house or a truck, crouch, and stay down.

WASD move  ·  Shift sprint  ·  Ctrl/C crouch  ·  F torch  ·  E use  ·  M map"""

var rng := RandomNumberGenerator.new()
var nav_region: NavigationRegion3D
var player: Player
var hud: GameHud
var ambience: Ambience
var alleys: Array[Vector3] = []
var map_features: Array = []
var map_marks: Array = []
var fuses_found := 0
var day_over := false
var _store_names: Array = []
var _shown_hide_hint := false
var _blood_tex: Array[ImageTexture] = []


func _ready() -> void:
	rng.seed = 30
	_setup_input()
	_build_environment()

	nav_region = NavigationRegion3D.new()
	add_child(nav_region)
	_build_town(nav_region)
	_build_station(nav_region)
	_build_bounds(nav_region)
	_bake_navmesh()
	_scatter_blood()

	_spawn_player()
	hud = GameHud.new()
	add_child(hud)
	ambience = Ambience.new()
	ambience.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(ambience)

	_spawn_fuses()
	_spawn_goal()
	hud.set_title("DAY 1  -  LAST LIGHT")
	_update_objective()

	# Briefing first; the world waits behind it.
	get_tree().paused = true
	hud.briefing_closed.connect(_on_briefing_closed)
	hud.show_briefing("DAY 1  -  LAST LIGHT", "The sun set at 2:14 this afternoon. It won't rise again for thirty days.", BRIEFING, map_features, map_marks, player)

	# The map reports an empty result until the baked region is synced.
	var map := get_world_3d().navigation_map
	for i in 120:
		await get_tree().physics_frame
		if NavigationServer3D.map_get_iteration_id(map) > 0 \
				and NavigationServer3D.map_get_closest_point(map, Vector3(30, 0, 30)).length() > 1.0:
			break
	_spawn_vampires()


func _on_briefing_closed() -> void:
	get_tree().paused = false
	hud.show_hint("M opens the map.  Crouch under houses or trucks to hide.", 6.0)


func _process(_delta: float) -> void:
	if player == null or hud == null:
		return
	var aw := 0.0
	for v in get_tree().get_nodes_in_group("vampires"):
		aw = maxf(aw, (v as Vampire).awareness)
	if player.dead or day_over:
		aw = 0.0
	hud.update_status(player.health, player.stamina, player.battery, player.flashlight_on, aw, player.is_hidden())
	ambience.danger = aw

	var prompt := ""
	if not player.dead and not day_over:
		for it in get_tree().get_nodes_in_group("interactables"):
			var i := it as Interactable
			if i.player_inside:
				prompt = i.prompt_text
	hud.set_prompt(prompt)

	if not _shown_hide_hint and player.hide_zones > 0:
		_shown_hide_hint = true
		hud.show_hint("Crouch (Ctrl/C) to stay hidden under here.", 4.0)

	if (player.dead or day_over) and Input.is_action_just_pressed("restart"):
		get_tree().reload_current_scene()


# ---------------------------------------------------------------- input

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
	}
	for action in map:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for key in map[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)


# ---------------------------------------------------------- environment

func _build_environment() -> void:
	var env := Environment.new()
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


# ---------------------------------------------------------------- town

func _build_town(parent: Node) -> void:
	# Ground and the ploughed main street with tyre ruts.
	_box_m(parent, Vector3(200, 1, 200), Vector3(0, -0.5, 0), Mats.snow(), true)
	_box_m(parent, Vector3(12, 0.02, 160), Vector3(0, 0.01, 0), Mats.snow(true, Color(0.55, 0.57, 0.62)), false)
	map_features.append({"rect": Rect2(-6, -80, 12, 160), "kind": "street", "label": ""})

	_store_names = STORE_NAMES.duplicate()
	for side in [-1.0, 1.0]:
		var z := 58.0
		while z > -58.0:
			var w := rng.randf_range(8.0, 13.0)
			var d := rng.randf_range(8.0, 11.0)
			var h := rng.randf_range(3.2, 5.8)
			var cx: float = side * (8.5 + d / 2.0)
			var store := ""
			if not _store_names.is_empty() and rng.randf() < 0.45:
				store = _store_names.pop_at(rng.randi() % _store_names.size())
			_house(parent, d, h, w, cx, z - w / 2.0, HOUSE_COLORS[rng.randi() % HOUSE_COLORS.size()], side, store)
			z -= w
			var gap := rng.randf_range(3.2, 5.0)
			var ax: float = side * (8.5 + d * 0.5)
			alleys.append(Vector3(ax, 0.6, z - gap / 2.0))
			if rng.randf() < 0.4:
				_dumpster(parent, Vector3(side * (8.5 + d - 1.5), 0, z - gap / 2.0))
			z -= gap

	# Street lamps, all dead except one that flickers near the start.
	for i in 8:
		var lz := 52.0 - i * 15.0
		var lx := 6.8 if i % 2 == 0 else -6.8
		var metal := Mats.flat(Color(0.1, 0.1, 0.11), 0.6, 0.4)
		_box_m(parent, Vector3(0.16, 5.5, 0.16), Vector3(lx, 2.75, lz), metal, true)
		_box_m(parent, Vector3(1.2, 0.12, 0.25), Vector3(lx - signf(lx) * 0.5, 5.5, lz), metal, false)
		_box_m(parent, Vector3(0.5, 0.15, 0.35), Vector3(lx - signf(lx) * 1.0, 5.4, lz), metal, false)
		if i == 1:
			var lamp := FlickerLight.new()
			lamp.light_color = Color(1.0, 0.6, 0.25)
			lamp.omni_range = 13.0
			lamp.base_energy = 1.6
			lamp.light_volumetric_fog_energy = 2.0
			lamp.position = Vector3(lx - signf(lx) * 1.0, 5.2, lz)
			add_child(lamp)
			_box_m(parent, Vector3(0.4, 0.06, 0.25), Vector3(lx - signf(lx) * 1.0, 5.31, lz), Mats.glow(Color(1.0, 0.6, 0.25), 2.0), false)

	_build_power_lines(parent)

	# Parked trucks you can crouch under.
	for t in [Vector3(4.3, 0, 34), Vector3(-4.3, 0, 8), Vector3(4.3, 0, -18), Vector3(-4.3, 0, -40)]:
		_truck(parent, t, HOUSE_COLORS[rng.randi() % HOUSE_COLORS.size()])

	# Sheds behind the main rows for cover.
	for i in 16:
		var sx := (1.0 if rng.randf() < 0.5 else -1.0) * rng.randf_range(27.0, 42.0)
		var sz := rng.randf_range(-58.0, 55.0)
		_shed(parent, Vector3(sx, 0, sz), Vector3(rng.randf_range(3.0, 5.0), rng.randf_range(2.2, 3.0), rng.randf_range(3.0, 5.0)), HOUSE_COLORS[rng.randi() % HOUSE_COLORS.size()])

	# Snow drifts along the street edges (visual only).
	for i in 30:
		var dx := (1.0 if rng.randf() < 0.5 else -1.0) * rng.randf_range(6.5, 8.2)
		var dz := rng.randf_range(-62.0, 60.0)
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 2.0
		mi.mesh = sm
		mi.material_override = Mats.snow()
		mi.scale = Vector3(rng.randf_range(1.0, 2.0), rng.randf_range(0.25, 0.45), rng.randf_range(1.5, 3.5))
		mi.position = Vector3(dx, 0.0, dz)
		parent.add_child(mi)


## A house or storefront raised on pilings, facing the street.
func _house(parent: Node, d: float, h: float, w: float, cx: float, cz: float, color: Color, side: float, store: String) -> void:
	var fy := FLOOR_Y
	var siding := Mats.siding(color)
	var trim := Mats.flat(color.lightened(0.45).lerp(Color(0.6, 0.6, 0.58), 0.5), 0.8)
	var wood := Mats.flat(Color(0.13, 0.1, 0.08), 0.95)
	var face_x := cx - side * (d / 2.0)
	var out := -side   # direction from the facade towards the street

	# Pilings, rim joist, body and corner boards.
	var nx := maxi(2, int(d / 2.6) + 1)
	var nz := maxi(2, int(w / 2.6) + 1)
	for i in nx:
		for j in nz:
			var px := cx - d / 2.0 + 0.3 + (d - 0.6) * i / float(nx - 1)
			var pz := cz - w / 2.0 + 0.3 + (w - 0.6) * j / float(nz - 1)
			_box_m(parent, Vector3(0.22, fy, 0.22), Vector3(px, fy / 2.0, pz), wood, true)
	_box_m(parent, Vector3(d + 0.06, 0.3, w + 0.06), Vector3(cx, fy + 0.15, cz), wood, false)
	_box_m(parent, Vector3(d, h, w), Vector3(cx, fy + h / 2.0, cz), siding, true)
	for c in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]:
		_box_m(parent, Vector3(0.14, h, 0.14), Vector3(cx + c.x * d / 2.0, fy + h / 2.0, cz + c.y * w / 2.0), trim, false)

	# Hide zone in the crawlspace.
	var zone := HideZone.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(d - 0.3, 1.1, w - 0.3)
	cs.shape = bs
	zone.add_child(cs)
	zone.position = Vector3(cx, 0.55, cz)
	add_child(zone)

	if store != "":
		# False-front storefront: tall flat facade with a painted sign.
		var fh := h + 1.6
		_box_m(parent, Vector3(0.25, fh, w), Vector3(face_x + out * 0.12, fy + fh / 2.0, cz), siding, true)
		_box_m(parent, Vector3(0.35, 0.18, w + 0.2), Vector3(face_x + out * 0.12, fy + fh + 0.09, cz), trim, false)
		_box_m(parent, Vector3(d, 0.25, w), Vector3(cx, fy + h + 0.12, cz), wood, false)
		_box_m(parent, Vector3(d - 0.3, 0.2, w - 0.3), Vector3(cx, fy + h + 0.33, cz), Mats.snow(), false)
		var board_y := fy + h + 0.65
		_box_m(parent, Vector3(0.08, 0.95, w * 0.8), Vector3(face_x + out * 0.28, board_y, cz), Mats.flat(Color(0.14, 0.12, 0.1)), false)
		var sign := Label3D.new()
		sign.text = store
		sign.font_size = 56
		sign.outline_size = 0
		sign.modulate = Color(0.78, 0.72, 0.6)
		sign.position = Vector3(face_x + out * 0.33, board_y, cz)
		sign.rotation_degrees.y = -90.0 * side
		add_child(sign)
		map_features.append({"rect": Rect2(cx - d / 2.0, cz - w / 2.0, d, w), "kind": "store", "label": store})
	else:
		# Gable roof under snow, with a chimney on some houses.
		var roof_h := rng.randf_range(1.6, 2.4)
		var roof := MeshInstance3D.new()
		var pr := PrismMesh.new()
		pr.size = Vector3(d + 0.8, roof_h, w + 0.6)
		roof.mesh = pr
		roof.material_override = Mats.flat(Color(0.12, 0.11, 0.11), 0.9)
		roof.position = Vector3(cx, fy + h + roof_h / 2.0, cz)
		parent.add_child(roof)
		var cap := MeshInstance3D.new()
		var pc := PrismMesh.new()
		pc.size = Vector3(d + 0.95, roof_h + 0.05, w + 0.45)
		cap.mesh = pc
		cap.material_override = Mats.snow()
		cap.position = Vector3(cx, fy + h + roof_h / 2.0 + 0.09, cz)
		parent.add_child(cap)
		if rng.randf() < 0.55:
			var chx := cx - out * d * 0.18
			var chz := cz + rng.randf_range(-w * 0.3, w * 0.3)
			_box_m(parent, Vector3(0.6, roof_h + 0.9, 0.6), Vector3(chx, fy + h + (roof_h + 0.9) / 2.0, chz), Mats.flat(Color(0.2, 0.1, 0.08)), false)
			_box_m(parent, Vector3(0.66, 0.12, 0.66), Vector3(chx, fy + h + roof_h + 0.95, chz), Mats.snow(), false)
		map_features.append({"rect": Rect2(cx - d / 2.0, cz - w / 2.0, d, w), "kind": "house", "label": ""})

	# Door, porch landing, steps and porch roof.
	var dz := cz + rng.randf_range(-w * 0.25, w * 0.25)
	var fx := face_x + out * (0.25 if store != "" else 0.0)
	_box_m(parent, Vector3(0.1, 2.25, 1.15), Vector3(fx + out * 0.03, fy + 1.12, dz), trim, false)
	_box_m(parent, Vector3(0.1, 2.05, 0.95), Vector3(fx + out * 0.06, fy + 1.03, dz), wood, false)
	_box_m(parent, Vector3(0.06, 0.06, 0.06), Vector3(fx + out * 0.12, fy + 1.0, dz + 0.35), Mats.flat(Color(0.5, 0.45, 0.3), 0.3, 0.8), false)
	_box_m(parent, Vector3(1.2, 0.15, 1.8), Vector3(fx + out * 0.6, fy - 0.075, dz), wood, true)
	_box_m(parent, Vector3(0.4, 0.8, 1.4), Vector3(fx + out * 1.4, 0.4, dz), wood, true)
	_box_m(parent, Vector3(0.4, 0.4, 1.4), Vector3(fx + out * 1.8, 0.2, dz), wood, true)
	_box_m(parent, Vector3(1.5, 0.08, 2.1), Vector3(fx + out * 0.7, fy + 2.5, dz), wood, false)
	_box_m(parent, Vector3(1.4, 0.06, 2.0), Vector3(fx + out * 0.7, fy + 2.57, dz), Mats.snow(), false)
	for pzo in [-0.95, 0.95]:
		_box_m(parent, Vector3(0.1, 2.5, 0.1), Vector3(fx + out * 1.35, fy + 1.25, dz + pzo), trim, false)

	# Windows: framed, some shuttered, a few lit by candles or generators.
	var rows := [fy + 1.45]
	if h > 4.6:
		rows.append(fy + 3.6)
	var count := maxi(1, int(w / 2.8))
	for y in rows:
		for i in count:
			var wz := cz - w / 2.0 + (i + 0.5) * w / count
			if y < fy + 2.0 and absf(wz - dz) < 1.3:
				continue
			var ww := 2.0 if (store != "" and y < fy + 2.0) else 0.9
			var lit := rng.randf() < 0.07
			_box_m(parent, Vector3(0.1, 1.3, ww + 0.25), Vector3(fx + out * 0.04, y, wz), trim, false)
			var glass: Material = Mats.glow(Color(1.0, 0.62, 0.28), 1.6) if lit else Mats.flat(Color(0.02, 0.025, 0.035), 0.08, 0.3)
			_box_m(parent, Vector3(0.12, 1.08, ww), Vector3(fx + out * 0.05, y, wz), glass, false)
			_box_m(parent, Vector3(0.14, 0.04, ww), Vector3(fx + out * 0.06, y, wz), trim, false)
			_box_m(parent, Vector3(0.2, 0.08, ww + 0.35), Vector3(fx + out * 0.1, y - 0.7, wz), trim, false)
			if lit and rng.randf() < 0.6:
				var glowlight := OmniLight3D.new()
				glowlight.light_color = Color(1.0, 0.6, 0.3)
				glowlight.light_energy = 0.8
				glowlight.omni_range = 6.0
				glowlight.position = Vector3(fx + out * 0.8, y, wz)
				add_child(glowlight)
			elif ww < 1.0 and rng.randf() < 0.4:
				for so in [-1.0, 1.0]:
					_box_m(parent, Vector3(0.08, 1.3, 0.4), Vector3(fx + out * 0.06, y, wz + so * (ww / 2.0 + 0.35)), Mats.flat(color.darkened(0.45)), false)


func _shed(parent: Node, pos: Vector3, size: Vector3, color: Color) -> void:
	_box_m(parent, size, pos + Vector3(0, size.y / 2.0, 0), Mats.siding(color), true)
	var roof := MeshInstance3D.new()
	var pr := PrismMesh.new()
	pr.size = Vector3(size.x + 0.5, 1.0, size.z + 0.4)
	roof.mesh = pr
	roof.material_override = Mats.snow()
	roof.position = pos + Vector3(0, size.y + 0.5, 0)
	parent.add_child(roof)
	_box_m(parent, Vector3(0.08, 1.9, 1.0), pos + Vector3(size.x / 2.0 + 0.03, 0.95, 0), Mats.flat(Color(0.1, 0.08, 0.06)), false)
	map_features.append({"rect": Rect2(pos.x - size.x / 2.0, pos.z - size.z / 2.0, size.x, size.z), "kind": "shed", "label": ""})


func _dumpster(parent: Node, pos: Vector3) -> void:
	_box_m(parent, Vector3(1.4, 1.2, 1.0), pos + Vector3(0, 0.6, 0), Mats.flat(Color(0.1, 0.18, 0.12), 0.7, 0.3), true)
	_box_m(parent, Vector3(1.5, 0.1, 1.1), pos + Vector3(0, 1.25, 0), Mats.flat(Color(0.06, 0.1, 0.07), 0.7, 0.3), false)
	_box_m(parent, Vector3(1.4, 0.1, 0.9), pos + Vector3(0, 1.32, 0), Mats.snow(), false)


func _truck(parent: Node, pos: Vector3, color: Color) -> void:
	# Body sits on four wheels, leaving ~1.15 m underneath to crawl into.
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
			wheel.position = pos + Vector3(wx, 0.5, wz)
			wheel.rotation_degrees.z = 90.0
			parent.add_child(wheel)
	_box_m(parent, Vector3(2.2, 0.9, 5.0), pos + Vector3(0, 1.6, 0), paint, true)
	_box_m(parent, Vector3(2.1, 1.0, 1.9), pos + Vector3(0, 2.55, -1.35), paint, true)
	_box_m(parent, Vector3(2.12, 0.55, 1.5), pos + Vector3(0, 2.7, -1.35), Mats.flat(Color(0.02, 0.025, 0.035), 0.08, 0.3), false)
	_box_m(parent, Vector3(2.0, 0.12, 2.8), pos + Vector3(0, 2.11, 1.0), Mats.snow(), false)
	_box_m(parent, Vector3(1.95, 0.1, 1.8), pos + Vector3(0, 3.1, -1.35), Mats.snow(), false)
	_box_m(parent, Vector3(2.3, 0.2, 0.2), pos + Vector3(0, 1.3, -2.55), Mats.flat(Color(0.3, 0.3, 0.3), 0.3, 0.8), false)
	for hx in [-0.75, 0.75]:
		_box_m(parent, Vector3(0.3, 0.2, 0.05), pos + Vector3(hx, 1.75, -2.52), Mats.flat(Color(0.5, 0.5, 0.45), 0.1, 0.5), false)

	var zone := HideZone.new()
	var zs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.4, 1.1, 3.0)
	zs.shape = bs
	zone.add_child(zs)
	zone.position = pos + Vector3(0, 0.55, 0)
	add_child(zone)
	map_features.append({"rect": Rect2(pos.x - 1.1, pos.z - 2.5, 2.2, 5.0), "kind": "truck", "label": ""})


func _build_power_lines(parent: Node) -> void:
	var wood := Mats.flat(Color(0.16, 0.12, 0.09), 0.95)
	var tops: Array[Vector3] = []
	var z := 62.0
	while z > -60.0:
		var base := Vector3(-7.8, 0, z)
		_box_m(parent, Vector3(0.28, 8.5, 0.28), base + Vector3(0, 4.25, 0), wood, true)
		_box_m(parent, Vector3(0.14, 0.14, 2.4), base + Vector3(0, 8.0, 0), wood, false)
		tops.append(base + Vector3(0, 8.05, 0))
		z -= 20.0 + rng.randf_range(-2.0, 2.0)
	tops.append(Vector3(-6.0, 7.5, -65.0))   # into the station
	var wire_mat := Mats.flat(Color(0.03, 0.03, 0.03))
	for i in tops.size() - 1:
		for off in [-1.0, 0.0, 1.0]:
			var a := tops[i] + Vector3(0, 0.08, off)
			var b := tops[i + 1] + Vector3(0, 0.08, off)
			var mid := (a + b) / 2.0 + Vector3(0, -0.7, 0)
			_wire(parent, a, mid, wire_mat)
			_wire(parent, mid, b, wire_mat)


func _wire(parent: Node, a: Vector3, b: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.025, 0.025, a.distance_to(b))
	mi.mesh = bm
	mi.material_override = mat
	mi.transform = Transform3D(Basis.looking_at(b - a, Vector3.UP), (a + b) * 0.5)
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
	map_features.append({"rect": Rect2(-13, -79, 26, 14), "kind": "station", "label": "POWER STATION"})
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
		[Vector3(1, 10, 200), Vector3(48, 5, 0)],
		[Vector3(1, 10, 200), Vector3(-48, 5, 0)],
		[Vector3(100, 10, 1), Vector3(0, 5, 85)],
		[Vector3(100, 10, 1), Vector3(0, 5, -90)],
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


# ---------------------------------------------------------------- blood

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
	_blood_tex = [_make_blood_texture(1, false), _make_blood_texture(2, false), _make_blood_texture(3, true)]
	var spots := [
		[Vector3(1.5, 0, 44), 3.0, 0], [Vector3(2.5, 0, 40), 6.0, 2], [Vector3(-4.0, 0, 12), 2.5, 1],
		[Vector3(5.0, 0, -6), 3.5, 0], [Vector3(-2.0, 0, -28), 7.0, 2], [Vector3(3.0, 0, -50), 3.0, 1],
		[Vector3(-12.0, 0, 30), 2.5, 1], [Vector3(14.0, 0, -36), 3.0, 0],
	]
	for s in spots:
		var dc := Decal.new()
		var idx: int = s[2]
		dc.texture_albedo = _blood_tex[idx]
		var sz: float = s[1]
		dc.size = Vector3(sz, 2.0, sz * (0.45 if idx == 2 else 1.0))
		var pos: Vector3 = s[0]
		dc.position = pos + Vector3(0, 0.5, 0)
		dc.rotation.y = rng.randf() * TAU
		dc.albedo_mix = 0.95
		add_child(dc)


# --------------------------------------------------------------- actors

func _spawn_player() -> void:
	player = Player.new()
	player.position = Vector3(0, 0.1, 62)
	add_child(player)
	player.died.connect(_on_player_died)
	player.damaged.connect(_on_player_damaged)
	player.add_child(_make_snow())


func _spawn_vampires() -> void:
	var map := get_world_3d().navigation_map
	for s in [Vector3(18, 0, 12), Vector3(-20, 0, -22), Vector3(4, 0, -48)]:
		var v := Vampire.new()
		var p := NavigationServer3D.map_get_closest_point(map, s)
		v.position = p + Vector3.UP * 0.1
		v.home = p
		add_child(v)
		v.started_hunt.connect(_on_vampire_hunt)


func _spawn_fuses() -> void:
	var picks: Array[Vector3] = alleys.duplicate()
	for i in range(picks.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := picks[i]
		picks[i] = picks[j]
		picks[j] = tmp
	var chosen: Array[Vector3] = []
	for p in picks:
		var ok := p.z < 50.0
		for c in chosen:
			if c.distance_to(p) < 25.0:
				ok = false
		if ok:
			chosen.append(p)
		if chosen.size() >= FUSES_NEEDED:
			break

	for p in chosen:
		var f := Interactable.new()
		f.prompt_text = "E  -  take the fuse"
		f.position = p
		_add_sphere_shape(f, 1.6)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.28, 0.14, 0.14)
		mi.mesh = bm
		mi.material_override = Mats.glow(Color(0.95, 0.75, 0.2), 1.2)
		f.add_child(mi)
		f.spin_node = mi
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.75, 0.3)
		l.light_energy = 0.5
		l.omni_range = 3.0
		f.add_child(l)
		add_child(f)
		f.interacted.connect(_on_fuse_taken)
		# The map shows a rough circle, not the exact spot.
		var off := Vector2(rng.randf_range(-4, 4), rng.randf_range(-4, 4))
		map_marks.append({"pos": Vector2(p.x, p.z) + off, "radius": 8.0, "label": "?"})


func _spawn_goal() -> void:
	var g := Interactable.new()
	g.prompt_text = "E  -  fit the fuses into the breaker box"
	g.position = Vector3(3, 1.0, -63.6)
	_add_sphere_shape(g, 1.8)
	add_child(g)
	g.interacted.connect(_on_goal_used)


# --------------------------------------------------------------- events

func _update_objective() -> void:
	if fuses_found < FUSES_NEEDED:
		hud.set_objective("Find the fuses dumped in the alleys (%d/%d)   [M] map" % [fuses_found, FUSES_NEEDED])
	else:
		hud.set_objective("Get to the power station at the north end of town   [M] map")


func _on_fuse_taken(source: Interactable) -> void:
	fuses_found += 1
	source.queue_free()
	hud.show_hint("Fuse %d of %d" % [fuses_found, FUSES_NEEDED], 2.5)
	_update_objective()


func _on_goal_used(_source: Interactable) -> void:
	if day_over or player.dead:
		return
	if fuses_found < FUSES_NEEDED:
		hud.show_hint("The breaker box needs %d fuses. You have %d." % [FUSES_NEEDED, fuses_found], 3.0)
		return
	day_over = true
	player.frozen = true
	var flood := OmniLight3D.new()
	flood.light_color = Color(1.0, 0.85, 0.6)
	flood.light_energy = 3.0
	flood.omni_range = 30.0
	flood.position = Vector3(0, 8, -60)
	add_child(flood)
	hud.show_message("DAY 1 SURVIVED", "The generator coughs to life. 29 days until sunrise.\nPress R to play again")


func _on_player_died() -> void:
	hud.show_message("YOU DIDN'T MAKE IT", "Press R to try Day 1 again")


func _on_player_damaged() -> void:
	hud.damage_flash()


func _on_vampire_hunt() -> void:
	hud.on_spotted()


# -------------------------------------------------------------- helpers

func _box_m(parent: Node, size: Vector3, pos: Vector3, mat: Material, collide: bool) -> Node3D:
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


func _add_sphere_shape(area: Area3D, radius: float) -> void:
	var cs := CollisionShape3D.new()
	var s := SphereShape3D.new()
	s.radius = radius
	cs.shape = s
	area.add_child(cs)
