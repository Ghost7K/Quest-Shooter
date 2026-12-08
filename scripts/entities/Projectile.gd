extends RigidBody3D

## Projectile - Basic projectile physics for Quest-Shooter

class_name Projectile

signal hit(target: Node3D, position: Vector3, normal: Vector3)
signal expired()

var damage: int = 50
var speed: float = 500.0
var lifetime: float = 5.0
var owner_id: int = -1
var weapon_id: int = -1

var _timer: float = 0.0
var _initial_velocity: Vector3 = Vector3.ZERO
var _gravity_scale: float = 0.0

func _ready() -> void:
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(_on_body_entered)

func _physics_process(delta: float) -> void:
	_timer += delta
	if _timer >= lifetime:
		queue_free()
		expired.emit()
		return
	
	if _gravity_scale > 0.0:
		linear_velocity += Vector3(0, -9.81 * _gravity_scale, 0) * delta

func initialize(start_pos: Vector3, direction: Vector3, spd: float, dmg: int, owner: int, weap_id: int = -1, grav: float = 0.0) -> void:
	global_position = start_pos
	damage = dmg
	speed = spd
	owner_id = owner
	weapon_id = weap_id
	_gravity_scale = grav
	
	_initial_velocity = direction.normalized() * speed
	linear_velocity = _initial_velocity
	
	look_at(global_position + direction)

func _on_body_entered(body: Node3D) -> void:
	if body.get_instance_id() == owner_id:
		return
	
	var hit_pos = global_position
	var hit_normal = -linear_velocity.normalized()
	
	hit.emit(body, hit_pos, hit_normal)
	
	if body.has_method("take_damage"):
		body.take_damage(damage, owner_id, hit_pos, hit_normal)
	
	queue_free()