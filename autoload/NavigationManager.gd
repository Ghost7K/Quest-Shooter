extends Node

## NavigationManager - Manages Recast Navigation for AI pathfinding
## Handles navmesh baking, dynamic obstacles, agent avoidance

class_name NavigationManagerScript

signal navmesh_ready(region_name: String)
signal navmesh_updated(region_name: String)
signal agent_path_computed(agent_id: int, path: Array[Vector3])

var nav_regions: Dictionary = {}
var agent_avoidance_enabled: bool = true
var dynamic_obstacles: Dictionary = {}

const NAVIGATION_LAYERS = {
	"GROUND": 0,
	"WATER": 1,
	"AIR": 2,
	"CLIMB": 3,
	"VEHICLE": 4
}

const AGENT_RADIUS = {
	"SOLDIER": 0.35,
	"CIVILIAN": 0.3,
	"DRONE": 0.2,
	"VEHICLE_LIGHT": 1.5,
	"VEHICLE_HEAVY": 3.0,
	"LARGE_CREATURE": 1.0
}

func _ready() -> void:
	_setup_default_regions()
	
func _setup_default_regions() -> void:
	create_navigation_region("main", NAVIGATION_LAYERS.GROUND, Vector3(4000, 200, 4000), Vector3(0, 100, 0))
	create_navigation_region("water", NAVIGATION_LAYERS.WATER, Vector3(4000, 50, 4000), Vector3(0, 0, 0))
	create_navigation_region("air", NAVIGATION_LAYERS.AIR, Vector3(4000, 500, 4000), Vector3(0, 200, 0))

func create_navigation_region(region_name: String, layer: int, size: Vector3, position: Vector3 = Vector3.ZERO) -> void:
	var region = NavigationRegion3D.new()
	region.name = region_name
	region.navigation_layers = 1 << layer
	
	var navmesh = NavigationMesh.new()
	navmesh.cell_size = 0.25
	navmesh.cell_height = 0.25
	navmesh.agent_radius = AGENT_RADIUS.SOLDIER
	navmesh.agent_height = 1.8
	navmesh.agent_max_climb = 0.5
	navmesh.agent_max_slope = 45.0
	# region_min and region_max are set automatically during baking from source geometry
	navmesh.edge_max_length = 12.0
	navmesh.edge_max_error = 1.3
	# verts_per_poly is not directly assignable in Godot 4.3
	navmesh.detail_sample_max_error = 1.0
	
	region.navigation_mesh = navmesh
	region.global_position = position
	region.navigation_layers = 1 << layer
	
	call_deferred("_bake_navigation_region", region_name)

func _bake_navigation_region(region_name: String) -> void:
	var region = nav_regions.get(region_name)
	if not region:
		return
	
	var navmesh = region.navigation_mesh
	if navmesh:
		# In Godot 4.3, use minimal source geometry without root_node
		var source_geometry = NavigationMeshSourceGeometryData3D.new()
		navmesh.bake_from_source_geometry_data(source_geometry)
		navmesh_ready.emit(region_name)

func update_navmesh_region(region_name: String, bounds: AABB = AABB()) -> void:
	var region = nav_regions.get(region_name)
	if not region:
		return
	
	var navmesh = region.navigation_mesh
	if navmesh:
		if bounds.size != Vector3.ZERO:
			navmesh.update_dirty_tiles(bounds)
		else:
			call_deferred("_bake_navigation_region", region_name)
		navmesh_updated.emit(region_name)

func add_dynamic_obstacle(obstacle_id: String, position: Vector3, radius: float, height: float) -> void:
	var obstacle = NavigationObstacle3D.new()
	obstacle.position = position
	obstacle.radius = radius
	obstacle.height = height
	obstacle.avoidance_enabled = agent_avoidance_enabled
	
	get_tree().root.add_child(obstacle)
	dynamic_obstacles[obstacle_id] = obstacle

func remove_dynamic_obstacle(obstacle_id: String) -> void:
	var obstacle = dynamic_obstacles.get(obstacle_id)
	if obstacle:
		obstacle.queue_free()
		dynamic_obstacles.erase(obstacle_id)

func update_dynamic_obstacle(obstacle_id: String, position: Vector3) -> void:
	var obstacle = dynamic_obstacles.get(obstacle_id)
	if obstacle:
		obstacle.position = position

func compute_path(start: Vector3, target: Vector3, agent_type: String = "SOLDIER", region_name: String = "main", optimize: bool = true) -> Array[Vector3]:
	var region = nav_regions.get(region_name)
	if not region:
		return []
	
	var map = region.get_navigation_map()
	if not map.is_valid():
		return []
	
	var query = NavigationPathQueryParameters3D.new()
	query.from = start
	query.to = target
	query.navigation_layers = region.navigation_layers
	
	var path = NavigationServer3D.map_get_path(map, start, target, true, region.navigation_layers)
	
	if optimize and path.size() > 2:
		path = _optimize_path(path, AGENT_RADIUS.get(agent_type, AGENT_RADIUS.SOLDIER))
	
	return path

func _optimize_path(path: Array[Vector3], agent_radius: float) -> Array[Vector3]:
	var optimized: Array[Vector3] = [path[0]]
	
	for i in range(1, path.size() - 1):
		var prev = optimized[-1]
		var current = path[i]
		var next = path[i + 1]
		
		var dir_to_next = (next - prev).normalized()
		var dir_to_current = (current - prev).normalized()
		
		if dir_to_next.dot(dir_to_current) > 0.99:
			continue
		
		optimized.append(current)
	
	optimized.append(path[-1])
	return optimized

func get_closest_point_on_navmesh(position: Vector3, region_name: String = "main", max_distance: float = 10.0) -> Vector3:
	var region = nav_regions.get(region_name)
	if not region:
		return position
	
	var map = region.get_navigation_map()
	if not map.is_valid():
		return position
	
	return NavigationServer3D.map_get_closest_point(map, position)

func is_point_on_navmesh(position: Vector3, region_name: String = "main") -> bool:
	var region = nav_regions.get(region_name)
	if not region:
		return false
	
	var map = region.get_navigation_map()
	if not map.is_valid():
		return false
	
	var closest = NavigationServer3D.map_get_closest_point(map, position)
	return closest.distance_to(position) < 0.5

func get_random_point_on_navmesh(region_name: String = "main", filter_func: Variant = null) -> Vector3:
	var region = nav_regions.get(region_name)
	if not region:
		return Vector3.ZERO
	
	var map = region.get_navigation_map()
	if not map.is_valid():
		return Vector3.ZERO
	
	var attempts = 0
	while attempts < 100:
		var random_point = NavigationServer3D.map_get_random_point(map, region.navigation_layers, filter_func)
		if not filter_func or filter_func.call(random_point):
			return random_point
		attempts += 1
	
	return Vector3.ZERO

func create_agent(agent_id: int, agent_type: String = "SOLDIER", region_name: String = "main") -> NavigationAgent3D:
	var agent = NavigationAgent3D.new()
	agent.name = "Agent_" + str(agent_id)
	
	var radius = AGENT_RADIUS.get(agent_type, AGENT_RADIUS.SOLDIER)
	agent.avoidance_enabled = agent_avoidance_enabled
	agent.path_desired_distance = 2.0
	agent.target_desired_distance = 1.0
	
	var region = nav_regions.get(region_name)
	if region:
		agent.navigation_layers = region.navigation_layers
	
	get_tree().root.add_child(agent)
	return agent

func set_avoidance_enabled(enabled: bool) -> void:
	agent_avoidance_enabled = enabled
	for obstacle in dynamic_obstacles.values():
		obstacle.avoidance_enabled = enabled