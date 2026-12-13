extends Area3D
class_name Interactable
## Something the player can use with E while standing near it.

signal interacted(source: Interactable)

var prompt_text := "E  -  use"
var spin_node: Node3D
var player_inside := false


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
	if player_inside and Input.is_action_just_pressed("interact"):
		interacted.emit(self)
