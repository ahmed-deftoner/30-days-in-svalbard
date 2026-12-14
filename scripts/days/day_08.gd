extends DayBase
## Day 8 - Bitten: someone was scratched on the last run and is turning. Decide
## before midnight on the watch: do it yourself, lock them in the shed behind the
## attic house, or walk them across town to the pharmacy and hope.
## Wait too long and they turn in the attic with everyone in it.
##
## Flags: bitten_name, bitten_choice ("killed" | "shed" | "pharmacy_cured" |
## "pharmacy_turned" | "turned"), shed_vampire (shed only), bitten_dead (the pack
## killed them on the way). The bitten survivor leaves GameState.survivors unless cured.

const CLOCK_START := 22.0 * 60.0 + 45.0      # 22:45 when the briefing closes
const MIDNIGHT := 24.0 * 60.0
const SECS_PER_MIN := 4.0                    # 75 watch minutes = 5 real minutes
const CURE_SURE := 25.0                      # minutes left at the pharmacy: it works
const CURE_MAYBE := 15.0                     # between MAYBE and SURE: a coin toss
const STEADY_COOLDOWN := 10.0
const HOME_SAFE_RADIUS := 10.0               # no hunting vampire this close at the door

enum Phase { ATTIC, ESCORT_SHED, ESCORT_PHARMACY, HOMEWARD, ATTIC_TURN, DONE }

## Who gets picked if they're alive, in order. Ruiz (the medic) is never picked.
const BITTEN_PREFS := ["Ingrid", "Henrik", "Per", "Sunniva"]
const NEVER_BITTEN := ["Ruiz"]

# Attic, in the house frame (facade at -X).
const KNEE := 0.9
const HATCH := Vector2(-3.0, -0.9)
const BITTEN_SPOT := Vector2(3.1, 0.7)
const PLAYER_SPOT := Vector2(-2.0, 0.5)
const OTHER_SPOTS := [
	Vector2(-1.1, 1.2), Vector2(0.4, -1.5), Vector2(1.5, 1.6), Vector2(-1.7, -1.6),
	Vector2(2.1, -1.4), Vector2(-0.2, 0.3),
]
const SHED_SIZE := Vector3(3.2, 2.4, 3.2)

const LINES := {
	"Ruiz": [
		"Ruiz, low: \"There's a broad-spectrum antiviral at the pharmacy. If it's in them by twenty-five to twelve, maybe. After that I wouldn't bet on it.\"",
		"Ruiz checks the dressing again and doesn't like what he sees. \"It's moving faster than it should.\"",
	],
	"Marit": [
		"Marit won't look at the corner. \"Whatever you choose, choose it. Don't make them wait for it.\"",
		"Marit: \"I've known %s since school. Don't ask me. Please.\"",
	],
	"Henrik": [
		"Henrik: \"There's a tool shed out back. Padlock on the hasp. It'd hold a person. Probably.\"",
		"Henrik keeps his eyes on the hatch. \"If it happens up here, we're all in a box with it.\"",
	],
	"Ingrid": [
		"Ingrid, very quietly: \"Out back there's a shed. It'd hold. If it came to that.\"",
		"Ingrid has her knees pulled up to her chin. \"I keep counting their breaths. %s's are wrong.\"",
	],
	"Jonas": [
		"Jonas: \"Is %s going to be like them?\" You don't answer, and he doesn't ask again.",
		"Jonas has a blanket over his head. He's pretending to sleep.",
	],
	"Per": [
		"Per: \"There's a shed behind the house. With a lock.\" He says it to the floor.",
		"Per: \"Whatever you do, do it before the watch says twelve.\"",
	],
	"Sunniva": [
		"Sunniva: \"The pharmacy's on Front Street, the far end. It's a long way to walk with someone who's... loud.\"",
		"Sunniva has a hand over her mouth. She nods at you, once.",
	],
}
## For anyone without lines of their own; %s is the speaker.
const DEFAULT_LINES := [
	"%s, in a whisper: \"It's your call. Nobody else wants it.\"",
	"%s pulls their blanket tighter and says nothing.",
]

var phase := Phase.ATTIC
var bitten_name := ""
var bitten: Day08Bitten
var others: Array = []
var turned: Day08Turned
var choice := ""                     # the resolved bitten_choice

var house: Dictionary
var root: Node3D
var d := 8.0
var w := 9.0
var h := 4.0
var af := 5.0                        # attic floor (top of the house body)
var wall_top := 5.9
var ridge := 7.8

var clock_min := CLOCK_START
var turn := 0.0
var _midnight_done := false
var _steady_cd := 0.0
var _fit_hints := 0
var _last_fit_hint := -100.0
var _talk_i := {}
var _busy := false                   # a fade or menu is running
var _shed_knocks := 0
var _home_ready_t := 0.0
var _clock_tick := -1

var back_door := Vector3.ZERO        # yard spot behind the house
var shed_pos := Vector3.ZERO
var shed_door_pt := Vector3.ZERO
var pharmacy_door := Vector3.ZERO
var front_door := Vector3.ZERO

var shed_it: Interactable
var pharm_it: Interactable
var hatch_it: Interactable
var home_its: Array[Interactable] = []
var shed_door_pivot: Node3D
var shed_lock: MeshInstance3D
var lantern: OmniLight3D

var _sfx: AudioStreamPlayer
var _shed_sfx: AudioStreamPlayer3D
var _fade_rect: ColorRect
var _clock_label: Label
var _snow: GPUParticles3D


