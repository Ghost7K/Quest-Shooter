@tool
extends Node

func _ready() -> void:
	_create_effect_scenes()
	get_tree().quit()

func _create_effect_scenes() -> void:
	var effect_types = {
		"muzzle": ["rifle", "pistol", "smg", "shotgun", "sniper", "lmg", "rpg"],
		"impact": ["bullet_default", "bullet_metal", "bullet_concrete", "bullet_flesh", "bullet_wood", "bullet_glass", "bullet_water", "bullet_dirt", "bullet_sand"],
		"explosion": ["grenade", "rpg", "c4", "breach", "fuel", "ammo_cookoff", "vehicle"],
		"smoke": ["smoke_plume", "smoke_drift"],
		"fire": ["fire_small", "fire_large"],
		"debris": ["concrete", "wood", "metal", "glass", "brick"],
		"blood": ["blood_mist", "blood_splatter", "blood_spray", "blood_pool"],
		"sparks": ["sparks_electrical", "sparks_metal", "sparks_ricochet", "sparks_welding"],
		"trail": ["bullet", "rpg"],
		"weather": ["rain", "snow", "dust_storm"]
	}
	
	for category in effect_types:
		for effect_name in effect_types[category]:
			_create_effect_scene(category, effect_name)
	
	print("Effect scenes created successfully")

func _create_effect_scene(category: String, effect_name: String) -> void:
	var scene = Node3D.new()
	scene.name = effect_name
	
	var particles = GPUParticles3D.new()
	particles.name = "Particles"
	particles.emitting = false
	particles.one_shot = true
	particles.amount = 10
	particles.lifetime = 0.5
	particles.explosiveness = 1.0
	particles.initial_velocity = Vector3(0, 5.0, 0)
	particles.gravity = Vector3(0, -9.81, 0)
	particles.scale = 1.0
	particles.scale_curve = Curve.new()
	particles.color_ramp = Gradient.new()
	
	# Configure based on category
	match category:
		"muzzle":
			particles.amount = 20
			particles.lifetime = 0.1
			particles.explosiveness = 1.0
			particles.initial_velocity = Vector3(0, 20.0, 0)
			particles.scale = Vector3(0.5, 0.5, 0.5)
		"impact":
			particles.amount = 15
			particles.lifetime = 0.3
			particles.explosiveness = 0.5
			particles.initial_velocity = Vector3(0, 10.0, 0)
			particles.scale = Vector3(0.3, 0.3, 0.3)
		"explosion":
			particles.amount = 50
			particles.lifetime = 1.0
			particles.explosiveness = 1.0
			particles.initial_velocity = Vector3(0, 15.0, 0)
			particles.scale = Vector3(1.0, 1.0, 1.0)
			particles.gravity = Vector3(0, -9.81, 0)
		"smoke":
			particles.amount = 30
			particles.lifetime = 2.0
			particles.explosiveness = 0.3
			particles.initial_velocity = Vector3(0, 5.0, 0)
			particles.gravity = Vector3(0, -1.0, 0)
			particles.scale = Vector3(1.0, 1.0, 1.0)
		"fire":
			particles.amount = 40
			particles.lifetime = 1.5
			particles.explosiveness = 0.8
			particles.initial_velocity = Vector3(0, 10.0, 0)
			particles.gravity = Vector3(0, -5.0, 0)
		"debris":
			particles.amount = 30
			particles.lifetime = 2.0
			particles.explosiveness = 1.0
			particles.initial_velocity = Vector3(0, 10.0, 0)
			particles.gravity = Vector3(0, -9.81, 0)
		"blood":
			particles.amount = 20
			particles.lifetime = 0.5
			particles.explosiveness = 0.5
			particles.initial_velocity = Vector3(0, 5.0, 0)
			particles.scale = Vector3(0.2, 0.2, 0.2)
		"sparks":
			particles.amount = 25
			particles.lifetime = 0.3
			particles.explosiveness = 1.0
			particles.initial_velocity = Vector3(0, 15.0, 0)
			particles.scale = Vector3(0.1, 0.1, 0.1)
		"trail":
			particles.amount = 5
			particles.lifetime = 0.5
			particles.explosiveness = 0.0
			particles.initial_velocity = Vector3(0, 0, 0)
			particles.scale = Vector3(0.1, 0.5, 0.1)
		"weather":
			particles.amount = 100
			particles.lifetime = 5.0
			particles.explosiveness = 0.2
			particles.initial_velocity = Vector3(0, -20.0, 0)
			particles.gravity = Vector3(0, 0, 0)
			particles.scale = Vector3(0.5, 0.5, 0.5)
	
	scene.add_child(particles)
	
	var path = "res://resources/effects/" + category + "/" + effect_name + ".tscn"
	ResourceSaver.save(scene, path)
	print("Created effect: " + path)