extends RefCounted
## Synchronous procedural PBR material & texture generator for urban/tactical surfaces.
## Uses FastNoiseLite + Image.bump_map_to_normal_map with world-space triplanar mapping
## so boxes, roads, walls, and barriers show weathered surface grain without UV stretching.

static var _cache: Dictionary = {}


static func clear_cache() -> void:
	_cache.clear()


static func make_weathered_material(
	key: String,
	base_color: Color,
	roughness_base: float = 0.85,
	metallic: float = 0.0,
	noise_freq: float = 0.045,
	color_var: float = 0.08,
	bump_strength: float = 2.2,
	triplanar_scale: float = 0.45,
	fractal_octaves: int = 4,
	seed_val: int = 101
) -> StandardMaterial3D:
	if _cache.has(key):
		return _cache[key] as StandardMaterial3D

	var size := 256
	var noise := FastNoiseLite.new()
	noise.seed = seed_val
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = noise_freq
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = fractal_octaves
	noise.fractal_lacunarity = 2.1
	noise.fractal_gain = 0.52

	var h_img := noise.get_seamless_image(size, size, false, false, 0.15)
	var albedo_img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var rough_img := Image.create(size, size, false, Image.FORMAT_L8)

	for y in size:
		for x in size:
			var n := h_img.get_pixel(x, y).r # 0..1
			var delta := (n - 0.5) * 2.0 * color_var
			var col := Color(
				clampf(base_color.r + delta, 0.0, 1.0),
				clampf(base_color.g + delta, 0.0, 1.0),
				clampf(base_color.b + delta, 0.0, 1.0),
				1.0
			)
			albedo_img.set_pixel(x, y, col)
			var rv := clampf(roughness_base + (0.5 - n) * 0.18, 0.08, 1.0)
			rough_img.set_pixel(x, y, Color(rv, rv, rv, 1.0))

	albedo_img.generate_mipmaps()
	rough_img.generate_mipmaps()

	var norm_img := h_img.duplicate() as Image
	norm_img.bump_map_to_normal_map(bump_strength)
	norm_img.generate_mipmaps()

	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(albedo_img)
	mat.roughness = 1.0
	mat.roughness_texture = ImageTexture.create_from_image(rough_img)
	mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	mat.metallic = metallic
	mat.normal_enabled = true
	mat.normal_texture = ImageTexture.create_from_image(norm_img)
	mat.normal_scale = 0.85
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3(triplanar_scale, triplanar_scale, triplanar_scale)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

	_cache[key] = mat
	return mat


## Generates a weathered masonry/panel facade material with subtle horizontal floor courses.
static func make_building_facade(key: String, base_color: Color, seed_val: int = 404) -> StandardMaterial3D:
	if _cache.has(key):
		return _cache[key] as StandardMaterial3D

	var size := 256
	var noise := FastNoiseLite.new()
	noise.seed = seed_val
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.055
	noise.fractal_octaves = 4

	var h_img := noise.get_seamless_image(size, size, false, false, 0.15)
	var albedo_img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var bump_img := Image.create(size, size, false, Image.FORMAT_L8)

	for y in size:
		var course_seam := 1.0 if (y % 32 == 0 or y % 32 == 1) else 0.0
		var row_idx := int(y / 32)
		for x in size:
			var brick_seam := 1.0 if ((x + (row_idx % 2) * 32) % 64 == 0) else 0.0
			var seam := maxf(course_seam * 0.7, brick_seam * 0.45)
			var n := h_img.get_pixel(x, y).r
			var grime := (1.0 - float(y) / float(size)) * 0.04
			var delta := (n - 0.5) * 0.11 - seam * 0.10 - grime
			var col := Color(
				clampf(base_color.r + delta, 0.0, 1.0),
				clampf(base_color.g + delta, 0.0, 1.0),
				clampf(base_color.b + delta, 0.0, 1.0),
				1.0
			)
			albedo_img.set_pixel(x, y, col)
			var bh := clampf(n * 0.85 - seam * 0.35, 0.0, 1.0)
			bump_img.set_pixel(x, y, Color(bh, bh, bh, 1.0))

	albedo_img.generate_mipmaps()
	bump_img.bump_map_to_normal_map(2.6)
	bump_img.generate_mipmaps()

	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(albedo_img)
	mat.roughness = 0.86
	mat.normal_enabled = true
	mat.normal_texture = ImageTexture.create_from_image(bump_img)
	mat.normal_scale = 0.9
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3(0.38, 0.38, 0.38)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

	_cache[key] = mat
	return mat


## Enhances an imported GLB node tree's surface materials with subtle procedural normal detail.
static func enhance_imported_materials(root: Node, bump_scale: float = 0.35) -> void:
	var norm_mat := make_weathered_material("glb_grain", Color(0.5, 0.5, 0.5), 0.8, 0.0, 0.08, 0.04, 1.4, 0.8, 3, 707)
	var norm_tex := norm_mat.normal_texture
	_walk_meshes(root, norm_tex, bump_scale)


static func _walk_meshes(node: Node, norm_tex: Texture2D, bump_scale: float) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh:
			for s_idx in mi.mesh.get_surface_count():
				var base_mat := mi.get_active_material(s_idx)
				if base_mat is StandardMaterial3D:
					var m := (base_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					if not m.normal_enabled and m.albedo_texture == null:
						m.normal_enabled = true
						m.normal_texture = norm_tex
						m.normal_scale = bump_scale
						m.uv1_triplanar = true
						m.uv1_world_triplanar = true
						m.uv1_scale = Vector3(0.75, 0.75, 0.75)
					mi.set_surface_override_material(s_idx, m)
	for c in node.get_children():
		_walk_meshes(c, norm_tex, bump_scale)
