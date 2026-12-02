class_name Projectile
extends Node3D

const ENV_BIT := 1
const UNIT_BIT := 4
const HITBOX_BIT := 16
const MAX_LIFETIME := 2.0
const GRAVITY := 1.2
const SUPPRESSION_RADIUS := 2.1

var _velocity := Vector3.ZERO
var _damage := 22.0
var _shooter: Node = null
var _shooter_team := 0
var _ricochets_left := 1
var _age := 0.0
var _battle_manager: Node = null
var _vfx_parent: Node = null
var _suppressed_ids: Dictionary = {}
var _suppression_power := 1.0
var _armor_pen := 0.0
var _trail: BulletTrail = null

@onready var _tracer_mesh: MeshInstance3D = $TracerMesh


func init_bullet(
	origin: Vector3,
	direction: Vector3,
	speed: float,
	damage: float,
	shooter: Node,
	shooter_team: int,
	tracer_color: Color,
	battle_manager: Node,
	vfx_parent: Node,
	suppression_power: float = 1.0,
	armor_pen: float = 0.0
) -> void:
	global_position = origin
	_velocity = direction.normalized() * speed
	_damage = damage
	_shooter = shooter
	_shooter_team = shooter_team
	_battle_manager = battle_manager
	_vfx_parent = vfx_parent if vfx_parent else get_parent()
	_suppression_power = suppression_power
	_armor_pen = armor_pen

	if _tracer_mesh:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = tracer_color.lerp(Color.WHITE, 0.35)
		mat.emission_enabled = true
		mat.emission = tracer_color
		mat.emission_energy_multiplier = 2.2
		_tracer_mesh.material_override = mat
		_tracer_mesh.scale = Vector3(0.85, 0.85, clampf(speed / 45.0, 0.8, 1.75))
		_orient_to_velocity()

	_trail = BulletTrail.attach(_vfx_parent, origin, tracer_color)


func _physics_process(delta: float) -> void:
	if SquadBot.PROFILE:
		var t0 := Time.get_ticks_usec()
		_tick(delta)
		SquadBot._pf("projectile_total", t0)
	else:
		_tick(delta)


