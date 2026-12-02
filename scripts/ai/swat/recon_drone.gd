class_name ReconDrone
extends Node3D
## Tactical Recon Flycam (Drone) launched by SWAT Lead during RECON phase.
## Flies a sweep over the camp, detects enemies in a downward scan cone,
## feeds positions into IntelMap, and draws a cyan scan ring on the ground.

const FLIGHT_ALTITUDE := 10.5
const SCAN_RADIUS := 22.0
const FLY_SPEED := 36.0
const MARKER_DURATION := 16.0

var active := false
var _waypoints: Array[Vector3] = []
var _wp_idx := 0
var _intel: IntelMap = null
var _scan_ring: MeshInstance3D = null
var _scan_cone: MeshInstance3D = null
var _body: Node3D = null
var _rotors: Array[MeshInstance3D] = []
var _marked_ids: Dictionary = {}


static func launch(parent: Node, start_pos: Vector3, camp: EnemyCamp, intel: IntelMap) -> ReconDrone:
	var d := ReconDrone.new()
	if parent != null and is_instance_valid(parent):
		parent.add_child(d)
	d._setup(start_pos, camp, intel)
	return d


func _setup(start_pos: Vector3, camp: EnemyCamp, intel: IntelMap) -> void:
	_intel = intel
	active = true
	global_position = Vector3(start_pos.x, 1.8, start_pos.z)

	_waypoints.clear()
	if camp != null:
		var bb := camp.get_camp_bounds()
		var c := bb.get_center()
		var hx := bb.size.x * 0.34
		var hz := bb.size.z * 0.34
		_waypoints = [
			Vector3(c.x - hx, FLIGHT_ALTITUDE, c.z + hz),
			Vector3(c.x + hx, FLIGHT_ALTITUDE, c.z + hz),
			Vector3(c.x + hx, FLIGHT_ALTITUDE, c.z - hz),
			Vector3(c.x - hx, FLIGHT_ALTITUDE, c.z - hz),
			Vector3(c.x, FLIGHT_ALTITUDE, c.z),
		]
	else:
		_waypoints = [Vector3(start_pos.x, FLIGHT_ALTITUDE, start_pos.z - 20.0)]
	_wp_idx = 0

	if DisplayServer.get_name() != "headless":
		_build_visual()


func _build_visual() -> void:
	_body = Node3D.new()
	add_child(_body)

	var core := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.45, 0.14, 0.55)
	core.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.14, 0.18, 0.24)
	mat.emission_enabled = true
	mat.emission = Color(0.2, 0.85, 1.0)
	mat.emission_energy_multiplier = 1.4
	core.material_override = mat
	_body.add_child(core)

	var arm_offsets := [
		Vector3(0.32, 0.04, 0.32),
		Vector3(-0.32, 0.04, 0.32),
		Vector3(0.32, 0.04, -0.32),
		Vector3(-0.32, 0.04, -0.32),
	]
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.albedo_color = Color(0.4, 0.92, 1.0, 0.65)
	for off in arm_offsets:
		var rm := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.20
		cyl.bottom_radius = 0.20
		cyl.height = 0.02
		rm.mesh = cyl
		rm.position = off
		rm.material_override = rmat
		_body.add_child(rm)
		_rotors.append(rm)

	# Ground scan ring
	_scan_ring = MeshInstance3D.new()
	_scan_ring.top_level = true
	var torus := TorusMesh.new()
	torus.inner_radius = SCAN_RADIUS * 0.92
	torus.outer_radius = SCAN_RADIUS * 0.96
	torus.rings = 28
	torus.ring_segments = 4
	_scan_ring.mesh = torus
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.albedo_color = Color(0.25, 0.88, 1.0, 0.55)
	_scan_ring.material_override = smat
	add_child(_scan_ring)

	# Translucent downward scan cone
	_scan_cone = MeshInstance3D.new()
	_scan_cone.top_level = true
	var cone := CylinderMesh.new()
	cone.top_radius = 0.35
	cone.bottom_radius = SCAN_RADIUS * 0.55
	cone.height = FLIGHT_ALTITUDE
	_scan_cone.mesh = cone
	var cmat := StandardMaterial3D.new()
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cmat.albedo_color = Color(0.2, 0.85, 1.0, 0.08)
	_scan_cone.material_override = cmat
	add_child(_scan_cone)


func tick_scan(delta: float, enemy_bots: Array) -> bool:
	if not active:
		return true
	if _wp_idx >= _waypoints.size():
		finish()
		return true

	var target := _waypoints[_wp_idx]
	var to := target - global_position
	var dist := to.length()
	if dist <= 1.2:
		_wp_idx += 1
		if _wp_idx >= _waypoints.size():
			finish()
			return true
	else:
		var step := minf(dist, FLY_SPEED * delta)
		global_position += to.normalized() * step
		if _body and Vector2(to.x, to.z).length_squared() > 0.05:
			_body.rotation.y = atan2(-to.x, -to.z)

	if _scan_ring and is_instance_valid(_scan_ring):
		_scan_ring.global_position = Vector3(global_position.x, 0.14, global_position.z)
		_scan_ring.scale = Vector3(1.0, 0.25, 1.0)
	if _scan_cone and is_instance_valid(_scan_cone):
		_scan_cone.global_position = Vector3(global_position.x, global_position.y * 0.5, global_position.z)
	for r in _rotors:
		r.rotate_y(delta * 28.0)

	# Scan enemies under the drone, feed IntelMap, and mark targets visually
	if _intel != null:
		for e in enemy_bots:
			if not is_instance_valid(e) or not e.has_method("is_alive") or not e.is_alive() or bool(e.get("surrendered")):
				continue
			var ep: Vector3 = (e as Node3D).global_position
			var flat_d := Vector2(ep.x - global_position.x, ep.z - global_position.z).length()
			if flat_d <= SCAN_RADIUS:
				_intel.add_heat(ep, 4.5 * delta)
				var eid: int = e.get_instance_id()
				if not _marked_ids.has(eid):
					_marked_ids[eid] = true
					if DisplayServer.get_name() != "headless":
						_spawn_target_marker(e as Node3D)
	return false


func _spawn_target_marker(enemy: Node3D) -> void:
	if enemy.has_node("ReconTargetMarker"):
		return
	var marker := MeshInstance3D.new()
	marker.name = "ReconTargetMarker"
	var prism := BoxMesh.new()
	prism.size = Vector3(0.32, 0.32, 0.32)
	marker.mesh = prism
	marker.position = Vector3(0.0, 2.55, 0.0)
	marker.rotation_degrees = Vector3(45.0, 0.0, 45.0)
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.22, 0.15)
	marker.material_override = mat
	enemy.add_child(marker)
	var tw := marker.create_tween()
	tw.tween_property(marker, "rotation_degrees:y", 360.0, 2.0).as_relative()
	tw.tween_interval(MARKER_DURATION - 2.0)
	tw.tween_callback(marker.queue_free)


func finish() -> void:
	active = false
	if is_inside_tree():
		queue_free()
