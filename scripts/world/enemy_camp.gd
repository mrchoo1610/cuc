class_name EnemyCamp
extends NavigationRegion3D
## Thao trường "Camp Raid": trại địch (hàng rào, cổng, tháp canh, barrack, HQ, bãi) + vùng tiếp cận
## (cây, đá, mương, đồi overwatch). Dựng hoàn toàn từ CampConfig (deterministic theo seed).
## Trục: +Z = Nam, -Z = Bắc. Mọi collider địa hình ở layer 1 (Environment).

const PBRMaterials := preload("res://scripts/world/pbr_materials.gd")

const GLB_GATE_ARCH := preload("res://assets/models/camp/camp_gate_arch.glb")
const GLB_GATE_HUT := preload("res://assets/models/camp/camp_gate_hut.glb")
const GLB_GATE_HUT_ROOF := preload("res://assets/models/camp/camp_gate_hut_roof.glb")
const GLB_FENCE_PILLAR := preload("res://assets/models/camp/camp_fence_pillar.glb")
const GLB_CHAIN_POST := preload("res://assets/models/camp/camp_fence_chain_post.glb")
const GLB_TOWER_LEGS := preload("res://assets/models/camp/camp_watchtower_legs.glb")
const GLB_TOWER_TOP := preload("res://assets/models/camp/camp_watchtower_top.glb")
const GLB_TOWER_ROOF := preload("res://assets/models/camp/camp_watchtower_roof.glb")
const GLB_TRUCK := preload("res://assets/models/camp/camp_military_truck.glb")
const GLB_WRECK := preload("res://assets/models/camp/camp_wreck_car.glb")
const GLB_SANDBAG := preload("res://assets/models/camp/camp_sandbag_wall.glb")
const GLB_BARREL := preload("res://assets/models/camp/camp_barrel.glb")
const GLB_AMMO_CRATE := preload("res://assets/models/camp/camp_ammo_crate.glb")
const GLB_BARRACK_ROOF := preload("res://assets/models/camp/camp_barrack_roof.glb")
const GLB_HQ_ROOF := preload("res://assets/models/camp/camp_hq_roof.glb")
const GLB_WALL_WINDOW := preload("res://assets/models/camp/camp_wall_window.glb")
const GLB_BARRACK_BED := preload("res://assets/models/camp/camp_barrack_bed.glb")
const GLB_HQ_DESK := preload("res://assets/models/camp/camp_hq_desk.glb")
const GLB_TREE_PINE := preload("res://assets/models/camp/camp_tree_pine.glb")
const GLB_TREE_BROAD := preload("res://assets/models/camp/camp_tree_broad.glb")
const GLB_BUSH := preload("res://assets/models/camp/camp_bush.glb")
const GLB_ROCK := preload("res://assets/models/camp/camp_rock.glb")
const GLB_DOOR_FRAME := preload("res://assets/models/camp/camp_door_frame.glb")
const GLB_JERSEY_BARRIER := preload("res://assets/models/camp/camp_jersey_barrier.glb")
const GLB_CONCERTINA_WIRE := preload("res://assets/models/camp/camp_concertina_wire.glb")
const GLB_HELIPAD := preload("res://assets/models/camp/camp_helipad.glb")
const GLB_HELICOPTER := preload("res://assets/models/camp/camp_helicopter.glb")
const GLB_HUMVEE := preload("res://assets/models/camp/camp_humvee.glb")
const GLB_HESCO_FUEL := preload("res://assets/models/camp/camp_hesco_fuel.glb")
const GLB_TOWER_STAIRS := preload("res://assets/models/camp/camp_tower_stairs.glb")

signal camp_ready

const ENV_LAYER := 1
const WALL_T := 0.3 # tường ngoài nhà
const PART_T := 0.2 # vách ngăn
const DOOR_W := 1.5
const GATE_W := 4.0
const BUILDING_H := 3.0
const BARRACK_SIZE := Vector2(12.0, 6.0)
const HQ_SIZE := Vector2(16.0, 10.0)
const HALL_W := 2.4
const RAMP_DEG := 28.0
const HILL_SLOPE_DEG := 26.0
const TOWER_SIZE := 3.0
const SPAWN_MIN_DIST := 0.9
## Largest vision_range among the classes used in the raid (marksman = 62 m, see swat_classes.gd).
const INSERTION_VISION_MAX := 62.0
const INSERTION_MARGIN := 6.0
const AGENT_GAP := 1.7 # khoảng hở tối thiểu giữa hai vật cản (đường kính agent 1.0 + dư)

var _config: CampConfig = null
var _rng := RandomNumberGenerator.new()
var _map: RID

var _geometry_root: Node3D
var _cover_root: Node3D
var _roof_root: Node3D
var _rooms_root: Node3D
var _overlay_root: Node3D
var _roofs_visible := true
var _overlay_on := false

var _cover_points: Array[CoverPoint] = []
var _spawns: Array[Dictionary] = []
var _routes: Array[PackedVector3Array] = []
var _insertions: Array[Dictionary] = []
var _rooms: Array[RoomVolume] = []
var _doors: Array[Door] = []
var _doors_root: Node3D = null
var _gates: Array[Dictionary] = []
var _overwatch: Array[Vector3] = []
var _camp_bounds := AABB()
var _scatter_items: Array[Dictionary] = []

# --- frame / layout state -----------------------------------------------------------------------
var _hw := 30.0
var _hd := 22.0
var _camp_rect := Rect2()
var _map_half := Vector2(60.0, 50.0)
var _has_hill := false
var _hill_rect := Rect2()
var _hill_center := Vector3.ZERO
var _solid_rects: Array[Rect2] = [] # chân đế vật cản trong trại (dùng khi rải props)
var _corridors: Array[PackedVector2Array] = [] # đoạn [a, b] phải để trống (xz)
var _tower_defs: Array[Dictionary] = []
var _door_list: Array[Dictionary] = []
var _beds: Array[Dictionary] = []
var _room_info: Dictionary = {} # room_id -> {rect, building, kind, doors:Array[int]}
var _barrack_room_ids: Array[String] = []
var _hq_room_ids: Array[String] = []
var _barrack_total := 0
var _building_centers: Array[Vector3] = []

# --- materials ----------------------------------------------------------------------------------
var _mat_ground: StandardMaterial3D
var _mat_gravel: StandardMaterial3D
var _mat_wall: StandardMaterial3D
var _mat_barrack: StandardMaterial3D
var _mat_hq: StandardMaterial3D
var _mat_wood: StandardMaterial3D
var _mat_roof: StandardMaterial3D
var _mat_metal: StandardMaterial3D
var _mat_sandbag: StandardMaterial3D
var _mat_crate: StandardMaterial3D
var _mat_rock: StandardMaterial3D
var _mat_earth: StandardMaterial3D
var _mat_hill: StandardMaterial3D
var _mat_bark: StandardMaterial3D
var _mat_leaf: StandardMaterial3D
var _mat_bush: StandardMaterial3D
var _mat_fabric: StandardMaterial3D
var _mat_mesh: StandardMaterial3D
var _mat_hazard: StandardMaterial3D
var _mat_truck: StandardMaterial3D
var _mat_wreck: StandardMaterial3D
var _trunk_mesh: CylinderMesh
var _canopy_mesh: CylinderMesh
var _bush_mesh: SphereMesh
var _overlay_mats: Dictionary = {}


func _ready() -> void:
	_ensure_ready()


# =================================================================================================
# Public API
# =================================================================================================
func get_cover_points() -> Array[CoverPoint]:
	return _cover_points


func set_cover_overlay(enabled: bool) -> void:
	_overlay_on = enabled
	for cp in _cover_points:
		if is_instance_valid(cp):
			cp.set_overlay_visible(enabled)
	if _overlay_root:
		_overlay_root.visible = enabled


func set_roofs_visible(v: bool) -> void:
	_roofs_visible = v
	if _roof_root:
		_roof_root.visible = v


func get_enemy_spawns() -> Array[Dictionary]:
	return _spawns


func get_patrol_routes() -> Array[PackedVector3Array]:
	return _routes


func get_swat_insertions() -> Array[Dictionary]:
	return _insertions


func get_rooms() -> Array[RoomVolume]:
	return _rooms


func get_doors() -> Array[Door]:
	return _doors


func get_doors_for_room(room_id: String) -> Array[Door]:
	var out: Array[Door] = []
	var info: Dictionary = _room_info.get(room_id, {})
	for di in info.get("doors", []):
		var idx := int(di)
		if idx >= 0 and idx < _doors.size():
			out.append(_doors[idx])
	return out


func get_gates() -> Array[Dictionary]:
	return _gates


func get_overwatch_points() -> Array[Vector3]:
	return _overwatch


func get_camp_bounds() -> AABB:
	return _camp_bounds


## Cây / đá / bụi / mương / xe hỏng đã rải ngoài trại: {kind, pos, radius}.
func get_scatter_items() -> Array[Dictionary]:
	return _scatter_items


func get_config() -> CampConfig:
	return _config


func get_tower_tops() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for t in _tower_defs:
		if not bool(t.get("destroyed", false)):
			out.append(t["top"] as Vector3)
	return out


## Coroutine: sau khi bake phải chờ navmap đồng bộ (vài physics frame) rồi mới lọc cover/spawn.
## Gọi `await camp.build_camp(cfg)` hoặc nghe signal camp_ready.
func build_camp(config: CampConfig) -> void:
	_ensure_ready()
	_config = config
	_rng.seed = config.seed
	_reset()
	_compute_frame()
	_build_ground()
	_build_fence()
	_build_towers()
	_build_buildings()
	_build_yard_props()
	_build_hill()
	_build_approach()
	await _bake_navmesh()
	_spawn_doors()
	_prune_cover_points()
	_plan_spawns()
	_build_overlay()
	set_roofs_visible(_roofs_visible)
	set_cover_overlay(_overlay_on)
	camp_ready.emit()


# =================================================================================================
# Setup helpers
# =================================================================================================
func _ensure_ready() -> void:
	if _geometry_root != null:
		return
	_init_materials()
	_geometry_root = _make_root("Geometry")
	_cover_root = _make_root("CoverPoints")
	_roof_root = _make_root("Roofs")
	_rooms_root = _make_root("Rooms")
	_doors_root = _make_root("Doors")
	_overlay_root = _make_root("Overlay")
	_overlay_root.visible = false


func _make_root(node_name: String) -> Node3D:
	var n := get_node_or_null(node_name) as Node3D
	if n == null:
		n = Node3D.new()
		n.name = node_name
		add_child(n)
	return n


func _reset() -> void:
	for root in [_geometry_root, _cover_root, _roof_root, _rooms_root, _doors_root, _overlay_root]:
		_clear_children(root as Node)
	_cover_points.clear()
	_spawns.clear()
	_routes.clear()
	_insertions.clear()
	_rooms.clear()
	_doors.clear()
	_gates.clear()
	_overwatch.clear()
	_scatter_items.clear()
	_solid_rects.clear()
	_corridors.clear()
	_tower_defs.clear()
	_door_list.clear()
	_beds.clear()
	_room_info.clear()
	_barrack_room_ids.clear()
	_hq_room_ids.clear()
	_building_centers.clear()
	_barrack_total = 0
	_has_hill = false
	_overlay_mats.clear()


func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


