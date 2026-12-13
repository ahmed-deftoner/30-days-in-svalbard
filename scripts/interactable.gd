extends Area3D
class_name Interactable
## Something the player can use with E while standing near it.

signal interacted(source: Interactable)

var prompt_text := "E  -  use"
var spin_node: Node3D
var player_inside := false
var enabled := true
## > 0: the player must hold E this many seconds (progress shows in the prompt).
var hold_time := 0.0
var progress := 0.0
## Optional: noise radius emitted every 0.5 s while holding (hammering, pumping).
var hold_noise := 0.0
var _noise_t := 0.0


func _ready() -> void:
	add_to_group("interactables")
	collision_layer = 0
	collision_mask = 2
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _on_body_entered(body: Node3D) -> void:
	if body is Player:
		player_inside = true


func _on_body_exited(body: Node3D) -> void:
	if body is Player:
		player_inside = false


func _process(delta: float) -> void:
	if spin_node:
		spin_node.rotate_y(delta * 1.2)
	if not enabled or not player_inside:
		progress = 0.0
		return
	if hold_time <= 0.0:
		if Input.is_action_just_pressed("interact"):
			interacted.emit(self)
		return
	if Input.is_action_pressed("interact"):
		progress += delta
		if hold_noise > 0.0:
			_noise_t -= delta
			if _noise_t <= 0.0:
				_noise_t = 0.5
				get_tree().call_group("vampires", "hear_noise", global_position, hold_noise)
		if progress >= hold_time:
			progress = 0.0
			interacted.emit(self)
	else:
		progress = maxf(0.0, progress - delta * 2.0)
