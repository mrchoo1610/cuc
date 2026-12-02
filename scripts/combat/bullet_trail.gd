class_name BulletTrail
extends MeshInstance3D
## Fallout 4-style lightweight smoky contrail ribbon for Projectile.
## Detaches on impact so the trail fades out smoothly over TRAIL_LIFE seconds.

const TRAIL_LIFE := 0.28
const MAX_POINTS := 12
const MIN_STEP := 0.45

var _pts: Array[Vector3] = []
var _ages: Array[float] = []
var _im := ImmediateMesh.new()
var _tint := Color(0.86, 0.88, 0.90)
var _detached := false
var _last_pos := Vector3.INF


static func attach(vfx_parent: Node, start_pos: Vector3, tracer_color: Color) -> BulletTrail:
	if vfx_parent == null or not is_instance_valid(vfx_parent):
		return null
	if DisplayServer.get_name() == "headless":
		return null
	var bt := BulletTrail.new()
	bt.top_level = true
	vfx_parent.add_child(bt)
	bt._setup(start_pos, tracer_color)
	return bt


func _setup(start_pos: Vector3, tracer_color: Color) -> void:
	mesh = _im
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tint = Color(0.84, 0.86, 0.88).lerp(tracer_color, 0.22)

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = false
	material_override = mat

	add_point(start_pos, true)


func set_tint(c: Color) -> void:
	_tint = Color(0.92, 0.82, 0.70).lerp(c, 0.35)


func add_point(pos: Vector3, force: bool = false) -> void:
	if not force and _last_pos != Vector3.INF and _last_pos.distance_squared_to(pos) < MIN_STEP * MIN_STEP:
		if not _pts.is_empty():
			_pts[_pts.size() - 1] = pos
			_ages[_ages.size() - 1] = 0.0
		return
	_pts.append(pos)
	_ages.append(0.0)
	_last_pos = pos
	if _pts.size() > MAX_POINTS:
		_pts.remove_at(0)
		_ages.remove_at(0)


func detach_and_fade(end_pos: Vector3) -> void:
	add_point(end_pos, true)
	_detached = true


func _process(delta: float) -> void:
	for i in range(_ages.size() - 1, -1, -1):
		_ages[i] += delta
		if _ages[i] >= TRAIL_LIFE:
			_pts.remove_at(i)
			_ages.remove_at(i)

	if _pts.size() < 2:
		_im.clear_surfaces()
		if _detached:
			queue_free()
		return

	_rebuild_mesh()


func _rebuild_mesh() -> void:
	_im.clear_surfaces()
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var n := _pts.size()
	for i in n:
		var life_frac := clampf(1.0 - (_ages[i] / TRAIL_LIFE), 0.0, 1.0)
		var along := float(i) / float(maxi(1, n - 1))
		# Fallout 4 contrail: thin bright tip -> wider soft fading smoke wake
		var alpha := life_frac * life_frac * lerpf(0.08, 0.42, along)
		var width := lerpf(0.065, 0.020, along)
		var col := Color(
			lerpf(_tint.r, 1.0, along * 0.45),
			lerpf(_tint.g, 1.0, along * 0.45),
			lerpf(_tint.b, 1.0, along * 0.45),
			alpha
		)
		var dir := (_pts[mini(i + 1, n - 1)] - _pts[maxi(i - 1, 0)])
		dir.y = 0.0
		var side := Vector3(0.0, 0.0, width)
		if dir.length_squared() > 1e-5:
			side = dir.normalized().cross(Vector3.UP).normalized() * width
		_im.surface_set_color(col)
		_im.surface_add_vertex(_pts[i] + side)
		_im.surface_set_color(col)
		_im.surface_add_vertex(_pts[i] - side)
	_im.surface_end()