func _tick(delta: float) -> void:
	_age += delta
	if _age >= MAX_LIFETIME:
		_detach_trail(global_position)
		queue_free()
		return

	var prev_pos := global_position
	_velocity.y -= GRAVITY * delta
	var next_pos := prev_pos + _velocity * delta

	var t_nm := Time.get_ticks_usec() if SquadBot.PROFILE else 0
	_check_near_miss_suppression(prev_pos, next_pos)
	if SquadBot.PROFILE:
		SquadBot._pf("projectile_nearmiss", t_nm)

	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(prev_pos, next_pos)
	query.collision_mask = ENV_BIT | HITBOX_BIT
	query.collide_with_areas = true
	query.collide_with_bodies = true
	if _shooter and is_instance_valid(_shooter) and _shooter.has_method("get_hitbox_rids"):
		query.exclude = _shooter.get_hitbox_rids()
	elif _shooter and is_instance_valid(_shooter) and _shooter is CollisionObject3D:
		query.exclude = [(_shooter as CollisionObject3D).get_rid()]

	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		var collider: Object = hit["collider"]
		var hit_pos: Vector3 = hit["position"]
		var hit_normal: Vector3 = hit["normal"]

		if collider is AnatomicalHitbox:
			var hb := collider as AnatomicalHitbox
			var target_bot := hb.owner_bot
			if target_bot == null or not is_instance_valid(target_bot) or not target_bot.is_alive():
				global_position = hit_pos + _velocity.normalized() * 0.25
				return
			var target_team: int = target_bot.get("team") if target_bot.get("team") != null else -1
			if target_team == _shooter_team and _ricochets_left == 1:
				global_position = hit_pos + _velocity.normalized() * 0.35
				_orient_to_velocity()
				return

			if _battle_manager and _battle_manager.has_method("record_hit"):
				_battle_manager.record_hit(_shooter, target_bot)
			if target_bot.has_method("take_anatomical_hit"):
				target_bot.take_anatomical_hit(hb.body_part, hit_pos, _velocity.normalized(), _shooter, _armor_pen, _damage)
			elif target_bot.has_method("take_bullet_hit"):
				target_bot.take_bullet_hit(_damage, hit_pos, _velocity.normalized(), _shooter)
			ImpactVFX.spawn(_vfx_parent, hit_pos, hit_normal, ImpactVFX.Kind.UNIT_HIT)
			_detach_trail(hit_pos)
			queue_free()
			return
		elif collider and collider.has_method("take_bullet_hit"):
			var target_team: int = collider.get("team") if collider.get("team") != null else -1
			if target_team == _shooter_team and _ricochets_left == 1:
				# Friendly fire pass-through on direct shots; keep bullet moving slightly past ally
				global_position = hit_pos + _velocity.normalized() * 0.55
				_orient_to_velocity()
				return

			if _battle_manager and _battle_manager.has_method("record_hit"):
				_battle_manager.record_hit(_shooter, collider)
			collider.take_bullet_hit(_damage, hit_pos, _velocity.normalized(), _shooter)
			ImpactVFX.spawn(_vfx_parent, hit_pos, hit_normal, ImpactVFX.Kind.UNIT_HIT)
			_detach_trail(hit_pos)
			queue_free()
			return
		else:
			# Hit environment / cover obstacle -> chance to ricochet on shallow angle!
			var dir := _velocity.normalized()
			var incidence := absf(dir.dot(hit_normal))
			if _ricochets_left > 0 and incidence < 0.44 and randf() < 0.45:
				_ricochets_left -= 1
				var bounced := dir.bounce(hit_normal)
				var scatter := Vector3(randf_range(-0.08, 0.08), randf_range(-0.04, 0.06), randf_range(-0.08, 0.08))
				_velocity = (bounced + scatter).normalized() * (_velocity.length() * 0.72)
				_damage *= 0.7
				global_position = hit_pos + hit_normal * 0.08
				_set_ricochet_color()
				_orient_to_velocity()
				if _trail and is_instance_valid(_trail):
					_trail.add_point(hit_pos, true)
					_trail.set_tint(Color(1.0, 0.68, 0.18))
				ImpactVFX.spawn(_vfx_parent, hit_pos, hit_normal, ImpactVFX.Kind.RICOCHET)
				if _battle_manager and _battle_manager.has_method("record_ricochet"):
					_battle_manager.record_ricochet(_shooter)
				return
			else:
				ImpactVFX.spawn(_vfx_parent, hit_pos, hit_normal, ImpactVFX.Kind.WALL_SPARK)
				_detach_trail(hit_pos)
				queue_free()
				return

	global_position = next_pos
	if _trail and is_instance_valid(_trail):
		_trail.add_point(next_pos)
	_orient_to_velocity()


func _check_near_miss_suppression(a: Vector3, b: Vector3) -> void:
	var mid := (a + b) * 0.5
	var reach := a.distance_to(b) * 0.5 + SUPPRESSION_RADIUS * 1.35 + 1.2
	var reach2 := reach * reach
	for node in SquadBot.get_all_bots(get_tree()):
		if not is_instance_valid(node) or node == _shooter:
			continue
		if SquadBot.opt_level >= 3 and (node as Node3D).global_position.distance_squared_to(mid) > reach2:
			continue
		if not node.has_method("is_alive") or not node.is_alive():
			continue
		if node.get("team") == _shooter_team:
			continue
		var uid: int = node.get_instance_id()
		if _suppressed_ids.has(uid):
			continue
		var unit_pos: Vector3 = node.global_position + Vector3(0.0, 1.0, 0.0)
		var closest := Geometry3D.get_closest_point_to_segment(unit_pos, a, b)
		var supp_radius := SUPPRESSION_RADIUS * lerpf(1.0, 1.35, clampf(_suppression_power - 1.0, 0.0, 1.0))
		if closest.distance_to(unit_pos) <= supp_radius:
			_suppressed_ids[uid] = true
			if node.has_method("apply_suppression"):
				node.apply_suppression(0.22 * _suppression_power, _shooter, _velocity.normalized())


func _detach_trail(end_pos: Vector3) -> void:
	if _trail and is_instance_valid(_trail):
		_trail.detach_and_fade(end_pos)
		_trail = null


func _set_ricochet_color() -> void:
	if _tracer_mesh and _tracer_mesh.material_override is StandardMaterial3D:
		var mat := _tracer_mesh.material_override as StandardMaterial3D
		mat.albedo_color = Color(1.0, 0.85, 0.25)
		mat.emission = Color(1.0, 0.55, 0.12)
		mat.emission_energy_multiplier = 3.2


func _orient_to_velocity() -> void:
	if _velocity.length_squared() > 0.001:
		look_at(global_position + _velocity.normalized(), Vector3.UP)
