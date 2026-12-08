extends Node

## WeaponManager - Comprehensive weapon system for Quest-Shooter
## Handles ballistics, attachments, recoil, animations, networking

signal weapon_fired(weapon_id: int, position: Vector3, direction: Vector3)
signal weapon_reloaded(weapon_id: int)
signal weapon_switched(old_id: int, new_id: int)
signal ammo_changed(weapon_id: int, current: int, reserve: int)
signal attachment_changed(weapon_id: int, slot: String, attachment_id: String)
signal overheat_warning(weapon_id: int, heat: float)
signal jam_occurred(weapon_id: int)

enum WeaponClass { PISTOL, SMG, RIFLE, SNIPER, SHOTGUN, LMG, DMR, LAUNCHER, MELEE, THROWABLE }
enum FireMode { SEMI, BURST, AUTO, SAFE }
enum AmmoType { CAL_9MM, CAL_45ACP, CAL_556, CAL_762, CAL_338, CAL_50BMG, CAL_12GAUGE, CAL_40MM, ENERGY, NONE }

@onready var physics_server = PhysicsManager
@onready var effect_manager = EffectManager

var weapon_database: Dictionary = {}
var player_weapons: Dictionary = {}  # player_id -> {weapon_id -> weapon_instance}
var next_weapon_id: int = 1

const ATTACHMENT_SLOTS = [
	"muzzle", "barrel", "optic", "grip", "stock", 
	"laser", "flashlight", "bipod", "magazine", "ammo"
]

const RECOIL_PATTERNS = {
	"default": [Vector2(0, 0.5), Vector2(0.1, 0.6), Vector2(-0.1, 0.7), Vector2(0.2, 0.8)],
	"vertical": [Vector2(0, 0.3), Vector2(0, 0.5), Vector2(0, 0.7), Vector2(0, 0.9)],
	"horizontal": [Vector2(-0.2, 0.2), Vector2(0.2, 0.3), Vector2(-0.3, 0.4), Vector2(0.3, 0.5)],
	"random": []
}

func _ready() -> void:
	_initialize_weapon_database()
	
