extends DayBase
## Day 5 - Hush: the group hides in the attic of a house on Second Street while
## the pack searches the rooms below. Keep the GROUP NOISE meter down until the
## grey hour.

const NIGHT_LENGTH := 240.0          # seconds from pulling up the ladder to the grey hour
const LEAVE_TIMEOUT := 25.0          # max wait for the searchers to walk out
const WARN_AT := 0.7
const BREATH_TIME := 8.0
const BREATH_REFILL := 6.0
const GASP_NOISE := 0.4
const SCREAM_NOISE := 0.2
const LOOKUP_NOISE := 0.06
const NOISE_CROUCH := 0.015          # per second while moving
const NOISE_WALK := 0.06
const NOISE_SPRINT := 0.16
const NOISE_DECAY := 0.012           # per second while still (x3 holding breath)
const STEADY_MIN := 0.2              # how well survivors hold on by themselves (panic/s);
const STEADY_MAX := 0.235            # the shared panic rise near a vampire is 0.25/s
const COMFORT_TIME := 30.0
const COMFORT_CALM := 0.1

enum Phase { ARRIVE, CLIMBED, NIGHT, LEAVING, CAUGHT, DONE }

# House-local layout (facade at -X). Floor top FT, attic floor top AF.
const FT := 1.5
const CEIL := FT + 2.6               # underside of the attic floor
const AF := CEIL + 0.15
const HEADROOM := 2.0
const PA := 0.3                      # partition between front room and back rooms
const HX0 := 2.2
const HX1 := 3.0
const HZ0 := -0.1
const HZ1 := 0.7

const SURVIVOR_SPOTS := [
	Vector2(-3.2, 0.5), Vector2(-2.0, -0.5), Vector2(-0.8, 0.5), Vector2(0.3, -0.5),
	Vector2(3.45, -0.45), Vector2(-3.4, -0.5), Vector2(1.8, -0.55),
]

const WHISPERS := [
	"You whisper to %s: \"Breathe with me. In... and out.\"",
	"%s grips your sleeve and nods. The shaking slows.",
	"You lean close to %s: \"It can't see us. Not if we're still.\"",
	"You press a hand to %s's shoulder. Eyes shut. Quiet again.",
	"\"Count the boards, %s. Just count them.\" A slow nod.",
]

var phase := Phase.ARRIVE
var house: Dictionary
var root: Node3D
var d := 8.0
var w := 9.0
var hx := 2.6
var hz := 0.3
var wall_top := 5.0
var ridge := 6.25

var noise := 0.0
var breath := 1.0
var night_t := 0.0
var leave_t := 0.0
var _holding := false
var _froze_player := false
var _gasp_lock := false
var _warned := false
var _under_hint := false
var _light_hint := false
var _candle_lit := true
var _flick_t := 0.0
var _obj_tick := -1
var _events_done := {}
var _comfort := {}                   # Survivor -> seconds of comfort left
var _shake_hint := {}                # Survivor -> already warned this cycle
var _whisper_i := 0
var _steady := {}                    # Survivor -> own calm rate

var climb_it: Interactable
var pull_it: Interactable
var candle_it: Interactable
var candle_light: OmniLight3D
var candle_flame: MeshInstance3D
var hatch_pivot: Node3D
var hatch_body: Node3D
var ladder: Node3D
var _sfx: AudioStreamPlayer


func _init() -> void:
	day_number = 5
	day_title = "HUSH"
	spray_refills = Vector2i(0, 0)
	subtitle = "10 February. Second Street. The attic. Not a sound."
	use_snow = false
	vampire_spawns = [Vector3(-41.5, 0, -16), Vector3(-41.0, 0, 58), Vector3(-50, 0, -19)]
	briefing = """Marit knew the house: an old couple on Second Street who went south before the dark. Above the hallway there's a hatch and a fold-down ladder, and an attic nobody would think to look in.

Tonight they are going house to house. Not wandering. Searching, room by room, listening.

YOUR TASK
•  Climb into the attic and pull the ladder up after you.
•  Keep the group silent until the grey hour.

Every sound carries down through the boards. Crouch to move. Hold V to hold your breath and keep perfectly still, but not for long. When someone starts to break, get to them and press E. The candle is our only light; blow it out (E) if they come close.

If it gets too loud, they will tear the hatch open.

WASD move  ·  Ctrl/C crouch  ·  V hold breath  ·  E use / calm  ·  F torch  ·  X spray  ·  M map"""


# ------------------------------------------------------------------ setup

