extends DayBase
## Day 6 - Cold: the attic stove is out. Hand-pump two jerrycans of heating fuel
## at the GAS station and carry them home to the attic house one at a time,
## before the attic's warmth runs out. Introduces heavy carrying (Carry) and the
## supply countdown (GameState.daily_upkeep runs in complete_day).
## Optional: break into the gas-station kiosk for tinned food.

const WARMTH_TIME := 270.0           # seconds of warmth left in the attic at the start
const FIRST_CAN_BONUS := 60.0        # the first can lets them light the stove low
const CANS := 2
const PUMP_TIME := 5.0
const PUMP_NOISE := 13.0             # hand pump: metal squeal every 0.5 s
const KIOSK_TIME := 3.0
const KIOSK_NOISE := 8.0
const KIOSK_FOOD := 3
const REACH_PUMPS := 7.0
const RECEIVER_PREFS := ["Henrik", "Ruiz", "Marit", "Jonas", "Ingrid"]

var gas: Dictionary
var attic_info: Dictionary
var attic_root: Node3D
var carry: Carry
var receiver: Survivor
var receiver_name := ""
var hand_it: Interactable
var kiosk_it: Interactable
var kiosk_shutter: Node3D
var pump_its: Array[Interactable] = []
var empty_cans: Array[Node3D] = []
var can_spots: Array[Vector3] = []
var pumped: Array[bool] = []

var filled := 0
var delivered := 0
var warmth := WARMTH_TIME
var warmth_max := WARMTH_TIME
var _running := false
var _reached_pumps := false
var _kiosk_taken := false
var _obj_key := ""
var _warned := {}
var _hands_hint := false
var _last_leg_hint := false


func _init() -> void:
	day_number = 6
	day_title = "COLD"
	subtitle = "11 February. The stove went out in the night."
	briefing = """Sometime after midnight the attic stove coughed and died. The paraffin is gone. Up there the breath comes out white now, and Ruiz has everyone sharing blankets and counting fingers.

The GAS station across Front Street still has fuel in the tanks. The power's out, but the old pumps have a hand crank.

YOUR TASK
•  Get to the pumps at the GAS station.
•  Hand-pump two jerrycans of heating fuel. The crank squeals; anything close will hear it.
•  Carry them home to the ATTIC HOUSE, one at a time, before the attic goes cold.
•  Optional: the kiosk behind the pumps may still have tins on the shelves.

A full can is heavy. You can't run with it, and every step is louder. G puts it down; E picks it up again.

WASD move  ·  Ctrl/C crouch  ·  F torch  ·  E use  ·  G put down  ·  X spray  ·  M map"""
	map_legend = "places to go"
	dressing_corpses = Vector2i(1, 4)
	# Patrols near the route but not on top of the pumps; one more comes later.
	vampire_spawns = [
		Vector3(24, 0, 42), Vector3(-14, 0, 42), Vector3(3, 0, 6), Vector3(31, 0, 8),
		Vector3(-41, 0, -6), Vector3(0, 0, -40),
	]


# ---------------------------------------------------------------- setup

func setup_day() -> void:
	GameState.ensure_defaults(day_number)
	gas = town.landmarks["GAS"]
	attic_info = town.landmarks["ATTIC HOUSE"]
	attic_root = town.make_enterable(attic_info)
	_build_attic_interior()
	_build_pump_cans()
	_build_kiosk()

	var yaw: float = attic_info.get("yaw", 0.0)
	player_start = _a(-1.6, 0.05, 0.6)
	player_yaw = yaw + PI / 2.0          # facing the front door

	var gp: Vector3 = gas["pumps"]
	var ap: Vector3 = attic_info["pos"]
	map_marks.append({"pos": Vector2(gp.x, gp.z), "radius": 7.0, "label": "FUEL"})
	map_marks.append({"pos": Vector2(ap.x, ap.z), "radius": 6.0, "label": "ATTIC"})


