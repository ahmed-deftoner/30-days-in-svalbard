extends DayBase
## Day 12 - The Long Night: the pack sweeps Second Street house by house. Hold the
## attic until they move on. A defence day where nobody fights.
##   - NOISE meter (HUD): moving, panicking survivors, screams, the dog's growl, the
##     stove's iron door. Everything counts for more the closer the pack is to the
##     house. Full = they find the attic (fail).
##   - COLD meter (panel, top right): the stove. Let it burn down to embers and the
##     cold climbs (full = fail). Build it up past LOW and thick smoke pours out of the
##     chimney: anything on the street comes to look, and smoke near them adds noise.
##     E at the wood box adds a log (limited: 6 + fuel, max 10), E at the stove shuts
##     the damper down.
##   - Calm survivors with E (the Day 5 pattern). Hush the dog: hold E by her (Dog API).
##   - No killing. Bear spray in a shut attic chokes everyone: huge noise, panic.
## Real-time length: NIGHT_LENGTH = 420 s (7 min), shown as a countdown. The design
## doc says a 10-minute sweep; 7 real minutes keeps it testable and the pacing tight.
## On success: flags["long_night_survived"] = true.
## The dog spawns (HOLD, lying by the stove) if flags.has_dog and not flags.dog_dead.

const NIGHT_LENGTH := 420.0
const LEAVE_TIME := 12.0
const KNEE := 0.9
const LOG_HEAT := 0.3
const BURN := 0.0045               # fire lost per second
const EMBERS := 0.15               # below: the cold climbs
const SMOKE_AT := 0.6              # above: thick smoke
const COLD_RISE := 0.0055
const COLD_FALL := 0.003
const WARN_AT := 0.7
# Noise (per second while moving / per event), scaled by how close the pack is.
const N_CROUCH := 0.015
const N_WALK := 0.06
const N_SPRINT := 0.16
const N_DECAY := 0.012
const N_SCREAM := 0.2
const N_GROWL := 0.06
const N_LOG := 0.02
const N_DAMPER := 0.03
const N_SPRAY := 0.35
const N_SMOKE := 0.02
const COMFORT_TIME := 30.0
const COMFORT_CALM := 0.1

enum Phase { NIGHT, LEAVING, CAUGHT, DONE }

const SURVIVOR_SPOTS := [
	Vector2(-2.6, 1.5), Vector2(-0.8, -1.6), Vector2(0.9, 1.6), Vector2(-2.9, -1.3),
	Vector2(1.2, -1.6), Vector2(-1.7, 0.3), Vector2(-0.4, 1.0), Vector2(-3.1, 0.2),
]
const DOG_SPOT := Vector2(0.4, -0.5)
const PLAYER_SPOT := Vector2(-0.6, -0.1)

const WHISPERS := [
	"You put your forehead against %s's. \"Slow. Breathe with me.\"",
	"%s is rocking. You hold them still until it passes.",
	"You whisper to %s: \"They do this every night. They always move on.\"",
	"%s's teeth are chattering. You pull the blanket tighter round them both.",
	"\"Count the nails in the rafters, %s. All of them.\" A small nod.",
]

var phase := Phase.NIGHT
var house: Dictionary
var root: Node3D
var d := 8.0
var w := 9.0
var h := 4.0
var af := 5.0
var wall_top := 5.9
var ridge := 7.8
var stove_l := Vector2.ZERO          # house-local x, z
var box_l := Vector2.ZERO

var night_t := 0.0
var leave_t := 0.0
var noise := 0.0
var cold := 0.25
var fire := 0.4
var logs := 6
var prox := 0.0
var dog: Dog
var door := Vector3.ZERO              # the attic house's front door (street)
var _warned := false
var _smoke_hint := false
var _ember_hint := false
var _comfort := {}
var _shake_hint := {}
var _fragile := {}
var _whisper_i := 0
var _last_spray := 0
var _draw_cd := 0.0
var _events := {}

var wood_it: Interactable
var damper_it: Interactable
var stove_glow: StandardMaterial3D
var stove_light: OmniLight3D
var crackle: AudioStreamPlayer3D
var stove_sfx: AudioStreamPlayer3D
var smoke: GPUParticles3D
var _panel: Label
var _sfx: AudioStreamPlayer


func _init() -> void:
	day_number = 12
	day_title = "THE LONG NIGHT"
	subtitle = "17 February. Nobody sleeps tonight."
	use_snow = false
	spray_refills = Vector2i(0, 0)
	vampire_spawns = []
	map_legend = "the attic; the street they're sweeping"


# ------------------------------------------------------------------ setup

func setup_day() -> void:
	GameState.ensure_defaults(day_number)
	house = town.landmarks["ATTIC HOUSE"]
	root = house["root"]
	d = house["d"]
	w = house["w"]
	h = house["h"]
	af = Town.FLOOR_Y + h
	wall_top = af + KNEE
	ridge = wall_top + 1.9
	stove_l = Vector2(d / 2.0 - 1.1, -1.3)
	box_l = Vector2(d / 2.0 - 1.1, 0.6)
	door = house["door"]
	logs = mini(10, 6 + GameState.fuel)
	_strip_town_roof()
	_build_attic()
	_build_stove()

	player_start = _g(PLAYER_SPOT.x, af + 0.05, PLAYER_SPOT.y)
	player_yaw = _yaw_facing(root.global_basis * Vector3(1, 0, 0))

	var hp: Vector3 = house["pos"]
	map_marks = [
		{"pos": Vector2(hp.x, hp.z), "radius": 6.0, "label": "ATTIC"},
		{"pos": Vector2(-41.5, -40.0), "radius": 7.0, "label": "THEY START HERE"},
	]
	briefing = _make_briefing()


