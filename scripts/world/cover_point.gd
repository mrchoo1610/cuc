class_name CoverPoint
extends Marker3D

enum CoverType {
	LOW,
	HIGH,
}

## Hướng từ điểm núp hướng thẳng vào vật cản (dùng để kiểm tra hướng che chắn).
@export var protection_dir: Vector3 = Vector3.FORWARD
@export var cover_type: CoverType = CoverType.LOW

var occupant: Node = null
var _debug_mesh: MeshInstance3D = null


func _ready() -> void:
	add_to_group("cover_points")
	_create_debug_visual()


func is_available(requester: Node = null) -> bool:
	if occupant == null or not is_instance_valid(occupant):
		occupant = null
		return true
	if occupant == requester:
		return true
	if occupant.has_method("is_alive") and not occupant.is_alive():
		occupant = null
		return true
	return false


func reserve(bot: Node) -> bool:
	if not is_available(bot):
		return false
	occupant = bot
	return true


func release(bot: Node) -> void:
	if occupant == bot:
		occupant = null


func protects_from(threat_world_pos: Vector3) -> bool:
	var to_threat := threat_world_pos - global_position
	to_threat.y = 0.0
	if to_threat.length_squared() < 0.01:
		return false
	var dir := to_threat.normalized()
	return dir.dot(protection_dir.normalized()) > 0.35


func set_overlay_visible(visible_state: bool) -> void:
	if _debug_mesh:
		_debug_mesh.visible = visible_state
		var mat := _debug_mesh.material_override as StandardMaterial3D
		if mat:
			if occupant != null and is_instance_valid(occupant):
				mat.albedo_color = Color(1.0, 0.72, 0.15, 0.75)
			else:
				mat.albedo_color = Color(0.2, 0.9, 0.55, 0.55)


func _create_debug_visual() -> void:
	_debug_mesh = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.28
	cyl.bottom_radius = 0.28
	cyl.height = 0.08
	_debug_mesh.mesh = cyl
	_debug_mesh.position = Vector3(0.0, 0.06, 0.0)
	_debug_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.2, 0.9, 0.55, 0.55)
	_debug_mesh.material_override = mat
	_debug_mesh.visible = false
	add_child(_debug_mesh)
