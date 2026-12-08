extends CharacterBody3D

## PlayerController - Full player controller for Quest-Shooter
## Supports VR (Meta Quest 3), desktop, and gamepad

signal health_changed(current: int, max: int)
signal stamina_changed(current: float, max: float)
signal ammo_changed(weapon_id: int, current: int, reserve: int)
signal weapon_switched(old_id: int, new_id: int)
signal stance_changed(new_stance: String)
signal entered_vehicle(vehicle_id: int, seat: int)
signal exited_vehicle()
signal interacted(target: Node)
signal died(killer_id: int, cause: String)

enum Stance { STAND, CROUCH, PRONE }
enum MovementMode { WALK, RUN, SPRINT, SWIM, CLIMB, VEHICLE }

@onready var input_manager = InputManager
@onready var game_manager = GameManager
@onready var weapon_manager = WeaponManager
@onready var net_manager = MultiplayerManager

@onready var head: Node3D = %Head
@onready var camera: Camera3D = %Head/Camera3D
@onready var weapon_holder: Node3D = %WeaponHolder
@onready var collision_shape: CollisionShape3D = %CollisionShape3D
@onready var footstep_player: AudioStreamPlayer3D = %FootstepPlayer
@onready var weapon_sounds: AudioStreamPlayer3D = %WeaponSounds
@onready var voice_chat: AudioStreamPlayer3D = %VoiceChat

var network_id: int = 0
var is_local: bool = false
var is_server: bool = false

var health: int = 100
var max_health: int = 100
var armor: int = 0
var stamina: float = 100.0
var max_stamina: float = 100.0

var current_stance: Stance = Stance.STAND
var target_stance: Stance = Stance.STAND
var movement_mode: MovementMode = MovementMode.WALK

var current_weapon_id: int = -1
var weapons: Array[int] = []  # weapon instance IDs
var weapon_switch_cooldown: float = 0.0

var wish_direction: Vector3 = Vector3.ZERO
var look_rotation: Vector2 = Vector2.ZERO  # x=yaw, y=pitch

var grounded: bool = false
var was_grounded: bool = false
var jump_cooldown: float = 0.0

var crouch_height: float = 1.0
var prone_height: float = 0.4
var stand_height: float = 1.8
var current_height: float = 1.8

var walk_speed: float = 3.0
var run_speed: float = 6.0
var sprint_speed: float = 9.0
var crouch_speed: float = 1.5
var prone_speed: float = 0.8
var air_acceleration: float = 2.0
var ground_acceleration: float = 15.0
var ground_deceleration: float = 20.0
var jump_velocity: float = 6.0
var gravity: float = 9.81 * 2.0  # Stronger gravity for gameplay

var step_timer: float = 0.0
var step_interval: float = 0.4
var last_footstep_material: String = ""

var interaction_cooldown: float = 0.0
var interaction_range: float = 3.0

var leaning: float = 0.0
var lean_target: float = 0.0
var lean_speed: float = 8.0

var recoil_offset: Vector2 = Vector2.ZERO
var recoil_recovery: float = 15.0

var vr_mode: bool = false
var vr_body: Node3D = null

func _ready() -> void:
	_initialize_player()
	
	# Connect signals
	input_manager.action_pressed.connect(_on_action_pressed)
	input_manager.action_released.connect(_on_action_released)
	input_manager.axis_changed.connect(_on_axis_changed)
	
	weapon_manager.ammo_changed.connect(_on_ammo_changed)
	weapon_manager.weapon_fired.connect(_on_weapon_fired)
	
	if net_manager:
		net_manager.peer_connected.connect(_on_peer_connected)
		net_manager.peer_disconnected.connect(_on_peer_disconnected)
	
	# Set camera as current if local
	if is_local:
		camera.make_current()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		camera.make_current()
	
	# VR setup
	if OS.has_feature("xr"):
		_setup_vr()

func _initialize_player() -> void:
	is_server = net_manager.is_server()
	
	# Apply network sync if not local
	if not is_local:
		set_physics_process(false)
		set_process_input(false)
		collision_shape.disabled = true

