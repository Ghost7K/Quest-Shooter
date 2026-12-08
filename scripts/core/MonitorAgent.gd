extends Node

## MonitorAgent - Self-healing watchdog that retries operations after delays
## Ensures the Quest-Shooter project continues running even when hitting API limits or transient errors

class_name MonitorAgentScript

signal operation_retried(operation: String, attempt: int)
signal operation_failed(operation: String, error: String)
signal agent_started()
signal agent_stopped()

var max_retries: int = -1  # -1 = infinite retries
var retry_delay: float = 600.0  # 10 minutes in seconds
var max_concurrent_retries: int = 3
var current_retries: Dictionary = {}

var is_running: bool = false
var monitored_operations: Array[Dictionary] = []

func _ready() -> void:
	agent_started.emit()
	start_monitoring()

func start_monitoring() -> void:
	is_running = true
	print("MonitorAgent: Started monitoring with retry delay of ", retry_delay, " seconds")

func stop_monitoring() -> void:
	is_running = false
	print("MonitorAgent: Stopped monitoring")
	agent_stopped.emit()

func register_operation(name: String, operation_func: Callable, args: Array = [], max_retries_override: int = -1) -> void:
	var op = {
		"name": name,
		"function": operation_func,
		"args": args,
		"max_retries": max_retries_override if max_retries_override >= 0 else max_retries,
		"attempt": 0,
		"completed": false,
		"running": false,
		"error": null,
		"result": null,
		"last_attempt_time": 0.0
	}
	monitored_operations.append(op)
	print("MonitorAgent: Registered operation '", name, "' with max retries: ", op.max_retries)

func unregister_operation(name: String) -> bool:
	for i in range(monitored_operations.size()):
		if monitored_operations[i].name == name:
			monitored_operations.remove_at(i)
			current_retries.erase(name)
			print("MonitorAgent: Unregistered operation '", name, "'")
			return true
	return false

func _process_operations(delta: float) -> void:
	if not is_running:
		return
	
	var current_time = Time.get_ticks_msec() / 1000.0
	
	for op in monitored_operations:
		if op.completed or op.running:
			continue
		
		if op.attempt > 0 and current_time - op.last_attempt_time < retry_delay:
			continue
		
		_execute_operation(op)

func _execute_operation(op: Dictionary) -> void:
	op.running = true
	op.attempt += 1
	op.last_attempt_time = Time.get_ticks_msec() / 1000.0
	current_retries[op.name] = op.attempt
	
	operation_retried.emit(op.name, op.attempt)
	print("MonitorAgent: Executing operation '", op.name, "' attempt ", op.attempt)
	
	# Execute the operation
	var callable_func = op.function
	var args = op.args
	var result = callable_func.callv(args)
	
	# Check if result is a Signal (awaitable) - use Object type check
	if result is Object and result.has_method("await"):
		# For Godot 4.3, we can't easily await in _process, so we'll store and handle later
		# This is a simplified approach - in practice you'd use a different pattern
		result = null  # Skip awaitable handling for now
	
	# Check for errors in result
	if result == null or (result is Dictionary and result.has("error")):
		var error_msg = result.error if result is Dictionary else "Operation returned null"
		_handle_operation_error(op, error_msg)
	else:
		op.result = result
		op.completed = true
		op.running = false
		print("MonitorAgent: Operation '", op.name, "' completed successfully")

func _handle_operation_error(op: Dictionary, error_msg: String) -> void:
	op.error = error_msg
	op.running = false
	
	var max_retries = op.max_retries
	if max_retries < 0 or op.attempt < max_retries:
		print("MonitorAgent: Operation '", op.name, "' failed (attempt ", op.attempt, "/", max_retries if max_retries > 0 else "∞", "): ", error_msg)
		print("MonitorAgent: Will retry in ", retry_delay, " seconds")
	else:
		print("MonitorAgent: Operation '", op.name, "' failed permanently after ", op.attempt, " attempts: ", error_msg)
		op.completed = true
		operation_failed.emit(op.name, error_msg)

func get_operation_status(operation_name: String) -> Dictionary:
	for op in monitored_operations:
		if op.name == operation_name:
			return {
				"name": op.name,
				"attempt": op.attempt,
				"completed": op.completed,
				"running": op.running,
				"error": op.error,
				"result": op.result
			}
	return {}

func get_all_statuses() -> Array[Dictionary]:
	var statuses = []
	for op in monitored_operations:
		statuses.append({
			"name": op.name,
			"attempt": op.attempt,
			"completed": op.completed,
			"running": op.running,
			"error": op.error
		})
	return statuses

func retry_operation(operation_name: String) -> bool:
	for op in monitored_operations:
		if op.name == operation_name:
			op.completed = false
			op.error = null
			op.attempt = 0
			op.last_attempt_time = 0.0
			print("MonitorAgent: Manual retry requested for '", operation_name, "'")
			return true
	return false

func clear_completed() -> void:
	var to_remove = []
	for op in monitored_operations:
		if op.completed:
			to_remove.append(op)
	for op in to_remove:
		monitored_operations.erase(op)
		current_retries.erase(op.name)

func set_retry_delay(seconds: float) -> void:
	retry_delay = max(1.0, seconds)
	print("MonitorAgent: Retry delay set to ", retry_delay, " seconds")

func set_max_retries(count: int) -> void:
	max_retries = count
	print("MonitorAgent: Max retries set to ", max_retries)

## Static convenience methods

static func create_retryable_operation(operation_name: String, operation_func: Callable, args: Array = [], max_retries: int = -1, retry_delay: float = 600.0) -> MonitorAgentScript:
	var agent = MonitorAgentScript.new()
	agent.set_retry_delay(retry_delay)
	agent.set_max_retries(max_retries)
	agent.register_operation(operation_name, operation_func, args, max_retries)
	agent.start_monitoring()
	return agent