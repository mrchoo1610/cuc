class_name UrbanArena
extends NavigationRegion3D

const PBRMaterials := preload("res://scripts/world/pbr_materials.gd")

signal arena_ready

const ARENA_WIDTH := 52.0
const ARENA_DEPTH := 38.0
const ENV_LAYER := 1

var _geometry_root: Node3D
var _cover_root: Node3D
var _cover_points: Array[CoverPoint] = []
var _rng := RandomNumberGenerator.new()

# Shared weathered PBR materials
var _mat_asphalt: StandardMaterial3D
var _mat_outer_ground: StandardMaterial3D
var _mat_sidewalk: StandardMaterial3D
var _mat_curb: StandardMaterial3D
var _mat_road_line: StandardMaterial3D
var _mat_white_paint: StandardMaterial3D
var _mat_concrete: StandardMaterial3D
var _mat_sandbag: StandardMaterial3D
var _mat_sandbag_alt: StandardMaterial3D
var _mat_crate: StandardMaterial3D
var _mat_crate_trim: StandardMaterial3D
var _mat_metal_dark: StandardMaterial3D
var _mat_metal_rim: StandardMaterial3D
var _mat_roof_trim: StandardMaterial3D
var _mat_glass: StandardMaterial3D
var _mat_window_lit: StandardMaterial3D
var _mat_hazard: StandardMaterial3D
var _mat_lamp_glow: StandardMaterial3D
var _mat_headlight: StandardMaterial3D
var _mat_taillight: StandardMaterial3D
var _mat_shutter: StandardMaterial3D


func _ready() -> void:
	_init_materials()
	_ensure_containers()


func get_cover_points() -> Array[CoverPoint]:
	return _cover_points


func set_cover_overlay(enabled: bool) -> void:
	for cp in _cover_points:
		if is_instance_valid(cp):
			cp.set_overlay_visible(enabled)


func build_arena(seed_value: int) -> void:
	_rng.seed = seed_value
	_clear_children(_geometry_root)
	_clear_children(_cover_root)
	_cover_points.clear()

	_build_ground_and_roads()
	_build_perimeter_walls()
	_build_city_buildings()
	_build_tactical_street_covers()
	_build_street_furniture()
	_build_outer_city_backdrop()
	_bake_navmesh()
	arena_ready.emit()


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
	_mat_asphalt = PBRMaterials.make_weathered_material("urban_asphalt", Color(0.15, 0.16, 0.19), 0.88, 0.0, 0.075, 0.045, 2.5, 0.55, 5, 11)
	_mat_outer_ground = PBRMaterials.make_weathered_material("urban_outer", Color(0.19, 0.20, 0.22), 0.93, 0.0, 0.04, 0.05, 1.8, 0.30, 4, 17)
	_mat_sidewalk = PBRMaterials.make_weathered_material("urban_sidewalk", Color(0.45, 0.46, 0.48), 0.87, 0.0, 0.06, 0.055, 2.0, 0.65, 4, 23)
	_mat_curb = PBRMaterials.make_weathered_material("urban_curb", Color(0.54, 0.55, 0.57), 0.84, 0.0, 0.07, 0.045, 1.8, 0.8, 3, 29)
	_mat_road_line = _make_mat(Color(0.84, 0.72, 0.26), 0.78)
	_mat_white_paint = _make_mat(Color(0.82, 0.83, 0.84), 0.82)
	_mat_concrete = PBRMaterials.make_weathered_material("urban_concrete", Color(0.53, 0.54, 0.55), 0.86, 0.0, 0.065, 0.06, 2.4, 0.7, 4, 37)
	_mat_sandbag = PBRMaterials.make_weathered_material("urban_sandbag_a", Color(0.58, 0.50, 0.36), 0.94, 0.0, 0.11, 0.065, 2.8, 1.2, 4, 41)
	_mat_sandbag_alt = PBRMaterials.make_weathered_material("urban_sandbag_b", Color(0.50, 0.44, 0.32), 0.95, 0.0, 0.11, 0.065, 2.8, 1.2, 4, 43)
	_mat_crate = PBRMaterials.make_weathered_material("urban_crate", Color(0.45, 0.34, 0.21), 0.84, 0.0, 0.09, 0.06, 2.2, 0.9, 4, 53)
	_mat_crate_trim = PBRMaterials.make_weathered_material("urban_crate_trim", Color(0.32, 0.25, 0.16), 0.86, 0.0, 0.09, 0.05, 1.8, 0.9, 3, 59)
	_mat_metal_dark = PBRMaterials.make_weathered_material("urban_metal", Color(0.18, 0.20, 0.23), 0.48, 0.65, 0.08, 0.03, 1.2, 0.8, 3, 61)
	_mat_metal_rim = _make_mat(Color(0.66, 0.68, 0.71), 0.28, 0.82)
	_mat_roof_trim = PBRMaterials.make_weathered_material("urban_roof", Color(0.28, 0.30, 0.34), 0.85, 0.05, 0.06, 0.04, 1.9, 0.5, 4, 71)
	_mat_shutter = PBRMaterials.make_weathered_material("urban_shutter", Color(0.32, 0.35, 0.39), 0.58, 0.45, 0.12, 0.04, 2.0, 1.1, 3, 79)

	_mat_glass = StandardMaterial3D.new()
	_mat_glass.albedo_color = Color(0.11, 0.17, 0.23)
	_mat_glass.roughness = 0.12
	_mat_glass.metallic = 0.35

	_mat_window_lit = StandardMaterial3D.new()
	_mat_window_lit.albedo_color = Color(0.75, 0.62, 0.40)
	_mat_window_lit.roughness = 0.25
	_mat_window_lit.emission_enabled = true
	_mat_window_lit.emission = Color(0.95, 0.76, 0.42)
	_mat_window_lit.emission_energy_multiplier = 0.85

	_mat_hazard = _make_mat(Color(0.86, 0.66, 0.16), 0.65)
	_mat_lamp_glow = StandardMaterial3D.new()
	_mat_lamp_glow.albedo_color = Color(1.0, 0.92, 0.74)
	_mat_lamp_glow.emission_enabled = true
	_mat_lamp_glow.emission = Color(1.0, 0.85, 0.56)
	_mat_lamp_glow.emission_energy_multiplier = 2.2

	_mat_headlight = StandardMaterial3D.new()
	_mat_headlight.albedo_color = Color(0.88, 0.90, 0.94)
	_mat_headlight.roughness = 0.15
	_mat_headlight.emission_enabled = true
	_mat_headlight.emission = Color(0.85, 0.88, 0.95)
	_mat_headlight.emission_energy_multiplier = 0.35

	_mat_taillight = StandardMaterial3D.new()
	_mat_taillight.albedo_color = Color(0.65, 0.12, 0.10)
	_mat_taillight.roughness = 0.2
	_mat_taillight.emission_enabled = true
	_mat_taillight.emission = Color(0.85, 0.15, 0.10)
	_mat_taillight.emission_energy_multiplier = 0.45


