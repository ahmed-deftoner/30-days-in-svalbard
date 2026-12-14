extends DayBase
## Day 15 - The Elder: climb the WATER TOWER to look for the pack's nest, spot
## the den in the HOTEL through the old fire-watch binoculars, then the pack
## leader shows itself at the foot of the tower. Get home to the ATTIC HOUSE
## alive. It can't be fought (bear spray only makes it flinch) and it's faster
## than you in the open, but it turns slowly and can't fit under houses.
## New shared systems: Ladder (scripts/ladder.gd), Elder (scripts/elder.gd).
## Sets flags den_spotted, elder_seen.

enum Step { TO_TOWER, CLIMB, TOP, LOOKING, REVEAL, DESCEND, CHASE }

const DECK := 13.0               # catwalk height
const DECK_HALF := 4.8           # half-size of the square catwalk
const LOOK_IN := 1.3             # binoculars: seconds to raise
const LOOK_HOLD := 9.0           # ...when they come down
const LOOK_OUT := 1.2

var step := Step.TO_TOWER
var tower := Vector3.ZERO
var attic: Dictionary
var hotel: Dictionary
var ladder: Ladder
var elder: Elder
var binoc_it: Interactable
var home_it: Interactable
var reveal_spot := Vector3.ZERO
var lurk_spot := Vector3.ZERO
var _t := 0.0
var _beat := 0
var _den_lights: Array[OmniLight3D] = []
var _mask: CanvasLayer
var _mask_mat: ShaderMaterial
var _from_yaw := 0.0
var _from_pitch := 0.0
var _hotel_yaw := 0.0
var _hotel_pitch := 0.0
var _fog_density := 0.03
var _vol_density := 0.025
var _said := {}
var _sprays := 0

const MASK_SHADER := """
shader_type canvas_item;
uniform float amount = 0.0;
void fragment() {
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	vec2 p = UV - vec2(0.5);
	p.x *= aspect;
	float d = min(length(p - vec2(-0.21, 0.0)), length(p + vec2(-0.21, 0.0)));
	float edge = smoothstep(0.37, 0.40, d);
	float rim = smoothstep(0.22, 0.39, d) * 0.45;
	COLOR = vec4(0.0, 0.0, 0.0, max(edge, rim) * amount);
}
"""


func _init() -> void:
	day_number = 15
	day_title = "THE ELDER"
	subtitle = "20 February. Someone has to look."
	briefing = """Two weeks of guessing where they'll be. If the pack has a nest, a place they go when the town goes quiet, we could stop guessing.

The WATER TOWER on the east edge of town is the highest point in Svartbyen. From its catwalk you can see every roof down to the harbour. Someone has been leaving tracks in the snow out there, too far apart for a man.

YOUR TASK
•  Get to the WATER TOWER and climb the ladder: walk into it and hold W or E. S climbs down.
•  Use the old fire-watch binoculars on the catwalk. Find where they sleep.
•  Get home to the ATTIC HOUSE.

Go alone. Go quiet.

WASD move  ·  Shift sprint  ·  Ctrl/C crouch  ·  F torch  ·  E use  ·  X spray  ·  M map"""
	map_legend = "places to go"
	# Fewer of the pack on the streets tonight: they keep clear of it.
	vampire_spawns = [
		Vector3(12, 0, 55), Vector3(-24, 0, 48), Vector3(-22, 0, -36), Vector3(20, 0, -44),
	]
	dressing_corpses = Vector2i(1, 4)


# ---------------------------------------------------------------- setup

func setup_day() -> void:
	GameState.ensure_defaults(day_number)
	var wt: Dictionary = town.landmarks["WATER TOWER"]
	tower = wt["pos"]
	attic = town.landmarks["ATTIC HOUSE"]
	hotel = town.landmarks["HOTEL"]

	var door: Vector3 = attic["door"]
	player_start = door + Vector3(0, 0.1, 1.2)
	var to_tower := tower - player_start
	player_yaw = atan2(-to_tower.x, -to_tower.z)

	_build_tower_top()
	_build_den()
	_build_pump_house()
	_build_stalled_truck()

	var ap: Vector3 = attic["pos"]
	map_marks = [
		{"pos": Vector2(tower.x, tower.z), "radius": 6.0, "label": "TOWER"},
		{"pos": Vector2(ap.x, ap.z), "radius": 6.0, "label": "HOME"},
	]

	var porch: Vector3 = attic["porch"]
	home_it = add_interactable(porch + Vector3(0, 0.6, 0), "E  -  get inside, up to the attic", 2.4)
	home_it.enabled = false
	home_it.interacted.connect(_on_home)


