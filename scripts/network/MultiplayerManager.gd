extends Node

## MultiplayerManager - Networking for Quest-Shooter
## Handles peer-to-peer, relay, dedicated server, and cross-platform play

class_name MultiplayerManagerScript

signal peer_connected(peer_id: int)
signal peer_disconnected(peer_id: int)
signal connection_failed(error: String)
signal server_created()
signal server_joined()
signal game_state_synced()
signal rpc_received(method: String, args: Array)

enum NetworkMode { OFFLINE, HOST, CLIENT, DEDICATED_SERVER, RELAY }
enum ConnectionQuality { EXCELLENT, GOOD, FAIR, POOR, DISCONNECTED }

@onready var mp_peer: MultiplayerAPI = null

var network_mode: NetworkMode = NetworkMode.OFFLINE
var local_peer_id: int = 0
var server_peer_id: int = 1
var connected_peers: Dictionary = {}  # peer_id -> peer_info
var pending_rpcs: Array = []

var max_players: int = 32
var tick_rate: int = 60
var snapshot_interval: float = 1.0 / 60.0
var interpolation_delay: float = 0.1

var use_relay: bool = false
var relay_server: String = "relay.multica.bitblade.io"
var relay_port: int = 7777

var encryption_enabled: bool = true
var compression_enabled: bool = true

# Replication
var replicated_nodes: Dictionary = {}  # node_path -> {peer_ids, sync_interval, last_sync}
var networked_entities: Dictionary = {}  # entity_id -> {owner, data, last_update}

# Bandwidth tracking
var bytes_sent: int = 0
var bytes_received: int = 0
var packets_sent: int = 0
var packets_received: int = 0

func _ready() -> void:
	# Setup multiplayer
	mp_peer = get_multiplayer()
	mp_peer.connected_to_server.connect(_on_connected_to_server)
	mp_peer.connection_failed.connect(_on_connection_failed)
	mp_peer.server_disconnected.connect(_on_server_disconnected)
	mp_peer.peer_connected.connect(_on_peer_connected)
	mp_peer.peer_disconnected.connect(_on_peer_disconnected)

func create_server(port: int = 7777, max_peers: int = 32, use_relay_server: bool = false) -> Error:
	if network_mode != NetworkMode.OFFLINE:
		return Error.ERR_ALREADY_IN_USE
	
	max_players = max_peers
	use_relay = use_relay_server
	
	var peer: MultiplayerPeer
	
	if use_relay:
		# Use WebRTC relay for NAT traversal
		peer = WebRTCMultiplayerPeer.new()
		var relay_url = "wss://" + relay_server + ":" + str(relay_port)
		peer.initialize_relay(relay_url)
	else:
		peer = ENetMultiplayerPeer.new()
		var err = peer.create_server(port, max_peers)
		if err != Error.OK:
			return err
	
	mp_peer.multiplayer_peer = peer
	network_mode = NetworkMode.HOST
	local_peer_id = 1
	server_peer_id = 1
	
	server_created.emit()
	print("MultiplayerManager: Server created on port ", port)
	
	return Error.OK

func join_server(address: String, port: int = 7777, use_relay_server: bool = false) -> Error:
	if network_mode != NetworkMode.OFFLINE:
		return Error.ERR_ALREADY_IN_USE
	
	use_relay = use_relay_server
	
	var peer: MultiplayerPeer
	
	if use_relay:
		peer = WebRTCMultiplayerPeer.new()
		var relay_url = "wss://" + relay_server + ":" + str(relay_port)
		peer.initialize_relay(relay_url, address)  # address is room code
	else:
		peer = ENetMultiplayerPeer.new()
		var err = peer.create_client(address, port)
		if err != Error.OK:
			return err
	
	mp_peer.multiplayer_peer = peer
	network_mode = NetworkMode.CLIENT
	
	print("MultiplayerManager: Connecting to ", address, ":", port)
	return Error.OK

func join_relay_room(room_code: String) -> Error:
	return join_server(room_code, relay_port, true)

func disconnect_from_server() -> void:
	if network_mode == NetworkMode.OFFLINE:
		return
	
	if is_server():
		mp_peer.multiplayer_peer.close()
	else:
		mp_peer.multiplayer_peer.close()
	
	_cleanup_network_state()
	network_mode = NetworkMode.OFFLINE
	print("MultiplayerManager: Disconnected")

func _cleanup_network_state() -> void:
	connected_peers.clear()
	replicated_nodes.clear()
	networked_entities.clear()
	pending_rpcs.clear()
	local_peer_id = 0
	server_peer_id = 1

