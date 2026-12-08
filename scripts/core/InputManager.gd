extends Node

## InputManager - Unified input handling for Quest-Shooter
## Supports VR (Meta Quest 3), keyboard/mouse, gamepad, and touch

signal action_pressed(action: String, strength: float)
signal action_released(action: String)
signal axis_changed(axis: String, value: Vector2)
signal trigger_pressed(hand: int, trigger: String, value: float)
signal thumbstick_moved(hand: int, axis: Vector2)
signal hand_tracking_updated(hand: int, joints: Array[Transform3D])
signal eye_gaze_updated(gaze_ray: Transform3D)
signal gesture_recognized(gesture: String, hand: int, confidence: float)

enum InputDevice { KEYBOARD_MOUSE, GAMEPAD, VR_CONTROLLERS, HAND_TRACKING, TOUCH }
enum Handedness { LEFT = 0, RIGHT = 1 }

@onready var xr_server = XRManager

var current_device: InputDevice = InputDevice.KEYBOARD_MOUSE
var vr_mode: bool = false
var hand_tracking_mode: bool = false

var action_map: Dictionary = {
	"move_forward": ["ui_up", "w", "gamepad_left_stick_y", "vr_left_thumbstick_y"],
	"move_backward": ["ui_down", "s", "gamepad_left_stick_y", "vr_left_thumbstick_y"],
	"move_left": ["ui_left", "a", "gamepad_left_stick_x", "vr_left_thumbstick_x"],
	"move_right": ["ui_right", "d", "gamepad_left_stick_x", "vr_left_thumbstick_x"],
	"look_horizontal": ["gamepad_right_stick_x", "vr_right_thumbstick_x"],
	"look_vertical": ["gamepad_right_stick_y", "vr_right_thumbstick_y"],
	"jump": ["ui_accept", "space", "gamepad_a", "vr_right_trigger"],
	"crouch": ["ctrl", "c", "gamepad_b", "vr_left_trigger"],
	"sprint": ["shift", "gamepad_left_shoulder", "vr_left_grip"],
	"prone": ["z", "gamepad_dpad_down"],
	"fire": ["mouse_left", "gamepad_right_trigger", "vr_right_trigger", "vr_right_index_trigger"],
	"aim": ["mouse_right", "gamepad_left_trigger", "vr_left_trigger", "vr_left_index_trigger"],
	"reload": ["r", "gamepad_x", "vr_right_a"],
	"next_weapon": ["wheel_up", "gamepad_right_shoulder", "vr_right_b"],
	"prev_weapon": ["wheel_down", "gamepad_dpad_left"],
	"melee": ["f", "gamepad_y", "vr_left_a"],
	"grenade": ["g", "gamepad_dpad_right", "vr_left_b"],
	"use": ["e", "gamepad_a", "vr_right_grip"],
	"inspect": ["v", "gamepad_dpad_up"],
	"map": ["m", "gamepad_start"],
	"menu": ["escape", "gamepad_back", "vr_left_menu"],
	"voice_push": ["t", "gamepad_left_stick_click"],
	"ping": ["mouse_middle", "gamepad_right_stick_click"],
	"vehicle_accelerate": ["w", "gamepad_right_trigger"],
	"vehicle_brake": ["s", "gamepad_left_trigger"],
	"vehicle_steer_left": ["a", "gamepad_left_stick_x"],
	"vehicle_steer_right": ["d", "gamepad_left_stick_x"],
	"vehicle_exit": ["f", "gamepad_b"],
	"vr_teleport": ["vr_right_thumbstick_click"],
	"vr_snap_turn_left": ["vr_left_thumbstick_click_left"],
	"vr_snap_turn_right": ["vr_left_thumbstick_click_right"],
	"vr_recenter": ["vr_left_menu_long"],
	"hand_pinch": ["hand_left_pinch", "hand_right_pinch"],
	"hand_poke": ["hand_left_poke", "hand_right_poke"],
	"hand_grab": ["hand_left_grab", "hand_right_grab"],
}

var action_state: Dictionary = {}
var axis_state: Dictionary = {}
var vr_controller_state: Dictionary = {}
var hand_joint_state: Dictionary = {}

var sensitivity: float = 1.0
var vr_sensitivity: float = 1.0
var invert_y: bool = false
var vr_invert_y: bool = false
var deadzone: float = 0.15
var vr_deadzone: float = 0.1
var mouse_delta: Vector2 = Vector2.ZERO

func _ready() -> void:
	_initialize_actions()
	_detect_input_device()
	
	if xr_server:
		xr_server.session_started.connect(_on_xr_session_started)
		xr_server.session_ended.connect(_on_xr_session_ended)
		xr_server.controller_connected.connect(_on_controller_connected)
		xr_server.controller_disconnected.connect(_on_controller_disconnected)

func _initialize_actions() -> void:
	for action in action_map:
		action_state[action] = {
			"pressed": false,
			"just_pressed": false,
			"just_released": false,
			"strength": 0.0,
			"hold_time": 0.0
		}

