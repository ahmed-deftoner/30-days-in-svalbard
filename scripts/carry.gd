extends Node3D
class_name Carry
## Heavy carrying, shared by any day (first used on Day 6 for jerrycans).
## One Carry is the player's pair of hands: it holds one item at a time.
##
##   carry = Carry.new()
##   add_child(carry)                      # keep it at the origin (identity transform)
##   carry.setup(player)                   # once the player exists (after_setup)
##   carry.place("can_1", ground_pos)      # an item on the ground; E picks it up
##   carry.picked_up.connect(...)          # (item_id)
##   carry.dropped.connect(...)            # (item_id, the new ground Interactable)
##   var id := carry.take()                # hand it over: stop carrying, prop gone
##
## While something is held: player.speed_mult and noise_mult are multiplied by
## this node's values (divided back out on release), sprinting is blocked, and a
## prop is held in front of the camera. G puts the item down where you stand.
## Optional: allow_torch = false keeps the torch off while carrying.

signal picked_up(item_id: String)
signal dropped(item_id: String, pickup: Interactable)

const DROP_ACTION := "drop"

# --- Tuning (set before anything is picked up) ---------------------------------
var speed_mult := 0.65
var noise_mult := 1.6
var allow_sprint := false
var allow_torch := true
var can_drop := true
var item_label := "jerrycan"            # used in prompts: "E  -  pick up the jerrycan"
var pickup_radius := 1.2
## Returns a fresh, visual-only Node3D with its origin at the item's base.
## Empty = Carry.make_jerrycan().
var make_prop: Callable
## Where the held prop sits in camera space, and how it is turned.
var hold_offset := Vector3(0.38, -0.7, -0.78)
var hold_rotation := Vector3(0.15, -1.2, 0.05)

# --- State ---------------------------------------------------------------------
var player: Player
var held_id := ""
var held: Node3D
var _pickups := {}                      # item_id -> Interactable lying on the ground
var _saved_sprint := true
var _sway := 0.0


func _ready() -> void:
	if not InputMap.has_action(DROP_ACTION):
		InputMap.add_action(DROP_ACTION)
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_G
		InputMap.action_add_event(DROP_ACTION, ev)


func setup(p: Player) -> void:
	player = p


func is_carrying() -> bool:
	return held_id != ""


## Item ids currently lying on the ground.
func items_on_ground() -> Array:
	return _pickups.keys()


func pickup_of(item_id: String) -> Interactable:
	return _pickups.get(item_id, null) as Interactable


## Put an item on the ground at `pos` (world space, floor level). E picks it up.
func place(item_id: String, pos: Vector3, yaw := 0.0) -> Interactable:
	remove(item_id)
	var it := Interactable.new()
	it.prompt_text = "E  -  pick up the %s" % item_label
	it.position = pos + Vector3.UP * 0.5
	var cs := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = pickup_radius
	cs.shape = sph
	it.add_child(cs)
	var prop := _make()
	prop.position = Vector3(0, -0.5, 0)
	prop.rotation.y = yaw
	it.add_child(prop)
	add_child(it)
	it.interacted.connect(_on_pickup_used.bind(item_id))
	_pickups[item_id] = it
	return it


## Take an item off the ground without carrying it (scripted).
func remove(item_id: String) -> void:
	var it: Interactable = _pickups.get(item_id, null)
	if it and is_instance_valid(it):
		it.queue_free()
	_pickups.erase(item_id)


## Start carrying. Fails (false) if the hands are full or the player is dead.
func pick_up(item_id: String) -> bool:
	if is_carrying() or player == null or player.dead:
		return false
	remove(item_id)
	held_id = item_id
	held = _make()
	_no_shadows(held)
	held.position = hold_offset
	held.rotation = hold_rotation
	player.camera.add_child(held)
	player.speed_mult *= speed_mult
	player.noise_mult *= noise_mult
	_saved_sprint = player.can_sprint
	if not allow_sprint:
		player.can_sprint = false
	picked_up.emit(item_id)
	return true


