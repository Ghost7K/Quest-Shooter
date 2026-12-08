extends Node

## AIManager - Soldier AI system using Recast Navigation for Quest-Shooter
## Handles behavior trees, squad tactics, navigation, combat, and coordination

signal ai_spawned(ai_id: int, unit_type: String)
signal ai_destroyed(ai_id: int)
signal ai_state_changed(ai_id: int, new_state: String)
signal squad_formed(squad_id: int, leader_id: int, member_ids: Array[int])
signal squad_order_issued(squad_id: int, order: String, target: Variant)
signal combat_engaged(ai_id: int, target_id: int)
signal combat_disengaged(ai_id: int)

enum AIState { IDLE, PATROL, INVESTIGATE, PURSUE, ENGAGE, SUPPRESS, FLANK, RETREAT, SEEK_COVER, RELOAD, HEAL, REVIVE, INTERACT, VEHICLE, DEAD }
enum UnitType { RIFLEMAN, GRENADIER, MEDIC, ENGINEER, SNIPER, MACHINE_GUNNER, ROCKETEER, LEADER, DRIVER, PILOT, CIVILIAN }
enum ThreatLevel { NONE, LOW, MEDIUM, HIGH, CRITICAL }
enum SquadFormation { WEDGE, LINE, COLUMN, DIAMOND, CIRCLE, FILE }

@onready var navigation_server = NavigationManager
@onready var physics_server = PhysicsManager
@onready var weapon_manager = WeaponManager

var ai_units: Dictionary = {}  # ai_id -> unit_data
var squads: Dictionary = {}  # squad_id -> squad_data
var next_ai_id: int = 1
var next_squad_id: int = 1

var global_threat_map: Dictionary = {}  # position -> threat_level
var known_enemies: Dictionary = {}  # ai_id -> {enemy_id -> threat_info}
var shared_intel: Array = []  # Shared intelligence across AI

const UNIT_CONFIGS = {
	UnitType.RIFLEMAN: {
		"health": 100,
		"armor": 20,
		"speed": 5.0,
		"weapon": "m4a1",
		"secondary": "glock17",
		"grenades": 2,
		"equipment": ["medkit"],
		"accuracy": 0.75,
		"reaction_time": 0.3,
		"engagement_range": 300,
		"preferred_range": 150,
		"aggression": 0.6,
		"courage": 0.7,
		"skills": ["suppress", "flank", "grenade"]
	},
	UnitType.GRENADIER: {
		"health": 100,
		"armor": 25,
		"speed": 4.5,
		"weapon": "hk416",
		"secondary": "m1911",
		"grenades": 4,
		"equipment": ["smoke_grenade", "flashbang"],
		"accuracy": 0.7,
		"reaction_time": 0.35,
		"engagement_range": 350,
		"preferred_range": 200,
		"aggression": 0.7,
		"courage": 0.65,
		"skills": ["grenade_launcher", "suppress", "area_denial"]
	},
	UnitType.MEDIC: {
		"health": 100,
		"armor": 15,
		"speed": 5.0,
		"weapon": "mp5",
		"secondary": "glock17",
		"grenades": 1,
		"equipment": ["medkit", "defibrillator", "bandages"],
		"accuracy": 0.65,
		"reaction_time": 0.4,
		"engagement_range": 100,
		"preferred_range": 50,
		"aggression": 0.3,
		"courage": 0.8,
		"skills": ["heal", "revive", "triage"]
	},
	UnitType.ENGINEER: {
		"health": 100,
		"armor": 30,
		"speed": 4.0,
		"weapon": "mp7",
		"secondary": "m1911",
		"grenades": 2,
		"equipment": ["repair_tool", "c4", "mine_detector", "build_tool"],
		"accuracy": 0.6,
		"reaction_time": 0.45,
		"engagement_range": 75,
		"preferred_range": 30,
		"aggression": 0.4,
		"courage": 0.7,
		"skills": ["repair", "build", "demolish", "hack"]
	},
	UnitType.SNIPER: {
		"health": 80,
		"armor": 10,
		"speed": 4.0,
		"weapon": "m110",
		"secondary": "m1911",
		"grenades": 2,
		"equipment": ["spotting_scope", "claymore", "ghillie"],
		"accuracy": 0.95,
		"reaction_time": 0.2,
		"engagement_range": 800,
		"preferred_range": 500,
		"aggression": 0.5,
		"courage": 0.6,
		"skills": ["precision_shot", "spot", "relocate", "overwatch"]
	},
	UnitType.MACHINE_GUNNER: {
		"health": 120,
		"armor": 35,
		"speed": 3.5,
		"weapon": "m249",
		"secondary": "glock17",
		"grenades": 1,
		"equipment": ["bipod", "ammo_box"],
		"accuracy": 0.6,
		"reaction_time": 0.4,
		"engagement_range": 500,
		"preferred_range": 300,
		"aggression": 0.8,
		"courage": 0.75,
		"skills": ["suppress", "hold_position", "lockdown"]
	},
	UnitType.ROCKETEER: {
		"health": 100,
		"armor": 20,
		"speed": 4.0,
		"weapon": "m4a1",
		"secondary": "rpg7",
		"grenades": 1,
		"equipment": ["targeting_laser"],
		"accuracy": 0.7,
		"reaction_time": 0.5,
		"engagement_range": 500,
		"preferred_range": 250,
		"aggression": 0.6,
		"courage": 0.65,
		"skills": ["anti_vehicle", "anti_structure", "area_denial"]
	},
	UnitType.LEADER: {
		"health": 100,
		"armor": 25,
		"speed": 5.0,
		"weapon": "hk416",
		"secondary": "glock17",
		"grenades": 3,
		"equipment": ["radio", "binoculars", "map", "drone"],
		"accuracy": 0.8,
		"reaction_time": 0.25,
		"engagement_range": 300,
		"preferred_range": 150,
		"aggression": 0.65,
		"courage": 0.9,
		"skills": ["command", "coordinate", "call_support", "rally"]
	}
}