func _initialize_weapon_database() -> void:
	# Define all weapons with their properties
	weapon_database = {
		# PISTOLS
		"glock17": _create_weapon_data({
			"name": "Glock 17",
			"class": WeaponClass.PISTOL,
			"caliber": AmmoType.CAL_9MM,
			"fire_modes": [FireMode.SEMI],
			"damage": 35,
			"rpm": 800,
			"magazine_size": 17,
			"reserve_ammo": 102,
			"reload_time": 2.0,
			"draw_time": 0.5,
			"ads_time": 0.15,
			"hip_spread": 2.5,
			"ads_spread": 0.5,
			"recoil_pattern": "default",
			"recoil_scale": 1.0,
			"muzzle_velocity": 375,
			"range": 50,
			"penetration": 1,
			"weight": 0.9,
			"attachment_slots": ["muzzle", "optic", "laser", "flashlight", "magazine", "ammo"],
			"model": "res://resources/models/weapons/glock17.glb",
			"muzzle_flash": "muzzle_pistol",
			"eject_effect": "eject_9mm",
			"fire_sound": "res://resources/audio/weapons/glock17_fire.ogg",
			"reload_sound": "res://resources/audio/weapons/pistol_reload.ogg"
		}),
		
		"m1911": _create_weapon_data({
			"name": "M1911",
			"class": WeaponClass.PISTOL,
			"caliber": AmmoType.CAL_45ACP,
			"fire_modes": [FireMode.SEMI],
			"damage": 45,
			"rpm": 700,
			"magazine_size": 8,
			"reserve_ammo": 72,
			"reload_time": 2.5,
			"draw_time": 0.6,
			"ads_time": 0.18,
			"hip_spread": 2.0,
			"ads_spread": 0.4,
			"recoil_pattern": "vertical",
			"recoil_scale": 1.2,
			"muzzle_velocity": 250,
			"range": 40,
			"penetration": 1,
			"weight": 1.1,
			"attachment_slots": ["muzzle", "optic", "grip", "magazine", "ammo"],
			"model": "res://resources/models/weapons/m1911.glb",
			"muzzle_flash": "muzzle_pistol",
			"eject_effect": "eject_45acp",
			"fire_sound": "res://resources/audio/weapons/m1911_fire.ogg",
			"reload_sound": "res://resources/audio/weapons/pistol_reload.ogg"
		}),
		
		# SMGS
		"mp5": _create_weapon_data({
			"name": "MP5",
			"class": WeaponClass.SMG,
			"caliber": AmmoType.CAL_9MM,
			"fire_modes": [FireMode.SEMI, FireMode.AUTO, FireMode.SAFE],
			"damage": 30,
			"rpm": 800,
			"magazine_size": 30,
			"reserve_ammo": 180,
			"reload_time": 2.2,
			"draw_time": 0.7,
			"ads_time": 0.2,
			"hip_spread": 3.0,
			"ads_spread": 0.8,
			"recoil_pattern": "horizontal",
			"recoil_scale": 0.6,
			"muzzle_velocity": 400,
			"range": 75,
			"penetration": 2,
			"weight": 2.5,
			"attachment_slots": ["muzzle", "barrel", "optic", "grip", "stock", "laser", "flashlight", "magazine", "ammo"],
			"model": "res://resources/models/weapons/mp5.glb",
			"muzzle_flash": "muzzle_smg",
			"eject_effect": "eject_9mm",
			"fire_sound": "res://resources/audio/weapons/mp5_fire.ogg",
			"reload_sound": "res://resources/audio/weapons/smg_reload.ogg"
		}),
		
		"mp7": _create_weapon_data({
			"name": "MP7",
			"class": WeaponClass.SMG,
			"caliber": AmmoType.CAL_45ACP,  # 4.6x30mm but using 45 for simplicity
			"fire_modes": [FireMode.SEMI, FireMode.AUTO],
			"damage": 28,
			"rpm": 950,
			"magazine_size": 40,
			"reserve_ammo": 200,
			"reload_time": 2.5,
			"draw_time": 0.6,
			"ads_time": 0.18,
			"hip_spread": 2.5,
			"ads_spread": 0.6,
			"recoil_pattern": "default",
			"recoil_scale": 0.5,
			"muzzle_velocity": 600,
			"range": 100,
			"penetration": 3,
			"weight": 1.6,
			"attachment_slots": ["muzzle", "barrel", "optic", "grip", "stock", "laser", "flashlight", "magazine", "ammo"],
			"model": "res://resources/models/weapons/mp7.glb",
			"muzzle_flash": "muzzle_smg",
			"eject_effect": "eject_45acp",
			"fire_sound": "res://resources/audio/weapons/mp7_fire.ogg",
			"reload_sound": "res://resources/audio/weapons/smg_reload.ogg"
		}),
		
		# RIFLES
		"m4a1": _create_weapon_data({
			"name": "M4A1",
			"class": WeaponClass.RIFLE,
			"caliber": AmmoType.CAL_556,
			"fire_modes": [FireMode.SEMI, FireMode.AUTO, FireMode.SAFE],
			"damage": 42,
			"rpm": 850,
			"magazine_size": 30,
			"reserve_ammo": 180,
			"reload_time": 2.5,
			"draw_time": 0.8,
			"ads_time": 0.22,
			"hip_spread": 3.5,
			"ads_spread": 0.3,
			"recoil_pattern": "default",
			"recoil_scale": 0.8,
			"muzzle_velocity": 900,
			"range": 400,
			"penetration": 3,
			"weight": 3.1,
			"attachment_slots": ["muzzle", "barrel", "optic", "grip", "stock", "laser", "flashlight", "bipod", "magazine", "ammo"],
			"model": "res://resources/models/weapons/m4a1.glb",
			"muzzle_flash": "muzzle_rifle",
			"eject_effect": "eject_556",
			"fire_sound": "res://resources/audio/weapons/m4a1_fire.ogg",
			"reload_sound": "res://resources/audio/weapons/rifle_reload.ogg"
		}),
		
		"ak74": _create_weapon_data({
			"name": "AK-74",
			"class": WeaponClass.RIFLE,
			"caliber": AmmoType.CAL_556,  # 5.45x39mm
			"fire_modes": [FireMode.SEMI, FireMode.AUTO, FireMode.SAFE],
			"damage": 44,
			"rpm": 650,
			"magazine_size": 30,
			"reserve_ammo": 180,
			"reload_time": 2.8,
			"draw_time": 0.9,
			"ads_time": 0.25,
			"hip_spread": 4.0,
			"ads_spread": 0.4,
			"recoil_pattern": "vertical",
			"recoil_scale": 1.1,
			"muzzle_velocity": 900,
			"range": 400,
			"penetration": 3,
			"weight": 3.6,
			"attachment_slots": ["muzzle", "barrel", "optic", "grip", "stock", "laser", "flashlight", "bipod", "magazine", "ammo"],
			"model": "res://resources/models/weapons/ak74.glb",
			"muzzle_flash": "muzzle_rifle",
			"eject_effect": "eject_556",
			"fire_sound": "res://resources/audio/weapons/ak74_fire.ogg",
			"reload_sound": "res://resources/audio/weapons/rifle_reload.ogg"
		}),
		
		"hk416": _create_weapon_data({
			"name": "HK416",
			"class": WeaponClass.RIFLE,
			"caliber": AmmoType.CAL_556,
			"fire_modes": [FireMode.SEMI, FireMode.AUTO, FireMode.SAFE],
			"damage": 43,
			"rpm": 850,
			"magazine_size": 30,
			"reserve_ammo": 180,
			"reload_time": 2.3,
			"draw_time": 0.75,
			"ads_time": 0.2,
			"hip_spread": 3.0,
			"ads_spread": 0.25,
			"recoil_pattern": "default",
			"recoil_scale": 0.7,
			"muzzle_velocity": 920,
			"range": 450,
			"penetration": 3,
			"weight": 3.2,
			"attachment_slots": ["muzzle", "barrel", "optic", "grip", "stock", "laser", "flashlight", "bipod", "magazine", "ammo"],
			"model": "res://resources/models/weapons/hk416.glb",
			"muzzle_flash": "muzzle_rifle",
			"eject_effect": "eject_556",
			"fire_sound": "res://resources/audio/weapons/hk416_fire.ogg",
			"reload_sound": "res://resources/audio/weapons/rifle_reload.ogg"
		}),
		
		# SNIPERS
		"m110": _create_weapon_data({
			"name": "M110 SASS",
			"class": WeaponClass.SNIPER,
			"caliber": AmmoType.CAL_762,
			"fire_modes": [FireMode.SEMI, FireMode.SAFE],
			"damage": 85,
			"rpm": 300,
			"magazine_size": 20,
			"reserve_ammo": 80,
			"reload_time": 3.0,
			"draw_time": 1.0,
			"ads_time": 0.3,
			"hip_spread": 8.0,
			"ads_spread": 0.05,
			"recoil_pattern": "vertical",
			"recoil_scale": 1.5,
			"muzzle_velocity": 780,
			"range": 800,
			"penetration": 5,
			"weight": 5.3,
			"attachment_slots": ["muzzle", "barrel", "optic", "grip", "stock", "laser", "flashlight", "bipod", "magazine", "ammo"],
			"model": "res://resources/models/weapons/m110.glb",
			"muzzle_flash": "muzzle_sniper",
			"eject_effect": "eject_762",
			"fire_sound": "res://resources/audio/weapons/m110_fire.ogg",
			"reload_sound": "res://resources/audio/weapons/sniper_reload.ogg"
		}),
		
		# DMR
		"scar_h": _create_weapon_data({
			"name": "SCAR-H",
			"class": WeaponClass.DMR,
			"caliber": AmmoType.CAL_762,
			"fire_modes": [FireMode.SEMI, FireMode.AUTO, FireMode.SAFE],
			"damage": 65,
			"rpm": 600,
			"magazine_size": 20,
			"reserve_ammo": 100,
			"reload_time": 2.8,
			"draw_time": 0.9,
			"ads_time": 0.25,
			"hip_spread": 4.5,
			"ads_spread": 0.15,
			"recoil_pattern": "vertical",
			"recoil_scale": 1.2,
			"muzzle_velocity": 750,
			"range": 600,
			"penetration": 4,
			"weight": 4.1,
			"attachment_slots": ["muzzle", "barrel", "optic", "grip", "stock", "laser", "flashlight", "bipod", "magazine", "ammo"],
			"model": "res://resources/models/weapons/scar_h.glb",
			"muzzle_flash": "muzzle_dmr",
			"eject_effect": "eject_762",
			"fire_sound": "res://resources/audio/weapons/scar_h_fire.ogg",
			"reload_sound": "res://resources/audio/weapons/dmr_reload.ogg"
		}),
		
		# LMG
		"m249": _create_weapon_data({
			"name": "M249 SAW",
			"class": WeaponClass.LMG,
			"caliber": AmmoType.CAL_556,
			"fire_modes": [FireMode.AUTO, FireMode.SAFE],
			"damage": 40,
			"rpm": 750,
			"magazine_size": 100,
			"reserve_ammo": 300,
			"reload_time": 5.5,
			"draw_time": 1.2,
			"ads_time": 0.4,
			"hip_spread": 5.0,
			"ads_spread": 0.6,
			"recoil_pattern": "horizontal",
			"recoil_scale": 0.9,
			"muzzle_velocity": 915,
			"range": 500,
			"penetration": 3,
			"weight": 7.5,
			"attachment_slots": ["muzzle", "barrel", "optic", "grip", "stock", "laser", "flashlight", "bipod", "magazine", "ammo"],
			"model": "res://resources/models/weapons/m249.glb",
			"muzzle_flash": "muzzle_lmg",
			"eject_effect": "eject_556",
			"fire_sound": "res://resources/audio/weapons/m249_fire.ogg",
			"reload_sound": "res://resources/audio/weapons/lmg_reload.ogg",
			"overheat_threshold": 200,
			"overheat_cooldown": 3.0
		}),
		
		# SHOTGUNS
		"m1014": _create_weapon_data({
			"name": "M1014",
			"class": WeaponClass.SHOTGUN,
			"caliber": AmmoType.CAL_12GAUGE,
			"fire_modes": [FireMode.SEMI],
			"damage": 18,  # Per pellet
			"pellets": 12,
			"rpm": 240,
			"magazine_size": 7,
			"reserve_ammo": 42,
			"reload_time": 0.5,  # Per shell
			"reload_type": "shotgun",
			"draw_time": 0.8,
			"ads_time": 0.2,
			"hip_spread": 6.0,
			"ads_spread": 2.5,
			"recoil_pattern": "vertical",
			"recoil_scale": 2.0,
			"muzzle_velocity": 400,
			"range": 30,
			"penetration": 1,
			"weight": 3.8,
			"attachment_slots": ["muzzle", "barrel", "optic", "stock", "laser", "flashlight", "magazine", "ammo"],
			"model": "res://resources/models/weapons/m1014.glb",
			"muzzle_flash": "muzzle_shotgun",
			"eject_effect": "eject_12ga",
			"fire_sound": "res://resources/audio/weapons/m1014_fire.ogg",
			"reload_sound": "res://resources/audio/weapons/shotgun_reload.ogg"
		}),
		
		# LAUNCHERS
		"rpg7": _create_weapon_data({
			"name": "RPG-7",
			"class": WeaponClass.LAUNCHER,
			"caliber": AmmoType.CAL_40MM,
			"fire_modes": [FireMode.SEMI],
			"damage": 500,
			"rpm": 10,
			"magazine_size": 1,
			"reserve_ammo": 3,
			"reload_time": 4.0,
			"draw_time": 1.5,
			"ads_time": 0.5,
			"hip_spread": 2.0,
			"ads_spread": 0.1,
			"recoil_pattern": "vertical",
			"recoil_scale": 3.0,
			"muzzle_velocity": 120,
			"range": 500,
			"penetration": 10,
			"weight": 6.3,
			"attachment_slots": ["optic", "grip", "magazine", "ammo"],
			"model": "res://resources/models/weapons/rpg7.glb",
			"muzzle_flash": "muzzle_launcher",
			"eject_effect": "none",
			"fire_sound": "res://resources/audio/weapons/rpg7_fire.ogg",
			"reload_sound": "res://resources/audio/weapons/launcher_reload.ogg",
			"projectile": "rpg7_rocket",
			"explosion_radius": 8.0
		}),
		
		# MELEE
		"knife": _create_weapon_data({
			"name": "Combat Knife",
			"class": WeaponClass.MELEE,
			"caliber": AmmoType.NONE,
			"fire_modes": [FireMode.SEMI],
			"damage": 60,
			"rpm": 120,
			"magazine_size": 1,
			"reserve_ammo": 0,
			"reload_time": 0.0,
			"draw_time": 0.3,
			"ads_time": 0.1,
			"hip_spread": 0.0,
			"ads_spread": 0.0,
			"recoil_pattern": "default",
			"recoil_scale": 0.0,
			"muzzle_velocity": 0,
			"range": 2.5,
			"penetration": 0,
			"weight": 0.3,
			"attachment_slots": [],
			"model": "res://resources/models/weapons/knife.glb",
			"muzzle_flash": "none",
			"eject_effect": "none",
			"fire_sound": "res://resources/audio/weapons/knife_swing.ogg",
			"hit_sound": "res://resources/audio/weapons/knife_hit.ogg",
			"melee_range": 2.0,
			"melee_damage_type": "slash"
		}),
		
		# THROWABLES
		"frag_grenade": _create_weapon_data({
			"name": "M67 Frag Grenade",
			"class": WeaponClass.THROWABLE,
			"caliber": AmmoType.NONE,
			"fire_modes": [FireMode.SEMI],
			"damage": 250,
			"rpm": 20,
			"magazine_size": 1,
			"reserve_ammo": 3,
			"reload_time": 1.0,
			"draw_time": 0.5,
			"ads_time": 0.2,
			"hip_spread": 5.0,
			"ads_spread": 1.0,
			"recoil_pattern": "default",
			"recoil_scale": 0.0,
			"muzzle_velocity": 15,  # Throw velocity
			"range": 40,
			"penetration": 0,
			"weight": 0.4,
			"attachment_slots": [],
			"model": "res://resources/models/weapons/frag_grenade.glb",
			"muzzle_flash": "none",
			"eject_effect": "none",
			"projectile": "frag_grenade",
			"explosion_radius": 5.0,
			"fuse_time": 4.0
		})
	}