func setup_day() -> void:
	GameState.ensure_defaults(5)
	if GameState.survivors.is_empty():
		GameState.survivors.assign(["Ingrid", "Henrik", "Marit"])
	house = town.landmarks["ATTIC HOUSE"]
	d = house["d"]
	w = house["w"]
	hx = (HX0 + HX1) / 2.0
	hz = (HZ0 + HZ1) / 2.0
	wall_top = Town.FLOOR_Y + float(house["h"])
	ridge = maxf(AF + HEADROOM, wall_top + 0.6)
	_strip_town_roof()
	root = town.make_enterable(house)
	_remove_town_ceiling()
	_build_attic_floor()
	_build_roof()
	_build_rooms()
	_build_attic_props()
	_build_hatch_and_ladder()

	var p: Vector3 = house["pos"]
	map_marks.append({"pos": Vector2(p.x, p.z), "radius": 7.0, "label": "ATTIC"})
	player_start = root.to_global(Vector3(-2.6, FT + 0.05, 1.0))
	player_yaw = (house["yaw"] as float) - PI / 2.0

	climb_it = add_interactable(_g(hx + 0.5, FT + 1.0, hz), "E  -  climb into the attic", 1.2)
	climb_it.interacted.connect(_on_climb)
	pull_it = add_interactable(_g(hx, AF + 0.6, hz), "E  -  pull up the ladder", 1.1)
	pull_it.enabled = false
	pull_it.interacted.connect(_on_pull)


func after_setup() -> void:
	_sfx = AudioStreamPlayer.new()
	add_child(_sfx)
	var names: Array = GameState.survivors.duplicate()
	for i in names.size():
		var spot: Vector2 = SURVIVOR_SPOTS[i % SURVIVOR_SPOTS.size()]
		if i >= SURVIVOR_SPOTS.size():
			spot += Vector2(0.4, 0.0)
		var s := spawn_survivor(names[i], _g(spot.x, AF + 0.05, spot.y))
		s.rotation.y = randf() * TAU
		s.set_order(Survivor.Order.HOLD)
		s.hold_point = s.position
		s.screamed.connect(_on_scream)
		s.panic = randf_range(0.0, 0.25)
		var kid: bool = names[i] in ["Nora", "Eli", "Jonas"]
		_steady[s] = randf_range(STEADY_MIN, STEADY_MAX - (0.015 if kid else 0.0))
	objective("Get into the attic: the hatch is in the hallway ceiling")
	hud.set_meter("", 0.0)


func on_day_started() -> void:
	hint("The others are already up there. Find the hatch in the hallway.", 5.0)


# -------------------------------------------------------------- the house

## Local point in the house frame -> world.
func _g(x: float, y: float, z: float) -> Vector3:
	return root.to_global(Vector3(x, y, z)) if root else (house["root"] as Node3D).to_global(Vector3(x, y, z))


func _prop(size: Vector3, pos: Vector3, mat: Material, collide := true, fade := 30.0) -> Node3D:
	return town._box_m(root, size, pos, mat, collide, fade)


func _slab(x0: float, x1: float, z0: float, z1: float, y0: float, y1: float, mat: Material, collide := true) -> Node3D:
	return town._box_m(root, Vector3(x1 - x0, y1 - y0, z1 - z0), Vector3((x0 + x1) / 2.0, (y0 + y1) / 2.0, (z0 + z1) / 2.0), mat, collide)


## The town's gable roof is replaced by our own lower one with a real attic.
func _strip_town_roof() -> void:
	var hroot: Node3D = house["root"]
	for c in hroot.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh is PrismMesh:
			c.queue_free()
		elif c is Node3D and not (c is StaticBody3D) and not (c is Area3D) and (c as Node3D).position.y > wall_top + 0.2:
			c.queue_free()          # chimney and its snow cap


func _remove_town_ceiling() -> void:
	var y := Town.FLOOR_Y + float(house["h"]) - 0.075
	for c in root.get_children():
		if c is StaticBody3D and absf((c as Node3D).position.y - y) < 0.01 and absf((c as Node3D).position.x) < 0.01:
			c.queue_free()


func _build_attic_floor() -> void:
	var ix := d / 2.0 - 0.15
	var iz := w / 2.0 - 0.15
	var boards := Mats.flat(Color(0.22, 0.17, 0.12), 0.9)
	_slab(-ix, HX0, -iz, iz, CEIL, AF, boards)
	_slab(HX1, ix, -iz, iz, CEIL, AF, boards)
	_slab(HX0, HX1, -iz, HZ0, CEIL, AF, boards)
	_slab(HX0, HX1, HZ1, iz, CEIL, AF, boards)
	# Joists showing on the attic floor (low, visual only).
	var joist := Mats.flat(Color(0.17, 0.12, 0.08), 0.95)
	var n := int(d / 0.9)
	for i in n:
		var x := -ix + 0.3 + i * (2.0 * ix - 0.6) / float(n - 1)
		if x > HX0 - 0.1 and x < HX1 + 0.1:
			continue
		_prop(Vector3(0.08, 0.04, 2.0 * iz), Vector3(x, AF + 0.02, 0), joist, false, 25.0)