const BEHAVIOR_TREES = {
	"patrol": ["patrol_path", "scan_area", "report"],
	"guard": ["hold_position", "scan_sector", "challenge", "engage"],
	"assault": ["approach", "suppress", "flank", "clear_room", "secure"],
	"defend": ["setup_perimeter", "assign_sectors", "watch", "fall_back"],
	"search_destroy": ["search_area", "locate_target", "engage", "confirm_kill"],
	"recon": ["move_covert", "observe", "report", "exfiltrate"],
	"escort": ["form_formation", "protect_vip", "react_threat", "continue"],
	"vehicle": ["enter_vehicle", "drive_to", "dismount", "support"],
	"helicopter": ["board", "fly_to", "insert", "extract"]
}

func _ready() -> void:
	# Connect to navigation server signals
	navigation_server.navmesh_ready.connect(_on_navmesh_ready)
	
	# Initialize threat map update timer
	var threat_timer = Timer.new()
	threat_timer.wait_time = 1.0 / 60.0
	threat_timer.autostart = true
	threat_timer.one_shot = false
	threat_timer.timeout.connect(_update_threat_map_loop)
	add_child(threat_timer)

func _on_navmesh_ready(region_name: String) -> void:
	print("AIManager: Navmesh ready for ", region_name)
	# Process pending path requests

func spawn_ai(unit_type: UnitType, position: Vector3, team: int = 1, squad_id: int = -1) -> int:
	var config = UNIT_CONFIGS[unit_type]
	var ai_id = next_ai_id
	next_ai_id += 1
	
	# Create AI unit data
	var unit = {
		"id": ai_id,
		"type": unit_type,
		"team": team,
		"squad": squad_id,
		"position": position,
		"rotation": 0.0,
		"velocity": Vector3.ZERO,
		"state": AIState.IDLE,
		"previous_state": AIState.IDLE,
		"state_timer": 0.0,
		"health": config.health,
		"max_health": config.health,
		"armor": config.armor,
		"speed": config.speed,
		"weapon": config.weapon,
		"secondary_weapon": config.secondary,
		"grenades": config.grenades,
		"equipment": config.equipment.duplicate(),
		"accuracy": config.accuracy,
		"reaction_time": config.reaction_time,
		"engagement_range": config.engagement_range,
		"preferred_range": config.preferred_range,
		"aggression": config.aggression,
		"courage": config.courage,
		"skills": config.skills.duplicate(),
		"current_path": [],
		"path_index": 0,
		"path_target": Vector3.ZERO,
		"target_enemy": -1,
		"last_known_enemy_pos": Vector3.ZERO,
		"suppression": 0.0,
		"morale": 1.0,
		"ammo": -1,  # -1 = unlimited for AI
		"cover_position": Vector3.ZERO,
		"cover_node": null,
		"orders": {},
		"formation_offset": Vector3.ZERO,
		"behavior_tree": "patrol",
		"bt_index": 0,
		"blackboard": {},
		"vehicle": -1,
		"vehicle_seat": -1
	}
	
	# Create weapon instance
	var weapon_instance = weapon_manager.create_weapon_instance(config.weapon, ai_id)
	unit.weapon_instance_id = weapon_instance.id
	
	# Create secondary weapon
	var secondary_instance = weapon_manager.create_weapon_instance(config.secondary, ai_id)
	unit.secondary_instance_id = secondary_instance.id
	
	# Add to squads if specified
	if squad_id >= 0 and squads.has(squad_id):
		squads[squad_id].members.append(ai_id)
	elif squad_id == -1:
		# Try to join existing squad or create new
		_assign_to_squad(ai_id, team)
	
	ai_units[ai_id] = unit
	ai_spawned.emit(ai_id, str(unit_type))
	
	# Spawn physical node in world (would be done via MultiplayerManager)
	# _spawn_ai_node(ai_id)
	
	return ai_id