func _create_weapon_data(data: Dictionary) -> Dictionary:
	var defaults = {
		"overheat_threshold": 0,
		"overheat_cooldown": 0,
		"pellets": 1,
		"reload_type": "magazine",
		"projectile": "",
		"explosion_radius": 0,
		"fuse_time": 0,
		"melee_range": 0,
		"melee_damage_type": "",
		"hit_sound": "",
		"zeroing_distances": [100, 200, 300, 400, 500]
	}
	
	defaults.merge(data)
	return defaults

func create_weapon_instance(weapon_key: String, owner_id: int) -> Dictionary:
	if not weapon_database.has(weapon_key):
		push_error("Weapon not found: ", weapon_key)
		return {}
	
	var base = weapon_database[weapon_key].duplicate()
	var instance = {
		"id": next_weapon_id,
		"key": weapon_key,
		"owner": owner_id,
		"current_ammo": base.magazine_size,
		"reserve_ammo": base.reserve_ammo,
		"current_fire_mode": base.fire_modes[0],
		"fire_mode_index": 0,
		"attachments": {},
		"heat": 0.0,
		"overheated": false,
		"jammed": false,
		"zeroing_index": 1,  # 200m default
		"last_shot_time": 0.0,
		"shots_fired": 0,
		"recoil_seed": randi(),
		"burst_shots_remaining": 0,
		"reloading": false,
		"inspecting": false,
		"custom_data": {}
	}
	
	next_weapon_id += 1
	
	if not player_weapons.has(owner_id):
		player_weapons[owner_id] = {}
	
	player_weapons[owner_id][instance.id] = instance
	return instance