func _build_roof() -> void:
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
		# Rafters under the boards.
		var n := int(d / 0.9)
		for i in n:
			var x := -d / 2.0 + 0.4 + i * (d - 0.8) / float(n - 1)
			var r := town._box_m(root, Vector3(0.08, 0.12, len_s - 0.5), c - nrm * (th / 2.0 + 0.06) - Vector3(0, 0, s * 0.25) * cos(a), under, false, 30.0)
			r.position.x = x
			r.rotation.x = s * a
	town._box_m(root, Vector3(d + 0.6, 0.1, 0.36), Vector3(0, ridge + th + 0.02, 0), snow, false)
	# Gable ends; the front one (facing the street) has a small round vent.
	var siding: Material = house["siding"]
	for gs in [-1.0, 1.0]:
		var comb := CSGCombiner3D.new()
		comb.use_collision = true
		comb.position = Vector3(gs * (d / 2.0 - 0.075), wall_top + rise / 2.0, 0)
		root.add_child(comb)
		var tri := CSGMesh3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(w, rise + 0.02, 0.15)
		tri.mesh = pm
		tri.material = siding
		tri.rotation.y = PI / 2.0
		comb.add_child(tri)
		if gs < 0.0:
			var hole := CSGCylinder3D.new()
			hole.operation = CSGShape3D.OPERATION_SUBTRACTION
			hole.radius = 0.21
			hole.height = 0.6
			hole.sides = 20
			hole.rotation.z = PI / 2.0
			hole.position = Vector3(0, -rise / 2.0 + 0.45, 0)
			hole.material = Mats.flat(Color(0.18, 0.14, 0.1))
			comb.add_child(hole)
	# The vent: smeared glass (blocks sight and bodies) in a round frame.
	var vent_y := wall_top + 0.45
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.25, 0.3, 0.38, 0.28)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.2
	town._box_m(root, Vector3(0.02, 0.4, 0.4), Vector3(-d / 2.0 + 0.075, vent_y, 0), glass, true)
	for side in [-1.0, 1.0]:
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.2
		tm.outer_radius = 0.27
		ring.mesh = tm
		ring.material_override = house["trim"]
		ring.rotation.z = PI / 2.0
		ring.position = Vector3(-d / 2.0 + 0.075 + side * 0.08, vent_y, 0)
		ring.visibility_range_end = 50.0
		root.add_child(ring)


