extends Node3D

## TreePine - Simple pine tree prop for Quest-Shooter

class_name TreePine

func _ready() -> void:
	# Randomize scale and rotation for variety
	scale = Vector3.ONE * (0.8 + randf() * 0.4)
	rotation.y = randf() * TAU