func get_weapon_data(weapon_key: String) -> Dictionary:
	return weapon_database.get(weapon_key, {})

func get_player_weapons(player_id: int) -> Dictionary:
	return player_weapons.get(player_id, {})

func get_weapon_instance(player_id: int, weapon_id: int) -> Dictionary:
	return player_weapons.get(player_id, {}).get(weapon_id, {})

func fire_weapon(player_id: int, weapon_id: int, position: Vector3, direction: Vector3, delta: float) -> bool:
	var weapon = get_weapon_instance(player_id, weapon_id)
	if not weapon:
		return false
	
	var base = weapon_database[weapon.key]
	
	# Check if can fire
	if weapon.reloading or weapon.overheated or weapon.jammed:
		return false
	
	if weapon.current_ammo <= 0:
		# Dry fire
		_play_dry_fire_sound(weapon)
		return false
	
	# Check fire rate
	var time_per_shot = 60.0 / base.rpm
	if Time.get_ticks_msec() / 1000.0 - weapon.last_shot_time < time_per_shot:
		return false
	
	# Handle burst mode
	if weapon.current_fire_mode == FireMode.BURST:
		if weapon.burst_shots_remaining <= 0:
			weapon.burst_shots_remaining = 3
		weapon.burst_shots_remaining -= 1
	elif weapon.current_fire_mode == FireMode.SEMI:
		# Semi-auto handled by input
		pass
	
	# Consume ammo
	weapon.current_ammo -= 1
	weapon.last_shot_time = Time.get_ticks_msec() / 1000.0
	weapon.shots_fired += 1
	
	# Calculate spread
	var spread = _calculate_spread(weapon, base)
	var final_direction = _apply_spread(direction, spread)
	
	# Fire projectile(s)
	var pellets = base.pellets
	for i in range(pellets):
		var pellet_dir = final_direction
		if pellets > 1:
			pellet_dir = _apply_spread(direction, spread * (1.0 + i * 0.1))
		
		_fire_projectile(weapon, base, position, pellet_dir)
	
	# Apply recoil
	_apply_recoil(player_id, weapon, base)
	
	# Add heat
	if base.overheat_threshold > 0:
		weapon.heat += 10.0
		if weapon.heat >= base.overheat_threshold:
			weapon.overheated = true
			overheat_warning.emit(weapon_id, weapon.heat)
	
	# Play effects
	_play_fire_effects(weapon, base, position, final_direction)
	
	# Emit signal
	weapon_fired.emit(weapon_id, position, final_direction)
	
	# Ammo changed
	ammo_changed.emit(weapon_id, weapon.current_ammo, weapon.reserve_ammo)
	
	return true