func _init() -> void:
	day_number = 8
	day_title = "BITTEN"
	subtitle = "13 February. The attic. One of us is cold to the touch and burning up."
	use_snow = true
	dressing_fires = Vector2i(0, 2)
	vampire_spawns = [
		Vector3(-27, 0, -4),      # town square, the north side of the back yards
		Vector3(-15, 0, 31),      # Elm Street, west of Front Street
		Vector3(3, 0, 50),        # Front Street, the long middle stretch
		Vector3(-2, 0, 70),       # Front Street by the pharmacy
		Vector3(-41, 0, -12),     # Second Street, north
		Vector3(40, 0, -12),
	]
	briefing = """On the last run somebody caught a hand across the forearm. Four scratches, not deep. By evening they had gone black at the edges, and now the fever has started and the skin around it is cold.

Ruiz says it's the same thing that happened to the others. He says it ends at midnight, give or take, and after that it isn't them anymore.

YOUR TASK
•  Decide what happens before the watch reaches midnight. Talk to them (E).
•  Do it yourself. Or lock them in the shed out back. Or get them to the PHARMACY on Front Street, where there might be something, if you're early enough.

The closer it gets to twelve, the louder they get. Out there, every fit is a shout. E holds them steady. Q tells them to wait.

WASD move  ·  Shift sprint  ·  Ctrl/C crouch  ·  F torch  ·  E use / talk  ·  Q group  ·  X spray  ·  M map"""


# ------------------------------------------------------------------ setup

func setup_day() -> void:
	GameState.ensure_defaults(day_number)
	if GameState.survivors.is_empty():
		GameState.survivors.assign(["Marit", "Henrik", "Ingrid", "Ruiz"])
	bitten_name = pick_bitten(GameState.survivors)

	house = town.landmarks["ATTIC HOUSE"]
	root = house["root"]
	d = house["d"]
	w = house["w"]
	h = house["h"]
	af = Town.FLOOR_Y + h
	wall_top = af + KNEE
	ridge = wall_top + 1.9
	_strip_town_roof()
	_build_attic()
	_build_hatch()

	front_door = house["door"]
	back_door = _g(d / 2.0 + 1.6, 0.0, 0.0)
	back_door.y = 0.0
	_place_shed()
	var ph: Dictionary = town.landmarks["PHARMACY"]
	pharmacy_door = ph["door"]

	var hp: Vector3 = house["pos"]
	map_marks = [
		{"pos": Vector2(hp.x, hp.z), "radius": 7.0, "label": "ATTIC"},
		{"pos": Vector2(shed_pos.x, shed_pos.z), "radius": 3.5, "label": "SHED"},
		{"pos": Vector2(pharmacy_door.x, pharmacy_door.z), "radius": 6.0, "label": "PHARMACY"},
	]
	map_legend = "the attic, the shed, the pharmacy"

	player_start = _g(PLAYER_SPOT.x, af + 0.05, PLAYER_SPOT.y)
	player_yaw = _yaw_facing(root.global_basis * Vector3(1, 0, 0))

	shed_it = add_interactable(shed_door_pt + Vector3.UP * 0.9, "E  -  lock them in the shed", 1.8)
	shed_it.enabled = false
	shed_it.interacted.connect(_on_shed)
	pharm_it = add_interactable(pharmacy_door + Vector3.UP * 0.9, "E (hold)  -  break in and find the antiviral", 2.2, 5.0)
	pharm_it.hold_noise = 7.0
	pharm_it.enabled = false
	pharm_it.interacted.connect(_on_pharmacy)
	hatch_it = add_interactable(_g(HATCH.x, af + 0.6, HATCH.y), "E  -  drop through the hatch", 1.1)
	hatch_it.enabled = false
	hatch_it.interacted.connect(_on_hatch)
	for p in [back_door, front_door]:
		var pv: Vector3 = p
		var it := add_interactable(pv + Vector3.UP * 0.9, "E  -  get back inside, up to the attic", 1.8)
		it.enabled = false
		it.interacted.connect(_on_home)
		home_its.append(it)


## Prefers Ingrid, then Henrik, Per, Sunniva; never Ruiz unless nobody else is left.
static func pick_bitten(names: Array) -> String:
	for n in BITTEN_PREFS:
		if names.has(n):
			return n
	for n in names:
		if not NEVER_BITTEN.has(n):
			return str(n)
	return str(names[0]) if not names.is_empty() else "Ingrid"


func after_setup() -> void:
	_sfx = AudioStreamPlayer.new()
	_sfx.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_sfx)
	_build_overlay()
	# Snow follows the player; keep it off while we're under the roof.
	for c in player.get_children():
		if c is GPUParticles3D:
			_snow = c
			_snow.visible = false

	if not GameState.survivors.has(bitten_name):
		GameState.survivors.append(bitten_name)
	bitten = Day08Bitten.new()
	bitten.survivor_name = bitten_name
	bitten.position = _g(BITTEN_SPOT.x, af + 0.05, BITTEN_SPOT.y)
	add_child(bitten)
	bitten.rotation.y = _yaw_facing(root.global_basis * Vector3(-1, 0, 0))
	bitten.set_order(Survivor.Order.HOLD)
	bitten.hold_point = bitten.position
	bitten.huddled = true
	bitten.panic_rate = 0.0
	bitten.fits_on = true
	bitten.fit_started.connect(_on_fit)
	bitten.died_signal.connect(_on_bitten_died)

	var i := 0
	for n in GameState.survivors:
		if n == bitten_name:
			continue
		var spot: Vector2 = OTHER_SPOTS[i % OTHER_SPOTS.size()]
		if i >= OTHER_SPOTS.size():
			spot += Vector2(0.5, 0.0)
		var s := spawn_survivor(n, _g(spot.x, af + 0.05, spot.y))
		s.rotation.y = randf() * TAU
		s.set_order(Survivor.Order.HOLD)
		s.hold_point = s.position
		s.panic_rate = 0.0
		others.append(s)
		i += 1
	objective("Decide what happens to %s before midnight" % bitten_name)


