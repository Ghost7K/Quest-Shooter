extends Node

## VoxelManager - Manages Voxel Tools for destructible buildings, caves, underground
## Handles voxel terrain, mesh generation, destruction, and streaming

signal voxel_ready()
signal chunk_generated(chunk_position: Vector3i)
signal block_destroyed(position: Vector3i, block_type: int)
signal block_placed(position: Vector3i, block_type: int)

var world_size: Vector3i = Vector3i(512, 256, 512)
var chunk_size: int = 32
var lod_count: int = 3

var block_library: Dictionary = {}
var current_tool: int = 0

const BLOCK_TYPES = {
	"AIR": 0,
	"DIRT": 1,
	"GRASS": 2,
	"STONE": 3,
	"SAND": 4,
	"WOOD": 5,
	"CONCRETE": 6,
	"METAL": 7,
	"GLASS": 8,
	"WATER": 9,
	"LAVA": 10,
	"BEDROCK": 255
}

const BLOCK_PROPERTIES = {
	1: {"hardness": 1.0, "blast_resistance": 2.0, "transparent": false, "liquid": false},
	2: {"hardness": 1.2, "blast_resistance": 2.5, "transparent": false, "liquid": false},
	3: {"hardness": 3.0, "blast_resistance": 10.0, "transparent": false, "liquid": false},
	4: {"hardness": 0.8, "blast_resistance": 1.5, "transparent": false, "liquid": false},
	5: {"hardness": 2.0, "blast_resistance": 5.0, "transparent": false, "liquid": false},
	6: {"hardness": 4.0, "blast_resistance": 20.0, "transparent": false, "liquid": false},
	7: {"hardness": 5.0, "blast_resistance": 30.0, "transparent": false, "liquid": false},
	8: {"hardness": 0.5, "blast_resistance": 1.0, "transparent": true, "liquid": false},
	9: {"hardness": 0.0, "blast_resistance": 0.0, "transparent": true, "liquid": true},
	10: {"hardness": 0.0, "blast_resistance": 0.0, "transparent": true, "liquid": true},
	255: {"hardness": 9999.0, "blast_resistance": 9999.0, "transparent": false, "liquid": false}
}

# Voxel data storage (simple dictionary for now)
var voxel_data: Dictionary = {}

func _ready() -> void:
	_setup_block_library()
	voxel_ready.emit()

func _setup_block_library() -> void:
	block_library = BLOCK_TYPES.duplicate()

func _get_voxel_key(position: Vector3i) -> String:
	return "%d,%d,%d" % [position.x, position.y, position.z]

func get_block_at(position: Vector3i) -> int:
	var key = _get_voxel_key(position)
	return voxel_data.get(key, BLOCK_TYPES.AIR)

func set_block_at(position: Vector3i, block_type: int, channel: int = 0) -> void:
	var key = _get_voxel_key(position)
	var old_type = voxel_data.get(key, BLOCK_TYPES.AIR)
	
	if old_type != block_type:
		if block_type == BLOCK_TYPES.AIR:
			voxel_data.erase(key)
		else:
			voxel_data[key] = block_type
		
		if block_type == BLOCK_TYPES.AIR:
			block_destroyed.emit(position, old_type)
		else:
			block_placed.emit(position, block_type)

func destroy_block(position: Vector3i, radius: float = 0.0) -> void:
	if radius <= 0.0:
		set_block_at(position, BLOCK_TYPES.AIR)
	else:
		var r = int(ceil(radius))
		for z in range(-r, r + 1):
			for y in range(-r, r + 1):
				for x in range(-r, r + 1):
					var offset = Vector3i(x, y, z)
					if offset.length() <= radius:
						set_block_at(position + offset, BLOCK_TYPES.AIR)