func _make_mat(col: Color, rough: float = 0.85, metallic: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metallic
	return m


func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


func _build_ground_and_roads() -> void:
	# Outer city ground apron (visual only, eliminates void outside walls)
	_create_visual_box(
		"OuterCityApron",
		Vector3(0.0, -0.30, 0.0),
		Vector3(120.0, 0.45, 96.0),
		_mat_outer_ground
	)

	# Main asphalt road collider + surface
	_create_box(
		"RoadBase",
		Vector3(0.0, -0.25, 0.0),
		Vector3(ARENA_WIDTH, 0.5, ARENA_DEPTH),
		_mat_asphalt,
		false
	)

	# Four corner sidewalk quadrants (creating a central crossroad intersection)
	var quad_w := 17.5
	var quad_d := 12.0
	var offset_x := 16.5
	var offset_z := 12.2
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var center := Vector3(sx * offset_x, 0.04, sz * offset_z)
			_create_box(
				"Sidewalk_%d_%d" % [int(sx), int(sz)],
				center,
				Vector3(quad_w, 0.08, quad_d),
				_mat_sidewalk,
				false
			)
			# Curbstones along inner street edges
			var inner_x := center.x - sx * (quad_w * 0.5 - 0.10)
			var inner_z := center.z - sz * (quad_d * 0.5 - 0.10)
			_create_visual_box("CurbZ_%d_%d" % [int(sx), int(sz)], Vector3(inner_x, 0.055, center.z), Vector3(0.20, 0.11, quad_d), _mat_curb)
			_create_visual_box("CurbX_%d_%d" % [int(sx), int(sz)], Vector3(center.x, 0.055, inner_z), Vector3(quad_w, 0.11, 0.20), _mat_curb)
			# Storm drain grate at street corner
			_create_visual_box("Drain_%d_%d" % [int(sx), int(sz)], Vector3(inner_x - sx * 0.55, 0.01, inner_z - sz * 0.55), Vector3(0.55, 0.02, 0.55), _mat_metal_dark)

	# Dashed road lane markings (visual only)
	for x_i in range(-22, 23, 4):
		if abs(x_i) < 8:
			continue
		_create_visual_box(
			"RoadDashX_%d" % x_i,
			Vector3(float(x_i), 0.012, 0.0),
			Vector3(2.0, 0.015, 0.18),
			_mat_road_line
		)
	for z_i in range(-16, 17, 4):
		if abs(z_i) < 7:
			continue
		_create_visual_box(
			"RoadDashZ_%d" % z_i,
			Vector3(0.0, 0.012, float(z_i)),
			Vector3(0.18, 0.015, 2.0),
			_mat_road_line
		)

	# Zebra crosswalks at the 4 intersection approaches
	for sx: float in [-1.0, 1.0]:
		var cx := sx * 7.2
		_create_visual_box("StopLineX_%d" % int(sx), Vector3(sx * 8.4, 0.012, 0.0), Vector3(0.22, 0.012, 11.4), _mat_white_paint)
		for si in range(-4, 5):
			_create_visual_box("CrossX_%d_%d" % [int(sx), si], Vector3(cx, 0.012, float(si) * 1.12), Vector3(1.65, 0.012, 0.48), _mat_white_paint)
	for sz: float in [-1.0, 1.0]:
		var cz := sz * 6.0
		_create_visual_box("StopLineZ_%d" % int(sz), Vector3(0.0, 0.012, sz * 7.2), Vector3(14.2, 0.012, 0.22), _mat_white_paint)
		for si in range(-5, 6):
			_create_visual_box("CrossZ_%d_%d" % [int(sz), si], Vector3(float(si) * 1.12, 0.012, cz), Vector3(0.48, 0.012, 1.65), _mat_white_paint)

	# Cast-iron manhole covers on asphalt
	for mpos in [Vector3(-12.0, 0.014, 1.6), Vector3(11.0, 0.014, -1.8), Vector3(1.5, 0.014, 9.5), Vector3(-1.4, 0.014, -9.8)]:
		_create_visual_cylinder("Manhole", mpos, 0.42, 0.025, 14, _mat_metal_dark)


func _build_perimeter_walls() -> void:
	var h := 2.4
	var t := 1.0
	var walls := [
		{ "name": "WallNorth", "pos": Vector3(0.0, h * 0.5, -ARENA_DEPTH * 0.5 - t * 0.5), "sz": Vector3(ARENA_WIDTH + 2.0, h, t), "along_x": true },
		{ "name": "WallSouth", "pos": Vector3(0.0, h * 0.5, ARENA_DEPTH * 0.5 + t * 0.5), "sz": Vector3(ARENA_WIDTH + 2.0, h, t), "along_x": true },
		{ "name": "WallWest", "pos": Vector3(-ARENA_WIDTH * 0.5 - t * 0.5, h * 0.5, 0.0), "sz": Vector3(t, h, ARENA_DEPTH), "along_x": false },
		{ "name": "WallEast", "pos": Vector3(ARENA_WIDTH * 0.5 + t * 0.5, h * 0.5, 0.0), "sz": Vector3(t, h, ARENA_DEPTH), "along_x": false },
	]
	for w in walls:
		var pos: Vector3 = w["pos"]
		var sz: Vector3 = w["sz"]
		_create_box(w["name"], pos, sz, _mat_concrete, false)
		# Concrete coping cap on top of perimeter wall
		_create_visual_box(w["name"] + "_Cap", pos + Vector3(0.0, h * 0.5 + 0.07, 0.0), Vector3(sz.x + 0.16, 0.14, sz.z + 0.16), _mat_roof_trim)
		# Structural pilasters spaced along the wall
		var span: float = sz.x if bool(w["along_x"]) else sz.z
		var count := int(span / 6.5)
		for i in range(count + 1):
			var offset := -span * 0.5 + (float(i) / maxf(1.0, float(count))) * span
			var p_pos := pos + (Vector3(offset, 0.0, 0.0) if bool(w["along_x"]) else Vector3(0.0, 0.0, offset))
			_create_visual_box(w["name"] + "_Pil_%d" % i, p_pos + Vector3(0.0, 0.06, 0.0), Vector3(0.65, h + 0.16, 1.24) if bool(w["along_x"]) else Vector3(1.24, h + 0.16, 0.65), _mat_curb)


func _build_city_buildings() -> void:
	# 4 stylized corner blocks framing alleys & crossroad sightlines (kept moderate height for top-down visibility)
	var building_defs := [
		{ "pos": Vector3(-16.5, 0.0, -12.5), "size": Vector3(11.0, 4.4, 8.5), "col": Color(0.62, 0.43, 0.36), "floors": 2, "seed": 101 },
		{ "pos": Vector3(16.5, 0.0, -12.5), "size": Vector3(11.0, 5.2, 8.5), "col": Color(0.42, 0.49, 0.58), "floors": 2, "seed": 202 },
		{ "pos": Vector3(-16.5, 0.0, 12.5), "size": Vector3(11.0, 5.0, 8.5), "col": Color(0.50, 0.53, 0.46), "floors": 2, "seed": 303 },
		{ "pos": Vector3(16.5, 0.0, 12.5), "size": Vector3(11.0, 4.2, 8.5), "col": Color(0.58, 0.52, 0.42), "floors": 2, "seed": 404 },
	]

	for i in range(building_defs.size()):
		var b: Dictionary = building_defs[i]
		var sz: Vector3 = b["size"]
		var pos: Vector3 = b["pos"]
		var facade_mat := PBRMaterials.make_building_facade("facade_%d" % i, b["col"], int(b["seed"]))
		_create_box(
			"Building_%d" % i,
			pos + Vector3(0.0, sz.y * 0.5, 0.0),
			sz,
			facade_mat,
			false
		)
		_detail_building_architecture(pos, sz, i, int(b["floors"]))
		_add_corner_covers_for_building(pos, sz)


func _detail_building_architecture(pos: Vector3, sz: Vector3, idx: int, floors: int) -> void:
	var vis := Node3D.new()
	vis.name = "BuildingDetail_%d" % idx
	vis.position = pos
	_geometry_root.add_child(vis)

	# Concrete base plinth & corner pilasters
	_add_child_box(vis, Vector3(0.0, 0.34, 0.0), Vector3(sz.x + 0.14, 0.68, sz.z + 0.14), _mat_curb)
	for sx in [-1.0, 1.0]:
		for sz_s in [-1.0, 1.0]:
			_add_child_box(vis, Vector3(sx * (sz.x * 0.5 - 0.18), sz.y * 0.5, sz_s * (sz.z * 0.5 - 0.18)), Vector3(0.52, sz.y + 0.04, 0.52), _mat_curb)

	# Mid-level floor cornice ledge + rooftop parapet rim
	if floors >= 2:
		_add_child_box(vis, Vector3(0.0, sz.y * 0.52, 0.0), Vector3(sz.x + 0.20, 0.18, sz.z + 0.20), _mat_curb)
	var parapet_h := 0.34
	var pw := 0.26
	_add_child_box(vis, Vector3(0.0, sz.y + parapet_h * 0.5, -sz.z * 0.5 + pw * 0.5), Vector3(sz.x + 0.24, parapet_h, pw), _mat_roof_trim)
	_add_child_box(vis, Vector3(0.0, sz.y + parapet_h * 0.5, sz.z * 0.5 - pw * 0.5), Vector3(sz.x + 0.24, parapet_h, pw), _mat_roof_trim)
	_add_child_box(vis, Vector3(-sz.x * 0.5 + pw * 0.5, sz.y + parapet_h * 0.5, 0.0), Vector3(pw, parapet_h, sz.z + 0.24), _mat_roof_trim)
	_add_child_box(vis, Vector3(sz.x * 0.5 - pw * 0.5, sz.y + parapet_h * 0.5, 0.0), Vector3(pw, parapet_h, sz.z + 0.24), _mat_roof_trim)
	# Dark tar roof membrane slightly below parapet
	_add_child_box(vis, Vector3(0.0, sz.y + 0.03, 0.0), Vector3(sz.x - 0.3, 0.06, sz.z - 0.3), _mat_asphalt)

	# Windows on North/South faces
	var cols_x := [-3.4, -1.15, 1.15, 3.4]
	for side_z in [-1.0, 1.0]:
		var wz: float = side_z * (sz.z * 0.5 + 0.02)
		# Ground-floor storefront roller shutter bay in center
		_add_child_box(vis, Vector3(0.0, 1.15, wz), Vector3(2.8, 1.9, 0.08), _mat_shutter)
		_add_child_box(vis, Vector3(0.0, 2.18, wz + side_z * 0.16), Vector3(3.1, 0.16, 0.38), _mat_roof_trim)
		for wx in cols_x:
			# Upper floor window + sill + frame
			var wy := sz.y * 0.74
			var is_lit := _rng.randf() < 0.22
			_add_child_box(vis, Vector3(wx, wy, wz), Vector3(1.25, 1.10, 0.08), _mat_window_lit if is_lit else _mat_glass)
			_add_child_box(vis, Vector3(wx, wy - 0.58, wz + side_z * 0.06), Vector3(1.42, 0.10, 0.16), _mat_curb)
			_add_child_box(vis, Vector3(wx, wy + 0.58, wz + side_z * 0.04), Vector3(1.38, 0.08, 0.12), _mat_roof_trim)
			# Side ground-floor windows
			if absf(wx) > 2.2:
				_add_child_box(vis, Vector3(wx, 1.45, wz), Vector3(1.25, 1.15, 0.08), _mat_glass)
				_add_child_box(vis, Vector3(wx, 0.85, wz + side_z * 0.06), Vector3(1.42, 0.10, 0.16), _mat_curb)

	# Windows on East/West faces
	var cols_z := [-2.2, 0.0, 2.2]
	for side_x in [-1.0, 1.0]:
		var wx_face: float = side_x * (sz.x * 0.5 + 0.02)
		for wz_c in cols_z:
			var wy := sz.y * 0.74
			var is_lit := _rng.randf() < 0.20
			_add_child_box(vis, Vector3(wx_face, wy, wz_c), Vector3(0.08, 1.10, 1.25), _mat_window_lit if is_lit else _mat_glass)
			_add_child_box(vis, Vector3(wx_face + side_x * 0.06, wy - 0.58, wz_c), Vector3(0.16, 0.10, 1.42), _mat_curb)
			_add_child_box(vis, Vector3(wx_face, 1.45, wz_c), Vector3(0.08, 1.15, 1.25), _mat_glass)
			_add_child_box(vis, Vector3(wx_face + side_x * 0.06, 0.85, wz_c), Vector3(0.16, 0.10, 1.42), _mat_curb)

	# Rooftop HVAC units, vent pipe & roof access hatch
	var hvac_x := _rng.randf_range(-2.2, 2.2)
	var hvac_z := _rng.randf_range(-1.4, 1.4)
	_add_child_box(vis, Vector3(hvac_x, sz.y + 0.42, hvac_z), Vector3(1.9, 0.72, 1.4), _mat_concrete)
	_add_child_box(vis, Vector3(hvac_x, sz.y + 0.80, hvac_z), Vector3(1.1, 0.06, 1.1), _mat_metal_dark)
	_add_child_box(vis, Vector3(hvac_x + 1.4, sz.y + 0.22, hvac_z), Vector3(1.1, 0.32, 0.45), _mat_shutter)
	# Roof access penthouse box
	var ph_x := -signf(hvac_x + 0.1) * 2.8
	_add_child_box(vis, Vector3(ph_x, sz.y + 0.55, -1.8), Vector3(2.1, 1.05, 1.9), _mat_curb)
	_add_child_box(vis, Vector3(ph_x, sz.y + 1.10, -1.8), Vector3(2.25, 0.10, 2.05), _mat_roof_trim)


func _build_tactical_street_covers() -> void:
	# Central intersection concrete barriers & sandbags (symmetrical core + slight random shift for replayability)
	var center_covers := [
		{ "kind": "barrier", "pos": Vector3(-4.2, 0.0, -2.5), "rot": 0.25 },
		{ "kind": "barrier", "pos": Vector3(4.2, 0.0, 2.5), "rot": 0.25 },
		{ "kind": "sandbag", "pos": Vector3(-3.8, 0.0, 3.2), "rot": -0.35 },
		{ "kind": "sandbag", "pos": Vector3(3.8, 0.0, -3.2), "rot": -0.35 },
		{ "kind": "crate", "pos": Vector3(0.0, 0.0, 0.0), "rot": _rng.randf_range(-0.4, 0.4) },
	]

	for c in center_covers:
		var jitter := Vector3(_rng.randf_range(-0.55, 0.55), 0.0, _rng.randf_range(-0.55, 0.55))
		_spawn_cover_prop(c["kind"], c["pos"] + jitter, c["rot"])

	# Left & Right approach lane covers (cars, barriers, crates)
	var lane_covers := [
		{ "kind": "car", "pos": Vector3(-11.5, 0.0, -2.2), "rot": _rng.randf_range(-0.2, 0.2), "col": Color(0.68, 0.20, 0.18) },
		{ "kind": "car", "pos": Vector3(11.5, 0.0, 2.2), "rot": PI + _rng.randf_range(-0.2, 0.2), "col": Color(0.20, 0.40, 0.64) },
		{ "kind": "barrier", "pos": Vector3(-13.5, 0.0, 3.8), "rot": 1.3 },
		{ "kind": "barrier", "pos": Vector3(13.5, 0.0, -3.8), "rot": 1.3 },
		{ "kind": "sandbag", "pos": Vector3(-19.0, 0.0, -1.0), "rot": 1.57 },
		{ "kind": "sandbag", "pos": Vector3(19.0, 0.0, 1.0), "rot": 1.57 },
		{ "kind": "crate", "pos": Vector3(-8.5, 0.0, -8.0), "rot": 0.4 },
		{ "kind": "crate", "pos": Vector3(8.5, 0.0, 8.0), "rot": 0.4 },
		{ "kind": "barrier", "pos": Vector3(-8.2, 0.0, 8.2), "rot": -0.5 },
		{ "kind": "barrier", "pos": Vector3(8.2, 0.0, -8.2), "rot": -0.5 },
		# Side-alley flanking covers (North/South avenues)
		{ "kind": "car", "pos": Vector3(-1.8, 0.0, -11.5), "rot": 1.57 + _rng.randf_range(-0.15, 0.15), "col": Color(0.70, 0.56, 0.20) },
		{ "kind": "car", "pos": Vector3(1.8, 0.0, 11.5), "rot": -1.57 + _rng.randf_range(-0.15, 0.15), "col": Color(0.24, 0.50, 0.36) },
		{ "kind": "crate", "pos": Vector3(-15.5, 0.0, -16.8), "rot": 0.2 },
		{ "kind": "crate", "pos": Vector3(15.5, 0.0, 16.8), "rot": 0.2 },
	]

	for lc in lane_covers:
		var jitter := Vector3(_rng.randf_range(-0.45, 0.45), 0.0, _rng.randf_range(-0.45, 0.45))
		var col: Color = lc.get("col", Color(0.5, 0.5, 0.5))
		_spawn_cover_prop(lc["kind"], lc["pos"] + jitter, lc["rot"], col)


func _spawn_cover_prop(kind: String, pos: Vector3, rot_y: float, tint: Color = Color.WHITE) -> void:
	match kind:
		"barrier":
			var sz := Vector3(2.8, 0.92, 0.75)
			var body := _create_collider_only("ConcreteBarrier", pos + Vector3(0.0, sz.y * 0.5, 0.0), sz, rot_y)
			_add_jersey_barrier_visual(body, sz)
			_add_cover_points_around_box(body.global_position, sz, rot_y, CoverPoint.CoverType.LOW)
		"sandbag":
			var sz := Vector3(2.6, 0.86, 0.9)
			var body := _create_collider_only("SandbagWall", pos + Vector3(0.0, sz.y * 0.5, 0.0), sz, rot_y)
			_add_sandbag_wall_visual(body, sz)
			_add_cover_points_around_box(body.global_position, sz, rot_y, CoverPoint.CoverType.LOW)
		"crate":
			var sz := Vector3(1.6, 0.98, 1.6)
			var body := _create_collider_only("SupplyCrate", pos + Vector3(0.0, sz.y * 0.5, 0.0), sz, rot_y)
			_add_crate_visual(body, sz)
			_add_cover_points_around_box(body.global_position, sz, rot_y, CoverPoint.CoverType.LOW)
		"car":
			_spawn_stylized_car(pos, rot_y, tint)


func _add_jersey_barrier_visual(parent: Node3D, sz: Vector3) -> void:
	var h := sz.y
	# Wide base skirt, tapered mid body, narrow upper wall + yellow hazard stripes
	_add_child_box(parent, Vector3(0.0, -h * 0.5 + 0.13, 0.0), Vector3(sz.x, 0.26, sz.z), _mat_concrete)
	_add_child_box(parent, Vector3(0.0, -h * 0.5 + 0.36, 0.0), Vector3(sz.x - 0.04, 0.22, sz.z * 0.72), _mat_concrete)
	_add_child_box(parent, Vector3(0.0, -h * 0.5 + 0.68, 0.0), Vector3(sz.x - 0.06, 0.44, sz.z * 0.44), _mat_concrete)
	# Hazard stripe segments along the top cap
	for xi in [-0.95, 0.0, 0.95]:
		_add_child_box(parent, Vector3(xi, h * 0.5 - 0.03, 0.0), Vector3(0.55, 0.07, sz.z * 0.47), _mat_hazard)
	# Recessed forklift slots at base
	for sx in [-0.7, 0.7]:
		_add_child_box(parent, Vector3(sx, -h * 0.5 + 0.06, 0.0), Vector3(0.32, 0.12, sz.z + 0.02), _mat_metal_dark)


func _add_sandbag_wall_visual(parent: Node3D, sz: Vector3) -> void:
	var rows := 4
	var bag_h := sz.y / float(rows)
	var bag_len := 0.62
	var cols := 4
	for r in rows:
		var y := -sz.y * 0.5 + (float(r) + 0.5) * bag_h
		var row_cols := cols if (r % 2 == 0) else (cols - 1)
		var z_offsets := [-0.20, 0.20] if r < 2 else [0.0]
		for ci in row_cols:
			var bx := (float(ci) - float(row_cols - 1) * 0.5) * bag_len
			for zi in z_offsets.size():
				var bag := MeshInstance3D.new()
				var cap := CapsuleMesh.new()
				cap.radius = bag_h * 0.54
				cap.height = bag_len * 0.96
				cap.radial_segments = 10
				cap.rings = 2
				bag.mesh = cap
				bag.material_override = _mat_sandbag if ((r + ci + zi) % 2 == 0) else _mat_sandbag_alt
				bag.rotation.z = PI * 0.5
				bag.rotation.y = _rng.randf_range(-0.07, 0.07)
				bag.scale = Vector3(1.0, 1.0, 1.65)
				bag.position = Vector3(bx + _rng.randf_range(-0.02, 0.02), y, z_offsets[zi] + _rng.randf_range(-0.02, 0.02))
				parent.add_child(bag)


func _add_crate_visual(parent: Node3D, sz: Vector3) -> void:
	# Core wooden crate box
	_add_child_box(parent, Vector3.ZERO, Vector3(sz.x - 0.10, sz.y - 0.08, sz.z - 0.10), _mat_crate)
	# Frame battens around all 12 edges + lid + pallet skids
	var b := 0.10
	for sx in [-1.0, 1.0]:
		for sz_s in [-1.0, 1.0]:
			_add_child_box(parent, Vector3(sx * (sz.x * 0.5 - b * 0.5), 0.0, sz_s * (sz.z * 0.5 - b * 0.5)), Vector3(b, sz.y, b), _mat_crate_trim)
	for sy: float in [-1.0, 1.0]:
		var y := sy * (sz.y * 0.5 - b * 0.5)
		_add_child_box(parent, Vector3(0.0, y, sz.z * 0.5 - b * 0.5), Vector3(sz.x, b, b), _mat_crate_trim)
		_add_child_box(parent, Vector3(0.0, y, -sz.z * 0.5 + b * 0.5), Vector3(sz.x, b, b), _mat_crate_trim)
		_add_child_box(parent, Vector3(sz.x * 0.5 - b * 0.5, y, 0.0), Vector3(b, b, sz.z), _mat_crate_trim)
		_add_child_box(parent, Vector3(-sz.x * 0.5 + b * 0.5, y, 0.0), Vector3(b, b, sz.z), _mat_crate_trim)
	# Steel corner straps
	for sx in [-1.0, 1.0]:
		_add_child_box(parent, Vector3(sx * 0.45, 0.0, 0.0), Vector3(0.06, sz.y + 0.01, sz.z + 0.01), _mat_metal_dark)


func _spawn_stylized_car(pos: Vector3, rot_y: float, body_color: Color) -> void:
	var car_root := StaticBody3D.new()
	car_root.name = "AbandonedCar"
	car_root.collision_layer = ENV_LAYER
	car_root.collision_mask = 0
	car_root.position = pos
	car_root.rotation.y = rot_y
	_geometry_root.add_child(car_root)

	var body_size := Vector3(1.9, 1.15, 4.1)
	var col_shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = body_size
	col_shape.shape = box_shape
	col_shape.position = Vector3(0.0, body_size.y * 0.5 + 0.15, 0.0)
	car_root.add_child(col_shape)

	var car_mat := _make_mat(body_color, 0.34, 0.28)
	var cabin_trim_mat := _make_mat(body_color.darkened(0.08), 0.36, 0.25)

	# Lower chassis & hood/trunk taper
	_add_child_box(car_root, Vector3(0.0, 0.56, 0.0), Vector3(1.86, 0.58, 3.96), car_mat)
	# Matte bumpers front & rear
	_add_child_box(car_root, Vector3(0.0, 0.36, -2.02), Vector3(1.88, 0.24, 0.16), _mat_metal_dark)
	_add_child_box(car_root, Vector3(0.0, 0.36, 2.02), Vector3(1.88, 0.24, 0.16), _mat_metal_dark)
	# Radiator grille + headlights + taillights
	_add_child_box(car_root, Vector3(0.0, 0.56, -2.0), Vector3(0.92, 0.20, 0.04), _mat_metal_dark)
	for sx in [-0.68, 0.68]:
		_add_child_box(car_root, Vector3(sx, 0.60, -1.99), Vector3(0.32, 0.15, 0.04), _mat_headlight)
		_add_child_box(car_root, Vector3(sx, 0.62, 1.99), Vector3(0.34, 0.14, 0.04), _mat_taillight)

	# Side rub-strip & door seam accent
	for sx in [-0.94, 0.94]:
		_add_child_box(car_root, Vector3(sx, 0.48, 0.0), Vector3(0.04, 0.08, 2.4), _mat_metal_dark)
		# Side mirrors
		_add_child_box(car_root, Vector3(sx * 1.07, 0.92, -0.68), Vector3(0.16, 0.10, 0.12), _mat_metal_dark)

	# Cabin greenhouse (dark glass core + painted roof & pillars)
	_add_child_box(car_root, Vector3(0.0, 1.08, 0.12), Vector3(1.56, 0.48, 1.88), _mat_glass)
	_add_child_box(car_root, Vector3(0.0, 1.34, 0.14), Vector3(1.52, 0.08, 1.66), cabin_trim_mat)
	# Painted A/B/C pillars
	for sx in [-0.75, 0.75]:
		_add_child_box(car_root, Vector3(sx, 1.10, -0.70), Vector3(0.10, 0.50, 0.14), cabin_trim_mat)
		_add_child_box(car_root, Vector3(sx, 1.10, 0.10), Vector3(0.10, 0.50, 0.14), cabin_trim_mat)
		_add_child_box(car_root, Vector3(sx, 1.10, 0.96), Vector3(0.10, 0.50, 0.18), cabin_trim_mat)

	# 4 wheels with rubber tires & alloy rims
	for wx in [-0.88, 0.88]:
		for wz in [-1.25, 1.25]:
			var wheel := MeshInstance3D.new()
			var w_mesh := CylinderMesh.new()
			w_mesh.top_radius = 0.34
			w_mesh.bottom_radius = 0.34
			w_mesh.height = 0.24
			wheel.mesh = w_mesh
			wheel.material_override = _mat_metal_dark
			wheel.rotation.z = PI * 0.5
			wheel.position = Vector3(wx, 0.34, wz)
			car_root.add_child(wheel)

			var rim := MeshInstance3D.new()
			var r_mesh := CylinderMesh.new()
			r_mesh.top_radius = 0.20
			r_mesh.bottom_radius = 0.20
			r_mesh.height = 0.25
			rim.mesh = r_mesh
			rim.material_override = _mat_metal_rim
			rim.rotation.z = PI * 0.5
			rim.position = Vector3(wx, 0.34, wz)
			car_root.add_child(rim)

	_add_cover_points_around_box(pos, body_size, rot_y, CoverPoint.CoverType.LOW)


func _build_street_furniture() -> void:
	# 4 intersection corner streetlights on sidewalks (visual only, safe from NavMesh paths and cover props)
	var poles := [
		{ "pos": Vector3(-8.05, 0.08, -6.45), "arm_dir": Vector3(1.0, 0.0, 0.35) },
		{ "pos": Vector3(8.05, 0.08, -6.45), "arm_dir": Vector3(-1.0, 0.0, 0.35) },
		{ "pos": Vector3(-8.05, 0.08, 6.45), "arm_dir": Vector3(1.0, 0.0, -0.35) },
		{ "pos": Vector3(8.05, 0.08, 6.45), "arm_dir": Vector3(-1.0, 0.0, -0.35) },
	]
	for p in poles:
		_spawn_streetlight(p["pos"], (p["arm_dir"] as Vector3).normalized())

	# Sidewalk bollards near crosswalk edges (visual-only, tucked on curb corner)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_create_visual_cylinder("Bollard", Vector3(sx * 7.85, 0.42, sz * 6.25), 0.08, 0.68, 10, _mat_metal_dark)


func _spawn_streetlight(base_pos: Vector3, arm_dir: Vector3) -> void:
	var pole_h := 5.2
	_create_visual_cylinder("LightPoleBase", base_pos + Vector3(0.0, 0.22, 0.0), 0.14, 0.44, 10, _mat_metal_dark)
	_create_visual_cylinder("LightPoleShaft", base_pos + Vector3(0.0, pole_h * 0.5, 0.0), 0.075, pole_h, 10, _mat_metal_dark)

	var arm_len := 1.4
	var arm := _create_visual_box("LightArm", base_pos + Vector3(0.0, pole_h - 0.1, 0.0) + arm_dir * (arm_len * 0.5), Vector3(0.10, 0.09, arm_len), _mat_metal_dark)
	arm.look_at(base_pos + Vector3(0.0, pole_h - 0.1, 0.0) + arm_dir * (arm_len + 1.0), Vector3.UP)

	var head_pos := base_pos + Vector3(0.0, pole_h - 0.15, 0.0) + arm_dir * arm_len
	_create_visual_box("LightHead", head_pos, Vector3(0.32, 0.10, 0.48), _mat_metal_dark)
	_create_visual_box("LightLens", head_pos + Vector3(0.0, -0.055, 0.0), Vector3(0.24, 0.03, 0.36), _mat_lamp_glow)


func _build_outer_city_backdrop() -> void:
	# Distant skyline blocks outside perimeter walls so the arena feels inside a real city
	var skyline := [
		{ "pos": Vector3(-38.0, 0.0, -24.0), "sz": Vector3(14.0, 11.0, 12.0), "col": Color(0.36, 0.38, 0.42) },
		{ "pos": Vector3(-16.0, 0.0, -32.0), "sz": Vector3(16.0, 9.5, 11.0), "col": Color(0.45, 0.40, 0.38) },
		{ "pos": Vector3(14.0, 0.0, -32.0), "sz": Vector3(15.0, 13.0, 11.0), "col": Color(0.34, 0.40, 0.47) },
		{ "pos": Vector3(38.0, 0.0, -22.0), "sz": Vector3(14.0, 10.0, 13.0), "col": Color(0.44, 0.44, 0.41) },
		{ "pos": Vector3(-39.0, 0.0, 2.0), "sz": Vector3(12.0, 8.5, 15.0), "col": Color(0.42, 0.39, 0.36) },
		{ "pos": Vector3(39.0, 0.0, 3.0), "sz": Vector3(12.0, 12.0, 14.0), "col": Color(0.37, 0.41, 0.45) },
		{ "pos": Vector3(-37.0, 0.0, 26.0), "sz": Vector3(15.0, 10.5, 12.0), "col": Color(0.39, 0.42, 0.44) },
		{ "pos": Vector3(-14.0, 0.0, 32.0), "sz": Vector3(16.0, 14.0, 11.0), "col": Color(0.46, 0.43, 0.39) },
		{ "pos": Vector3(16.0, 0.0, 32.0), "sz": Vector3(15.0, 9.0, 11.0), "col": Color(0.38, 0.42, 0.48) },
		{ "pos": Vector3(38.0, 0.0, 25.0), "sz": Vector3(14.0, 11.5, 12.0), "col": Color(0.43, 0.40, 0.37) },
	]
	for idx in skyline.size():
		var sb: Dictionary = skyline[idx]
		var sz: Vector3 = sb["sz"]
		var pos: Vector3 = sb["pos"]
		var fmat := PBRMaterials.make_building_facade("skyline_%d" % idx, sb["col"], 900 + idx * 13)
		_create_visual_box("Skyline_%d" % idx, pos + Vector3(0.0, sz.y * 0.5, 0.0), sz, fmat)
		_create_visual_box("SkylineRoof_%d" % idx, pos + Vector3(0.0, sz.y + 0.18, 0.0), Vector3(sz.x + 0.35, 0.36, sz.z + 0.35), _mat_roof_trim)
		# Dark window bands on outer facades
		var tiers := int(sz.y / 3.0)
		for t in range(1, tiers):
			var wy := float(t) * 2.7
			_create_visual_box("SkylineBand_%d_%d" % [idx, t], pos + Vector3(0.0, wy, 0.0), Vector3(sz.x + 0.06, 0.85, sz.z + 0.06), _mat_glass)


func _add_cover_points_around_box(center: Vector3, size: Vector3, rot_y: float, c_type: CoverPoint.CoverType) -> void:
	var basis := Basis(Vector3.UP, rot_y)
	var offset_margin := 0.85
	var local_offsets := [
		{ "off": Vector3(0.0, 0.0, size.z * 0.5 + offset_margin), "prot": Vector3(0.0, 0.0, -1.0) },
		{ "off": Vector3(0.0, 0.0, -size.z * 0.5 - offset_margin), "prot": Vector3(0.0, 0.0, 1.0) },
		{ "off": Vector3(size.x * 0.5 + offset_margin, 0.0, 0.0), "prot": Vector3(-1.0, 0.0, 0.0) },
		{ "off": Vector3(-size.x * 0.5 - offset_margin, 0.0, 0.0), "prot": Vector3(1.0, 0.0, 0.0) },
	]
	for item in local_offsets:
		var off: Vector3 = item["off"]
		var prot: Vector3 = item["prot"]
		var world_pos := Vector3(center.x, 0.0, center.z) + basis * off
		if abs(world_pos.x) > ARENA_WIDTH * 0.47 or abs(world_pos.z) > ARENA_DEPTH * 0.47:
			continue
		var prot_dir: Vector3 = (basis * prot).normalized()
		_spawn_cover_point(world_pos, prot_dir, c_type)


func _add_corner_covers_for_building(b_center: Vector3, b_size: Vector3) -> void:
	var hx := b_size.x * 0.5 + 0.9
	var hz := b_size.z * 0.5 + 0.9
	var corners := [
		{ "off": Vector3(-hx, 0.0, -hz), "prot": Vector3(1.0, 0.0, 1.0) },
		{ "off": Vector3(hx, 0.0, -hz), "prot": Vector3(-1.0, 0.0, 1.0) },
		{ "off": Vector3(-hx, 0.0, hz), "prot": Vector3(1.0, 0.0, -1.0) },
		{ "off": Vector3(hx, 0.0, hz), "prot": Vector3(-1.0, 0.0, -1.0) },
	]
	for c in corners:
		var off: Vector3 = c["off"]
		var prot: Vector3 = c["prot"]
		var world_pos := Vector3(b_center.x, 0.0, b_center.z) + off
		if abs(world_pos.x) > ARENA_WIDTH * 0.47 or abs(world_pos.z) > ARENA_DEPTH * 0.47:
			continue
		_spawn_cover_point(world_pos, prot.normalized(), CoverPoint.CoverType.HIGH)


func _spawn_cover_point(world_pos: Vector3, prot_dir: Vector3, c_type: CoverPoint.CoverType) -> void:
	var cp := CoverPoint.new()
	cp.position = world_pos
	cp.protection_dir = prot_dir
	cp.cover_type = c_type
	_cover_root.add_child(cp)
	_cover_points.append(cp)


func _create_collider_only(node_name: String, pos: Vector3, size: Vector3, rot_y: float = 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_layer = ENV_LAYER
	body.collision_mask = 0
	body.position = pos
	body.rotation.y = rot_y
	_geometry_root.add_child(body)

	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	return body


func _create_box(node_name: String, pos: Vector3, size: Vector3, mat: Material, _is_cover: bool = false, rot_y: float = 0.0) -> StaticBody3D:
	var body := _create_collider_only(node_name, pos, size, rot_y)

	var mesh_inst := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_inst.mesh = mesh
	mesh_inst.material_override = mat
	body.add_child(mesh_inst)
	return body


func _add_child_box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mesh_inst := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_inst.mesh = mesh
	mesh_inst.material_override = mat
	mesh_inst.position = pos
	parent.add_child(mesh_inst)
	return mesh_inst


func _create_visual_box(node_name: String, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mesh_inst := MeshInstance3D.new()
	mesh_inst.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_inst.mesh = mesh
	mesh_inst.material_override = mat
	mesh_inst.position = pos
	_geometry_root.add_child(mesh_inst)
	return mesh_inst


func _create_visual_cylinder(node_name: String, pos: Vector3, radius: float, height: float, segs: int, mat: Material) -> MeshInstance3D:
	var mesh_inst := MeshInstance3D.new()
	mesh_inst.name = node_name
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = segs
	mesh_inst.mesh = mesh
	mesh_inst.material_override = mat
	mesh_inst.position = pos
	_geometry_root.add_child(mesh_inst)
	return mesh_inst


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
