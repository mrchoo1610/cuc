class_name DemoRange
extends NavigationRegion3D

const PBRMaterials := preload("res://scripts/world/pbr_materials.gd")

const ENV_LAYER := 1
const RANGE_WIDTH := 28.0
const RANGE_DEPTH := 16.0

const RANGE_GLB := preload("res://assets/models/environment/training_range.glb")
const TARGET_GLB := preload("res://assets/models/props/target_large.glb")
const CRATE_GLB := preload("res://assets/models/props/crate_medium.glb")

var _geometry_root: Node3D
var _cover_root: Node3D
var _cover_points: Array[CoverPoint] = []
var alpha_ready_cover: CoverPoint = null
var bravo_ready_cover: CoverPoint = null

var _mat_floor: StandardMaterial3D
var _mat_lane: StandardMaterial3D
var _mat_stripe: StandardMaterial3D
var _mat_wall: StandardMaterial3D
var _mat_concrete: StandardMaterial3D
var _mat_sandbag: StandardMaterial3D


func _ready() -> void:
	_init_materials()
	_ensure_containers()


func get_cover_points() -> Array[CoverPoint]:
	return _cover_points


func set_cover_overlay(enabled: bool) -> void:
	for cp in _cover_points:
		if is_instance_valid(cp):
			cp.set_overlay_visible(enabled)


func build_range() -> void:
	_clear_children(_geometry_root)
	_clear_children(_cover_root)
	_cover_points.clear()
	alpha_ready_cover = null
	bravo_ready_cover = null

	_build_range_floor_and_walls()
	_build_range_covers()
	_build_range_props()
	_build_range_backdrop()
	_bake_navmesh()


func _ensure_containers() -> void:
	_geometry_root = get_node_or_null("Geometry")
	if _geometry_root == null:
		_geometry_root = Node3D.new()
		_geometry_root.name = "Geometry"
		add_child(_geometry_root)

	_cover_root = get_node_or_null("CoverPoints")
	if _cover_root == null:
		_cover_root = Node3D.new()
		_cover_root.name = "CoverPoints"
		add_child(_cover_root)


func _init_materials() -> void:
	_mat_floor = _make_mat(Color(0.22, 0.24, 0.27), 0.90)
	_mat_lane = _make_mat(Color(0.30, 0.32, 0.36), 0.88)
	_mat_stripe = _make_mat(Color(0.88, 0.74, 0.24), 0.65)
	_mat_wall = _make_mat(Color(0.38, 0.40, 0.44), 0.85)
	_mat_concrete = _make_mat(Color(0.56, 0.58, 0.60), 0.84)
	_mat_sandbag = _make_mat(Color(0.64, 0.55, 0.40), 0.95)


