class_name Door
extends Node3D
## Tactically breachable / openable door placed in EnemyCamp building doorways.
## Added after navmesh bake so doorways remain navigable; when CLOSED, a StaticBody3D on ENV_BIT
## blocks LOS and projectiles, and garrison bots auto-open unlocked doors when passing through.

enum State { CLOSED, OPEN, BREACHED }

const ENV_BIT := 1
const DOOR_W := 1.44
const DOOR_H := 2.15
const DOOR_THICK := 0.10

var door_id: int = -1
var door_pos := Vector3.ZERO
var door_normal := Vector3.FORWARD
var room_a := ""
var room_b := ""
var state: State = State.CLOSED
var locked := false

var _pivot: Node3D = null
var _body: StaticBody3D = null
var _col: CollisionShape3D = null
var _mesh: MeshInstance3D = null
var _auto_open_area: Area3D = null


func setup(p_id: int, p_pos: Vector3, p_normal: Vector3, p_locked: bool = false, p_room_a: String = "", p_room_b: String = "") -> void:
	door_id = p_id
	door_pos = p_pos
	door_normal = p_normal.normalized() if p_normal.length_squared() > 0.001 else Vector3.FORWARD
	locked = p_locked
	room_a = p_room_a
	room_b = p_room_b
	name = "Door_%d" % p_id
	add_to_group("camp_doors")

	global_position = p_pos
	rotation.y = atan2(-door_normal.x, -door_normal.z)

	# Hinge on one side of the frame
	_pivot = Node3D.new()
	_pivot.position = Vector3(-DOOR_W * 0.5, 0.0, 0.0)
	add_child(_pivot)

	_body = StaticBody3D.new()
	_body.collision_layer = ENV_BIT
	_body.collision_mask = 0
	_body.position = Vector3(DOOR_W * 0.5, DOOR_H * 0.5, 0.0)
	_pivot.add_child(_body)

	_col = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(DOOR_W, DOOR_H, DOOR_THICK)
	_col.shape = box
	_body.add_child(_col)

	_mesh = MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = Vector3(DOOR_W, DOOR_H, DOOR_THICK)
	_mesh.mesh = m
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.32, 0.24, 0.18) if not locked else Color(0.28, 0.30, 0.34)
	mat.roughness = 0.78
	_mesh.material_override = mat
	_body.add_child(_mesh)

	# Lightweight proximity trigger so unlocked garrison/walking bots don't get stuck on closed doors
	_auto_open_area = Area3D.new()
	_auto_open_area.collision_layer = 0
	_auto_open_area.collision_mask = 4 # Bot body layer (SquadBot collision_layer = 4)
	_auto_open_area.monitoring = true
	_auto_open_area.monitorable = false
	_auto_open_area.position = Vector3(0.0, 1.0, 0.0)
	var acol := CollisionShape3D.new()
	var abox := BoxShape3D.new()
	abox.size = Vector3(DOOR_W + 1.2, 2.0, 3.6)
	acol.shape = abox
	_auto_open_area.add_child(acol)
	_auto_open_area.body_entered.connect(_on_body_near)
	add_child(_auto_open_area)


func _on_body_near(body: Node3D) -> void:
	if state != State.CLOSED or locked:
		return
	if body is SquadBot:
		var bot := body as SquadBot
		# Enemy garrison or non-stacking bots open unlocked doors as they walk through
		if bot.team != 0 or bot.fireteam == null:
			open()


func is_closed() -> bool:
	return state == State.CLOSED


func is_breached() -> bool:
	return state == State.BREACHED


func open() -> void:
	if state != State.CLOSED:
		return
	state = State.OPEN
	if _col:
		_col.set_deferred("disabled", true)
	if _body:
		_body.collision_layer = 0
	if _pivot:
		_pivot.rotation.y = deg_to_rad(88.0)


func breach(vfx_parent: Node = null) -> void:
	if state == State.BREACHED:
		return
	state = State.BREACHED
	locked = false
	if _col:
		_col.set_deferred("disabled", true)
	if _body:
		_body.collision_layer = 0
	if _mesh:
		_mesh.visible = false
	if vfx_parent and is_instance_valid(vfx_parent):
		ImpactVFX.spawn(vfx_parent, global_position + Vector3(0.0, 1.0, 0.0), door_normal, ImpactVFX.Kind.WALL_SPARK)


func get_stack_points() -> Array[Vector3]:
	var lateral := Vector3(-door_normal.z, 0.0, door_normal.x)
	return [
		door_pos + door_normal * 1.1 + lateral * 0.85,
		door_pos + door_normal * 1.1 - lateral * 0.85,
	]