func _init_materials() -> void:
	_mat_ground = PBRMaterials.make_weathered_material("camp_ground", Color(0.50, 0.43, 0.30), 0.95, 0.0, 0.03, 0.06, 1.8, 0.25, 4, 211)
	_mat_gravel = PBRMaterials.make_weathered_material("camp_gravel", Color(0.60, 0.54, 0.44), 0.93, 0.0, 0.07, 0.07, 2.0, 0.6, 4, 223)
	_mat_wall = PBRMaterials.make_weathered_material("camp_wall", Color(0.34, 0.42, 0.44), 0.86, 0.0, 0.065, 0.06, 2.4, 0.7, 4, 227)
	_mat_barrack = PBRMaterials.make_weathered_material("camp_barrack", Color(0.28, 0.38, 0.32), 0.88, 0.0, 0.06, 0.06, 2.2, 0.7, 4, 229)
	_mat_hq = PBRMaterials.make_weathered_material("camp_hq", Color(0.32, 0.42, 0.45), 0.88, 0.0, 0.06, 0.06, 2.2, 0.7, 4, 233)
	_mat_metal = PBRMaterials.make_weathered_material("camp_metal", Color(0.20, 0.22, 0.24), 0.5, 0.6, 0.08, 0.03, 1.2, 0.8, 3, 239)
	_mat_sandbag = PBRMaterials.make_weathered_material("camp_sandbag", Color(0.56, 0.49, 0.36), 0.94, 0.0, 0.11, 0.065, 2.8, 1.2, 4, 241)
	_mat_crate = PBRMaterials.make_weathered_material("camp_crate", Color(0.42, 0.33, 0.21), 0.85, 0.0, 0.09, 0.06, 2.2, 0.9, 4, 251)
	_mat_rock = PBRMaterials.make_weathered_material("camp_rock", Color(0.40, 0.40, 0.38), 0.9, 0.0, 0.05, 0.08, 3.0, 0.5, 4, 257)
	_mat_earth = PBRMaterials.make_weathered_material("camp_earth", Color(0.32, 0.25, 0.17), 0.96, 0.0, 0.05, 0.06, 2.0, 0.5, 4, 263)
	_mat_hill = PBRMaterials.make_weathered_material("camp_hill", Color(0.30, 0.33, 0.20), 0.96, 0.0, 0.035, 0.07, 2.0, 0.3, 4, 269)
	_mat_hill.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat_wood = _make_mat(Color(0.38, 0.28, 0.18), 0.9)
	_mat_roof = _make_mat(Color(0.52, 0.54, 0.56), 0.7, 0.25)
	_mat_bark = _make_mat(Color(0.27, 0.19, 0.12), 0.95)
	_mat_leaf = _make_mat(Color(0.14, 0.28, 0.13), 0.9)
	_mat_bush = _make_mat(Color(0.18, 0.31, 0.15), 0.92)
	_mat_fabric = _make_mat(Color(0.28, 0.34, 0.24), 0.9)
	_mat_hazard = _make_mat(Color(0.80, 0.18, 0.14), 0.7)
	_mat_truck = _make_mat(Color(0.30, 0.34, 0.24), 0.7, 0.2)
	_mat_wreck = _make_mat(Color(0.34, 0.20, 0.14), 0.8, 0.3)
	_mat_mesh = StandardMaterial3D.new()
	_mat_mesh.albedo_color = Color(0.62, 0.64, 0.66, 0.22)
	_mat_mesh.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_mesh.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat_mesh.roughness = 0.6

	_trunk_mesh = CylinderMesh.new()
	_trunk_mesh.top_radius = 0.22
	_trunk_mesh.bottom_radius = 0.32
	_trunk_mesh.height = 3.2
	_trunk_mesh.radial_segments = 8
	_canopy_mesh = CylinderMesh.new()
	_canopy_mesh.top_radius = 0.0
	_canopy_mesh.bottom_radius = 1.5
	_canopy_mesh.height = 3.4
	_canopy_mesh.radial_segments = 8
	_bush_mesh = SphereMesh.new()
	_bush_mesh.radius = 0.6
	_bush_mesh.height = 1.0
	_bush_mesh.radial_segments = 8
	_bush_mesh.rings = 4