func _calculate_spread(weapon: Dictionary, base: Dictionary) -> float:
	var spread = base.hip_spread
	if _is_ads(weapon.owner):  # Would check player state
		spread = base.ads_spread
	
	# Movement penalty
	# spread += _get_movement_penalty(weapon.owner)
	
	# Heat penalty
	if weapon.heat > 0:
		spread += weapon.heat * 0.01
	
	return deg_to_rad(spread)

func _apply_spread(direction: Vector3, spread_rad: float) -> Vector3:
	if spread_rad <= 0:
		return direction
	
	var rand_x = randf_range(-spread_rad, spread_rad)
	var rand_y = randf_range(-spread_rad, spread_rad)
	
	var basis = Basis.looking_at(direction)
	var right = basis.get_column(0)
	var up = basis.get_column(1)
	
	var final_dir = direction + right * rand_x + up * rand_y
	return final_dir.normalized()

func _fire_projectile(weapon: Dictionary, base: Dictionary, position: Vector3, direction: Vector3) -> void:
	var projectile_key = base.projectile
	
	if projectile_key:
		# Spawn physical projectile
		# This would use the physics server
		var projectile_data = {
			"weapon_id": weapon.id,
			"owner": weapon.owner,
			"damage": base.damage,
			"penetration": base.penetration,
			"velocity": base.muzzle_velocity,
			"explosion_radius": base.explosion_radius,
			"fuse_time": base.fuse_time
		}
		# physics_server.spawn_projectile(position, direction, projectile_data)
	else:
		# Hitscan
		var hit = physics_server.raycast_3d(position, position + direction * base.range)
		if hit:
			_process_hit(weapon, base, hit)

