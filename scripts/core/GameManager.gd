extends Node

## GameManager - Core game state management for Quest-Shooter
## Handles game modes, round management, player spawning, scoring

signal game_started(mode: String)
signal game_ended(winner: int, scores: Dictionary)
signal round_started(round: int)
signal round_ended(round: int, winner: int)
signal player_joined(player_id: int, team: int)
signal player_left(player_id: int)
signal player_spawned(player_id: int)
signal player_died(player_id: int, killer_id: int, cause: String)
signal objective_captured(team: int, objective_name: String)
signal score_changed(player_id: int, score: int)
signal team_score_changed(team: int, score: int)

enum GameState { MENU, LOADING, WAITING_PLAYERS, IN_PROGRESS, ROUND_END, GAME_END, PAUSED }
enum GameMode { DEATHMATCH, TEAM_DEATHMATCH, CAPTURE_THE_FLAG, DOMINATION, SEARCH_DESTROY, BATTLE_ROYALE, COOP_MISSION, SANDBOX }

@onready var multiplayer_manager = MultiplayerManager

var current_state: GameState = GameState.MENU
var current_mode: GameMode = GameMode.SANDBOX
var current_map: String = ""
var current_round: int = 0
var max_rounds: int = 10
var round_time: float = 300.0  # 5 minutes
var round_timer: float = 0.0

var players: Dictionary = {}  # player_id -> {name, team, score, kills, deaths, ping, alive, role}
var teams: Dictionary = {
	0: {"name": "Alpha", "color": Color(0.2, 0.4, 1.0), "score": 0, "players": []},
	1: {"name": "Bravo", "color": Color(1.0, 0.2, 0.2), "score": 0, "players": []},
	2: {"name": "Spectator", "color": Color(0.5, 0.5, 0.5), "score": 0, "players": []}
}

var objectives: Dictionary = {}
var game_settings: Dictionary = {
	"friendly_fire": false,
	"respawning": true,
	"respawn_time": 5.0,
	"loadout_custom": true,
	"vehicle_enabled": true,
	"ai_enabled": true,
	"difficulty": 2,  # 0=easy, 1=normal, 2=hard, 3=expert
	"time_limit": 300,
	"score_limit": 100,
	"round_limit": 10
}

var is_server: bool = false
var is_host: bool = false

func _ready() -> void:
	# Initialize as server or client
	is_server = multiplayer_manager.is_server()
	is_host = multiplayer_manager.is_host()
	
	if is_server:
		_initialize_server()
	else:
		_initialize_client()

func _initialize_server() -> void:
	print("GameManager: Initializing as server")
	# Server-side initialization
	pass

func _initialize_client() -> void:
	print("GameManager: Initializing as client")
	# Client-side initialization
	pass

func start_game(mode: GameMode, map_name: String, settings: Dictionary = {}) -> void:
	if current_state != GameState.MENU and current_state != GameState.GAME_END:
		return
	
	current_mode = mode
	current_map = map_name
	game_settings = settings.duplicate()
	
	# Apply defaults manually (setdefaults not available in 4.3)
	var defaults = {
		"friendly_fire": false,
		"respawning": true,
		"respawn_time": 5.0,
		"loadout_custom": true,
		"vehicle_enabled": true,
		"ai_enabled": true,
		"difficulty": 2,
		"time_limit": 300,
		"score_limit": 100,
		"round_limit": 10
	}
	for key in defaults:
		if not game_settings.has(key):
			game_settings[key] = defaults[key]
	
	max_rounds = game_settings.round_limit
	round_time = game_settings.time_limit
	
	current_state = GameState.LOADING
	
	# Load map
	call_deferred("_load_map", map_name)

func _load_map(map_name: String) -> void:
	# Load the map scene
	var map_path = "res://scenes/maps/" + map_name + ".tscn"
	var map_scene = load(map_path)
	
	if map_scene:
		var map_instance = map_scene.instantiate()
		get_tree().root.add_child(map_instance)
		
		# Find spawn points, objectives, etc.
		_find_spawn_points(map_instance)
		_find_objectives(map_instance)
		
		current_state = GameState.WAITING_PLAYERS
		
		# Wait for minimum players
		if is_server:
			_check_player_count()
	else:
		push_error("Failed to load map: ", map_name)

func _find_spawn_points(map_node: Node) -> void:
	# Find all spawn points in the map
	var spawn_points = map_node.find_children("*", "SpawnPoint", true, false)
	# Store for use during spawning
	# Implementation depends on spawn point node structure