func _make_mat(col: Color, rough: float = 0.85, metallic: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metallic
	return m


# --- primitive builders -------------------------------------------------------------------------
func _add_vis_box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _spawn_glb(scene: PackedScene, parent: Node3D, pos: Vector3, rot_y: float = 0.0, scale_vec: Vector3 = Vector3.ONE, node_name: String = "") -> Node3D:
	var inst := scene.instantiate() as Node3D
	if not node_name.is_empty():
		inst.name = node_name
	inst.position = pos
	inst.rotation.y = rot_y
	inst.scale = scale_vec
	PBRMaterials.enhance_imported_materials(inst, 0.35)
	parent.add_child(inst)
	return inst


func _add_accent_light(parent: Node3D, pos: Vector3, col: Color, energy: float = 1.5, light_range: float = 12.0) -> void:
	var light := OmniLight3D.new()
	light.position = pos
	light.light_color = col
	light.light_energy = energy
	light.omni_range = light_range
	light.omni_attenuation = 1.35
	light.shadow_enabled = false
	parent.add_child(light)


func _add_static_box(node_name: String, pos: Vector3, size: Vector3, mat: Material, rot_y: float = 0.0, visual: bool = true, parent: Node3D = null) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_layer = ENV_LAYER
	body.collision_mask = 0
	body.position = pos
	body.rotation.y = rot_y
	(parent if parent != null else _geometry_root).add_child(body)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	if visual and mat != null:
		_add_vis_box(body, Vector3.ZERO, size, mat)
	return body


func _spawn_cover(pos: Vector3, prot: Vector3, ctype: CoverPoint.CoverType) -> CoverPoint:
	var cp := CoverPoint.new()
	cp.position = pos
	cp.protection_dir = prot.normalized()
	cp.cover_type = ctype
	_cover_root.add_child(cp)
	_cover_points.append(cp)
	return cp


func _cover_around_box(center: Vector3, size: Vector3, rot_y: float, ctype: CoverPoint.CoverType, margin: float = 0.85) -> void:
	var basis := Basis(Vector3.UP, rot_y)
	var offsets := [
		[Vector3(0.0, 0.0, size.z * 0.5 + margin), Vector3(0.0, 0.0, -1.0)],
		[Vector3(0.0, 0.0, -size.z * 0.5 - margin), Vector3(0.0, 0.0, 1.0)],
		[Vector3(size.x * 0.5 + margin, 0.0, 0.0), Vector3(-1.0, 0.0, 0.0)],
		[Vector3(-size.x * 0.5 - margin, 0.0, 0.0), Vector3(1.0, 0.0, 0.0)],
	]
	for item in offsets:
		var off: Vector3 = item[0]
		var prot: Vector3 = item[1]
		_spawn_cover(Vector3(center.x, center.y, center.z) + basis * off, basis * prot, ctype)


## Dựng một đoạn tường dọc theo trục X (along_x) hoặc Z, chừa các lỗ cửa.
## mode: 0 = collider + visual, 1 = chỉ collider, 2 = chỉ visual.
func _wall_run(label: String, along_x: bool, fixed: float, a: float, b: float, thick: float, height: float, holes: Array, mat: Material, mode: int = 0) -> void:
	var sorted_holes: Array = holes.duplicate()
	sorted_holes.sort_custom(func(p: Vector2, q: Vector2) -> bool: return p.x < q.x)
	var cursor := a
	var seg_idx := 0
	for h in sorted_holes:
		var hv: Vector2 = h
		var s0 := hv.x - hv.y * 0.5
		if s0 - cursor > 0.02:
			_wall_segment("%s_%d" % [label, seg_idx], along_x, fixed, cursor, s0, thick, height, mat, mode)
			seg_idx += 1
		cursor = hv.x + hv.y * 0.5
		if mode == 0 and height > 2.3:
			# Lintel (visual only) above the doorway.
			var lh := height - 2.2
			var lpos := Vector3(hv.x, 2.2 + lh * 0.5, fixed) if along_x else Vector3(fixed, 2.2 + lh * 0.5, hv.x)
			var lsize := Vector3(hv.y, lh, thick) if along_x else Vector3(thick, lh, hv.y)
			_add_vis_box(_geometry_root, lpos, lsize, mat)
	if b - cursor > 0.02:
		_wall_segment("%s_%d" % [label, seg_idx], along_x, fixed, cursor, b, thick, height, mat, mode)


func _wall_segment(label: String, along_x: bool, fixed: float, s0: float, s1: float, thick: float, height: float, mat: Material, mode: int) -> void:
	var mid := (s0 + s1) * 0.5
	var length := s1 - s0
	var pos := Vector3(mid, height * 0.5, fixed) if along_x else Vector3(fixed, height * 0.5, mid)
	var size := Vector3(length, height, thick) if along_x else Vector3(thick, height, length)
	match mode:
		0:
			_add_static_box(label, pos, size, mat)
		1:
			_add_static_box(label, pos, size, null, 0.0, false)
		2:
			var mi := _add_vis_box(_geometry_root, pos, size, mat)
			mi.name = label
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _inward(side: String) -> Vector3:
	match side:
		"S":
			return Vector3(0, 0, -1)
		"N":
			return Vector3(0, 0, 1)
		"E":
			return Vector3(-1, 0, 0)
	return Vector3(1, 0, 0) # W


func _along(side: String) -> Vector3:
	return Vector3(1, 0, 0) if (side == "S" or side == "N") else Vector3(0, 0, 1)


func _gate_pos(side: String) -> Vector3:
	var cc := _config.camp_center
	match side:
		"S":
			var off := 6.0 if _hw >= 24.0 else -6.0
			return Vector3(cc.x + off, 0.0, cc.z + _hd)
		"N":
			return Vector3(cc.x - 6.0, 0.0, cc.z - _hd)
		"E":
			return Vector3(cc.x + _hw, 0.0, cc.z + maxf(_hd - 10.0, 3.0))
	return Vector3(cc.x - _hw, 0.0, cc.z + maxf(_hd - 10.0, 3.0)) # W


# =================================================================================================
# Frame: gates + insertions + corridors
# =================================================================================================
func _compute_frame() -> void:
	var cc := _config.camp_center
	_hw = _config.camp_size.x * 0.5
	_hd = _config.camp_size.y * 0.5
	_camp_rect = Rect2(cc.x - _hw, cc.z - _hd, _config.camp_size.x, _config.camp_size.y)
	_map_half = _config.map_size * 0.5
	_camp_bounds = AABB(Vector3(cc.x - _hw, 0.0, cc.z - _hd), Vector3(_config.camp_size.x, maxf(_config.tower_height + 1.5, 4.0), _config.camp_size.y))

	var seen := {}
	for side in _config.gate_sides:
		if seen.has(side) or not (side in ["N", "S", "E", "W"]):
			continue
		seen[side] = true
		_gates.append({
			"pos": _gate_pos(side),
			"side": side,
			"width": GATE_W,
			"inward": _inward(side),
			"along": _along(side),
		})

	var ins_seen := {}
	var need := insertion_min_distance() + 2.0
	for side in _config.insertion_sides:
		if ins_seen.has(side) or not (side in ["N", "S", "E", "W"]):
			continue
		ins_seen[side] = true
		var gp := _gate_pos(side)
		var pts: Array[Vector3] = []
		var names: Array[String] = []
		# Insertions stay outside the initial detection range of every camp feature (P1a.3): at least
		# vision_max * vision_mult + margin from the fence rectangle (towers/gates/patrols all lie inside it).
		match side:
			"S":
				var z := clampf(maxf(_map_half.y - 6.0, _camp_rect.end.y + need), 0.0, _map_half.y - 3.0)
				pts = [Vector3(gp.x - 12.0, 0.0, z), Vector3(gp.x + 6.0, 0.0, z)]
				names = ["S1", "S2"]
			"N":
				var zn := -clampf(maxf(_map_half.y - 6.0, -_camp_rect.position.y + need), 0.0, _map_half.y - 3.0)
				pts = [Vector3(gp.x - 8.0, 0.0, zn)]
				names = ["N1"]
			"E":
				pts = [_scan_insertion(Vector3(_map_half.x - 6.0, 0.0, gp.z + 8.0), need)]
				names = ["E1"]
			"W":
				pts = [_scan_insertion(Vector3(-(_map_half.x - 6.0), 0.0, gp.z + 8.0), need)]
				names = ["W1"]
		for i in pts.size():
			_insertions.append({"pos": pts[i], "yaw": 0.0, "name": names[i]})

	# yaw của insertion: hướng về cổng gần nhất (hoặc tâm trại).
	for ins in _insertions:
		var p: Vector3 = ins["pos"]
		var target := cc
		var best := INF
		for g in _gates:
			var gp2: Vector3 = g["pos"]
			var d := p.distance_to(gp2)
			if d < best:
				best = d
				target = gp2
		ins["yaw"] = _yaw_for(target - p)

	# Hành lang phải trống: insertion -> cổng gần nhất (ngoài), cổng (trong) -> tâm trại.
	for ins in _insertions:
		var p: Vector3 = ins["pos"]
		var best_g: Dictionary = {}
		var best_d := INF
		for g in _gates:
			var gp3: Vector3 = g["pos"]
			var d2 := p.distance_to(gp3)
			if d2 < best_d:
				best_d = d2
				best_g = g
		if not best_g.is_empty():
			var out_pt: Vector3 = (best_g["pos"] as Vector3) - (best_g["inward"] as Vector3) * 1.0
			_corridors.append(PackedVector2Array([Vector2(p.x, p.z), Vector2(out_pt.x, out_pt.z)]))
	for g in _gates:
		var in_pt: Vector3 = (g["pos"] as Vector3) + (g["inward"] as Vector3) * 0.5
		_corridors.append(PackedVector2Array([Vector2(in_pt.x, in_pt.z), Vector2(cc.x, cc.z)]))


## Minimum distance (m) between a SWAT insertion and any camp feature: nobody may see the squad at spawn.
func insertion_min_distance() -> float:
	return INSERTION_VISION_MAX * _config.get_vision_multiplier() + INSERTION_MARGIN


func _dist_to_camp_rect(p: Vector3) -> float:
	var dx := maxf(maxf(_camp_rect.position.x - p.x, p.x - _camp_rect.end.x), 0.0)
	var dz := maxf(maxf(_camp_rect.position.y - p.z, p.z - _camp_rect.end.y), 0.0)
	return sqrt(dx * dx + dz * dz)


## Slide an E/W insertion along the map edge (towards +Z) until it is far enough from the camp and off the hill.
func _scan_insertion(start: Vector3, need: float) -> Vector3:
	var hill := _hill_geometry()
	var q := start
	for _i in 120:
		var on_hill := false
		if not hill.is_empty():
			var bh: float = hill["base_half"]
			var hc: Vector2 = hill["center"]
			on_hill = Rect2(hc.x - bh, hc.y - bh, bh * 2.0, bh * 2.0).grow(3.0).has_point(Vector2(q.x, q.z))
		if _dist_to_camp_rect(q) >= need and not on_hill:
			return q
		if q.z + 2.0 > _map_half.y - 3.0:
			break
		q.z += 2.0
	push_warning("EnemyCamp: insertion at %s is closer than %.1f m to the camp (map too small, enlarge map_size)" % [q, need])
	return q


func _hill_geometry() -> Dictionary:
	var hh := _config.hill_height
	if hh <= 0.1:
		return {}
	var top_half := 4.0
	var base_half := top_half + hh / tan(deg_to_rad(HILL_SLOPE_DEG))
	var corner := Vector2(_camp_rect.end.x, _camp_rect.end.y) # góc Đông-Nam
	var c := corner + Vector2(0.42, 0.91).normalized() * _config.hill_distance
	c.x = minf(c.x, _map_half.x - base_half - 2.0)
	c.y = minf(c.y, _map_half.y - base_half - 3.0)
	return {"center": c, "base_half": base_half, "top_half": top_half}


func _yaw_for(dir: Vector3) -> float:
	# Bot forward = -Z; rotation.y = atan2(-dx, -dz) makes it face `dir`.
	return atan2(-dir.x, -dir.z)


# =================================================================================================
# Ground
# =================================================================================================
func _build_ground() -> void:
	var mw := _config.map_size.x
	var md := _config.map_size.y
	_add_static_box("Ground", Vector3(0.0, -0.25, 0.0), Vector3(mw, 0.5, md), _mat_ground)
	# Sân trại: lớp sỏi (chỉ visual)
	var cc := _config.camp_center
	var slab := _add_vis_box(_geometry_root, Vector3(cc.x, 0.015, cc.z), Vector3(_config.camp_size.x, 0.03, _config.camp_size.y), _mat_gravel)
	slab.name = "YardGravel"
	# Tường biên vô hình
	var t := 1.0
	var h := 4.0
	_add_static_box("BoundN", Vector3(0.0, h * 0.5, -_map_half.y - t * 0.5), Vector3(mw + 2.0 * t, h, t), null, 0.0, false)
	_add_static_box("BoundS", Vector3(0.0, h * 0.5, _map_half.y + t * 0.5), Vector3(mw + 2.0 * t, h, t), null, 0.0, false)
	_add_static_box("BoundW", Vector3(-_map_half.x - t * 0.5, h * 0.5, 0.0), Vector3(t, h, md), null, 0.0, false)
	_add_static_box("BoundE", Vector3(_map_half.x + t * 0.5, h * 0.5, 0.0), Vector3(t, h, md), null, 0.0, false)
	# Backdrop cây ngoài biên (visual)
	var ring := int((mw + md) / 3.2)
	for i in ring:
		var f := float(i) / float(ring)
		var perim := 2.0 * (mw + md)
		var d := f * perim
		var p := Vector2.ZERO
		if d < mw:
			p = Vector2(-_map_half.x + d, -_map_half.y - 3.0)
		elif d < mw + md:
			p = Vector2(_map_half.x + 3.0, -_map_half.y + (d - mw))
		elif d < 2.0 * mw + md:
			p = Vector2(_map_half.x - (d - mw - md), _map_half.y + 3.0)
		else:
			p = Vector2(-_map_half.x - 3.0, _map_half.y - (d - 2.0 * mw - md))
		p += Vector2(_rng.randf_range(-1.2, 1.2), _rng.randf_range(-1.2, 1.2))
		var s := _rng.randf_range(1.0, 1.7)
		var tr := MeshInstance3D.new()
		tr.mesh = _trunk_mesh
		tr.material_override = _mat_bark
		tr.position = Vector3(p.x, 1.6 * s, p.y)
		tr.scale = Vector3(s, s, s)
		_geometry_root.add_child(tr)
		var cn := MeshInstance3D.new()
		cn.mesh = _canopy_mesh
		cn.material_override = _mat_leaf
		cn.position = Vector3(p.x, 3.8 * s, p.y)
		cn.scale = Vector3(s, s * 1.3, s)
		_geometry_root.add_child(cn)


# =================================================================================================
# Fence + gates
# =================================================================================================
func _build_fence() -> void:
	var cc := _config.camp_center
	var chain := _config.fence_type == "chainlink"
	var fh := _config.fence_height
	var thick := 0.4
	var col_h := 1.1 if chain else fh
	var col_t := 0.2 if chain else thick
	var gate_by_side := {}
	for g in _gates:
		gate_by_side[g["side"]] = g
	var sides := {
		"N": {"ax": true, "fixed": cc.z - _hd, "a": cc.x - _hw - col_t * 0.5, "b": cc.x + _hw + col_t * 0.5},
		"S": {"ax": true, "fixed": cc.z + _hd, "a": cc.x - _hw - col_t * 0.5, "b": cc.x + _hw + col_t * 0.5},
		"W": {"ax": false, "fixed": cc.x - _hw, "a": cc.z - _hd, "b": cc.z + _hd},
		"E": {"ax": false, "fixed": cc.x + _hw, "a": cc.z - _hd, "b": cc.z + _hd},
	}
	for side in ["N", "S", "W", "E"]:
		var sd: Dictionary = sides[side]
		var along_x: bool = sd["ax"]
		var holes: Array = []
		if gate_by_side.has(side):
			var gp: Vector3 = (gate_by_side[side] as Dictionary)["pos"]
			holes.append(Vector2(gp.x if along_x else gp.z, GATE_W))
		var label := "Fence%s" % side
		var outward := -_inward(side)
		var post_yaw := atan2(-outward.x, -outward.z)
		var fh_scale := fh / 2.2
		if chain:
			_wall_run(label, along_x, sd["fixed"], sd["a"], sd["b"], col_t, col_h, holes, null, 1)
			_wall_run(label + "Mesh", along_x, sd["fixed"], sd["a"], sd["b"], 0.04, fh, holes, _mat_mesh, 2)
			# posts every ~3m
			var span: float = float(sd["b"]) - float(sd["a"])
			var count := int(span / 3.0)
			for i in range(count + 1):
				var c: float = float(sd["a"]) + float(i) * span / float(maxi(count, 1))
				if not holes.is_empty() and absf(c - (holes[0] as Vector2).x) < GATE_W * 0.5 - 0.05:
					continue
				var ppos := Vector3(c, 0.0, sd["fixed"]) if along_x else Vector3(sd["fixed"], 0.0, c)
				_spawn_glb(GLB_CHAIN_POST, _geometry_root, ppos, post_yaw, Vector3(1.0, fh_scale, 1.0), "%s_Post_%d" % [label, i])
			for i in range(count):
				var wc: float = float(sd["a"]) + (float(i) + 0.5) * span / float(maxi(count, 1))
				if not holes.is_empty() and absf(wc - (holes[0] as Vector2).x) < GATE_W * 0.5 + 1.6:
					continue
				var wbase := Vector3(wc, fh + 0.02, sd["fixed"]) if along_x else Vector3(sd["fixed"], fh + 0.02, wc)
				var wrot := 0.0 if along_x else PI * 0.5
				_spawn_glb(GLB_CONCERTINA_WIRE, _geometry_root, wbase + outward * 0.22, wrot, Vector3(span / float(maxi(count, 1)) / 4.0, 1.0, 1.0))
		else:
			_wall_run(label, along_x, sd["fixed"], sd["a"], sd["b"], col_t, col_h, holes, _mat_wall, 0)
			_wall_run(label + "Cap", along_x, sd["fixed"], sd["a"], sd["b"], col_t + 0.16, 0.14, holes, _mat_metal, 2)
			var span_w: float = float(sd["b"]) - float(sd["a"])
			var count_w := int(span_w / 4.0)
			for i in range(count_w + 1):
				var cw: float = float(sd["a"]) + float(i) * span_w / float(maxi(count_w, 1))
				if not holes.is_empty() and absf(cw - (holes[0] as Vector2).x) < GATE_W * 0.5 + 0.35:
					continue
				var wpos := Vector3(cw, 0.0, sd["fixed"]) if along_x else Vector3(sd["fixed"], 0.0, cw)
				_spawn_glb(GLB_FENCE_PILLAR, _geometry_root, wpos, post_yaw, Vector3(1.0, fh_scale, 1.0), "%s_Pillar_%d" % [label, i])
			for i in range(count_w):
				var ww: float = float(sd["a"]) + (float(i) + 0.5) * span_w / float(maxi(count_w, 1))
				if not holes.is_empty() and absf(ww - (holes[0] as Vector2).x) < GATE_W * 0.5 + 1.8:
					continue
				var wbase2 := Vector3(ww, fh + 0.14, sd["fixed"]) if along_x else Vector3(sd["fixed"], fh + 0.14, ww)
				var wrot2 := 0.0 if along_x else PI * 0.5
				_spawn_glb(GLB_CONCERTINA_WIRE, _geometry_root, wbase2, wrot2, Vector3(span_w / float(maxi(count_w, 1)) / 4.0, 1.0, 1.0))
	# Raise cap visuals (they were created at y = 0.07): move all "...Cap_*" nodes to fence top.
	if not chain:
		for child in _geometry_root.get_children():
			if child is MeshInstance3D and String(child.name).begins_with("Fence") and String(child.name).contains("Cap"):
				(child as MeshInstance3D).position.y = fh + 0.07

	# Cover tại góc ngoài: HIGH
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var corner := Vector3(cc.x + sx * _hw, 0.0, cc.z + sz * _hd)
			var out := Vector3(sx, 0.0, sz).normalized()
			_spawn_cover(corner + out * 1.1, -out, CoverPoint.CoverType.HIGH)

	for g in _gates:
		_build_gate(g)


func _build_gate(g: Dictionary) -> void:
	var gp: Vector3 = g["pos"]
	var inward: Vector3 = g["inward"]
	var along: Vector3 = g["along"]
	var outward := -inward
	var gate_yaw := atan2(-inward.x, -inward.z)
	# Cổng chào + barie nâng hạ (Blender GLB)
	_spawn_glb(GLB_GATE_ARCH, _geometry_root, gp, gate_yaw, Vector3.ONE, "GateArch_%s" % g["side"])
	_add_accent_light(_geometry_root, gp + Vector3(0.0, 3.2, 0.0), Color(1.0, 0.84, 0.58), 1.4, 11.0)
	# Ụ bê tông Jersey Barrier xếp thành chốt kiểm soát zic-zac (chicane) hợp lý trước cổng
	for jb in [
		{"pos": gp + outward * 3.0 - along * 1.1, "yaw": gate_yaw},
		{"pos": gp + outward * 6.0 + along * 1.1, "yaw": gate_yaw},
		{"pos": gp + outward * 4.5 - along * 2.7, "yaw": gate_yaw + PI * 0.5},
		{"pos": gp + outward * 4.5 + along * 2.7, "yaw": gate_yaw + PI * 0.5},
	]:
		var bpos: Vector3 = jb["pos"]
		var byaw: float = jb["yaw"]
		var bsize := Vector3(2.6, 0.9, 0.65)
		var bbody := _add_static_box("JerseyBarrier", Vector3(bpos.x, bsize.y * 0.5, bpos.z), bsize, null, byaw, false)
		_spawn_glb(GLB_JERSEY_BARRIER, bbody, Vector3(0.0, -bsize.y * 0.5, 0.0))
		_cover_around_box(Vector3(bpos.x, 0.0, bpos.z), bsize, byaw, CoverPoint.CoverType.LOW)
	# Chòi gác 2x2x2.4 cạnh cổng (phía trong hàng rào): giữ collider hộp, thay visual bằng GLB + mái tách rời
	var hut_c := gp + along * 3.8 + inward * 1.5
	hut_c.y = 1.2
	_add_static_box("GateHut", hut_c, Vector3(2.0, 2.4, 2.0), null, 0.0, false)
	var hut_base := Vector3(hut_c.x, 0.0, hut_c.z)
	_spawn_glb(GLB_GATE_HUT, _geometry_root, hut_base, gate_yaw, Vector3.ONE, "GateHutVisual_%s" % g["side"])
	_spawn_glb(GLB_GATE_HUT_ROOF, _roof_root, hut_base, gate_yaw, Vector3.ONE, "GateHutRoof_%s" % g["side"])
	_solid_rects.append(Rect2(hut_c.x - 1.0, hut_c.z - 1.0, 2.0, 2.0))
	_cover_around_box(Vector3(hut_c.x, 0.0, hut_c.z), Vector3(2.0, 2.4, 2.0), 0.0, CoverPoint.CoverType.HIGH)
	# Cover LOW hai bên cổng, trong & ngoài
	for s in [-1.0, 1.0]:
		var lat: Vector3 = along * (s * 2.9)
		_spawn_cover(gp + outward * 1.0 + lat, inward, CoverPoint.CoverType.LOW)
		_spawn_cover(gp + inward * 1.0 + lat, outward, CoverPoint.CoverType.LOW)


# =================================================================================================
# Towers
# =================================================================================================
func _build_towers() -> void:
	var cc := _config.camp_center
	var corners := [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)] # SE, SW, NE, NW
	var h := _config.tower_height
	for i in range(clampi(_config.tower_count, 0, 4)):
		var c: Vector2 = corners[i]
		var px := cc.x + c.x * (_hw - 2.7)
		var pz := cc.z + c.y * (_hd - 2.7)
		# Collider-only platform & rails to preserve exact NavMesh and ballistics
		var t_plat := _add_static_box("TowerPlatform%d" % i, Vector3(px, h * 0.5, pz), Vector3(TOWER_SIZE, h, TOWER_SIZE), null, 0.0, false)
		var t_rail_o := _add_static_box("TowerRailOut%d" % i, Vector3(px + c.x * 1.45, h + 0.5, pz), Vector3(0.1, 1.0, TOWER_SIZE), null, 0.0, false)
		var t_rail_a := _add_static_box("TowerRailA%d" % i, Vector3(px, h + 0.5, pz + 1.45), Vector3(TOWER_SIZE, 1.0, 0.1), null, 0.0, false)
		var t_rail_b := _add_static_box("TowerRailB%d" % i, Vector3(px, h + 0.5, pz - 1.45), Vector3(TOWER_SIZE, 1.0, 0.1), null, 0.0, false)
		# Blender Watchtower visuals (open -X side rotated to face camp interior / ramp)
		var tower_yaw := 0.0 if c.x > 0.0 else PI
		var vis_legs := _spawn_glb(GLB_TOWER_LEGS, _geometry_root, Vector3(px, 0.0, pz), tower_yaw, Vector3(1.0, h / 3.5, 1.0), "TowerLegs_%d" % i)
		var vis_top := _spawn_glb(GLB_TOWER_TOP, _geometry_root, Vector3(px, h, pz), tower_yaw, Vector3.ONE, "TowerTop_%d" % i)
		var vis_roof := _spawn_glb(GLB_TOWER_ROOF, _roof_root, Vector3(px, h, pz), tower_yaw, Vector3.ONE, "TowerRoof_%d" % i)
		_add_accent_light(_roof_root, Vector3(px + c.x * 2.1, h + 2.5, pz), Color(1.0, 0.88, 0.65), 1.8, 15.0)
		# Ramp ≤ 35°: đi dọc hàng rào, từ giữa trại lên sàn
		var ang := deg_to_rad(RAMP_DEG)
		var run := h / tan(ang)
		var asc := c.x # hướng đi lên (về phía sàn) dọc trục X
		var pie := px - asc * (TOWER_SIZE * 0.5) # mép trong của sàn
		var mid_x := pie - asc * run * 0.5
		var thick := 0.3
		var ramp_w := 2.4
		var cx := mid_x + asc * sin(ang) * thick * 0.5
		var cy := h * 0.5 - cos(ang) * thick * 0.5
		var hyp := sqrt(run * run + h * h) + 0.2
		var ramp := _add_static_box("TowerRamp%d" % i, Vector3(cx, cy, pz), Vector3(hyp, thick, ramp_w), null, 0.0, false)
		ramp.rotation.z = asc * ang
		var vis_stairs := _spawn_glb(GLB_TOWER_STAIRS, _geometry_root, Vector3(px, 0.0, pz), tower_yaw, Vector3(1.0, h / 3.5, 1.0), "TowerStairs_%d" % i)
		var bottom_x := pie - asc * run
		_solid_rects.append(Rect2(minf(px + asc * 1.5, bottom_x) - 0.5, pz - ramp_w * 0.5, absf(px + asc * 1.5 - bottom_x) + 1.0, ramp_w))
		# HIGH cover trên sàn, hướng ra ngoài
		var cp_a := _spawn_cover(Vector3(px + c.x * 0.75, h, pz), Vector3(c.x, 0, 0), CoverPoint.CoverType.HIGH)
		var cp_b := _spawn_cover(Vector3(px, h, pz + c.y * 0.75), Vector3(0, 0, c.y), CoverPoint.CoverType.HIGH)
		_tower_defs.append({
			"top": Vector3(px, h, pz),
			"outward": Vector3(c.x, 0, c.y).normalized(),
			"destroyed": false,
			"colliders": [t_plat, t_rail_o, t_rail_a, t_rail_b, ramp],
			"legs": vis_legs,
			"top_glb": vis_top,
			"roof_glb": vis_roof,
			"stairs_glb": vis_stairs,
			"covers": [cp_a, cp_b],
		})