func _process_hit(weapon: Dictionary, base: Dictionary, hit: Dictionary) -> void:
	var collider = hit.collider
	var hit_position = hit.position
	var hit_normal = hit.normal
	
	# Determine material
	var material = _get_surface_material(collider)
	
	# Play impact effect
	effect_manager.play_impact(material, hit_position, hit_normal)
	
	# Apply damage
	if collider and collider.has_method("take_damage"):
		collider.take_damage(base.damage, weapon.owner, hit_position, hit_normal)

func _apply_recoil(player_id: int, weapon: Dictionary, base: Dictionary) -> void:
	var pattern = RECOIL_PATTERNS.get(base.recoil_pattern, RECOIL_PATTERNS.default)
	var scale = base.recoil_scale
	var shot_index = weapon.shots_fired % pattern.size()
	
	var recoil = pattern[shot_index] * scale
	
	# Apply to player camera/input
	# InputManager would handle this

func _play_fire_effects(weapon: Dictionary, base: Dictionary, position: Vector3, direction: Vector3) -> void:
	# Muzzle flash
	if base.muzzle_flash != "none":
		effect_manager.play_muzzle_flash(_get_weapon_class_name(base.class), position, Quaternion(direction, Vector3.UP))
	
	# Eject casing
	if base.eject_effect != "none":
		var eject_pos = position + direction * 0.1 + Vector3(0.05, 0.1, 0)
		effect_manager.play_effect(base.eject_effect, eject_pos)
	
	# Play sound
	# AudioServer.play_sound(base.fire_sound, position)