func _assign_to_squad(ai_id: int, team: int) -> void:
	# Find squad with same team and space
	for squad_id in squads:
		var squad = squads[squad_id]
		if squad.team == team and squad.members.size() < 9:
			squad.members.append(ai_id)
			ai_units[ai_id].squad = squad_id
			return
	
	# Create new squad
	create_squad(team, ai_id)

func create_squad(team: int, leader_id: int = -1) -> int:
	var squad_id = next_squad_id
	next_squad_id += 1
	
	var leader = leader_id
	if leader < 0:
		# Find first AI of this team without squad
		for ai_id in ai_units:
			var unit = ai_units[ai_id]
			if unit.team == team and unit.squad < 0:
				leader = ai_id
				break
	
	if leader < 0:
		return -1
	
	var squad = {
		"id": squad_id,
		"team": team,
		"leader": leader,
		"members": [leader],
		"formation": SquadFormation.WEDGE,
		"formation_spacing": 5.0,
		"orders": {},
		"current_order": "none",
		"order_target": null,
		"shared_targets": [],
		"casualties": 0,
		"morale": 1.0,
		"cohesion": 1.0
	}
	
	ai_units[leader].squad = squad_id
	squads[squad_id] = squad
	squad_formed.emit(squad_id, leader, [leader])
	
	return squad_id

func remove_ai(ai_id: int) -> void:
	if not ai_units.has(ai_id):
		return
	
	var unit = ai_units[ai_id]
	
	# Remove from squad
	if unit.squad >= 0 and squads.has(unit.squad):
		squads[unit.squad].members.erase(ai_id)
		if squads[unit.squad].leader == ai_id:
			_reassign_squad_leader(unit.squad)
	
	# Clean up
	ai_units.erase(ai_id)
	ai_destroyed.emit(ai_id)

func _reassign_squad_leader(squad_id: int) -> void:
	var squad = squads[squad_id]
	if squad.members.is_empty():
		squads.erase(squad_id)
		return
	
	# Promote highest ranking member
	var new_leader = squad.members[0]
	squad.leader = new_leader
	ai_units[new_leader].squad = squad_id
	print("AIManager: New squad leader ", new_leader, " for squad ", squad_id)

func update_ai(delta: float) -> void:
	# Update all AI units
	for ai_id in ai_units:
		var unit = ai_units[ai_id]
		if unit.state != AIState.DEAD:
			_update_unit(unit, delta)
	
	# Update squads
	for squad_id in squads:
		var squad = squads[squad_id]
		_update_squad(squad, delta)
	
	# Decay threat map
	_decay_threat_map(delta)
	
	# Update shared intel
	_update_shared_intel(delta)

func _update_unit(unit: Dictionary, delta: float) -> void:
	unit.state_timer += delta
	
	# Update suppression
	if unit.suppression > 0:
		unit.suppression = max(0.0, unit.suppression - delta * 0.5)
	
	# Update morale based on suppression and casualties
	_update_morale(unit, delta)
	
	# Run behavior tree
	_run_behavior_tree(unit, delta)
	
	# Movement
	_update_movement(unit, delta)
	
	# Combat
	_update_combat(unit, delta)
	
	# Sensors
	_update_sensors(unit, delta)

func _update_morale(unit: Dictionary, delta: float) -> void:
	var target_morale = 1.0
	
	# Suppression reduces morale
	target_morale -= unit.suppression * 0.5
	
	# Health affects morale
	var health_ratio = unit.health / unit.max_health
	target_morale *= lerp(0.3, 1.0, health_ratio)
	
	# Squad casualties
	if unit.squad >= 0 and squads.has(unit.squad):
		var squad = squads[unit.squad]
		var casualty_ratio = squad.casualties / max(1, squad.members.size() + squad.casualties)
		target_morale -= casualty_ratio * 0.3
	
	unit.morale = lerp(unit.morale, target_morale, delta * 2.0)
	unit.morale = clamp(unit.morale, 0.0, 1.0)
	
	# Break morale
	if unit.morale < 0.2 and unit.state != AIState.RETREAT and unit.state != AIState.DEAD:
		_set_state(unit, AIState.RETREAT)

