extends Node

## TerrainManager - Manages terrain for 4x4km island
## Uses heightmap-based terrain with fallback to basic mesh when HTerrain not available

class_name TerrainManagerScript

signal terrain_ready()
signal chunk_loaded(chunk_coords: Vector2i)
signal chunk_unloaded(chunk_coords: Vector2i)
signal height_updated(bounds: AABB)

var terrain: Node3D = null
var use_hterrain: bool = false

var terrain_size: Vector2i = Vector2i(4096, 4096)
var chunk_size: int = 256
var lod_count: int = 5
var max_lod_distance: float = 2000.0

var material_layers: Array[Dictionary] = []
var grass_layers: Array[Dictionary] = []
var detail_layers: Array[Dictionary] = []

var height_data: Array[float] = []
var hole_data: Array[bool] = []

func _ready() -> void:
	_initialize_terrain()
	_setup_material_layers()
	_setup_grass_layers()
	terrain_ready.emit()

func _initialize_terrain() -> void:
	# Try to use HTerrain from zylann.hterrain addon
	if ClassDB.class_exists("HTerrain"):
		use_hterrain = true
		terrain = ClassDB.instantiate("HTerrain")
		if terrain:
			terrain.name = "MainTerrain"
			terrain.set_size(terrain_size)
			terrain.set_chunk_size(chunk_size)
			terrain.set_lod_count(lod_count)
			terrain.set_max_lod_distance(max_lod_distance)
			terrain.set_use_holes(true)
			terrain.set_use_normals(true)
			terrain.set_use_color(true)
			terrain.create_collision()
			terrain.set_collision_margin(0.01)
		else:
			use_hterrain = false
	else:
		use_hterrain = false
	
	if not use_hterrain:
		terrain = Node3D.new()
		terrain.name = "MainTerrain"
		print("TerrainManager: HTerrain not available, using fallback")
	
	get_tree().root.call_deferred("add_child", terrain)
	call_deferred("_generate_initial_terrain")

func _generate_initial_terrain() -> void:
	var noise = FastNoiseLite.new()
	noise.seed = 12345
	noise.frequency = 0.001
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 6
	noise.fractal_lacunarity = 2.0
	noise.fractal_gain = 0.5
	
	height_data.resize(terrain_size.x * terrain_size.y)
	
	for z in range(terrain_size.y):
		for x in range(terrain_size.x):
			var idx = z * terrain_size.x + x
			
			var center = Vector2(terrain_size.x / 2, terrain_size.y / 2)
			var dist = Vector2(x, z).distance_to(center)
			var max_radius = min(terrain_size.x, terrain_size.y) / 2.0 * 0.9
			var island_factor = 1.0 - clamp(dist / max_radius, 0.0, 1.0)
			island_factor = pow(island_factor, 2.0)
			
			var nx = x * noise.frequency
			var nz = z * noise.frequency
			var h = noise.get_noise_2d(nx, nz)
			
			var height = h * 100.0 * island_factor
			
			# Add mountain ridges using simplex noise
			var ridge_noise = FastNoiseLite.new()
			ridge_noise.seed = 54321
			ridge_noise.frequency = 0.005
			ridge_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
			ridge_noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
			ridge_noise.fractal_octaves = 3
			var ridge = ridge_noise.get_noise_2d(nx * 5, nz * 5)
			height += abs(ridge) * 50.0 * island_factor
			
			height = clamp(height, 0.0, 200.0)
			
			height_data[idx] = height
	
	if use_hterrain:
		terrain.set_height_data(height_data)
		_generate_holes()
		terrain.update_dirty_chunks()
	else:
		_generate_fallback_mesh()
	
	print("Initial terrain generated: ", terrain_size.x, "x", terrain_size.y)

func _generate_holes() -> void:
	hole_data.resize(terrain_size.x * terrain_size.y)
	hole_data.fill(false)
	
	var cave_entrances = [
		Vector2i(1500, 2000),
		Vector2i(2500, 2800),
		Vector2i(3000, 1500)
	]
	
	for entrance in cave_entrances:
		var radius = 50
		for z in range(-radius, radius):
			for x in range(-radius, radius):
				var px = entrance.x + x
				var pz = entrance.y + z
				if px >= 0 && px < terrain_size.x && pz >= 0 && pz < terrain_size.y:
					var dist = Vector2(x, z).length()
					if dist < radius:
						var idx = pz * terrain_size.x + px
						hole_data[idx] = true
	
	if use_hterrain:
		terrain.set_hole_data(hole_data)