func after_setup() -> void:
	carry = Carry.new()
	add_child(carry)
	carry.setup(player)
	carry.picked_up.connect(_on_can_picked_up)
	carry.dropped.connect(_on_can_dropped)

	# One of the group waits at the foot of the ladder to haul the cans up;
	# the rest stay huddled in the attic.
	for n in RECEIVER_PREFS:
		if GameState.survivors.has(n):
			receiver_name = n
			break
	if receiver_name == "" and not GameState.survivors.is_empty():
		receiver_name = GameState.survivors[0]
	if receiver_name != "":
		var spot := _a(-0.6, 0.05, -2.5)
		receiver = spawn_survivor(receiver_name, spot)
		receiver.set_order(Survivor.Order.HOLD)
		receiver.hold_point = spot
		receiver.panic_rate = 0.05
		receiver.rotation.y = (attic_info.get("yaw", 0.0) as float) + PI / 2.0
	hand_it.prompt_text = "E  -  hand the can up to %s" % receiver_name if receiver_name != "" else "E  -  haul the can up the ladder"
	_update_objective(true)
	hud.set_meter("ATTIC WARMTH", 1.0)


func on_day_started() -> void:
	_running = true
	hint("Torch off out there. The GAS station is across Front Street (M for the map).", 6.0)


## Local point in the attic house's frame -> world. y is above the floor top.
func _a(x: float, y: float, z: float) -> Vector3:
	return attic_root.to_global(Vector3(x, Town.FLOOR_Y + 0.3 + y, z))


func _build_attic_interior() -> void:
	var d: float = attic_info["d"]
	var w: float = attic_info["w"]
	var h: float = attic_info["h"]
	var fy := Town.FLOOR_Y
	var floor_top := fy + 0.3
	var ceil_y := fy + h - 0.15
	var r := attic_root
	var wood := Mats.flat(Color(0.16, 0.12, 0.09), 0.9)
	var trim := Mats.flat(Color(0.3, 0.26, 0.2), 0.85)
	var dark := Mats.flat(Color(0.02, 0.02, 0.025), 1.0)
	var iron := Mats.flat(Color(0.07, 0.07, 0.075), 0.6, 0.5)
	# Ceiling hatch with a faint glow from the attic, the ladder down to the floor.
	var hx := d * 0.18
	var hz := -w * 0.15
	town._box_m(r, Vector3(1.1, 0.02, 0.8), Vector3(hx, ceil_y - 0.01, hz), dark, false, 30.0)
	for s in [-1.0, 1.0]:
		town._box_m(r, Vector3(1.24, 0.06, 0.07), Vector3(hx, ceil_y - 0.03, hz + s * 0.43), trim, false, 30.0)
		town._box_m(r, Vector3(0.07, 0.06, 0.86), Vector3(hx + s * 0.59, ceil_y - 0.03, hz), trim, false, 30.0)
	var panel := Node3D.new()
	panel.position = Vector3(hx + 0.55, ceil_y - 0.04, hz)
	panel.rotation.z = deg_to_rad(-75.0)
	r.add_child(panel)
	town._box_m(panel, Vector3(1.05, 0.05, 0.76), Vector3(-0.53, 0, 0), wood, false, 30.0)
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
		town._box_m(ladder, Vector3(0.1, 0.04, 0.46), Vector3(0, -length / 2.0 + 0.25 + i * 0.32, 0), trim, false, 30.0)
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.6, 0.3)
	glow.light_energy = 0.35
	glow.omni_range = 3.5
	glow.position = Vector3(hx, ceil_y - 0.3, hz)
	r.add_child(glow)
	# Where the cans go: at the foot of the ladder.
	hand_it = add_interactable(r.to_global(Vector3(bottom.x + 0.2, floor_top + 0.8, hz)), "E  -  hand the can up", 1.6)
	hand_it.enabled = false
	hand_it.interacted.connect(_on_hand_up)
	# The cold downstairs stove, an empty paraffin drum, blankets left behind.
	town._box_m(r, Vector3(0.7, 0.8, 0.6), Vector3(d / 2.0 - 0.6, floor_top + 0.4, -w / 2.0 + 0.7), iron, true, 40.0)
	town._box_m(r, Vector3(0.16, ceil_y - floor_top - 0.8, 0.16), Vector3(d / 2.0 - 0.6, (floor_top + 0.8 + ceil_y) / 2.0, -w / 2.0 + 0.7), iron, false, 40.0)
	var drum := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.28
	cm.bottom_radius = 0.28
	cm.height = 0.85
	drum.mesh = cm
	drum.material_override = Mats.flat(Color(0.18, 0.24, 0.2), 0.6, 0.4)
	drum.position = Vector3(d / 2.0 - 0.7, floor_top + 0.425, -w / 2.0 + 1.7)
	r.add_child(drum)
	town._box_m(r, Vector3(1.9, 0.35, 0.8), Vector3(0.0, floor_top + 0.18, w / 2.0 - 0.6), Mats.flat(Color(0.25, 0.27, 0.22), 0.95), true, 40.0)
	town._box_m(r, Vector3(1.0, 0.08, 0.7), Vector3(0.3, floor_top + 0.4, w / 2.0 - 0.6), Mats.flat(Color(0.35, 0.18, 0.14), 1.0), false, 40.0)
	town._box_m(r, Vector3(0.7, 0.6, 0.7), Vector3(d / 2.0 - 0.6, floor_top + 0.3, w / 2.0 - 0.7), wood, true, 40.0)
	town._box_m(r, Vector3(0.14, 0.22, 0.14), Vector3(d / 2.0 - 0.6, floor_top + 0.71, w / 2.0 - 0.7), Mats.glow(Color(1.0, 0.6, 0.25), 1.2), false, 40.0)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.62, 0.3)
	lamp.light_energy = 0.5
	lamp.omni_range = 5.0
	lamp.position = Vector3(d / 2.0 - 0.6, floor_top + 1.0, w / 2.0 - 0.7)
	r.add_child(lamp)