func _run_behavior_tree(unit: Dictionary, delta: float) -> void:
	var bt_name = unit.behavior_tree
	var bt = BEHAVIOR_TREES.get(bt_name, BEHAVIOR_TREES.patrol)
	
	if unit.bt_index >= bt.size():
		unit.bt_index = 0
	
	var current_node = bt[unit.bt_index]
	
	# Execute behavior node
	var result = _execute_bt_node(unit, current_node, delta)
	
	if result == "success":
		unit.bt_index += 1
	elif result == "running":
		pass  # Continue current node
	elif result == "failure":
		# Handle failure - could retry, fallback, or abort
		unit.bt_index = 0

func _execute_bt_node(unit: Dictionary, node: String, delta: float) -> String:
	match node:
		"patrol_path":
			return _bt_patrol_path(unit, delta)
		"scan_area":
			return _bt_scan_area(unit, delta)
		"report":
			return _bt_report(unit, delta)
		"hold_position":
			return _bt_hold_position(unit, delta)
		"scan_sector":
			return _bt_scan_sector(unit, delta)
		"challenge":
			return _bt_challenge(unit, delta)
		"engage":
			return _bt_engage(unit, delta)
		"approach":
			return _bt_approach(unit, delta)
		"suppress":
			return _bt_suppress(unit, delta)
		"flank":
			return _bt_flank(unit, delta)
		"clear_room":
			return _bt_clear_room(unit, delta)
		"secure":
			return _bt_secure(unit, delta)
		"setup_perimeter":
			return _bt_setup_perimeter(unit, delta)
		"assign_sectors":
			return _bt_assign_sectors(unit, delta)
		"watch":
			return _bt_watch(unit, delta)
		"fall_back":
			return _bt_fall_back(unit, delta)
		"search_area":
			return _bt_search_area(unit, delta)
		"locate_target":
			return _bt_locate_target(unit, delta)
		"confirm_kill":
			return _bt_confirm_kill(unit, delta)
		"move_covert":
			return _bt_move_covert(unit, delta)
		"observe":
			return _bt_observe(unit, delta)
		"exfiltrate":
			return _bt_exfiltrate(unit, delta)
		"form_formation":
			return _bt_form_formation(unit, delta)
		"protect_vip":
			return _bt_protect_vip(unit, delta)
		"react_threat":
			return _bt_react_threat(unit, delta)
		"continue_mission":
			return _bt_continue_mission(unit, delta)
		"enter_vehicle":
			return _bt_enter_vehicle(unit, delta)
		"drive_to":
			return _bt_drive_to(unit, delta)
		"dismount":
			return _bt_dismount(unit, delta)
		"support":
			return _bt_support(unit, delta)
		_:
			return "success"

# Behavior tree node implementations
func _bt_patrol_path(unit: Dictionary, delta: float) -> String:
	if unit.current_path.is_empty():
		# Generate new patrol path
		unit.path_target = _find_patrol_point(unit.position)
		_request_path(unit, unit.path_target)
		return "running"
	
	if unit.path_index >= unit.current_path.size():
		unit.current_path.clear()
		unit.path_index = 0
		return "success"
	
	var target = unit.current_path[unit.path_index]
	if unit.position.distance_to(target) < 1.0:
		unit.path_index += 1
	
	return "running"

func _bt_scan_area(unit: Dictionary, delta: float) -> String:
	# Rotate and scan for enemies
	unit.rotation += delta * 0.5
	return "running"

func _bt_report(unit: Dictionary, delta: float) -> String:
	# Report status to squad leader
	if unit.squad >= 0:
		_share_intel(unit.squad, {
			"type": "status",
			"ai_id": unit.id,
			"position": unit.position,
			"state": unit.state
		})
	return "success"

func _bt_hold_position(unit: Dictionary, delta: float) -> String:
	var order_pos = unit.orders.get("hold_position", unit.position)
	if unit.position.distance_to(order_pos) > 2.0:
		_request_path(unit, order_pos)
		return "running"
	return "running"

func _bt_scan_sector(unit: Dictionary, delta: float) -> String:
	# Scan assigned sector
	var sector = unit.orders.get("sector", 0)
	unit.rotation = sector + sin(Time.get_ticks_msec() * 0.001) * 45.0
	return "running"