func after_setup() -> void:
	objective("Get to the WATER TOWER on the east edge of town")
	_mask = CanvasLayer.new()
	_mask.layer = 5
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = MASK_SHADER
	_mask_mat = ShaderMaterial.new()
	_mask_mat.shader = sh
	rect.material = _mask_mat
	_mask.add_child(rect)
	_mask.visible = false
	add_child(_mask)


## Catwalk, railings, tank collision, ladder and the binoculars.
func _build_tower_top() -> void:
	var steel := Mats.flat(Color(0.24, 0.25, 0.26), 0.5, 0.6)
	var grate := Mats.flat(Color(0.17, 0.17, 0.18), 0.7, 0.5)
	var deck_y := tower.y + DECK
	# The tank itself is only a mesh in town.gd; give it a body to lean on.
	var tank := StaticBody3D.new()
	tank.collision_layer = 1
	tank.collision_mask = 0
	var tcs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 3.6
	cyl.height = 5.0
	tcs.shape = cyl
	tank.add_child(tcs)
	tank.position = tower + Vector3(0, DECK + 2.5, 0)
	add_child(tank)
	# Deck and its snow.
	add_box(Vector3(DECK_HALF * 2, 0.16, DECK_HALF * 2), tower + Vector3(0, DECK - 0.08, 0), grate, true)
	add_box(Vector3(DECK_HALF * 2 - 0.3, 0.04, DECK_HALF * 2 - 0.3), tower + Vector3(0, DECK + 0.02, 0), Mats.snow(), false)
	# Railings, with a gap on the west side where the ladder comes up.
	var e := DECK_HALF - 0.08
	for side in 4:
		var n := 10
		for i in n + 1:
			var t := -e + 2.0 * e * i / float(n)
			var p := _deck_point(side, t, e)
			if side == 0 and absf(t) < 0.9:
				continue
			add_box(Vector3(0.07, 1.1, 0.07), Vector3(p.x, deck_y + 0.55, p.y), steel, false)
		for y in [0.55, 1.08]:
			if side == 0:
				for half: float in [-1.0, 1.0]:
					var a: float = 0.65 * half
					var b: float = e * half
					var mid: float = (a + b) / 2.0
					var seg := absf(b - a)
					var p0 := _deck_point(0, mid, e)
					add_box(Vector3(0.06, 0.06, seg), Vector3(p0.x, deck_y + y, p0.y), steel, true)
			else:
				var pc := _deck_point(side, 0.0, e)
				var sz := Vector3(0.06, 0.06, 2.0 * e) if side == 2 else Vector3(2.0 * e, 0.06, 0.06)
				add_box(sz, Vector3(pc.x, deck_y + y, pc.y), steel, true)
	# Ladder up the west side, braced back to the legs.
	var foot := Vector3(tower.x - DECK_HALF - 0.3, tower.y, tower.z)
	ladder = Ladder.build(self, foot, deck_y, -PI / 2.0)
	ladder.reached_top.connect(_on_reached_top)
	for y in [3.0, 6.0, 9.0, 12.0]:
		add_box(Vector3(2.6, 0.08, 0.08), Vector3(foot.x + 1.35, y, foot.z), steel, false)
	# Fire-watch binoculars on a post, pointing at the hotel.
	var hp: Vector3 = hotel["pos"]
	var dir := Vector3(hp.x - tower.x, 0, hp.z - tower.z).normalized()
	var bpos := tower + dir * 4.15
	bpos.x = clampf(bpos.x, tower.x - DECK_HALF + 0.5, tower.x + DECK_HALF - 0.5)
	bpos.z = clampf(bpos.z, tower.z - DECK_HALF + 0.5, tower.z + DECK_HALF - 0.5)
	bpos.y = deck_y
	var mount := Node3D.new()
	mount.position = bpos
	mount.rotation.y = atan2(-dir.x, -dir.z)
	add_child(mount)
	add_box(Vector3(0.08, 1.15, 0.08), Vector3(0, 0.58, 0), steel, false, mount)
	for sx in [-0.07, 0.07]:
		var tube := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.045
		cm.bottom_radius = 0.055
		cm.height = 0.3
		tube.mesh = cm
		tube.material_override = Mats.flat(Color(0.12, 0.14, 0.12), 0.5, 0.4)
		tube.position = Vector3(sx, 1.25, 0)
		tube.rotation_degrees.x = 90.0
		mount.add_child(tube)
	binoc_it = add_interactable(bpos + Vector3(0, 1.1, 0), "E  -  look through the binoculars", 1.4)
	binoc_it.interacted.connect(_on_binoculars)
	# Where the Elder will stand, and where it goes to wait.
	reveal_spot = tower + dir * 21.0
	lurk_spot = Vector3(62.5, 0, -2.0)