func _setup_vr() -> void:
	vr_mode = true
	
	# Create VR body representation
	vr_body = Node3D.new()
	vr_body.name = "VRBody"
	add_child(vr_body)
	
	# Position head at camera height
	head.position = Vector3(0, 1.6, 0)
	
	# Disable mouse capture in VR
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _physics_process(delta: float) -> void:
	if not is_local:
		return
	
	_process_movement(delta)
	_process_stance(delta)
	_process_lean(delta)
	_process_recoil(delta)
	_process_stamina(delta)
	_process_footsteps(delta)
	_process_cooldowns(delta)
	
	# Apply velocity
	move_and_slide()
	grounded = is_on_floor()
	
	# Sync with server
	if net_manager.is_client():
		_send_state_update()

func _process(delta: float) -> void:
	if not is_local:
		_interpolate_state(delta)
		return
	
	_process_camera(delta)
	_process_vr_body(delta)
	_process_interaction(delta)
	_process_voice_chat(delta)

func _process_movement(delta: float) -> void:
	# Get input
	var move_input = input_manager.get_move_vector()
	var look_input = input_manager.get_look_vector()
	
	# Calculate wish direction relative to camera
	var yaw = camera.global_rotation.y
	var forward = Vector3(-sin(yaw), 0, -cos(yaw))
	var right = Vector3(cos(yaw), 0, -sin(yaw))
	
	wish_direction = (forward * move_input.y + right * move_input.x).normalized()
	
	# Determine movement speed based on stance
	var max_speed = _get_max_speed()
	var accel = ground_acceleration if grounded else air_acceleration
	var decel = ground_deceleration if grounded else 0.0
	
	# Apply acceleration
	if wish_direction.length() > 0.1:
		var target_velocity = wish_direction * max_speed
		velocity.x = lerp(velocity.x, target_velocity.x, accel * delta)
		velocity.z = lerp(velocity.z, target_velocity.z, accel * delta)
	else:
		velocity.x = lerp(velocity.x, 0, decel * delta)
		velocity.z = lerp(velocity.z, 0, decel * delta)
	
	# Vertical velocity
	if grounded:
		velocity.y = -1.0  # Small downward force to stay grounded
		if input_manager.is_action_just_pressed("jump") and jump_cooldown <= 0 and current_stance != Stance.PRONE:
			velocity.y = jump_velocity
			jump_cooldown = 0.2
			stamina -= 10.0
	else:
		velocity.y -= gravity * delta
	
	# Sprint handling
	if input_manager.is_action_pressed("sprint") and move_input.y > 0.5 and current_stance == Stance.STAND:
		if stamina > 0:
			movement_mode = MovementMode.SPRINT
			stamina -= delta * 20.0
		else:
			movement_mode = MovementMode.RUN
	elif input_manager.is_action_pressed("move_forward") or input_manager.is_action_pressed("move_backward") or input_manager.is_action_pressed("move_left") or input_manager.is_action_pressed("move_right"):
		movement_mode = MovementMode.RUN
	else:
		movement_mode = MovementMode.WALK

func _get_max_speed() -> float:
	match current_stance:
		Stance.STAND:
			match movement_mode:
				MovementMode.WALK: return walk_speed
				MovementMode.RUN: return run_speed
				MovementMode.SPRINT: return sprint_speed
				_: return walk_speed
		Stance.CROUCH: return crouch_speed
		Stance.PRONE: return prone_speed
	return walk_speed

func _process_stance(delta: float) -> void:
	# Handle stance transitions
	if input_manager.is_action_just_pressed("crouch"):
		if current_stance == Stance.STAND:
			target_stance = Stance.CROUCH
		elif current_stance == Stance.CROUCH:
			target_stance = Stance.STAND
	
	if input_manager.is_action_just_pressed("prone"):
		if current_stance != Stance.PRONE:
			target_stance = Stance.PRONE
		else:
			target_stance = Stance.CROUCH
	
	# Smooth stance transition
	var target_height = _get_stance_height(target_stance)
	current_height = lerp(current_height, target_height, delta * 10.0)
	
	# Update collision shape
	var capsule = collision_shape.shape
	if capsule:
		capsule.height = current_height
		collision_shape.shape = capsule
	
	# Adjust camera height
	var cam_target_y = current_height * 0.9
	head.position.y = lerp(head.position.y, cam_target_y, delta * 15.0)
	
	# Check if stance change completed
	if abs(current_height - target_height) < 0.05:
		if current_stance != target_stance:
			current_stance = target_stance
			stance_changed.emit(str(current_stance))