func _bt_challenge(unit: Dictionary, delta: float) -> String:
	# Issue verbal challenge to unknown contact
	return "success"

func _bt_engage(unit: Dictionary, delta: float) -> String:
	if unit.target_enemy < 0:
		return "failure"
	
	var enemy = _get_target(unit.target_enemy)
	if not enemy:
		unit.target_enemy = -1
		return "failure"
	
	# Check range
	var dist = unit.position.distance_to(enemy.position)
	if dist > unit.engagement_range:
		_set_state(unit, AIState.PURSUE)
		return "running"
	
	# Fire weapon
	_fire_at_target(unit, enemy)
	
	# Check if should move to better position
	if dist < unit.preferred_range * 0.5:
		_set_state(unit, AIState.SEEK_COVER)
	
	return "running"

func _bt_approach(unit: Dictionary, delta: float) -> String:
	var target = unit.orders.get("approach_target", unit.path_target)
	if unit.position.distance_to(target) < 5.0:
		return "success"
	
	_request_path(unit, target)
	return "running"

func _bt_suppress(unit: Dictionary, delta: float) -> String:
	if unit.target_enemy < 0:
		return "failure"
	
	var enemy = _get_target(unit.target_enemy)
	if not enemy:
		return "failure"
	
	# Suppressive fire - shoot near target
	var suppress_pos = enemy.position + Vector3(randf_range(-2, 2), 0, randf_range(-2, 2))
	_fire_at_position(unit, suppress_pos)
	
	return "running"

func _bt_flank(unit: Dictionary, delta: float) -> String:
	if unit.target_enemy < 0:
		return "failure"
	
	var enemy = _get_target(unit.target_enemy)
	if not enemy:
		return "failure"
	
	# Calculate flank position
	var flank_pos = _calculate_flank_position(unit, enemy)
	_request_path(unit, flank_pos)
	
	if unit.position.distance_to(flank_pos) < 3.0:
		return "success"
	
	return "running"

func _bt_clear_room(unit: Dictionary, delta: float) -> String:
	# Room clearing logic
	return "running"

func _bt_secure(unit: Dictionary, delta: float) -> String:
	# Secure objective
	return "success"

func _bt_setup_perimeter(unit: Dictionary, delta: float) -> String:
	# Setup defensive perimeter
	return "success"

func _bt_assign_sectors(unit: Dictionary, delta: float) -> String:
	# Assign fire sectors to squad
	return "success"

func _bt_watch(unit: Dictionary, delta: float) -> String:
	# Watch assigned sector
	return "running"

func _bt_fall_back(unit: Dictionary, delta: float) -> String:
	var fallback_pos = unit.orders.get("fallback_position", unit.position - unit.velocity * 20)
	_request_path(unit, fallback_pos)
	
	if unit.position.distance_to(fallback_pos) < 5.0:
		return "success"
	return "running"

func _bt_search_area(unit: Dictionary, delta: float) -> String:
	# Search pattern
	return _bt_patrol_path(unit, delta)

func _bt_locate_target(unit: Dictionary, delta: float) -> String:
	# Use sensors to locate target
	return "running"

func _bt_confirm_kill(unit: Dictionary, delta: float) -> String:
	# Verify target neutralized
	return "success"

func _bt_move_covert(unit: Dictionary, delta: float) -> String:
	# Stealth movement
	return _bt_patrol_path(unit, delta)

func _bt_observe(unit: Dictionary, delta: float) -> String:
	# Observe from concealed position
	return "running"

func _bt_exfiltrate(unit: Dictionary, delta: float) -> String:
	# Exit area
	return _bt_patrol_path(unit, delta)

func _bt_form_formation(unit: Dictionary, delta: float) -> String:
	if unit.squad < 0:
		return "failure"
	
	var squad = squads[unit.squad]
	var leader = ai_units.get(squad.leader)
	if not leader:
		return "failure"
	
	# Calculate formation position
	var formation_pos = _calculate_formation_position(unit, leader, squad)
	_request_path(unit, formation_pos)
	
	if unit.position.distance_to(formation_pos) < 2.0:
		return "success"
	
	return "running"

func _bt_protect_vip(unit: Dictionary, delta: float) -> String:
	# Protect VIP
	var vip_id = unit.orders.get("vip_id", -1)
	if vip_id < 0:
		return "failure"
	
	# Stay near VIP
	return "running"

func _bt_react_threat(unit: Dictionary, delta: float) -> String:
	# React to immediate threat
	return "success"