func is_server() -> bool:
	return network_mode == NetworkMode.HOST or network_mode == NetworkMode.DEDICATED_SERVER

func is_client() -> bool:
	return network_mode == NetworkMode.CLIENT

func is_host() -> bool:
	return network_mode == NetworkMode.HOST

func get_connected_peers() -> Array[int]:
	return connected_peers.keys()

func get_peer_info(peer_id: int) -> Dictionary:
	return connected_peers.get(peer_id, {})

func _on_connected_to_server() -> void:
	print("MultiplayerManager: Connected to server")
	network_mode = NetworkMode.CLIENT
	local_peer_id = mp_peer.get_unique_id()
	server_peer_id = 1
	server_joined.emit()

func _on_connection_failed(error: Error) -> void:
	print("MultiplayerManager: Connection failed: ", error)
	connection_failed.emit(str(error))

func _on_server_disconnected() -> void:
	print("MultiplayerManager: Server disconnected")
	_cleanup_network_state()
	network_mode = NetworkMode.OFFLINE

func _on_peer_connected(peer_id: int) -> void:
	print("MultiplayerManager: Peer connected: ", peer_id)
	
	connected_peers[peer_id] = {
		"id": peer_id,
		"connected_time": Time.get_ticks_msec() / 1000.0,
		"last_ping": 0,
		"rtt": 0,
		"quality": ConnectionQuality.EXCELLENT,
		"player_name": "",
		"team": -1,
		"loaded": false
	}
	
	if is_server():
		# Send current game state to new peer
		call_deferred("_send_full_state_to_peer", peer_id)
	
	peer_connected.emit(peer_id)

func _on_peer_disconnected(peer_id: int) -> void:
	print("MultiplayerManager: Peer disconnected: ", peer_id)
	
	# Clean up peer entities
	_remove_peer_entities(peer_id)
	
	connected_peers.erase(peer_id)
	peer_disconnected.emit(peer_id)

func _send_full_state_to_peer(peer_id: int) -> void:
	# Send all networked entities to new peer
	for entity_id in networked_entities:
		var entity = networked_entities[entity_id]
		if entity.owner == peer_id:
			continue
		rpc_id(peer_id, "entity_create", entity_id, entity.data)
	
	# Send game manager state
	var game_mgr = GameManager
	if game_mgr:
		rpc_id(peer_id, "game_state_sync", {
			"mode": game_mgr.current_mode,
			"map": game_mgr.current_map,
			"round": game_mgr.current_round,
			"state": game_mgr.current_state,
			"settings": game_mgr.game_settings
		})

func _remove_peer_entities(peer_id: int) -> void:
	var to_remove = []
	for entity_id in networked_entities:
		var entity = networked_entities[entity_id]
		if entity.owner == peer_id:
			to_remove.append(entity_id)
	
	for entity_id in to_remove:
		rpc("entity_destroy", entity_id)
		networked_entities.erase(entity_id)

# RPC Methods

@rpc("any_peer", "call_local", "reliable")
func rpc_spawn_player(player_id: int, position: Vector3, loadout: Dictionary) -> void:
	print("MultiplayerManager: Spawn player ", player_id, " at ", position)
	# GameManager handles actual spawning
	var game_mgr = GameManager
	if game_mgr:
		game_mgr.spawn_player(player_id)

@rpc("authority", "call_local", "reliable")
func rpc_entity_create(entity_id: int, entity_data: Dictionary) -> void:
	networked_entities[entity_id] = {
		"owner": mp_peer.get_remote_sender_id(),
		"data": entity_data,
		"last_update": Time.get_ticks_msec() / 1000.0
	}
	
	# Create entity in world
	_create_networked_entity(entity_id, entity_data)

@rpc("authority", "call_local", "reliable")
func rpc_entity_destroy(entity_id: int) -> void:
	if networked_entities.has(entity_id):
		_destroy_networked_entity(entity_id)
		networked_entities.erase(entity_id)

@rpc("authority", "call_local", "unreliable")
func rpc_entity_update(entity_id: int, position: Vector3, rotation: Quaternion, velocity: Vector3) -> void:
	if networked_entities.has(entity_id):
		var entity = networked_entities[entity_id]
		entity.data.position = position
		entity.data.rotation = rotation
		entity.data.velocity = velocity
		entity.last_update = Time.get_ticks_msec() / 1000.0
		
		_update_networked_entity(entity_id, position, rotation, velocity)