func _get_stance_height(stance: Stance) -> float:
	match stance:
		Stance.STAND: return stand_height
		Stance.CROUCH: return crouch_height
		Stance.PRONE: return prone_height
	return stand_height

func _process_lean(delta: float) -> void:
	# Lean left/right
	if input_manager.is_action_pressed("move_left") and not input_manager.is_action_pressed("move_right"):
		lean_target = -0.3
	elif input_manager.is_action_pressed("move_right") and not input_manager.is_action_pressed("move_left"):
		lean_target = 0.3
	else:
		lean_target = 0.0
	
	leaning = lerp(leaning, lean_target, delta * lean_speed)
	
	# Apply lean to camera
	camera.position.x = leaning

func _process_recoil(delta: float) -> void:
	# Recover from recoil
	recoil_offset = lerp(recoil_offset, Vector2.ZERO, delta * recoil_recovery)
	
	# Apply to camera
	camera.rotation.x += recoil_offset.y
	camera.rotation.y += recoil_offset.x
	
	# Clamp pitch
	camera.rotation.x = clamp(camera.rotation.x, -1.5, 1.5)

func _process_stamina(delta: float) -> void:
	# Regenerate stamina
	if stamina < max_stamina and movement_mode != MovementMode.SPRINT:
		stamina = min(max_stamina, stamina + delta * 15.0)
	
	stamina_changed.emit(stamina, max_stamina)

func _process_footsteps(delta: float) -> void:
	if not grounded or wish_direction.length() < 0.1:
		step_timer = 0.0
		return
	
	var speed = velocity.length()
	if speed < 1.0:
		step_timer = 0.0
		return
	
	# Adjust step interval based on speed and stance
	var interval = step_interval
	if current_stance == Stance.CROUCH:
		interval *= 1.5
	elif current_stance == Stance.PRONE:
		interval *= 3.0
	elif movement_mode == MovementMode.SPRINT:
		interval *= 0.6
	
	step_timer += delta * (speed / run_speed)
	
	if step_timer >= interval:
		_play_footstep()
		step_timer = 0.0

func _play_footstep() -> void:
	# Determine surface material
	var space_state = PhysicsServer3D.space_get_direct_state(get_world_3d().space)
	var query = PhysicsRayQueryParameters3D.create(global_position, global_position + Vector3(0, -1.5, 0))
	query.collision_mask = 1
	var hit = space_state.intersect_ray(query)
	
	var material = "concrete"
	if hit:
		material = _get_surface_material(hit.collider)
	
	if material != last_footstep_material:
		# Could load different footstep sounds per material
		last_footstep_material = material
	
	footstep_player.play()

func _get_surface_material(collider: Object) -> String:
	if not collider:
		return "concrete"
	
	var meta = collider.get_meta("surface_material", "")
	if meta:
		return meta
	
	# Guess from collision layer or name
	var name = collider.get_name().to_lower()
	if "grass" in name or "dirt" in name:
		return "dirt"
	elif "sand" in name:
		return "sand"
	elif "wood" in name:
		return "wood"
	elif "metal" in name:
		return "metal"
	elif "water" in name:
		return "water"
	
	return "concrete"

func _process_camera(delta: float) -> void:
	if vr_mode:
		return
	
	# Mouse look
	var look_input = input_manager.get_look_vector()
	var sensitivity = input_manager.sensitivity * 0.002
	
	look_rotation.x -= look_input.x * sensitivity
	look_rotation.y -= look_input.y * sensitivity
	look_rotation.y = clamp(look_rotation.y, -1.5, 1.5)
	
	# Apply rotation
	rotation.y = look_rotation.x
	camera.rotation.x = look_rotation.y + recoil_offset.y

func _process_vr_body(delta: float) -> void:
	if not vr_mode or not vr_body:
		return
	
	# Update VR body to follow head
	var head_pos = head.global_position
	var head_rot = head.global_rotation
	
	vr_body.global_position = head_pos - Vector3(0, 1.6, 0)
	vr_body.global_rotation.y = head_rot.y

func _process_interaction(delta: float) -> void:
	if interaction_cooldown > 0:
		interaction_cooldown -= delta
		return
	
	if input_manager.is_action_just_pressed("use"):
		_try_interact()