func _bt_continue_mission(unit: Dictionary, delta: float) -> String:
	return "success"

func _bt_enter_vehicle(unit: Dictionary, delta: float) -> String:
	# Enter assigned vehicle
	return "success"

func _bt_drive_to(unit: Dictionary, delta: float) -> String:
	# Drive vehicle to destination
	return "running"

func _bt_dismount(unit: Dictionary, delta: float) -> String:
	# Exit vehicle
	return "success"

func _bt_support(unit: Dictionary, delta: float) -> String:
	# Provide fire support
	return "running"

func _calculate_flank_position(unit: Dictionary, enemy: Dictionary) -> Vector3:
	# Calculate position to flank enemy
	var to_enemy = (enemy.position - unit.position).normalized()
	var perpendicular = Vector3(-to_enemy.z, 0, to_enemy.x)
	
	# Flank from side with more cover
	var left_pos = enemy.position + perpendicular * unit.preferred_range
	var right_pos = enemy.position - perpendicular * unit.preferred_range
	
	var left_cover = _find_cover_near(left_pos)
	var right_cover = _find_cover_near(right_pos)
	
	if left_cover && right_cover:
		return left_cover if randf() > 0.5 else right_cover
	elif left_cover:
		return left_cover
	elif right_cover:
		return right_cover
	
	return left_pos if randf() > 0.5 else right_pos

func _calculate_formation_position(unit: Dictionary, leader: Dictionary, squad: Dictionary) -> Vector3:
	var formation = squad.formation
	var spacing = squad.formation_spacing
	var index = squad.members.find(unit.id)
	
	if index < 0:
		return leader.position
	
	# Remove leader from index calculation
	if index == 0:
		return leader.position
	
	index -= 1
	
	var forward = Vector3(sin(leader.rotation), 0, cos(leader.rotation))
	var right = Vector3(forward.z, 0, -forward.x)
	
	match formation:
		SquadFormation.WEDGE:
			var row = int(sqrt(index * 2))
			var pos_in_row = index - (row * (row + 1)) / 2
			var offset = forward * (row + 1) * spacing + right * (pos_in_row - row * 0.5) * spacing
			return leader.position + offset
		
		SquadFormation.LINE:
			var offset = right * (index - (squad.members.size() - 2) * 0.5) * spacing
			return leader.position + offset
		
		SquadFormation.COLUMN:
			return leader.position - forward * (index + 1) * spacing
		
		SquadFormation.DIAMOND:
			# Diamond formation
			var positions = [
				forward * spacing,
				right * spacing,
				-forward * spacing,
				-right * spacing,
				forward * spacing * 2,
				right * spacing * 2
			]
			if index < positions.size():
				return leader.position + positions[index]
			return leader.position
		
		_:
			return leader.position

func _find_patrol_point(from_pos: Vector3) -> Vector3:
	# Find random patrol point within range
	for i in range(10):
		var angle = randf() * TAU
		var dist = randf_range(20, 100)
		var target = from_pos + Vector3(cos(angle), 0, sin(angle)) * dist
		
		if navigation_server.is_point_on_navmesh(target):
			return target
	
	return from_pos

func _find_cover_near(position: Vector3) -> Vector3:
	# Find cover position near given position
	# Would query navigation server for cover points
	return Vector3.ZERO

func _request_path(unit: Dictionary, target: Vector3) -> void:
	var path = navigation_server.compute_path(unit.position, target, "SOLDIER")
	if path.size() > 0:
		unit.current_path = path
		unit.path_index = 0
		unit.path_target = target
	else:
		unit.current_path.clear()
		unit.path_index = 0

func _update_movement(unit: Dictionary, delta: float) -> void:
	if unit.current_path.is_empty() or unit.path_index >= unit.current_path.size():
		return
	
	var target = unit.current_path[unit.path_index]
	var to_target = target - unit.position
	to_target.y = 0
	
	var dist = to_target.length()
	if dist < 1.0:
		unit.path_index += 1
		return
	
	var direction = to_target.normalized()
	var speed = unit.speed
	
	# Reduce speed near waypoint
	if dist < 3.0:
		speed *= dist / 3.0
	
	# Apply movement
	unit.velocity = direction * speed
	unit.position += unit.velocity * delta
	unit.rotation = atan2(direction.x, direction.z)

