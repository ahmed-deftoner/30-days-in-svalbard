extends OmniLight3D
class_name FireLight
## Warm light that breathes like a fire (smooth, not on/off like FlickerLight).

var base_energy := 1.6
var _t := 0.0
var _seed := 0.0


func _ready() -> void:
	_seed = randf() * 100.0


func _process(delta: float) -> void:
	_t += delta
	var n := sin(_t * 7.3 + _seed) * 0.12 + sin(_t * 13.1 + _seed * 2.0) * 0.08 + sin(_t * 23.7) * 0.05
	light_energy = base_energy * (0.85 + n + randf() * 0.06)
