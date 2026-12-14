extends Node
class_name LightShy
## Makes any Node3D react to the player's torch. Add it as a child of the thing
## that should notice the beam (a Child, a survivor, a prop, a creature):
##
##     var shy := LightShy.new()
##     shy.points = [Vector3(0, 0.6, 0), Vector3(0, 1.0, 0)]   # local sample points
##     kid.add_child(shy)
##     shy.lit_up.connect(func(): kid.scream())
##
## Every physics frame it tests whether the torch cone reaches any sample point:
## the torch is on, the point is within the SpotLight3D's spot_range and
## spot_angle (scaled by range_scale / angle_scale), and a raycast from the lamp
## to the point is not blocked by world geometry (layer 1).
##
## Signals:
##   lit_up         the beam has rested on it for `exposure` seconds (then waits
##                  `cooldown` seconds before it can fire again)
##   lit_changed(lit)   every change between lit and dark (no exposure/cooldown)
##
## LightShy.is_lit(player, world_point) is the same test as a static helper, for
## code that only needs a yes/no answer.

signal lit_up
signal lit_changed(lit: bool)

## Local points on the parent to test. Any one in the beam counts.
var points: Array[Vector3] = [Vector3(0, 1.0, 0)]
## How long the beam must rest on it before lit_up fires (a quick sweep past
## shorter than this is forgiven).
var exposure := 0.12
## Seconds after lit_up before it can fire again.
var cooldown := 4.0
## Scale the torch's reach / cone for this listener (e.g. 0.9 = needs the
## brighter middle of the beam).
var range_scale := 1.0
var angle_scale := 1.0
## Turn off to stop reacting without removing the node.
var active := true

var lit := false
var player: Player
var _exposed := 0.0
var _cd := 0.0


func _ready() -> void:
	player = get_tree().get_first_node_in_group("player") as Player


func _physics_process(delta: float) -> void:
	_cd = maxf(0.0, _cd - delta)
	if player == null or not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player") as Player
		return
	var host := get_parent() as Node3D
	var now := false
	if active and host != null and host.is_inside_tree():
		for p in points:
			if is_lit(player, host.to_global(p), range_scale, angle_scale):
				now = true
				break
	if now != lit:
		lit = now
		lit_changed.emit(lit)
	if lit:
		_exposed += delta
		if _exposed >= exposure and _cd <= 0.0:
			_cd = cooldown
			_exposed = 0.0
			lit_up.emit()
	else:
		_exposed = 0.0


## True if the player's torch is on and its cone reaches `point` unobstructed.
static func is_lit(p: Player, point: Vector3, range_scale := 1.0, angle_scale := 1.0) -> bool:
	if p == null or p.dead or not p.flashlight_on or p.flashlight == null or not p.flashlight.visible:
		return false
	var lamp := p.flashlight.global_transform
	var to := point - lamp.origin
	var dist := to.length()
	if dist > p.flashlight.spot_range * range_scale or dist < 0.01:
		return false
	var fwd := -lamp.basis.z.normalized()
	if fwd.angle_to(to / dist) > deg_to_rad(p.flashlight.spot_angle * angle_scale):
		return false
	var q := PhysicsRayQueryParameters3D.create(lamp.origin, point, 1)
	q.exclude = [p.get_rid()]
	return p.get_world_3d().direct_space_state.intersect_ray(q).is_empty()
