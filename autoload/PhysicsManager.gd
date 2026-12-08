extends Node

## PhysicsManager - Configures Jolt Physics for Quest-Shooter
## Provides high-performance physics with deterministic simulation options

signal physics_engine_ready()

var jolt_settings: Dictionary = {
	"collision_tolerance": 0.01,
	"max_sub_steps": 4,
	"solver_iterations": 8,
	"enable_soft_bodies": true,
	"enable_vehicle": true,
	"enable_character_controller": true
}

var object_layers: Dictionary = {
	"DEFAULT": 1,
	"PLAYER": 2,
	"ENEMY": 3,
	"PROJECTILE": 4,
	"VEHICLE": 5,
	"DEBRIS": 6,
	"INTERACTABLE": 7,
	"WATER": 8,
	"CLIMBABLE": 9,
	"DESTRUCTIBLE": 10
}

var collision_matrix: Dictionary = {
	"DEFAULT": ["DEFAULT", "PLAYER", "ENEMY", "PROJECTILE", "VEHICLE", "DEBRIS", "INTERACTABLE", "WATER", "CLIMBABLE", "DESTRUCTIBLE"],
	"PLAYER": ["DEFAULT", "ENEMY", "VEHICLE", "INTERACTABLE", "WATER", "CLIMBABLE", "DESTRUCTIBLE"],
	"ENEMY": ["DEFAULT", "PLAYER", "PROJECTILE", "VEHICLE", "DEBRIS", "INTERACTABLE", "WATER", "CLIMBABLE", "DESTRUCTIBLE"],
	"PROJECTILE": ["DEFAULT", "PLAYER", "ENEMY", "VEHICLE", "DESTRUCTIBLE"],
	"VEHICLE": ["DEFAULT", "PLAYER", "ENEMY", "PROJECTILE", "DEBRIS", "INTERACTABLE", "WATER", "CLIMBABLE", "DESTRUCTIBLE"],
	"DEBRIS": ["DEFAULT", "VEHICLE", "DESTRUCTIBLE"],
	"INTERACTABLE": ["DEFAULT", "PLAYER", "ENEMY"],
	"WATER": ["DEFAULT", "PLAYER", "ENEMY", "VEHICLE", "DEBRIS"],
	"CLIMBABLE": ["DEFAULT", "PLAYER", "ENEMY"],
	"DESTRUCTIBLE": ["DEFAULT", "PLAYER", "ENEMY", "PROJECTILE", "VEHICLE", "DEBRIS"]
}

func _ready() -> void:
	_configure_jolt_physics()
	physics_engine_ready.emit()

func _configure_jolt_physics() -> void:
	var physics_engine = ProjectSettings.get_setting("physics/3d/physics_engine")
	if physics_engine != "JoltPhysics":
		push_warning("Jolt Physics not selected as physics engine!")
		return
	
	var max_sub_steps = ProjectSettings.get_setting("physics/jolt/max_sub_steps")
	if max_sub_steps < 4:
		ProjectSettings.set_setting("physics/jolt/max_sub_steps", 4)
	
	var solver_iterations = ProjectSettings.get_setting("physics/3d/solver_iterations")
	if solver_iterations < 8:
		ProjectSettings.set_setting("physics/3d/solver_iterations", 8)
	
	ProjectSettings.set_setting("physics/jolt/contact_reporting_kinematic", true)
	ProjectSettings.set_setting("physics/jolt/raycast_face_index", true)
	
	print("Jolt Physics configured for Quest-Shooter")

func get_layer_mask(layers: Array[String]) -> int:
	var mask: int = 0
	for layer_name in layers:
		var layer_bit = object_layers.get(layer_name, 0)
		if layer_bit > 0:
			mask |= (1 << (layer_bit - 1))
	return mask

func get_collision_mask(layer_name: String) -> int:
	var collides_with = collision_matrix.get(layer_name, [])
	return get_layer_mask(collides_with)

func create_jolt_body(body_type: int, layer_name: String) -> Object:
	var body: Object
	
	match body_type:
		0: body = RigidBody3D.new()
		1: body = CharacterBody3D.new()
		2: body = StaticBody3D.new()
		3: body = HingeJoint3D.new()
		4: body = SliderJoint3D.new()
		5: body = ConeTwistJoint3D.new()
		6: body = Generic6DOFJoint3D.new()
		7: body = SoftBody3D.new()
		8: body = VehicleBody3D.new()
		_: body = RigidBody3D.new()
	
	if body:
		var layer_bit = object_layers.get(layer_name, 1)
		body.collision_layer = (1 << (layer_bit - 1))
		body.collision_mask = get_collision_mask(layer_name)
	
	return body

func raycast_3d(from: Vector3, to: Vector3, layer_name: String = "DEFAULT", exclude: Array[RID] = []) -> Dictionary:
	var space_state = PhysicsServer3D.space_get_direct_state(get_tree().root.world_3d.space)
	var query = PhysicsRayQueryParameters3D.create(from, to)
	query.collision_mask = get_collision_mask(layer_name)
	query.exclude = exclude
	query.hit_from_inside = true
	query.hit_back_faces = true
	
	var result = space_state.intersect_ray(query)
	return result

func shapecast_3d(shape: Shape3D, from: Transform3D, to: Transform3D, layer_name: String = "DEFAULT") -> Array[Dictionary]:
	var space_state = PhysicsServer3D.space_get_direct_state(get_tree().root.world_3d.space)
	var query = PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = from
	query.motion = to.origin - from.origin
	query.collision_mask = get_collision_mask(layer_name)
	
	var results = space_state.intersect_shape(query, 32)
	return results

func set_physics_tick_rate(hz: int) -> void:
	Engine.physics_ticks_per_second = hz
	ProjectSettings.set_setting("physics/common/physics_tick", hz)

func enable_deterministic_mode(enable: bool) -> void:
	if enable:
		ProjectSettings.set_setting("physics/jolt/deterministic", true)
		ProjectSettings.set_setting("physics/3d/solver_iterations", 16)
		Engine.physics_ticks_per_second = 120
	else:
		ProjectSettings.set_setting("physics/jolt/deterministic", false)
		ProjectSettings.set_setting("physics/3d/solver_iterations", 8)
		Engine.physics_ticks_per_second = 60