func on_day_started() -> void:
	hint("%s is in the corner under the eaves. Go and talk to them (E)." % bitten_name, 6.0)


# -------------------------------------------------------------- the attic

func _g(x: float, y: float, z: float) -> Vector3:
	return root.to_global(Vector3(x, y, z))


static func _yaw_facing(dir: Vector3) -> float:
	return atan2(-dir.x, -dir.z)


func _prop(size: Vector3, pos: Vector3, mat: Material, collide := true, fade := 30.0) -> Node3D:
	return town._box_m(root, size, pos, mat, collide, fade)


## The town's gable roof (and chimney) is replaced by a real attic on top of the body.
func _strip_town_roof() -> void:
	for c in root.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh is PrismMesh:
			c.queue_free()
		elif c is Node3D and not (c is StaticBody3D) and not (c is Area3D) and (c as Node3D).position.y > af + 0.2:
			c.queue_free()


func _build_attic() -> void:
	var siding: Material = house["siding"]
	var lining := Mats.flat(Color(0.24, 0.18, 0.12), 0.95)
	var boards := Mats.flat(Color(0.22, 0.17, 0.12), 0.9)
	var t := 0.15
	# Floor boards over the top of the house body (which is the real floor).
	_prop(Vector3(d - 0.3, 0.02, w - 0.3), Vector3(0, af + 0.01, 0), boards, false)
	# Knee walls all round.
	for s in [-1.0, 1.0]:
		town._box_m(root, Vector3(d, KNEE, t), Vector3(0, af + KNEE / 2.0, s * (w / 2.0 - t / 2.0)), siding, true)
		town._box_m(root, Vector3(t, KNEE, w), Vector3(s * (d / 2.0 - t / 2.0), af + KNEE / 2.0, 0), siding, true)
		_prop(Vector3(d - 2 * t, KNEE, 0.02), Vector3(0, af + KNEE / 2.0, s * (w / 2.0 - t - 0.01)), lining, false)
	# Roof slabs, snow caps and rafters (as on Day 5).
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
	# Gable triangles; the back one has a small dirty window.
	for gs in [-1.0, 1.0]:
		var tri := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(w, rise + 0.02, t)
		tri.mesh = pm
		tri.material_override = siding
		tri.rotation.y = PI / 2.0
		tri.position = Vector3(gs * (d / 2.0 - t / 2.0), wall_top + rise / 2.0, 0)
		root.add_child(tri)
	var glass := Mats.flat(Color(0.08, 0.1, 0.14), 0.15, 0.3)
	_prop(Vector3(0.04, 0.5, 0.6), Vector3(d / 2.0 - 0.06, wall_top + 0.5, 0), glass, false)
	_prop(Vector3(0.06, 0.62, 0.72), Vector3(d / 2.0 - 0.03, wall_top + 0.5, 0), house["trim"], false)

	# Where they've been living: mattresses, blankets, boxes, a lantern turned low.
	var mattress := Mats.flat(Color(0.5, 0.47, 0.4), 1.0)
	var blanket := Mats.flat(Color(0.3, 0.12, 0.1), 1.0)
	var blanket2 := Mats.flat(Color(0.16, 0.22, 0.3), 1.0)
	var card := Mats.flat(Color(0.4, 0.3, 0.18), 0.95)
	_prop(Vector3(1.9, 0.14, 0.9), Vector3(BITTEN_SPOT.x, af + 0.07, BITTEN_SPOT.y + 0.6), mattress, false)
	_prop(Vector3(1.2, 0.05, 0.85), Vector3(BITTEN_SPOT.x - 0.2, af + 0.16, BITTEN_SPOT.y + 0.6), blanket, false)
	for sp in [Vector2(-0.9, 2.3), Vector2(0.9, 2.4), Vector2(0.4, -2.3), Vector2(-1.8, -2.4)]:
		var spv: Vector2 = sp
		_prop(Vector3(1.8, 0.12, 0.8), Vector3(spv.x, af + 0.06, spv.y), mattress, false)
		_prop(Vector3(1.0, 0.05, 0.75), Vector3(spv.x + 0.3, af + 0.14, spv.y), blanket2 if spv.y < 0.0 else blanket, false)
	for b in [[Vector3(0.6, 0.45, 0.5), Vector2(-3.4, 2.4)], [Vector3(0.5, 0.35, 0.5), Vector2(3.3, -2.5)],
			[Vector3(0.45, 0.4, 0.45), Vector2(2.5, -2.6)], [Vector3(0.5, 0.4, 0.5), Vector2(-0.2, 2.0)]]:
		var sz: Vector3 = b[0]
		var p: Vector2 = b[1]
		_prop(sz, Vector3(p.x, af + sz.y / 2.0, p.y), card)
	# A bucket of water and a rag by the bitten one.
	_prop(Vector3(0.3, 0.3, 0.3), Vector3(BITTEN_SPOT.x - 1.2, af + 0.15, BITTEN_SPOT.y + 1.2), Mats.flat(Color(0.3, 0.32, 0.34), 0.4, 0.6))
	# Lantern on the middle crate.
	var lpos := _g(-0.2, af + 0.55, 2.0)
	var glow := MeshInstance3D.new()
	var gm := SphereMesh.new()
	gm.radius = 0.05
	gm.height = 0.1
	glow.mesh = gm
	glow.material_override = Mats.glow(Color(1.0, 0.68, 0.32), 2.0)
	glow.position = Vector3(-0.2, af + 0.5, 2.0)
	root.add_child(glow)
	lantern = add_light(lpos + Vector3.UP * 0.3, Color(1.0, 0.62, 0.3), 0.8, 7.0, true)
	lantern.shadow_enabled = true


