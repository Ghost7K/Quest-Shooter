extends Node

## EffectManager - Manages particle effects for Quest-Shooter
## Uses Godot's built-in GPUParticles3D with Effekseer support when available

signal effect_loaded(effect_name: String)
signal effect_played(effect_name: String, instance_id: int)

var max_instances_per_effect: int = 32
var effect_quality: String = "high"
var vr_optimization: bool = true
var use_effekseer: bool = false

var effect_pool: Dictionary = {}
var effekseer_available: bool = false

const EFFECT_TYPES = {
	"MUZZLE_FLASH": "muzzle",
	"IMPACT": "impact",
	"EXPLOSION": "explosion",
	"SMOKE": "smoke",
	"FIRE": "fire",
	"WATER": "water",
	"DEBRIS": "debris",
	"BLOOD": "blood",
	"SPARKS": "sparks",
	"TRAIL": "trail"
}

func _ready() -> void:
	_check_effekseer()
	_initialize_particles()
	_preload_core_effects()
	effect_loaded.emit("core")

func _check_effekseer() -> void:
	# Check if Effekseer addon is available
	effekseer_available = ClassDB.class_exists("EffekseerEffect")
	use_effekseer = effekseer_available
	if effekseer_available:
		print("EffectManager: Effekseer support detected")
	else:
		print("EffectManager: Using Godot built-in particles")

func _initialize_particles() -> void:
	if OS.get_name() == "Android" or vr_optimization:
		effect_quality = "medium"
		max_instances_per_effect = 16
	else:
		effect_quality = "high"
		max_instances_per_effect = 32

func _preload_core_effects() -> void:
	# Preload particle scenes
	var core_effects = [
		"res://resources/effects/muzzle/rifle.tscn",
		"res://resources/effects/muzzle/pistol.tscn",
		"res://resources/effects/impact/bullet_default.tscn",
		"res://resources/effects/impact/bullet_metal.tscn",
		"res://resources/effects/impact/bullet_concrete.tscn",
		"res://resources/effects/impact/bullet_flesh.tscn",
		"res://resources/effects/impact/bullet_wood.tscn",
		"res://resources/effects/explosion/grenade.tscn",
		"res://resources/effects/explosion/rpg.tscn",
		"res://resources/effects/explosion/c4.tscn",
		"res://resources/effects/smoke/smoke_plume.tscn",
		"res://resources/effects/smoke/smoke_drift.tscn",
		"res://resources/effects/fire/fire_small.tscn",
		"res://resources/effects/fire/fire_large.tscn",
		"res://resources/effects/debris/concrete.tscn",
		"res://resources/effects/debris/wood.tscn",
		"res://resources/effects/debris/metal.tscn",
		"res://resources/effects/blood/blood_mist.tscn",
		"res://resources/effects/blood/blood_splatter.tscn",
		"res://resources/effects/sparks/sparks_electrical.tscn",
		"res://resources/effects/sparks/sparks_metal.tscn",
		"res://resources/effects/trail/bullet.tscn",
		"res://resources/effects/trail/rpg.tscn",
		"res://resources/effects/weather/rain.tscn",
		"res://resources/effects/weather/snow.tscn",
		"res://resources/effects/weather/dust_storm.tscn"
	]
	
	for effect_path in core_effects:
		call_deferred("_load_effect", effect_path)

func _load_effect(effect_path: String) -> void:
	var effect_scene = load(effect_path)
	if effect_scene:
		var effect_name = effect_path.get_file().get_basename()
		effect_pool[effect_name] = {
			"scene": effect_scene,
			"instances": [],
			"max_instances": max_instances_per_effect,
			"path": effect_path
		}
		effect_loaded.emit(effect_name)
	else:
		# Create default effect if not found
		_create_default_effect(effect_path.get_file().get_basename())