func _make_mat(col: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	return m


func _clear_children(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


func _build_range_floor_and_walls() -> void:
	# Instantiate Blender-built stylized training ground mesh and enhance with PBR micro-grain
	if RANGE_GLB:
		var range_visual := RANGE_GLB.instantiate() as Node3D
		range_visual.name = "BlenderTrainingRange"
		PBRMaterials.enhance_imported_materials(range_visual, 0.42)
		_geometry_root.add_child(range_visual)

	# Physics colliders matching the Blender geometry (for NavMesh + ballistics + ricochets)
	_create_collider_box("RangeFloorCol", Vector3(0.0, -0.25, 0.0), Vector3(RANGE_WIDTH, 0.5, RANGE_DEPTH))

	var h := 2.1
	var t := 0.75
	_create_collider_box("NorthWallCol", Vector3(0.0, h * 0.5, -RANGE_DEPTH * 0.5 - t * 0.5), Vector3(RANGE_WIDTH + t * 2.0, h, t))
	_create_collider_box("SouthWallCol", Vector3(0.0, h * 0.5, RANGE_DEPTH * 0.5 + t * 0.5), Vector3(RANGE_WIDTH + t * 2.0, h, t))
	_create_collider_box("WestWallCol", Vector3(-RANGE_WIDTH * 0.5 - t * 0.5, h * 0.5, 0.0), Vector3(t, h, RANGE_DEPTH))
	_create_collider_box("EastWallCol", Vector3(RANGE_WIDTH * 0.5 + t * 0.5, h * 0.5, 0.0), Vector3(t, h, RANGE_DEPTH))

	# Barrel & tire flank colliders (Blender Y -> Godot -Z)
	_create_collider_box("BarrelsWestCol", Vector3(-8.8, 0.52, 5.4), Vector3(1.5, 1.04, 1.2))
	_create_collider_box("BarrelsEastCol", Vector3(8.85, 0.52, -5.45), Vector3(1.5, 1.04, 1.2))
	_create_collider_box("TiresNorthCol", Vector3(-3.6, 0.42, 6.2), Vector3(0.95, 0.84, 0.95))
	_create_collider_box("TiresSouthCol", Vector3(3.6, 0.42, -6.2), Vector3(0.95, 0.84, 0.95))


func _build_range_covers() -> void:
	# Alpha (Left) starting sandbag wall: Alpha-1 stands behind it at x ~ -7.5
	var alpha_barrier_pos := Vector3(-6.4, 0.49, -0.35)
	_create_collider_box("AlphaSandbagCoverCol", alpha_barrier_pos, Vector3(0.85, 0.98, 2.8))
	alpha_ready_cover = _spawn_cover_point(Vector3(-7.5, 0.0, -0.35), Vector3(1.0, 0.0, 0.0), CoverPoint.CoverType.LOW)
	_spawn_cover_point(Vector3(-5.3, 0.0, -0.35), Vector3(-1.0, 0.0, 0.0), CoverPoint.CoverType.LOW)

	# Bravo (Right) starting Jersey concrete barrier: Bravo-1 stands behind it at x ~ +7.5
	var bravo_barrier_pos := Vector3(6.4, 0.49, 0.35)
	_create_collider_box("BravoJerseyCoverCol", bravo_barrier_pos, Vector3(0.85, 0.98, 2.8))
	bravo_ready_cover = _spawn_cover_point(Vector3(7.5, 0.0, 0.35), Vector3(-1.0, 0.0, 0.0), CoverPoint.CoverType.LOW)
	_spawn_cover_point(Vector3(5.3, 0.0, 0.35), Vector3(1.0, 0.0, 0.0), CoverPoint.CoverType.LOW)

	# Mid-range flank covers so once combat starts, units can maneuver/flank
	var mid_left := Vector3(-1.6, 0.48, -3.1)
	_create_collider_box("MidCoverNorthCol", mid_left, Vector3(2.4, 0.96, 0.85))
	_spawn_cover_point(mid_left + Vector3(-1.7, -0.48, 0.0), Vector3(1.0, 0.0, 0.0), CoverPoint.CoverType.LOW)
	_spawn_cover_point(mid_left + Vector3(1.7, -0.48, 0.0), Vector3(-1.0, 0.0, 0.0), CoverPoint.CoverType.LOW)
	_spawn_cover_point(mid_left + Vector3(0.0, -0.48, 1.0), Vector3(0.0, 0.0, -1.0), CoverPoint.CoverType.LOW)

	var mid_right := Vector3(1.6, 0.48, 3.1)
	_create_collider_box("MidCoverSouthCol", mid_right, Vector3(2.4, 0.96, 0.85))
	_spawn_cover_point(mid_right + Vector3(-1.7, -0.48, 0.0), Vector3(1.0, 0.0, 0.0), CoverPoint.CoverType.LOW)
	_spawn_cover_point(mid_right + Vector3(1.7, -0.48, 0.0), Vector3(-1.0, 0.0, 0.0), CoverPoint.CoverType.LOW)
	_spawn_cover_point(mid_right + Vector3(0.0, -0.48, -1.0), Vector3(0.0, 0.0, 1.0), CoverPoint.CoverType.LOW)


func _build_range_props() -> void:
	# Place Kenney shooting targets along North and South range walls
	if TARGET_GLB:
		for x_pos in [-6.5, -2.5, 2.5, 6.5]:
			var t_n := TARGET_GLB.instantiate() as Node3D
			t_n.position = Vector3(x_pos, 0.85, -RANGE_DEPTH * 0.5 + 0.55)
			t_n.rotation_degrees = Vector3(0.0, -90.0, 0.0)
			t_n.scale = Vector3(2.6, 2.6, 2.6)
			_geometry_root.add_child(t_n)

			var t_s := TARGET_GLB.instantiate() as Node3D
			t_s.position = Vector3(x_pos, 0.85, RANGE_DEPTH * 0.5 - 0.55)
			t_s.rotation_degrees = Vector3(0.0, 90.0, 0.0)
			t_s.scale = Vector3(2.6, 2.6, 2.6)
			_geometry_root.add_child(t_s)

	# Place supply crates behind each operator's firing pad (visual + solid cover)
	if CRATE_GLB:
		_spawn_crate(Vector3(-5.2, 0.0, -2.2), 0.2)
		_spawn_crate(Vector3(5.2, 0.0, 2.2), -0.25)
		_spawn_crate(Vector3(-9.5, 0.0, 4.5), 0.5)
		_spawn_crate(Vector3(9.5, 0.0, -4.5), -0.4)


func _spawn_crate(pos: Vector3, rot_y: float) -> void:
	var body := StaticBody3D.new()
	body.name = "RangeCrate"
	body.collision_layer = ENV_LAYER
	body.collision_mask = 0
	body.position = pos
	body.rotation.y = rot_y
	_geometry_root.add_child(body)

	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.1, 0.65, 1.8)
	col.shape = shape
	col.position = Vector3(0.0, 0.325, 0.0)
	body.add_child(col)

	var crate := CRATE_GLB.instantiate() as Node3D
	crate.scale = Vector3(1.8, 1.8, 1.8)
	PBRMaterials.enhance_imported_materials(crate, 0.35)
	body.add_child(crate)


func _build_range_backdrop() -> void:
	# Visual-only military compound surroundings outside the 28x16m range walls
	var mat_gravel := PBRMaterials.make_weathered_material("range_gravel", Color(0.24, 0.25, 0.23), 0.94, 0.0, 0.09, 0.065, 2.8, 0.55, 5, 311)
	var mat_berm := PBRMaterials.make_weathered_material("range_berm", Color(0.28, 0.31, 0.22), 0.96, 0.0, 0.06, 0.06, 2.5, 0.35, 4, 317)
	var mat_steel := PBRMaterials.make_weathered_material("range_steel", Color(0.20, 0.22, 0.25), 0.50, 0.65, 0.08, 0.03, 1.2, 0.8, 3, 331)
	var mat_container_olive := PBRMaterials.make_weathered_material("range_cont_olive", Color(0.24, 0.30, 0.22), 0.68, 0.35, 0.14, 0.04, 2.0, 1.2, 3, 337)
	var mat_container_rust := PBRMaterials.make_weathered_material("range_cont_rust", Color(0.42, 0.27, 0.20), 0.72, 0.30, 0.14, 0.05, 2.0, 1.2, 3, 347)
	var mat_lamp := StandardMaterial3D.new()
	mat_lamp.albedo_color = Color(1.0, 0.95, 0.86)
	mat_lamp.emission_enabled = true
	mat_lamp.emission = Color(1.0, 0.92, 0.78)
	mat_lamp.emission_energy_multiplier = 2.4

	# Outer gravel compound pad
	_create_visual_box("OuterCompoundGround", Vector3(0.0, -0.32, 0.0), Vector3(92.0, 0.45, 76.0), mat_gravel)

	# Grass/earth perimeter berms outside North/South/East/West walls
	_create_visual_box("BermNorth", Vector3(0.0, 0.85, -14.5), Vector3(46.0, 1.9, 6.5), mat_berm)
	_create_visual_box("BermSouth", Vector3(0.0, 0.85, 14.5), Vector3(46.0, 1.9, 6.5), mat_berm)
	_create_visual_box("BermWest", Vector3(-22.5, 0.85, 0.0), Vector3(6.5, 1.9, 32.0), mat_berm)
	_create_visual_box("BermEast", Vector3(22.5, 0.85, 0.0), Vector3(6.5, 1.9, 32.0), mat_berm)

	# 4 corner floodlight towers outside range walls
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var base := Vector3(sx * 15.2, 0.0, sz * 9.2)
			_create_visual_box("TowerBase_%d_%d" % [int(sx), int(sz)], base + Vector3(0.0, 0.35, 0.0), Vector3(0.65, 0.7, 0.65), _mat_concrete)
			_create_visual_box("TowerPole_%d_%d" % [int(sx), int(sz)], base + Vector3(0.0, 3.6, 0.0), Vector3(0.20, 6.4, 0.20), mat_steel)
			var head := _create_visual_box("TowerHead_%d_%d" % [int(sx), int(sz)], base + Vector3(-sx * 0.3, 6.7, -sz * 0.3), Vector3(0.95, 0.45, 0.35), mat_steel)
			head.look_at(Vector3(0.0, 1.0, 0.0), Vector3.UP)
			var lens := _create_visual_box("TowerLens_%d_%d" % [int(sx), int(sz)], base + Vector3(-sx * 0.38, 6.62, -sz * 0.38), Vector3(0.80, 0.32, 0.08), mat_lamp)
			lens.look_at(Vector3(0.0, 1.0, 0.0), Vector3.UP)

	# Shipping containers & range control shed outside walls for realistic compound silhouette
	_create_visual_box("ContainerNorth", Vector3(-8.0, 1.3, -10.8), Vector3(6.1, 2.6, 2.45), mat_container_olive)
	_create_visual_box("ContainerSouth", Vector3(8.5, 1.3, 10.8), Vector3(6.1, 2.6, 2.45), mat_container_rust)
	var shed_mat := PBRMaterials.make_building_facade("range_shed", Color(0.46, 0.48, 0.45), 353)
	_create_visual_box("ControlShed", Vector3(-17.8, 1.6, -5.5), Vector3(3.6, 3.2, 5.2), shed_mat)
	_create_visual_box("ControlShedRoof", Vector3(-17.8, 3.32, -5.5), Vector3(3.9, 0.24, 5.5), _mat_wall)


func _create_visual_box(node_name: String, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	_geometry_root.add_child(mi)
	return mi


func _spawn_cover_point(world_pos: Vector3, prot_dir: Vector3, c_type: CoverPoint.CoverType) -> CoverPoint:
	var cp := CoverPoint.new()
	cp.position = world_pos
	cp.protection_dir = prot_dir.normalized()
	cp.cover_type = c_type
	_cover_root.add_child(cp)
	_cover_points.append(cp)
	return cp


func _create_collider_box(node_name: String, pos: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_layer = ENV_LAYER
	body.collision_mask = 0
	body.position = pos
	_geometry_root.add_child(body)

	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	return body


func _bake_navmesh() -> void:
	var nav_mesh := NavigationMesh.new()
	nav_mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav_mesh.geometry_collision_mask = ENV_LAYER
	nav_mesh.agent_radius = 0.5
	nav_mesh.agent_height = 1.75
	nav_mesh.agent_max_climb = 0.25
	nav_mesh.agent_max_slope = 40.0
	nav_mesh.cell_size = 0.25
	nav_mesh.cell_height = 0.25
	navigation_mesh = nav_mesh
	bake_navigation_mesh(false)
