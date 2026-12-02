class_name SmokeGrenade
extends Node3D
## Thrown smoke grenade with ballistic arc; creates a 4 m LOS-blocking cloud for 20 s.
## Hooked into SquadBot._point_has_los_to via active_clouds list (O(0) when empty).

const ENV_BIT := 1
const SMOKE_RADIUS := 4.0
const SMOKE_DURATION := 20.0
const GRAVITY := 14.0

## Active smoke clouds in scene: Array[SmokeGrenade]. Checked in SquadBot._point_has_los_to.
static var active_clouds: Array[SmokeGrenade] = []

var _velocity := Vector3.ZERO
var _fuse := 0.85
var _detonated := false
var _cloud_timer := 0.0
var _thrower: Node = null
var _thrower_team := 0
var _battle_manager: Node = null
var _vfx_parent: Node = null
var _canister: MeshInstance3D = null
var _cloud_root: Node3D = null
var _cloud_mats: Array[StandardMaterial3D] = []


static func launch(
	parent: Node,
	start_pos: Vector3,
	target_pos: Vector3,
	thrower: Node,
	thrower_team: int,
	battle_manager: Node,
	vfx_parent: Node
) -> SmokeGrenade:
	var sg := SmokeGrenade.new()
	parent.add_child(sg)
	sg.global_position = start_pos
	sg._setup(start_pos, target_pos, thrower, thrower_team, battle_manager, vfx_parent)
	return sg


static func blocks_segment(from: Vector3, to: Vector3) -> bool:
	if active_clouds.is_empty():
		return false
	for i in range(active_clouds.size() - 1, -1, -1):
		var c: SmokeGrenade = active_clouds[i]
		if not is_instance_valid(c) or not c.is_cloud_active():
			active_clouds.remove_at(i)
			continue
		if _segment_intersects_sphere(from, to, c.global_position + Vector3(0.0, 1.1, 0.0), SMOKE_RADIUS):
			return true
	return false


static func _segment_intersects_sphere(a: Vector3, b: Vector3, center: Vector3, radius: float) -> bool:
	var ab := b - a
	var len_sq := ab.length_squared()
	if len_sq <= 1e-6:
		return a.distance_squared_to(center) <= radius * radius
	var t := clampf((center - a).dot(ab) / len_sq, 0.0, 1.0)
	var closest := a + ab * t
	return closest.distance_squared_to(center) <= radius * radius


func is_cloud_active() -> bool:
	return _detonated and _cloud_timer > 0.0


func _exit_tree() -> void:
	active_clouds.erase(self)


func _setup(
	start_pos: Vector3,
	target_pos: Vector3,
	thrower: Node,
	thrower_team: int,
	battle_manager: Node,
	vfx_parent: Node
) -> void:
	_thrower = thrower
	_thrower_team = thrower_team
	_battle_manager = battle_manager
	_vfx_parent = vfx_parent if vfx_parent else get_parent()

	var delta_p := target_pos - start_pos
	var flight_t := clampf(delta_p.length() / 13.5, 0.45, 0.85)
	_fuse = flight_t + 0.14
	_velocity = Vector3(
		delta_p.x / flight_t,
		(delta_p.y + 0.5 * GRAVITY * flight_t * flight_t) / flight_t,
		delta_p.z / flight_t
	)

	_canister = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.05
	cyl.bottom_radius = 0.05
	cyl.height = 0.14
	_canister.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.28, 0.34, 0.28)
	_canister.material_override = mat
	add_child(_canister)


func _physics_process(delta: float) -> void:
	if _detonated:
		_cloud_timer -= delta
		if _cloud_timer <= 0.0:
			active_clouds.erase(self)
			queue_free()
			return
		# Fade out in the last 3 seconds
		if _cloud_timer < 3.0:
			var alpha := clampf(_cloud_timer / 3.0, 0.0, 1.0) * 0.62
			for m in _cloud_mats:
				m.albedo_color.a = alpha
		return

	_fuse -= delta
	if _fuse <= 0.0:
		_detonate()
		return

	var prev_pos := global_position
	_velocity.y -= GRAVITY * delta
	var next_pos := prev_pos + _velocity * delta

	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(prev_pos, next_pos)
	query.collision_mask = ENV_BIT
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		var hit_pos: Vector3 = hit["position"]
		var hit_normal: Vector3 = hit["normal"]
		_velocity = _velocity.bounce(hit_normal) * 0.40
		global_position = hit_pos + hit_normal * 0.06
	else:
		global_position = next_pos
		if global_position.y < 0.06:
			global_position.y = 0.06
			_velocity.y = absf(_velocity.y) * 0.32
			_velocity.x *= 0.65
			_velocity.z *= 0.65

	if _canister:
		_canister.rotate_x(delta * 10.0)
		_canister.rotate_z(delta * 7.0)


func _detonate() -> void:
	_detonated = true
	_cloud_timer = SMOKE_DURATION
	if _canister:
		_canister.visible = false
	active_clouds.append(self)
	add_to_group("smoke_clouds")

	_cloud_root = Node3D.new()
	add_child(_cloud_root)
	var offsets := [
		Vector3(0.0, 1.2, 0.0),
		Vector3(1.5, 1.0, 0.8),
		Vector3(-1.4, 1.1, 0.9),
		Vector3(0.5, 1.0, -1.6),
		Vector3(-1.1, 1.2, -1.2),
	]
	for i in offsets.size():
		var mi := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 2.1 if i == 0 else 1.7
		sph.height = sph.radius * 1.6
		sph.radial_segments = 10
		sph.rings = 6
		mi.mesh = sph
		mi.position = offsets[i]
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.76, 0.78, 0.80, 0.62)
		mat.roughness = 1.0
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mi.material_override = mat
		_cloud_mats.append(mat)
		_cloud_root.add_child(mi)

	if _battle_manager and _battle_manager.has_method("record_event"):
		_battle_manager.record_event(_thrower, "smoke_deployed", {"pos": global_position})