func _build_hatch() -> void:
	var trim: Material = Mats.flat(Color(0.36, 0.3, 0.22), 0.8)
	var wood := Mats.flat(Color(0.3, 0.22, 0.14), 0.85)
	_prop(Vector3(0.84, 0.03, 0.74), Vector3(HATCH.x, af + 0.025, HATCH.y), trim, false)
	_prop(Vector3(0.74, 0.035, 0.64), Vector3(HATCH.x, af + 0.03, HATCH.y), wood, false)
	_prop(Vector3(0.14, 0.04, 0.04), Vector3(HATCH.x + 0.25, af + 0.06, HATCH.y), Mats.flat(Color(0.5, 0.45, 0.35)), false)


## A free spot behind the house, about 11 m from the back step, for the shed.
func _place_shed() -> void:
	var best := Vector3.INF
	var best_score := INF
	for margin in [1.0, 0.4]:
		for ix in range(0, 12):
			for iz in range(-10, 11):
				var lx := d / 2.0 + 3.5 + ix * 1.0
				var lz := iz * 1.2
				var p := _g(lx, 0.0, lz)
				p.y = 0.0
				var fp := Rect2(p.x - SHED_SIZE.x / 2.0, p.z - SHED_SIZE.z / 2.0, SHED_SIZE.x, SHED_SIZE.z)
				if not town.fits(fp, margin):
					continue
				var score := absf(p.distance_to(back_door) - 11.0)
				if score < best_score:
					best_score = score
					best = p
		if best != Vector3.INF:
			break
	if best == Vector3.INF:
		best = back_door + (back_door - (house["pos"] as Vector3)).normalized() * 6.0
		best.y = 0.0
	shed_pos = best
	var fp := Rect2(shed_pos.x - SHED_SIZE.x / 2.0, shed_pos.z - SHED_SIZE.z / 2.0, SHED_SIZE.x, SHED_SIZE.z)
	town.reserve(fp)
	town.map_features.append({"rect": fp, "kind": "shed", "label": ""})
	_build_shed()


func _build_shed() -> void:
	# Door on the side that faces the back step.
	var to := back_door - shed_pos
	var face := Vector3(signf(to.x), 0, 0) if absf(to.x) > absf(to.z) else Vector3(0, 0, signf(to.z))
	var shed := Node3D.new()
	shed.position = shed_pos
	shed.rotation.y = atan2(face.x, face.z)          # local +Z = door side
	town.nav_region.add_child(shed)
	var color: Color = Town.HOUSE_COLORS[3]
	var siding := Mats.siding(color.darkened(0.2))
	town._box_m(shed, SHED_SIZE, Vector3(0, SHED_SIZE.y / 2.0, 0), siding, true)
	var roof := MeshInstance3D.new()
	var pr := PrismMesh.new()
	pr.size = Vector3(SHED_SIZE.x + 0.5, 0.9, SHED_SIZE.z + 0.4)
	roof.mesh = pr
	roof.material_override = Mats.snow()
	roof.position = Vector3(0, SHED_SIZE.y + 0.45, 0)
	shed.add_child(roof)
	var dark := Mats.flat(Color(0.02, 0.02, 0.025), 1.0)
	var zf := SHED_SIZE.z / 2.0
	town._box_m(shed, Vector3(1.0, 1.95, 0.04), Vector3(0, 0.98, zf + 0.01), dark, false)      # the open doorway
	shed_door_pivot = Node3D.new()
	shed_door_pivot.position = Vector3(-0.5, 0, zf + 0.05)
	shed.add_child(shed_door_pivot)
	town._box_m(shed_door_pivot, Vector3(1.0, 1.95, 0.06), Vector3(0.5, 0.98, 0), Mats.flat(Color(0.16, 0.12, 0.09), 0.95), false)
	shed_door_pivot.rotation.y = -1.9                  # hanging open
	shed_lock = MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(0.08, 0.1, 0.04)
	shed_lock.mesh = lm
	shed_lock.material_override = Mats.flat(Color(0.5, 0.48, 0.42), 0.35, 0.8)
	shed_lock.position = Vector3(0.45, 1.05, zf + 0.1)
	shed_lock.visible = false
	shed.add_child(shed_lock)
	_shed_sfx = AudioStreamPlayer3D.new()
	_shed_sfx.unit_size = 6.0
	_shed_sfx.max_distance = 45.0
	_shed_sfx.position = Vector3(0, 1.2, 0)
	shed.add_child(_shed_sfx)
	shed_door_pt = shed.to_global(Vector3(0, 0, zf + 1.3)) if shed.is_inside_tree() else shed_pos + face * (zf + 1.3)
	shed_door_pt.y = 0.0