func _detect_input_device() -> void:
	if OS.has_feature("xr") and XRServer.find_interface("OpenXR"):
		current_device = InputDevice.VR_CONTROLLERS
		vr_mode = true
	elif Input.get_connected_joypads().size() > 0:
		current_device = InputDevice.GAMEPAD
	else:
		current_device = InputDevice.KEYBOARD_MOUSE

func _process(delta: float) -> void:
	_update_action_states(delta)
	_update_axis_states()
	
	if vr_mode:
		_update_vr_input()
	
	if hand_tracking_mode:
		_update_hand_tracking()

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and not vr_mode:
		mouse_delta += event.relative * sensitivity
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			action_state["next_weapon"].just_pressed = true
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			action_state["prev_weapon"].just_pressed = true

func _update_action_states(delta: float) -> void:
	for action in action_map:
		var mappings = action_map[action]
		var pressed = false
		var strength = 0.0
		
		for mapping in mappings:
			var val = _get_input_value(mapping)
			if val != 0:
				pressed = true
				strength = max(strength, abs(val))
		
		var state = action_state[action]
		var was_pressed = state.pressed
		
		state.pressed = pressed
		state.strength = strength if pressed else 0.0
		state.just_pressed = pressed and not was_pressed
		state.just_released = not pressed and was_pressed
		
		if pressed:
			state.hold_time += delta
		else:
			state.hold_time = 0.0
		
		if state.just_pressed:
			action_pressed.emit(action, state.strength)
		elif state.just_released:
			action_released.emit(action)

func _get_input_value(mapping: String) -> float:
	match mapping:
		"ui_up", "ui_down", "ui_left", "ui_right", "ui_accept":
			return Input.get_action_strength(mapping)

		"w":
			return float(Input.is_key_pressed(KEY_W))
		"a":
			return float(Input.is_key_pressed(KEY_A))
		"s":
			return float(Input.is_key_pressed(KEY_S))
		"d":
			return float(Input.is_key_pressed(KEY_D))
		"space":
			return float(Input.is_key_pressed(KEY_SPACE))
		"ctrl":
			return float(Input.is_key_pressed(KEY_CTRL))
		"shift":
			return float(Input.is_key_pressed(KEY_SHIFT))
		"r":
			return float(Input.is_key_pressed(KEY_R))
		"f":
			return float(Input.is_key_pressed(KEY_F))
		"g":
			return float(Input.is_key_pressed(KEY_G))
		"e":
			return float(Input.is_key_pressed(KEY_E))
		"v":
			return float(Input.is_key_pressed(KEY_V))
		"m":
			return float(Input.is_key_pressed(KEY_M))
		"escape":
			return float(Input.is_key_pressed(KEY_ESCAPE))
		"t":
			return float(Input.is_key_pressed(KEY_T))
		"z":
			return float(Input.is_key_pressed(KEY_Z))
		"c":
			return float(Input.is_key_pressed(KEY_C))
		"mouse_left":
			return float(Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
		"mouse_right":
			return float(Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT))
		"mouse_middle":
			return float(Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE))
		"wheel_up", "wheel_down":
			return 0.0
		_:
			if mapping.begins_with("gamepad_"):
				return _get_gamepad_value(mapping)
			elif mapping.begins_with("vr_"):
				return _get_vr_value(mapping)
			elif mapping.begins_with("hand_"):
				return _get_hand_value(mapping)
			return 0.0

func _get_gamepad_value(mapping: String) -> float:
	var parts = mapping.split("_")
	if parts.size() < 3:
		return 0.0
	
	if Input.get_connected_joypads().size() == 0:
		return 0.0
	
	var joypad_idx = 0
	var axis_type = parts[1]
	var axis_name = parts[2]
	
	match axis_type:
		"left_stick", "right_stick":
			var stick_axis = 0 if axis_type == "left_stick" else 2
			var axis_idx = 0 if axis_name == "x" else 1
			var val = Input.get_joy_axis(stick_axis + axis_idx, joypad_idx)
			return val if abs(val) > deadzone else 0.0
		"trigger":
			var trigger_axis = 5 if axis_name == "left" else 6
			return Input.get_joy_axis(trigger_axis, joypad_idx)
		"shoulder":
			var btn = 11 if axis_name == "left" else 12
			return float(Input.is_joy_button_pressed(joypad_idx, btn))
		"dpad":
			var btn_map = {"up": 13, "down": 14, "left": 15, "right": 16}
			return float(Input.is_joy_button_pressed(joypad_idx, btn_map.get(axis_name, 0)))
		"stick_click":
			var btn = 10 if axis_type == "left" else 17
			return float(Input.is_joy_button_pressed(joypad_idx, btn))
		_:
			return 0.0

func _get_vr_value(mapping: String) -> float:
	if not xr_server or not xr_server.is_initialized:
		return 0.0
	return 0.0

func _get_hand_value(mapping: String) -> float:
	return 0.0