func _build_rooms() -> void:
	var ix := d / 2.0 - 0.15
	var iz := w / 2.0 - 0.15
	var paper := Mats.flat(Color(0.3, 0.32, 0.26), 0.9)
	var door_h := FT + 2.05
	# Partition A (front room | back rooms), opening into the hallway.
	_slab(PA - 0.05, PA + 0.05, -iz, -0.35, FT, CEIL, paper)
	_slab(PA - 0.05, PA + 0.05, 0.95, iz, FT, CEIL, paper)
	_slab(PA - 0.05, PA + 0.05, -0.35, 0.95, door_h, CEIL, paper)
	# Partition B (hallway | bedroom), door at x 2.6..3.5.
	_slab(PA + 0.05, 2.6, -0.5, -0.4, FT, CEIL, paper)
	_slab(3.5, ix, -0.5, -0.4, FT, CEIL, paper)
	_slab(2.6, 3.5, -0.5, -0.4, door_h, CEIL, paper)
	# Partition C (hallway | storeroom), door at x 1.0..1.8.
	_slab(PA + 0.05, 1.0, 1.0, 1.1, FT, CEIL, paper)
	_slab(1.8, ix, 1.0, 1.1, FT, CEIL, paper)
	_slab(1.0, 1.8, 1.0, 1.1, door_h, CEIL, paper)

	var wood := Mats.flat(Color(0.25, 0.17, 0.1), 0.85)
	var dark := Mats.flat(Color(0.12, 0.09, 0.07), 0.9)
	var fabric := Mats.flat(Color(0.28, 0.16, 0.12), 1.0)
	var iron := Mats.flat(Color(0.06, 0.06, 0.065), 0.6, 0.5)
	var rug := Mats.flat(Color(0.3, 0.12, 0.1), 1.0)
	# Front room: couch, low table, dining table and chairs, stove, shelf.
	_prop(Vector3(2.2, 0.45, 0.85), Vector3(-2.2, FT + 0.225, -4.15), fabric)
	_prop(Vector3(2.2, 0.55, 0.2), Vector3(-2.2, FT + 0.72, -4.55), fabric)
	for s in [-1.0, 1.0]:
		_prop(Vector3(0.2, 0.65, 0.85), Vector3(-2.2 + s * 1.1, FT + 0.32, -4.15), fabric)
	_prop(Vector3(1.0, 0.4, 0.55), Vector3(-2.2, FT + 0.2, -3.1), wood)
	_prop(Vector3(2.6, 0.02, 1.8), Vector3(-2.0, FT + 0.01, -2.9), rug, false)
	_prop(Vector3(1.4, 0.06, 0.9), Vector3(-1.5, FT + 0.75, 1.3), wood)
	for lx in [-0.65, 0.65]:
		for lz in [-0.38, 0.38]:
			_prop(Vector3(0.06, 0.72, 0.06), Vector3(-1.5 + lx, FT + 0.36, 1.3 + lz), wood, false)
	for cz in [0.45, 2.15]:
		_prop(Vector3(0.45, 0.45, 0.45), Vector3(-1.5, FT + 0.225, cz), wood)
		_prop(Vector3(0.45, 0.5, 0.06), Vector3(-1.5, FT + 0.7, cz + (0.2 if cz > 1.3 else -0.2)), wood, false)
	_prop(Vector3(0.7, 0.8, 0.6), Vector3(-0.3, FT + 0.4, -3.7), iron)
	_prop(Vector3(0.18, ridge + 1.0 - (FT + 0.8), 0.18), Vector3(-0.3, (FT + 0.8 + ridge + 1.0) / 2.0, -3.7), iron)
	_prop(Vector3(0.35, 1.6, 1.2), Vector3(-ix + 0.2, FT + 0.8, -1.4), dark)
	_prop(Vector3(0.6, 0.02, 0.9), Vector3(-3.5, FT + 0.01, house["dz"]), rug, false)
	# Hallway runner, coat hooks.
	_prop(Vector3(3.2, 0.02, 0.8), Vector3(2.1, FT + 0.01, hz), Mats.flat(Color(0.2, 0.18, 0.12), 1.0), false)
	_prop(Vector3(0.5, 0.9, 0.12), Vector3(1.2, FT + 1.4, 0.93), Mats.flat(Color(0.12, 0.14, 0.18), 1.0), false)
	# Bedroom: bed, headboard, dresser.
	_prop(Vector3(2.0, 0.5, 1.3), Vector3(2.4, FT + 0.25, -3.6), Mats.flat(Color(0.5, 0.48, 0.42), 1.0))
	_prop(Vector3(0.1, 1.0, 1.3), Vector3(ix - 0.05, FT + 0.5, -3.6), wood)
	_prop(Vector3(0.5, 1.0, 1.1), Vector3(0.65, FT + 0.5, -2.2), wood)
	# Storeroom: shelves and boxes.
	_prop(Vector3(2.4, 1.8, 0.4), Vector3(2.4, FT + 0.9, w / 2.0 - 0.4), dark)
	_prop(Vector3(0.6, 0.5, 0.6), Vector3(1.0, FT + 0.25, 3.3), Mats.flat(Color(0.4, 0.3, 0.18)))
	_prop(Vector3(0.5, 0.4, 0.5), Vector3(3.3, FT + 0.2, 2.0), Mats.flat(Color(0.36, 0.27, 0.16)))
	# Grey window light in the front room.
	add_light(_g(-ix + 0.6, FT + 1.6, -1.0), Color(0.5, 0.6, 0.85), 0.35, 4.5)


func _build_attic_props() -> void:
	var ix := d / 2.0 - 0.15
	var iz := w / 2.0 - 0.15
	var batt := Mats.flat(Color(0.62, 0.5, 0.35), 1.0)
	var batt2 := Mats.flat(Color(0.55, 0.42, 0.33), 1.0)
	var card := Mats.flat(Color(0.4, 0.3, 0.18), 0.95)
	var rng := RandomNumberGenerator.new()
	rng.seed = 505
	# Insulation batts under the low eaves.
	for s in [-1.0, 1.0]:
		var x := -ix + 0.4
		while x < ix - 0.4:
			var z: float = s * rng.randf_range(2.5, iz - 0.9)
			_prop(Vector3(0.55, 0.14, rng.randf_range(1.2, 1.8)), Vector3(x, AF + 0.07, z), batt if rng.randf() < 0.5 else batt2, false, 25.0)
			x += rng.randf_range(0.6, 0.9)
	# Boxes, an old trunk, a crate with the candle.
	for b in [[Vector3(0.6, 0.45, 0.5), Vector2(-2.8, 2.2)], [Vector3(0.5, 0.35, 0.5), Vector2(-2.6, 2.75)],
			[Vector3(0.55, 0.4, 0.55), Vector2(1.3, -2.3)], [Vector3(0.45, 0.3, 0.45), Vector2(1.9, -2.6)],
			[Vector3(0.6, 0.5, 0.6), Vector2(3.3, 2.0)], [Vector3(0.4, 0.3, 0.4), Vector2(-0.2, 2.5)]]:
		var sz: Vector3 = b[0]
		var p: Vector2 = b[1]
		_prop(sz, Vector3(p.x, AF + sz.y / 2.0, p.y), card)
	_prop(Vector3(1.0, 0.5, 0.55), Vector3(-3.2, AF + 0.25, -2.4), Mats.flat(Color(0.2, 0.12, 0.07), 0.8))
	_prop(Vector3(1.04, 0.06, 0.59), Vector3(-3.2, AF + 0.5, -2.4), Mats.flat(Color(0.35, 0.3, 0.2), 0.4, 0.6), false)
	_prop(Vector3(0.45, 0.4, 0.45), Vector3(-1.4, AF + 0.2, -1.7), card)
	# The candle.
	var cpos := Vector3(-1.4, AF + 0.4, -1.7)
	var stick := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.025
	cm.bottom_radius = 0.025
	cm.height = 0.12
	stick.mesh = cm
	stick.material_override = Mats.flat(Color(0.85, 0.8, 0.7), 0.6)
	stick.position = cpos + Vector3(0, 0.06, 0)
	root.add_child(stick)
	candle_flame = MeshInstance3D.new()
	var fm := SphereMesh.new()
	fm.radius = 0.012
	fm.height = 0.04
	candle_flame.mesh = fm
	candle_flame.material_override = Mats.glow(Color(1.0, 0.7, 0.3), 3.0)
	candle_flame.position = cpos + Vector3(0, 0.14, 0)
	root.add_child(candle_flame)
	candle_light = add_light(_g(cpos.x, cpos.y + 0.25, cpos.z), Color(1.0, 0.62, 0.3), 0.9, 5.5)
	candle_light.shadow_enabled = true
	candle_it = add_interactable(_g(cpos.x, cpos.y, cpos.z), "E  -  blow out the candle", 0.8)
	candle_it.interacted.connect(_on_candle)


