class_name TacticalCamera
extends Node3D

@export var pan_speed := 22.0
@export var rotate_speed := 1.8
@export var zoom_min := 11.0
@export var zoom_max := 44.0
@export var zoom_step := 2.4
@export var pan_limit := Vector2(26.0, 20.0) # |x|, |z| max of the camera pivot

var _target_zoom := 25.0
var _target_yaw := 0.0
var _dragging := false

@onready var _pitch_pivot: Node3D = $PitchPivot
@onready var _camera: Camera3D = $PitchPivot/Camera3D


func _ready() -> void:
	# Driven every rendered frame in _process, so physics interpolation must not lag it (and warns if left on).
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_target_yaw = rotation.y
	if _camera:
		_target_zoom = _camera.position.z


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_target_zoom = clampf(_target_zoom - zoom_step, zoom_min, zoom_max)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_target_zoom = clampf(_target_zoom + zoom_step, zoom_min, zoom_max)
		elif mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = mb.pressed
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		_target_yaw -= mm.relative.x * 0.0055


func _process(delta: float) -> void:
	# Use unscaled delta so camera remains smooth even when game is paused or in slow-mo!
	var real_delta := delta / maxf(Engine.time_scale, 0.001) if Engine.time_scale > 0.0 else 0.016

	var pan_input := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		pan_input.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		pan_input.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		pan_input.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		pan_input.x += 1.0

	if pan_input.length_squared() > 0.0:
		pan_input = pan_input.normalized()
		var yaw_basis := Basis(Vector3.UP, rotation.y)
		var move_vec := (yaw_basis * Vector3(pan_input.x, 0.0, pan_input.y)) * pan_speed * real_delta
		position.x = clampf(position.x + move_vec.x, -pan_limit.x, pan_limit.x)
		position.z = clampf(position.z + move_vec.z, -pan_limit.y, pan_limit.y)

	if Input.is_key_pressed(KEY_Q):
		_target_yaw += rotate_speed * real_delta
	if Input.is_key_pressed(KEY_E):
		_target_yaw -= rotate_speed * real_delta

	rotation.y = lerp_angle(rotation.y, _target_yaw, clampf(real_delta * 10.0, 0.0, 1.0))
	if _camera:
		_camera.position.z = lerpf(_camera.position.z, _target_zoom, clampf(real_delta * 10.0, 0.0, 1.0))
	if _pitch_pivot:
		_pitch_pivot.rotation.x = deg_to_rad(-50.0)
