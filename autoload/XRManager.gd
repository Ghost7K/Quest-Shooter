extends Node

## XRManager - Manages OpenXR session for Meta Quest 3
## Handles session lifecycle, controller tracking, hand tracking, eye tracking

class_name XRManagerScript

signal session_started()
signal session_ended()
signal controller_connected(controller_id: int, handedness: int)
signal controller_disconnected(controller_id: int)

var xr_interface: XRInterface = null
var is_initialized: bool = false
var controller_nodes: Dictionary = {}
var hand_tracking_enabled: bool = false
var eye_tracking_enabled: bool = false
var passthrough_enabled: bool = false

func _ready() -> void:
	xr_interface = XRServer.find_interface("OpenXR")
	if not xr_interface:
		push_error("OpenXR interface not found!")
		return
	
	# Configure OpenXR features for Quest 3 via ProjectSettings
	# Features are configured in project.godot under [xr] section
	_initialize_xr()

func _initialize_xr() -> void:
	if not OS.has_feature("xr"):
		print("XRManager: XR not available on this platform, skipping initialization")
		return
	
	if xr_interface.initialize():
		is_initialized = true
		session_started.emit()
		_setup_controller_tracking()
		_setup_hand_tracking()
		_setup_eye_tracking()
		print("XR Session started successfully")
	else:
		print("XRManager: Failed to initialize XR session (no headset detected)")
		# Don't push_error, just log and continue

func _setup_controller_tracking() -> void:
	pass

func _setup_hand_tracking() -> void:
	if xr_interface and xr_interface.is_initialized():
		hand_tracking_enabled = true

func _setup_eye_tracking() -> void:
	if xr_interface and xr_interface.is_initialized():
		eye_tracking_enabled = true

func enable_passthrough(enable: bool) -> void:
	if not xr_interface or not xr_interface.is_initialized():
		return
	passthrough_enabled = enable

func get_controller_pose(controller_id: int) -> Transform3D:
	var controller = controller_nodes.get(controller_id)
	if controller:
		return controller.global_transform
	return Transform3D.IDENTITY

func get_hand_joints(handedness: int) -> Array[Transform3D]:
	return []

func get_eye_gaze() -> Transform3D:
	if eye_tracking_enabled and xr_interface:
		return xr_interface.get_eye_gaze()
	return Transform3D.IDENTITY

func recenter_view() -> void:
	if xr_interface and xr_interface.is_initialized():
		xr_interface.center_on_hmd(0, true)

func _on_xr_controller_connected(controller_id: int, handedness: int) -> void:
	controller_connected.emit(controller_id, handedness)

func _on_xr_controller_disconnected(controller_id: int) -> void:
	controller_disconnected.emit(controller_id)

func _exit_tree() -> void:
	if is_initialized and xr_interface:
		xr_interface.uninitialize()
		is_initialized = false
		session_ended.emit()