# ------------------------------------------------------------ the overlay

func _build_overlay() -> void:
	var fade_layer := CanvasLayer.new()
	fade_layer.layer = 9                     # under the HUD, so hints read over black
	fade_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(fade_layer)
	_fade_rect = ColorRect.new()
	_fade_rect.color = Color(0, 0, 0, 0)
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade_layer.add_child(_fade_rect)

	var clock_layer := CanvasLayer.new()
	clock_layer.layer = 10
	add_child(clock_layer)
	_clock_label = Label.new()
	_clock_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 32)
	_clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_clock_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_clock_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clock_label.add_theme_font_size_override("font_size", 24)
	_clock_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.6))
	_clock_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	_clock_label.add_theme_constant_override("shadow_offset_x", 2)
	_clock_label.add_theme_constant_override("shadow_offset_y", 2)
	clock_layer.add_child(_clock_label)
	_update_clock_label()


func _fade(to_alpha: float, secs: float) -> void:
	var t := create_tween()
	t.tween_property(_fade_rect, "color:a", to_alpha, secs)
	await t.finished


func _clock_text() -> String:
	var m := int(clock_min)
	if m >= int(MIDNIGHT):
		m = int(MIDNIGHT)
	return "%02d:%02d" % [int(m / 60.0) % 24, m % 60]


func _minutes_left() -> float:
	return maxf(0.0, MIDNIGHT - clock_min)


func _update_clock_label() -> void:
	var sub := ""
	if choice == "pharmacy_cured":
		sub = "fever breaking"
	elif choice != "":
		sub = ""
	elif _minutes_left() <= 0.0:
		sub = "midnight"
	else:
		sub = "%d min to midnight" % int(ceil(_minutes_left()))
	_clock_label.text = "WATCH  %s\n%s" % [_clock_text(), sub]
	var late := 1.0 - clampf(_minutes_left() / 30.0, 0.0, 1.0)
	_clock_label.modulate = Color(1.0, 1.0 - late * 0.6, 1.0 - late * 0.7)


# ------------------------------------------------------------ talking

func _talk_target() -> Survivor:
	if player.dead or day_over or _busy:
		return null
	for it in get_tree().get_nodes_in_group("interactables"):
		if (it as Interactable).player_inside and (it as Interactable).enabled:
			return null
	var best: Survivor = null
	var best_d := 1.7
	var pool: Array = others.duplicate()
	if bitten and is_instance_valid(bitten) and not bitten.dead:
		pool.append(bitten)
	for s in pool:
		var sv := s as Survivor
		if not is_instance_valid(sv) or sv.dead or not sv.visible:
			continue
		var dd := sv.global_position.distance_to(player.global_position)
		if dd < best_d:
			best_d = dd
			best = sv
	return best


func _update_talk(delta: float) -> void:
	_steady_cd = maxf(0.0, _steady_cd - delta)
	var t := _talk_target()
	if t == null:
		return
	if phase == Phase.ATTIC:
		if t == bitten:
			hud.set_prompt("E  -  sit with %s" % bitten_name)
			if Input.is_action_just_pressed("interact"):
				_open_choice()
		else:
			hud.set_prompt("E  -  talk to %s" % t.survivor_name)
			if Input.is_action_just_pressed("interact"):
				_say_line(t.survivor_name)
	elif t == bitten and (phase == Phase.ESCORT_SHED or phase == Phase.ESCORT_PHARMACY):
		if _steady_cd > 0.0:
			return
		hud.set_prompt("E  -  hold %s steady" % bitten_name)
		if Input.is_action_just_pressed("interact"):
			_steady_cd = STEADY_COOLDOWN
			bitten.steady(9.0)
			hint(["You take %s by both shoulders. \"Look at me. Breathe.\" They manage it.",
				"You press %s's face into your coat until the shaking passes.",
				"\"Nearly there,\" you tell %s. Neither of you believes it, but it helps."][randi() % 3] % bitten_name, 3.5)


func _say_line(who: String) -> void:
	var lines: Array = LINES.get(who, DEFAULT_LINES)
	var i: int = _talk_i.get(who, 0)
	_talk_i[who] = i + 1
	var line: String = lines[i % lines.size()]
	if line.contains("%s"):
		line = line % (bitten_name if LINES.has(who) else who)
	hint(line, 5.0)


func _open_choice() -> void:
	_busy = true
	var left := int(ceil(_minutes_left()))
	var body := "%s is sweating through the cold. The scratches on their forearm have gone black at the edges, and their hand, when you take it, is like a stone from the beach.\n\n\"I can feel it,\" %s says. \"Like ice going up the veins. Don't let me hurt anyone. Please.\"\n\nThe watch says %s. %d minutes to midnight." % [bitten_name, bitten_name, _clock_text(), left]
	var pharm_detail := "Across town, the far end of Front Street. Ruiz thinks it has a chance if it's in them by 23:35."
	if left < int(CURE_SURE):
		pharm_detail = "Across town, the far end of Front Street. It's late for it. It might not work at all."
	var menu := ChoiceMenu.open(self, body, [
		{"id": "kill", "label": "Do it yourself. Here, now, quietly.", "detail": "The others face the wall. It's over before midnight."},
		{"id": "shed", "label": "Lock them in the shed behind the house.", "detail": "Through the back yard in the dark. Whatever they become stays behind a padlock."},
		{"id": "pharmacy", "label": "Take them to the pharmacy.", "detail": pharm_detail},
		{"id": "wait", "label": "Not yet. Give them a little longer.", "detail": "The watch keeps going."},
	], "%s" % bitten_name.to_upper())
	await menu.chosen
	_busy = false
	if phase != Phase.ATTIC or day_over:
		return
	match menu.last_id:
		"kill":
			_do_it_yourself()
		"shed":
			_go_outside(Phase.ESCORT_SHED)
		"pharmacy":
			_go_outside(Phase.ESCORT_PHARMACY)
		_:
			hint("\"Not yet,\" %s agrees. \"Not yet.\" Their teeth are chattering." % bitten_name, 4.0)