@rpc("authority", "call_local", "reliable")
func rpc_weapon_fire(weapon_id: int, position: Vector3, direction: Vector3) -> void:
	# Relay weapon fire to all clients for effects
	var weapon_mgr = WeaponManager
	if weapon_mgr:
		weapon_mgr.fire_weapon(mp_peer.get_remote_sender_id(), weapon_id, position, direction, 1.0/60.0)

@rpc("authority", "call_local", "reliable")
func rpc_player_damage(target_id: int, damage: int, hit_position: Vector3, hit_normal: Vector3, instigator_id: int) -> void:
	var game_mgr = GameManager
	if game_mgr:
		game_mgr.on_player_damage(target_id, damage, hit_position, hit_normal, instigator_id)

@rpc("authority", "call_local", "reliable")
func rpc_game_state_sync(state_data: Dictionary) -> void:
	var game_mgr = GameManager
	if game_mgr:
		game_mgr.current_mode = state_data.mode
		game_mgr.current_map = state_data.map
		game_mgr.current_round = state_data.round
		game_mgr.current_state = state_data.state
		game_mgr.game_settings = state_data.settings

@rpc("authority", "call_local", "reliable")
func rpc_chat_message(sender_id: int, message: String, channel: String) -> void:
	# Broadcast chat message
	print("Chat [", channel, "] ", sender_id, ": ", message)

# Entity Management

func register_networked_entity(entity_id: int, entity_data: Dictionary) -> void:
	if not is_server():
		return
	
	networked_entities[entity_id] = {
		"owner": local_peer_id,
		"data": entity_data,
		"last_update": Time.get_ticks_msec() / 1000.0
	}
	
	# Notify all clients
	rpc("entity_create", entity_id, entity_data)

func unregister_networked_entity(entity_id: int) -> void:
	if not is_server():
		return
	
	if networked_entities.has(entity_id):
		rpc("entity_destroy", entity_id)
		networked_entities.erase(entity_id)

func update_networked_entity(entity_id: int, position: Vector3, rotation: Quaternion, velocity: Vector3) -> void:
	if not is_server():
		return
	
	if networked_entities.has(entity_id):
		var entity = networked_entities[entity_id]
		entity.data.position = position
		entity.data.rotation = rotation
		entity.data.velocity = velocity
		entity.last_update = Time.get_ticks_msec() / 1000.0
		
		# Broadcast to other clients
		rpc("entity_update", entity_id, position, rotation, velocity)

func _create_networked_entity(entity_id: int, data: Dictionary) -> void:
	# Instantiate entity based on type
	var entity_type = data.get("type", "")
	
	match entity_type:
		"player":
			_spawn_player_entity(entity_id, data)
		"vehicle":
			_spawn_vehicle_entity(entity_id, data)
		"projectile":
			_spawn_projectile_entity(entity_id, data)
		"effect":
			_spawn_effect_entity(entity_id, data)
		"ai":
			_spawn_ai_entity(entity_id, data)
		_:
			print("Unknown entity type: ", entity_type)

func _destroy_networked_entity(entity_id: int) -> void:
	# Find and destroy entity node
	var node = get_tree().root.find_child("NetEntity_" + str(entity_id))
	if node:
		node.queue_free()

func _update_networked_entity(entity_id: int, position: Vector3, rotation: Quaternion, velocity: Vector3) -> void:
	var node = get_tree().root.find_child("NetEntity_" + str(entity_id))
	if node and node is Node3D:
		# Interpolate for smooth movement
		node.global_position = position
		node.global_rotation = rotation

func _spawn_player_entity(entity_id: int, data: Dictionary) -> void:
	var player_scene = load("res://scenes/entities/player.tscn")
	var player = player_scene.instantiate()
	player.name = "NetEntity_" + str(entity_id)
	player.network_id = entity_id
	get_tree().root.add_child(player)
	player.global_position = data.position
	player.global_rotation = data.rotation

func _spawn_vehicle_entity(entity_id: int, data: Dictionary) -> void:
	var vehicle_scene = load("res://scenes/entities/vehicle.tscn")
	var vehicle = vehicle_scene.instantiate()
	vehicle.name = "NetEntity_" + str(entity_id)
	vehicle.network_id = entity_id
	get_tree().root.add_child(vehicle)
	vehicle.global_position = data.position
	vehicle.global_rotation = data.rotation

