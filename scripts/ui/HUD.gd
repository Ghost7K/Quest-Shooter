extends CanvasLayer

## HUD - Heads-up display for Quest-Shooter
## Handles health, ammo, compass, objectives, kill feed, chat, minimap

@onready var health_bar: ProgressBar = %HealthBar
@onready var armor_bar: ProgressBar = %ArmorBar
@onready var stamina_bar: ProgressBar = %StaminaBar
@onready var current_ammo: Label = %CurrentAmmo
@onready var reserve_ammo: Label = %ReserveAmmo
@onready var fire_mode: Label = %FireMode
@onready var weapon_name: Label = %WeaponName
@onready var grenade_count: Label = %GrenadeCount
@onready var stance_display: Label = %StanceDisplay
@onready var objective_display: VBoxContainer = %ObjectiveDisplay
@onready var objective_text: RichTextLabel = %ObjectiveText

@onready var kill_feed: VBoxContainer = %KillFeed
@onready var chat_log: VBoxContainer = %ChatLog
@onready var chat_messages: VBoxContainer = %ChatContainer
@onready var chat_input: LineEdit = %ChatInput
@onready var minimap_texture: TextureRect = %MiniMapTexture
@onready var player_marker: TextureRect = %PlayerMarker
@onready var compass_markers: HBoxContainer = %CompassMarkers

var player: CharacterBody3D = null
var current_weapon_id: int = -1
var kill_feed_messages: Array[Dictionary] = []
var chat_messages_list: Array[Dictionary] = []
var show_chat: bool = false

func _ready() -> void:
	# Find local player
	var players = get_tree().get_nodes_in_group("players")
	for p in players:
		if p.is_local:
			player = p
			break
	
	if player:
		_connect_player_signals()
	
	# Setup chat
	chat_input.text_submitted.connect(_on_chat_submitted)
	chat_log.visible = false
	
	# Setup compass
	_setup_compass()
	
	# Set label colors (moved from scene file due to Godot 4.3 theme system)
	_set_label_colors()
	
	# Hide objective display initially
	objective_display.visible = false

func _set_label_colors() -> void:
	# Ammo display
	current_ammo.add_theme_color_override("font_color", Color(1, 1, 1))
	reserve_ammo.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
	fire_mode.add_theme_color_override("font_color", Color(1, 0.9, 0.2))
	
	# Weapon name
	weapon_name.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	
	# Grenade display
	grenade_count.add_theme_color_override("font_color", Color(1, 1, 1))
	
	# Stance display
	stance_display.add_theme_color_override("font_color", Color(1, 1, 1, 0.7))
	
	# Compass markers
	for child in compass_markers.get_children():
		if child is Label:
			child.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	
	# Kill feed and chat will be set when messages are added

func _connect_player_signals() -> void:
	player.health_changed.connect(_on_health_changed)
	player.stamina_changed.connect(_on_stamina_changed)
	player.ammo_changed.connect(_on_ammo_changed)
	player.weapon_switched.connect(_on_weapon_switched)
	player.stance_changed.connect(_on_stance_changed)

func _setup_compass() -> void:
	# Compass markers are already in scene
	pass

func _process(delta: float) -> void:
	if not player:
		return
	
	_update_compass(delta)
	_update_minimap(delta)
	_update_kill_feed(delta)

func _update_compass(delta: float) -> void:
	if not player or not player.camera:
		return
	
	var yaw = player.camera.global_rotation.y
	var degrees = rad_to_deg(yaw) * -1
	
	# Rotate compass markers
	for child in compass_markers.get_children():
		if child is Label:
			var marker_deg = _get_marker_degrees(child.text)
			var diff = marker_deg - degrees
			diff = fposmod(diff + 180, 360) - 180
			
			# Only show markers within 90 degrees
			child.visible = abs(diff) < 90
			
			# Position based on angle
			var x_pos = (diff / 90.0) * 150  # 150px half-width
			child.position.x = x_pos

func _get_marker_degrees(marker: String) -> float:
	match marker:
		"N": return 0
		"NE": return 45
		"E": return 90
		"SE": return 135
		"S": return 180
		"SW": return 225
		"W": return 270
		"NW": return 315
	return 0

func _update_minimap(delta: float) -> void:
	if not player:
		return
	
	# Update player marker rotation
	player_marker.rotation = -player.camera.global_rotation.y
	
	# Could render minimap to texture here
	# For now, just update position indicator

func _update_kill_feed(delta: float) -> void:
	# Remove old messages
	var current_time = Time.get_ticks_msec() / 1000.0
	var to_remove = []
	
	for i in range(kill_feed_messages.size()):
		var msg = kill_feed_messages[i]
		if current_time - msg.time > 5.0:
			to_remove.append(i)
	
	to_remove.reverse()
	for i in to_remove:
		kill_feed_messages.remove_at(i)
		if i < kill_feed.get_child_count():
			kill_feed.get_child(i).queue_free()

