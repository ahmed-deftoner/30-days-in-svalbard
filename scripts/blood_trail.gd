extends Node
class_name BloodTrail
## Bleeding (Day 10 onward). Add it as a child of the Player:
##     var trail := BloodTrail.new()
##     trail.town = town              # optional: reuses the town's blood textures
##     player.add_child(trail)
##     trail.start()                  # ... trail.stop() once bandaged
##
## While bleeding it:
##   - drops blood decals behind the player (more while sprinting, a pool when still),
##   - leaks a scent the pack follows like a noise you can't switch off:
##       * every scent tick, any vampire near a fresh drop is sent (hear_noise) to the
##         freshest drop it can smell, so it works its way along the trail to you;
##       * the newest drop also "calls" softly (pulse_radius) like a footstep,
##   - drains health slowly. With can_kill the player can bleed out (bled_out fires
##     first, then the player dies through take_damage).
## Only the public vampire API is used (hear_noise, state); anything in the
## "vampires" group with a hear_noise(pos, radius) method takes part.

signal dropped(pos: Vector3)
signal trail_found(vampire: Node3D)
signal bled_out

## Metres walked between drops, and seconds between drops while standing still.
var drop_spacing := 1.3
var idle_drop_time := 3.5
## Health lost per second while bleeding (x sprint_drain_mult while sprinting).
var drain_per_sec := 0.1
var sprint_drain_mult := 2.0
## If false the drain stops at drain_floor; if true the player can bleed out.
var can_kill := false
var drain_floor := 10.0
## Scent: how often the pack checks the trail, how close a vampire must be to a drop
## to pick it up, how long a drop stays fresh, and the soft call of the newest drop.
var scent_interval := 3.0
var sniff_range := 7.5
## Chance per scent tick that a vampire near the trail actually picks it up.
var follow_chance := 0.8
var scent_life := 45.0
var pulse_radius := 5.0
## Oldest decals are removed past this many.
var max_decals := 160

var player: Player
var town: Town
## Where decals go (defaults to the player's parent, i.e. the day).
var decal_parent: Node

var drops: Array[Dictionary] = []      # {pos: Vector3, t: float, idx: int}, oldest first
var _bleeding := false
var _clock := 0.0
var _drop_count := 0
var _last_drop := Vector3.INF
var _idle_t := 0.0
var _scent_t := 0.0
var _followed := {}                     # vampire instance id -> idx of the last drop it was sent to
var _decals: Array[Decal] = []
var _rng := RandomNumberGenerator.new()

static var _tex: Array[Texture2D] = []


func _ready() -> void:
	_rng.randomize()
	if player == null:
		player = get_parent() as Player
	if decal_parent == null and player != null:
		decal_parent = player.get_parent()


# ------------------------------------------------------------------ API

func start() -> void:
	if _bleeding:
		return
	_bleeding = true
	_idle_t = 0.0
	_scent_t = scent_interval * 0.5
	_last_drop = Vector3.INF
	_ensure_textures()


func stop() -> void:
	_bleeding = false


func is_bleeding() -> bool:
	return _bleeding


## The newest drop's position, or Vector3.INF if there are none.
func freshest_drop() -> Vector3:
	return Vector3.INF if drops.is_empty() else drops[drops.size() - 1]["pos"]


## Drops still carrying scent.
func fresh_drops() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d in drops:
		if _clock - float(d["t"]) <= scent_life:
			out.append(d)
	return out


# ---------------------------------------------------------------- update

func _physics_process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	_clock += delta
	if not _bleeding or player.dead or player.frozen:
		return

	# Health drain.
	var drain := drain_per_sec * (sprint_drain_mult if player.sprinting else 1.0) * delta
	if can_kill:
		player.health -= drain
		if player.health <= 0.0:
			player.health = 0.0
			_bleeding = false
			bled_out.emit()
			player.take_damage(1.0)
			return
	elif player.health > drain_floor:
		player.health = maxf(drain_floor, player.health - drain)

	# Drops: one every drop_spacing metres (closer together while sprinting),
	# and a pool every idle_drop_time seconds when standing still.
	var feet := player.global_position
	var spacing := drop_spacing * (0.7 if player.sprinting else 1.0)
	if _last_drop == Vector3.INF:
		_drop(feet, 0.0, false)
	else:
		var moved := Vector2(feet.x - _last_drop.x, feet.z - _last_drop.z)
		if moved.length() >= spacing:
			_drop(feet, atan2(-moved.y, moved.x), true)
			_idle_t = 0.0
		else:
			_idle_t += delta
			if _idle_t >= idle_drop_time:
				_idle_t = 0.0
				_drop(feet, _rng.randf() * TAU, false)

	# Scent.
	_scent_t -= delta
	if _scent_t <= 0.0:
		_scent_t = scent_interval
		_spread_scent()