func _play_dry_fire_sound(weapon: Dictionary) -> void:
	# Play click sound
	pass

func reload_weapon(player_id: int, weapon_id: int) -> bool:
	var weapon = get_weapon_instance(player_id, weapon_id)
	if not weapon:
		return false
	
	var base = weapon_database[weapon.key]
	
	if weapon.reloading or weapon.current_ammo >= base.magazine_size or weapon.reserve_ammo <= 0:
		return false
	
	weapon.reloading = true
	
	var reload_time = base.reload_time
	if base.reload_type == "shotgun":
		# Shotgun reload is per shell
		reload_time = base.reload_time * (base.magazine_size - weapon.current_ammo)
	
	# Play reload animation/sound
	# await get_tree().create_timer(reload_time).timeout
	
	# Calculate ammo needed
	var needed = base.magazine_size - weapon.current_ammo
	var available = min(needed, weapon.reserve_ammo)
	
	weapon.current_ammo += available
	weapon.reserve_ammo -= available
	weapon.reloading = false
	
	weapon_reloaded.emit(weapon_id)
	ammo_changed.emit(weapon_id, weapon.current_ammo, weapon.reserve_ammo)
	
	return true

func switch_fire_mode(player_id: int, weapon_id: int) -> int:
	var weapon = get_weapon_instance(player_id, weapon_id)
	if not weapon:
		return -1
	
	var base = weapon_database[weapon.key]
	if base.fire_modes.size() <= 1:
		return weapon.current_fire_mode
	
	weapon.fire_mode_index = (weapon.fire_mode_index + 1) % base.fire_modes.size()
	weapon.current_fire_mode = base.fire_modes[weapon.fire_mode_index]
	
	return weapon.current_fire_mode