# --------------------------------------------------------- the choices

func _resolve(c: String) -> void:
	choice = c
	GameState.flags["bitten_name"] = bitten_name
	GameState.flags["bitten_choice"] = c
	if c == "shed":
		GameState.flags["shed_vampire"] = true
	if c != "pharmacy_cured":
		GameState.survivors.erase(bitten_name)
	hud.set_meter("", 0.0)
	_update_clock_label()


func _do_it_yourself() -> void:
	phase = Phase.DONE
	_busy = true
	player.frozen = true
	_resolve("killed")
	hint("You ask the others to sit by the hatch, facing the wall. Nobody argues.", 4.5)
	await get_tree().create_timer(4.5).timeout
	hint("%s takes your hand and holds it hard. \"Thank you. While I can still mean it.\"" % bitten_name, 5.0)
	await _fade(1.0, 3.0)
	if is_instance_valid(bitten):
		bitten.queue_free()
	lantern.light_energy = 0.3
	await get_tree().create_timer(1.5).timeout
	hint("It is quiet, and it is quick.", 4.0)
	await get_tree().create_timer(4.0).timeout
	complete_day("You did it yourself, before midnight, with the others facing the wall.\n%s is wrapped in a blanket under the eaves. Nobody speaks until the grey hour." % bitten_name)


func _go_outside(mode: Phase) -> void:
	_busy = true
	phase = mode
	player.frozen = true
	await _fade(1.0, 0.9)
	player.global_position = back_door + Vector3.UP * 0.1
	player.velocity = Vector3.ZERO
	if _snow:
		_snow.visible = true
	var away := (back_door - (house["pos"] as Vector3))
	away.y = 0.0
	away = away.normalized()
	player.rotation.y = _yaw_facing(away)
	player.head.rotation.x = 0.0
	var side := Vector3(-away.z, 0, away.x)
	bitten.global_position = back_door - away * 0.4 + side * 1.2 + Vector3.UP * 0.05
	bitten.velocity = Vector3.ZERO
	bitten.huddled = false
	bitten.hold_point = Vector3.INF
	bitten.panic_rate = 0.3
	bitten.set_order(Survivor.Order.FOLLOW)
	await get_tree().create_timer(0.3).timeout
	await _fade(0.0, 0.9)
	player.frozen = false
	_busy = false
	if mode == Phase.ESCORT_SHED:
		shed_it.enabled = true
		shed_it.prompt_text = "E  -  lock %s in the shed" % bitten_name
		objective("Walk %s across the yard to the shed" % bitten_name)
		hint("Down the ladder, out the back. The yard is black. Torch off, keep low, keep them close.", 6.0)
	else:
		pharm_it.enabled = true
		pharm_it.prompt_text = "E (hold)  -  break in and find the antiviral for %s" % bitten_name
		objective("Get %s to the PHARMACY on Front Street" % bitten_name)
		hint("Out the back, into the dark. The pharmacy is at the far south end of Front Street.", 6.0)


func _on_shed(_src: Interactable) -> void:
	if phase != Phase.ESCORT_SHED or _busy or day_over:
		return
	if not _bitten_alive() or bitten.global_position.distance_to(shed_door_pt) > 4.5:
		hint("%s isn't with you. Go back for them (Q to call them on)." % bitten_name, 3.5)
		return
	_busy = true
	shed_it.enabled = false
	player.frozen = true
	_hush(4.0)
	hint("%s steps into the shed without being asked." % bitten_name, 3.5)
	await _fade(0.85, 1.2)
	if is_instance_valid(bitten):
		bitten.queue_free()
	var t := create_tween()
	t.tween_property(shed_door_pivot, "rotation:y", 0.0, 0.5).set_trans(Tween.TRANS_QUAD)
	await t.finished
	shed_lock.visible = true
	_sfx.stream = Sfx.get_stream("hit")
	_sfx.volume_db = -10.0
	_sfx.pitch_scale = 1.6
	_sfx.play()
	_resolve("shed")
	await _fade(0.0, 1.0)
	if day_over:
		return
	player.frozen = false
	_busy = false
	hint("The hasp, the padlock. Through the boards: \"Don't open it. Whatever you hear. Promise me.\"", 6.0)
	_start_homeward("Get back inside: the back step of the attic house")