func _spread_scent() -> void:
	if drops.is_empty():
		return
	for v in get_tree().get_nodes_in_group("vampires"):
		var n := v as Node3D
		if n == null or not n.has_method("hear_noise"):
			continue
		if n is Vampire and (n as Vampire).state == Vampire.State.HUNT:
			continue
		# Freshest drop it can smell from where it stands.
		var hit := -1
		for i in range(drops.size() - 1, -1, -1):
			var d: Dictionary = drops[i]
			if _clock - float(d["t"]) > scent_life:
				break
			if (d["pos"] as Vector3).distance_to(n.global_position) <= sniff_range:
				hit = i
				break
		if hit < 0 or _rng.randf() > follow_chance:
			continue
		var drop: Dictionary = drops[hit]
		var key := n.get_instance_id()
		var idx: int = drop["idx"]
		if int(_followed.get(key, -1)) >= idx:
			continue
		var first := not _followed.has(key)
		_followed[key] = idx
		var pos: Vector3 = drop["pos"]
		n.call("hear_noise", pos, n.global_position.distance_to(pos) + 0.5)
		if first:
			trail_found.emit(n)
	# The newest drop calls like a soft footstep.
	get_tree().call_group("vampires", "hear_noise", freshest_drop(), pulse_radius)


func _drop(pos: Vector3, yaw: float, moving: bool) -> void:
	_last_drop = pos
	var idx := _drop_count
	_drop_count += 1
	drops.append({"pos": pos, "t": _clock, "idx": idx})
	# Keep the list bounded: anything well past its scent life can go.
	while drops.size() > 400 or (drops.size() > 1 and _clock - float(drops[0]["t"]) > scent_life * 2.0):
		drops.pop_front()
	_place_decal(pos, yaw, moving)
	dropped.emit(pos)


func _place_decal(pos: Vector3, yaw: float, moving: bool) -> void:
	if decal_parent == null or _tex.is_empty():
		return
	var dc := Decal.new()
	var sz: float
	if moving:
		dc.texture_albedo = _tex[2]
		sz = _rng.randf_range(0.45, 0.75)
		# The streak runs along the texture (decal) X axis: line it up with the step.
		dc.size = Vector3(sz, 0.8, sz * 0.45)
		dc.rotation.y = yaw + _rng.randf_range(-0.3, 0.3)
	else:
		dc.texture_albedo = _tex[_rng.randi() % 2]
		sz = _rng.randf_range(0.5, 0.9)
		dc.size = Vector3(sz, 0.8, sz)
		dc.rotation.y = _rng.randf() * TAU
	var side := Vector3(_rng.randf_range(-0.15, 0.15), 0.0, _rng.randf_range(-0.15, 0.15))
	dc.albedo_mix = 0.92
	dc.cull_mask = 1
	decal_parent.add_child(dc)
	dc.global_position = pos + side + Vector3(0, 0.15, 0)
	_decals.append(dc)
	while _decals.size() > max_decals:
		var old: Decal = _decals.pop_front()
		if is_instance_valid(old):
			old.queue_free()


func _ensure_textures() -> void:
	if not _tex.is_empty():
		return
	if town != null:
		_tex.append(town.make_blood_texture(9101, false))
		_tex.append(town.make_blood_texture(9102, false))
		_tex.append(town.make_blood_texture(9103, true))
	else:
		for i in 3:
			_tex.append(_small_texture(9101 + i, i == 2))


## Fallback when there's no town: a quick 64 px splatter.
static func _small_texture(seed_value: int, trail: bool) -> ImageTexture:
	var r := RandomNumberGenerator.new()
	r.seed = seed_value
	var size := 64
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := Vector2(size / 2.0, size / 2.0)
	for i in 18:
		var p: Vector2
		var rad: float
		if trail:
			p = Vector2(r.randf_range(6, size - 6), c.y + r.randf_range(-4, 4))
			rad = r.randf_range(1, 4)
		else:
			p = c + Vector2(r.randf_range(-1, 1), r.randf_range(-1, 1)).normalized() * pow(r.randf(), 1.6) * 26.0
			rad = r.randf_range(1, 7)
		for y in range(maxi(0, int(p.y - rad)), mini(size, int(p.y + rad) + 1)):
			for x in range(maxi(0, int(p.x - rad)), mini(size, int(p.x + rad) + 1)):
				if Vector2(x, y).distance_to(p) <= rad:
					img.set_pixel(x, y, Color(0.24, 0.005, 0.01, 0.9))
	return ImageTexture.create_from_image(img)
