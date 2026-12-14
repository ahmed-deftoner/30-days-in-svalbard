extends Vampire
class_name Day08Turned
## Day 8: the survivor after the turn. Same creature rig and voice as the pack.
## direct = true: a cramped-space chase (the attic) that steers straight at the
## player without the navmesh, after a short moment rising. Hits a little softer
## than a full-grown one. direct = false: ordinary pack AI (see go_feral()).

const DIRECT_SPEED := 3.1
const DIRECT_DAMAGE := 26.0

var direct := false
var rise_time := 1.6
var _side := Vector3.ZERO
var _side_t := 0.0
var _blocked_t := 0.0


## Switch to the normal pack AI and start hunting the player.
func go_feral(loud: bool) -> void:
	direct = false
	target = player
	if player:
		last_known = player.global_position
	state = State.PATROL
	_set_state(State.HUNT, loud)


func _physics_process(delta: float) -> void:
	if not direct:
		super._physics_process(delta)
		return
	if player == null or not is_instance_valid(player):
		return
	state = State.HUNT
	target = player
	awareness = 1.0
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = 0.0
	if rise_time > 0.0:
		rise_time -= delta
		velocity.x = 0.0
		velocity.z = 0.0
		_face(player.global_position, delta)
		move_and_slide()
		return
	_attack_cd -= delta
	var to := player.global_position - global_position
	to.y = 0.0
	var dist := to.length()
	var horiz := Vector3.ZERO
	if dist > 1.2 and not player.dead:
		horiz = to / dist * DIRECT_SPEED
	# Pinned on a crate or a mattress pile: slide sideways for a moment.
	if _side_t > 0.0:
		_side_t -= delta
		horiz = (_side + horiz.normalized() * 0.4).normalized() * DIRECT_SPEED
	_face(player.global_position, delta)
	velocity.x = move_toward(velocity.x, horiz.x, 25.0 * delta)
	velocity.z = move_toward(velocity.z, horiz.z, 25.0 * delta)
	move_and_slide()
	if horiz.length() > 0.5 and Vector2(velocity.x, velocity.z).length() < 0.6:
		_blocked_t += delta
		if _blocked_t > 0.3:
			_blocked_t = 0.0
			var f := horiz.normalized()
			_side = Vector3(-f.z, 0.0, f.x) * (1.0 if randf() < 0.5 else -1.0)
			_side_t = 0.7
	else:
		_blocked_t = 0.0
	if dist < ATTACK_RANGE and _attack_cd <= 0.0 and not player.dead \
			and absf(player.global_position.y - global_position.y) < 1.5:
		_attack_cd = 1.3
		_attack_anim = 1.0
		player.take_damage(DIRECT_DAMAGE)
