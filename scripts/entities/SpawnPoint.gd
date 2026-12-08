extends Node3D

## SpawnPoint - Player spawn point for different game modes

class_name SpawnPoint

signal player_spawned(player_id: int)

@export var team: int = -1  # -1 = any, 0 = alpha, 1 = bravo
@export var radius: float = 5.0
@export var priority: int = 0  # Higher = preferred

var occupied: bool = false
var occupants: Array[int] = []

func _ready() -> void:
	var area = get_node("Area3D")
	if area:
		area.body_entered.connect(_on_body_entered)
		area.body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group("players"):
		occupied = true
		occupants.append(body.get_instance_id())

func _on_body_exited(body: Node3D) -> void:
	if body.is_in_group("players"):
		occupants.erase(body.get_instance_id())
		if occupants.is_empty():
			occupied = false

func is_available(for_team: int) -> bool:
	if team >= 0 and for_team != team:
		return false
	return not occupied

func get_spawn_position() -> Vector3:
	# Return random position within radius
	var angle = randf() * TAU
	var dist = randf() * radius * 0.8
	return global_position + Vector3(cos(angle), 0, sin(angle)) * dist

func get_spawn_rotation() -> float:
	return global_rotation.y

func reserve() -> void:
	occupied = true

func release() -> void:
	occupied = false