func _update_axis_states() -> void:
	var move_x = action_state["move_right"].strength - action_state["move_left"].strength
	var move_y = action_state["move_forward"].strength - action_state["move_backward"].strength
	axis_state["move"] = Vector2(move_x, move_y).limit_length(1.0)
	
	var look_x = action_state["look_horizontal"].strength
	var look_y = action_state["look_vertical"].strength
	
	# Add mouse delta for desktop input
	if not vr_mode:
		look_x += mouse_delta.x * 0.01
		look_y += mouse_delta.y * 0.01
	
	if invert_y:
		look_y = -look_y
	axis_state["look"] = Vector2(look_x, look_y)
	
	# Reset mouse delta after applying
	mouse_delta = Vector2.ZERO
	
	for axis_name in axis_state:
		var value = axis_state[axis_name]
		if value.length() > deadzone:
			axis_changed.emit(axis_name, value)

func _update_vr_input() -> void:
	if not xr_server or not xr_server.is_initialized:
		return
	
	for hand in [Handedness.LEFT, Handedness.RIGHT]:
		var pose = xr_server.get_controller_pose(hand)
		vr_controller_state[hand] = {
			"pose": pose,
			"trigger": 0.0,
			"grip": 0.0,
			"thumbstick": Vector2.ZERO,
			"buttons": 0
		}
	
	if hand_tracking_mode:
		for hand in [Handedness.LEFT, Handedness.RIGHT]:
			var joints = xr_server.get_hand_joints(hand)
			hand_joint_state[hand] = joints
			hand_tracking_updated.emit(hand, joints)
	
	var gaze = xr_server.get_eye_gaze()
	eye_gaze_updated.emit(gaze)

func _update_hand_tracking() -> void:
	for hand in [Handedness.LEFT, Handedness.RIGHT]:
		var joints = hand_joint_state.get(hand, [])
		if joints.size() > 0:
			_recognize_gestures(hand, joints)

func _recognize_gestures(hand: int, joints: Array[Transform3D]) -> void:
	var thumb_tip = joints[4]
	var index_tip = joints[8]
	var middle_tip = joints[12]
	var ring_tip = joints[16]
	var pinky_tip = joints[20]
	var palm = joints[1]
	
	var pinch_dist = thumb_tip.origin.distance_to(index_tip.origin)
	if pinch_dist < 0.03:
		gesture_recognized.emit("pinch", hand, 1.0 - pinch_dist / 0.03)
	
	var grab_score = 0.0
	for tip_idx in [4, 8, 12, 16, 20]:
		var dist = joints[tip_idx].origin.distance_to(palm.origin)
		grab_score += 1.0 - clamp(dist / 0.1, 0.0, 1.0)
	
	if grab_score > 3.5:
		gesture_recognized.emit("grab", hand, grab_score / 5.0)

func _on_xr_session_started() -> void:
	vr_mode = true
	current_device = InputDevice.VR_CONTROLLERS
	print("InputManager: VR session started")

func _on_xr_session_ended() -> void:
	vr_mode = false
	hand_tracking_mode = false
	current_device = InputDevice.KEYBOARD_MOUSE
	print("InputManager: VR session ended")

func _on_controller_connected(controller_id: int, handedness: int) -> void:
	print("InputManager: Controller connected ", controller_id, " handedness ", handedness)

func _on_controller_disconnected(controller_id: int) -> void:
	print("InputManager: Controller disconnected ", controller_id)

func is_action_pressed(action: String) -> bool:
	return action_state.get(action, {}).pressed == true

func is_action_just_pressed(action: String) -> bool:
	return action_state.get(action, {}).just_pressed == true

func is_action_just_released(action: String) -> bool:
	return action_state.get(action, {}).just_released == true

func get_action_strength(action: String) -> float:
	return action_state.get(action, {}).strength

func get_axis(axis: String) -> Vector2:
	return axis_state.get(axis, Vector2.ZERO)

func get_move_vector() -> Vector2:
	return axis_state.get("move", Vector2.ZERO)

func get_look_vector() -> Vector2:
	return axis_state.get("look", Vector2.ZERO)

func get_vr_controller_pose(hand: int) -> Transform3D:
	return vr_controller_state.get(hand, {}).get("pose", Transform3D.IDENTITY)

func get_vr_trigger_value(hand: int, trigger: String) -> float:
	var state = vr_controller_state.get(hand, {})
	return state.get(trigger, 0.0)

func get_hand_joints(hand: int) -> Array[Transform3D]:
	return hand_joint_state.get(hand, [])

func get_eye_gaze() -> Transform3D:
	return Transform3D.IDENTITY

func set_sensitivity(value: float) -> void:
	sensitivity = clamp(value, 0.1, 10.0)

func set_vr_sensitivity(value: float) -> void:
	vr_sensitivity = clamp(value, 0.1, 10.0)

func set_invert_y(invert: bool) -> void:
	invert_y = invert

func set_vr_invert_y(invert: bool) -> void:
	vr_invert_y = invert

func enable_hand_tracking(enable: bool) -> void:
	hand_tracking_mode = enable
	if enable:
		current_device = InputDevice.HAND_TRACKING
		xr_server.hand_tracking_enabled = true
	else:
		current_device = InputDevice.VR_CONTROLLERS
		xr_server.hand_tracking_enabled = false

func recenter_vr() -> void:
	if xr_server:
		xr_server.recenter_view()