func _on_health_changed(current: int, max: int) -> void:
	health_bar.max_value = max
	health_bar.value = current
	
	# Flash on damage
	if current < health_bar.value:
		health_bar.modulate = Color(1, 0.3, 0.3)
		create_tween().tween_property(health_bar, "modulate", Color(1, 1, 1), 0.5)

func _on_stamina_changed(current: float, max: float) -> void:
	stamina_bar.max_value = max
	stamina_bar.value = current

func _on_ammo_changed(weapon_id: int, current: int, reserve: int) -> void:
	if weapon_id == current_weapon_id:
		current_ammo.text = str(current)
		reserve_ammo.text = str(reserve)
		
		# Low ammo warning
		if current <= 5 and current > 0:
			current_ammo.modulate = Color(1, 0.5, 0.2)
		elif current == 0:
			current_ammo.modulate = Color(1, 0.2, 0.2)
		else:
			current_ammo.modulate = Color(1, 1, 1)

func _on_weapon_switched(old_id: int, new_id: int) -> void:
	current_weapon_id = new_id
	
	var weapon_mgr = WeaponManager
	if weapon_mgr:
		var weapon = weapon_mgr.get_weapon_instance(player.network_id, new_id)
		if weapon:
			var base = weapon_mgr.get_weapon_data(weapon.key)
			weapon_name.text = base.name
			fire_mode.text = str(weapon.current_fire_mode)

func _on_stance_changed(new_stance: String) -> void:
	stance_display.text = new_stance
	match new_stance:
		"STAND": stance_display.modulate = Color(1, 1, 1)
		"CROUCH": stance_display.modulate = Color(1, 0.8, 0.3)
		"PRONE": stance_display.modulate = Color(0.5, 1, 0.5)

func show_objective(text: String, timeout: float = 0.0) -> void:
	objective_text.text = text
	objective_display.visible = true
	
	if timeout > 0:
		await get_tree().create_timer(timeout).timeout
		objective_display.visible = false

func hide_objective() -> void:
	objective_display.visible = false

func add_kill_feed(killer: String, victim: String, weapon: String, is_headshot: bool = false) -> void:
	var msg = {
		"killer": killer,
		"victim": victim,
		"weapon": weapon,
		"headshot": is_headshot,
		"time": Time.get_ticks_msec() / 1000.0
	}
	
	kill_feed_messages.append(msg)
	
	var label = RichTextLabel.new()
	var color_killer = Color(0.3, 1, 0.3)
	var color_victim = Color(1, 0.3, 0.3)
	var color_weapon = Color(1, 0.9, 0.3)
	
	var bbcode = "[color=#%s]%s[/color] [color=#%s]%s[/color] [color=#%s]%s[/color]" % [
		color_killer.to_html(false), killer,
		color_weapon.to_html(false), weapon,
		color_victim.to_html(false), victim
	]
	
	if is_headshot:
		bbcode += " [color=#ffd700]HEADSHOT[/color]"
	
	label.bbcode_enabled = true
	label.text = bbcode
	label.fit_content = true
	
	kill_feed.add_child(label)
	label.global_position.y = kill_feed.get_child_count() * 30

func add_chat_message(sender: String, message: String, channel: String = "global", is_system: bool = false) -> void:
	var msg = {
		"sender": sender,
		"message": message,
		"channel": channel,
		"system": is_system,
		"time": Time.get_ticks_msec() / 1000.0
	}
	
	chat_messages_list.append(msg)
	
	var label = RichTextLabel.new()
	label.bbcode_enabled = true
	
	if is_system:
		label.text = "[color=#ffaa00]* %s[/color]" % message
	else:
		var color = Color(1, 1, 1)
		if channel == "team":
			color = Color(0.3, 1, 0.3)
		elif channel == "squad":
			color = Color(1, 0.8, 0.3)
		
		label.text = "[color=#%s]%s: [/color][color=#ffffff]%s[/color]" % [
			color.to_html(false), sender, message
		]
	
	label.fit_content = true
	chat_messages.add_child(label)
	
	# Auto-scroll
	chat_messages.get_parent().scroll_vertical = (chat_messages.get_parent() as ScrollContainer).get_v_scroll_bar().max_value

func _on_chat_submitted(text: String) -> void:
	if text.strip_edges() == "":
		return
	
	# Send chat message
	var multiplayer = MultiplayerManager
	if multiplayer:
		multiplayer.rpc_chat_message(1, text, "global")  # 1 = local peer id
	
	chat_input.text = ""
	chat_log.visible = false

func toggle_chat() -> void:
	show_chat = not show_chat
	chat_log.visible = show_chat
	
	if show_chat:
		chat_input.grab_focus()
	else:
		chat_input.release_focus()

func set_minimap_texture(texture: Texture2D) -> void:
	minimap_texture.texture = texture

func update_player_marker(position: Vector2, rotation: float) -> void:
	# position is 0-1 normalized on minimap
	player_marker.anchor_left = position.x
	player_marker.anchor_top = position.y
	player_marker.anchor_right = position.x
	player_marker.anchor_bottom = position.y
	player_marker.rotation = rotation