func _make_briefing() -> String:
	var has_dog := _dog_alive_in_save()
	var dog_line := ""
	if has_dog:
		dog_line = "\n•  %s will hear them long before you do. When she growls, cover her muzzle (hold E beside her)." % _dog_name()
	return """Just after dark the first door went, up at the north end of Second Street. Then the next one. They aren't wandering tonight. They're going house to house, the whole street, and they're in no hurry.

There's nothing to do but sit it out up here. No fighting: nothing up here can hurt them, and one shot would bring every one of them. The bear spray stays in your pocket. In a shut attic it would choke us all.

YOUR TASK
•  Hold the attic until the sweep moves on (about seven minutes, the clock is top right).
•  Keep the stove LOW. Let it die and the cold gets into everyone. Build it up and smoke pours out of the chimney for anything in the street to see.
•  Keep the group quiet. When someone starts to shake, get to them (E).%s

The vent in the front gable looks down on the street.

WASD move  ·  Ctrl/C crouch  ·  E use / calm / hush  ·  F torch  ·  M map""" % dog_line


func _dog_alive_in_save() -> bool:
	return bool(GameState.flags.get("has_dog", false)) and not bool(GameState.flags.get("dog_dead", false))


func _dog_name() -> String:
	return str(GameState.flags.get("dog_name", GameState.DOG_NAME))


func after_setup() -> void:
	_sfx = AudioStreamPlayer.new()
	add_child(_sfx)
	_build_panel()
	var i := 0
	for n in GameState.survivors:
		var spot: Vector2 = SURVIVOR_SPOTS[i % SURVIVOR_SPOTS.size()]
		if i >= SURVIVOR_SPOTS.size():
			spot += Vector2(0.45, 0.0)
		var s := spawn_survivor(n, _g(spot.x, af + 0.05, spot.y))
		s.rotation.y = randf() * TAU
		s.set_order(Survivor.Order.HOLD)
		s.hold_point = s.position
		s.panic_rate = 0.0
		s.panic = randf_range(0.0, 0.2)
		s.screamed.connect(_on_scream)
		_fragile[s] = randf_range(0.8, 1.2)
		i += 1
	if _dog_alive_in_save():
		dog = Dog.new()
		dog.dog_name = _dog_name()
		dog.position = _g(DOG_SPOT.x, af + 0.05, DOG_SPOT.y)
		dog.rotation.y = _yaw_facing(root.global_basis * Vector3(-1, 0, 0))
		add_child(dog)
		dog.set_mode(Dog.Mode.HOLD)
		dog.commands_enabled = false
		dog.set_huntable(false)
		dog.growled.connect(_on_growl)
		dog.growl_started.connect(_on_growl_started)
	_last_spray = GameState.spray
	objective("Hold the attic until the sweep moves on")
	hud.set_meter("NOISE", 0.0)


func on_vampires_spawned() -> void:
	_plan_sweep()


func on_day_started() -> void:
	hint("Up the street, a door gives with a crack. Then, a while later, another.", 6.0)


# -------------------------------------------------------------- the attic

func _g(x: float, y: float, z: float) -> Vector3:
	return root.to_global(Vector3(x, y, z))


static func _yaw_facing(dir: Vector3) -> float:
	return atan2(-dir.x, -dir.z)


func _prop(size: Vector3, pos: Vector3, mat: Material, collide := true, fade := 30.0) -> Node3D:
	return town._box_m(root, size, pos, mat, collide, fade)


func _strip_town_roof() -> void:
	for c in root.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh is PrismMesh:
			c.queue_free()
		elif c is Node3D and not (c is StaticBody3D) and not (c is Area3D) and (c as Node3D).position.y > af + 0.2:
			c.queue_free()


func _roof_under(z: float) -> float:
	var rise := ridge - wall_top
	return ridge - absf(z) * rise / (w / 2.0)