func _build_hatch_and_ladder() -> void:
	var wood := Mats.flat(Color(0.3, 0.22, 0.14), 0.85)
	# Frame around the opening, seen from below.
	var trim: Material = Mats.flat(Color(0.36, 0.3, 0.22), 0.8)
	_prop(Vector3(HX1 - HX0 + 0.12, 0.04, 0.06), Vector3(hx, CEIL - 0.02, HZ0 - 0.03), trim, false)
	_prop(Vector3(HX1 - HX0 + 0.12, 0.04, 0.06), Vector3(hx, CEIL - 0.02, HZ1 + 0.03), trim, false)
	# Hatch door on a hinge at HX0; hangs open until the ladder is pulled up.
	hatch_pivot = Node3D.new()
	hatch_pivot.position = Vector3(HX0, CEIL, hz)
	root.add_child(hatch_pivot)
	town._box_m(hatch_pivot, Vector3(HX1 - HX0 - 0.02, 0.06, HZ1 - HZ0 - 0.02), Vector3((HX1 - HX0) / 2.0, 0.08, 0), wood, false)
	town._box_m(hatch_pivot, Vector3(0.12, 0.04, 0.03), Vector3(HX1 - HX0 - 0.15, 0.03, 0), Mats.flat(Color(0.5, 0.45, 0.35)), false)
	hatch_pivot.rotation.z = -PI / 2.0
	# Fold-down ladder from the opening to the hallway floor.
	ladder = Node3D.new()
	var top := Vector3(HX0 + 0.2, CEIL + 0.05, hz)
	var bottom := Vector3(HX1 + 0.75, FT, hz)
	var along := top - bottom
	ladder.position = (top + bottom) / 2.0
	ladder.rotation.z = atan2(-along.x, along.y)
	root.add_child(ladder)
	var length := along.length()
	for zz in [-0.22, 0.22]:
		town._box_m(ladder, Vector3(0.05, length, 0.05), Vector3(0, 0, zz), wood, false)
	var rungs := int(length / 0.3)
	for i in rungs:
		town._box_m(ladder, Vector3(0.04, 0.03, 0.44), Vector3(0, -length / 2.0 + 0.2 + i * 0.3, 0), wood, false)


# ---------------------------------------------------------------- actions

func _on_climb(_src: Interactable) -> void:
	if phase != Phase.ARRIVE and phase != Phase.CLIMBED:
		return
	player.global_position = _g(1.3, AF + 0.05, hz)
	player.velocity = Vector3.ZERO
	player.rotation.y = (house["yaw"] as float) - PI / 2.0
	player.head.rotation.x = -0.15
	phase = Phase.CLIMBED
	pull_it.enabled = true
	objective("Pull the ladder up behind you")
	hint("Faces in the candlelight. Nobody speaks.", 3.5)


func _on_pull(_src: Interactable) -> void:
	if phase != Phase.CLIMBED:
		return
	# Only from up here.
	if player.global_position.y < _g(0, AF - 0.3, 0).y:
		return
	pull_it.enabled = false
	climb_it.enabled = false
	ladder.visible = false
	var t := create_tween()
	t.tween_property(hatch_pivot, "rotation:z", 0.0, 0.6).set_trans(Tween.TRANS_QUAD)
	hatch_body = _slab(HX0, HX1, HZ0, HZ1, CEIL, AF, Mats.flat(Color(0, 0, 0)), true)
	(hatch_body.get_child(1) as MeshInstance3D).visible = false
	phase = Phase.NIGHT
	night_t = 0.0
	hint("The hatch settles shut. Torch off. Crouch if you must move at all.", 5.0)


