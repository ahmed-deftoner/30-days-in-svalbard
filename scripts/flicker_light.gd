extends OmniLight3D
class_name FlickerLight
## A dying light that stutters on and off.

var base_energy := 1.5
var _t := 0.0


func _process(delta: float) -> void:
	_t -= delta
	if _t <= 0.0:
		_t = randf_range(0.03, 0.3)
		light_energy = base_energy if randf() > 0.3 else base_energy * randf_range(0.0, 0.3)