## Put the held item down in front of the player. Returns the ground pickup.
func drop() -> Interactable:
	if not is_carrying() or player == null:
		return null
	var id := held_id
	_release()
	var fwd := -player.global_transform.basis.z
	fwd.y = 0.0
	var pos := _ground(player.global_position + fwd.normalized() * 0.6)
	var it := place(id, pos, player.rotation.y)
	dropped.emit(id, it)
	return it


## Hand the item over (delivered, used up): stop carrying, no ground prop.
func take() -> String:
	var id := held_id
	if is_carrying():
		_release()
	return id


# ---------------------------------------------------------------- internals

func _make() -> Node3D:
	if make_prop.is_valid():
		return make_prop.call() as Node3D
	return make_jerrycan()


func _release() -> void:
	if held and is_instance_valid(held):
		held.queue_free()
	held = null
	held_id = ""
	if player and is_instance_valid(player):
		player.speed_mult /= speed_mult
		player.noise_mult /= noise_mult
		player.can_sprint = _saved_sprint


func _ground(p: Vector3) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.0, p + Vector3.DOWN * 2.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return Vector3(p.x, player.global_position.y, p.z)
	return hit["position"]


func _no_shadows(n: Node) -> void:
	if n is GeometryInstance3D:
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in n.get_children():
		_no_shadows(c)


func _on_pickup_used(_src: Interactable, item_id: String) -> void:
	if is_carrying():
		get_tree().call_group("hud", "show_hint", "Your hands are full. One at a time.", 2.5)
		return
	pick_up(item_id)


func _process(delta: float) -> void:
	if not is_carrying() or player == null or not is_instance_valid(player):
		return
	if player.dead:
		return
	if not allow_torch and player.flashlight_on:
		player.flashlight_on = false
	if can_drop and not player.frozen and Input.is_action_just_pressed(DROP_ACTION):
		drop()
		return
	# Swing with each step.
	var hs := Vector2(player.velocity.x, player.velocity.z).length()
	_sway += delta * hs * 2.2
	var amp := clampf(hs / 2.0, 0.0, 1.0)
	if held:
		held.position = hold_offset + Vector3(sin(_sway * 0.5) * 0.012, -absf(sin(_sway)) * 0.025, 0.0) * amp
		held.rotation = hold_rotation + Vector3(0.0, 0.0, sin(_sway * 0.5) * 0.05 * amp)


func _exit_tree() -> void:
	if is_carrying():
		_release()


# ---------------------------------------------------------------- props

## A steel jerrycan, ~0.45 m tall, origin at its base.
static func make_jerrycan(color := Color(0.42, 0.07, 0.05)) -> Node3D:
	var root := Node3D.new()
	var paint := Mats.flat(color, 0.55, 0.35)
	var dark := Mats.flat(color.darkened(0.45), 0.6, 0.3)
	var steel := Mats.flat(Color(0.5, 0.5, 0.48), 0.35, 0.8)
	_part(root, Vector3(0.16, 0.42, 0.33), Vector3(0, 0.21, 0), paint)
	# Pressed X on both faces.
	for s in [-1.0, 1.0]:
		for a in [0.9, -0.9]:
			var x := _part(root, Vector3(0.01, 0.46, 0.025), Vector3(s * 0.082, 0.21, 0), dark)
			x.rotation.x = a
	# Three-bar handle on top.
	_part(root, Vector3(0.05, 0.03, 0.2), Vector3(0, 0.49, -0.04), dark)
	for z in [-0.12, 0.0, 0.04]:
		_part(root, Vector3(0.04, 0.07, 0.025), Vector3(0, 0.455, z), dark)
	# Spout cap at the front corner.
	var spout := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.028
	cm.bottom_radius = 0.032
	cm.height = 0.07
	spout.mesh = cm
	spout.material_override = steel
	spout.position = Vector3(0, 0.44, 0.12)
	spout.rotation.x = 0.5
	root.add_child(spout)
	return root


static func _part(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi
