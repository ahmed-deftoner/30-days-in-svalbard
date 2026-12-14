extends Area3D
class_name Ladder
## A climbable ladder (Day 15 water tower; reused for roofs and the antenna on
## Days 16-17). Doesn't touch player.gd: while the player is on it, this node
## runs its physics BEFORE the player's (process_physics_priority) and sets the
## player's velocity, so the player's own move_and_slide does the moving and
## mouse-look keeps working.
##
## Controls: walk into it and hold W (or E) to climb, S (or Ctrl/C) to go down.
## Step off the top edge onto the landing by climbing past it. Walking off the
## landing into the ladder catches you on it.
##
##   var l := Ladder.build(parent, foot, top_y, yaw)
##     foot   world position of the foot of the ladder (on the ground)
##     top_y  world height of the landing it leads to
##     yaw    direction a climber faces (0 = facing north, -Z); the landing is
##            on that side, so stepping off the top moves that way.
##   signals: grabbed, reached_top, reached_bottom
##   climbing: true while the player hangs on it.

signal grabbed
signal reached_top
signal reached_bottom

const CLIMB_SPEED := 2.3
const STAND_OFF := 0.45        # climber's centre is this far behind the rungs

var height := 4.0              # foot to landing, metres
var climbing := false
var hint_text := "Hold W or E to climb  ·  S to climb down"
var player: Player
var _inside := false
var _regrab := 0.0
var _clank_t := 0.0
var _hint_cd := 0.0
var _sfx: AudioStreamPlayer3D


## Builds the rails, rungs, a thin backing collider and the climb area.
static func build(parent: Node, foot: Vector3, top_y: float, yaw: float, with_mesh := true) -> Ladder:
	var l := Ladder.new()
	l.height = maxf(0.5, top_y - foot.y)
	l.position = foot
	l.rotation.y = yaw
	parent.add_child(l)
	var h := l.height
	# Climb volume: the column behind the rungs, a little past the top.
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.9, h + 1.4, 0.9)
	cs.shape = bs
	cs.position = Vector3(0, (h + 1.4) / 2.0, STAND_OFF)
	l.add_child(cs)
	# Backing so you can't walk through the ladder; stops just under the landing.
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var bcs := CollisionShape3D.new()
	var bb := BoxShape3D.new()
	bb.size = Vector3(0.6, h - 0.05, 0.08)
	bcs.shape = bb
	bcs.position = Vector3(0, (h - 0.05) / 2.0, -0.04)
	body.add_child(bcs)
	l.add_child(body)
	if with_mesh:
		var steel := Mats.flat(Color(0.22, 0.23, 0.24), 0.45, 0.7)
		var rust := Mats.flat(Color(0.26, 0.14, 0.08), 0.8, 0.3)
		for sx in [-0.26, 0.26]:
			_mesh_box(l, Vector3(0.06, h + 1.1, 0.06), Vector3(sx, (h + 1.1) / 2.0, 0), steel)
		var y := 0.3
		var i := 0
		while y < h + 0.05:
			_mesh_box(l, Vector3(0.5, 0.035, 0.035), Vector3(0, y, 0), rust if i % 5 == 3 else steel)
			y += 0.3
			i += 1
		# Hoops of the old safety cage, every couple of metres.
		var yy := 2.4
		while yy < h + 0.9:
			for s in [-1.0, 1.0]:
				_mesh_box(l, Vector3(0.03, 0.03, 0.75), Vector3(0.36 * s, yy, 0.37), steel)
			_mesh_box(l, Vector3(0.75, 0.03, 0.03), Vector3(0, yy, 0.75), steel)
			yy += 2.2
	return l


static func _mesh_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.visibility_range_end = 90.0
	parent.add_child(mi)


func _ready() -> void:
	collision_layer = 0
	collision_mask = 2
	monitorable = false
	# Run before the player so the velocity set here is the one it moves with.
	process_physics_priority = -10
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_sfx = AudioStreamPlayer3D.new()
	_sfx.unit_size = 4.0
	_sfx.max_distance = 25.0
	add_child(_sfx)


func _on_body_entered(b: Node3D) -> void:
	if b is Player:
		_inside = true
		player = b as Player
		if not climbing and _hint_cd <= 0.0 and hint_text != "":
			_hint_cd = 8.0
			get_tree().call_group("hud", "show_hint", hint_text, 3.0)


func _on_body_exited(b: Node3D) -> void:
	if b is Player:
		_inside = false
		if climbing:
			_release()


## Feet height above the foot of the ladder.
func climber_height() -> float:
	if player == null:
		return 0.0
	return to_local(player.global_position).y


func _physics_process(delta: float) -> void:
	_regrab = maxf(0.0, _regrab - delta)
	_hint_cd = maxf(0.0, _hint_cd - delta)
	if player == null or not is_instance_valid(player):
		return
	if not _inside or player.dead or player.frozen:
		if climbing:
			_release()
		return
	var up := Input.is_action_pressed("move_forward") or Input.is_action_pressed("interact")
	var down := Input.is_action_pressed("move_back") or Input.is_action_pressed("crouch")
	var feet := climber_height()
	var on_floor := player.is_on_floor()

	if not climbing:
		if _regrab > 0.0:
			return
		var grab := false
		if up and feet < height - 0.1:
			grab = true                              # walked into it from below
		elif down and on_floor and feet > height - 0.5:
			grab = true                              # backing off the landing
		elif not on_floor and feet > 0.4 and feet < height - 0.2 and player.velocity.y < -1.0:
			grab = true                              # stepped off the edge: catch it
		if not grab:
			return
		climbing = true
		grabbed.emit()
		if on_floor and up:
			# Lift clear of the ground, or the player's floor snap holds it down.
			player.global_position.y += 0.15

	var vy := 0.0
	if up and not down:
		vy = CLIMB_SPEED
	elif down and not up:
		vy = -CLIMB_SPEED

	# Over the top: step off onto the landing.
	if vy > 0.0 and feet >= height + 0.3:
		_release()
		var fwd := -global_transform.basis.z
		player.velocity = Vector3(fwd.x * 3.2, 1.2, fwd.z * 3.2)
		reached_top.emit()
		return
	# Back on the ground.
	if feet < 0.25 and on_floor and vy <= 0.0:
		_release()
		reached_bottom.emit()
		return

	# Hold the climber on the line behind the rungs (the player's own air
	# control only nudges this a few percent per frame).
	var line := global_transform * Vector3(0, feet, STAND_OFF)
	var pull := line - player.global_position
	pull.y = 0.0
	var hv := pull * 10.0
	if hv.length() > 3.0:
		hv = hv.normalized() * 3.0
	# Cancel the gravity the player is about to add this frame.
	player.velocity = Vector3(hv.x, vy + Player.GRAVITY * delta, hv.z)

	if vy != 0.0:
		_clank_t -= delta
		if _clank_t <= 0.0:
			_clank_t = 0.42
			_sfx.stream = Sfx.pick(["step_1", "step_2", "step_3", "step_4"])
			_sfx.pitch_scale = randf_range(1.5, 1.8)
			_sfx.volume_db = -8.0
			_sfx.global_position = player.global_position
			_sfx.play()
			# Rungs ring a little: a small noise, heard only close by.
			get_tree().call_group("vampires", "hear_noise", player.global_position, 4.0)


func _release() -> void:
	climbing = false
	_regrab = 0.6