func _build_attic() -> void:
	var siding: Material = house["siding"]
	var lining := Mats.flat(Color(0.24, 0.18, 0.12), 0.95)
	var boards := Mats.flat(Color(0.22, 0.17, 0.12), 0.9)
	var t := 0.15
	_prop(Vector3(d - 0.3, 0.02, w - 0.3), Vector3(0, af + 0.01, 0), boards, false)
	for s in [-1.0, 1.0]:
		town._box_m(root, Vector3(d, KNEE, t), Vector3(0, af + KNEE / 2.0, s * (w / 2.0 - t / 2.0)), siding, true)
		town._box_m(root, Vector3(t, KNEE, w), Vector3(s * (d / 2.0 - t / 2.0), af + KNEE / 2.0, 0), siding, true)
		_prop(Vector3(d - 2 * t, KNEE, 0.02), Vector3(0, af + KNEE / 2.0, s * (w / 2.0 - t - 0.01)), lining, false)
	# Roof slabs, snow caps and rafters.
	var rise := ridge - wall_top
	var a := atan(rise / (w / 2.0))
	var reach := w / 2.0 + 0.45
	var th := 0.14
	var len_s := reach / cos(a)
	var wood := Mats.flat(Color(0.13, 0.1, 0.08), 0.95)
	var under := Mats.flat(Color(0.24, 0.18, 0.12), 0.95)
	var snow := Mats.snow()
	for s in [-1.0, 1.0]:
		var c := Vector3(0, ridge - (reach / 2.0) * tan(a) + (th / 2.0) / cos(a), s * reach / 2.0)
		var nrm := Vector3(0, cos(a), s * sin(a))
		var slab := town._box_m(root, Vector3(d + 0.6, th, len_s), c, wood, true)
		slab.rotation.x = s * a
		var cap := town._box_m(root, Vector3(d + 0.5, 0.08, len_s), c + nrm * (th / 2.0 + 0.04), snow, false)
		cap.rotation.x = s * a
		var n := int(d / 0.9)
		for i in n:
			var x := -d / 2.0 + 0.4 + i * (d - 0.8) / float(n - 1)
			var r := town._box_m(root, Vector3(0.08, 0.12, len_s - 0.5), c - nrm * (th / 2.0 + 0.06) - Vector3(0, 0, s * 0.25) * cos(a), under, false, 30.0)
			r.position.x = x
			r.rotation.x = s * a
	town._box_m(root, Vector3(d + 0.6, 0.1, 0.36), Vector3(0, ridge + th + 0.02, 0), snow, false)
	# Gable ends (solid); the street one has a round vent you can look out of.
	var vent_y := wall_top + 0.5
	for gs in [-1.0, 1.0]:
		var comb := CSGCombiner3D.new()
		comb.use_collision = true
		comb.position = Vector3(gs * (d / 2.0 - t / 2.0), wall_top + rise / 2.0, 0)
		root.add_child(comb)
		var tri := CSGMesh3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(w, rise + 0.02, t)
		tri.mesh = pm
		tri.material = siding
		tri.rotation.y = PI / 2.0
		comb.add_child(tri)
		if gs < 0.0:
			var hole := CSGCylinder3D.new()
			hole.operation = CSGShape3D.OPERATION_SUBTRACTION
			hole.radius = 0.22
			hole.height = 0.6
			hole.sides = 20
			hole.rotation.z = PI / 2.0
			hole.position = Vector3(0, vent_y - (wall_top + rise / 2.0), 0)
			hole.material = Mats.flat(Color(0.18, 0.14, 0.1))
			comb.add_child(hole)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.25, 0.3, 0.38, 0.22)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.2
	_prop(Vector3(0.02, 0.42, 0.42), Vector3(-d / 2.0 + 0.075, vent_y, 0), glass, false)
	for side in [-1.0, 1.0]:
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.21
		tm.outer_radius = 0.28
		ring.mesh = tm
		ring.material_override = house["trim"]
		ring.rotation.z = PI / 2.0
		ring.position = Vector3(-d / 2.0 + 0.075 + side * 0.08, vent_y, 0)
		ring.visibility_range_end = 50.0
		root.add_child(ring)
	# A crate under the vent to kneel on.
	_prop(Vector3(0.5, 0.3, 0.6), Vector3(-d / 2.0 + 0.5, af + 0.15, 0.0), Mats.flat(Color(0.4, 0.3, 0.18), 0.95), false)

	# The camp: mattresses, blankets, boxes, a hatch nailed shut, a lantern turned right down.
	var mattress := Mats.flat(Color(0.5, 0.47, 0.4), 1.0)
	var blanket := Mats.flat(Color(0.3, 0.12, 0.1), 1.0)
	var blanket2 := Mats.flat(Color(0.16, 0.22, 0.3), 1.0)
	var card := Mats.flat(Color(0.4, 0.3, 0.18), 0.95)
	for sp in [Vector2(-2.0, 2.3), Vector2(0.3, 2.4), Vector2(-1.2, -2.4), Vector2(1.0, -2.4), Vector2(-3.0, -2.2)]:
		var spv: Vector2 = sp
		_prop(Vector3(1.8, 0.12, 0.8), Vector3(spv.x, af + 0.06, spv.y), mattress, false)
		_prop(Vector3(1.0, 0.05, 0.75), Vector3(spv.x + 0.3, af + 0.14, spv.y), blanket2 if spv.y < 0.0 else blanket, false)
	for b in [[Vector3(0.6, 0.45, 0.5), Vector2(-3.4, 2.5)], [Vector3(0.5, 0.35, 0.5), Vector2(2.0, 2.6)],
			[Vector3(0.45, 0.4, 0.45), Vector2(2.4, -2.6)]]:
		var sz: Vector3 = b[0]
		var p: Vector2 = b[1]
		_prop(sz, Vector3(p.x, af + sz.y / 2.0, p.y), card)
	var trim: Material = Mats.flat(Color(0.36, 0.3, 0.22), 0.8)
	_prop(Vector3(0.84, 0.03, 0.74), Vector3(-1.2, af + 0.025, -0.9), trim, false)
	_prop(Vector3(0.74, 0.035, 0.64), Vector3(-1.2, af + 0.03, -0.9), Mats.flat(Color(0.3, 0.22, 0.14), 0.85), false)
	for k in 2:
		_prop(Vector3(0.9, 0.04, 0.1), Vector3(-1.2, af + 0.06, -1.05 + k * 0.3), Mats.flat(Color(0.2, 0.15, 0.1), 0.9), false)
	var lpos := _g(-2.2, af + 0.5, 2.6)
	var glow := MeshInstance3D.new()
	var gm := SphereMesh.new()
	gm.radius = 0.04
	gm.height = 0.08
	glow.mesh = gm
	glow.material_override = Mats.glow(Color(1.0, 0.68, 0.32), 1.2)
	glow.position = Vector3(-2.2, af + 0.5, 2.6)
	root.add_child(glow)
	add_light(lpos + Vector3.UP * 0.3, Color(1.0, 0.62, 0.3), 0.35, 5.0, true)