func _try_interact() -> void:
	# Raycast for interaction
	var from = camera.global_position
	var to = from + camera.global_transform.basis.z * -interaction_range
	
	var space_state = PhysicsServer3D.space_get_direct_state(get_world_3d().space)
	var query = PhysicsRayQueryParameters3D.create(from, to)
	query.collision_mask = 1
	query.exclude = [get_rid()]
	
	var hit = space_state.intersect_ray(query)
	if hit and hit.collider:
		var target = hit.collider
		if target.has_method("interact"):
			target.interact(self)
			interacted.emit(target)
			interaction_cooldown = 0.5

func _process_voice_chat(delta: float) -> void:
	if input_manager.is_action_pressed("voice_push"):
		voice_chat.stream.play()
		# Send voice data
		# multiplayer.send_voice_data(capture_voice())
	else:
		voice_chat.stream.stop()

func _process_cooldowns(delta: float) -> void:
	if jump_cooldown > 0:
		jump_cooldown -= delta
	if weapon_switch_cooldown > 0:
		weapon_switch_cooldown -= delta

func _interpolate_state(delta: float) -> void:
	# Interpolate position/rotation for remote players
	# Would use networked entity data
	pass

func _send_state_update() -> void:
	# Send position, rotation, velocity to server
	if net_manager.is_client():
		net_manager.update_networked_entity(network_id, global_position, global_transform.basis.get_rotation_quaternion(), velocity)

func _on_action_pressed(action: String, strength: float) -> void:
	match action:
		"fire":
			_fire_weapon()
		"aim":
			# ADS handled in weapon
			pass
		"reload":
			_reload_weapon()
		"next_weapon":
			_switch_weapon(1)
		"prev_weapon":
			_switch_weapon(-1)
		"melee":
			_melee_attack()
		"grenade":
			_throw_grenade()
		"vehicle_exit":
			_exit_vehicle()

func _on_action_released(action: String) -> void:
	match action:
		"fire":
			_stop_fire()

func _on_axis_changed(axis: String, value: Vector2) -> void:
	# Handled in _process_camera and _process_movement
	pass

func _on_ammo_changed(weapon_id: int, current: int, reserve: int) -> void:
	if weapon_id == current_weapon_id:
		ammo_changed.emit(weapon_id, current, reserve)

func _on_weapon_fired(weapon_id: int, position: Vector3, direction: Vector3) -> void:
	# Apply recoil to camera
	if weapon_id == current_weapon_id:
		var weapon_data = weapon_manager.get_weapon_instance(network_id, weapon_id)
		if weapon_data:
			var base = weapon_manager.get_weapon_data(weapon_data.key)
			var pattern = weapon_manager.RECOIL_PATTERNS.get(base.recoil_pattern, weapon_manager.RECOIL_PATTERNS.default)
			var shot_index = weapon_data.shots_fired % pattern.size()
			var recoil = pattern[shot_index] * base.recoil_scale * 0.5
			
			recoil_offset += recoil

func _on_peer_connected(peer_id: int) -> void:
	pass

func _on_peer_disconnected(peer_id: int) -> void:
	pass

func _fire_weapon() -> void:
	if current_weapon_id < 0:
		return
	
	var start_pos = camera.global_position
	var direction = -camera.global_transform.basis.z
	
	if net_manager.is_server():
		weapon_manager.fire_weapon(network_id, current_weapon_id, start_pos, direction, 1.0/60.0)
	else:
		net_manager.rpc_weapon_fire(current_weapon_id, start_pos, direction)

func _stop_fire() -> void:
	# Handle auto-fire stop
	pass

func _reload_weapon() -> void:
	if current_weapon_id < 0:
		return
	
	if net_manager.is_server():
		weapon_manager.reload_weapon(network_id, current_weapon_id)
	else:
		# Client-side prediction
		weapon_manager.reload_weapon(network_id, current_weapon_id)

func _switch_weapon(direction: int) -> void:
	if weapons.is_empty() or weapon_switch_cooldown > 0:
		return
	
	var current_index = weapons.find(current_weapon_id)
	if current_index < 0:
		current_index = 0
	
	var new_index = (current_index + direction) % weapons.size()
	if new_index < 0:
		new_index += weapons.size()
	
	var new_weapon_id = weapons[new_index]
	if new_weapon_id != current_weapon_id:
		var old_id = current_weapon_id
		current_weapon_id = new_weapon_id
		weapon_switch_cooldown = 0.3
		weapon_switched.emit(old_id, new_weapon_id)
		
		# Update weapon holder visual
		_update_weapon_visual()