func _find_objectives(map_node: Node) -> void:
	# Find objectives (flags, zones, bomb sites, etc.)
	var objective_nodes = map_node.find_children("*", "Objective", true, false)
	for obj in objective_nodes:
		objectives[obj.name] = {
			"node": obj,
			"team": -1,
			"capture_progress": 0.0,
			"capturing_team": -1,
			"capture_time": 10.0
		}

func _check_player_count() -> void:
	var min_players = 1 if current_mode == GameMode.SANDBOX else 2
	if get_player_count() >= min_players:
		start_round()

func start_round() -> void:
	if current_state != GameState.WAITING_PLAYERS and current_state != GameState.ROUND_END:
		return
	
	current_round += 1
	round_timer = round_time
	current_state = GameState.IN_PROGRESS
	
	# Spawn all alive players
	for player_id in players.keys():
		if players[player_id].alive == false and game_settings.respawning:
			spawn_player(player_id)
	
	round_started.emit(current_round)
	
	if is_server:
		# Start round timer
		call_deferred("_round_timer_tick")

func _round_timer_tick() -> void:
	if current_state != GameState.IN_PROGRESS:
		return
	
	round_timer -= 1.0
	
	if round_timer <= 0:
		end_round(-1)  # Time ran out
	else:
		call_deferred("_round_timer_tick")

func end_round(winning_team: int) -> void:
	if current_state != GameState.IN_PROGRESS:
		return
	
	current_state = GameState.ROUND_END
	
	# Award round win
	if winning_team >= 0:
		teams[winning_team].score += 1
		team_score_changed.emit(winning_team, teams[winning_team].score)
	
	round_ended.emit(current_round, winning_team)
	
	# Check for game end
	var score_limit = game_settings.score_limit
	var round_limit = game_settings.round_limit
	
	var game_winner = -1
	for team_id in teams:
		var team = teams[team_id]
		if team.score >= score_limit:
			game_winner = team_id
			break
	
	if current_round >= round_limit:
		# Find team with highest score
		var max_score = -1
		for team_id in teams:
			var team = teams[team_id]
			if team.score > max_score:
				max_score = team.score
				game_winner = team_id
	
	if game_winner >= 0:
		call_deferred("end_game", game_winner)
	else:
		# Next round after delay
		call_deferred("_delayed_next_round")

func _delayed_next_round() -> void:
	await get_tree().create_timer(10.0).timeout
	if current_state == GameState.ROUND_END:
		start_round()

func end_game(winner: int) -> void:
	current_state = GameState.GAME_END
	
	var final_scores = {}
	for player_id in players:
		var player = players[player_id]
		final_scores[player_id] = player.score
	
	game_ended.emit(winner, final_scores)
	
	# Return to menu after delay
	call_deferred("_delayed_return_to_menu")

func _delayed_return_to_menu() -> void:
	await get_tree().create_timer(15.0).timeout
	return_to_menu()

func return_to_menu() -> void:
	current_state = GameState.MENU
	current_round = 0
	# Cleanup map, players, etc.

func add_player(player_id: int, name: String, team: int = -1) -> void:
	if players.has(player_id):
		return
	
	# Auto-assign team if not specified
	if team < 0:
		team = _get_balanced_team()
	
	players[player_id] = {
		"name": name,
		"team": team,
		"score": 0,
		"kills": 0,
		"deaths": 0,
		"assists": 0,
		"ping": 0,
		"alive": false,
		"role": "soldier",
		"loadout": {}
	}
	
	teams[team].players.append(player_id)
	player_joined.emit(player_id, team)

func remove_player(player_id: int) -> void:
	if not players.has(player_id):
		return
	
	var team = players[player_id].team
	teams[team].players.erase(player_id)
	players.erase(player_id)
	player_left.emit(player_id)

func _get_balanced_team() -> int:
	# Return team with fewer players
	var team0_count = teams[0].players.size()
	var team1_count = teams[1].players.size()
	
	if team0_count <= team1_count:
		return 0
	return 1

func spawn_player(player_id: int) -> void:
	if not players.has(player_id):
		return
	
	var player = players[player_id]
	
	# Find spawn point for team
	var spawn_pos = _find_spawn_position(player.team)
	
	# Request spawn via multiplayer
	if is_server:
		multiplayer_manager.spawn_player(player_id, spawn_pos, player.loadout)
	else:
		multiplayer_manager.rpc_spawn_player(player_id, spawn_pos, player.loadout)
	
	player.alive = true
	player_spawned.emit(player_id)

