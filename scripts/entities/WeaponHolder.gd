extends Node3D

## WeaponHolder - Manages weapon model display and animations

@onready var pivot: Node3D = %WeaponPivot

var current_weapon: Node3D = null
var weapon_data: Dictionary = {}

func set_weapon(weapon_scene: PackedScene, data: Dictionary) -> void:
	if current_weapon:
		current_weapon.queue_free()
		current_weapon = null
	
	if weapon_scene:
		current_weapon = weapon_scene.instantiate()
		pivot.add_child(current_weapon)
		weapon_data = data
		
		# Apply weapon-specific offset
		if data.has("hold_offset"):
			pivot.position = data.hold_offset
		if data.has("hold_rotation"):
			pivot.rotation = data.hold_rotation

func play_animation(anim_name: String, speed: float = 1.0) -> void:
	if current_weapon and current_weapon.has_node("AnimationPlayer"):
		var anim_player = current_weapon.get_node("AnimationPlayer")
		if anim_player and anim_player.has_animation(anim_name):
			anim_player.play(anim_name)
			anim_player.playback_speed = speed

func stop_animation() -> void:
	if current_weapon and current_weapon.has_node("AnimationPlayer"):
		current_weapon.get_node("AnimationPlayer").stop()

func get_muzzle_position() -> Vector3:
	if current_weapon:
		var muzzle = current_weapon.find_child("Muzzle", true, false)
		if muzzle and muzzle is Node3D:
			return muzzle.global_position
	return pivot.global_position

func get_muzzle_direction() -> Vector3:
	if current_weapon:
		var muzzle = current_weapon.find_child("Muzzle", true, false)
		if muzzle and muzzle is Node3D:
			return -muzzle.global_transform.basis.z
	return -pivot.global_transform.basis.z

func add_attachment(slot: String, attachment_scene: PackedScene) -> void:
	if current_weapon:
		var attach_point = current_weapon.find_child(slot, true, false)
		if attach_point and attach_point is Node3D:
			var attachment = attachment_scene.instantiate()
			attach_point.add_child(attachment)

func remove_attachment(slot: String) -> void:
	if current_weapon:
		var attach_point = current_weapon.find_child(slot, true, false)
		if attach_point:
			for child in attach_point.get_children():
				child.queue_free()