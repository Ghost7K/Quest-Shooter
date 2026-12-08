extends VehicleBody3D

## VehicleController - Basic vehicle physics for Quest-Shooter

class_name VehicleController

signal engine_started()
signal engine_stopped()
signal passenger_entered(passenger_id: int, seat: int)
signal passenger_exited(passenger_id: int, seat: int)

@export var brake_force: float = 8000.0
@export var max_speed: float = 30.0
@export var steer_angle: float = 0.6
@export var engine_force_val: float = 5000.0

var engine_running: bool = false
var current_gear: int = 0
var passengers: Dictionary = {}  # seat_index -> passenger_id

func _ready() -> void:
	# VehicleBody3D properties are set in the inspector or here
	# mass is a property of RigidBody3D (parent of VehicleBody3D)
	# engine_force is set per-wheel
	
	# Configure wheels - they should be added as child nodes in the scene
	# This is just for runtime configuration
	_configure_wheels()

func _configure_wheels() -> void:
	# Wheels should be added as child VehicleWheel3D nodes in the scene
	# This function configures existing wheels
	for wheel in get_children():
		if wheel is VehicleWheel3D:
			wheel.radius = 0.4
			wheel.max_suspension_force = 5000.0
			wheel.suspension_travel = 0.2
			wheel.suspension_stiffness = 40.0
			wheel.damping_relaxation = 2.0
			wheel.damping_compression = 4.0
			wheel.friction_slip = 4.0
			wheel.roll_influence = 0.1

func _physics_process(delta: float) -> void:
	if not engine_running:
		return
	
	var engine_on = Input.is_action_pressed("vehicle_accelerate")
	var brake_on = Input.is_action_pressed("vehicle_brake")
	var steer_left = Input.is_action_pressed("vehicle_steer_left")
	var steer_right = Input.is_action_pressed("vehicle_steer_right")
	
	var engine_force_val = engine_force_val if engine_on else 0.0
	var brake_val = brake_force if brake_on else 0.0
	var steer_val = 0.0
	
	if steer_left:
		steer_val = steer_angle
	elif steer_right:
		steer_val = -steer_angle
	
	# Apply engine force and brake to all wheels
	for wheel in get_children():
		if wheel is VehicleWheel3D:
			wheel.engine_force = engine_force_val
			wheel.brake = brake_val
			wheel.steering = steer_val

func start_engine() -> void:
	if not engine_running:
		engine_running = true
		engine_started.emit()

func stop_engine() -> void:
	if engine_running:
		engine_running = false
		engine_stopped.emit()
		for wheel in get_children():
			if wheel is VehicleWheel3D:
				wheel.engine_force = 0.0
				wheel.brake = brake_force

func enter_passenger(passenger_id: int, seat: int) -> void:
	passengers[seat] = passenger_id
	passenger_entered.emit(passenger_id, seat)

func exit_passenger(passenger_id: int) -> void:
	for seat in passengers:
		var pid = passengers[seat]
		if pid == passenger_id:
			passengers.erase(seat)
			passenger_exited.emit(passenger_id, seat)
			break