## Burns and collapses any watchtower within `radius` (flat XZ) of `blast_pos` so it cannot be reused.
func destroy_tower_at(blast_pos: Vector3, radius: float, thrower: Node = null) -> bool:
	var any := false
	for td in _tower_defs:
		if bool(td.get("destroyed", false)):
			continue
		var top: Vector3 = td["top"]
		if Vector2(blast_pos.x - top.x, blast_pos.z - top.z).length() > radius:
			continue
		td["destroyed"] = true
		any = true
		for col in td.get("colliders", []):
			if is_instance_valid(col):
				(col as StaticBody3D).collision_layer = 0
				(col as Node).queue_free()
		for cp in td.get("covers", []):
			if is_instance_valid(cp):
				_cover_points.erase(cp)
				(cp as Node).queue_free()
		var legs = td.get("legs")
		var top_glb = td.get("top_glb")
		var roof_glb = td.get("roof_glb")
		var stairs_glb = td.get("stairs_glb")
		if is_instance_valid(stairs_glb):
			(stairs_glb as Node3D).visible = false
		if _geometry_root != null:
			ImpactVFX.spawn(_geometry_root, top, Vector3.UP, ImpactVFX.Kind.EXPLOSION)
			ImpactVFX.spawn(_geometry_root, Vector3(top.x, 0.5, top.z), Vector3.UP, ImpactVFX.Kind.EXPLOSION)
		var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		if is_instance_valid(legs):
			tw.tween_property(legs, "scale:y", 0.18, 0.55)
		if is_instance_valid(top_glb):
			tw.tween_property(top_glb, "position:y", 0.35, 0.55)
			tw.tween_property(top_glb, "rotation_degrees", Vector3(68.0, (top_glb as Node3D).rotation_degrees.y, 24.0), 0.55)
		if is_instance_valid(roof_glb):
			tw.tween_property(roof_glb, "position:y", 0.45, 0.60)
			tw.tween_property(roof_glb, "rotation_degrees", Vector3(-55.0, (roof_glb as Node3D).rotation_degrees.y, 35.0), 0.60)
		_spawn_tower_fire(Vector3(top.x, 0.4, top.z))
		for bot in get_tree().get_nodes_in_group("squad_bots"):
			if not is_instance_valid(bot) or not bot.has_method("is_alive") or not bot.is_alive():
				continue
			var bp: Vector3 = (bot as Node3D).global_position
			if bp.y >= top.y - 1.2 and Vector2(bp.x - top.x, bp.z - top.z).length() <= 3.2:
				if bot.has_method("take_explosive_damage"):
					bot.take_explosive_damage(140.0, top, thrower)
	return any


func _spawn_tower_fire(pos: Vector3) -> void:
	if _geometry_root == null:
		return
	var fx := Node3D.new()
	fx.position = pos
	_geometry_root.add_child(fx)
	var fire := CPUParticles3D.new()
	fire.amount = 24
	fire.lifetime = 1.1
	fire.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	fire.emission_sphere_radius = 1.1
	fire.direction = Vector3.UP
	fire.spread = 22.0
	fire.initial_velocity_min = 1.8
	fire.initial_velocity_max = 3.6
	fire.gravity = Vector3(0.0, 1.5, 0.0)
	fire.scale_amount_min = 0.45
	fire.scale_amount_max = 0.9
	fire.color = Color(1.0, 0.45, 0.1, 0.9)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.7, 0.7)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	quad.material = mat
	fire.mesh = quad
	fx.add_child(fire)
	var smoke := CPUParticles3D.new()
	smoke.amount = 20
	smoke.lifetime = 2.6
	smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	smoke.emission_sphere_radius = 1.2
	smoke.direction = Vector3.UP
	smoke.spread = 18.0
	smoke.initial_velocity_min = 1.4
	smoke.initial_velocity_max = 2.6
	smoke.gravity = Vector3(0.0, 0.8, 0.0)
	smoke.scale_amount_min = 0.9
	smoke.scale_amount_max = 1.9
	smoke.color = Color(0.14, 0.14, 0.15, 0.65)
	var squad := QuadMesh.new()
	squad.size = Vector2(1.1, 1.1)
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.vertex_color_use_as_albedo = true
	squad.material = smat
	smoke.mesh = squad
	fx.add_child(smoke)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.48, 0.15)
	light.light_energy = 2.6
	light.omni_range = 14.0
	light.position = Vector3(0.0, 1.6, 0.0)
	fx.add_child(light)


# =================================================================================================
# Buildings (barracks + HQ)
# =================================================================================================
func _building_slot(idx: int) -> Vector3:
	var cc := _config.camp_center
	var u := _hw - 9.0
	var row1 := cc.z - _hd + 12.0
	var row2 := cc.z + _hd - 17.0
	match idx:
		0:
			return Vector3(cc.x - u, 0.0, row1)
		1:
			return Vector3(cc.x + u, 0.0, row1)
		2:
			return Vector3(cc.x - u, 0.0, row2)
	return Vector3(cc.x + u, 0.0, row2)