func _generate_fallback_mesh() -> void:
	# Generate a simple mesh for fallback using ArrayMesh directly
	var step = 16  # Lower resolution for fallback
	var vertices: PackedVector3Array = PackedVector3Array()
	var indices: PackedInt32Array = PackedInt32Array()
	var index_counter: int = 0
	
	for z in range(0, terrain_size.y, step):
		for x in range(0, terrain_size.x, step):
			var idx = z * terrain_size.x + x
			var height = height_data[idx]
			
			if height > 2.0:
				var v1 = Vector3(x, height, z)
				var v2 = Vector3(x + step, height_data[idx + step], z)
				var v3 = Vector3(x, height_data[idx + step * terrain_size.x], z + step)
				var v4 = Vector3(x + step, height_data[idx + step + step * terrain_size.x], z + step)
				
				# Triangle 1: v1, v2, v3
				vertices.append(v1)
				vertices.append(v2)
				vertices.append(v3)
				indices.append(index_counter)
				indices.append(index_counter + 1)
				indices.append(index_counter + 2)
				index_counter += 3
				
				# Triangle 2: v3, v2, v4
				vertices.append(v3)
				vertices.append(v2)
				vertices.append(v4)
				indices.append(index_counter)
				indices.append(index_counter + 1)
				indices.append(index_counter + 2)
				index_counter += 3
	
	# Create ArrayMesh with triangles
	var arrays = []
	arrays.resize(ArrayMesh.ARRAY_MAX)
	arrays[ArrayMesh.ARRAY_VERTEX] = vertices
	arrays[ArrayMesh.ARRAY_INDEX] = indices
	
	var array_mesh = ArrayMesh.new()
	# In Godot 4.3, PRIMITIVES_TRIANGLES = 0
	array_mesh.add_surface_from_arrays(0, arrays)
	
	var mesh_instance = MeshInstance3D.new()
	mesh_instance.mesh = array_mesh
	terrain.call_deferred("add_child", mesh_instance)

func _setup_material_layers() -> void:
	material_layers = [
		{"name": "sand", "tiling": 50.0, "min_height": 0.0, "max_height": 5.0, "min_slope": 0.0, "max_slope": 30.0},
		{"name": "grass", "tiling": 30.0, "min_height": 2.0, "max_height": 80.0, "min_slope": 0.0, "max_slope": 45.0},
		{"name": "dirt", "tiling": 40.0, "min_height": 5.0, "max_height": 120.0, "min_slope": 30.0, "max_slope": 90.0},
		{"name": "rock", "tiling": 20.0, "min_height": 80.0, "max_height": 200.0, "min_slope": 45.0, "max_slope": 90.0},
		{"name": "snow", "tiling": 60.0, "min_height": 150.0, "max_height": 200.0, "min_slope": 0.0, "max_slope": 90.0}
	]
	
	if use_hterrain:
		_apply_material_layers()

func _apply_material_layers() -> void:
	if not use_hterrain or not terrain:
		return
	
	var material = terrain.get_material()
	if not material:
		if ClassDB.class_exists("HTerrainMaterial"):
			material = ClassDB.instantiate("HTerrainMaterial")
			if material:
				terrain.set_material(material)
		if not material:
			return
	
	material.set_layer_count(material_layers.size())
	
	for i in range(material_layers.size()):
		var layer = material_layers[i]
		material.set_layer_name(i, layer.name)
		material.set_layer_tiling(i, layer.tiling)
		material.set_layer_min_height(i, layer.min_height)
		material.set_layer_max_height(i, layer.max_height)
		material.set_layer_min_slope(i, deg_to_rad(layer.min_slope))
		material.set_layer_max_slope(i, deg_to_rad(layer.max_slope))