func _on_candle(_src: Interactable) -> void:
	_candle_lit = not _candle_lit
	candle_light.visible = _candle_lit
	candle_flame.visible = _candle_lit
	candle_it.prompt_text = "E  -  blow out the candle" if _candle_lit else "E  -  light the candle"
	hint("You pinch out the flame." if not _candle_lit else "A match, cupped low. The flame catches.", 2.5)


func _on_scream(s: Survivor) -> void:
	if phase != Phase.NIGHT:
		return
	noise += SCREAM_NOISE
	hint("%s cries out!" % s.survivor_name, 3.0)


func _on_looked_up(_v: Day05Searcher) -> void:
	if phase != Phase.NIGHT:
		return
	if _light_on():
		noise += LOOKUP_NOISE
		if not _light_hint:
			_light_hint = true
			hint("It's looking up. Light is leaking through the boards.", 4.0)


func _on_scraped(_v: Day05Searcher) -> void:
	if phase != Phase.NIGHT or hatch_pivot == null:
		return
	var t := create_tween()
	for i in 4:
		t.tween_property(hatch_pivot, "rotation:z", -0.04 if i % 2 == 0 else 0.0, 0.08)
	for s in alive_survivors():
		(s as Survivor).panic += 0.12


func _light_on() -> bool:
	return _candle_lit or player.flashlight_on


# ------------------------------------------------------------- searchers

func _p(x: float, z: float) -> Vector3:
	return Vector3(x, FT, z)


func _spawn_searcher(script: Array, room: String) -> Day05Searcher:
	var v := Day05Searcher.new()
	v.frame = root
	v.position = _g(-9.0, 0.0, house["dz"])
	v.home = v.position
	v.commands = _entry() + script
	v.set_meta("room", room)
	v.set_meta("want_hatch", false)
	add_child(v)
	v.looked_up.connect(_on_looked_up)
	v.scraped.connect(_on_scraped)
	return v


func _entry() -> Array:
	var dz: float = house["dz"]
	return [["go", Vector3(-6.0, 0.0, dz)], ["go", Vector3(-5.1, 0.8, dz)], ["go", Vector3(-4.6, 1.2, dz)],
		["go", _p(-3.4, dz)], ["wait", 1.5]]


func _exit() -> Array:
	var dz: float = house["dz"]
	return [["go", _p(-3.4, dz)], ["go", Vector3(-4.6, 1.2, dz)], ["go", Vector3(-5.1, 0.8, dz)],
		["go", Vector3(-6.0, 0.0, dz)], ["go", Vector3(-10.0, 0.0, dz + 5.0)], ["leave"]]


func _route(from: String, to: String) -> Array:
	if from == to:
		return []
	if from != "hall" and to != "hall":
		return _route(from, "hall") + _route("hall", to)
	var r: Array = []
	match from + ">" + to:
		"front>hall": r = [["go", _p(-0.4, hz)], ["go", _p(0.9, hz)]]
		"hall>front": r = [["go", _p(0.9, hz)], ["go", _p(-0.4, hz)], ["go", _p(-1.2, -0.6)]]
		"hall>bed": r = [["go", _p(3.05, hz)], ["go", _p(3.05, -1.1)], ["go", _p(2.2, -2.3)]]
		"bed>hall": r = [["go", _p(3.05, -1.1)], ["go", _p(3.05, hz)]]
		"hall>store": r = [["go", _p(1.4, hz)], ["go", _p(1.4, 1.7)], ["go", _p(2.4, 2.9)]]
		"store>hall": r = [["go", _p(1.4, 1.7)], ["go", _p(1.4, hz)]]
	return r


func _hatch_visit(sniff1: float, scrape: float, sniff2: float) -> Array:
	var r: Array = [["go", _p(hx, hz)], ["sniff", sniff1]]
	if scrape > 0.0:
		r.append(["scrape", scrape])
	if sniff2 > 0.0:
		r.append(["sniff", sniff2])
	return r


func _room_points(room: String) -> Array:
	match room:
		"front": return [_p(-2.2, -2.6), _p(-0.9, -3.0), _p(-1.2, 0.0), _p(-3.2, -1.0), _p(-2.6, 2.9)]
		"bed": return [_p(2.0, -2.4), _p(1.2, -3.6), _p(3.3, -2.2)]
		"store": return [_p(2.4, 2.9), _p(1.0, 2.3)]
	return [_p(0.9, hz), _p(3.4, hz)]


