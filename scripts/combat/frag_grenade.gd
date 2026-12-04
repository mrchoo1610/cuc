class_name FragGrenade
extends Node3D
## Thrown fragmentation grenade with ballistic arc, wall bounce, AoE falloff damage, and cover raycast check.

const ENV_BIT := 1
const FRAG_RADIUS := 8.0
const MAX_DAMAGE := 140.0
const MIN_DAMAGE_FRAC := 0.25
const GRAVITY := 14.0
## Diagnostics for eval runs (one match per process), SWAT (team 0) frags only: thrown / enemy hits / enemy kills / friendly hits.
static var stats := {"thrown": 0, "enemy_hits": 0, "enemy_kills": 0, "ally_hits": 0, "events": []}

var _velocity := Vector3.ZERO
var _fuse := 1.05
var _thrower: Node = null
var _thrower_team := 0
var _lob := false
var _target_dbg := Vector3.ZERO
var _start_dbg := Vector3.ZERO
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
	vfx_parent: Node,
	lob := false
) -> FragGrenade:
	var fg := FragGrenade.new()
	fg._lob = lob
	if thrower_team == 0:
		stats["thrown"] = int(stats["thrown"]) + 1
	parent.add_child(fg)
	fg.global_position = start_pos
	fg._setup(start_pos, target_pos, thrower, thrower_team, battle_manager, vfx_parent)
	return fg


func _setup(
	start_pos: Vector3,
	target_pos: Vector3,
	thrower: Node,
	thrower_team: int,
	battle_manager: Node,
	vfx_parent: Node
) -> void:
	_thrower = thrower
	_target_dbg = target_pos
	_start_dbg = start_pos
	_thrower_team = thrower_team
	_battle_manager = battle_manager
	_vfx_parent = vfx_parent if vfx_parent else get_parent()

	var delta_p := target_pos - start_pos
	var flight_t := flight_time(delta_p.length(), _lob)
	_fuse = flight_t + FUSE_AFTER_FLIGHT
	_velocity = launch_velocity(start_pos, target_pos, flight_t)

	_mesh = MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.06
	sph.height = 0.12
	_mesh.mesh = sph
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.24, 0.30, 0.20)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.45, 0.15)
	mat.emission_energy_multiplier = 0.6
	_mesh.material_override = mat
	add_child(_mesh)


const FUSE_AFTER_FLIGHT := 0.25
const LOB_MAX_DRIFT := 3.5


## Flat throw: fast and low (apex ~1.5 m above the line). Lob: slower and high, clears walls / hesco / sandbags.
static func flight_time(dist: float, lob: bool) -> float:
	if lob:
		return clampf(dist / 9.0, 0.95, 1.6)
	return clampf(dist / 13.5, 0.45, 0.90)


static func launch_velocity(start_pos: Vector3, target_pos: Vector3, flight_t: float) -> Vector3:
	var d := target_pos - start_pos
	return Vector3(d.x / flight_t, (d.y + 0.5 * GRAVITY * flight_t * flight_t) / flight_t, d.z / flight_t)


## Replays the exact flight + bounce model of _physics_process and returns where the grenade will detonate.
## Lets the thrower reject throws that would bounce off its own cover (diagnostics showed ~1 friendly frag hit per match).
static func predict_detonation(space: PhysicsDirectSpaceState3D, start_pos: Vector3, target_pos: Vector3, lob: bool) -> Vector3:
	var flight_t := flight_time((target_pos - start_pos).length(), lob)
	var fuse := flight_t + FUSE_AFTER_FLIGHT
	var vel := launch_velocity(start_pos, target_pos, flight_t)
	var pos := start_pos
	var dt := 1.0 / float(maxi(1, Engine.physics_ticks_per_second))
	var t := 0.0
	while t < fuse:
		t += dt
		vel.y -= GRAVITY * dt
		var nxt := pos + vel * dt
		var q := PhysicsRayQueryParameters3D.create(pos, nxt)
		q.collision_mask = ENV_BIT
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var n: Vector3 = hit["normal"]
			vel = vel.bounce(n) * 0.40
			pos = (hit["position"] as Vector3) + n * 0.06
		else:
			pos = nxt
			if pos.y < 0.06:
				pos.y = 0.06
				vel.y = absf(vel.y) * 0.32
				vel.x *= 0.65
				vel.z *= 0.65
	return pos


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
		_velocity = _velocity.bounce(hit_normal) * 0.40
		global_position = hit_pos + hit_normal * 0.06
	else:
		global_position = next_pos
		if global_position.y < 0.06:
			global_position.y = 0.06
			_velocity.y = absf(_velocity.y) * 0.32
			_velocity.x *= 0.65
			_velocity.z *= 0.65

	if _mesh:
		_mesh.rotate_x(delta * 11.0)
		_mesh.rotate_z(delta * 8.0)


func _detonate() -> void:
	if _vfx_parent and is_instance_valid(_vfx_parent):
		ImpactVFX.spawn(_vfx_parent, global_position, Vector3.UP, ImpactVFX.Kind.EXPLOSION)

	var space := get_world_3d().direct_space_state
	var blast_origin := global_position + Vector3(0.0, 0.35, 0.0)
	var hit_count := 0
	var ally_n := 0
	for node in get_tree().get_nodes_in_group("squad_bots"):
		if not is_instance_valid(node) or not node.has_method("is_alive") or not node.is_alive():
			continue
		var bot := node as Node3D
		var dist := global_position.distance_to(bot.global_position)
		if dist > FRAG_RADIUS:
			continue
		var target_pt := bot.global_position + Vector3(0.0, 1.0, 0.0)
		var q := PhysicsRayQueryParameters3D.create(blast_origin, target_pt)
		q.collision_mask = ENV_BIT
		q.collide_with_areas = false
		q.collide_with_bodies = true
		if not space.intersect_ray(q).is_empty():
			continue

		var falloff := clampf(1.0 - (dist / FRAG_RADIUS), MIN_DAMAGE_FRAC, 1.0)
		var dmg := MAX_DAMAGE * falloff
		if node.has_method("take_explosive_damage"):
			var same_team: bool = int(node.get("team")) == _thrower_team
			node.take_explosive_damage(dmg, global_position, _thrower)
			hit_count += 1
			if _thrower_team != 0:
				pass # stats track SWAT frags only
			elif same_team:
				stats["ally_hits"] = int(stats["ally_hits"]) + 1
				ally_n += 1
			else:
				stats["enemy_hits"] = int(stats["enemy_hits"]) + 1
				if not node.is_alive():
					stats["enemy_kills"] = int(stats["enemy_kills"]) + 1

	if _thrower_team == 0:
		(stats["events"] as Array).append({"drift": snappedf(Vector2(global_position.x - _target_dbg.x, global_position.z - _target_dbg.z).length(), 0.1), "throw_d": snappedf(Vector2(_start_dbg.x - _target_dbg.x, _start_dbg.z - _target_dbg.z).length(), 0.1), "hits": hit_count, "ally": ally_n})
	if _battle_manager:
		var camp = _battle_manager.get("_camp")
		if camp != null and camp.has_method("destroy_tower_at"):
			if camp.destroy_tower_at(global_position, FRAG_RADIUS, _thrower):
				if _battle_manager.has_method("_log"):
					_battle_manager._log("Watchtower collapsed & burning!")
		var g = _battle_manager.get("garrison")
		if g != null and g.has_method("on_gunshot"):
			g.on_gunshot(global_position, 45.0, _thrower)
		if hit_count > 0 and _battle_manager.has_method("record_event"):
			_battle_manager.record_event(_thrower, "frag_hit", {"hits": hit_count})
	queue_free()