## An empty can beside each pump; hold E to hand-pump it full.
func _build_pump_cans() -> void:
	var gp: Vector3 = gas["pumps"]
	for i in CANS:
		var px := -1.5 if i == 0 else 1.5
		var spot := gp + Vector3(px, 0.0, 0.75)
		can_spots.append(spot)
		pumped.append(false)
		var prop := Carry.make_jerrycan(Color(0.42, 0.07, 0.05) if i == 0 else Color(0.2, 0.28, 0.16))
		prop.position = spot
		prop.rotation.y = 0.3 if i == 0 else -0.4
		add_child(prop)
		empty_cans.append(prop)
		var it := add_interactable(spot + Vector3(0, 0.8, 0), "Hold E  -  crank the hand pump", 1.2, PUMP_TIME)
		it.hold_noise = PUMP_NOISE
		it.interacted.connect(_on_pumped.bind(i))
		pump_its.append(it)
	# A crank handle on each pump body so it reads as hand-operated.
	var steel := Mats.flat(Color(0.45, 0.45, 0.42), 0.35, 0.8)
	for i in CANS:
		var px := -1.5 if i == 0 else 1.5
		add_box(Vector3(0.06, 0.06, 0.35), gp + Vector3(px + 0.38, 1.1, 0.1), steel, false)
		add_box(Vector3(0.06, 0.25, 0.06), gp + Vector3(px + 0.38, 1.0, 0.27), steel, false)


func _build_kiosk() -> void:
	var k: Vector3 = gas["kiosk"]
	var face := k + Vector3(0, 0, 2.05)          # the side facing the pumps
	kiosk_shutter = add_box(Vector3(1.3, 1.9, 0.06), face + Vector3(0, 1.0, 0), Mats.flat(Color(0.3, 0.31, 0.3), 0.5, 0.7), false)
	for i in 6:
		add_box(Vector3(1.32, 0.03, 0.08), face + Vector3(0, 0.2 + i * 0.32, 0.02), Mats.flat(Color(0.2, 0.2, 0.2), 0.6, 0.6), false)
	kiosk_it = add_interactable(face + Vector3(0, 1.0, 0.6), "Hold E  -  force the kiosk shutter", 1.3, KIOSK_TIME)
	kiosk_it.hold_noise = KIOSK_NOISE
	kiosk_it.interacted.connect(_on_kiosk)


# --------------------------------------------------------------- actions

func _on_pumped(_src: Interactable, i: int) -> void:
	if pumped[i]:
		return
	pumped[i] = true
	pump_its[i].enabled = false
	if is_instance_valid(empty_cans[i]):
		empty_cans[i].queue_free()
	filled += 1
	carry.place("can_%d" % i, can_spots[i], 0.3 if i == 0 else -0.4)
	hint("The can's full. The smell of it hangs in the cold." if filled == 1 else "Second can full. That's all you can manage.", 3.5)
	_update_objective(true)