func _setup_grass_layers() -> void:
	grass_layers = [
		{"name": "grass_short", "density": 0.5, "min_height": 2.0, "max_height": 80.0, "min_slope": 0.0, "max_slope": 35.0, "noise_scale": 0.1, "billboard": false},
		{"name": "grass_tall", "density": 0.2, "min_height": 5.0, "max_height": 60.0, "min_slope": 0.0, "max_slope": 25.0, "noise_scale": 0.08, "billboard": false},
		{"name": "flowers", "density": 0.05, "min_height": 5.0, "max_height": 50.0, "min_slope": 0.0, "max_slope": 20.0, "noise_scale": 0.2, "billboard": true},
		{"name": "rocks_small", "density": 0.02, "min_height": 10.0, "max_height": 150.0, "min_slope": 10.0, "max_slope": 60.0, "noise_scale": 0.15, "billboard": false}
	]
	
	if use_hterrain:
		_apply_grass_layers()

func _apply_grass_layers() -> void:
	if not use_hterrain or not terrain:
		return
	
	if not ClassDB.class_exists("HTerrainDetailLayer"):
		return
	
	for i in range(grass_layers.size()):
		var layer = grass_layers[i]
		var detail_layer = ClassDB.instantiate("HTerrainDetailLayer")
		if detail_layer:
			detail_layer.set_name(layer.name)
			detail_layer.set_density(layer.density)
			detail_layer.set_min_height(layer.min_height)
			detail_layer.set_max_height(layer.max_height)
			detail_layer.set_min_slope(deg_to_rad(layer.min_slope))
			detail_layer.set_max_slope(deg_to_rad(layer.max_slope))
			detail_layer.set_noise_scale(layer.noise_scale)
			detail_layer.set_use_billboard(layer.billboard)
			terrain.add_detail_layer(detail_layer)

func get_height_at(world_position: Vector3) -> float:
	if use_hterrain and terrain:
		return terrain.get_height(world_position)
	
	# Fallback: sample from height_data
	var x = int(world_position.x)
	var z = int(world_position.z)
	if x >= 0 && x < terrain_size.x && z >= 0 && z < terrain_size.y:
		var idx = z * terrain_size.x + x
		if idx >= 0 && idx < height_data.size():
			return height_data[idx]
	return 0.0

func get_normal_at(world_position: Vector3) -> Vector3:
	if use_hterrain and terrain:
		return terrain.get_normal(world_position)
	return Vector3.UP

func set_height_at(world_position: Vector3, height: float, radius: float = 5.0, falloff: float = 1.0) -> void:
	if use_hterrain and terrain:
		terrain.set_height_in_circle(world_position, height, radius, falloff)
		height_updated.emit(AABB(world_position - Vector3(radius, 10, radius), Vector3(radius * 2, 20, radius * 2)))

func add_height_at(world_position: Vector3, delta: float, radius: float = 5.0, falloff: float = 1.0) -> void:
	if use_hterrain and terrain:
		terrain.add_height_in_circle(world_position, delta, radius, falloff)
		height_updated.emit(AABB(world_position - Vector3(radius, 10, radius), Vector3(radius * 2, 20, radius * 2)))

func create_hole_at(world_position: Vector3, radius: float) -> void:
	if use_hterrain and terrain:
		terrain.set_hole_in_circle(world_position, radius, true)

func fill_hole_at(world_position: Vector3, radius: float) -> void:
	if use_hterrain and terrain:
		terrain.set_hole_in_circle(world_position, radius, false)

func raycast_terrain(from: Vector3, to: Vector3) -> Dictionary:
	if use_hterrain and terrain:
		return terrain.raycast(from, to)
	return {}

func get_terrain_bounds() -> AABB:
	if use_hterrain and terrain:
		return terrain.get_aabb()
	return AABB(Vector3(-2000, -50, -2000), Vector3(4000, 300, 4000))

func save_terrain(path: String) -> void:
	if use_hterrain and terrain:
		terrain.save_heightmap(path + "_height.png")
		terrain.save_holemap(path + "_holes.png")
		terrain.save_colormap(path + "_color.png")

func load_terrain(path: String) -> void:
	if use_hterrain and terrain:
		terrain.load_heightmap(path + "_height.png")
		terrain.load_holemap(path + "_holes.png")
		terrain.load_colormap(path + "_color.png")
		terrain.update_dirty_chunks()