func _build_buildings() -> void:
	if _config.has_hq:
		var cc := _config.camp_center
		_build_hq(Vector3(cc.x, 0.0, cc.z - _hd + 12.0))
		# Sân trước HQ: bao cát LOW
		var front_z := cc.z - _hd + 12.0 + HQ_SIZE.y * 0.5 + 2.5
		for sx in [-5.0, 5.0]:
			_sandbag_wall(Vector3(cc.x + sx, 0.0, front_z), false)
	_barrack_total = clampi(_config.barrack_count, 0, 4)
	for i in range(_barrack_total):
		_build_barrack(i, _building_slot(i))


func _sandbag_wall(pos: Vector3, along_z: bool) -> void:
	var size := Vector3(3.0, 0.9, 0.8)
	var rot := PI * 0.5 if along_z else 0.0
	var body := _add_static_box("SandbagWall", Vector3(pos.x, size.y * 0.5, pos.z), size, null, rot, false)
	_spawn_glb(GLB_SANDBAG, body, Vector3(0.0, -size.y * 0.5, 0.0))
	var fp := Rect2(pos.x - size.x * 0.5, pos.z - size.z * 0.5, size.x, size.z) if not along_z else Rect2(pos.x - size.z * 0.5, pos.z - size.x * 0.5, size.z, size.x)
	_solid_rects.append(fp)
	_cover_around_box(Vector3(pos.x, 0.0, pos.z), size, rot, CoverPoint.CoverType.LOW)


func _add_door(pos: Vector3, normal: Vector3) -> int:
	_door_list.append({"pos": pos, "normal": normal})
	_spawn_glb(GLB_DOOR_FRAME, _geometry_root, pos, atan2(-normal.x, -normal.z))
	# HIGH cover bên khung cửa (trong & ngoài)
	var lateral := Vector3(-normal.z, 0.0, normal.x)
	for s in [-1.0, 1.0]:
		for l in [-1.0, 1.0]:
			var p: Vector3 = pos + normal * (s * 0.9) + lateral * (l * (DOOR_W * 0.5 + 0.6))
			_spawn_cover(p, -normal * s, CoverPoint.CoverType.HIGH)
	return _door_list.size() - 1


func _spawn_doors() -> void:
	_doors.clear()
	for i in _door_list.size():
		var d: Dictionary = _door_list[i]
		var door := Door.new()
		_doors_root.add_child(door)
		door.setup(i, d["pos"] as Vector3, d["normal"] as Vector3, false)
		_doors.append(door)


func _door_points(door_idx: int) -> Array[Vector3]:
	var d: Dictionary = _door_list[door_idx]
	var pos: Vector3 = d["pos"]
	var normal: Vector3 = d["normal"]
	return [pos + normal * 0.8, pos - normal * 0.8]


func _register_room(room_id: String, building_id: String, kind: String, rect: Rect2, door_idxs: Array) -> void:
	var entries := PackedVector3Array()
	for di in door_idxs:
		for p in _door_points(int(di)):
			entries.append(p)
	var rv := RoomVolume.new()
	_rooms_root.add_child(rv)
	rv.setup(room_id, building_id, AABB(Vector3(rect.position.x, 0.0, rect.position.y), Vector3(rect.size.x, BUILDING_H, rect.size.y)), entries)
	_rooms.append(rv)
	_room_info[room_id] = {"rect": rect, "building": building_id, "kind": kind, "doors": door_idxs}


func _build_barrack(idx: int, center: Vector3) -> void:
	var bid := "B%d" % idx
	var x0 := center.x - BARRACK_SIZE.x * 0.5
	var x1 := center.x + BARRACK_SIZE.x * 0.5
	var z0 := center.z - BARRACK_SIZE.y * 0.5
	var z1 := center.z + BARRACK_SIZE.y * 0.5
	var end_east := center.x < _config.camp_center.x # cửa đầu quay về phía tâm trại
	var far_cx := (x0 + center.x) * 0.5 if end_east else (center.x + x1) * 0.5
	var t := WALL_T
	_wall_run(bid + "N", true, z0, x0 - t * 0.5, x1 + t * 0.5, t, BUILDING_H, [], _mat_barrack)
	_wall_run(bid + "S", true, z1, x0 - t * 0.5, x1 + t * 0.5, t, BUILDING_H, [Vector2(far_cx, DOOR_W)], _mat_barrack)
	_wall_run(bid + "W", false, x0, z0, z1, t, BUILDING_H, [] if end_east else [Vector2(center.z, DOOR_W)], _mat_barrack)
	_wall_run(bid + "E", false, x1, z0, z1, t, BUILDING_H, [Vector2(center.z, DOOR_W)] if end_east else [], _mat_barrack)
	_wall_run(bid + "P", false, center.x, z0, z1, PART_T, BUILDING_H, [Vector2(center.z, DOOR_W)], _mat_barrack)

	var end_door := _add_door(Vector3(x1 if end_east else x0, 0.0, center.z), Vector3(1, 0, 0) if end_east else Vector3(-1, 0, 0))
	var side_door := _add_door(Vector3(far_cx, 0.0, z1), Vector3(0, 0, 1))
	var part_door := _add_door(Vector3(center.x, 0.0, center.z), Vector3(1, 0, 0))

	var west_rect := Rect2(x0, z0, center.x - x0, BARRACK_SIZE.y)
	var east_rect := Rect2(center.x, z0, x1 - center.x, BARRACK_SIZE.y)
	var west_id := bid + "_R0"
	var east_id := bid + "_R1"
	# Cửa đầu thuộc phòng sát đầu đó, cửa hông thuộc phòng còn lại; vách ngăn thuộc cả hai.
	_register_room(west_id, bid, "barrack", west_rect, [part_door, side_door] if end_east else [part_door, end_door])
	_register_room(east_id, bid, "barrack", east_rect, [part_door, end_door] if end_east else [part_door, side_door])
	_barrack_room_ids.append(west_id)
	_barrack_room_ids.append(east_id)

	# Giường 0.5m: 3 giường dọc vách bắc mỗi phòng
	for rid in [west_id, east_id]:
		var rr: Rect2 = _room_info[rid]["rect"]
		var cx := rr.get_center().x
		for k in [-1, 0, 1]:
			var bx: float = cx + float(k) * 1.7
			var bz := z0 + 0.15 + 1.0
			var bed := _add_static_box("Bed", Vector3(bx, 0.25, bz), Vector3(0.9, 0.5, 2.0), null, 0.0, false)
			_spawn_glb(GLB_BARRACK_BED, bed, Vector3(0.0, -0.25, 0.0), PI)
			_beds.append({"room": rid, "rect": Rect2(bx - 0.45, bz - 1.0, 0.9, 2.0)})

	# Cửa sổ trang trí trên tường bắc & mặt tường nam không có cửa
	for wx in [center.x - 3.0, center.x + 3.0]:
		_spawn_glb(GLB_WALL_WINDOW, _geometry_root, Vector3(wx, 1.65, z0), 0.0)
	var solid_south_x := (center.x + x1) * 0.5 if end_east else (x0 + center.x) * 0.5
	_spawn_glb(GLB_WALL_WINDOW, _geometry_root, Vector3(solid_south_x, 1.65, z1), 0.0)

	_spawn_glb(GLB_BARRACK_ROOF, _roof_root, Vector3(center.x, BUILDING_H, center.z), 0.0, Vector3.ONE, "%s_Roof" % bid)
	_solid_rects.append(Rect2(x0 - 0.2, z0 - 0.2, BARRACK_SIZE.x + 0.4, BARRACK_SIZE.y + 0.4))
	_building_centers.append(center)


func _build_hq(center: Vector3) -> void:
	var bid := "HQ"
	var x0 := center.x - HQ_SIZE.x * 0.5
	var x1 := center.x + HQ_SIZE.x * 0.5
	var z0 := center.z - HQ_SIZE.y * 0.5
	var z1 := center.z + HQ_SIZE.y * 0.5
	var zn := center.z - HALL_W * 0.5 # vách hành lang phía bắc
	var zs := center.z + HALL_W * 0.5
	var dx := HQ_SIZE.x * 0.25 # tâm hai phòng mỗi bên
	var t := WALL_T
	_wall_run("HQN", true, z0, x0 - t * 0.5, x1 + t * 0.5, t, BUILDING_H, [], _mat_hq)
	_wall_run("HQS", true, z1, x0 - t * 0.5, x1 + t * 0.5, t, BUILDING_H, [], _mat_hq)
	_wall_run("HQW", false, x0, z0, z1, t, BUILDING_H, [Vector2(center.z, DOOR_W)], _mat_hq)
	_wall_run("HQE", false, x1, z0, z1, t, BUILDING_H, [Vector2(center.z, DOOR_W)], _mat_hq)
	_wall_run("HQHallN", true, zn, x0, x1, PART_T, BUILDING_H, [Vector2(center.x - dx, DOOR_W), Vector2(center.x + dx, DOOR_W)], _mat_hq)
	_wall_run("HQHallS", true, zs, x0, x1, PART_T, BUILDING_H, [Vector2(center.x - dx, DOOR_W), Vector2(center.x + dx, DOOR_W)], _mat_hq)
	_wall_run("HQPartN", false, center.x, z0, zn, PART_T, BUILDING_H, [], _mat_hq)
	_wall_run("HQPartS", false, center.x, zs, z1, PART_T, BUILDING_H, [], _mat_hq)

	var d_w := _add_door(Vector3(x0, 0.0, center.z), Vector3(-1, 0, 0))
	var d_e := _add_door(Vector3(x1, 0.0, center.z), Vector3(1, 0, 0))
	var d_nw := _add_door(Vector3(center.x - dx, 0.0, zn), Vector3(0, 0, 1))
	var d_ne := _add_door(Vector3(center.x + dx, 0.0, zn), Vector3(0, 0, 1))
	var d_sw := _add_door(Vector3(center.x - dx, 0.0, zs), Vector3(0, 0, 1))
	var d_se := _add_door(Vector3(center.x + dx, 0.0, zs), Vector3(0, 0, 1))

	_register_room("HQ_R0", bid, "hq", Rect2(x0, z0, center.x - x0, zn - z0), [d_nw])
	_register_room("HQ_R1", bid, "hq", Rect2(center.x, z0, x1 - center.x, zn - z0), [d_ne])
	_register_room("HQ_R2", bid, "hq", Rect2(x0, zs, center.x - x0, z1 - zs), [d_sw])
	_register_room("HQ_R3", bid, "hq", Rect2(center.x, zs, x1 - center.x, z1 - zs), [d_se])
	_register_room("HQ_HALL", bid, "hall", Rect2(x0, zn, HQ_SIZE.x, HALL_W), [d_w, d_e, d_nw, d_ne, d_sw, d_se])
	for rid in ["HQ_R0", "HQ_R1", "HQ_R2", "HQ_R3"]:
		_hq_room_ids.append(rid)

	# Bàn làm việc trong mỗi phòng (collider thấp)
	for rid in _hq_room_ids:
		var rr: Rect2 = _room_info[rid]["rect"]
		var north_side := rid in ["HQ_R0", "HQ_R1"]
		var back_z := rr.position.y + 0.9 if north_side else rr.end.y - 0.9
		var desk := _add_static_box("Desk", Vector3(rr.get_center().x, 0.4, back_z), Vector3(1.8, 0.8, 0.7), null, 0.0, false)
		_spawn_glb(GLB_HQ_DESK, desk, Vector3(0.0, -0.4, 0.0), 0.0 if north_side else PI)
		_beds.append({"room": rid, "rect": Rect2(rr.get_center().x - 0.9, back_z - 0.35, 1.8, 0.7)})
		desk.name = "Desk"

	# Cửa sổ trang trí mặt bắc & nam HQ
	for wz in [z0, z1]:
		for wx in [center.x - 4.0, center.x + 4.0]:
			_spawn_glb(GLB_WALL_WINDOW, _geometry_root, Vector3(wx, 1.65, wz), 0.0)

	_spawn_glb(GLB_HQ_ROOF, _roof_root, Vector3(center.x, BUILDING_H, center.z), 0.0, Vector3.ONE, "HQ_Roof")
	_solid_rects.append(Rect2(x0 - 0.2, z0 - 0.2, HQ_SIZE.x + 0.4, HQ_SIZE.y + 0.4))
	_building_centers.append(center)


