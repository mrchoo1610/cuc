class_name Flashbang
extends Node3D
## Thrown Breacher stun grenade with ballistic arc, wall bounce, LOS-checked flash radius, and stun/suppression effect.

const ENV_BIT := 1
const FLASH_RADIUS := 6.2
const GRAVITY := 14.0

var _velocity := Vector3.ZERO
var _fuse := 0.85
var _thrower: Node = null
var _thrower_team := 0
var _battle_manager: Node = null
var _vfx_parent: Node = null
var _mesh: MeshInstance3D = null


static func launch(
	parent: Node,
	start_pos: Vector3,
	target_pos: Vector3,
	thrower: Node,
	thrower_team: int,
	battle_manager: Node,
	vfx_parent: Node
) -> Flashbang:
	var fb := Flashbang.new()
	parent.add_child(fb)
	fb.global_position = start_pos
	fb._setup(start_pos, target_pos, thrower, thrower_team, battle_manager, vfx_parent)
	return fb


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

	_mesh = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.05
	cyl.bottom_radius = 0.05
	cyl.height = 0.14
	_mesh.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.22, 0.28, 0.34)
	mat.emission_enabled = true
	mat.emission = Color(0.35, 0.85, 1.0)
	mat.emission_energy_multiplier = 0.9
	_mesh.material_override = mat
	add_child(_mesh)


func _physics_process(delta: float) -> void:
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
		_velocity = _velocity.bounce(hit_normal) * 0.42
		global_position = hit_pos + hit_normal * 0.06
	else:
		global_position = next_pos
		if global_position.y < 0.06:
			global_position.y = 0.06
			_velocity.y = absf(_velocity.y) * 0.35
			_velocity.x *= 0.65
			_velocity.z *= 0.65

	if _mesh:
		_mesh.rotate_x(delta * 12.0)
		_mesh.rotate_z(delta * 8.0)


func _detonate() -> void:
	if _vfx_parent and is_instance_valid(_vfx_parent):
		ImpactVFX.spawn(_vfx_parent, global_position, Vector3.UP, ImpactVFX.Kind.FLASHBANG)

	var space := get_world_3d().direct_space_state
	var blast_origin := global_position + Vector3(0.0, 0.25, 0.0)
	var stunned_count := 0
	for node in get_tree().get_nodes_in_group("squad_bots"):
		if not is_instance_valid(node) or not node.has_method("is_alive") or not node.is_alive():
			continue
		var bot := node as Node3D
		var dist := global_position.distance_to(bot.global_position)
		if dist > FLASH_RADIUS:
			continue
		var head_pt := bot.global_position + Vector3(0.0, 1.25, 0.0)
		var q := PhysicsRayQueryParameters3D.create(blast_origin, head_pt)
		q.collision_mask = ENV_BIT
		q.collide_with_areas = false
		q.collide_with_bodies = true
		if not space.intersect_ray(q).is_empty():
			continue

		var is_enemy := int(node.get("team")) != _thrower_team
		var falloff := 1.0 - clampf(dist / FLASH_RADIUS, 0.0, 1.0)
		if is_enemy:
			var dur := lerpf(1.1, 2.3, falloff)
			if node.has_method("apply_flashbang"):
				node.apply_flashbang(dur, _thrower)
				stunned_count += 1
		elif node != _thrower and dist < 2.6:
			if node.has_method("apply_suppression"):
				node.apply_suppression(0.25, _thrower, (bot.global_position - global_position).normalized())

	if stunned_count > 0 and _battle_manager and _battle_manager.has_method("record_event"):
		_battle_manager.record_event(_thrower, "flashbang_hit", {"stunned": stunned_count})
	queue_free()