func _wander(v: Day05Searcher) -> void:
	var room: String = v.get_meta("room")
	var cmds: Array = []
	if v.get_meta("want_hatch"):
		v.set_meta("want_hatch", false)
		cmds = _route(room, "hall") + _hatch_visit(4.0, 4.0, 3.0)
		room = "hall"
	else:
		var next := room
		match room:
			"front": next = "hall" if randf() < 0.6 else "front"
			"hall": next = ["bed", "store", "front"][randi() % 3]
			_: next = "hall"
		if room == "hall" and randf() < 0.4:
			cmds += _hatch_visit(randf_range(3.0, 6.0), 0.0, 0.0)
		cmds += _route(room, next)
		if next != "hall":
			var pts := _room_points(next)
			var pick: Vector3 = pts[randi() % pts.size()]
			cmds += [["go", pick], ["wait", randf_range(2.0, 5.0)]]
		else:
			cmds += [["go", _p(3.4, hz)], ["wait", randf_range(1.5, 3.0)]]
		room = next
	v.set_meta("room", room)
	v.commands = cmds


func _searchers() -> Array:
	return vampires().filter(func(x): return x is Day05Searcher)


func _run_timeline() -> void:
	if night_t > 8.0 and not _events_done.has("a"):
		_events_done["a"] = true
		_spawn_searcher([["go", _p(-2.2, -2.6)], ["wait", 2.5], ["go", _p(-0.9, -3.0)], ["sniff", 2.0],
			["go", _p(-1.2, 0.0)], ["wait", 2.0], ["go", _p(-3.2, -1.0)], ["wait", 3.0]]
			+ _route("front", "hall") + _hatch_visit(6.0, 0.0, 0.0) + [["go", _p(3.4, hz)], ["wait", 1.5]]
			+ _route("hall", "bed") + [["wait", 4.0]] + _route("bed", "hall") + [["go", _p(hx, hz)], ["wait", 2.0]], "hall")
		hint("Boards creak on the porch. Then the door.", 4.0)
	if night_t > 65.0 and not _events_done.has("b"):
		_events_done["b"] = true
		_spawn_searcher(_route("front", "hall") + _hatch_visit(3.0, 6.0, 3.0) + _route("hall", "store") + [["wait", 4.0]], "store")
	if night_t > 125.0 and not _events_done.has("c"):
		_events_done["c"] = true
		_spawn_searcher([["go", _p(-1.2, 0.0)], ["wait", 2.0], ["go", _p(-3.2, -1.0)], ["wait", 2.0]]
			+ _route("front", "hall") + _route("hall", "bed") + [["wait", 3.0]] + _route("bed", "hall") + _hatch_visit(9.0, 0.0, 0.0), "hall")
		hint("A third set of footsteps.", 3.0)
	if night_t > 185.0 and not _events_done.has("d"):
		_events_done["d"] = true
		var s := _searchers()
		if not s.is_empty():
			(s[0] as Day05Searcher).set_meta("want_hatch", true)


func _begin_leaving() -> void:
	phase = Phase.LEAVING
	leave_t = 0.0
	hud.set_meter("", 0.0)
	objective("Don't move. Let them go")
	hint("The grey hour. Still dark, but quieter. The footsteps turn toward the door.", 6.0)
	for v in _searchers():
		var sv := v as Day05Searcher
		var rest: Array = []
		for c in sv.commands:
			if c[0] == "go":
				rest.append(c)
		sv.commands = rest + _route(sv.get_meta("room"), "front") + _exit()


func _tear_open() -> void:
	phase = Phase.CAUGHT
	hud.set_meter("GROUP NOISE", 1.0)
	var s := _searchers()
	var v: Day05Searcher = s[0] if not s.is_empty() else _spawn_searcher([], "hall")
	v.global_position = _g(hx, FT, hz)
	v.commands = [["scrape", 3.0]]
	v.state = Vampire.State.HUNT
	v._say(["shriek"], 8.0)
	if hatch_body:
		hatch_body.queue_free()
		hatch_body = null
	var t := create_tween()
	t.tween_property(hatch_pivot, "rotation:z", -PI / 2.0, 0.25).set_trans(Tween.TRANS_BACK)
	_sfx.stream = Sfx.get_stream("hit")
	_sfx.volume_db = 2.0
	_sfx.play()
	hud.on_spotted()
	hint("The hatch bursts open beneath you.", 3.0)
	await get_tree().create_timer(1.4).timeout
	fail_day("They found the attic.")


# --------------------------------------------------------------- per frame

func day_process(delta: float) -> void:
	_update_candle(delta)
	_update_breath(delta)
	_update_calm_prompt()
	match phase:
		Phase.NIGHT:
			_night(delta)
		Phase.LEAVING:
			leave_t += delta
			if _searchers().is_empty() or leave_t > LEAVE_TIMEOUT:
				phase = Phase.DONE
				GameState.flags["attic_safehouse"] = true
				var n := alive_survivors().size()
				complete_day("The grey hour came and they left the way they came in. The attic held, all %d of you breathing." % (n + 1))