# =================================================================================================
# Yard props (kho đạn / bãi xe / thùng phuy / bao cát)
# =================================================================================================
func _corridor_blocked(rect: Rect2, half_width: float) -> bool:
	var r := rect.grow(half_width)
	for seg in _corridors:
		var a := seg[0]
		var b := seg[1]
		var steps := int(a.distance_to(b) / 0.5) + 1
		for i in range(steps + 1):
			var p := a.lerp(b, float(i) / float(steps))
			if r.has_point(p):
				return true
	return false


func _rect_free_in_yard(rect: Rect2) -> bool:
	if not _camp_rect.grow(-3.5).encloses(rect):
		return false
	var grown := rect.grow(AGENT_GAP)
	for s in _solid_rects:
		if grown.intersects(s):
			return false
	return not _corridor_blocked(rect, 1.5)


func _build_yard_props() -> void:
	var cc := _config.camp_center
	var f := (_config.camp_size.x * _config.camp_size.y) / (60.0 * 44.0)
	# FOB Zone 1: Hesco Fuel Depot (if space allows)
	for _attempt in 30:
		var fx := _rng.randf_range(cc.x - _hw + 5.5, cc.x + _hw - 5.5)
		var fz := _rng.randf_range(cc.z - _hd + 5.5, cc.z + _hd - 5.5)
		var frect := Rect2(fx - 2.7, fz - 2.3, 5.4, 4.6)
		if _rect_free_in_yard(frect):
			_solid_rects.append(frect)
			_spawn_hesco_fuel(Vector3(fx, 0.0, fz))
			break
	# FOB Zone 2: Helipad + Helicopter (if space allows)
	for _attempt in 30:
		var hx := _rng.randf_range(cc.x - _hw + 6.5, cc.x + _hw - 6.5)
		var hz := _rng.randf_range(cc.z - _hd + 6.5, cc.z + _hd - 6.5)
		var hrect := Rect2(hx - 4.1, hz - 4.1, 8.2, 8.2)
		if _rect_free_in_yard(hrect):
			_solid_rects.append(hrect)
			_spawn_helipad(Vector3(hx, 0.0, hz))
			break

	var counts := {
		"crates": maxi(1, int(round(4.0 * f))),
		"sandbag": maxi(1, int(round(4.0 * f))),
		"truck": maxi(1, int(round(2.0 * f))),
		"humvee": maxi(1, int(round(2.0 * f))),
		"barrels": maxi(1, int(round(3.0 * f))),
	}
	for kind in ["truck", "humvee", "crates", "sandbag", "barrels"]:
		for _i in range(int(counts[kind])):
			for _attempt in 40:
				var px := _rng.randf_range(cc.x - _hw + 4.0, cc.x + _hw - 4.0)
				var pz := _rng.randf_range(cc.z - _hd + 4.0, cc.z + _hd - 4.0)
				var along_z := _rng.randf() < 0.5
				var fp := _prop_footprint(kind, Vector2(px, pz), along_z)
				if not _rect_free_in_yard(fp):
					continue
				_solid_rects.append(fp)
				_spawn_yard_prop(kind, Vector3(px, 0.0, pz), along_z)
				break


func _spawn_hesco_fuel(pos: Vector3) -> void:
	# U-shaped Hesco walls + tank colliders (open front +Z)
	_add_static_box("HescoBack", pos + Vector3(0.0, 0.72, -1.65), Vector3(5.2, 1.44, 1.05), null, 0.0, false)
	_add_static_box("HescoLeft", pos + Vector3(-2.05, 0.72, 0.30), Vector3(1.05, 1.44, 2.5), null, 0.0, false)
	_add_static_box("HescoRight", pos + Vector3(2.05, 0.72, 0.30), Vector3(1.05, 1.44, 2.5), null, 0.0, false)
	_add_static_box("FuelTank", pos + Vector3(-0.35, 0.75, -0.15), Vector3(2.3, 1.5, 1.35), null, 0.0, false)
	_spawn_glb(GLB_HESCO_FUEL, _geometry_root, pos, 0.0)
	_cover_around_box(pos, Vector3(5.2, 1.44, 4.4), 0.0, CoverPoint.CoverType.HIGH)


func _spawn_helipad(pos: Vector3) -> void:
	_spawn_glb(GLB_HELIPAD, _geometry_root, pos, 0.0)
	var hyaw := _rng.randf_range(-0.35, 0.35)
	var hsize := Vector3(2.2, 2.2, 5.2)
	var body := _add_static_box("Helicopter", pos + Vector3(0.0, hsize.y * 0.5, 0.0), hsize, null, hyaw, false)
	_spawn_glb(GLB_HELICOPTER, body, Vector3(0.0, -hsize.y * 0.5, 0.0))
	_cover_around_box(pos, hsize, hyaw, CoverPoint.CoverType.LOW)


func _prop_footprint(kind: String, p: Vector2, along_z: bool) -> Rect2:
	var size := Vector2.ONE
	match kind:
		"truck":
			size = Vector2(2.7, 7.2)
		"humvee":
			size = Vector2(2.5, 4.9)
		"crates":
			size = Vector2(3.0, 2.4)
		"sandbag":
			size = Vector2(3.0, 0.8)
		"barrels":
			size = Vector2(1.6, 1.6)
	if along_z and kind != "truck" and kind != "humvee" and kind != "barrels":
		size = Vector2(size.y, size.x)
	elif (kind == "truck" or kind == "humvee") and not along_z:
		size = Vector2(size.y, size.x)
	return Rect2(p.x - size.x * 0.5, p.y - size.y * 0.5, size.x, size.y)


func _spawn_yard_prop(kind: String, pos: Vector3, along_z: bool) -> void:
	match kind:
		"truck":
			var rot := 0.0 if along_z else PI * 0.5
			var size := Vector3(2.5, 2.75, 7.2)
			var body := _add_static_box("Truck", Vector3(pos.x, size.y * 0.5, pos.z), size, null, rot, false)
			_spawn_glb(GLB_TRUCK, body, Vector3(0.0, -size.y * 0.5, 0.0))
			_cover_around_box(Vector3(pos.x, 0.0, pos.z), size, rot, CoverPoint.CoverType.HIGH)
		"humvee":
			var rot_h := 0.0 if along_z else PI * 0.5
			var size_h := Vector3(2.3, 1.95, 4.8)
			var body_h := _add_static_box("Humvee", Vector3(pos.x, size_h.y * 0.5, pos.z), size_h, null, rot_h, false)
			_spawn_glb(GLB_HUMVEE, body_h, Vector3(0.0, -size_h.y * 0.5, 0.0))
			_cover_around_box(Vector3(pos.x, 0.0, pos.z), size_h, rot_h, CoverPoint.CoverType.HIGH)
		"crates":
			var offs := [Vector2(-1.0, -0.5), Vector2(0.2, -0.5), Vector2(-0.4, 0.7)]
			var rot2 := PI * 0.5 if along_z else 0.0
			var basis := Basis(Vector3.UP, rot2)
			for o in offs:
				var wp := Vector3(pos.x, 0.0, pos.z) + basis * Vector3(o.x, 0.0, o.y)
				var csz := Vector3(1.2, 1.0, 1.2)
				var crate_body := _add_static_box("AmmoCrate", Vector3(wp.x, 0.5, wp.z), csz, null, rot2, false)
				_spawn_glb(GLB_AMMO_CRATE, crate_body, Vector3(0.0, -0.5, 0.0))
			_cover_around_box(Vector3(pos.x, 0.0, pos.z), Vector3(2.4, 1.0, 1.8), rot2, CoverPoint.CoverType.LOW)
		"sandbag":
			_sandbag_wall(pos, along_z)
		"barrels":
			for o in [Vector2(-0.4, -0.4), Vector2(0.4, -0.35), Vector2(0.0, 0.4)]:
				var body := StaticBody3D.new()
				body.name = "Barrel"
				body.collision_layer = ENV_LAYER
				body.collision_mask = 0
				body.position = Vector3(pos.x + o.x, 0.45, pos.z + o.y)
				_geometry_root.add_child(body)
				var cs := CollisionShape3D.new()
				var shp := CylinderShape3D.new()
				shp.radius = 0.3
				shp.height = 0.9
				cs.shape = shp
				body.add_child(cs)
				_spawn_glb(GLB_BARREL, body, Vector3(0.0, -0.45, 0.0))
			_cover_around_box(Vector3(pos.x, 0.0, pos.z), Vector3(1.0, 0.9, 1.0), 0.0, CoverPoint.CoverType.LOW)


# =================================================================================================
# Hill (overwatch)
# =================================================================================================
func _build_hill() -> void:
	var hh := _config.hill_height
	var geo := _hill_geometry()
	if geo.is_empty():
		return
	var top_half: float = geo["top_half"]
	var base_half: float = geo["base_half"]
	var c: Vector2 = geo["center"]
	_hill_center = Vector3(c.x, 0.0, c.y)
	_has_hill = true
	_hill_rect = Rect2(c.x - base_half, c.y - base_half, base_half * 2.0, base_half * 2.0)

	var body := StaticBody3D.new()
	body.name = "Hill"
	body.collision_layer = ENV_LAYER
	body.collision_mask = 0
	body.position = _hill_center
	_geometry_root.add_child(body)
	var b := base_half
	var tp := top_half
	var pts := PackedVector3Array([
		Vector3(-b, 0, -b), Vector3(b, 0, -b), Vector3(b, 0, b), Vector3(-b, 0, b),
		Vector3(-tp, hh, -tp), Vector3(tp, hh, -tp), Vector3(tp, hh, tp), Vector3(-tp, hh, tp),
	])
	var cs := CollisionShape3D.new()
	var shape := ConvexPolygonShape3D.new()
	shape.points = pts
	cs.shape = shape
	body.add_child(cs)

	# Mesh (explicit normals, culling disabled)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var quad_defs := [
		[0, 1, 5, 4, Vector3(0, 0.0, -1)],
		[1, 2, 6, 5, Vector3(1, 0.0, 0)],
		[2, 3, 7, 6, Vector3(0, 0.0, 1)],
		[3, 0, 4, 7, Vector3(-1, 0.0, 0)],
		[4, 5, 6, 7, Vector3(0, 1, 0)],
	]
	for q in quad_defs:
		var n: Vector3 = q[4]
		if n.y < 0.5:
			n = (n * hh + Vector3(0, b - tp, 0)).normalized() # sloped side normal
		var idx: Array = [q[0], q[1], q[2], q[0], q[2], q[3]]
		for k in idx:
			st.set_normal(n)
			st.set_uv(Vector2(pts[k].x, pts[k].z) * 0.1)
			st.add_vertex(pts[k])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _mat_hill
	body.add_child(mi)

	# Đá trên đỉnh + điểm overwatch
	var to_camp := Vector3(_config.camp_center.x - _hill_center.x, 0.0, _config.camp_center.z - _hill_center.z).normalized()
	var perp := Vector3(-to_camp.z, 0.0, to_camp.x)
	for k: float in [-1.0, 0.0, 1.0]:
		var rp := _hill_center + to_camp * 2.6 + perp * (k * 2.4)
		rp.y = hh
		var rsz := Vector3(1.5, 0.9 if k == 0.0 else 1.5, 1.2)
		var rot := atan2(to_camp.x, to_camp.z) # align box with slope facing
		_make_rock(rp, rsz, rot, true)
		var behind := rp - to_camp * (0.6 + 0.85)
		_overwatch.append(behind)
	_overwatch.append(Vector3(_hill_center.x, hh, _hill_center.z))


func _make_rock(pos: Vector3, size: Vector3, rot_y: float, on_hill: bool = false) -> void:
	var base_y := pos.y if on_hill else 0.0
	var body := _add_static_box("Rock", Vector3(pos.x, base_y + size.y * 0.5, pos.z), size, null, rot_y, false)
	_spawn_glb(GLB_ROCK, body, Vector3(0.0, -size.y * 0.5, 0.0), 0.0, size)
	var ctype := CoverPoint.CoverType.LOW if size.y < 1.2 else CoverPoint.CoverType.HIGH
	_cover_around_box(Vector3(pos.x, base_y, pos.z), size, rot_y, ctype)
	if not on_hill:
		_scatter_items.append({"kind": "rock", "pos": Vector3(pos.x, 0.0, pos.z), "radius": maxf(size.x, size.z) * 0.55})


