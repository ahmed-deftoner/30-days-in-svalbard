extends Area3D
class_name SmokeZone
## A bank of smoke (part of the Blaze fire system).
##
##   var s := SmokeZone.new()
##   s.size = Vector3(8, 4, 5)      # box, centred on the node, bottom at y - size.y/2
##   s.toxic = true                 # hurts after toxic_after seconds inside
##   parent.add_child(s); s.global_position = ...
##
## "Smoke hides you": an invisible blocker on the sight layer (bit 8, the layer
## survivors use, which only vampire sight rays test) fills the box, so a
## vampire cannot see anyone inside it or behind it. Nothing walks into it:
## player, survivors and vampires only collide with layer 1. A vampire that is
## itself inside the smoke can still see, and close-range senses and noise
## still work. It does NOT count as a hide zone (survivors would run off to
## crawlspaces); SmokeZone.in_smoke(player) tells the HUD.
##
## "Thick smoke hurts": the player builds up exposure while inside toxic smoke.
## After toxic_after seconds it costs health (crouching, under the smoke, cuts
## it to 40%) and they cough every few seconds: a noise vampires can hear.
## Exposure eases off again once they are out of it.

const SIGHT_LAYER := 8

var size := Vector3(6.0, 4.0, 6.0)
## Visual thickness (fog density and particle count).
var density := 1.0
var toxic := false
var toxic_after := 6.0
var damage_per_sec := 1.6
var cough_noise := 9.0
## Particle drift (world space, metres per second²): the wind.
var drift := Vector3(0.35, 0.0, 0.1)
var visual := true
var blocks_sight := true

var _inside := false
var _player: Player
var _cough: AudioStreamPlayer
var _fog: FogVolume
var _blocker: StaticBody3D


## True while the player (or any node that took the meta) is in smoke.
static func in_smoke(p: Node) -> bool:
	return p != null and int(p.get_meta("smoke_zones", 0)) > 0


## Seconds of smoke the player has breathed (eases off outside smoke).
static func exposure(p: Node) -> float:
	if p == null:
		return 0.0
	var t: float = p.get_meta("smoke_t", 0.0)
	var last: int = p.get_meta("smoke_last", 0)
	var gap := (Time.get_ticks_msec() - last) / 1000.0
	return maxf(0.0, t - maxf(0.0, gap - 0.2) * 1.5)


func _ready() -> void:
	collision_layer = 0
	collision_mask = 2
	monitorable = false
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	add_child(cs)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

	if blocks_sight:
		_blocker = StaticBody3D.new()
		_blocker.collision_layer = SIGHT_LAYER
		_blocker.collision_mask = 0
		var bcs := CollisionShape3D.new()
		var bb := BoxShape3D.new()
		bb.size = size * Vector3(0.9, 1.0, 0.9)
		bcs.shape = bb
		_blocker.add_child(bcs)
		add_child(_blocker)

	if visual:
		_build_visual()

	_cough = AudioStreamPlayer.new()
	_cough.stream = Sfx.get_stream("day14_cough")
	_cough.volume_db = -4.0
	add_child(_cough)


func _build_visual() -> void:
	_fog = FogVolume.new()
	_fog.size = size * Vector3(1.05, 1.1, 1.05)
	_fog.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	var fm := FogMaterial.new()
	fm.density = 0.55 * density
	fm.albedo = Color(0.36, 0.34, 0.32)
	fm.height_falloff = 0.25
	fm.edge_fade = 0.35
	_fog.material = fm
	add_child(_fog)

	var p := GPUParticles3D.new()
	var vol := size.x * size.z
	p.amount = clampi(int(vol / 5.0 * density), 6, 28)
	p.lifetime = 7.0
	p.preprocess = 7.0
	p.visibility_aabb = AABB(-size / 2.0 - Vector3(6, 2, 6), size + Vector3(12, 6, 12))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(size.x * 0.45, size.y * 0.3, size.z * 0.45)
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 60.0
	pm.initial_velocity_min = 0.05
	pm.initial_velocity_max = 0.3
	pm.gravity = drift
	pm.damping_min = 0.2
	pm.damping_max = 0.4
	pm.scale_min = 2.2
	pm.scale_max = 3.8
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.6))
	sc.add_point(Vector2(1, 1.3))
	var sct := CurveTexture.new()
	sct.curve = sc
	pm.scale_curve = sct
	pm.color_ramp = Blaze.ramp([0.0, 0.25, 0.7, 1.0], [Color(0.3, 0.29, 0.28, 0.0), Color(0.3, 0.29, 0.28, 0.42 * clampf(density, 0.3, 1.5)), Color(0.26, 0.25, 0.24, 0.3 * clampf(density, 0.3, 1.5)), Color(0.22, 0.22, 0.22, 0.0)])
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 1.0)
	var m := StandardMaterial3D.new()
	m.albedo_texture = Town._soft_dot()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 1.0
	m.disable_receive_shadows = true
	q.material = m
	p.draw_pass_1 = q
	add_child(p)


## Fade the smoke away (and stop it hiding anyone) over `seconds`.
func clear(seconds := 6.0) -> void:
	blocks_sight = false
	if _blocker:
		_blocker.queue_free()
		_blocker = null
	toxic = false
	for c in find_children("*", "GPUParticles3D", true, false):
		(c as GPUParticles3D).emitting = false
	if _fog:
		var t := create_tween()
		t.tween_property(_fog.material, "density", 0.0, seconds)
	get_tree().create_timer(seconds + 0.5, false).timeout.connect(queue_free)


func _on_body_entered(body: Node3D) -> void:
	var p := body as Player
	if p and not _inside:
		_inside = true
		_player = p
		p.set_meta("smoke_zones", int(p.get_meta("smoke_zones", 0)) + 1)


func _on_body_exited(body: Node3D) -> void:
	var p := body as Player
	if p and _inside:
		_inside = false
		p.set_meta("smoke_zones", maxi(0, int(p.get_meta("smoke_zones", 0)) - 1))


func _exit_tree() -> void:
	if _inside and is_instance_valid(_player):
		_inside = false
		_player.set_meta("smoke_zones", maxi(0, int(_player.get_meta("smoke_zones", 0)) - 1))


func _physics_process(delta: float) -> void:
	if not toxic or not _inside or not is_instance_valid(_player):
		return
	var p := _player
	if p.dead or p.frozen:
		return
	# Overlapping toxic zones count once per frame.
	var frame := Engine.get_physics_frames()
	if int(p.get_meta("smoke_frame", -1)) == frame:
		return
	p.set_meta("smoke_frame", frame)
	var t := SmokeZone.exposure(p) + delta
	p.set_meta("smoke_t", t)
	p.set_meta("smoke_last", Time.get_ticks_msec())
	if t < toxic_after:
		return
	var dmg := damage_per_sec * delta * (0.4 if p.crouching else 1.0)
	p.health -= dmg
	if p.health <= 0.5:
		p.set_meta("smoke_death", true)
		p.take_damage(10.0)
		return
	var cough_t: float = p.get_meta("cough_t", 0.0) - delta
	if cough_t <= 0.0:
		cough_t = randf_range(2.6, 4.6) * (1.5 if p.crouching else 1.0)
		_cough.pitch_scale = randf_range(0.9, 1.08)
		_cough.play()
		var r := cough_noise * (0.6 if p.crouching else 1.0)
		get_tree().call_group("vampires", "hear_noise", p.global_position, r)
	p.set_meta("cough_t", cough_t)