func _on_pharmacy(_src: Interactable) -> void:
	if phase != Phase.ESCORT_PHARMACY or _busy or day_over:
		return
	if not _bitten_alive() or bitten.global_position.distance_to(pharmacy_door) > 6.0:
		hint("You need %s here with you." % bitten_name, 3.0)
		return
	_busy = true
	pharm_it.enabled = false
	player.frozen = true
	bitten.fits_on = false
	var left := _minutes_left()
	var works := left >= CURE_SURE or (left >= CURE_MAYBE and randf() < 0.5)
	if not works:
		_resolve("pharmacy_turned")          # midnight can't double-trigger now
	_hush(6.0)
	await _fade(0.9, 0.8)
	hint("Glass underfoot. Behind the counter the fridge is dead, but the boxes are there. Your hands shake doing the dose.", 4.5)
	await get_tree().create_timer(4.0).timeout
	clock_min = minf(MIDNIGHT, clock_min + 10.0)
	await _fade(0.0, 0.8)
	if day_over:
		return
	player.frozen = false
	_busy = false
	if works and _bitten_alive():
		_resolve("pharmacy_cured")
		bitten.turn = 0.0
		hint("Ten minutes on the floor behind the counter. Then %s's breathing slows, and the cold in their hand starts to go." % bitten_name, 6.5)
		_start_homeward("Bring %s home to the attic" % bitten_name)
	else:
		hint("Ten minutes on the floor behind the counter. %s's breathing doesn't slow. It stops. Then it starts again, wrong." % bitten_name, 5.0)
		await get_tree().create_timer(2.5).timeout
		if day_over:
			return
		_turn_outdoors("pharmacy_turned")


## Short frozen moments outside: the pack nearby loses a few seconds too
## (anything already hunting you keeps coming).
func _hush(secs: float) -> void:
	for v in vampires():
		var vv := v as Vampire
		if vv.state != Vampire.State.HUNT:
			vv.stun(secs)


func _start_homeward(obj: String) -> void:
	phase = Phase.HOMEWARD
	_home_ready_t = 0.0
	for it in home_its:
		it.enabled = true
	objective(obj)


func _on_home(_src: Interactable) -> void:
	if phase != Phase.HOMEWARD or _busy or day_over or player.dead or _home_ready_t < 2.5:
		return
	if is_instance_valid(turned) and turned.state == Vampire.State.HUNT:
		hint("%s is still after you. Lose them first: get under a house and stay down." % bitten_name, 3.5)
		return
	for v in vampires():
		var vv := v as Vampire
		if vv.state == Vampire.State.HUNT and vv.global_position.distance_to(player.global_position) < HOME_SAFE_RADIUS:
			hint("Not with that on your heels. Lose it first: get under a house and stay down.", 3.5)
			return
	if choice == "pharmacy_cured" and _bitten_alive() and bitten.global_position.distance_to(player.global_position) > 6.0:
		hint("Wait for %s." % bitten_name, 2.5)
		return
	_finish()


func _finish() -> void:
	phase = Phase.DONE
	var summary := ""
	match choice:
		"shed":
			summary = "%s is locked in the shed behind the house. Just before midnight, the breathing through the boards changed. Nobody went to look." % bitten_name
		"pharmacy_cured":
			if _bitten_alive():
				summary = "The antiviral took. %s slept through midnight in the attic, and woke up as themselves." % bitten_name
			else:
				summary = "The antiviral took, and it didn't matter. The pack got %s on the way home." % bitten_name
		"pharmacy_turned":
			summary = "The antiviral was too late. %s turned on the pharmacy floor, and you ran. They're out there now with the rest of them." % bitten_name
		_:
			if GameState.flags.get("bitten_dead", false):
				summary = "The pack got %s before midnight did. You made it back alone." % bitten_name
			else:
				summary = "You waited too long. %s turned before midnight, and they're out there now with the rest of them." % bitten_name
	complete_day(summary)


# --------------------------------------------------------- turning

func _bitten_alive() -> bool:
	return bitten != null and is_instance_valid(bitten) and not bitten.dead


func _on_bitten_died(_s: Survivor) -> void:
	if choice == "":
		GameState.flags["bitten_dead"] = true
		_resolve("turned")
		hint("They got %s. There's nothing to go back for." % bitten_name, 4.5)
		if phase == Phase.ESCORT_SHED or phase == Phase.ESCORT_PHARMACY:
			shed_it.enabled = false
			pharm_it.enabled = false
			_start_homeward("Get back to the attic house")
	elif choice == "pharmacy_cured":
		GameState.flags["bitten_dead"] = true
		hint("They got %s. After all that." % bitten_name, 4.5)


func _on_fit(b: Day08Bitten) -> void:
	if phase == Phase.ATTIC:
		if b.turn > 0.35 and float(Time.get_ticks_msec()) / 1000.0 - _last_fit_hint > 20.0:
			_last_fit_hint = float(Time.get_ticks_msec()) / 1000.0
			hint("%s shakes under the blanket, teeth bared. The others edge away." % bitten_name, 3.5)
		return
	var now := float(Time.get_ticks_msec()) / 1000.0
	if now - _last_fit_hint < 9.0:
		return
	_last_fit_hint = now
	_fit_hints += 1
	if b.turn < 0.45:
		hint("%s doubles over, gasping. Hold them steady (E)." % bitten_name, 3.0)
	elif b.turn < 0.75:
		hint("%s lets out a sound that isn't quite a word. That carried." % bitten_name, 3.0)
	else:
		hint("%s snarls into the dark. Anything out there heard that." % bitten_name, 3.0)