# =================================================================================================
# Approach zone: ditches, wrecks, rocks, trees, bushes
# =================================================================================================
func _scatter_ok(p: Vector2, radius: float, check_spacing: bool = true) -> bool:
	if absf(p.x) > _map_half.x - 3.0 - radius or absf(p.y) > _map_half.y - 3.0 - radius:
		return false
	if _camp_rect.grow(_config.clear_zone + radius).has_point(p):
		return false
	if _has_hill and _hill_rect.grow(radius + 0.5).has_point(p):
		return false
	for ins in _insertions:
		var ip: Vector3 = ins["pos"]
		if Vector2(ip.x, ip.z).distance_to(p) < 4.0 + radius:
			return false
	for seg in _corridors:
		var cp := Geometry2D.get_closest_point_to_segment(p, seg[0], seg[1])
		if cp.distance_to(p) < 1.5 + radius + 0.5:
			return false
	if check_spacing:
		for it in _scatter_items:
			var kind: String = it["kind"]
			if kind == "bush":
				continue
			var ip2: Vector3 = it["pos"]
			if Vector2(ip2.x, ip2.z).distance_to(p) < float(it["radius"]) + radius + AGENT_GAP:
				return false
	return true


func _rand_map_point() -> Vector2:
	return Vector2(_rng.randf_range(-_map_half.x + 4.0, _map_half.x - 4.0), _rng.randf_range(-_map_half.y + 4.0, _map_half.y - 4.0))


func _build_corner_flank_cover() -> void:
	var cc := _config.camp_center
	var corners := [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]
	for c in corners:
		var top := Vector3(cc.x + c.x * (_hw - 2.7), 0.0, cc.z + c.y * (_hd - 2.7))
		var out_dir := Vector3(c.x, 0.0, c.y).normalized()
		var side_dir := Vector3(-out_dir.z, 0.0, out_dir.x)
		var yaw := atan2(out_dir.x, out_dir.z)
		var offsets := [
			out_dir * 12.5 - side_dir * 4.8,
			out_dir * 15.5,
			out_dir * 12.5 + side_dir * 4.8,
		]
		var sizes := [
			Vector3(2.2, 1.35, 1.5),
			Vector3(2.6, 1.15, 1.6),
			Vector3(2.2, 1.35, 1.5),
		]
		for i in offsets.size():
			var wp := top + (offsets[i] as Vector3)
			var p2 := Vector2(wp.x, wp.z)
			if not _scatter_ok(p2, 1.8):
				continue
			_make_rock(wp, sizes[i] as Vector3, yaw + _rng.randf_range(-0.25, 0.25))


func _build_approach() -> void:
	_build_corner_flank_cover()
	var dens := clampf(_config.vegetation_density, 0.0, 1.0)
	# 1) mương: hai bờ đất song song
	for _i in range(2 + int(round(dens * 2.0))):
		for _attempt in 30:
			var p := _rand_map_point()
			if not _scatter_ok(p, 5.0):
				continue
			var rot := _rng.randf_range(0.0, PI)
			_make_ditch(p, rot)
			_scatter_items.append({"kind": "ditch", "pos": Vector3(p.x, 0.0, p.y), "radius": 5.0})
			break
	# 2) xe hỏng
	for _i in 3:
		for _attempt in 30:
			var p := _rand_map_point()
			if not _scatter_ok(p, 2.8):
				continue
			var rot := _rng.randf_range(0.0, TAU)
			var size := Vector3(2.0, 1.3, 4.2)
			var body := _add_static_box("Wreck", Vector3(p.x, size.y * 0.5, p.y), size, null, rot, false)
			_spawn_glb(GLB_WRECK, body, Vector3(0.0, -size.y * 0.5, 0.0))
			_cover_around_box(Vector3(p.x, 0.0, p.y), size, rot, CoverPoint.CoverType.LOW)
			_scatter_items.append({"kind": "wreck", "pos": Vector3(p.x, 0.0, p.y), "radius": 2.8})
			break
	# 3) đá tảng
	for _i in int(8 + 14.0 * dens):
		for _attempt in 30:
			var p := _rand_map_point()
			var size := Vector3(_rng.randf_range(1.4, 2.6), _rng.randf_range(0.8, 1.7), _rng.randf_range(1.2, 2.2))
			var rot := _rng.randf_range(0.0, PI)
			var radius := maxf(size.x, size.z) * 0.55 + 0.1
			if not _scatter_ok(p, radius):
				continue
			_make_rock(Vector3(p.x, 0.0, p.y), size, rot)
			break
	# 4) cây (thân collider r=0.3)
	for _i in int(160.0 * dens):
		for _attempt in 12:
			var p := _rand_map_point()
			if not _scatter_ok(p, 0.6):
				continue
			var s := _rng.randf_range(0.85, 1.3)
			_make_tree(p, s)
			_scatter_items.append({"kind": "tree", "pos": Vector3(p.x, 0.0, p.y), "radius": 0.6})
			break
	# 5) bụi (visual)
	for _i in int(110.0 * dens):
		for _attempt in 6:
			var p := _rand_map_point()
			if not _scatter_ok(p, 0.5, false):
				continue
			var s := _rng.randf_range(0.7, 1.35)
			var byaw := _rng.randf_range(0.0, TAU)
			_spawn_glb(GLB_BUSH, _geometry_root, Vector3(p.x, 0.0, p.y), byaw, Vector3(s, s * 0.9, s))
			_scatter_items.append({"kind": "bush", "pos": Vector3(p.x, 0.0, p.y), "radius": 0.0})
			break


func _make_ditch(p: Vector2, rot: float) -> void:
	var bank := Vector3(8.0, 0.8, 1.2)
	var basis := Basis(Vector3.UP, rot)
	for s in [-1.0, 1.0]:
		var off := basis * Vector3(0.0, 0.0, s * 1.7)
		var c := Vector3(p.x + off.x, 0.0, p.y + off.z)
		var body := _add_static_box("DitchBank", Vector3(c.x, bank.y * 0.5, c.z), bank, _mat_earth, rot)
		_add_vis_box(body, Vector3(0, 0.1, 0), Vector3(bank.x - 0.5, 0.65, bank.z + 0.5), _mat_earth)
		_cover_around_box(c, bank, rot, CoverPoint.CoverType.LOW)


func _make_tree(p: Vector2, s: float) -> void:
	var body := StaticBody3D.new()
	body.name = "Tree"
	body.collision_layer = ENV_LAYER
	body.collision_mask = 0
	body.position = Vector3(p.x, 0.0, p.y)
	_geometry_root.add_child(body)
	var cs := CollisionShape3D.new()
	var shp := CylinderShape3D.new()
	shp.radius = 0.3
	shp.height = 3.0
	cs.shape = shp
	cs.position = Vector3(0, 1.5, 0)
	body.add_child(cs)
	var tree_scene := GLB_TREE_PINE if _rng.randf() < 0.6 else GLB_TREE_BROAD
	_spawn_glb(tree_scene, body, Vector3.ZERO, _rng.randf_range(0.0, TAU), Vector3(s, s, s))


# =================================================================================================
# Navmesh + cover validation
# =================================================================================================
func _bake_navmesh() -> void:
	_map = get_navigation_map()
	var it0 := NavigationServer3D.map_get_iteration_id(_map)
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
	NavigationServer3D.map_force_update(_map)
	# Chờ navmap nhận navmesh mới: iteration id đổi VÀ truy vấn thử trên đất trống trả về điểm gần.
	var probe := _sync_probe()
	var guard := 0
	while not _map_synced(it0, probe) and guard < 30 and is_inside_tree():
		await get_tree().physics_frame
		guard += 1
	if guard >= 30:
		push_warning("EnemyCamp: navigation map did not synchronize after bake")


func _sync_probe() -> Vector3:
	if not _insertions.is_empty():
		return _insertions[0]["pos"] as Vector3
	return Vector3(_config.camp_center.x, 0.0, _config.camp_center.z + _hd + 8.0)


func _map_synced(it0: int, probe: Vector3) -> bool:
	var it := NavigationServer3D.map_get_iteration_id(_map)
	if it == 0 or it == it0:
		return false
	var q := NavigationServer3D.map_get_closest_point(_map, probe)
	return Vector2(q.x, q.z).distance_to(Vector2(probe.x, probe.z)) < 1.5


func _nav_closest(p: Vector3) -> Vector3:
	return NavigationServer3D.map_get_closest_point(_map, p)


## Điểm c "nằm trên navmesh" nếu lệch ngang <= tol_xz và lệch đứng hợp lý (navmesh nổi lên trên mặt đất vài cell).
func _on_navmesh(c: Vector3, q: Vector3, tol_xz: float) -> bool:
	return Vector2(q.x, q.z).distance_to(Vector2(c.x, c.z)) <= tol_xz and absf(q.y - c.y) <= 0.8


func _prune_cover_points() -> void:
	var kept: Array[CoverPoint] = []
	for cp in _cover_points:
		var q := _nav_closest(cp.position)
		if _on_navmesh(cp.position, q, 0.45):
			kept.append(cp)
		else:
			_cover_root.remove_child(cp)
			cp.queue_free()
	_cover_points = kept
	# overwatch: chỉ giữ điểm nằm trên navmesh
	var ow: Array[Vector3] = []
	for p in _overwatch:
		var q2 := _nav_closest(p)
		if _on_navmesh(p, q2, 0.45):
			ow.append(q2)
	_overwatch = ow


# =================================================================================================
# Spawn planning
# =================================================================================================
func _too_close(p: Vector3, placed: Array[Vector3]) -> bool:
	for q in placed:
		if q.distance_to(p) < SPAWN_MIN_DIST:
			return true
	return false


## Lấy điểm đầu tiên hợp lệ (trên navmesh, đủ cách các spawn khác) từ danh sách ứng viên; null nếu hết.
func _take(cands: Array, placed: Array[Vector3]) -> Variant:
	while not cands.is_empty():
		var c: Vector3 = cands.pop_front()
		var q := _nav_closest(c)
		if not _on_navmesh(c, q, 0.35):
			continue
		if _too_close(q, placed):
			continue
		return q
	return null


func _compute_allocation(n: int) -> Dictionary:
	var a: Dictionary = _config.allocation
	var tower_n := mini(_tower_defs.size(), int(round(float(n) * float(a.get("tower", 0.0)))))
	var gate_n := int(round(float(n) * float(a.get("gate", 0.0)))) if not _gates.is_empty() else 0
	var patrol_n := int(round(float(n) * float(a.get("patrol", 0.0))))
	patrol_n -= patrol_n % 2
	var hq_n := int(round(float(n) * float(a.get("hq", 0.0)))) if (_config.has_hq and not _hq_room_ids.is_empty()) else 0
	var barrack_n := n - tower_n - gate_n - patrol_n - hq_n
	while barrack_n < 0:
		if patrol_n >= 2:
			patrol_n -= 2
			barrack_n += 2
		elif gate_n > 0:
			gate_n -= 1
			barrack_n += 1
		elif hq_n > 0:
			hq_n -= 1
			barrack_n += 1
		else:
			tower_n -= 1
			barrack_n += 1
	if _barrack_room_ids.is_empty():
		# không có barrack: phần dư vào sân (nhóm patrol, ghép thêm cặp nếu cần)
		patrol_n += barrack_n
		barrack_n = 0
	return {"tower": tower_n, "gate": gate_n, "patrol": patrol_n, "barrack": barrack_n, "hq": hq_n}


