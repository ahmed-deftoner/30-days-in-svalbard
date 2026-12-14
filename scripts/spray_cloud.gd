extends Node3D
class_name SprayCloud
## A bear-spray burst: an orange mist that drifts forward, spreads and hangs for a
## few seconds. Any vampire it touches chokes (Vampire.spray_hit) once.

const LIFE := 3.6
const SLOW_TIME := 4.0

var _vel := Vector3.ZERO
var _age := 0.0
var _hit := {}
var _radius := 0.7
var _particles: CPUParticles3D
var _hiss: AudioStreamPlayer3D


func launch(dir: Vector3) -> void:
	_vel = dir.normalized() * 6.5
	_particles.direction = dir.normalized()
	_particles.emitting = true
	_hiss.play()


func _ready() -> void:
	_particles = CPUParticles3D.new()
	_particles.emitting = false
	_particles.one_shot = true
	_particles.amount = 90
	_particles.lifetime = 2.6
	_particles.explosiveness = 0.55
	_particles.local_coords = false
	_particles.spread = 16.0
	_particles.initial_velocity_min = 3.0
	_particles.initial_velocity_max = 6.5
	_particles.damping_min = 3.0
	_particles.damping_max = 4.5
	_particles.gravity = Vector3(0, -0.15, 0)
	_particles.scale_amount_min = 0.5
	_particles.scale_amount_max = 1.3
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.3))
	grow.add_point(Vector2(0.5, 1.6))
	grow.add_point(Vector2(1, 2.4))
	_particles.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, Color(1.0, 0.55, 0.3, 0.55))
	fade.set_color(1, Color(0.85, 0.45, 0.3, 0.0))
	_particles.color_ramp = fade

	var quad := QuadMesh.new()
	quad.size = Vector2(0.7, 0.7)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _soft_dot()
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	quad.material = mat
	_particles.mesh = quad
	add_child(_particles)

	_hiss = AudioStreamPlayer3D.new()
	_hiss.stream = Sfx.get_stream("spray_hiss")
	_hiss.volume_db = 2.0
	_hiss.unit_size = 6.0
	add_child(_hiss)


func _physics_process(delta: float) -> void:
	_age += delta
	if _age > LIFE:
		queue_free()
		return
	# The mist's centre drifts forward and slows; stops at walls.
	var step := _vel * delta
	if step.length() > 0.001:
		var q := PhysicsRayQueryParameters3D.create(global_position, global_position + step * 3.0, 1)
		if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			_vel = Vector3.ZERO
		else:
			global_position += step
	_vel = _vel.lerp(Vector3.ZERO, clampf(delta * 2.2, 0.0, 1.0))
	_radius = minf(2.6, _radius + delta * 1.6)
	if _age > LIFE - 0.8:
		_radius = maxf(0.0, _radius - delta * 3.0)

	for v in get_tree().get_nodes_in_group("vampires"):
		if _hit.has(v) or not v.has_method("spray_hit"):
			continue
		var n := v as Node3D
		var chest := n.global_position + Vector3.UP * 1.2
		if chest.distance_to(global_position) <= _radius + 0.4:
			_hit[v] = true
			v.spray_hit(SLOW_TIME)


static func _soft_dot() -> ImageTexture:
	var size := 32
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var d := Vector2(x - size / 2.0 + 0.5, y - size / 2.0 + 0.5).length() / (size / 2.0)
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	return ImageTexture.create_from_image(img)
