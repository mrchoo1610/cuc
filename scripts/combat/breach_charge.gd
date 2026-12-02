class_name BreachCharge
extends Node3D
## Placed explosive charge on a Door; breaches the door and stuns enemies within 6.5 m for 1.5 s.

const ENV_BIT := 1
const STUN_RADIUS := 6.5
const STUN_DURATION := 1.5

var _door: Door = null
var _planter: Node = null
var _battle_manager: Node = null
var _vfx_parent: Node = null
var _fuse := 0.9
var _mesh: MeshInstance3D = null


static func plant(
	parent: Node,
	door: Door,
	planter: Node,
	battle_manager: Node,
	vfx_parent: Node,
	fuse: float = 0.9
) -> BreachCharge:
	var bc := BreachCharge.new()
	parent.add_child(bc)
	bc.global_position = door.door_pos + Vector3(0.0, 1.1, 0.0)
	bc._door = door
	bc._planter = planter
	bc._battle_manager = battle_manager
	bc._vfx_parent = vfx_parent if vfx_parent else parent
	bc._fuse = fuse
	bc._build_visual()
	return bc


func _build_visual() -> void:
	_mesh = MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.18, 0.24, 0.06)
	_mesh.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.18, 0.18, 0.20)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.2, 0.1)
	mat.emission_energy_multiplier = 1.6
	_mesh.material_override = mat
	add_child(_mesh)


func _physics_process(delta: float) -> void:
	_fuse -= delta
	if _fuse <= 0.0:
		_detonate()


func _detonate() -> void:
	if _door and is_instance_valid(_door):
		_door.breach(_vfx_parent)
	if _vfx_parent and is_instance_valid(_vfx_parent):
		ImpactVFX.spawn(_vfx_parent, global_position, Vector3.UP, ImpactVFX.Kind.FLASHBANG)

	var planter_team := int(_planter.get("team")) if (_planter and is_instance_valid(_planter)) else 0
	var stunned := 0
	for node in get_tree().get_nodes_in_group("squad_bots"):
		if not is_instance_valid(node) or not node.has_method("is_alive") or not node.is_alive():
			continue
		if int(node.get("team")) == planter_team:
			continue
		var bot := node as Node3D
		if global_position.distance_to(bot.global_position) <= STUN_RADIUS:
			if node.has_method("apply_flashbang"):
				node.apply_flashbang(STUN_DURATION, _planter)
				stunned += 1
			if node.has_method("apply_suppression"):
				node.apply_suppression(0.85, _planter, (bot.global_position - global_position).normalized())

	if _battle_manager:
		var g = _battle_manager.get("garrison")
		if g != null and g.has_method("on_gunshot"):
			g.on_gunshot(global_position, 42.0, _planter)
		if _battle_manager.has_method("record_event"):
			_battle_manager.record_event(_planter, "door_breached", {"stunned": stunned})
	queue_free()