func _compute_profiles(total: int) -> Array[String]:
	var mix: Dictionary = _config.profile_mix
	var keys: Array = mix.keys()
	var out: Array[String] = []
	var sum := 0.0
	for k in keys:
		sum += float(mix[k])
	if sum <= 0.0 or keys.is_empty():
		for _i in total:
			out.append("conscript")
		return out
	var counts := {}
	var rems: Array = []
	var assigned := 0
	for k in keys:
		var exact := float(mix[k]) / sum * float(total)
		counts[k] = int(floor(exact))
		rems.append([exact - floor(exact), k])
		assigned += int(counts[k])
	rems.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) > float(y[0]))
	var i := 0
	while assigned < total:
		var key: Variant = (rems[i % rems.size()] as Array)[1]
		counts[key] = int(counts[key]) + 1
		assigned += 1
		i += 1
	var rank := {"officer": 0, "veteran": 1, "guard": 2, "conscript": 3}
	var ordered: Array = keys.duplicate()
	ordered.sort_custom(func(x: Variant, y: Variant) -> bool: return int(rank.get(x, 2)) < int(rank.get(y, 2)))
	for k in ordered:
		for _j in int(counts[k]):
			out.append(String(k))
	return out


func _room_candidates(room_id: String) -> Array:
	var info: Dictionary = _room_info[room_id]
	var rect: Rect2 = info["rect"]
	var inner := rect.grow(-0.95)
	var bed_rects: Array[Rect2] = []
	for b in _beds:
		if b["room"] == room_id:
			bed_rects.append(b["rect"])
	var door_pts: Array[Vector3] = []
	for di in info["doors"]:
		door_pts.append((_door_list[int(di)] as Dictionary)["pos"])
	var scored: Array = []
	var x := inner.position.x
	while x <= inner.end.x + 0.001:
		var z := inner.position.y
		while z <= inner.end.y + 0.001:
			var p2 := Vector2(x, z)
			var ok := true
			for br in bed_rects:
				if br.grow(0.75).has_point(p2):
					ok = false
					break
			if ok:
				for dp in door_pts:
					if Vector2(dp.x, dp.z).distance_to(p2) < 1.1:
						ok = false
						break
			if ok:
				var score := rect.get_center().distance_to(p2) * 0.01
				if not bed_rects.is_empty():
					var best := INF
					for br2 in bed_rects:
						best = minf(best, br2.get_center().distance_to(p2))
					score = best
				scored.append([score, x, z])
			z += 1.0
		x += 1.0
	scored.sort_custom(func(a: Array, b: Array) -> bool:
		if not is_equal_approx(float(a[0]), float(b[0])):
			return float(a[0]) < float(b[0])
		if not is_equal_approx(float(a[1]), float(b[1])):
			return float(a[1]) < float(b[1])
		return float(a[2]) < float(b[2]))
	var out: Array = []
	for s in scored:
		out.append(Vector3(float(s[1]), 0.0, float(s[2])))
	return out


func _gate_candidates(g: Dictionary) -> Array:
	var gp: Vector3 = g["pos"]
	var inward: Vector3 = g["inward"]
	var along: Vector3 = g["along"]
	var anchor := gp + inward * 1.5
	var scored: Array = []
	for a in [1.5, 2.5, 3.5, 4.5]:
		for b in [-2.5, -1.25, 0.0, 1.25, 2.5]:
			var p: Vector3 = gp + inward * a + along * b
			scored.append([anchor.distance_to(p), p])
	scored.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))
	var out: Array = []
	for s in scored:
		out.append(s[1])
	return out


func _yard_candidates() -> Array:
	var cc := _config.camp_center
	var scored: Array = []
	var x := _camp_rect.position.x + 4.0
	while x <= _camp_rect.end.x - 4.0:
		var z := _camp_rect.position.y + 4.0
		while z <= _camp_rect.end.y - 4.0:
			scored.append([Vector2(x, z).distance_to(Vector2(cc.x, cc.z)), Vector3(x, 0.0, z)])
			z += 1.5
		x += 1.5
	scored.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var out: Array = []
	for s in scored:
		out.append(s[1])
	return out


func _nearest_door_yaw(room_id: String, p: Vector3) -> float:
	var info: Dictionary = _room_info[room_id]
	var best := INF
	var target := p + Vector3(0, 0, -1)
	for di in info["doors"]:
		var dp: Vector3 = (_door_list[int(di)] as Dictionary)["pos"]
		var d := dp.distance_to(p)
		if d < best:
			best = d
			target = dp
	return _yaw_for(target - p)


func _make_route(r: int) -> PackedVector3Array:
	var cc := _config.camp_center
	var ux := _hw * (0.38 + 0.12 * float(r % 3))
	var va := _hd * 0.12 + float(r / 3) * 1.5
	var vb := _hd * 0.60 - float(r / 3) * 1.5
	var raw := [
		Vector3(cc.x - ux, 0.0, cc.z + va), Vector3(cc.x + ux, 0.0, cc.z + va),
		Vector3(cc.x + ux, 0.0, cc.z + vb), Vector3(cc.x - ux, 0.0, cc.z + vb),
	]
	var out := PackedVector3Array()
	for p in raw:
		out.append(_nav_closest(p as Vector3))
	return out


func _plan_spawns() -> void:
	var n := _config.enemy_count
	var counts := _compute_allocation(n)
	var profiles := _compute_profiles(n)
	var placed: Array[Vector3] = []
	var pidx := 0

	# Snap SWAT insertions to navmesh
	for ins in _insertions:
		ins["pos"] = _nav_closest(ins["pos"] as Vector3)

	# towers
	for i in range(int(counts["tower"])):
		var td: Dictionary = _tower_defs[i]
		var top: Vector3 = td["top"]
		var q := _nav_closest(top)
		_push_spawn(q, _yaw_for(td["outward"] as Vector3), "tower", i, profiles[pidx], placed)
		pidx += 1

	# gates
	var gate_cands: Array = []
	for g in _gates:
		gate_cands.append(_gate_candidates(g))
	for k in range(int(counts["gate"])):
		var gi := k % _gates.size()
		var g: Dictionary = _gates[gi]
		var got: Variant = _take(gate_cands[gi], placed)
		if got == null:
			for alt in range(_gates.size()):
				got = _take(gate_cands[alt], placed)
				if got != null:
					gi = alt
					g = _gates[alt]
					break
		if got == null:
			continue
		_push_spawn(got as Vector3, _yaw_for(-(g["inward"] as Vector3)), "gate", gi, profiles[pidx], placed)
		pidx += 1

	# patrol (theo cặp)
	var route_count := int(counts["patrol"]) / 2
	for r in range(route_count):
		var route := _make_route(r)
		_routes.append(route)
		for slot in [0, 2]:
			var p: Vector3 = route[slot]
			if _too_close(p, placed):
				p = p + Vector3(0.0, 0.0, 1.2)
				p = _nav_closest(p)
			var next_p: Vector3 = route[(slot + 1) % route.size()]
			_push_spawn(p, _yaw_for(next_p - p), "patrol", r, profiles[pidx], placed)
			pidx += 1
	var extra_patrol := int(counts["patrol"]) - route_count * 2
	var yard_c: Array = _yard_candidates()
	for _e in extra_patrol:
		var got2: Variant = _take(yard_c, placed)
		if got2 != null:
			_push_spawn(got2 as Vector3, 0.0, "patrol", maxi(route_count - 1, 0), profiles[pidx], placed)
			pidx += 1

	# hq
	var hq_first_idx := _spawns.size()
	pidx = _spawn_in_rooms(_hq_room_ids, int(counts["hq"]), "hq", profiles, pidx, placed, yard_c)
	if _config.has_hq and n >= 10 and _spawns.size() > hq_first_idx:
		_spawns[hq_first_idx]["profile"] = "officer"

	# barrack
	pidx = _spawn_in_rooms(_barrack_room_ids, int(counts["barrack"]), "barrack", profiles, pidx, placed, yard_c)


func _spawn_in_rooms(room_ids: Array[String], count: int, group: String, profiles: Array[String], pidx: int, placed: Array[Vector3], yard_c: Array) -> int:
	if count <= 0:
		return pidx
	var cand_map := {}
	for rid in room_ids:
		cand_map[rid] = _room_candidates(rid)
	for k in range(count):
		var done := false
		for off in range(room_ids.size()):
			var rid: String = room_ids[(k + off) % room_ids.size()]
			var got: Variant = _take(cand_map[rid], placed)
			if got != null:
				var info: Dictionary = _room_info[rid]
				var bidx := 0
				var bstr: String = info["building"]
				if bstr.begins_with("B"):
					bidx = int(bstr.substr(1))
				_push_spawn(got as Vector3, _nearest_door_yaw(rid, got as Vector3), group, bidx, profiles[pidx], placed)
				pidx += 1
				done = true
				break
		if not done:
			var got2: Variant = _take(yard_c, placed)
			if got2 != null:
				_push_spawn(got2 as Vector3, 0.0, group, 0, profiles[pidx], placed)
				pidx += 1
			else:
				push_warning("EnemyCamp: no free spawn point for group %s" % group)
	return pidx


func _push_spawn(pos: Vector3, yaw: float, group: String, group_id: int, profile: String, placed: Array[Vector3]) -> void:
	_spawns.append({"pos": pos, "yaw": yaw, "group": group, "group_id": group_id, "profile": profile})
	placed.append(pos)


# =================================================================================================
# Debug overlay (spawn markers, routes, room AABBs)
# =================================================================================================
func _overlay_mat(col: Color) -> StandardMaterial3D:
	var key := col.to_html()
	if _overlay_mats.has(key):
		return _overlay_mats[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	m.no_depth_test = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if col.a < 1.0 else BaseMaterial3D.TRANSPARENCY_DISABLED
	_overlay_mats[key] = m
	return m


func _overlay_marker(pos: Vector3, col: Color, radius: float, height: float) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 10
	mi.mesh = cm
	mi.material_override = _overlay_mat(col)
	mi.position = pos + Vector3(0, height * 0.5 + 0.05, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_overlay_root.add_child(mi)


func _overlay_lines(segments: Array, col: Color) -> void:
	if segments.is_empty():
		return
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES, _overlay_mat(col))
	for s in segments:
		im.surface_add_vertex(s[0] as Vector3)
		im.surface_add_vertex(s[1] as Vector3)
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_overlay_root.add_child(mi)


func _build_overlay() -> void:
	var group_colors := {
		"tower": Color(1.0, 0.85, 0.2, 0.9), "gate": Color(1.0, 0.5, 0.1, 0.9), "patrol": Color(0.9, 0.3, 0.9, 0.9),
		"barrack": Color(1.0, 0.25, 0.2, 0.9), "hq": Color(0.7, 0.1, 0.1, 0.9),
	}
	for sp in _spawns:
		_overlay_marker(sp["pos"] as Vector3, group_colors.get(sp["group"], Color.RED), 0.35, 0.1)
	for ins in _insertions:
		var ip: Vector3 = ins["pos"]
		_overlay_marker(ip, Color(0.2, 0.7, 1.0, 0.9), 0.9, 0.12)
		var lbl := Label3D.new()
		lbl.text = String(ins["name"])
		lbl.position = ip + Vector3(0, 1.6, 0)
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		lbl.pixel_size = 0.02
		_overlay_root.add_child(lbl)
	for g in _gates:
		_overlay_marker(g["pos"] as Vector3, Color(1.0, 0.6, 0.0, 0.9), 0.5, 2.0)
	for p in _overwatch:
		_overlay_marker(p, Color(1.0, 1.0, 0.2, 0.9), 0.4, 0.1)
	var route_segs: Array = []
	for r in _routes:
		for i in r.size():
			route_segs.append([r[i] + Vector3(0, 0.3, 0), r[(i + 1) % r.size()] + Vector3(0, 0.3, 0)])
	_overlay_lines(route_segs, Color(0.9, 0.3, 0.9, 1.0))
	var box_segs: Array = []
	for rv in _rooms:
		var bb := rv.bounds
		var o := bb.position
		var s := bb.size
		var c := [
			o, o + Vector3(s.x, 0, 0), o + Vector3(s.x, 0, s.z), o + Vector3(0, 0, s.z),
			o + Vector3(0, s.y, 0), o + Vector3(s.x, s.y, 0), o + Vector3(s.x, s.y, s.z), o + Vector3(0, s.y, s.z),
		]
		for e in [[0, 1], [1, 2], [2, 3], [3, 0], [4, 5], [5, 6], [6, 7], [7, 4], [0, 4], [1, 5], [2, 6], [3, 7]]:
			box_segs.append([c[e[0]], c[e[1]]])
	_overlay_lines(box_segs, Color(0.2, 0.9, 0.9, 1.0))