## Side 0 = west (-X, the ladder side), 1 = north, 2 = east, 3 = south.
func _deck_point(side: int, t: float, e: float) -> Vector2:
	match side:
		0:
			return Vector2(tower.x - e, tower.z + t)
		1:
			return Vector2(tower.x + t, tower.z - e)
		2:
			return Vector2(tower.x + e, tower.z + t)
	return Vector2(tower.x + t, tower.z + e)


## The den: red light behind the hotel's back windows, shapes hanging inside,
## and a few of them crouched on the roof. Seen best from the tower.
func _build_den() -> void:
	var root: Node3D = hotel["root"]
	var d: float = hotel["d"]
	var w: float = hotel["w"]
	var h: float = hotel["h"]
	var fy := Town.FLOOR_Y
	var red := Mats.glow(Color(0.75, 0.1, 0.04), 2.2)
	var black := Mats.flat(Color(0.01, 0.01, 0.012), 1.0)
	var wy := fy + h * 0.55
	# Back wall (+X local) and the north side (-Z local).
	var windows: Array = []
	for i in 3:
		windows.append([Vector3(d / 2.0 + 0.04, wy, -w / 3.0 + i * w / 3.0), Vector3(0.05, 1.1, 0.9), Vector3(1, 0, 0)])
	for i in 2:
		windows.append([Vector3(-d / 4.0 + i * d / 2.0, wy, -w / 2.0 - 0.04), Vector3(0.9, 1.1, 0.05), Vector3(0, 0, -1)])
	for win in windows:
		var c: Vector3 = win[0]
		var sz: Vector3 = win[1]
		var n: Vector3 = win[2]
		add_box(sz, c, red, false, root)
		# Hanging, upside down, against the light.
		var across := Vector3(n.z, 0, n.x)
		for k in 3:
			var off := across * (-0.28 + k * 0.28)
			var body := c + n * 0.035 + off + Vector3(0, 0.12, 0)
			add_box(Vector3(0.1 if n.x == 0.0 else 0.02, 0.6, 0.02 if n.x == 0.0 else 0.1), body, black, false, root)
			add_box(Vector3(0.12 if n.x == 0.0 else 0.03, 0.12, 0.03 if n.x == 0.0 else 0.12), body + Vector3(0, -0.36, 0), black, false, root)
	# Crouched on the roof, watching the street.
	var roof_y := fy + h + 0.45
	for k in 3:
		var at := Vector3(d / 2.0 - 0.6 - k * 1.6, roof_y, -w / 2.0 + 0.8 + k * 2.2)
		var fig := Node3D.new()
		fig.position = at
		fig.rotation.y = 1.2 + k * 0.6
		root.add_child(fig)
		var cap := CapsuleMesh.new()
		cap.radius = 0.2
		cap.height = 0.9
		var mi := MeshInstance3D.new()
		mi.mesh = cap
		mi.material_override = black
		mi.position = Vector3(0, 0.35, 0)
		mi.rotation_degrees.x = -40.0
		fig.add_child(mi)
		var head := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.13
		sm.height = 0.26
		head.mesh = sm
		head.material_override = black
		head.position = Vector3(0, 0.75, -0.3)
		fig.add_child(head)
	# The light itself, behind the back wall and up through a roof hatch.
	for p in [Vector3(d / 2.0 + 1.2, wy, 0.0), Vector3(0.0, fy + h + 1.0, 0.0)]:
		var l := OmniLight3D.new()
		l.light_color = Color(0.9, 0.18, 0.08)
		l.light_energy = 0.9
		l.omni_range = 7.0
		l.position = p
		root.add_child(l)
		_den_lights.append(l)
	add_box(Vector3(1.0, 0.05, 1.0), Vector3(0, fy + h + 0.47, 0), red, false, root)