func _update_weapon_visual() -> void:
	# Swap weapon model in weapon holder
	for child in weapon_holder.get_children():
		child.queue_free()
	
	if current_weapon_id >= 0:
		var weapon_data = weapon_manager.get_weapon_instance(network_id, current_weapon_id)
		if weapon_data:
			var base = weapon_manager.get_weapon_data(weapon_data.key)
			var weapon_scene = load(base.model)
			if weapon_scene:
				var weapon_instance = weapon_scene.instantiate()
				weapon_holder.add_child(weapon_instance)

func _melee_attack() -> void:
	# Quick melee with knife
	print("Melee attack")

func _throw_grenade() -> void:
	# Throw grenade
	print("Throw grenade")

func _exit_vehicle() -> void:
	# Exit current vehicle
	exited_vehicle.emit()

func take_damage(amount: int, hit_position: Vector3, hit_normal: Vector3, instigator_id: int) -> void:
	if health <= 0:
		return
	
	# Apply armor
	var damage = amount
	if armor > 0:
		var armor_damage = min(armor, damage * 0.5)
		armor -= armor_damage
		damage -= armor_damage
	
	health -= damage
	health = max(0, health)
	
	health_changed.emit(health, max_health)
	
	# Play hit reaction
	_play_hit_reaction(hit_position, hit_normal)
	
	if health <= 0:
		die(instigator_id, "damage")

func _play_hit_reaction(hit_pos: Vector3, hit_normal: Vector3) -> void:
	# Camera shake
	# Screen flash
	pass

func die(killer_id: int, cause: String) -> void:
	health = 0
	velocity = Vector3.ZERO
	set_physics_process(false)
	
	# Ragdoll
	_enable_ragdoll()
	
	died.emit(killer_id, cause)
	
	if net_manager.is_server():
		game_manager.on_player_death(network_id, killer_id, cause)

func _enable_ragdoll() -> void:
	var ragdoll = %Ragdoll
	ragdoll.visible = true
	
	# Create physical bones
	# This would use a ragdoll system
	
	# Hide main mesh
	var mesh = find_child("Mesh")
	if mesh:
		mesh.visible = false

func heal(amount: int) -> void:
	health = min(max_health, health + amount)
	health_changed.emit(health, max_health)

func add_armor(amount: int) -> void:
	armor = min(100, armor + amount)

func give_weapon(weapon_key: String) -> int:
	var instance = weapon_manager.create_weapon_instance(weapon_key, network_id)
	if instance:
		weapons.append(instance.id)
		if current_weapon_id < 0:
			current_weapon_id = instance.id
			_update_weapon_visual()
		return instance.id
	return -1

func remove_weapon(weapon_id: int) -> void:
	weapons.erase(weapon_id)
	if current_weapon_id == weapon_id:
		current_weapon_id = weapons[0] if weapons.size() > 0 else -1
		_update_weapon_visual()

func enter_vehicle(vehicle_id: int, seat: int) -> void:
	# Disable player physics
	set_physics_process(false)
	set_process_input(false)
	collision_shape.disabled = true
	# camera.make_current() - vehicle will have its own camera
	
	# Parent to vehicle
	# get_parent().remove_child(self)
	# vehicle.add_child(self)
	
	movement_mode = MovementMode.VEHICLE
	entered_vehicle.emit(vehicle_id, seat)

func exit_vehicle() -> void:
	# Re-enable player
	set_physics_process(true)
	set_process_input(true)
	collision_shape.disabled = false
	
	if is_local:
		camera.make_current()
	
	movement_mode = MovementMode.WALK
	exited_vehicle.emit()

func get_state() -> Dictionary:
	return {
		"network_id": network_id,
		"position": global_position,
		"rotation": global_rotation,
		"velocity": velocity,
		"health": health,
		"armor": armor,
		"stamina": stamina,
		"stance": str(current_stance),
		"current_weapon": current_weapon_id,
		"weapons": weapons
	}

func set_state(state: Dictionary) -> void:
	global_position = state.position
	global_rotation = state.rotation
	velocity = state.velocity
	health = state.health
	armor = state.armor
	stamina = state.stamina
	current_stance = Stance[state.stance]
	current_weapon_id = state.current_weapon
	weapons = state.weapons
	
	_update_weapon_visual()