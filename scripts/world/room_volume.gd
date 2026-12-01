class_name RoomVolume
extends Area3D
## Thể tích một phòng/hành lang trong trại (chỉ dữ liệu + hộp bao, không giám sát vật lý).

var room_id := ""
var building_id := ""
## Điểm đứng hai bên mỗi khung cửa (tâm khung cửa lùi ra 0.8m mỗi phía).
var entry_points := PackedVector3Array()
var bounds := AABB()


func setup(p_room_id: String, p_building_id: String, p_bounds: AABB, p_entry_points: PackedVector3Array) -> void:
	room_id = p_room_id
	building_id = p_building_id
	bounds = p_bounds
	entry_points = p_entry_points
	name = "Room_%s" % p_room_id
	monitoring = false
	monitorable = false
	collision_layer = 0
	collision_mask = 0
	position = bounds.get_center()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = bounds.size
	cs.shape = shape
	add_child(cs)


func contains_point(p: Vector3) -> bool:
	return bounds.has_point(p)