func _on_can_picked_up(_id: String) -> void:
	if not _hands_hint:
		_hands_hint = true
		hint("Heavy. You can't run with it, and every step rings out. G puts it down.", 5.0)
	elif delivered == CANS - 1 and not _last_leg_hint:
		_last_leg_hint = true
		hint("The last one. Same way back.", 3.0)
	_update_objective(true)


func _on_can_dropped(_id: String, _pickup: Interactable) -> void:
	_update_objective(true)


func _on_hand_up(_src: Interactable) -> void:
	if not carry.is_carrying():
		return
	carry.take()
	delivered += 1
	if delivered >= CANS:
		_finish()
		return
	warmth = minf(warmth + FIRST_CAN_BONUS, warmth_max + FIRST_CAN_BONUS)
	warmth_max = maxf(warmth_max, warmth)
	if receiver_name != "":
		hint("%s hauls it up the ladder. Moments later, the stove ticks and catches, low." % receiver_name, 5.0)
	else:
		hint("You drag it up the ladder yourself. The stove catches, low.", 5.0)
	# The pumping didn't go unnoticed: another one comes down Elm Street.
	spawn_vampire(Vector3(-4, 0, 44))
	_update_objective(true)


func _on_kiosk(_src: Interactable) -> void:
	if _kiosk_taken:
		return
	_kiosk_taken = true
	kiosk_it.enabled = false
	var t := create_tween()
	t.tween_property(kiosk_shutter, "position:y", kiosk_shutter.position.y + 1.2, 0.4)
	GameState.food += KIOSK_FOOD
	GameState.flags["kiosk_food"] = true
	hint("Tinned fish balls, crispbread, a jar of cloudberry jam. Into your coat.", 4.5)


func _finish() -> void:
	_running = false
	hud.set_meter("", 0.0)
	GameState.fuel += CANS
	GameState.flags["fuel_run"] = true
	var who := receiver_name if receiver_name != "" else "You"
	var line := "%s took the second can up. The stove is roaring, quietly, and the frost on the rafters is running." % who
	if _kiosk_taken:
		line += "\nThe tins from the kiosk went round. Nobody said a word, just ate."
	complete_day(line)


# --------------------------------------------------------------- per frame

func day_process(delta: float) -> void:
	if not _running:
		return
	var carrying := carry.is_carrying()
	hand_it.enabled = carrying
	for i in pump_its.size():
		if pumped[i]:
			continue
		pump_its[i].enabled = not carrying
		if carrying and pump_its[i].player_inside and not _warned.has("pump_hands"):
			_warned["pump_hands"] = true
			hint("You need both hands for the crank. G to put this can down first.", 4.0)

	if not _reached_pumps:
		var gp: Vector3 = gas["pumps"]
		if Vector2(player.global_position.x - gp.x, player.global_position.z - gp.z).length() < REACH_PUMPS:
			_reached_pumps = true
			hint("Two empty cans by the pumps. Crank slowly, and keep your ears open.", 4.5)
			_update_objective(true)

	warmth -= delta
	hud.set_meter("ATTIC WARMTH", warmth / warmth_max)
	_warmth_warnings()
	if warmth <= 0.0:
		_running = false
		hud.set_meter("ATTIC WARMTH", 0.0)
		fail_day("The attic went cold. By the time you got back, nobody up there was moving.")
		return
	_update_objective(false)


func _warmth_warnings() -> void:
	for t in [120.0, 60.0, 30.0]:
		if warmth < t and not _warned.has(t):
			_warned[t] = true
			match int(t):
				120: hint("Two minutes of warmth left up there, at most.", 4.0)
				60: hint("One minute. You can almost hear them shivering.", 4.0)
				30: hint("Thirty seconds. Move.", 3.0)


func _step_text() -> String:
	if carry.is_carrying():
		return "Carry the can home to the ATTIC HOUSE"
	if not carry.items_on_ground().is_empty():
		return "Pick up a full can (E)  -  one at a time"
	if filled < CANS:
		return "Hand-pump fuel into a jerrycan" if _reached_pumps else "Get to the pumps at the GAS station"
	return "Carry the can home to the ATTIC HOUSE"


func _update_objective(force: bool) -> void:
	if hud == null or carry == null:
		return
	var left := maxi(int(ceil(warmth)), 0)
	var text := "%s  (%d/%d home)  -  warmth %d:%02d" % [_step_text(), delivered, CANS, left / 60, left % 60]
	if force or text != _obj_key:
		_obj_key = text
		objective(text)