func add_attachment(player_id: int, weapon_id: int, slot: String, attachment_key: String) -> bool:
	var weapon = get_weapon_instance(player_id, weapon_id)
	if not weapon:
		return false
	
	var base = weapon_database[weapon.key]
	if slot not in base.attachment_slots:
		return false
	
	weapon.attachments[slot] = attachment_key
	
	# Apply attachment stats
	_apply_attachment_stats(weapon, base, slot, attachment_key)
	
	attachment_changed.emit(weapon_id, slot, attachment_key)
	return true

func remove_attachment(player_id: int, weapon_id: int, slot: String) -> String:
	var weapon = get_weapon_instance(player_id, weapon_id)
	if not weapon:
		return ""
	
	var attachment_key = weapon.attachments.get(slot, "")
	if attachment_key:
		weapon.attachments.erase(slot)
		# Recalculate stats
		_recalculate_weapon_stats(weapon)
		attachment_changed.emit(weapon_id, slot, "")
	
	return attachment_key

func _apply_attachment_stats(weapon: Dictionary, base: Dictionary, slot: String, attachment_key: String) -> void:
	# Attachment modifiers would be defined in attachment database
	# This applies modifiers to weapon instance
	pass

func _recalculate_weapon_stats(weapon: Dictionary) -> void:
	# Recalculate all stats based on attachments
	pass

func add_ammo(player_id: int, weapon_id: int, amount: int) -> int:
	var weapon = get_weapon_instance(player_id, weapon_id)
	if not weapon:
		return 0
	
	var base = weapon_database[weapon.key]
	var max_reserve = base.reserve_ammo * 2  # Allow some extra
	
	var added = min(amount, max_reserve - weapon.reserve_ammo)
	weapon.reserve_ammo += added
	
	ammo_changed.emit(weapon_id, weapon.current_ammo, weapon.reserve_ammo)
	return added

func _get_weapon_class_name(cls: int) -> String:
	match cls:
		WeaponClass.PISTOL: return "pistol"
		WeaponClass.SMG: return "smg"
		WeaponClass.RIFLE: return "rifle"
		WeaponClass.SNIPER: return "sniper"
		WeaponClass.DMR: return "dmr"
		WeaponClass.LMG: return "lmg"
		WeaponClass.SHOTGUN: return "shotgun"
		WeaponClass.LAUNCHER: return "launcher"
		WeaponClass.MELEE: return "melee"
		WeaponClass.THROWABLE: return "throwable"
		_: return "rifle"

func _is_ads(player_id: int) -> bool:
	# Check if player is aiming down sights
	return false  # Would query player state

func _get_surface_material(collider: Object) -> String:
	# Determine surface material from collider
	return "default"

func update_heat(player_id: int, weapon_id: int, delta: float) -> void:
	var weapon = get_weapon_instance(player_id, weapon_id)
	if not weapon or weapon.heat <= 0:
		return
	
	var base = weapon_database[weapon.key]
	if base.overheat_cooldown > 0:
		weapon.heat -= delta * (100.0 / base.overheat_cooldown)
		weapon.heat = max(0.0, weapon.heat)
		
		if weapon.overheated and weapon.heat < base.overheat_threshold * 0.5:
			weapon.overheated = false