func _create_default_effect(effect_name: String) -> void:
	# Create a basic GPUParticles3D effect as fallback
	var particles = GPUParticles3D.new()
	particles.name = effect_name
	particles.emitting = false
	particles.one_shot = true
	particles.amount = 10
	particles.lifetime = 0.5
	particles.explosiveness = 1.0
	# scale_curve not directly on GPUParticles3D in this version
	# particles.scale_curve = Curve.new()
	# color_ramp not directly on GPUParticles3D in this version
	# particles.color_ramp = Gradient.new()
	
	# emission_shape not available in this Godot version
	# particles.emission_shape = 1
	# particles.emission_shape_scale = Vector3(0.5, 0.5, 0.5)
	
	effect_pool[effect_name] = {
		"scene": particles,
		"instances": [],
		"max_instances": max_instances_per_effect,
		"path": "builtin:" + effect_name
	}
	effect_loaded.emit(effect_name)

func play_effect(effect_name: String, position: Vector3, rotation: Quaternion = Quaternion.IDENTITY, scale: Vector3 = Vector3.ONE, speed: float = 1.0) -> int:
	var pool_entry = effect_pool.get(effect_name)
	if not pool_entry:
		_create_default_effect(effect_name)
		pool_entry = effect_pool.get(effect_name)
		if not pool_entry:
			return -1
	
	var instance_id = -1
	var instances = pool_entry.instances
	
	for i in range(instances.size()):
		var inst = instances[i]
		if inst and not inst.emitting:
			instance_id = i
			break
	
	if instance_id == -1 and instances.size() < pool_entry.max_instances:
		instance_id = instances.size()
		var new_inst = pool_entry.scene.duplicate() as GPUParticles3D
		get_tree().root.add_child(new_inst)
		instances.append(new_inst)
	elif instance_id == -1:
		instance_id = 0
	
	var emitter = instances[instance_id]
	if emitter:
		emitter.global_position = position
		emitter.global_rotation = rotation
		emitter.scale = scale
		emitter.speed_scale = speed
		emitter.restart()
		effect_played.emit(effect_name, instance_id)
		return instance_id
	
	return -1

func play_effect_attached(effect_name: String, parent: Node3D, offset: Vector3 = Vector3.ZERO, rotation: Quaternion = Quaternion.IDENTITY) -> int:
	var pool_entry = effect_pool.get(effect_name)
	if not pool_entry:
		return -1
	
	var instance_id = -1
	var instances = pool_entry.instances
	
	for i in range(instances.size()):
		var inst = instances[i]
		if inst and not inst.emitting:
			instance_id = i
			break
	
	if instance_id == -1 and instances.size() < pool_entry.max_instances:
		instance_id = instances.size()
		var new_inst = pool_entry.scene.duplicate() as GPUParticles3D
		parent.add_child(new_inst)
		instances.append(new_inst)
	elif instance_id == -1:
		instance_id = 0
	
	var emitter = instances[instance_id]
	if emitter:
		emitter.position = offset
		emitter.rotation = rotation
		emitter.restart()
		effect_played.emit(effect_name, instance_id)
		return instance_id
	
	return -1

func stop_effect(effect_name: String, instance_id: int) -> void:
	var pool_entry = effect_pool.get(effect_name)
	if not pool_entry:
		return
	
	var instances = pool_entry.instances
	if instance_id >= 0 and instance_id < instances.size():
		var emitter = instances[instance_id]
		if emitter:
			emitter.emitting = false

func stop_all_effects(effect_name: String) -> void:
	var pool_entry = effect_pool.get(effect_name)
	if not pool_entry:
		return
	
	for emitter in pool_entry.instances:
		if emitter:
			emitter.emitting = false

func set_effect_speed(effect_name: String, instance_id: int, speed: float) -> void:
	var pool_entry = effect_pool.get(effect_name)
	if not pool_entry:
		return
	
	var instances = pool_entry.instances
	if instance_id >= 0 and instance_id < instances.size():
		var emitter = instances[instance_id]
		if emitter:
			emitter.speed_scale = speed

func set_effect_color(effect_name: String, instance_id: int, color: Color) -> void:
	var pool_entry = effect_pool.get(effect_name)
	if not pool_entry:
		return
	
	var instances = pool_entry.instances
	if instance_id >= 0 and instance_id < instances.size():
		var emitter = instances[instance_id]
		if emitter:
			emitter.modulate = color