## A small water-works pump house on pilings near the tower: the first place
## to crawl under.
func _build_pump_house() -> void:
	var pos := Vector3(tower.x - 6.2, 0, tower.z + 7.6)
	var size := Vector3(3.8, 2.4, 3.4)
	var fp := Rect2(pos.x - size.x / 2.0, pos.z - size.z / 2.0, size.x, size.z)
	if not town.fits(fp, 0.6):
		pos = Vector3(tower.x + 6.5, 0, tower.z + 6.5)
		fp = Rect2(pos.x - size.x / 2.0, pos.z - size.z / 2.0, size.x, size.z)
	town.reserve(fp)
	var fy := Town.FLOOR_Y
	var nav: Node = town.nav_region
	var wood := Mats.flat(Color(0.13, 0.1, 0.08), 0.95)
	for px in [-1.0, 1.0]:
		for pz in [-1.0, 1.0]:
			add_box(Vector3(0.2, fy, 0.2), pos + Vector3(px * (size.x / 2.0 - 0.2), fy / 2.0, pz * (size.z / 2.0 - 0.2)), wood, true, nav)
	add_box(Vector3(size.x, 0.25, size.z), pos + Vector3(0, fy + 0.125, 0), wood, true, nav)
	add_box(Vector3(size.x, size.y, size.z), pos + Vector3(0, fy + 0.25 + size.y / 2.0, 0), Mats.siding(Color(0.2, 0.3, 0.36)), true, nav)
	add_box(Vector3(size.x + 0.4, 0.2, size.z + 0.4), pos + Vector3(0, fy + 0.35 + size.y, 0), Mats.snow(), false)
	var sign := Label3D.new()
	sign.text = "VANNVERK"
	sign.font_size = 40
	sign.modulate = Color(0.75, 0.72, 0.62)
	sign.position = pos + Vector3(-size.x / 2.0 - 0.03, fy + 1.9, 0)
	sign.rotation_degrees.y = -90.0
	add_child(sign)
	var zone := HideZone.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(size.x - 0.3, 1.1, size.z - 0.3)
	cs.shape = bs
	zone.add_child(cs)
	zone.position = pos + Vector3(0, 0.55, 0)
	add_child(zone)
	town.map_features.append({"rect": fp, "kind": "shed", "label": ""})


# --------------------------------------------------------------- the day

func day_process(delta: float) -> void:
	_t += delta
	var feet := player.global_position.y
	match step:
		Step.TO_TOWER:
			if ladder.climbing or player.global_position.distance_to(tower) < 10.0:
				_go(Step.CLIMB)
				objective("Climb the ladder on the west side  -  walk into it, hold W or E")
		Step.CLIMB:
			if feet > DECK - 0.5 and not ladder.climbing:
				_on_reached_top()
		Step.TOP:
			if feet < 1.0 and not ladder.climbing and not _said.has("come_back"):
				_said["come_back"] = true
				objective("Climb back up and use the binoculars on the catwalk")
			elif feet > DECK - 0.5 and _said.has("come_back"):
				_said.erase("come_back")
				objective("Use the binoculars on the catwalk (E)")
		Step.LOOKING:
			_process_looking()
		Step.REVEAL:
			_process_reveal()
		Step.DESCEND:
			if _t > 40.0 and not _said.has("linger"):
				_said["linger"] = true
				hint("Waiting won't help. It's out there either way.\nThe longer you stay up here, the colder you get.", 5.0)
		Step.CHASE:
			_process_chase()
	# However they got down, the ground is where it starts.
	if (step == Step.REVEAL or step == Step.DESCEND) and feet < 0.8 and not ladder.climbing and _t > 0.5:
		_start_chase()


