class_name ImpactVFX
extends Node3D

enum Kind {
	WALL_SPARK,
	RICOCHET,
	UNIT_HIT,
	MUZZLE_FLASH,
	BLEED,
	HEADSHOT,
	FLASHBANG,
	EXPLOSION,
}

var _lifetime := 0.35
var _age := 0.0
var _particles: Array[Dictionary] = []
var _flash_mesh: MeshInstance3D = null
var _ring_mesh: MeshInstance3D = null
var _fx_scale := 1.0 # muzzle flash size multiplier (suppressed weapons use 0.3)


static func spawn(parent: Node, world_pos: Vector3, normal: Vector3, kind: Kind, accent: Color = Color(1.0, 0.72, 0.25), fx_scale: float = 1.0) -> ImpactVFX:
	var fx := ImpactVFX.new()
	fx._fx_scale = fx_scale
	parent.add_child(fx)
	fx.global_position = world_pos
	fx._setup(normal, kind, accent)
	return fx


func _setup(normal: Vector3, kind: Kind, accent: Color) -> void:
	var n := normal.normalized() if normal.length_squared() > 0.001 else Vector3.UP

	if kind == Kind.MUZZLE_FLASH:
		_lifetime = 0.07
		_create_flash(0.24 * _fx_scale, Color(1.0, 0.85, 0.35))
		return

	var count := 6
	var base_speed := 5.5
	var spark_color := accent
	var size := 0.09

	match kind:
		Kind.WALL_SPARK:
			_lifetime = 0.34
			count = 6
			base_speed = 5.0
			spark_color = Color(0.88, 0.84, 0.72)
			_create_flash(0.18, Color(1.0, 0.75, 0.35))
		Kind.RICOCHET:
			_lifetime = 0.40
			count = 9
			base_speed = 8.5
			spark_color = Color(1.0, 0.90, 0.30)
			_create_flash(0.28, Color(1.0, 0.95, 0.45))
		Kind.UNIT_HIT:
			_lifetime = 0.32
			count = 8
			base_speed = 6.2
			spark_color = Color(0.95, 0.16, 0.14)
			size = 0.10
			_create_flash(0.22, Color(1.0, 0.32, 0.22))
		Kind.BLEED:
			_lifetime = 0.42
			count = 4
			base_speed = 2.0
			spark_color = Color(0.75, 0.06, 0.06)
			size = 0.075
		Kind.HEADSHOT:
			_lifetime = 0.40
			count = 12
			base_speed = 7.8
			spark_color = Color(1.0, 0.18, 0.12)
			size = 0.12
			_create_flash(0.32, Color(1.0, 0.25, 0.15))
		Kind.FLASHBANG:
			_lifetime = 0.45
			count = 14
			base_speed = 9.5
			spark_color = Color(0.85, 0.96, 1.0)
			size = 0.14
			_create_flash(1.35, Color(0.95, 0.99, 1.0))
		Kind.EXPLOSION:
			_lifetime = 0.65
			count = 24
			base_speed = 14.0
			spark_color = Color(1.0, 0.55, 0.14)
			size = 0.17
			_create_flash(1.95, Color(1.0, 0.42, 0.10))
			_create_shockwave_ring(Color(1.0, 0.68, 0.25, 0.72))

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = spark_color

	var box := BoxMesh.new()
	box.size = Vector3(size, size, size)

	for i in range(count):
		var m := MeshInstance3D.new()
		m.mesh = box
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)

		var scatter := Vector3(randf_range(-1.0, 1.0), randf_range(-0.4, 1.2), randf_range(-1.0, 1.0)).normalized()
		var dir := (n * 0.7 + scatter * 0.85).normalized()
		var spd := base_speed * randf_range(0.55, 1.25)
		_particles.append({
			"node": m,
			"vel": dir * spd,
		})


func _create_flash(radius: float, color: Color) -> void:
	_flash_mesh = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = 8
	sphere.rings = 4
	_flash_mesh.mesh = sphere
	_flash_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color.r, color.g, color.b, 0.85)
	_flash_mesh.material_override = mat
	add_child(_flash_mesh)


func _create_shockwave_ring(color: Color) -> void:
	_ring_mesh = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.85
	torus.outer_radius = 1.05
	torus.rings = 16
	torus.ring_segments = 6
	_ring_mesh.mesh = torus
	_ring_mesh.position = Vector3(0.0, 0.15, 0.0)
	_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	_ring_mesh.material_override = mat
	add_child(_ring_mesh)


func _process(delta: float) -> void:
	_age += delta
	var t := clampf(_age / _lifetime, 0.0, 1.0)
	if t >= 1.0:
		queue_free()
		return

	if _flash_mesh:
		var s := lerpf(1.2, 0.1, t)
		_flash_mesh.scale = Vector3(s, s, s)

	if _ring_mesh:
		var rs := lerpf(0.6, 5.8, t)
		_ring_mesh.scale = Vector3(rs, 0.4, rs)
		var rmat := _ring_mesh.material_override as StandardMaterial3D
		if rmat:
			rmat.albedo_color.a = lerpf(0.72, 0.0, t)

	for p in _particles:
		var node: MeshInstance3D = p["node"]
		var vel: Vector3 = p["vel"]
		vel.y -= 14.0 * delta
		p["vel"] = vel
		node.position += vel * delta
		var sc := lerpf(1.0, 0.05, t)
		node.scale = Vector3(sc, sc, sc)