func _night(delta: float) -> void:
	night_t += delta
	_run_timeline()
	for v in _searchers():
		var sv := v as Day05Searcher
		var lp := root.to_local(sv.global_position)
		sv.inside = absf(lp.x) < d / 2.0 and absf(lp.z) < w / 2.0 and lp.y > FT - 0.2
		if sv.commands.is_empty():
			_wander(sv)

	var any_inside := false
	var under := false
	var in_attic := player.global_position.y > _g(0, AF - 0.3, 0).y
	for v in _searchers():
		var sv := v as Day05Searcher
		if sv.inside:
			any_inside = true
			var dx := Vector2(sv.global_position.x - player.global_position.x, sv.global_position.z - player.global_position.z).length()
			if dx < 2.5 and in_attic:
				under = true
	if under and not _under_hint:
		_under_hint = true
		hint("Something is right under you. Hold V.", 5.0)

	# Noise in.
	var hs := Vector2(player.velocity.x, player.velocity.z).length()
	var moving := hs > 0.5 and not player.frozen
	if moving:
		var r := NOISE_WALK
		if player.crouching:
			r = NOISE_CROUCH
		elif player.sprinting:
			r = NOISE_SPRINT
		noise += r * delta * (1.0 if any_inside else 0.45)
	for s in alive_survivors():
		var sv := s as Survivor
		if sv.panic > 0.6:
			noise += 0.012 * delta
	if _light_on() and any_inside:
		noise += 0.004 * delta
	# Noise out.
	if not moving:
		noise -= NOISE_DECAY * delta * (3.0 if _holding else 1.0)
	noise = clampf(noise, 0.0, 1.0)

	_update_survivors(delta)

	if noise >= WARN_AT and not _warned:
		_warned = true
		hint("The boards are giving you away. One more sound and they'll know.", 5.0)
		var best: Day05Searcher = null
		for v in _searchers():
			if (v as Day05Searcher).inside:
				best = v
		if best:
			best.set_meta("want_hatch", true)
	elif noise < 0.5:
		_warned = false

	if not _holding:
		hud.set_meter("GROUP NOISE", noise)
	var left := int(ceil(NIGHT_LENGTH - night_t))
	if left != _obj_tick:
		_obj_tick = left
		objective("Stay silent until the grey hour  -  %d:%02d" % [maxi(left, 0) / 60, maxi(left, 0) % 60])

	if noise >= 1.0:
		_tear_open()
	elif night_t >= NIGHT_LENGTH:
		_begin_leaving()


func _update_survivors(delta: float) -> void:
	for s in alive_survivors():
		var sv := s as Survivor
		var c: float = _comfort.get(sv, 0.0)
		_comfort[sv] = maxf(0.0, c - delta)
		sv.panic = maxf(0.0, sv.panic - delta * (float(_steady.get(sv, STEADY_MIN)) + (COMFORT_CALM if c > 0.0 else 0.0)))
		if sv.panic > 0.65 and not _shake_hint.get(sv, false):
			_shake_hint[sv] = true
			hint("%s is starting to shake. Get to them (E)." % sv.survivor_name, 4.0)
		elif sv.panic < 0.4:
			_shake_hint[sv] = false


func _update_breath(delta: float) -> void:
	var want := Input.is_action_pressed("breath") and not day_over and not player.dead
	if not want:
		_gasp_lock = false
	var hold := want and not _gasp_lock and breath > 0.0
	if hold:
		breath = maxf(0.0, breath - delta / BREATH_TIME)
		if breath <= 0.0:
			hold = false
			_gasp_lock = true
			_sfx.stream = Sfx.get_stream("day05_gasp")
			_sfx.volume_db = 0.0
			_sfx.play()
			if phase == Phase.NIGHT:
				noise = minf(1.0, noise + GASP_NOISE)
			hint("You gasp for air!", 3.0)
	else:
		breath = minf(1.0, breath + delta / BREATH_REFILL)
	_holding = hold
	if hold and not _froze_player:
		_froze_player = true
		player.frozen = true
	elif not hold and _froze_player:
		_froze_player = false
		if not day_over:
			player.frozen = false
	if hold:
		hud.set_meter("BREATH", breath)
		if phase == Phase.NIGHT:
			hud.show_hint("Holding your breath  ·  group noise %d%%" % int(noise * 100.0), 0.3)


func _update_calm_prompt() -> void:
	var target := _calm_target()
	if target and phase != Phase.DONE:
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


func _update_candle(delta: float) -> void:
	if not _candle_lit:
		return
	_flick_t -= delta
	if _flick_t <= 0.0:
		_flick_t = randf_range(0.05, 0.15)
		candle_light.light_energy = 0.8 + randf_range(-0.12, 0.12)