func _spawn_projectile_entity(entity_id: int, data: Dictionary) -> void:
	var projectile_scene = load("res://scenes/entities/projectile.tscn")
	var projectile = projectile_scene.instantiate()
	projectile.name = "NetEntity_" + str(entity_id)
	projectile.network_id = entity_id
	get_tree().root.add_child(projectile)
	projectile.global_position = data.position
	projectile.global_rotation = data.rotation
	projectile.velocity = data.velocity

func _spawn_effect_entity(entity_id: int, data: Dictionary) -> void:
	var effect_name = data.get("effect", "")
	var position = data.position
	
	var effect_mgr = EffectManager
	if effect_mgr and effect_mgr.has_method("play_effect"):
		effect_mgr.play_effect(effect_name, position)

func _spawn_ai_entity(entity_id: int, data: Dictionary) -> void:
	var ai_mgr = AIManager
	if ai_mgr and ai_mgr.has_method("spawn_ai"):
		ai_mgr.spawn_ai(data.unit_type, data.position, data.team)

# Network Statistics

func get_network_stats() -> Dictionary:
	return {
		"mode": str(network_mode),
		"local_peer_id": local_peer_id,
		"connected_peers": connected_peers.size(),
		"max_players": max_players,
		"bytes_sent": bytes_sent,
		"bytes_received": bytes_received,
		"packets_sent": packets_sent,
		"packets_received": packets_received,
		"networked_entities": networked_entities.size()
	}

func get_peer_ping(peer_id: int) -> int:
	var peer = connected_peers.get(peer_id)
	return peer.rtt if peer else -1

func get_connection_quality(peer_id: int) -> ConnectionQuality:
	var peer = connected_peers.get(peer_id)
	return peer.quality if peer else ConnectionQuality.DISCONNECTED

# Voice Chat Integration

var voice_chat_enabled: bool = true
var voice_push_to_talk: bool = true
var voice_volume: float = 1.0

func set_voice_chat_enabled(enabled: bool) -> void:
	voice_chat_enabled = enabled

func send_voice_data(data: PackedByteArray) -> void:
	if not voice_chat_enabled:
		return
	
	# Send to nearby peers or all peers in same channel
	rpc("receive_voice_data", mp_peer.get_unique_id(), data)

@rpc("authority", "call_local", "unreliable")
func receive_voice_data(sender_id: int, data: PackedByteArray) -> void:
	# Play voice data
	# Would use AudioStreamPlayer with Opus decoder
	pass

# Lobby / Matchmaking

var current_lobby: Dictionary = {}
var lobby_code: String = ""

func create_lobby(lobby_name: String, max_players: int = 16, is_private: bool = false) -> String:
	# Generate lobby code
	lobby_code = _generate_lobby_code()
	
	current_lobby = {
		"code": lobby_code,
		"name": lobby_name,
		"host": local_peer_id,
		"max_players": max_players,
		"is_private": is_private,
		"players": [local_peer_id],
		"settings": {},
		"state": "waiting"
	}
	
	# Register with relay/matchmaking
	_register_lobby(current_lobby)
	
	return lobby_code

func join_lobby(code: String) -> Error:
	lobby_code = code
	# Request join via relay
	return Error.OK

func leave_lobby() -> void:
	if lobby_code != "":
		_unregister_lobby(lobby_code)
		lobby_code = ""
		current_lobby.clear()

func _generate_lobby_code() -> String:
	var chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	var code = ""
	for i in range(6):
		code += chars[randi() % chars.length()]
	return code

func _register_lobby(lobby: Dictionary) -> void:
	# Register with relay server
	pass

func _unregister_lobby(code: String) -> void:
	# Unregister from relay server
	pass

# Save/Load Game State

func save_game_state(path: String) -> void:
	var state = {
		"network_mode": str(network_mode),
		"lobby_code": lobby_code,
		"entities": {},
		"game_manager": GameManager.get_state() if GameManager else {},
		"timestamp": Time.get_datetime_string_from_system()
	}
	
	for entity_id in networked_entities:
		var entity = networked_entities[entity_id]
		state.entities[entity_id] = entity.data
	
	var file = FileAccess.open(path, FileAccess.WRITE)
	if file:
		file.store_var(state)
		file.close()

func load_game_state(path: String) -> void:
	var file = FileAccess.open(path, FileAccess.READ)
	if not file:
		return
	
	var state = file.get_var()
	file.close()
	
	# Restore entities
	for entity_id in state.entities:
		var data = state.entities[entity_id]
		register_networked_entity(entity_id.intify(), data)
	
	# Restore game manager
	if state.game_manager and GameManager:
		GameManager.restore_state(state.game_manager)