func _build_stove() -> void:
	var iron := Mats.flat(Color(0.06, 0.06, 0.065), 0.55, 0.5)
	var brick := Mats.flat(Color(0.26, 0.12, 0.09), 0.95)
	var sx := stove_l.x
	var sz := stove_l.y
	_prop(Vector3(0.75, 0.04, 0.75), Vector3(sx, af + 0.02, sz), Mats.flat(Color(0.3, 0.3, 0.3), 0.9), false)   # hearth plate
	_prop(Vector3(0.55, 0.6, 0.5), Vector3(sx, af + 0.34, sz), iron)
	_prop(Vector3(0.6, 0.04, 0.55), Vector3(sx, af + 0.66, sz), iron, false)
	for lx in [-0.22, 0.22]:
		for lz in [-0.19, 0.19]:
			_prop(Vector3(0.05, 0.06, 0.05), Vector3(sx + lx, af + 0.04, sz + lz), iron, false)
	# The door glows with whatever's in there.
	stove_glow = Mats.glow(Color(1.0, 0.45, 0.15), 1.0)
	_prop(Vector3(0.02, 0.22, 0.3), Vector3(sx - 0.285, af + 0.32, sz), stove_glow, false)
	# Pipe up through the roof, a short brick stack outside.
	var roof_y := _roof_under(sz)
	var top := roof_y + 0.9
	_prop(Vector3(0.14, top - (af + 0.68), 0.14), Vector3(sx, (af + 0.68 + top) / 2.0, sz), iron, false)
	_prop(Vector3(0.45, 0.9, 0.45), Vector3(sx, roof_y + 0.45 + 0.15, sz), brick, false, 80.0)
	_prop(Vector3(0.5, 0.08, 0.5), Vector3(sx, roof_y + 1.06, sz), Mats.snow(), false, 80.0)
	stove_light = add_light(_g(sx - 0.6, af + 0.5, sz), Color(1.0, 0.5, 0.2), 0.8, 6.0, true)
	stove_light.shadow_enabled = true
	crackle = AudioStreamPlayer3D.new()
	var cs := Sfx.get_stream("fire_crackle")
	if cs is AudioStreamWAV:
		var wv := cs as AudioStreamWAV
		wv.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wv.loop_begin = 0
		wv.loop_end = int(wv.get_length() * wv.mix_rate)
	crackle.stream = cs
	crackle.unit_size = 2.5
	crackle.volume_db = -8.0
	crackle.position = Vector3(sx, af + 0.4, sz)
	root.add_child(crackle)
	stove_sfx = AudioStreamPlayer3D.new()
	stove_sfx.unit_size = 4.0
	stove_sfx.position = Vector3(sx, af + 0.5, sz)
	root.add_child(stove_sfx)
	smoke = _make_smoke()
	smoke.position = Vector3(sx, roof_y + 1.2, sz)
	root.add_child(smoke)
	# Wood box with the split logs.
	var wood := Mats.flat(Color(0.25, 0.17, 0.1), 0.9)
	var bark := Mats.flat(Color(0.3, 0.22, 0.14), 0.95)
	var bx := box_l.x
	var bz := box_l.y
	_prop(Vector3(0.6, 0.35, 0.7), Vector3(bx, af + 0.175, bz), wood)
	for k in 4:
		var lg := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.06
		cm.bottom_radius = 0.06
		cm.height = 0.5
		lg.mesh = cm
		lg.material_override = bark
		lg.rotation.x = PI / 2.0
		lg.position = Vector3(bx - 0.18 + (k % 2) * 0.13, af + 0.4 + int(k / 2.0) * 0.1, bz - 0.05 + (k % 2) * 0.1)
		root.add_child(lg)

	wood_it = add_interactable(_g(bx, af + 0.5, bz), "E  -  put a log on the stove", 0.75)
	wood_it.interacted.connect(_on_log)
	damper_it = add_interactable(_g(sx - 0.2, af + 0.5, sz), "E  -  shut the damper down", 0.75)
	damper_it.interacted.connect(_on_damper)