func _update_combat(unit: Dictionary, delta: float) -> void:
	if unit.target_enemy < 0:
		return
	
	var enemy = _get_target(unit.target_enemy)
	if not enemy:
		unit.target_enemy = -1
		return
	
	var dist = unit.position.distance_to(enemy.position)
	
	# Check if should switch weapons
	if dist < 20.0 and unit.weapon != unit.secondary_weapon:
		# Switch to secondary for close quarters
		pass
	
	# Fire if in range and has LOS
	if dist <= unit.engagement_range:
		var hit = physics_server.raycast_3d(unit.position + Vector3(0, 1.7, 0), enemy.position + Vector3(0, 1.7, 0))
		if hit and hit.collider == enemy.collider:
			_fire_at_target(unit, enemy)
		else:
			# No LOS, try to get LOS
			_set_state(unit, AIState.SEEK_COVER)

func _fire_at_target(unit: Dictionary, enemy: Dictionary) -> void:
	# Fire weapon at target
	var weapon_id = unit.weapon_instance_id
	var start_pos = unit.position + Vector3(0, 1.7, 0)
	var direction = (enemy.position - unit.position).normalized()
	
	# Apply accuracy
	var accuracy = unit.accuracy
	accuracy *= 1.0 - unit.suppression * 0.5
	accuracy *= unit.morale
	
	if randf() < accuracy:
		weapon_manager.fire_weapon(unit.id, weapon_id, start_pos, direction, 1.0/60.0)
	else:
		# Miss - suppress near target
		var miss_dir = direction + Vector3(randf_range(-0.2, 0.2), randf_range(-0.1, 0.1), randf_range(-0.2, 0.2)).normalized()
		weapon_manager.fire_weapon(unit.id, weapon_id, start_pos, miss_dir, 1.0/60.0)

func _fire_at_position(unit: Dictionary, position: Vector3) -> void:
	var weapon_id = unit.weapon_instance_id
	var start_pos = unit.position + Vector3(0, 1.7, 0)
	var direction = (position - unit.position).normalized()
	
	weapon_manager.fire_weapon(unit.id, weapon_id, start_pos, direction, 1.0/60.0)

func _update_sensors(unit: Dictionary, delta: float) -> void:
	# Vision cone check
	# Hearing
	# Shared intel
	
	var detected_enemies = _detect_enemies(unit)
	
	for enemy_id in detected_enemies:
		_on_enemy_detected(unit, enemy_id)

func _detect_enemies(unit: Dictionary) -> Array[int]:
	var enemies = []
	
	# Check shared intel
	for intel in shared_intel:
		if intel.type == "enemy_spotted":
			var enemy_pos = intel.position
			var dist = unit.position.distance_to(enemy_pos)
			if dist < unit.engagement_range:
				enemies.append(intel.enemy_id)
	
	# Local detection would be done via physics queries
	return enemies

func _on_enemy_detected(unit: Dictionary, enemy_id: int) -> void:
	if unit.target_enemy < 0:
		unit.target_enemy = enemy_id
		unit.last_known_enemy_pos = _get_target(enemy_id).position
		_set_state(unit, AIState.ENGAGE)
		combat_engaged.emit(unit.id, enemy_id)
		
		# Share with squad
		_share_intel(unit.squad, {
			"type": "enemy_spotted",
			"enemy_id": enemy_id,
			"position": unit.last_known_enemy_pos,
			"reporter": unit.id,
			"time": Time.get_ticks_msec() / 1000.0
		})

func _share_intel(squad_id: int, intel: Dictionary) -> void:
	if squad_id < 0:
		return
	
	shared_intel.append(intel)
	
	# Limit shared intel size
	if shared_intel.size() > 100:
		shared_intel.pop_front()

func _update_shared_intel(delta: float) -> void:
	# Remove old intel
	var current_time = Time.get_ticks_msec() / 1000.0
	var valid_intel = []
	
	for intel in shared_intel:
		if current_time - intel.time < 30.0:  # 30 second expiry
			valid_intel.append(intel)
	
	shared_intel = valid_intel

func _update_squad(squad: Dictionary, delta: float) -> void:
	# Update squad cohesion
	var leader = ai_units.get(squad.leader)
	if not leader:
		return
	
	# Calculate cohesion based on member proximity
	var total_dist = 0.0
	var count = 0
	
	for member_id in squad.members:
		var member = ai_units.get(member_id)
		if member and member.state != AIState.DEAD:
			total_dist += member.position.distance_to(leader.position)
			count += 1
	
	if count > 0:
		var avg_dist = total_dist / count
		squad.cohesion = clamp(1.0 - avg_dist / 100.0, 0.0, 1.0)
	
	# Execute squad orders
	_execute_squad_order(squad, delta)