func _go(s: Step) -> void:
	step = s
	_t = 0.0
	_beat = 0


func _on_reached_top() -> void:
	if step != Step.TO_TOWER and step != Step.CLIMB:
		return
	_go(Step.TOP)
	objective("Use the binoculars on the catwalk (E)")
	hint("The whole town below you, dark to the harbour.\nThe binoculars are on the rail, facing the middle of town.", 5.0)


# Binoculars --------------------------------------------------------------

func _on_binoculars(_s: Interactable) -> void:
	if step != Step.TOP:
		return
	binoc_it.enabled = false
	_go(Step.LOOKING)
	player.frozen = true
	_from_yaw = player.rotation.y
	_from_pitch = player.head.rotation.x
	var eye := player.eye_position()
	var hp: Vector3 = hotel["pos"]
	var aim := hp + Vector3(0, Town.FLOOR_Y + float(hotel["h"]) * 0.6, 0)
	var to := aim - eye
	_hotel_yaw = atan2(-to.x, -to.z)
	_hotel_pitch = atan2(to.y, Vector2(to.x, to.z).length())
	_fog_density = environment.fog_density
	_vol_density = environment.volumetric_fog_density
	_mask.visible = true


func _process_looking() -> void:
	var cam := player.camera
	if _t <= LOOK_IN:
		var a := smoothstep(0.0, LOOK_IN, _t)
		player.rotation.y = lerp_angle(_from_yaw, _hotel_yaw, a)
		player.head.rotation.x = lerpf(_from_pitch, _hotel_pitch, a)
		cam.fov = lerpf(75.0, 13.0, a)
		environment.fog_density = lerpf(_fog_density, 0.004, a)
		environment.volumetric_fog_density = lerpf(_vol_density, 0.003, a)
		_mask_mat.set_shader_parameter("amount", a)
		for l in _den_lights:
			l.light_energy = lerpf(0.9, 3.0, a)
	if _beat == 0 and _t > LOOK_IN + 0.2:
		_beat = 1
		hint("The HOTEL on Front Street. Red light behind the back windows.\nSomething crouched on the roof, still as a gargoyle.", 4.5)
	elif _beat == 1 and _t > LOOK_IN + 4.2:
		_beat = 2
		GameState.flags["den_spotted"] = true
		hint("Shapes hanging from the ceiling inside. Dozens. Upside down, not moving.\nThat's where they sleep. The den.", 5.0)
	elif _beat == 2 and _t > LOOK_HOLD:
		_beat = 3
		_spawn_elder()
	if _beat >= 3:
		var b := smoothstep(LOOK_HOLD, LOOK_HOLD + LOOK_OUT, _t)
		cam.fov = lerpf(13.0, 75.0, b)
		environment.fog_density = lerpf(0.004, _fog_density, b)
		environment.volumetric_fog_density = lerpf(0.003, _vol_density, b)
		_mask_mat.set_shader_parameter("amount", 1.0 - b)
		for l in _den_lights:
			l.light_energy = lerpf(3.0, 0.9, b)
		# Something below pulls your eye down.
		var to := elder.global_position + Vector3(0, 2.2, 0) - player.eye_position()
		var y1 := atan2(-to.x, -to.z)
		var p1 := maxf(atan2(to.y, Vector2(to.x, to.z).length()), -0.85)
		var c := smoothstep(LOOK_HOLD + 0.3, LOOK_HOLD + LOOK_OUT + 0.9, _t)
		player.rotation.y = lerp_angle(_hotel_yaw, y1, c)
		player.head.rotation.x = lerpf(_hotel_pitch, p1, c)
		if _t > LOOK_HOLD + LOOK_OUT + 1.0:
			_mask.visible = false
			cam.fov = 75.0
			player.frozen = false
			_go(Step.REVEAL)


# The Elder ---------------------------------------------------------------