func place_block_raycast(from: Vector3, direction: Vector3, max_distance: float, block_type: int) -> Vector3i:
	# Simple raycast through voxel grid
	var step = 0.5
	var dist = 0.0
	
	while dist < max_distance:
		var pos = from + direction * dist
		var voxel_pos = Vector3i(int(floor(pos.x)), int(floor(pos.y)), int(floor(pos.z)))
		
		var block = get_block_at(voxel_pos)
		if block != BLOCK_TYPES.AIR:
			# Hit block, place adjacent
			var prev_pos = from + direction * (dist - step)
			var place_pos = Vector3i(int(floor(prev_pos.x)), int(floor(prev_pos.y)), int(floor(prev_pos.z)))
			set_block_at(place_pos, block_type)
			return place_pos
		
		dist += step
	
	return Vector3i(0, -1, 0)

func create_building_foundation(position: Vector3i, size: Vector3i, block_type: int = BLOCK_TYPES.CONCRETE) -> void:
	for z in range(size.z):
		for x in range(size.x):
			set_block_at(position + Vector3i(x, 0, z), block_type)

func create_wall(start: Vector3i, end: Vector3i, height: int, block_type: int = BLOCK_TYPES.CONCRETE) -> void:
	var direction = (end - start).sign()
	var length = max(abs(end.x - start.x), abs(end.z - start.z))
	
	for i in range(length + 1):
		var base_pos = start + direction * i
		for h in range(height):
			set_block_at(base_pos + Vector3i(0, h, 0), block_type)

func explode_at(position: Vector3i, radius: float, power: float = 1.0) -> void:
	var r = int(ceil(radius))
	
	for z in range(-r, r + 1):
		for y in range(-r, r + 1):
			for x in range(-r, r + 1):
				var offset = Vector3i(x, y, z)
				var dist = offset.length()
				
				if dist <= radius:
					var block_pos = position + offset
					var block_type = get_block_at(block_pos)
					var props = BLOCK_PROPERTIES.get(block_type, {})
					var blast_resist = props.get("blast_resistance", 1.0)
					
					var damage = power * (1.0 - dist / radius)
					
					if damage > blast_resist:
						set_block_at(block_pos, BLOCK_TYPES.AIR)

func generate_underground_chunk(chunk_origin: Vector3i) -> void:
	# Generate cave systems for a chunk
	var cave_noise = FastNoiseLite.new()
	cave_noise.seed = 98765
	cave_noise.frequency = 0.02
	cave_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	cave_noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	cave_noise.fractal_octaves = 4
	
	var tunnel_noise = FastNoiseLite.new()
	tunnel_noise.seed = 56789
	tunnel_noise.frequency = 0.01
	tunnel_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	tunnel_noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	tunnel_noise.fractal_octaves = 2
	
	for z in range(chunk_size):
		for y in range(chunk_size):
			for x in range(chunk_size):
				var wx = chunk_origin.x + x
				var wy = chunk_origin.y + y
				var wz = chunk_origin.z + z
				
				if wy < 100:
					var cave_val = cave_noise.get_noise_3d(wx, wy, wz)
					var tunnel_val = tunnel_noise.get_noise_3d(wx, wy, wz)
					
					if cave_val > 0.3 || abs(tunnel_val) > 0.7:
						set_block_at(Vector3i(wx, wy, wz), BLOCK_TYPES.AIR)
					else:
						if wy < 10:
							set_block_at(Vector3i(wx, wy, wz), BLOCK_TYPES.BEDROCK)
						elif wy < 30:
							set_block_at(Vector3i(wx, wy, wz), BLOCK_TYPES.STONE)
						elif wy < 60:
							if randf() < 0.02:
								set_block_at(Vector3i(wx, wy, wz), BLOCK_TYPES.METAL)
							else:
								set_block_at(Vector3i(wx, wy, wz), BLOCK_TYPES.STONE)
						else:
							set_block_at(Vector3i(wx, wy, wz), BLOCK_TYPES.DIRT)
				else:
					set_block_at(Vector3i(wx, wy, wz), BLOCK_TYPES.AIR)
	
	chunk_generated.emit(chunk_origin)

func save_voxel_world(path: String) -> void:
	var file = FileAccess.open(path, FileAccess.WRITE)
	if file:
		file.store_var(voxel_data)
		file.close()

func load_voxel_world(path: String) -> void:
	var file = FileAccess.open(path, FileAccess.READ)
	if file:
		voxel_data = file.get_var()
		file.close()