func _find_spawn_position(team: int) -> Vector3:
	# Return appropriate spawn position for team
	# This would use the spawn points found during map load
	return Vector3(team * 100, 50, 0)

func on_player_death(player_id: int, killer_id: int, cause: String) -> void:
	if not players.has(player_id):
		return
	
	var player = players[player_id]
	player.alive = false
	player.deaths += 1
	
	player_died.emit(player_id, killer_id, cause)
	
	# Award kill
	if killer_id >= 0 and players.has(killer_id) and killer_id != player_id:
		var killer = players[killer_id]
		killer.kills += 1
		killer.score += 100
		score_changed.emit(killer_id, killer.score)
		
		# Team score
		var killer_team = killer.team
		teams[killer_team].score += 1
		team_score_changed.emit(killer_team, teams[killer_team].score)
	
	# Check round end conditions
	_check_round_end()
	
	# Respawn if enabled
	if game_settings.respawning:
		call_deferred("_delayed_respawn", player_id)

func _delayed_respawn(player_id: int) -> void:
	await get_tree().create_timer(game_settings.respawn_time).timeout
	if current_state == GameState.IN_PROGRESS:
		spawn_player(player_id)

func _check_round_end() -> void:
	# Check if round should end based on game mode
	match current_mode:
		GameMode.DEATHMATCH, GameMode.TEAM_DEATHMATCH:
			_check_elimination()
		GameMode.CAPTURE_THE_FLAG:
			_check_flag_capture()
		GameMode.DOMINATION:
			_check_domination()
		GameMode.SEARCH_DESTROY:
			_check_search_destroy()
		GameMode.BATTLE_ROYALE:
			_check_battle_royale()
		_:
			pass

func _check_elimination() -> void:
	var alive_teams = {}
	for player_id in players:
		var player = players[player_id]
		if player.alive:
			alive_teams[player.team] = true
	
	if alive_teams.size() <= 1:
		var winning_team = -1
		for team in alive_teams:
			winning_team = team
			break
		end_round(winning_team)

func _check_flag_capture() -> void:
	# Check if flag captured
	pass

func _check_domination() -> void:
	# Check zone control
	pass

func _check_search_destroy() -> void:
	# Check bomb plant/defuse
	pass

func _check_battle_royale() -> void:
	# Check remaining players
	var alive_count = 0
	for player in players.values():
		if player.alive:
			alive_count += 1
	
	if alive_count <= 1:
		var winner = -1
		for player_id in players:
			var player = players[player_id]
			if player.alive:
				winner = player_id
				break
		end_round(winner)

func update_player_score(player_id: int, delta: int) -> void:
	if players.has(player_id):
		players[player_id].score += delta
		score_changed.emit(player_id, players[player_id].score)

func get_player_count() -> int:
	return players.size()

func get_alive_player_count(team: int = -1) -> int:
	var count = 0
	for player in players.values():
		if player.alive and (team < 0 or player.team == team):
			count += 1
	return count

func get_leaderboard() -> Array[Dictionary]:
	var board = []
	for player_id in players:
		var player = players[player_id]
		board.append({
			"id": player_id,
			"name": player.name,
			"team": player.team,
			"score": player.score,
			"kills": player.kills,
			"deaths": player.deaths,
			"kd": player.kills / player.deaths if player.deaths > 0 else player.kills
		})
	
	# sort_custom in 4.3 takes a Callable
	board.sort_custom(Callable(self, "_sort_leaderboard"))
	return board

func _sort_leaderboard(a: Dictionary, b: Dictionary) -> int:
	return b.score - a.score

func pause_game() -> void:
	if current_state == GameState.IN_PROGRESS:
		current_state = GameState.PAUSED

func resume_game() -> void:
	if current_state == GameState.PAUSED:
		current_state = GameState.IN_PROGRESS

func get_state() -> Dictionary:
	return {
		"current_state": current_state,
		"current_mode": current_mode,
		"current_map": current_map,
		"current_round": current_round,
		"max_rounds": max_rounds,
		"round_time": round_time,
		"round_timer": round_timer,
		"players": players,
		"teams": teams,
		"objectives": objectives,
		"game_settings": game_settings,
		"is_server": is_server,
		"is_host": is_host
	}

func restore_state(state: Dictionary) -> void:
	current_state = state.current_state
	current_mode = state.current_mode
	current_map = state.current_map
	current_round = state.current_round
	max_rounds = state.max_rounds
	round_time = state.round_time
	round_timer = state.round_timer
	players = state.players
	teams = state.teams
	objectives = state.objectives
	game_settings = state.game_settings
	is_server = state.is_server
	is_host = state.is_host