func play_muzzle_flash(weapon_type: String, position: Vector3, rotation: Quaternion, scale: Vector3 = Vector3.ONE) -> int:
	var effect_map = {
		"rifle": "rifle",
		"pistol": "pistol",
		"smg": "smg",
		"shotgun": "shotgun",
		"sniper": "sniper",
		"lmg": "lmg",
		"rpg": "rpg_muzzle"
	}
	
	var effect_name = effect_map.get(weapon_type, "rifle")
	return play_effect(effect_name, position, rotation, scale)

func play_impact(material: String, position: Vector3, normal: Vector3, scale: Vector3 = Vector3.ONE) -> int:
	var effect_map = {
		"default": "bullet_default",
		"metal": "bullet_metal",
		"concrete": "bullet_concrete",
		"stone": "bullet_concrete",
		"flesh": "bullet_flesh",
		"wood": "bullet_wood",
		"glass": "bullet_glass",
		"water": "bullet_water",
		"dirt": "bullet_dirt",
		"sand": "bullet_sand"
	}
	
	var effect_name = effect_map.get(material, "bullet_default")
	
	var rotation = Quaternion.IDENTITY
	if normal != Vector3.ZERO:
		rotation = Quaternion(Vector3(0, 0, 1), normal).inverse()
	
	return play_effect(effect_name, position, rotation, scale)

func play_explosion(explosion_type: String, position: Vector3, scale: Vector3 = Vector3.ONE) -> int:
	var effect_map = {
		"grenade": "grenade",
		"rpg": "rpg",
		"c4": "c4",
		"breach": "breach",
		"fuel": "fuel",
		"ammo": "ammo_cookoff",
		"vehicle": "vehicle"
	}
	
	var effect_name = effect_map.get(explosion_type, "grenade")
	return play_effect(effect_name, position, Quaternion.IDENTITY, scale)

func play_blood_effect(blood_type: String, position: Vector3, direction: Vector3 = Vector3.ZERO, scale: Vector3 = Vector3.ONE) -> int:
	var effect_map = {
		"mist": "blood_mist",
		"splatter": "blood_splatter",
		"spray": "blood_spray",
		"pool": "blood_pool"
	}
	
	var effect_name = effect_map.get(blood_type, "blood_mist")
	
	var rotation = Quaternion.IDENTITY
	if direction != Vector3.ZERO:
		rotation = Quaternion(Vector3(0, 1, 0), direction.normalized()).inverse()
	
	return play_effect(effect_name, position, rotation, scale)

func play_debris(material: String, position: Vector3, velocity: Vector3, scale: Vector3 = Vector3.ONE) -> int:
	var effect_map = {
		"concrete": "concrete",
		"wood": "wood",
		"metal": "metal",
		"glass": "glass",
		"brick": "brick"
	}
	
	var effect_name = effect_map.get(material, "concrete")
	
	var rotation = Quaternion.IDENTITY
	if velocity != Vector3.ZERO:
		rotation = Quaternion(Vector3(0, 1, 0), velocity.normalized()).inverse()
	
	return play_effect(effect_name, position, rotation, scale)

func play_sparks(spark_type: String, position: Vector3, direction: Vector3, scale: Vector3 = Vector3.ONE) -> int:
	var effect_map = {
		"electrical": "sparks_electrical",
		"metal": "sparks_metal",
		"ricochet": "sparks_ricochet",
		"welding": "sparks_welding"
	}
	
	var effect_name = effect_map.get(spark_type, "sparks_electrical")
	
	var rotation = Quaternion.IDENTITY
	if direction != Vector3.ZERO:
		rotation = Quaternion(Vector3(0, 1, 0), direction.normalized()).inverse()
	
	return play_effect(effect_name, position, rotation, scale)

func set_quality(quality: String) -> void:
	effect_quality = quality
	
	match quality:
		"low": max_instances_per_effect = 8
		"medium": max_instances_per_effect = 16
		"high": max_instances_per_effect = 32
		"ultra": max_instances_per_effect = 64
	
	for entry in effect_pool.values():
		entry.max_instances = max_instances_per_effect

func clear_pool() -> void:
	for entry in effect_pool.values():
		for emitter in entry.instances:
			if emitter:
				emitter.queue_free()
		entry.instances.clear()
	effect_pool.clear()

func get_active_instance_count() -> int:
	var count = 0
	for entry in effect_pool.values():
		for emitter in entry.instances:
			if emitter and emitter.emitting:
				count += 1
	return count