func _make_smoke() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 110
	p.lifetime = 6.0
	p.emitting = true
	p.visibility_aabb = AABB(Vector3(-6, -1, -6), Vector3(12, 14, 12))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.15
	pm.direction = Vector3(0.15, 1, 0)
	pm.spread = 12.0
	pm.initial_velocity_min = 0.7
	pm.initial_velocity_max = 1.2
	pm.gravity = Vector3(0.35, 0.15, 0.1)
	pm.scale_min = 0.6
	pm.scale_max = 1.0
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(1, 4.5))
	var ct := CurveTexture.new()
	ct.curve = curve
	pm.scale_curve = ct
	var grad := Gradient.new()
	grad.set_color(0, Color(0.34, 0.34, 0.36, 0.7))
	grad.set_color(1, Color(0.2, 0.2, 0.22, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(1.4, 1.4)
	var m := StandardMaterial3D.new()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = Town._soft_dot()
	q.material = m
	p.draw_pass_1 = q
	p.amount_ratio = 0.0
	return p


func _build_panel() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	_panel = Label.new()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 32)
	_panel.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_panel.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_theme_font_size_override("font_size", 18)
	_panel.add_theme_color_override("font_color", Color(0.92, 0.86, 0.7))
	_panel.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	_panel.add_theme_constant_override("shadow_offset_x", 2)
	_panel.add_theme_constant_override("shadow_offset_y", 2)
	layer.add_child(_panel)


static func _bar(v: float, n := 16) -> String:
	var k := int(round(clampf(v, 0.0, 1.0) * n))
	return "|".repeat(k) + ".".repeat(n - k)


func _stove_word() -> String:
	if fire <= 0.02:
		return "OUT"
	if fire < EMBERS:
		return "EMBERS"
	if fire > SMOKE_AT:
		return "HIGH"
	return "LOW"


func _smoke_amount() -> float:
	return clampf((fire - SMOKE_AT) / (1.0 - SMOKE_AT), 0.0, 1.0)


func _update_panel() -> void:
	var left := maxf(0.0, NIGHT_LENGTH - night_t)
	var clock := "THE SWEEP   %d:%02d" % [floori(left / 60.0), int(left) % 60]
	if phase == Phase.LEAVING:
		clock = "THEY'RE MOVING ON"
	var sm := _smoke_amount()
	var smoke_word := "none" if fire < 0.4 else ("thin" if sm <= 0.0 else "THICK")
	_panel.text = "%s\nCOLD    %s\nSTOVE   %s  %s\nsmoke %s   ·   logs %d" % [clock, _bar(cold), _bar(fire), _stove_word(), smoke_word, logs]
	var warn := maxf(cold, sm)
	_panel.modulate = Color(1.0, 1.0 - warn * 0.5, 1.0 - warn * 0.6)


# ------------------------------------------------------------- the sweep

## Builds every sweeper's house-by-house route from the real Second Street lots.
func _plan_sweep() -> void:
	var west: Array = []
	var east: Array = []
	for b in town.buildings:
		if b.get("street", "") != "SECOND STREET" or b.get("store", "") != "":
			continue
		var dp: Vector3 = b["door"]
		if dp.x < -41.5:
			west.append(b)
		else:
			east.append(b)
	var by_z := func(a, b): return (a["door"] as Vector3).z < (b["door"] as Vector3).z
	west.sort_custom(by_z)
	east.sort_custom(by_z)
	var attic_side: Array = west if door.x < -41.5 else east
	var other_side: Array = east if attic_side == west else west
	var north := Vector3(-41.5, 0, -58)
	var south := Vector3(-41.5, 0, 70)
	# Each route is timed: how long they spend at each house is worked out so they
	# reach our house (or pass it, on the far side) and leave the street on schedule.
	# A: our side of the street; at our door about 2:00 in, gone by ~4:20.
	_spawn_sweeper(north, _timed_route(north, attic_side, 6.0, 120.0, 260.0, false, south))
	# B: the far side; passes us about 2:40.
	var nb := north + Vector3(-2, 0, -3)
	_spawn_sweeper(nb, _timed_route(nb, other_side, 20.0, 160.0, 300.0, false, south))
	# C: our side again, well behind A; lingers at our house about 3:35.
	var nc := north + Vector3(2, 0, -5)
	_spawn_sweeper(nc, _timed_route(nc, attic_side, 60.0, 215.0, 345.0, true, south))
	_events["straggler"] = false


## start -> each house on `houses` (sorted north to south) -> exit. The houses north of
## ours share the time before pivot_t, the ones south of it the time until end_t.
func _timed_route(start: Vector3, houses: Array, wait0: float, pivot_t: float, end_t: float, long_attic: bool, exit: Vector3) -> Array:
	var before: Array = []
	var after: Array = []
	var side_x := 0.0
	for b in houses:
		var dp: Vector3 = b["door"]
		side_x += dp.x / houses.size()
		if b == house:
			continue
		if dp.z < door.z:
			before.append(dp)
		else:
			after.append(dp)
	var ours := houses.has(house)
	var pivot := door if ours else Vector3(side_x if not houses.is_empty() else -41.5, 0, door.z)
	var walk := Day12Sweeper.WALK
	var pre_walk := _path_len([start] + before + [pivot])
	var pre := clampf((pivot_t - wait0 - pre_walk / walk) / maxf(1.0, before.size()), 2.5, 30.0)
	var visit := (45.0 if long_attic else 20.0) if ours else 0.0
	var post_walk := _path_len([pivot] + after + [exit])
	var post := clampf((end_t - pivot_t - visit - post_walk / walk) / maxf(1.0, after.size()), 2.5, 30.0)
	var r: Array = [["wait", wait0]]
	r += _visits(before, pre)
	if ours:
		r += _attic_visit(long_attic)
	r += _visits(after, post)
	r += [["go", exit], ["leave"]]
	return r


static func _path_len(pts: Array) -> float:
	var total := 0.0
	for i in pts.size() - 1:
		total += (pts[i] as Vector3).distance_to(pts[i + 1])
	return total


## Kick the door, search a while (stand there), sniff: `linger` seconds a house.
func _visits(doors: Array, linger: float) -> Array:
	var r: Array = []
	for dp in doors:
		var jitter := Vector3(randf_range(-0.5, 0.5), 0, randf_range(-0.8, 0.8))
		r.append(["go", (dp as Vector3) + jitter])
		var roll := randf()
		if roll < 0.5:
			r.append(["kick", 1.4])
			r.append(["wait", maxf(0.5, linger - 1.4)])
		elif roll < 0.75:
			r.append(["sniff", linger])
		else:
			r.append(["kick", 1.4])
			r.append(["sniff", maxf(0.5, linger - 1.4)])
	return r


func _attic_visit(long := false) -> Array:
	var corner_a := _g(-d / 2.0 - 1.2, 0.0, w / 2.0 - 0.6)
	var corner_b := _g(-d / 2.0 - 1.2, 0.0, -w / 2.0 + 0.6)
	corner_a.y = 0.0
	corner_b.y = 0.0
	var r: Array = [["go", door], ["sniff", 5.0], ["go", corner_a], ["look", 4.0]]
	if long:
		r += [["scrape", 4.0], ["go", corner_b], ["look", 5.0], ["sniff", 4.0], ["go", door], ["wait", 6.0], ["look", 4.0]]
	else:
		r += [["go", door], ["kick", 1.4], ["wait", 3.0]]
	return r


func _spawn_sweeper(at: Vector3, cmds: Array) -> Day12Sweeper:
	var v := Day12Sweeper.new()
	v.position = at
	v.home = at
	v.commands = cmds
	add_child(v)
	v.kicked.connect(_on_kicked)
	v.looked_up.connect(_on_looked)
	v.scraped.connect(_on_scraped)
	return v


func _sweepers() -> Array:
	return vampires().filter(func(x): return x is Day12Sweeper)


func _nearest_sweeper() -> Day12Sweeper:
	var best: Day12Sweeper = null
	var bd := INF
	var hp: Vector3 = house["pos"]
	for v in _sweepers():
		var sv := v as Day12Sweeper
		var dd := Vector2(sv.global_position.x - hp.x, sv.global_position.z - hp.z).length()
		if dd < bd:
			bd = dd
			best = sv
	return best


func _update_prox() -> void:
	var s := _nearest_sweeper()
	if s == null:
		prox = 0.0
		return
	var hp: Vector3 = house["pos"]
	var dd := Vector2(s.global_position.x - hp.x, s.global_position.z - hp.z).length()
	prox = clampf(1.0 - (dd - 7.0) / 20.0, 0.0, 1.0)


func _at_house(s: Day12Sweeper) -> bool:
	return s.global_position.distance_to(door) < 6.0


func _draw_to_house(why: String) -> void:
	var best: Day12Sweeper = null
	var bd := 90.0
	for v in _sweepers():
		var sv := v as Day12Sweeper
		if sv.busy_at(door, 2.0):
			continue
		var dd := sv.global_position.distance_to(door)
		if dd < bd:
			bd = dd
			best = sv
	if best == null:
		return
	best.push_front([["go", door, 2.6], ["look", 5.0], ["sniff", 4.0]])
	if why != "":
		hint(why, 4.5)


func _run_timeline() -> void:
	# D: a straggler comes back up the street from the south near the end.
	if night_t > 285.0 and not _events.get("straggler", true):
		_events["straggler"] = true
		var south := Vector3(-41.5, 0, 64)
		var mid := Vector3(-41.5, 0, door.z)
		_spawn_sweeper(south, [["go", mid], ["go", door], ["sniff", 5.0], ["look", 5.0], ["kick", 1.4], ["wait", 4.0],
			["go", Vector3(-41.5, 0, -60)], ["leave"]])
		hint("One of them is coming back up the street. Alone, slowly.", 4.0)


# ---------------------------------------------------------------- actions

func _on_log(_src: Interactable) -> void:
	if phase != Phase.NIGHT and phase != Phase.LEAVING:
		return
	if logs <= 0:
		hint("The wood box is empty.", 2.5)
		return
	logs -= 1
	fire = minf(1.0, fire + LOG_HEAT)
	noise += N_LOG * _m()
	stove_sfx.stream = Sfx.get_stream("day12_log")
	stove_sfx.volume_db = -4.0
	stove_sfx.play()
	if fire > SMOKE_AT:
		hint("It catches fast. Too fast: the pipe roars, and smoke will be pouring off the roof.", 4.0)
	else:
		hint("A split log, laid on the embers. It'll keep the cold off for a while.", 2.5)


func _on_damper(_src: Interactable) -> void:
	if phase != Phase.NIGHT and phase != Phase.LEAVING:
		return
	if fire <= 0.12:
		hint("It's barely alight as it is.", 2.5)
		return
	fire = maxf(0.05, fire - 0.25)
	noise += N_DAMPER * _m()
	stove_sfx.stream = Sfx.get_stream("day12_stove")
	stove_sfx.volume_db = -2.0
	stove_sfx.play()
	hint("Iron on iron. The roar dies back to a mutter.", 2.5)


func _on_scream(s: Survivor) -> void:
	if phase != Phase.NIGHT and phase != Phase.LEAVING:
		return
	noise += N_SCREAM * (0.5 + 0.5 * prox)
	hint("%s cries out!" % s.survivor_name, 3.0)


func _on_growl(_pos: Vector3) -> void:
	if phase != Phase.NIGHT and phase != Phase.LEAVING:
		return
	noise += N_GROWL * _m()


func _on_growl_started() -> void:
	if not _events.has("growl_hint"):
		_events["growl_hint"] = true
		hint("%s is up on her feet, hackles raised at the boards. Hold E beside her to hush her." % dog.dog_name, 5.0)


func _on_kicked(s: Day12Sweeper) -> void:
	if _at_house(s):
		hint("The front door. Right under you.", 3.0)
		for sv in alive_survivors():
			(sv as Survivor).panic += 0.1


func _on_looked(s: Day12Sweeper) -> void:
	if not _at_house(s):
		return
	for sv in alive_survivors():
		(sv as Survivor).panic += 0.06
	if not _events.has("look_hint"):
		_events["look_hint"] = true
		hint("One of them is standing in the snow out front, looking up at the roof.", 4.0)


func _on_scraped(s: Day12Sweeper) -> void:
	if not _at_house(s):
		return
	for sv in alive_survivors():
		(sv as Survivor).panic += 0.08


## Noise counts for more the closer they are.
func _m() -> float:
	return 0.3 + 0.7 * prox


# --------------------------------------------------------------- per frame

func day_process(delta: float) -> void:
	match phase:
		Phase.NIGHT:
			night_t += delta
			_run_timeline()
			_night(delta)
			if night_t >= NIGHT_LENGTH:
				_begin_leaving()
		Phase.LEAVING:
			leave_t += delta
			_night(delta)
			if _sweepers().is_empty() or leave_t >= LEAVE_TIME:
				_finish()
	_update_calm_prompt()
	_update_panel()


func _night(delta: float) -> void:
	_update_prox()
	_update_stove(delta)

	# Noise in.
	var hs := Vector2(player.velocity.x, player.velocity.z).length()
	var moving := hs > 0.5 and not player.frozen
	if moving:
		var r := N_WALK
		if player.crouching:
			r = N_CROUCH
		elif player.sprinting:
			r = N_SPRINT
		noise += r * delta * _m()
	for s in alive_survivors():
		if (s as Survivor).panic > 0.6:
			noise += 0.012 * delta * _m()
	var sm := _smoke_amount()
	if sm > 0.0 and prox > 0.3:
		noise += N_SMOKE * sm * prox * delta
	if GameState.spray < _last_spray:
		noise += N_SPRAY
		for s in alive_survivors():
			(s as Survivor).panic += 0.35
		hint("The spray fills the attic in a second. Everyone is choking, coughing, eyes streaming. They'll have heard that.", 5.0)
	_last_spray = GameState.spray
	# Noise out.
	if not moving:
		noise -= N_DECAY * delta
	noise = clampf(noise, 0.0, 1.0)

	_update_survivors(delta)
	for v in _sweepers():
		var sv := v as Day12Sweeper
		var near := clampf(1.0 - (sv.global_position.distance_to(door) - 6.0) / 20.0, 0.0, 1.0)
		sv.awareness = clampf(noise * near, 0.0, 0.95)

	# Smoke draws them.
	_draw_cd = maxf(0.0, _draw_cd - delta)
	if sm > 0.05 and _draw_cd <= 0.0:
		_draw_cd = 30.0
		_draw_to_house("")
		if not _smoke_hint:
			_smoke_hint = true
			hint("Thick smoke off the chimney. Anything in the street can see it. Shut the damper (E at the stove).", 5.0)

	if noise >= WARN_AT and not _warned:
		_warned = true
		hint("They heard something. One more sound and they'll know where.", 5.0)
		_draw_to_house("")
	elif noise < 0.5:
		_warned = false

	hud.set_meter("NOISE", noise)

	if noise >= 1.0:
		_caught()
	elif cold >= 1.0:
		_froze()


func _update_stove(delta: float) -> void:
	fire = maxf(0.0, fire - BURN * delta)
	if fire < EMBERS:
		cold += COLD_RISE * (1.0 - 0.5 * fire / EMBERS) * delta
		if not _ember_hint and fire < 0.1:
			_ember_hint = true
			hint("The stove's down to embers. Breath is showing white. A log (E at the wood box), before the cold gets in.", 5.0)
	else:
		cold -= COLD_FALL * (1.4 if fire > 0.3 else 1.0) * delta
		_ember_hint = false
	cold = clampf(cold, 0.0, 1.0)
	stove_glow.emission_energy_multiplier = 0.15 + fire * 2.6
	stove_light.light_energy = 0.12 + fire * 1.3
	if stove_light is FlickerLight:
		(stove_light as FlickerLight).base_energy = 0.12 + fire * 1.3
	if fire > 0.02 and not crackle.playing:
		crackle.play()
	elif fire <= 0.02 and crackle.playing:
		crackle.stop()
	crackle.volume_db = linear_to_db(clampf(0.08 + fire * 0.7, 0.01, 1.0)) - 4.0
	var sm := _smoke_amount()
	smoke.amount_ratio = clampf(0.15 + sm, 0.0, 1.0) if fire > 0.4 else 0.0


func _update_survivors(delta: float) -> void:
	var growl := dog != null and not dog.dead and dog.growling and not dog.hushed
	for s in alive_survivors():
		var sv := s as Survivor
		var c: float = _comfort.get(sv, 0.0)
		_comfort[sv] = maxf(0.0, c - delta)
		# Survivor.gd drains panic by itself when no vampire is within 7 m; up here
		# that's always, so give that back and drive panic from the street instead.
		if sv.panic > 0.0 and not _feels_threat(sv):
			sv.panic += 0.1 * delta
		var rise := 0.004 + 0.03 * prox + 0.012 * cold + (0.012 if growl else 0.0)
		var steady := 0.006 + (COMFORT_CALM if c > 0.0 else 0.0)
		sv.panic = maxf(0.0, sv.panic + delta * (rise * float(_fragile.get(sv, 1.0)) - steady))
		if sv.panic > 0.65 and not _shake_hint.get(sv, false):
			_shake_hint[sv] = true
			hint("%s is starting to shake. Get to them (E)." % sv.survivor_name, 4.0)
		elif sv.panic < 0.4:
			_shake_hint[sv] = false


## Mirrors Survivor._update_panic's own threat test.
func _feels_threat(sv: Survivor) -> bool:
	for v in vampires():
		var vv := v as Vampire
		if vv == null:
			continue
		var dd := sv.global_position.distance_to(vv.global_position)
		if dd < 7.0 or (vv.state == Vampire.State.HUNT and dd < 14.0):
			return true
	return false


func _update_calm_prompt() -> void:
	if phase == Phase.DONE or phase == Phase.CAUGHT:
		return
	if dog != null and dog.hush_prompt_active():
		return
	var target := _calm_target()
	if target:
		hud.set_prompt("E  -  calm %s" % target.survivor_name)
		if Input.is_action_just_pressed("interact"):
			target.calm(0.6)
			_comfort[target] = COMFORT_TIME
			_shake_hint[target] = false
			hint(WHISPERS[_whisper_i % WHISPERS.size()] % target.survivor_name, 3.5)
			_whisper_i += 1


func _calm_target() -> Survivor:
	if player.dead or day_over:
		return null
	for it in get_tree().get_nodes_in_group("interactables"):
		if (it as Interactable).player_inside and (it as Interactable).enabled:
			return null
	var best: Survivor = null
	var best_d := 1.5
	for s in alive_survivors():
		var sv := s as Survivor
		var dd := sv.global_position.distance_to(player.global_position)
		if dd < best_d:
			best_d = dd
			best = sv
	return best


# ----------------------------------------------------------------- endings

func _begin_leaving() -> void:
	phase = Phase.LEAVING
	leave_t = 0.0
	objective("Don't move. Let them go")
	hint("A shriek far off toward East Lane, and an answer. Down in the street, they turn their heads, and go.", 6.0)
	for v in _sweepers():
		var sv := v as Day12Sweeper
		sv.commands = [["go", Vector3(-41.5, 0, sv.global_position.z), 2.2], ["go", Vector3(-20, 0, sv.global_position.z + 2.0), 2.2], ["leave"]]


func _finish() -> void:
	phase = Phase.DONE
	hud.set_meter("", 0.0)
	GameState.flags["long_night_survived"] = true
	var n := alive_survivors().size()
	var lines: Array[String] = []
	lines.append("Second Street is kicked open from one end to the other. Every door but ours.")
	if n > 0:
		lines.append("All %d of you, still breathing, still warm enough." % (n + 1))
	if dog != null and not dog.dead:
		lines.append("%s sleeps at last, her nose under your arm." % dog.dog_name)
	lines.append("18 days until the sun returns.")
	complete_day("\n".join(lines))


func _caught() -> void:
	phase = Phase.CAUGHT
	hud.set_meter("NOISE", 1.0)
	var s := _nearest_sweeper()
	for v in _sweepers():
		(v as Day12Sweeper)._say(["shriek"], 8.0)
	if s:
		s.commands = [["go", door, 4.0], ["kick", 2.0]]
	_sfx.stream = Sfx.get_stream("day12_door")
	_sfx.volume_db = 2.0
	_sfx.play()
	hud.on_spotted()
	hint("Every head in the street turns to the house. The front door goes in under you.", 3.0)
	await get_tree().create_timer(2.0).timeout
	fail_day("They heard you. They found the attic.")


func _froze() -> void:
	phase = Phase.CAUGHT
	var who := "the youngest of you"
	for s in alive_survivors():
		who = (s as Survivor).survivor_name
		break
	fail_day("The stove went out and the cold came in through the boards. By three, nobody could feel their hands, and %s had stopped answering." % who)