func _execute_squad_order(squad: Dictionary, delta: float) -> void:
	var order = squad.current_order
	
	match order:
		"move":
			_squad_move(squad, delta)
		"attack":
			_squad_attack(squad, delta)
		"defend":
			_squad_defend(squad, delta)
		"flank":
			_squad_flank(squad, delta)
		"suppress":
			_squad_suppress(squad, delta)
		"retreat":
			_squad_retreat(squad, delta)
		_:
			pass

func _squad_move(squad: Dictionary, delta: float) -> void:
	# Move squad in formation
	var target = squad.order_target
	for member_id in squad.members:
		var member = ai_units.get(member_id)
		if member:
			_request_path(member, target)

func _squad_attack(squad: Dictionary, delta: float) -> void:
	# Coordinated attack
	var target_id = squad.order_target
	for member_id in squad.members:
		var member = ai_units.get(member_id)
		if member:
			member.target_enemy = target_id
			_set_state(member, AIState.ENGAGE)

func _squad_defend(squad: Dictionary, delta: float) -> void:
	# Setup defensive perimeter
	var center = squad.order_target
	var radius = 20.0
	
	for i in range(squad.members.size()):
		var member_id = squad.members[i]
		var member = ai_units.get(member_id)
		if member:
			var angle = (i / max(1, squad.members.size())) * TAU
			var pos = center + Vector3(cos(angle), 0, sin(angle)) * radius
			member.orders["hold_position"] = pos
			_set_state(member, AIState.IDLE)  # Will hold position

func _squad_flank(squad: Dictionary, delta: float) -> void:
	# Flank maneuver
	var target_id = squad.order_target
	var target = _get_target(target_id)
	if not target:
		return
	
	# Split squad into base of fire and maneuver element
	var half = squad.members.size() / 2
	
	for i in range(squad.members.size()):
		var member_id = squad.members[i]
		var member = ai_units.get(member_id)
		if not member:
			continue
		
		if i < half:
			# Base of fire - suppress
			member.target_enemy = target_id
			_set_state(member, AIState.SUPPRESS)
		else:
			# Maneuver - flank
			var flank_pos = _calculate_flank_position(member, target)
			_request_path(member, flank_pos)
			_set_state(member, AIState.FLANK)

func _squad_suppress(squad: Dictionary, delta: float) -> void:
	# Suppressive fire on area
	var target_pos = squad.order_target
	for member_id in squad.members:
		var member = ai_units.get(member_id)
		if member and "suppress" in member.skills:
			_set_state(member, AIState.SUPPRESS)
			member.orders["suppress_position"] = target_pos

func _squad_retreat(squad: Dictionary, delta: float) -> void:
	# Ordered retreat
	var fallback = squad.order_target
	for member_id in squad.members:
		var member = ai_units.get(member_id)
		if member:
			member.orders["fallback_position"] = fallback
			_set_state(member, AIState.RETREAT)

func _get_target(target_id: int) -> Dictionary:
	# Get target entity (player or AI)
	# This would query the game world
	return {}

func _set_state(unit: Dictionary, new_state: AIState) -> void:
	if unit.state != new_state:
		unit.previous_state = unit.state
		unit.state = new_state
		unit.state_timer = 0.0
		ai_state_changed.emit(unit.id, str(new_state))

func _update_threat_map_loop() -> void:
	# This is called via Timer, not call_deferred loop
	var delta = 1.0 / 60.0  # Assume 60 FPS
	_decay_threat_map(delta)

func _update_threat_map(delta: float) -> void:
	# Decay threat map
	# This is called from _decay_threat_map
	pass

func _decay_threat_map(delta: float) -> void:
	var to_remove = []
	for pos in global_threat_map:
		var threat = global_threat_map[pos]
		threat -= delta * 0.1
		if threat <= 0:
			to_remove.append(pos)
		else:
			global_threat_map[pos] = threat
	
	for pos in to_remove:
		global_threat_map.erase(pos)

func issue_squad_order(squad_id: int, order: String, target: Variant) -> void:
	if not squads.has(squad_id):
		return
	
	var squad = squads[squad_id]
	squad.current_order = order
	squad.order_target = target
	squad_order_issued.emit(squad_id, order, target)

func get_ai_state(ai_id: int) -> Dictionary:
	return ai_units.get(ai_id, {})

func get_squad_info(squad_id: int) -> Dictionary:
	return squads.get(squad_id, {})

func set_ai_skill(ai_id: int, skill: String, value: bool) -> void:
	if ai_units.has(ai_id):
		if value:
			ai_units[ai_id].skills.append(skill)
		else:
			ai_units[ai_id].skills.erase(skill)