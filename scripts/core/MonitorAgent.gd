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
	agent_stopped.emit()
	print("MonitorAgent: Stopped monitoring")

func register_operation(operation_name: String, operation_func: Callable, args: Array = [], max_retries_override: int = -1) -> void:
	var op = {
		"name": operation_name,
		"function": operation_func,
		"args": args,
		"max_retries": max_retries_override if max_retries_override >= 0 else max_retries,
		"attempt": 0,
		"last_attempt_time": 0.0,
		"running": false,
		"completed": false,
		"result": null,
		"error": null
	}
	monitored_operations.append(op)
	current_retries[operation_name] = 0

func _process(delta: float) -> void:
	if not is_running:
		return
	
	var current_time = Time.get_ticks_msec() / 1000.0
	
	for op in monitored_operations:
		if op.completed or op.running:
			continue
		
		# Check if it's time to retry
		if current_time - op.last_attempt_time >= retry_delay or op.attempt == 0:
			_execute_operation(op, current_time)

func _execute_operation(op: Dictionary, current_time: float) -> void:
	op.running = true
	op.attempt += 1
	op.last_attempt_time = current_time
	current_retries[op.name] = op.attempt
	
	operation_retried.emit(op.name, op.attempt)
	print("MonitorAgent: Executing operation '", op.name, "' attempt ", op.attempt)
	
	# Execute the operation
	var func = op.function
	var args = op.args
	var result = func.callv(args)
	
	if result is Awaitable:
		# Handle async operations
		await result
		op.result = result.get_result()
	else:
		op.result = result
	
	# Check for errors in result
	if op.result == null or (op.result is Dictionary and op.result.has("error")):
		var error_msg = op.result.error if op.result is Dictionary else "Operation returned null"
		_handle_operation_error(op, error_msg)
	else:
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

static func run_with_retry(operation_func: Callable, args: Array = [], max_retries: int = 5, retry_delay: float = 600.0) -> Variant:
	var attempt = 0
	while true:
		attempt += 1
		var result = operation_func.callv(args)
		
		if result is Awaitable:
			await result
			result = result.get_result()
		
		if result != null and (not (result is Dictionary and result.has("error"))):
			return result
		
		var error_msg = result.error if result is Dictionary else "Operation returned null"
		print("Operation failed (attempt ", attempt, "): ", error_msg)
		
		if max_retries > 0 and attempt >= max_retries:
			return {"error": "Max retries exceeded: " + error_msg}
		
		print("Retrying in ", retry_delay, " seconds...")
		await get_tree().create_timer(retry_delay).timeout