## Midnight, wherever they are.
func _midnight() -> void:
	_midnight_done = true
	_update_clock_label()
	if choice == "shed":
		_shed_sfx.stream = Sfx.get_stream("shriek")
		_shed_sfx.volume_db = 2.0
		_shed_sfx.play()
		hint("Midnight. From the yard, from inside the shed, a sound you don't want to remember.", 5.0)
		return
	if choice != "" or not _bitten_alive():
		return
	match phase:
		Phase.ATTIC:
			_turn_in_attic()
		Phase.ESCORT_SHED, Phase.ESCORT_PHARMACY:
			var at_pharm := phase == Phase.ESCORT_PHARMACY and bitten.global_position.distance_to(pharmacy_door) < 12.0
			_turn_outdoors("pharmacy_turned" if at_pharm else "turned")


func _turn_outdoors(c: String) -> void:
	shed_it.enabled = false
	pharm_it.enabled = false
	if not _bitten_alive():
		# The pack got there first.
		_resolve(c)
		_start_homeward("Get back to the attic house")
		return
	var pos := bitten.global_position
	bitten.queue_free()
	_resolve(c)
	turned = _spawn_turned(pos, false)
	turned.stun(3.0)
	turned.go_feral(false)
	hint("%s's head comes up. The eyes are black. RUN, then get under something." % bitten_name, 5.0)
	_start_homeward("Lose it. Then get back to the attic house")


func _turn_in_attic() -> void:
	phase = Phase.ATTIC_TURN
	var pos := bitten.global_position
	bitten.queue_free()
	_resolve("turned")
	turned = _spawn_turned(pos, true)
	turned.rise_time = 2.0
	lantern.light_energy = 0.25
	hint("Midnight. %s goes still. Then sits up, all at once, wrong." % bitten_name, 4.0)
	objective("Get to the hatch. Get out")
	hatch_it.enabled = true
	_sfx.stream = Sfx.get_stream("snarl")
	_sfx.volume_db = 0.0
	_sfx.pitch_scale = 1.0
	_sfx.play()
	# The others are nearer the hatch and they don't wait.
	await get_tree().create_timer(1.2).timeout
	for s in others:
		var sv := s as Survivor
		if is_instance_valid(sv) and not sv.dead:
			sv.visible = false
			sv.process_mode = Node.PROCESS_MODE_DISABLED
			sv.remove_from_group("prey")
			sv.global_position += Vector3.DOWN * 30.0
	if phase == Phase.ATTIC_TURN:
		hint("The others are already through the hatch. Go!", 3.0)


func _on_hatch(_src: Interactable) -> void:
	if phase != Phase.ATTIC_TURN or _busy or day_over or player.dead:
		return
	hatch_it.enabled = false
	_busy = true
	player.frozen = true
	await _fade(1.0, 0.35)
	if day_over:
		return
	var out := (front_door - (house["pos"] as Vector3))
	out.y = 0.0
	out = out.normalized()
	player.global_position = front_door + out * 1.0 + Vector3.UP * 0.1
	player.velocity = Vector3.ZERO
	if _snow:
		_snow.visible = true
	player.rotation.y = _yaw_facing(out)
	player.head.rotation.x = 0.0
	await _fade(0.0, 0.35)
	player.frozen = false
	_busy = false
	hint("Down the ladder, through the hall, out the front door into the snow. Behind you, it's coming down the ladder.", 4.5)
	_start_homeward("Lose it. Then get back to the attic house")
	await get_tree().create_timer(2.5).timeout
	if is_instance_valid(turned) and not day_over:
		turned.direct = false
		var map := get_world_3d().navigation_map
		turned.global_position = NavigationServer3D.map_get_closest_point(map, front_door) + Vector3.UP * 0.1
		turned.velocity = Vector3.ZERO
		turned.stun(0.6)
		turned.go_feral(false)
		hint("It comes out of the door after you.", 2.5)


func _spawn_turned(pos: Vector3, in_attic: bool) -> Day08Turned:
	var v := Day08Turned.new()
	v.direct = in_attic
	if in_attic:
		v.position = pos
		v.home = front_door
	else:
		var p := NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, pos)
		v.position = p + Vector3.UP * 0.1
		v.home = p
	add_child(v)
	v.started_hunt.connect(func(): hud.on_spotted())
	return v


# --------------------------------------------------------------- per frame

func day_process(delta: float) -> void:
	if phase != Phase.DONE:
		clock_min = minf(MIDNIGHT + 1.0, clock_min + delta / SECS_PER_MIN)
	turn = clampf((clock_min - CLOCK_START) / (MIDNIGHT - CLOCK_START), 0.0, 1.0)
	if _bitten_alive() and choice == "":
		bitten.turn = turn
		hud.set_meter("TURNING", turn)
	var tick := int(clock_min)
	if tick != _clock_tick:
		_clock_tick = tick
		_update_clock_label()
	if not _midnight_done and clock_min >= MIDNIGHT:
		_midnight()

	_update_talk(delta)
	_shed_sounds()
	if phase == Phase.HOMEWARD:
		_home_ready_t += delta


## Once they're locked in, the shed gets louder as midnight nears.
func _shed_sounds() -> void:
	if choice != "shed" or _midnight_done:
		return
	var knocks := int(turn * 12.0)
	if knocks > _shed_knocks:
		_shed_knocks = knocks
		_shed_sfx.stream = Sfx.get_stream("hit")
		_shed_sfx.pitch_scale = randf_range(0.5, 0.7)
		_shed_sfx.volume_db = lerpf(-6.0, 2.0, turn)
		_shed_sfx.play()