func _spawn_elder() -> void:
	elder = Elder.new()
	var p := NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, reveal_spot)
	elder.position = p + Vector3.UP * 0.05
	var to := player.global_position - p
	elder.rotation.y = atan2(-to.x, -to.z)
	elder.home = p
	add_child(elder)
	elder.hold()
	elder.stare_at(player)
	elder.top_speed = 6.7
	elder.scent_interval = 16.0
	elder.circling.connect(_on_elder_circling)
	elder.lost_track.connect(_on_elder_lost)
	elder.sprayed.connect(_on_elder_sprayed)
	elder.arrived.connect(_on_elder_arrived)
	elder._breathe(true)


func _process_reveal() -> void:
	if _beat == 0 and _t > 0.1:
		_beat = 1
		hint("Below you.", 2.5)
	elif _beat == 1 and _t > 2.6:
		_beat = 2
		hint("Something is standing in the snow, looking straight up at you.\nIt's too tall. Its arms hang past its knees.", 5.0)
	elif _beat == 2 and _t > 6.5:
		_beat = 3
		elder.roar()
	elif _beat == 3 and _t > 9.0:
		_beat = 4
		elder.stare_at(null)
		elder.walk_to(lurk_spot, 2.0)
		hint("It turns away. Slowly, like it has all night.\nThe others never move like that. This one leads them.", 5.0)
	elif _beat == 4 and _t > 12.0:
		_go(Step.DESCEND)
		objective("Climb down and get home to the ATTIC HOUSE")


func _on_elder_arrived() -> void:
	if step == Step.CHASE:
		return
	elder.hold()
	elder.stare_at(ladder)


func _start_chase() -> void:
	if step == Step.CHASE or elder == null:
		return
	_go(Step.CHASE)
	elder.stare_at(null)
	elder.hunt(player, true)
	home_it.enabled = true
	objective("RUN. Get home to the ATTIC HOUSE  -  it can't fit under houses")
	hint("It's coming. It's faster than you in the open, but it turns like a sled.\nCut corners, get under a house and crouch. Spray won't stop it.", 6.0)


func _process_chase() -> void:
	if elder == null:
		return
	# Half-way pep: the route home crosses Front Street.
	if not _said.has("front") and player.global_position.x < 6.0:
		_said["front"] = true
		hint("Front Street. Half-way. Keep going.", 2.5)


func _on_elder_circling(_zone: Area3D) -> void:
	if step != Step.CHASE or _said.has("circle"):
		return
	_said["circle"] = true
	hint("It can't fit under here. It will circle, and wait.\nWatch its feet. Slip out the far side while it can't see you, and don't run until you're clear.", 7.0)


func _on_elder_lost() -> void:
	if step != Step.CHASE or _said.has("lost"):
		return
	_said["lost"] = true
	hint("It's lost you. Stay low and keep moving home.", 4.0)


func _on_elder_sprayed() -> void:
	_sprays += 1
	if _sprays == 1:
		hint("It barely flinched. Bear spray won't stop this one,\nit only buys you a step.", 4.0)
	elif _sprays == 3:
		hint("Spray does nothing to it now. Run.", 3.0)


# Ending ------------------------------------------------------------------

func _on_home(_s: Interactable) -> void:
	if step != Step.CHASE or day_over:
		return
	GameState.flags["elder_seen"] = true
	if elder:
		elder.release(tower)
		elder.set_physics_process(false)
	var summary := "You saw where they sleep: the HOTEL on Front Street.\nAnd you saw what leads them. It let the ladder rattle behind you and didn't follow.\nIt didn't have to. It knows where you live now."
	complete_day(summary)


func on_player_died() -> void:
	if elder != null and elder.mode == Elder.Mode.FEED:
		fail_day("The Elder caught you in the open.\nYou can't fight it, not yet. Break its line with corners, and get under a house: it can't follow.")


## A pickup that died beside the gas station: cover in the middle of the long
## open stretch between East Lane and Front Street.
func _build_stalled_truck() -> void:
	var pos := Vector3(8.6, 0, 17.0)
	var fp := Rect2(pos.x - 1.1, pos.z - 2.5, 2.2, 5.0)
	if not town.fits(fp, 0.3):
		var gas: Dictionary = town.landmarks["GAS"]
		pos = (gas["pos"] as Vector3) + Vector3(-7.0, 0, 0)
	town._truck(town.nav_region, pos, 0.0, Color(0.3, 0.32, 0.3))
