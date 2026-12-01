class_name DroppedWeapon
extends Node3D

var _vel := Vector3.ZERO
var _ang_vel := Vector3.ZERO
var _settled := false


func launch(start_pos: Vector3, impulse_dir: Vector3) -> void:
	global_position = start_pos
	var flat := Vector3(impulse_dir.x, 0.0, impulse_dir.z)
	if flat.length_squared() > 0.001:
		flat = flat.normalized()
	else:
		flat = Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0)).normalized()
	_vel = flat * randf_range(1.6, 2.8) + Vector3(randf_range(-0.6, 0.6), randf_range(2.2, 3.2), randf_range(-0.6, 0.6))
	_ang_vel = Vector3(randf_range(-5.0, 5.0), randf_range(-7.0, 7.0), randf_range(-4.0, 4.0))


func _process(delta: float) -> void:
	if _settled:
		return
	_vel.y -= 11.5 * delta
	global_position += _vel * delta
	rotation += _ang_vel * delta
	if global_position.y <= 0.07:
		global_position.y = 0.07
		if absf(_vel.y) > 0.8:
			_vel.y = absf(_vel.y) * 0.35
			_vel.x *= 0.45
			_vel.z *= 0.45
			_ang_vel *= 0.35
		else:
			_settled = true
			rotation.x = PI * 0.5
			rotation.z = 0.0
