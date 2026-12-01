class_name SquadBot
extends CharacterBody3D

enum Role {
	RIFLEMAN,
	BREACHER,
	SUPPORT,
	MARKSMAN,
	MEDIC,
}

enum State {
	SEEK_COVER,
	COMBAT_COVER,
	FLANKING,
	RELOADING,
	DEAD,
}

enum BodyPart {
	HEAD,
	TORSO,
	ARM_R,
	ARM_L,
	LEG,
}

const MOVE_TEMPO := 0.7 # movement speed multiplier
const FIRE_TEMPO := 1.6 # fire interval multiplier (>1 = slower fire)
const PAUSE_TEMPO := 1.6 # longer pause between bursts
const BANDAGE_TIME := 3.5 # seconds of uninterrupted bandaging to stop bleeding
const BANDAGE_MAX_SUPPRESSION := 0.7 # to start bandaging
const BANDAGE_KEEP_SUPPRESSION := 0.92 # to keep bandaging
const ENV_BIT := 1
const UNIT_BIT := 4
const PROJECTILE_SCENE := preload("res://scenes/combat/projectile.tscn")
const SWAT_GLB := preload("res://assets/models/units/swat.glb")
const SOLDIER_GLB := preload("res://assets/models/units/soldier.glb")
const AR_GLB := preload("res://assets/models/weapons/ar_1.glb")
const SMG_GLB := preload("res://assets/models/weapons/smg_1.glb")
const SHOTGUN_GLB := preload("res://assets/models/weapons/shotgun_1.glb")
const LMG_GLB := preload("res://assets/models/weapons/lmg_1.glb")
const DMR_GLB := preload("res://assets/models/weapons/dmr_1.glb")
const PISTOL_GLB := preload("res://assets/models/weapons/pistol_1.glb")

const WEAPON_SCENES := {
	"ar": AR_GLB,
	"smg": SMG_GLB,
	"shotgun": SHOTGUN_GLB,
	"lmg": LMG_GLB,
	"dmr": DMR_GLB,
	"pistol": PISTOL_GLB,
}

@export var team: int = 0 # 0 = Alpha (Blue), 1 = Bravo (Red)
@export var bot_name: String = "Alpha-1"
@export var role: Role = Role.RIFLEMAN
@export var unit_model: String = "" # "swat" or "soldier" (auto by team if empty)
@export var weapon_model: String = "" # "ar" or "smg" (auto by team if empty)
@export var ready_hold_mode: bool = false

var move_speed := 4.6
var base_spread := 0.030
var fire_interval := 0.14
var burst_min := 3
var burst_max := 4
var mag_size := 30
var ammo := 30
var damage := 24.0
var preferred_range := 14.5
var projectile_speed := 60.0
var suppression_power := 1.0
var armor_pen := 0.25
var vision_range := 48.0
var move_spread_penalty := 0.020
var suppression_resist := 0.0
var suppression_recovery := 1.0
var helmet_deflect := 0.30
var torso_plate_left := 0
var bandage_time := BANDAGE_TIME
var flashbangs_left := 0
var medkits_left := 0
var class_tag := "AR"
var class_label := "Assaulter"
var reload_duration := 1.75 # seconds for the next reload (set per weapon + kind in _start_reload)
var spare_mags: Array[int] = [] # rounds in each spare magazine (partly used magazines are kept)
var out_of_ammo := false
var using_sidearm := false
var reload_is_tactical := false
var _weapon_spec: Dictionary = {}
var _class_spec: Dictionary = {}

# 1-life realistic anatomical trauma states (no HP bar)
var head_hits := 0
var torso_hits := 0
var abdomen_hits := 0
var arm_r_hits := 0
var arm_l_hits := 0
var leg_hits := 0
var abdomen_injured := false
var arm_injured := false
var disarmed := false
var crawling := false
var immobilized := false
var bleeding := false
var bleed_timer := 0.0
var bandaging := false
var _bandage_progress := 0.0
var stumble_timer := 0.0
var stun_timer := 0.0
var _bleed_vfx_timer := 0.0
var _limp_phase := 0.0
var _last_attacker: Node = null
var _hitbox_areas: Array[AnatomicalHitbox] = []
var _hitbox_rids: Array[RID] = []

var state: State = State.SEEK_COVER
var suppression := 0.0 # 0.0 .. 1.0
var is_in_cover := false

var _current_cover: CoverPoint = null
var _target_enemy: SquadBot = null
var _last_known_enemy_pos := Vector3.ZERO
var _last_seen_timer := 99.0
var _no_los_timer := 0.0

var _burst_remaining := 0
var _fire_cooldown := 0.0
var _burst_pause := 0.0
var _reload_timer := 0.0
var _reload_total := 1.75
var _rethink_timer := 0.0
var _hit_flash_timer := 0.0
var _death_tilt := 0.0
var _tactical_overlay := false
var match_outcome := 0 # 0 = ongoing, 1 = victory, -1 = defeat


func set_match_outcome(outcome: int) -> void:
	match_outcome = outcome

var _battle_manager: Node = null
var _arena: Node3D = null
var _projectile_parent: Node = null
var _vfx_parent: Node = null
var _team_color := Color(0.22, 0.56, 0.98)
var _glb_char: Node3D = null
var _weapon_node: Node3D = null
var _team_ring: MeshInstance3D = null
var _recoil_offset := 0.0
var _breath_phase := 0.0
var _animator: BotAnimator = null
var _evade_pressure := 0.0
var _dodge_timer := 0.0
var _dodge_cooldown := 0.0
var _dodge_dir := Vector3.ZERO
var _strafe_offset := 0.0
var _strafe_timer := 0.0
var _avoid_cover: CoverPoint = null
var _avoid_cover_timer := 0.0
var _flank_push_timer := 0.0
var _stalemate_push_cd := 0.0
var _pinned_duck_timer := 0.0
var _cover_stuck_timer := 0.0
var _cover_progress_pos := Vector3.ZERO
var _burst_shots_fired := 0
var _has_intel := false
var _has_visual_los := false
var _intel_age := 99.0
var _alert_timer := 0.0
var _radio_cd := 0.0
var _target_disarmed_known := false
var _has_search_target := false
var _search_target := Vector3.ZERO
var _visited_search_pts: Array[Vector3] = []
var _last_death_cause := ""
var _last_hit_local_dir := Vector3.ZERO
var _flash_cd := 0.0
var _assist_target: SquadBot = null
var _treating_ally := false
var _assisting_suppress := false

@onready var _nav_agent: NavigationAgent3D = $NavigationAgent3D
@onready var _visual_root: Node3D = $VisualRoot
@onready var _placeholder_rig: Node3D = $VisualRoot/PlaceholderRig
@onready var _muzzle_point: Marker3D = $VisualRoot/MuzzlePoint
@onready var _body_mesh: MeshInstance3D = $VisualRoot/PlaceholderRig/Torso
@onready var _helmet_mesh: MeshInstance3D = $VisualRoot/PlaceholderRig/Helmet
@onready var _status_label: Label3D = $OverheadUI/StatusLabel
@onready var _aim_line: MeshInstance3D = $TacticalAimLine
@onready var _collider: CollisionShape3D = $CollisionShape3D


func setup(
	p_team: int,
	p_name: String,
	p_role: Role,
	p_battle_manager: Node,
	p_arena: Node3D,
	p_proj_parent: Node,
	p_vfx_parent: Node
) -> void:
	team = p_team
	bot_name = p_name
	role = p_role
	_battle_manager = p_battle_manager
	_arena = p_arena
	_projectile_parent = p_proj_parent
	_vfx_parent = p_vfx_parent
	_apply_role_stats()


func _ready() -> void:
	add_to_group("squad_bots")
	_breath_phase = randf_range(0.0, TAU)
	if _collider and _collider.shape:
		_collider.shape = _collider.shape.duplicate()
	_apply_role_stats()
	_build_glb_character_and_weapon()
	_apply_team_visuals()
	_nav_agent.velocity_computed.connect(_on_nav_velocity_computed)
	_nav_agent.path_desired_distance = maxf(_nav_agent.path_desired_distance, 0.85)
	_nav_agent.target_desired_distance = maxf(_nav_agent.target_desired_distance, 0.75)
	_nav_agent.max_speed = move_speed
	_rethink_timer = randf_range(0.05, 0.35)
	_update_overhead_ui()


func set_ready_hold(enabled: bool) -> void:
	ready_hold_mode = enabled
	if not enabled:
		_rethink_timer = 0.05
	_update_overhead_ui()


func assign_initial_cover(cp: CoverPoint) -> void:
	if cp == null:
		return
	if _current_cover and is_instance_valid(_current_cover):
		_current_cover.release(self)
	_current_cover = cp
	_current_cover.reserve(self)
	is_in_cover = true
	state = State.COMBAT_COVER


func _resolve_models() -> void:
	if unit_model == "":
		unit_model = "swat" if team == 0 else "soldier"
	if weapon_model == "":
		weapon_model = SwatClasses.default_weapon_for(Role.keys()[role], unit_model)


func _apply_role_stats() -> void:
	_resolve_models()
	var role_name: String = Role.keys()[role]
	_class_spec = SwatClasses.get_spec(role_name)
	_weapon_spec = WeaponSpecs.get_spec(weapon_model)

	class_tag = String(_class_spec.get("tag", "AR"))
	class_label = String(_class_spec.get("label", "Assaulter"))
	move_speed = float(_class_spec.get("move_speed", 4.6)) * MOVE_TEMPO
	preferred_range = float(_class_spec.get("preferred_range", 14.5))
	vision_range = float(_class_spec.get("vision_range", 48.0))
	move_spread_penalty = float(_class_spec.get("move_spread_penalty", 0.020))
	suppression_resist = float(_class_spec.get("suppression_resist", 0.0))
	suppression_recovery = float(_class_spec.get("suppression_recovery", 1.0))
	helmet_deflect = clampf(float(_class_spec.get("helmet_deflect", 0.30)) + (0.10 if unit_model == "swat" else 0.0), 0.0, 0.85)
	torso_plate_left = int(_class_spec.get("torso_plate_hits", 0))
	bandage_time = BANDAGE_TIME * float(_class_spec.get("bandage_time_mult", 1.0))
	flashbangs_left = int(_class_spec.get("flashbangs", 0))
	medkits_left = int(_class_spec.get("medkits", 0))

	# Weapon ballistics & fire tempo come from WeaponSpecs, independent of class.
	_apply_weapon_stats()

	if _nav_agent:
		_nav_agent.max_speed = move_speed
	_setup_ammunition()


func _apply_weapon_stats() -> void:
	_weapon_spec = WeaponSpecs.get_spec(weapon_model)
	damage = float(_weapon_spec.get("damage", 24.0))
	base_spread = float(_weapon_spec.get("base_spread", 0.030))
	fire_interval = float(_weapon_spec.get("fire_interval", 0.14)) * FIRE_TEMPO
	burst_min = int(_weapon_spec.get("burst_min", 3))
	burst_max = int(_weapon_spec.get("burst_max", 4))
	projectile_speed = float(_weapon_spec.get("projectile_speed", 60.0))
	suppression_power = float(_weapon_spec.get("suppression_power", 1.0))
	armor_pen = float(_weapon_spec.get("armor_pen", 0.25))


## Loads magazine size, spare magazines and reload times from WeaponSpecs for the resolved weapon.
func _setup_ammunition() -> void:
	_weapon_spec = WeaponSpecs.get_spec(weapon_model)
	mag_size = WeaponSpecs.mag_capacity(weapon_model, role == Role.SUPPORT)
	ammo = mag_size + (1 if bool(_weapon_spec["chambered"]) else 0)
	spare_mags.clear()
	for _i in int(_weapon_spec["spare_mags"]):
		spare_mags.append(mag_size)
	out_of_ammo = false


func total_rounds() -> int:
	var n := ammo
	for m in spare_mags:
		n += m
	return n


func _apply_team_visuals() -> void:
	_team_color = Color(0.20, 0.56, 0.98) if team == 0 else Color(0.95, 0.34, 0.24)
	if _body_mesh:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = _team_color
		mat.roughness = 0.72
		_body_mesh.material_override = mat
	if _helmet_mesh:
		var h_mat := StandardMaterial3D.new()
		h_mat.albedo_color = _team_color.darkened(0.28)
		h_mat.roughness = 0.65
		_helmet_mesh.material_override = h_mat
	if _team_ring:
		var r_mat := StandardMaterial3D.new()
		r_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		r_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		r_mat.albedo_color = Color(_team_color.r, _team_color.g, _team_color.b, 0.78)
		_team_ring.material_override = r_mat


func _build_glb_character_and_weapon() -> void:
	_resolve_models()
	var u_choice := unit_model
	_setup_ammunition()

	var char_scene := SWAT_GLB if u_choice == "swat" else SOLDIER_GLB

	if char_scene:
		_glb_char = char_scene.instantiate() as Node3D
		_glb_char.rotation.y = PI
		_visual_root.add_child(_glb_char)
		if _placeholder_rig:
			_placeholder_rig.visible = false
		_animator = BotAnimator.new()
		_animator.bind(_glb_char, u_choice)
		_animator.update(0.25, Vector3.ZERO, move_speed, false, false, false, false, false, false, false, false, false)
		_build_anatomical_hitboxes(_animator.get_skeleton())
		_attach_class_gear(_animator.get_skeleton())

	_attach_weapon_model(weapon_model)

	# Ground team ring for instant visual team identification
	_team_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.52
	torus.rings = 20
	torus.ring_segments = 8
	_team_ring.mesh = torus
	_team_ring.position = Vector3(0.0, 0.03, 0.0)
	_team_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_team_ring)


func _attach_weapon_model(w_kind: String) -> void:
	var m_kind := WeaponSpecs.model_kind(w_kind)
	var v_kind := WeaponSpecs.visual_kind(w_kind)
	var weap_scene: PackedScene = WEAPON_SCENES.get(m_kind, AR_GLB)
	if weap_scene == null:
		return
	var node := weap_scene.instantiate() as Node3D
	_weapon_node = node
	if _animator:
		_animator.attach_weapon(_weapon_node, v_kind)
	else:
		_weapon_node.position = Vector3(0.09, 1.23, -0.36)
		_weapon_node.rotation_degrees = Vector3(0.0, 90.0, 0.0)
		_weapon_node.scale = Vector3(0.55, 0.55, 0.55)
		_visual_root.add_child(_weapon_node)


func _attach_class_gear(sk: Skeleton3D) -> void:
	if sk == null:
		return
	var badge_col: Color = _class_spec.get("badge_color", Color(0.32, 0.68, 1.0))
	var badge_mat := StandardMaterial3D.new()
	badge_mat.albedo_color = badge_col
	badge_mat.roughness = 0.55

	# Tactical class armband on LeftUpperArm for instant class color readability.
	if sk.find_bone("LeftUpperArm") >= 0:
		var arm_att := BoneAttachment3D.new()
		arm_att.name = "ClassArmband"
		arm_att.bone_name = "LeftUpperArm"
		sk.add_child(arm_att)
		var band := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.078
		cyl.bottom_radius = 0.078
		cyl.height = 0.075
		band.mesh = cyl
		band.position = Vector3(0.0, 0.13, 0.0)
		band.material_override = badge_mat
		arm_att.add_child(band)

	var chest_idx := sk.find_bone("UpperChest")
	if chest_idx >= 0:
		var chest_att := BoneAttachment3D.new()
		chest_att.name = "ClassChestGear"
		chest_att.bone_name = "UpperChest"
		sk.add_child(chest_att)
		var dark_mat := StandardMaterial3D.new()
		dark_mat.albedo_color = Color(0.16, 0.18, 0.20)
		dark_mat.roughness = 0.78

		match role:
			Role.BREACHER:
				# Reinforced chest plate + shoulder pads
				var plate := _make_gear_box(Vector3(0.28, 0.24, 0.06), Vector3(0.0, 0.06, 0.14), dark_mat)
				chest_att.add_child(plate)
				chest_att.add_child(_make_gear_box(Vector3(0.11, 0.12, 0.14), Vector3(0.21, 0.13, 0.0), badge_mat))
				chest_att.add_child(_make_gear_box(Vector3(0.11, 0.12, 0.14), Vector3(-0.21, 0.13, 0.0), badge_mat))
			Role.SUPPORT:
				# Heavy ammo backpack on back
				chest_att.add_child(_make_gear_box(Vector3(0.28, 0.30, 0.16), Vector3(0.0, 0.05, -0.19), dark_mat))
				chest_att.add_child(_make_gear_box(Vector3(0.22, 0.06, 0.03), Vector3(0.0, 0.12, -0.27), badge_mat))
			Role.MEDIC:
				# White medkit pack with red cross stripe
				var med_mat := StandardMaterial3D.new()
				med_mat.albedo_color = Color(0.92, 0.94, 0.96)
				med_mat.roughness = 0.65
				var red_mat := StandardMaterial3D.new()
				red_mat.albedo_color = Color(0.90, 0.16, 0.16)
				red_mat.roughness = 0.55
				chest_att.add_child(_make_gear_box(Vector3(0.24, 0.24, 0.12), Vector3(0.0, 0.04, -0.17), med_mat))
				chest_att.add_child(_make_gear_box(Vector3(0.14, 0.04, 0.02), Vector3(0.0, 0.04, -0.235), red_mat))
				chest_att.add_child(_make_gear_box(Vector3(0.04, 0.14, 0.02), Vector3(0.0, 0.04, -0.235), red_mat))

	if role == Role.MARKSMAN and sk.find_bone("Head") >= 0:
		var head_att := BoneAttachment3D.new()
		head_att.name = "ClassHeadGear"
		head_att.bone_name = "Head"
		sk.add_child(head_att)
		head_att.add_child(_make_gear_box(Vector3(0.22, 0.04, 0.22), Vector3(0.0, 0.19, 0.0), badge_mat))


func _make_gear_box(sz: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = sz
	m.mesh = b
	m.position = pos
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return m


func _pose_combat_arms(char_root: Node3D) -> void:
	var sk := char_root.find_child("Skeleton3D", true, false) as Skeleton3D
	if sk == null:
		return
	var arm := sk.get_parent() as Node3D
	var rn := arm.get_parent() as Node3D
	var sk_to_char := char_root.transform * rn.transform * arm.transform * sk.transform

	_aim_bone_local(sk, sk_to_char, "UpperArm.R", Vector3(0.06, -0.78, -0.62))
	_aim_bone_local(sk, sk_to_char, "LowerArm.R", Vector3(-0.14, 0.08, -0.98))
	_aim_bone_local(sk, sk_to_char, "UpperArm.L", Vector3(0.18, -0.74, -0.65))
	_aim_bone_local(sk, sk_to_char, "LowerArm.L", Vector3(0.32, 0.14, -0.94))


func _aim_bone_local(sk: Skeleton3D, sk_to_char: Transform3D, bname: String, target_dir: Vector3) -> void:
	var idx := sk.find_bone(bname)
	if idx < 0:
		return
	var parent_idx := sk.get_bone_parent(idx)
	var parent_basis := sk_to_char.basis
	if parent_idx >= 0:
		parent_basis = sk_to_char.basis * sk.get_bone_global_pose(parent_idx).basis
	var rest_local := sk.get_bone_rest(idx).basis
	var cur_y := (parent_basis * rest_local).y.normalized()
	var desired := target_dir.normalized()
	var rot_q := Quaternion(cur_y, desired)
	var new_basis := Basis(rot_q) * (parent_basis * rest_local)
	var new_local := parent_basis.inverse() * new_basis
	sk.set_bone_pose_rotation(idx, new_local.get_rotation_quaternion())


func _build_anatomical_hitboxes(sk: Skeleton3D) -> void:
	if sk == null:
		return
	var specs := [
		{ "bone": "Head", "part": AnatomicalHitbox.BodyPart.HEAD, "kind": "sphere", "r": 0.12, "off": Vector3(0.0, 0.10, 0.0) }, # ~24 cm incl. helmet (was 34 cm, as big as the abdomen box)
		{ "bone": "UpperChest", "part": AnatomicalHitbox.BodyPart.TORSO, "kind": "box", "sz": Vector3(0.38, 0.34, 0.26), "off": Vector3(0.0, 0.06, 0.0) },
		{ "bone": "Spine", "part": AnatomicalHitbox.BodyPart.ABDOMEN, "kind": "box", "sz": Vector3(0.33, 0.28, 0.24), "off": Vector3(0.0, 0.05, 0.0) },
		{ "bone": "RightUpperArm", "part": AnatomicalHitbox.BodyPart.ARM_R, "kind": "cap", "r": 0.09, "h": 0.34, "off": Vector3(0.0, 0.14, 0.0) },
		{ "bone": "RightLowerArm", "part": AnatomicalHitbox.BodyPart.ARM_R, "kind": "cap", "r": 0.08, "h": 0.32, "off": Vector3(0.0, 0.14, 0.0) },
		{ "bone": "LeftUpperArm", "part": AnatomicalHitbox.BodyPart.ARM_L, "kind": "cap", "r": 0.09, "h": 0.34, "off": Vector3(0.0, 0.14, 0.0) },
		{ "bone": "LeftLowerArm", "part": AnatomicalHitbox.BodyPart.ARM_L, "kind": "cap", "r": 0.08, "h": 0.32, "off": Vector3(0.0, 0.14, 0.0) },
		{ "bone": "LeftUpperLeg", "part": AnatomicalHitbox.BodyPart.LEG, "kind": "cap", "r": 0.11, "h": 0.44, "off": Vector3(0.0, 0.20, 0.0) },
		{ "bone": "LeftLowerLeg", "part": AnatomicalHitbox.BodyPart.LEG, "kind": "cap", "r": 0.10, "h": 0.44, "off": Vector3(0.0, 0.20, 0.0) },
		{ "bone": "RightUpperLeg", "part": AnatomicalHitbox.BodyPart.LEG, "kind": "cap", "r": 0.11, "h": 0.44, "off": Vector3(0.0, 0.20, 0.0) },
		{ "bone": "RightLowerLeg", "part": AnatomicalHitbox.BodyPart.LEG, "kind": "cap", "r": 0.10, "h": 0.44, "off": Vector3(0.0, 0.20, 0.0) },
	]
	for sp in specs:
		var bname: String = sp["bone"]
		if sk.find_bone(bname) < 0:
			continue
		var attach := BoneAttachment3D.new()
		attach.name = "HB_%s" % bname
		attach.bone_name = bname
		sk.add_child(attach)

		var area := AnatomicalHitbox.new()
		area.body_part = sp["part"]
		area.owner_bot = self
		attach.add_child(area)

		var col := CollisionShape3D.new()
		var kind: String = sp["kind"]
		if kind == "sphere":
			var s := SphereShape3D.new()
			s.radius = sp["r"]
			col.shape = s
		elif kind == "box":
			var b := BoxShape3D.new()
			b.size = sp["sz"]
			col.shape = b
		else:
			var c := CapsuleShape3D.new()
			c.radius = sp["r"]
			c.height = sp["h"]
			col.shape = c
		col.position = sp["off"]
		area.add_child(col)

		_hitbox_areas.append(area)
		_hitbox_rids.append(area.get_rid())


func get_hitbox_rids() -> Array[RID]:
	return _hitbox_rids


func get_anim_metrics() -> Dictionary:
	return _animator.get_metrics_summary() if _animator else {}


func is_alive() -> bool:
	return state != State.DEAD


func set_tactical_overlay(enabled: bool) -> void:
	_tactical_overlay = enabled
	if _aim_line and not enabled:
		_aim_line.visible = false


func _get_coordinator() -> SquadCoordinator:
	if _battle_manager and _battle_manager.has_method("get_coordinator"):
		return _battle_manager.get_coordinator(team) as SquadCoordinator
	return null


func apply_flashbang(duration: float, attacker: Node = null) -> void:
	if not is_alive():
		return
	stun_timer = maxf(stun_timer, duration)
	suppression = 1.0
	_burst_remaining = 0
	if bandaging:
		_log_event("bandage_interrupted", {"progress": snappedf(_bandage_progress, 0.1), "by": "flashbang"})
	bandaging = false
	_treating_ally = false
	_bandage_progress = 0.0
	if _animator:
		_animator.trigger_stun()
	_notify_body_hit(attacker, "FLASH", "Flashed & stunned!")
	_update_overhead_ui()


func receive_medic_aid(delta: float, medic: SquadBot) -> bool:
	if not is_alive() or not bleeding:
		return false
	bleed_timer = maxf(bleed_timer, 4.0)
	_bandage_progress += delta * 1.85
	if _bandage_progress >= BANDAGE_TIME * 0.65:
		bleeding = false
		bandaging = false
		abdomen_injured = false
		_bandage_progress = 0.0
		_notify_body_hit(medic, "BANDAGE", "Stabilized by Medic!")
		_update_overhead_ui()
		return true
	return false


func _is_protected_from(pos: Vector3) -> bool:
	return is_in_cover and _current_cover != null and is_instance_valid(_current_cover) and _current_cover.protects_from(pos)


func apply_suppression(amount: float, _from_shooter: Node = null, incoming_dir: Vector3 = Vector3.ZERO) -> void:
	if not is_alive():
		return
	var prev := suppression
	var behind_valid_cover := is_in_cover and _current_cover != null and is_instance_valid(_current_cover)
	if behind_valid_cover and _from_shooter != null and is_instance_valid(_from_shooter) and _from_shooter is Node3D:
		behind_valid_cover = _current_cover.protects_from((_from_shooter as Node3D).global_position)
	if _from_shooter is SquadBot and is_instance_valid(_from_shooter):
		on_incoming_fire(_from_shooter as SquadBot)
	var eff_amount := amount * (0.65 if behind_valid_cover else 1.0) * (1.0 - suppression_resist)
	suppression = clampf(suppression + eff_amount, 0.0, 1.0)
	_evade_pressure = minf(1.5, _evade_pressure + eff_amount * (0.40 if behind_valid_cover else 1.25))

	# Trigger lateral dodge only when caught exposed (not behind valid cover) and off cooldown
	if not ready_hold_mode and not behind_valid_cover and not immobilized and not crawling and not abdomen_injured and leg_hits == 0 and stumble_timer <= 0.0 and stun_timer <= 0.0 and _dodge_timer <= 0.0 and _dodge_cooldown <= 0.0 and incoming_dir.length_squared() > 0.01:
		var flat_in := Vector3(incoming_dir.x, 0.0, incoming_dir.z).normalized()
		var side := flat_in.cross(Vector3.UP).normalized()
		var side_sign := 1.0 if randf() < 0.5 else -1.0
		side *= side_sign
		_dodge_dir = side
		_dodge_timer = 0.55
		_dodge_cooldown = 1.6
		_log_event("dodge")
		_strafe_offset = clampf(_strafe_offset + side_sign * 0.65, -0.85, 0.85)
		if _animator and _dodge_timer > 0.0:
			var local_dodge := global_basis.inverse() * side
			_animator.trigger_dodge(local_dodge.x, _dodge_timer)

	if prev < 0.65 and suppression >= 0.65:
		if is_in_cover:
			_pinned_duck_timer = maxf(_pinned_duck_timer, 1.1)
		if _animator:
			_animator.trigger_suppress_duck(suppression)
		if _battle_manager and _battle_manager.has_method("record_suppression"):
			_battle_manager.record_suppression(self)


func take_bullet_hit(_dmg: float, hit_pos: Vector3, hit_dir: Vector3, shooter: Node) -> void:
	var fallback_part := _classify_hit_part(hit_pos)
	var mapped := AnatomicalHitbox.BodyPart.TORSO
	match fallback_part:
		BodyPart.HEAD:
			mapped = AnatomicalHitbox.BodyPart.HEAD
		BodyPart.ARM_R:
			mapped = AnatomicalHitbox.BodyPart.ARM_R
		BodyPart.ARM_L:
			mapped = AnatomicalHitbox.BodyPart.ARM_L
		BodyPart.LEG:
			mapped = AnatomicalHitbox.BodyPart.LEG
	take_anatomical_hit(mapped, hit_pos, hit_dir, shooter)


func take_anatomical_hit(part: AnatomicalHitbox.BodyPart, hit_pos: Vector3, hit_dir: Vector3, shooter: Node, hit_armor_pen: float = 0.0) -> void:
	if not is_alive():
		return
	_hit_flash_timer = 0.14
	_last_attacker = shooter
	if bandaging:
		_log_event("bandage_interrupted", {"progress": snappedf(_bandage_progress, 0.1), "by": "hit"})
	bandaging = false # any hit interrupts bandaging
	_bandage_progress = 0.0
	apply_suppression(0.45, shooter)

	var local_hit_dir := global_basis.inverse() * hit_dir
	_last_hit_local_dir = local_hit_dir
	var part_name := "TORSO"
	var trigger_disarm_now := false
	match part:
		AnatomicalHitbox.BodyPart.HEAD:
			part_name = "HEAD"
			head_hits += 1
			if head_hits == 1 and randf() < helmet_deflect:
				stun_timer = 1.2
				suppression = 1.0
				_notify_body_hit(shooter, "HEAD", "Helmet grazed! Stunned!")
				if _animator:
					_animator.trigger_stun()
			else:
				_last_death_cause = "HEAD"
				if _vfx_parent:
					ImpactVFX.spawn(_vfx_parent, hit_pos, Vector3.UP, ImpactVFX.Kind.HEADSHOT)
				_notify_body_hit(shooter, "HEAD", "Instant KIA!")
				_die(shooter)
				return
		AnatomicalHitbox.BodyPart.TORSO:
			part_name = "TORSO"
			if torso_plate_left > 0 and hit_armor_pen < 0.50:
				torso_plate_left -= 1
				suppression = clampf(suppression + 0.55, 0.0, 1.0)
				stumble_timer = maxf(stumble_timer, 0.25)
				_notify_body_hit(shooter, "CHEST", "Armor plate stopped round!")
			else:
				torso_hits += 1
				if torso_hits == 1:
					bleeding = true
					bleed_timer = 20.0
					suppression = 1.0
					_notify_body_hit(shooter, "CHEST", "Armor bruised, bleeding!")
				elif torso_hits == 2:
					bleed_timer = minf(bleed_timer, 10.0) if bleeding else 10.0
					bleeding = true
					suppression = 1.0
					_notify_body_hit(shooter, "CHEST", "Serious chest wound!")
				else:
					_last_death_cause = "CHEST"
					_notify_body_hit(shooter, "CHEST", "Fatal trauma!")
					_die(shooter)
					return
		AnatomicalHitbox.BodyPart.ABDOMEN:
			part_name = "ABDOMEN"
			abdomen_hits += 1
			if abdomen_hits == 1:
				abdomen_injured = true
				bleeding = true
				bleed_timer = 26.0
				suppression = 0.85
				_notify_body_hit(shooter, "ABDOMEN", "Doubled over & bleeding!")
			elif abdomen_hits == 2:
				bleed_timer = minf(bleed_timer, 12.0) if bleeding else 12.0
				bleeding = true
				suppression = 1.0
				_notify_body_hit(shooter, "ABDOMEN", "Serious gut wound!")
			else:
				_last_death_cause = "ABDOMEN"
				_notify_body_hit(shooter, "ABDOMEN", "Fatal internal trauma!")
				_die(shooter)
				return
		AnatomicalHitbox.BodyPart.ARM_R:
			part_name = "ARM_R"
			arm_r_hits += 1
			arm_injured = true
			if arm_r_hits >= 2 or (arm_r_hits >= 1 and arm_l_hits >= 1):
				if not disarmed:
					disarmed = true
					trigger_disarm_now = true
					_drop_weapon_with_physics(hit_dir)
					_notify_body_hit(shooter, "RIGHT ARM", "DISARMED! Weapon dropped!")
			else:
				_notify_body_hit(shooter, "RIGHT ARM", "Aim crippled & slow reload!")
		AnatomicalHitbox.BodyPart.ARM_L:
			part_name = "ARM_L"
			arm_l_hits += 1
			arm_injured = true
			if arm_r_hits >= 1 and arm_l_hits >= 1:
				if not disarmed:
					disarmed = true
					trigger_disarm_now = true
					_drop_weapon_with_physics(hit_dir)
					_notify_body_hit(shooter, "BOTH ARMS", "DISARMED! Cannot hold rifle!")
			else:
				_notify_body_hit(shooter, "LEFT ARM", "Recoil unsteady!")
		AnatomicalHitbox.BodyPart.LEG:
			part_name = "LEG"
			leg_hits += 1
			if leg_hits <= 2:
				stumble_timer = 0.65
				_notify_body_hit(shooter, "LEG", "Stumbled & Limping (-65% speed)!")
				if _animator:
					_animator.trigger_stumble()
			else:
				crawling = true
				stumble_timer = 0.0
				velocity = Vector3.ZERO
				if _animator:
					_animator.trigger_crawl_enter()
				_notify_body_hit(shooter, "LEGS", "CRIPPLED! Crawling on ground!")
				_update_overhead_ui()
				return

	if _animator and is_alive():
		if trigger_disarm_now:
			_animator.trigger_disarm()
		_animator.trigger_hit_flinch(part_name, local_hit_dir, suppression)
	_update_overhead_ui()


func _classify_hit_part(hit_pos: Vector3) -> BodyPart:
	var local_pt := _visual_root.to_local(hit_pos)
	var h := local_pt.y
	if h >= 1.42:
		return BodyPart.HEAD
	if h < 0.88:
		return BodyPart.LEG
	if local_pt.x >= 0.14:
		return BodyPart.ARM_R
	if local_pt.x <= -0.14:
		return BodyPart.ARM_L
	return BodyPart.TORSO


func _log_event(type: String, data: Dictionary = {}) -> void:
	if _battle_manager and _battle_manager.has_method("record_event"):
		_battle_manager.record_event(self, type, data)


func _notify_body_hit(shooter: Node, part_label: String, effect_label: String) -> void:
	if _battle_manager and _battle_manager.has_method("record_body_hit"):
		_battle_manager.record_body_hit(shooter, self, part_label, effect_label)


func _drop_weapon_with_physics(impulse_dir: Vector3 = Vector3.ZERO) -> void:
	if _weapon_node == null or not is_instance_valid(_weapon_node):
		return
	var wp := _weapon_node
	_weapon_node = null
	var start_pos := wp.global_position
	wp.get_parent().remove_child(wp)
	var container: Node = _vfx_parent if _vfx_parent else get_parent()

	var dropped := DroppedWeapon.new()
	container.add_child(dropped)
	dropped.add_child(wp)
	wp.position = Vector3.ZERO
	wp.rotation = Vector3.ZERO
	wp.scale = Vector3(0.55, 0.55, 0.55)
	dropped.launch(start_pos, impulse_dir)


func _die(killer: Node) -> void:
	state = State.DEAD
	is_in_cover = false
	bleeding = false
	_treating_ally = false
	_assist_target = null
	var coord := _get_coordinator()
	if coord:
		coord.release_medic_claim(self)
	_drop_weapon_with_physics(Vector3.ZERO)
	for area in _hitbox_areas:
		if is_instance_valid(area):
			area.set_deferred("monitorable", false)
	if _current_cover and is_instance_valid(_current_cover):
		_current_cover.release(self)
		_current_cover = null
	if _collider:
		_collider.set_deferred("disabled", true)
	if _aim_line:
		_aim_line.visible = false
	if _status_label and _status_label.get_parent():
		_status_label.get_parent().visible = false
	if _battle_manager and _battle_manager.has_method("record_kill"):
		_battle_manager.record_kill(killer, self)


func _physics_process(delta: float) -> void:
	if state == State.DEAD:
		if _animator:
			_animator.update(
				delta, Vector3.ZERO, move_speed, true, false, crawling, false, false,
				disarmed, arm_injured, false, false, false, 0.0, 0.0, 0.0, -1.0, 0.0,
				_last_death_cause, _last_hit_local_dir
			)
		return

	if match_outcome != 0:
		velocity = Vector3.ZERO
		bandaging = false
		_update_posture(delta)
		_update_overhead_ui()
		if _aim_line:
			_aim_line.visible = false
		return

	# Bleedout timer if hit in torso/abdomen
	if bleeding:
		bleed_timer -= delta
		_bleed_vfx_timer -= delta
		if _bleed_vfx_timer <= 0.0:
			_bleed_vfx_timer = 0.85
			if _vfx_parent:
				var bleed_y := 0.32 if crawling else 0.90
				ImpactVFX.spawn(_vfx_parent, global_position + Vector3(0.0, bleed_y, 0.0), Vector3.UP, ImpactVFX.Kind.BLEED)
		if bleed_timer <= 0.0:
			_last_death_cause = "BLEEDOUT"
			_notify_body_hit(_last_attacker, "BLEEDOUT", "Succumbed to wound!")
			_die(_last_attacker)
			return

	_update_bandage(delta)
	_update_medic_aid(delta)

	# Decay suppression, trauma & evasion timers
	stumble_timer = maxf(0.0, stumble_timer - delta)
	stun_timer = maxf(0.0, stun_timer - delta)
	_flash_cd = maxf(0.0, _flash_cd - delta)
	var decay := (0.26 if is_in_cover else 0.12) * suppression_recovery
	suppression = maxf(0.0, suppression - decay * delta)
	_evade_pressure = maxf(0.0, _evade_pressure - 0.20 * delta)
	_dodge_timer = maxf(0.0, _dodge_timer - delta)
	_dodge_cooldown = maxf(0.0, _dodge_cooldown - delta)
	_pinned_duck_timer = maxf(0.0, _pinned_duck_timer - delta)
	_avoid_cover_timer = maxf(0.0, _avoid_cover_timer - delta)
	if _avoid_cover_timer <= 0.0:
		_avoid_cover = null
	_stalemate_push_cd = maxf(0.0, _stalemate_push_cd - delta)
	_fire_cooldown = maxf(0.0, _fire_cooldown - delta)
	_burst_pause = maxf(0.0, _burst_pause - delta)
	if _burst_pause > 0.12:
		_burst_shots_fired = 0
	_last_seen_timer += delta
	_intel_age += delta
	_alert_timer = maxf(0.0, _alert_timer - delta)
	_radio_cd = maxf(0.0, _radio_cd - delta)
	if not is_in_cover and _current_cover != null and is_instance_valid(_current_cover):
		if global_position.distance_to(_cover_progress_pos) < 0.35:
			_cover_stuck_timer += delta
		else:
			_cover_stuck_timer = 0.0
			_cover_progress_pos = global_position
	else:
		_cover_stuck_timer = 0.0
		_cover_progress_pos = global_position
	_strafe_timer -= delta
	if _strafe_timer <= 0.0:
		_strafe_timer = randf_range(0.9, 1.8)
		_strafe_offset = randf_range(-0.85, 0.85)
	if is_in_cover and _is_flank_role() and not ready_hold_mode and not bleeding and suppression < 0.55:
		_flank_push_timer += delta

	if _hit_flash_timer > 0.0:
		_hit_flash_timer -= delta
		if _body_mesh and _body_mesh.material_override is StandardMaterial3D:
			var mat := _body_mesh.material_override as StandardMaterial3D
			mat.albedo_color = Color.WHITE if _hit_flash_timer > 0.0 else _team_color

	_recoil_offset = lerpf(_recoil_offset, 0.0, clampf(delta * 18.0, 0.0, 1.0))

	if ready_hold_mode:
		_update_perception()
		if _has_intel:
			_face_towards(_last_known_enemy_pos, delta)
		_update_posture(delta)
		_update_overhead_ui()
		_update_tactical_aim_line()
		return

	_rethink_timer -= delta
	if _rethink_timer <= 0.0:
		_rethink_timer = randf_range(0.30, 0.55)
		_evaluate_tactics()

	_process_movement(delta)
	_process_combat(delta)
	_update_posture(delta)
	_update_overhead_ui()
	_update_tactical_aim_line()


func _update_bandage(delta: float) -> void:
	if not bleeding:
		bandaging = false
		_bandage_progress = 0.0
		return
	var can_start := false
	var can_continue := false
	var calm := stun_timer <= 0.0 and stumble_timer <= 0.0 and state != State.RELOADING
	if bandaging:
		# Once started, only heavy fire (or a hit, handled in take_anatomical_hit) interrupts it.
		can_continue = calm and suppression < BANDAGE_KEEP_SUPPRESSION
	else:
		# Start only when reasonably safe: behind cover, crawling, or out of sight with low suppression.
		var hidden := not _has_visual_los and suppression < 0.35
		can_start = calm and (is_in_cover or crawling or hidden) and suppression < BANDAGE_MAX_SUPPRESSION and _dodge_timer <= 0.0
	if not (can_start or can_continue):
		if bandaging:
			_log_event("bandage_interrupted", {"progress": snappedf(_bandage_progress, 0.1), "suppression": snappedf(suppression, 0.01)})
		bandaging = false
		_bandage_progress = maxf(0.0, _bandage_progress - delta * 0.5)
		return
	if not bandaging:
		_log_event("bandage_start", {"in_cover": is_in_cover, "crawling": crawling, "bleed_left": snappedf(bleed_timer, 0.1)})
		if _has_intel:
			var coord := _get_coordinator()
			if coord:
				coord.request_cover_fire(self, _last_known_enemy_pos, 3.2, 1.3)
	bandaging = true
	_bandage_progress += delta
	if _bandage_progress >= bandage_time:
		bleeding = false
		bandaging = false
		_bandage_progress = 0.0
		_notify_body_hit(self, "BANDAGE", "Bleeding stopped!")


func _is_flank_role() -> bool:
	return bool(_class_spec.get("flank_aggression", false))


func _update_medic_aid(delta: float) -> void:
	if medkits_left <= 0 or ready_hold_mode:
		_treating_ally = false
		_assist_target = null
		return
	var can_aid := not bleeding and not bandaging and not crawling and not immobilized and stun_timer <= 0.0 and stumble_timer <= 0.0 and state != State.RELOADING and suppression < 0.85
	var coord := _get_coordinator()
	if not can_aid:
		_treating_ally = false
		_assist_target = null
		if coord:
			coord.release_medic_claim(self)
		return

	var patient: SquadBot = null
	if coord:
		patient = coord.claim_wounded_ally(self, get_tree().get_nodes_in_group("squad_bots")) as SquadBot
	if patient == null or not is_instance_valid(patient) or not patient.is_alive() or not patient.bleeding:
		_treating_ally = false
		_assist_target = null
		return

	_assist_target = patient
	if _has_intel and coord:
		coord.request_cover_fire(self, _last_known_enemy_pos, 2.5, 1.4)

	var dist := global_position.distance_to(patient.global_position)
	if dist <= 2.2:
		_treating_ally = true
		_face_towards(patient.global_position, delta)
		if patient.receive_medic_aid(delta, self):
			medkits_left = maxi(0, medkits_left - 1)
			_treating_ally = false
			_assist_target = null
			if coord:
				coord.release_medic_claim(self)
			_log_event("medic_aid_done", {"patient": patient.bot_name, "medkits_left": medkits_left})
	else:
		_treating_ally = false
		# Hold cover and wait for squad suppression if enemy has direct unpinned sight on us before rushing out.
		var direct_danger := _has_visual_los and _target_enemy != null and is_instance_valid(_target_enemy) and _target_enemy.suppression < 0.48
		if dist > 3.2 and (suppression >= 0.48 or (direct_danger and not patient.is_in_cover)):
			_assist_target = null
			return
		if _current_cover and is_instance_valid(_current_cover):
			_current_cover.release(self)
			_current_cover = null
			is_in_cover = false
		var approach_pos := patient.global_position
		if _has_intel:
			var away := (patient.global_position - _last_known_enemy_pos)
			away.y = 0.0
			if away.length_squared() > 0.01:
				approach_pos += away.normalized() * 0.9
		if _nav_agent.target_position.distance_to(approach_pos) > 0.65:
			_nav_agent.target_position = approach_pos


func _try_throw_flashbang() -> bool:
	if flashbangs_left <= 0 or _flash_cd > 0.0 or _projectile_parent == null:
		return false
	if bleeding or bandaging or crawling or disarmed or suppression >= 0.70 or not _has_intel:
		return false

	var target_pos := _last_known_enemy_pos
	var coord := _get_coordinator()
	if not _has_visual_los and coord:
		var opening := coord.get_best_enemy_opening(global_position, 16.5)
		if not opening.is_empty():
			target_pos = opening["pos"]

	var dist := global_position.distance_to(target_pos)
	if dist < 4.5 or dist > 17.5:
		return false

	var target_dug_in := (not _has_visual_los and _no_los_timer > 1.0) or (_target_enemy != null and is_instance_valid(_target_enemy) and _target_enemy.is_in_cover and _target_enemy.stun_timer <= 0.0)
	if not target_dug_in:
		return false

	for node in get_tree().get_nodes_in_group("squad_bots"):
		if node is SquadBot and (node as SquadBot).team == team and (node as SquadBot).is_alive():
			if (node as SquadBot).global_position.distance_to(target_pos) < 3.6:
				return false

	var hand_high := global_position + Vector3(0.0, 1.85, 0.0)
	var dest_high := target_pos + Vector3(0.0, 1.85, 0.0)
	var apex := (hand_high + dest_high) * 0.5 + Vector3(0.0, 2.0, 0.0)
	if not (_point_has_los_to(hand_high, apex) and _point_has_los_to(apex, dest_high)):
		return false

	Flashbang.launch(_projectile_parent, global_position + Vector3(0.0, 1.45, 0.0), target_pos + Vector3(0.0, 0.25, 0.0), self, team, _battle_manager, _vfx_parent)
	flashbangs_left -= 1
	_flash_cd = 6.5
	_burst_pause = maxf(_burst_pause, 0.65)
	if coord:
		coord.request_cover_fire(self, target_pos, 3.0, 1.2)
	_log_event("flashbang_thrown", {"left": flashbangs_left, "dist": snappedf(dist, 0.1)})
	return true


func _stalemate_level() -> float:
	if _battle_manager and _battle_manager.has_method("get_stalemate_level"):
		return _battle_manager.get_stalemate_level()
	return 0.0


## Preferred engagement range shrinks during a stalemate so squads close the distance.
func _engage_range() -> float:
	return preferred_range * lerpf(1.0, 0.4, _stalemate_level())


func _default_advance_reference() -> Vector3:
	# Facing direction before first enemy contact (midfield / opposite side of arena)
	var opp_x := -10.0 if global_position.x > 3.0 else (10.0 if global_position.x < -3.0 else 0.0)
	return Vector3(opp_x, 0.0, clampf(global_position.z * 0.65, -10.0, 10.0))


func _evaluate_tactics() -> void:
	_update_perception()

	if state == State.RELOADING or bandaging or _assist_target != null or immobilized or stumble_timer > 0.0 or stun_timer > 0.0:
		return

	if not _has_intel:
		_evaluate_search_tactics()
		return

	var threat_pos := _last_known_enemy_pos
	var has_los := _has_visual_los
	if not has_los and (is_in_cover or _current_cover == null):
		_no_los_timer += 0.42

	var protected := _is_protected_from(threat_pos)
	var needs_new_cover := false
	var evading := false
	var need_los_cover := false
	var stalemate := _stalemate_level()
	var healthy_mobile := not disarmed and not crawling and not bleeding and (leg_hits == 0 or stalemate >= 0.35)
	var no_los_patience := float(_class_spec.get("no_los_patience", 2.8))
	var retreat_range := float(_class_spec.get("retreat_range", 0.0)) * (1.0 - stalemate * 0.65)
	var enemy_dist := global_position.distance_to(threat_pos)
	var target_vulnerable := _has_visual_los and _target_enemy != null and is_instance_valid(_target_enemy) and (_target_enemy.suppression >= 0.65 or _target_enemy.state == State.RELOADING or _target_enemy.bandaging)

	if _current_cover == null or not is_instance_valid(_current_cover):
		needs_new_cover = true
		need_los_cover = not has_los
	elif not is_in_cover and _cover_stuck_timer > 2.5:
		needs_new_cover = true
		evading = true
		need_los_cover = not has_los
	elif is_in_cover and not protected and (suppression > 0.30 or disarmed or crawling or not has_los):
		needs_new_cover = true
		evading = true
	elif not is_in_cover and _evade_pressure >= 0.85 and not _current_cover.protects_from(threat_pos):
		needs_new_cover = true
		evading = true
	elif healthy_mobile and retreat_range > 0.0 and enemy_dist < retreat_range and is_in_cover and (suppression >= 0.45 or not has_los):
		# Backline roles (Marksman/Support/Medic) fall back to deeper cover when pressured at close range.
		needs_new_cover = true
		evading = true
	elif healthy_mobile and is_in_cover and _target_disarmed_known and enemy_dist > 4.8 and not _point_has_los_to(global_position + Vector3(0.0, _firing_eye_height(), 0.0), threat_pos + Vector3(0.0, 0.94, 0.0)):
		# Advance/flank to finish a visibly disarmed enemy hiding behind cover
		needs_new_cover = true
		evading = true
		need_los_cover = true
	elif healthy_mobile and not abdomen_injured and not arm_injured and suppression < 0.55 and is_in_cover and _is_flank_role() and (_flank_push_timer > 5.0 or (target_vulnerable and _flank_push_timer > 2.2)):
		needs_new_cover = true
		evading = true
		_flank_push_timer = 0.0
	elif healthy_mobile and is_in_cover and _no_los_timer > no_los_patience and _last_seen_timer > 2.0:
		needs_new_cover = true
		need_los_cover = true
	elif healthy_mobile and stalemate > 0.0 and _stalemate_push_cd <= 0.0:
		needs_new_cover = true
		evading = true # forget the current spot so we move up
		need_los_cover = true
		_stalemate_push_cd = 6.0

	if needs_new_cover:
		if (evading or need_los_cover) and _current_cover and is_instance_valid(_current_cover):
			_avoid_cover = _current_cover
			_avoid_cover_timer = 5.0
		var best := _pick_best_cover(threat_pos, need_los_cover)
		var best_has_lane := best != null and _cover_has_firing_lane(best, threat_pos)
		if best != null and best != _current_cover and (not need_los_cover or best_has_lane):
			if _current_cover and is_instance_valid(_current_cover):
				_current_cover.release(self)
			_current_cover = best
			_current_cover.reserve(self)
			_log_event("cover_switch", {"evading": evading, "no_los": need_los_cover, "role": Role.keys()[role], "suppression": snappedf(suppression, 0.01)})
			_nav_agent.target_position = _current_cover.global_position
			state = State.FLANKING if _is_flank_role() else State.SEEK_COVER
			if state == State.FLANKING:
				var coord := _get_coordinator()
				if coord:
					coord.request_cover_fire(self, threat_pos, 3.0, 1.2)
			is_in_cover = false
			_evade_pressure = 0.0
			_no_los_timer = 0.0
			_cover_stuck_timer = 0.0
			_cover_progress_pos = global_position
		elif need_los_cover or _current_cover == null:
			# Advance toward last known enemy position if no cover gives a firing lane
			if _current_cover and is_instance_valid(_current_cover):
				_current_cover.release(self)
				_current_cover = null
				is_in_cover = false
			var dir_to_enemy := (threat_pos - global_position)
			dir_to_enemy.y = 0.0
			if dir_to_enemy.length() > 3.2:
				var step_dir := dir_to_enemy.normalized()
				if _is_flank_role():
					var side := step_dir.cross(Vector3.UP).normalized() * (1.0 if (get_instance_id() % 2 == 0) else -1.0)
					step_dir = (step_dir + side * 0.55).normalized()
				_nav_agent.target_position = global_position + step_dir * minf(5.5, dir_to_enemy.length() - 2.0)
				state = State.FLANKING if _is_flank_role() else State.SEEK_COVER
				if state == State.FLANKING:
					var coord := _get_coordinator()
					if coord:
						coord.request_cover_fire(self, threat_pos, 3.0, 1.2)
				_no_los_timer = 0.0
			elif stalemate >= 0.4 and dir_to_enemy.length_squared() > 0.01:
				var side_step := dir_to_enemy.normalized().cross(Vector3.UP).normalized() * (1.0 if (get_instance_id() % 2 == 0) else -1.0)
				_nav_agent.target_position = global_position + side_step * 3.5
				state = State.SEEK_COVER
				_no_los_timer = 0.0


func _evaluate_search_tactics() -> void:
	if is_in_cover:
		_no_los_timer += 0.42
	if _has_search_target and global_position.distance_to(_search_target) < 2.4:
		_record_visited_search(_search_target)
		_has_search_target = false

	# Initial opening deployment or moving to next sweep sector
	if _current_cover == null or not is_instance_valid(_current_cover):
		if not _has_search_target:
			var ref_pos := _default_advance_reference()
			var open_cp := _pick_best_cover(ref_pos, false)
			if open_cp != null:
				_current_cover = open_cp
				_current_cover.reserve(self)
				_nav_agent.target_position = _current_cover.global_position
				state = State.FLANKING if _is_flank_role() else State.SEEK_COVER
				is_in_cover = false
				_no_los_timer = 0.0
				_cover_stuck_timer = 0.0
				_cover_progress_pos = global_position
				return
		_start_next_search_leg()
	elif not is_in_cover and _cover_stuck_timer > 2.5:
		_start_next_search_leg()
	elif not disarmed and not crawling and not bleeding and (leg_hits == 0 or _stalemate_level() >= 0.35) and is_in_cover and (_no_los_timer > 2.2 or (_stalemate_level() > 0.0 and _stalemate_push_cd <= 0.0)):
		_stalemate_push_cd = 5.0
		_record_visited_search(_current_cover.global_position)
		_start_next_search_leg()


func _start_next_search_leg() -> void:
	if _current_cover and is_instance_valid(_current_cover):
		_avoid_cover = _current_cover
		_avoid_cover_timer = 5.0
		_current_cover.release(self)
		_current_cover = null
		is_in_cover = false
	var next_cp := _pick_search_cover()
	if next_cp != null:
		_current_cover = next_cp
		_current_cover.reserve(self)
		_search_target = next_cp.global_position
		_has_search_target = true
		_nav_agent.target_position = next_cp.global_position
		state = State.FLANKING if _is_flank_role() else State.SEEK_COVER
		_no_los_timer = 0.0
		_cover_stuck_timer = 0.0
		_cover_progress_pos = global_position
	else:
		_search_target = _default_advance_reference()
		_has_search_target = true
		_nav_agent.target_position = _search_target
		state = State.SEEK_COVER
		_no_los_timer = 0.0


func _record_visited_search(pos: Vector3) -> void:
	_visited_search_pts.append(pos)
	if _visited_search_pts.size() > 8:
		_visited_search_pts.pop_front()


func _pick_search_cover() -> CoverPoint:
	if _arena == null or not _arena.has_method("get_cover_points"):
		return null
	var candidates: Array = _arena.call("get_cover_points")
	var best_cp: CoverPoint = null
	var best_score := -INF
	var forward_ref := _default_advance_reference()
	for raw_cp in candidates:
		if not (raw_cp is CoverPoint):
			continue
		var cp := raw_cp as CoverPoint
		if not is_instance_valid(cp) or not cp.is_available(self):
			continue
		if _avoid_cover != null and cp == _avoid_cover:
			continue
		var dist_me := global_position.distance_to(cp.global_position)
		if dist_me < 4.0:
			continue
		var visited_pen := 0.0
		for vp in _visited_search_pts:
			if cp.global_position.distance_to(vp) < 5.5:
				visited_pen += 35.0
		var score := -visited_pen - absf(dist_me - 10.0) * 0.8
		# Prefer sweeping across the midfield & opposite lanes
		if cp.protects_from(forward_ref):
			score += 10.0
		score += randf_range(-4.0, 4.0)
		if score > best_score:
			best_score = score
			best_cp = cp
	return best_cp


func _process_movement(_delta: float) -> void:
	if bandaging or _treating_ally:
		velocity = Vector3.ZERO
		return
	if immobilized or stumble_timer > 0.0 or stun_timer > 0.0:
		velocity = Vector3.ZERO
		return

	var spd := move_speed
	if crawling:
		spd = 1.25
	else:
		var leg_mult := 0.35 if leg_hits >= 1 else 1.0
		var abd_mult := 0.55 if abdomen_injured else 1.0
		var bleed_mult := 0.78 if bleeding else 1.0
		var supp_mult := 0.85 if suppression > 0.65 else 1.0
		spd = move_speed * leg_mult * abd_mult * bleed_mult * supp_mult

	# Immediate sidestep dodge when bullets fly close (even if already near cover)
	if _dodge_timer > 0.0 and _dodge_dir.length_squared() > 0.01:
		var dodge_vel := _dodge_dir * (spd * 1.15)
		velocity.x = dodge_vel.x
		velocity.z = dodge_vel.z
		move_and_slide()
		return

	if _assist_target == null and _current_cover and is_instance_valid(_current_cover):
		var cover_pos := _current_cover.global_position
		var tangent := _current_cover.protection_dir.cross(Vector3.UP).normalized()
		var strafe_target := cover_pos + tangent * _strafe_offset
		var dist_to_cover := global_position.distance_to(cover_pos)

		if dist_to_cover <= 1.25:
			is_in_cover = true
			if state == State.SEEK_COVER or state == State.FLANKING:
				state = State.COMBAT_COVER
			var hold_for_burst := _has_intel and _has_visual_los and not bleeding and not disarmed and state != State.RELOADING and suppression <= 0.72 and _pinned_duck_timer <= 0.0 and _burst_pause <= 0.12
			var to_strafe := strafe_target - global_position
			to_strafe.y = 0.0
			if not hold_for_burst and to_strafe.length() > 0.14:
				var strafe_vel := to_strafe.normalized() * (spd * 0.68)
				velocity.x = strafe_vel.x
				velocity.z = strafe_vel.z
				move_and_slide()
			else:
				velocity = Vector3.ZERO
			if not _has_visual_los or state == State.RELOADING or bandaging or bleeding or suppression > 0.55 or _pinned_duck_timer > 0.0 or _burst_pause > 0.12:
				if _has_intel and not _has_visual_los and _intel_age < 2.5 and not bandaging and state != State.RELOADING and not _current_cover.protects_from(_last_known_enemy_pos):
					_face_towards(_last_known_enemy_pos, _delta)
				else:
					_face_towards(global_position + _current_cover.protection_dir, _delta)
			return
		else:
			is_in_cover = false
			if _nav_agent.target_position.distance_to(cover_pos) > 0.5:
				_nav_agent.target_position = cover_pos

	if _nav_agent.is_navigation_finished():
		velocity = Vector3.ZERO
		return

	var next_pt := _nav_agent.get_next_path_position()
	var dir := next_pt - global_position
	dir.y = 0.0
	if dir.length_squared() < 0.01:
		var path := _nav_agent.get_current_navigation_path()
		var idx := _nav_agent.get_current_navigation_path_index()
		for pi in range(idx, path.size()):
			var cand := path[pi] - global_position
			cand.y = 0.0
			if cand.length_squared() >= 0.04:
				dir = cand
				break
		if dir.length_squared() < 0.01:
			var fallback := _nav_agent.target_position - global_position
			fallback.y = 0.0
			dir = fallback
	if dir.length_squared() < 0.001:
		velocity = Vector3.ZERO
		return

	var desired := dir.normalized() * spd
	if not _has_visual_los:
		_face_towards(global_position + dir, _delta)
	if _nav_agent.avoidance_enabled:
		_nav_agent.set_velocity(desired)
	else:
		velocity.x = desired.x
		velocity.z = desired.z
		move_and_slide()


func _on_nav_velocity_computed(safe_velocity: Vector3) -> void:
	if state == State.DEAD or is_in_cover:
		return
	velocity.x = safe_velocity.x
	velocity.z = safe_velocity.z
	move_and_slide()


func _process_combat(delta: float) -> void:
	_assisting_suppress = false
	if bandaging or _treating_ally:
		return
	if disarmed or stumble_timer > 0.0 or stun_timer > 0.0:
		return
	if crawling and velocity.length() > 0.15:
		return

	if state == State.RELOADING:
		_reload_timer -= delta
		if _reload_timer <= 0.0:
			_finish_reload()
			state = State.COMBAT_COVER if is_in_cover else State.SEEK_COVER
		return

	if out_of_ammo:
		return
	if ammo <= 0:
		_start_reload(false)
		return
	if _wants_tactical_reload():
		_start_reload(true)
		return

	if not _has_intel:
		return

	var dist_to_threat := global_position.distance_to(_last_known_enemy_pos)
	# Stay ducked behind cover while bleeding or pinned so suppression drops & bandaging can run
	if bleeding and _is_protected_from(_last_known_enemy_pos) and dist_to_threat > 5.5:
		return
	if is_in_cover and (suppression > 0.72 or _pinned_duck_timer > 0.0) and dist_to_threat > 5.5:
		return

	if _try_throw_flashbang():
		return

	var has_los := false
	var vis_aim := Vector3.ZERO
	if _target_enemy != null and is_instance_valid(_target_enemy) and _target_enemy.is_alive():
		var vis := _get_visible_aim_point(_target_enemy)
		has_los = bool(vis["has_los"])
		vis_aim = vis["aim_pos"]
		_has_visual_los = has_los
		if has_los:
			_last_known_enemy_pos = _target_enemy.global_position
			_last_seen_timer = 0.0
			_intel_age = 0.0
			_no_los_timer = 0.0
			_target_disarmed_known = _target_enemy.disarmed
	var suppress_chance := float(_class_spec.get("suppress_fire_chance", 0.0))
	var suppress_window := 3.0 if role == Role.SUPPORT else 2.0
	var safe_to_suppress := (not is_in_cover) or suppression <= 0.45
	var can_suppress := safe_to_suppress and (not has_los) and (not crawling) and _last_seen_timer < suppress_window and suppress_chance > 0.0 and randf() < suppress_chance
	var assist_suppress_pos := Vector3.ZERO
	if safe_to_suppress and not has_los and not crawling and bool(_class_spec.get("can_assist_suppress", false)):
		var coord := _get_coordinator()
		if coord:
			var req := coord.get_suppression_target(self)
			if bool(req.get("active", false)):
				assist_suppress_pos = req["pos"]
				_assisting_suppress = true
				can_suppress = true
	if not has_los and not can_suppress:
		return

	var aim_pos: Vector3
	if has_los:
		if _target_enemy.crawling:
			aim_pos = _target_enemy.global_position + Vector3(0.0, 0.38, 0.0)
		elif _target_enemy.is_crouching_pose() and _target_enemy.is_in_cover:
			# Aim low while enemy bandages (cover shields them), or upper crouched torso otherwise
			var crouch_y := 0.94 if _target_enemy.bandaging else (1.12 if bool(_class_spec.get("precision_aim", false)) else 1.04)
			aim_pos = _target_enemy.global_position + Vector3(0.0, crouch_y, 0.0)
		else:
			aim_pos = vis_aim
	else:
		var suppress_ref := assist_suppress_pos if _assisting_suppress else _last_known_enemy_pos
		aim_pos = suppress_ref + Vector3(0.0, 1.25, 0.0)
	_face_towards(aim_pos, delta)

	if _burst_pause > 0.0:
		return

	# Wait for weapon to rise above low cover before firing
	if is_in_cover and not crawling and not abdomen_injured and not immobilized and _current_cover and is_instance_valid(_current_cover) and _current_cover.cover_type == CoverPoint.CoverType.LOW and _muzzle_point.position.y < 1.24:
		return

	# Ensure muzzle isn't obstructed by our own cover/wall right in front of gun
	var muzzle_pos := _muzzle_point.global_position
	var muzzle_dir := (aim_pos - muzzle_pos).normalized()
	if not _point_has_los_to(muzzle_pos, muzzle_pos + muzzle_dir * 1.6):
		_no_los_timer += delta * 2.0
		return
	if has_los and not _point_has_los_to(muzzle_pos, aim_pos):
		# Target is ducked behind their own cover; gradually build flank pressure
		_no_los_timer += delta * 0.45

	if _burst_remaining <= 0:
		_burst_remaining = randi_range(burst_min, burst_max)

	if _fire_cooldown <= 0.0 and _burst_remaining > 0:
		_fire_one_round(aim_pos, has_los)
		_burst_shots_fired += 1
		_burst_remaining -= 1
		_fire_cooldown = fire_interval * (1.7 if arm_injured else 1.0)
		if _burst_remaining <= 0:
			_burst_shots_fired = 0
			_burst_pause = (randf_range(0.45, 0.85) + suppression * 0.40) * PAUSE_TEMPO


## Reload when it is safe and the magazine is getting low, instead of waiting to run dry mid-burst.
func _wants_tactical_reload() -> bool:
	if spare_mags.is_empty() or _burst_remaining > 0 or ammo > mag_size:
		return false
	if not _has_intel:
		return ammo <= int(mag_size * 0.6)
	if ammo > int(mag_size * 0.3) or suppression > 0.6:
		return false
	return is_in_cover or not _has_visual_los


func _start_reload(tactical: bool) -> void:
	if spare_mags.is_empty():
		if ammo <= 0 and not out_of_ammo:
			if not using_sidearm and not disarmed and not ready_hold_mode:
				_switch_to_sidearm()
				return
			out_of_ammo = true
			_log_event("out_of_ammo", {})
		return
	reload_is_tactical = tactical and ammo > 0
	reload_duration = float(_weapon_spec["reload_tactical" if reload_is_tactical else "reload_empty"])
	_log_event("reload", {
		"kind": "tactical" if reload_is_tactical else "empty",
		"rounds_left": ammo,
		"spare_mags": spare_mags.size(),
		"arm_injured": arm_injured,
	})
	state = State.RELOADING
	_reload_timer = reload_duration * (2.2 if arm_injured else 1.0)
	_reload_total = _reload_timer
	_burst_remaining = 0
	if _has_intel:
		var coord := _get_coordinator()
		if coord:
			coord.request_cover_fire(self, _last_known_enemy_pos, minf(3.5, _reload_total + 0.5), 1.0)


## Swaps in the fullest spare magazine. A tactical reload keeps the chambered round (+1) and stows the
## partly used magazine; an empty reload has to chamber a round from the new magazine.
func _finish_reload() -> void:
	if spare_mags.is_empty():
		return
	var best := 0
	for i in spare_mags.size():
		if spare_mags[i] > spare_mags[best]:
			best = i
	var fresh: int = spare_mags[best]
	spare_mags.remove_at(best)
	var chambered := bool(_weapon_spec["chambered"])
	if reload_is_tactical and ammo > 0:
		var leftover := ammo - (1 if chambered else 0)
		if leftover > 0:
			spare_mags.append(leftover)
		ammo = fresh + (1 if chambered else 0)
	else:
		ammo = fresh


func _switch_to_sidearm() -> void:
	using_sidearm = true
	weapon_model = "pistol"
	_apply_weapon_stats()
	_setup_ammunition()
	_attach_weapon_model("pistol")
	_burst_remaining = 0
	_burst_pause = maxf(_burst_pause, 0.45)
	_log_event("sidearm_drawn", {"ammo": ammo, "spare_mags": spare_mags.size()})
	_update_overhead_ui()


func _fire_one_round(aim_pos: Vector3, direct_los: bool) -> void:
	if _projectile_parent == null:
		return
	ammo -= 1
	var origin := _muzzle_point.global_position
	var dir := (aim_pos - origin).normalized()

	# Stochastic spread: moving, suppression, burst bloom, arm injury, and bleedout increase spread
	var move_pen := move_spread_penalty if velocity.length() > 0.6 else 0.0
	var supp_pen := suppression * 0.055
	var burst_pen := float(_burst_shots_fired) * 0.013
	var blind_pen := 0.030 if not direct_los else 0.0
	var cover_pen := 0.014 if (_target_enemy and _target_enemy.is_in_cover) else 0.0
	var arm_mult := 2.0 if arm_injured else 1.0
	var bleed_pen := 0.030 if bleeding else 0.0
	var spread := (base_spread * arm_mult) + move_pen + supp_pen + burst_pen + blind_pen + cover_pen + bleed_pen
	var pellets := maxi(1, int(_weapon_spec.get("pellet_count", 1)))
	var tracer_col := Color(0.35, 0.85, 1.0) if team == 0 else Color(1.0, 0.48, 0.22)
	var first_dir := dir

	for p_i in range(pellets):
		# Bell-shaped (triangular) stochastic spread: bullets cluster near center, stray wider under suppression
		var yaw := (randf() - randf()) * spread
		var pitch := (randf() - randf()) * spread * 0.65
		var spread_basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
		var shot_dir := (spread_basis * dir).normalized()
		if p_i == 0:
			first_dir = shot_dir

		var bullet := PROJECTILE_SCENE.instantiate() as Projectile
		_projectile_parent.add_child(bullet)
		bullet.init_bullet(
			origin,
			shot_dir,
			projectile_speed,
			damage,
			self,
			team,
			tracer_col,
			_battle_manager,
			_vfx_parent,
			suppression_power,
			armor_pen
		)

	if _vfx_parent:
		ImpactVFX.spawn(_vfx_parent, origin, first_dir, ImpactVFX.Kind.MUZZLE_FLASH)
	_recoil_offset = 0.065
	if _animator:
		_animator.trigger_recoil()
	if _battle_manager and _battle_manager.has_method("record_shot"):
		_battle_manager.record_shot(self)
	_emit_gunshot_audio()


func _face_towards(target_pos: Vector3, delta: float) -> void:
	var flat_dir := target_pos - global_position
	flat_dir.y = 0.0
	if flat_dir.length_squared() < 0.001:
		return
	var desired_yaw := atan2(-flat_dir.x, -flat_dir.z)
	var turn_rate := 6.0 if crawling else 10.0
	rotation.y = lerp_angle(rotation.y, desired_yaw, clampf(delta * turn_rate, 0.0, 1.0))


func is_crouching_pose() -> bool:
	var strafing_in_cover := is_in_cover and velocity.length() > 0.15
	var close_enemy := _has_intel and global_position.distance_to(_last_known_enemy_pos) <= 5.5
	var holding_fire_in_cover := is_in_cover and ((suppression > 0.72 or _pinned_duck_timer > 0.0 or bleeding) and not close_enemy)
	var firing_from_low_cover := is_in_cover and _current_cover != null and is_instance_valid(_current_cover) and _current_cover.cover_type == CoverPoint.CoverType.LOW and _burst_pause <= 0.12 and not holding_fire_in_cover and not strafing_in_cover and state != State.RELOADING and not disarmed
	return immobilized or bandaging or _treating_ally or abdomen_injured or (is_in_cover and not firing_from_low_cover and (strafing_in_cover or state == State.RELOADING or holding_fire_in_cover or suppression > 0.55 or _burst_pause > 0.12 or disarmed))


func _update_posture(delta: float) -> void:
	var crouching := is_crouching_pose()

	if _animator:
		var local_vel := global_basis.inverse() * velocity
		var aim_pitch_deg := 0.0
		var aim_yaw_deg := 0.0
		var has_los := _has_visual_los and _target_enemy != null and is_instance_valid(_target_enemy) and _target_enemy.is_alive()
		if has_los or _has_intel:
			var aim_target_pos := _target_enemy.global_position if has_los else _last_known_enemy_pos
			var target_y := 1.15
			if has_los:
				target_y = 0.36 if _target_enemy.crawling else (0.95 if _target_enemy.is_in_cover else 1.24)
			var shooter_y := 0.42 if crawling else (0.94 if crouching else 1.38)
			var to_enemy := aim_target_pos - global_position
			var horiz := Vector2(to_enemy.x, to_enemy.z).length()
			if horiz > 0.2:
				aim_pitch_deg = clampf(rad_to_deg(atan2(target_y - shooter_y, horiz)), -32.0, 32.0)
				var desired_yaw := atan2(-to_enemy.x, -to_enemy.z)
				var max_yaw := 40.0 if state == State.FLANKING else 26.0
				aim_yaw_deg = clampf(rad_to_deg(wrapf(desired_yaw - rotation.y, -PI, PI)), -max_yaw, max_yaw)
		var peek_vec := Vector2.ZERO
		if is_in_cover and not crouching and not crawling and has_los and _current_cover and is_instance_valid(_current_cover):
			if _current_cover.cover_type == CoverPoint.CoverType.LOW:
				peek_vec = Vector2(0.0, 1.0)
			else:
				peek_vec = Vector2(1.0 if _strafe_offset >= 0.0 else -1.0, 0.0)
		var arm_injury_level := clampf(arm_r_hits * 0.65 + arm_l_hits * 0.45, 0.0, 1.0)
		var vp := get_viewport()
		var cam := vp.get_camera_3d() if vp else null
		if cam:
			_animator.set_lod_distance(global_position.distance_to(cam.global_position))
		_animator.update(
			delta,
			local_vel,
			move_speed,
			state == State.DEAD,
			crouching,
			crawling,
			stumble_timer > 0.0 or stun_timer > 0.0,
			state == State.RELOADING,
			disarmed,
			arm_injured,
			leg_hits >= 1 and not crawling,
			bleeding,
			bandaging or _treating_ally,
			_reload_total,
			aim_pitch_deg,
			aim_yaw_deg,
			arm_injury_level,
			suppression,
			_last_death_cause,
			_last_hit_local_dir,
			peek_vec,
			state == State.FLANKING,
			is_in_cover,
			match_outcome
		)
		if _muzzle_point:
			var target_y := 0.42 if crawling else (0.94 if crouching else 1.38)
			var target_z := -0.55 if using_sidearm else -0.88
			_muzzle_point.position = Vector3(0.09, lerpf(_muzzle_point.position.y, target_y, clampf(delta * 10.0, 0.0, 1.0)), target_z)
	else:
		var target_y_scale := 0.45 if crawling else (0.74 if crouching else 1.0)
		_visual_root.scale.y = lerpf(_visual_root.scale.y, target_y_scale, clampf(delta * 8.0, 0.0, 1.0))

	# Lower collision capsule height while crawling/crouched so cover & ground-level silhouette match
	if _collider and _collider.shape is CapsuleShape3D:
		var cap := _collider.shape as CapsuleShape3D
		var target_h := 0.62 if crawling else (1.12 if crouching else 1.75)
		cap.height = target_h
		_collider.position.y = target_h * 0.5

	if _status_label and _status_label.get_parent():
		var ui_node := _status_label.get_parent() as Node3D
		var target_ui_y := 1.05 if crawling else (1.65 if crouching else 2.08)
		ui_node.position.y = lerpf(ui_node.position.y, target_ui_y, clampf(delta * 8.0, 0.0, 1.0))


func _can_see_enemy(bot: SquadBot) -> bool:
	if bot == null or not is_instance_valid(bot) or not bot.is_alive() or bot.team == team:
		return false
	var to_bot := bot.global_position - global_position
	to_bot.y = 0.0
	var dist := to_bot.length()
	if dist > vision_range:
		return false
	# Unalerted bots only spot within forward peripheral cone (~200 deg) unless very close
	if dist > 7.0 and _alert_timer <= 0.0:
		var forward := -global_basis.z
		forward.y = 0.0
		if forward.length_squared() > 0.001 and forward.normalized().dot(to_bot.normalized()) < -0.15:
			return false
	return _has_line_of_sight(bot)


func _score_visible_enemy(bot: SquadBot, dist: float) -> float:
	var profile := String(_class_spec.get("target_profile", "trade"))
	var score := -dist - (18.0 if bot.disarmed else 0.0)
	var vulnerable := bot.state == State.RELOADING or bot.bandaging
	match profile:
		"overwatch":
			# Marksman prioritizes exposed targets, vulnerable enemies, and high-value backliners over pure proximity.
			score = -dist * 0.45 - (22.0 if bot.disarmed else 0.0)
			if not bot.is_in_cover:
				score += 14.0
			if vulnerable:
				score += 12.0
			if bot.role == Role.SUPPORT or bot.role == Role.MARKSMAN or bot.role == Role.MEDIC:
				score += 9.0
		"opportunist":
			# Breacher focuses close threats and exploits reloading, bandaging, or pinned targets.
			score = -dist * 1.35 - (16.0 if bot.disarmed else 0.0)
			if vulnerable or bot.suppression >= 0.60:
				score += 10.0
			if not bot.is_in_cover:
				score += 5.0
		"suppressor":
			# Support focuses active, unpinned shooters (especially those peeking from cover).
			score = -dist * 0.85 - (20.0 if bot.disarmed else 0.0)
			if not bot.disarmed and bot.suppression < 0.55:
				score += 10.0
			if bot.is_in_cover:
				score += 4.0
			if bot.role == Role.SUPPORT or bot.role == Role.BREACHER:
				score += 4.0
		"guardian":
			# Medic prioritizes enemies pressing closest to injured teammates.
			if not bot.is_in_cover:
				score += 4.0
			if _enemy_pressuring_ally(bot, true):
				score += 12.0
			elif _enemy_pressuring_ally(bot, false):
				score += 6.0
		_:
			# Assaulter/Rifleman balances proximity with trade-fire on enemies threatening squadmates.
			if not bot.is_in_cover:
				score += 6.0
			if vulnerable:
				score += 7.0
			if _enemy_pressuring_ally(bot, false):
				score += 9.0
	var coord := _get_coordinator()
	if coord and coord.get_focus_target() == bot:
		score += 8.0
	return score


func _enemy_pressuring_ally(enemy: SquadBot, injured_only: bool) -> bool:
	for node in get_tree().get_nodes_in_group("squad_bots"):
		if not (node is SquadBot) or node == self:
			continue
		var ally := node as SquadBot
		if ally.team != team or not ally.is_alive():
			continue
		if injured_only and not (ally.bleeding or ally.crawling or ally.abdomen_injured):
			continue
		if enemy.global_position.distance_to(ally.global_position) <= 10.5:
			return true
	return false


func _update_perception() -> void:
	var vis_best: SquadBot = null
	var vis_score := -INF
	var near_moving: SquadBot = null
	var near_dist := 5.5

	for node in get_tree().get_nodes_in_group("squad_bots"):
		if not (node is SquadBot):
			continue
		var bot := node as SquadBot
		if bot.team == team or not bot.is_alive():
			continue
		var dist := global_position.distance_to(bot.global_position)
		if _can_see_enemy(bot):
			var score := _score_visible_enemy(bot, dist)
			if score > vis_score:
				vis_score = score
				vis_best = bot
		elif dist <= near_dist and bot.velocity.length() > 0.55:
			near_dist = dist
			near_moving = bot

	if vis_best != null:
		_target_enemy = vis_best
		_has_visual_los = true
		_has_intel = true
		_last_known_enemy_pos = vis_best.global_position
		_last_seen_timer = 0.0
		_intel_age = 0.0
		_alert_timer = 8.0
		_target_disarmed_known = vis_best.disarmed
		_has_search_target = false
		_no_los_timer = 0.0
		if _radio_cd <= 0.0:
			_radio_cd = 1.2
			_broadcast_squad_intel(vis_best, vis_best.global_position)
		if vis_best.state == State.RELOADING or vis_best.bandaging or vis_best.suppression >= 0.72:
			var coord := _get_coordinator()
			if coord:
				coord.report_enemy_opening(vis_best, vis_best.global_position, 2.5)
		if not vis_best.is_in_cover or vis_best.state == State.RELOADING or vis_best.bandaging:
			var coord := _get_coordinator()
			if coord:
				coord.report_focus_target(vis_best, 2.2)
		return

	_has_visual_los = false

	# Close-range footsteps reveal approximate movement through thin cover
	if near_moving != null and (not _has_intel or _intel_age > 0.6):
		_target_enemy = near_moving
		_last_known_enemy_pos = near_moving.global_position + Vector3(randf_range(-1.4, 1.4), 0.0, randf_range(-1.4, 1.4))
		_intel_age = 0.0
		_has_intel = true
		_alert_timer = maxf(_alert_timer, 6.0)
		_has_search_target = false

	# Clear target if we saw them die or can see the spot where they fell
	if _target_enemy != null and (not is_instance_valid(_target_enemy) or not _target_enemy.is_alive()):
		var eye := global_position + Vector3(0.0, _firing_eye_height(), 0.0)
		if _last_seen_timer < 1.5 or _point_has_los_to(eye, _last_known_enemy_pos + Vector3(0.0, 1.0, 0.0)):
			_target_enemy = null
			_has_intel = false
			_target_disarmed_known = false
			_intel_age = 99.0

	# If we can look directly at _last_known_enemy_pos and nobody is there, clear the stale spot
	if _has_intel and _last_seen_timer > 1.2 and _intel_age > 1.2:
		if global_position.distance_to(_last_known_enemy_pos) <= 14.0:
			var eye := global_position + Vector3(0.0, _firing_eye_height(), 0.0)
			if _point_has_los_to(eye, _last_known_enemy_pos + Vector3(0.0, 1.0, 0.0)):
				_record_visited_search(_last_known_enemy_pos)
				_has_intel = false
				_target_enemy = null
				_target_disarmed_known = false
				_intel_age = 99.0

	if _has_intel and _intel_age > 10.0:
		_has_intel = false
		_target_enemy = null
		_target_disarmed_known = false


func _emit_gunshot_audio() -> void:
	for node in get_tree().get_nodes_in_group("squad_bots"):
		if node is SquadBot:
			var other := node as SquadBot
			if other.team != team and other.is_alive() and global_position.distance_to(other.global_position) <= 34.0:
				other.on_enemy_gunshot(self, global_position)


func on_enemy_gunshot(shooter: SquadBot, sound_pos: Vector3) -> void:
	if not is_alive() or shooter == null or not is_instance_valid(shooter):
		return
	_alert_timer = maxf(_alert_timer, 7.0)
	if _has_visual_los:
		return
	if not _has_intel or _intel_age > 0.8 or shooter == _target_enemy:
		_target_enemy = shooter
		_last_known_enemy_pos = sound_pos + Vector3(randf_range(-2.2, 2.2), 0.0, randf_range(-2.2, 2.2))
		_intel_age = 0.0
		_has_intel = true
		_has_search_target = false


func on_incoming_fire(shooter: SquadBot) -> void:
	if not is_alive() or shooter == null or not is_instance_valid(shooter):
		return
	_alert_timer = maxf(_alert_timer, 8.0)
	if _has_visual_los:
		return
	_target_enemy = shooter
	_last_known_enemy_pos = shooter.global_position + Vector3(randf_range(-1.6, 1.6), 0.0, randf_range(-1.6, 1.6))
	_intel_age = 0.0
	_has_intel = true
	_has_search_target = false


func _broadcast_squad_intel(enemy: SquadBot, pos: Vector3) -> void:
	for node in get_tree().get_nodes_in_group("squad_bots"):
		if node is SquadBot and node != self:
			var mate := node as SquadBot
			if mate.team == team and mate.is_alive() and global_position.distance_to(mate.global_position) <= 28.0:
				mate.on_squad_radio_callout(enemy, pos + Vector3(randf_range(-1.5, 1.5), 0.0, randf_range(-1.5, 1.5)))


func on_squad_radio_callout(enemy: SquadBot, approx_pos: Vector3) -> void:
	if not is_alive() or enemy == null or not is_instance_valid(enemy) or not enemy.is_alive():
		return
	_alert_timer = maxf(_alert_timer, 6.0)
	if _has_visual_los:
		return
	if not _has_intel or _intel_age > 2.2:
		_target_enemy = enemy
		_last_known_enemy_pos = approx_pos
		_intel_age = 0.5
		_has_intel = true
		_has_search_target = false


func _pick_best_cover(threat_pos: Vector3, require_los: bool = false) -> CoverPoint:
	if _arena == null or not _arena.has_method("get_cover_points"):
		return null
	var candidates: Array = _arena.call("get_cover_points")
	var best_cp: CoverPoint = null
	var best_score := -INF

	var ally_positions: Array[Vector3] = []
	var injured_positions: Array[Vector3] = []
	var ally_dist_sum := 0.0
	for node in get_tree().get_nodes_in_group("squad_bots"):
		if not (node is SquadBot) or node == self:
			continue
		var ally := node as SquadBot
		if ally.team != team or not ally.is_alive():
			continue
		ally_positions.append(ally.global_position)
		ally_dist_sum += ally.global_position.distance_to(threat_pos)
		if ally.bleeding or ally.crawling or ally.abdomen_injured:
			injured_positions.append(ally.global_position)
	var avg_ally_threat_dist := ally_dist_sum / maxf(1.0, float(ally_positions.size())) if not ally_positions.is_empty() else 0.0

	var min_cover_dist := lerpf(float(_class_spec.get("min_cover_dist", 4.5)), 3.5, _stalemate_level())
	var high_bonus := float(_class_spec.get("high_cover_bonus", 0.0))
	var lateral_bonus := float(_class_spec.get("lateral_cover_bonus", 0.0))
	var cohesion_bonus := float(_class_spec.get("ally_cohesion_bonus", 0.0))
	var medic_bonus := float(_class_spec.get("medic_escort_bonus", 0.0))

	for raw_cp in candidates:
		if not (raw_cp is CoverPoint):
			continue
		var cp := raw_cp as CoverPoint
		if not is_instance_valid(cp) or not cp.is_available(self):
			continue
		if _avoid_cover != null and cp == _avoid_cover:
			continue
		var dist_from_me := global_position.distance_to(cp.global_position)
		var dist_to_threat: float = cp.global_position.distance_to(threat_pos)
		if dist_to_threat < min_cover_dist:
			continue

		var score := 0.0
		if cp.protects_from(threat_pos):
			score += 34.0
		if not _point_has_los_to(cp.global_position + Vector3(0.0, 0.90, 0.0), threat_pos + Vector3(0.0, 1.15, 0.0)):
			score += 16.0 # Cover shields crouched body

		var has_fire_lane := _cover_has_firing_lane(cp, threat_pos)
		if has_fire_lane:
			score += 45.0 if require_los else 22.0
		else:
			score -= 32.0 if require_los else 10.0

		score -= absf(dist_to_threat - _engage_range()) * 1.15
		score -= dist_from_me * 0.75

		if cp.cover_type == CoverPoint.CoverType.HIGH and high_bonus != 0.0:
			score += high_bonus
		if lateral_bonus > 0.0:
			var center_line := (threat_pos - global_position).normalized()
			var cp_vec: Vector3 = (cp.global_position - global_position).normalized()
			var lateral := 1.0 - absf(center_line.dot(cp_vec))
			score += lateral * lateral_bonus

		if not ally_positions.is_empty():
			var nearest_ally := INF
			for ap in ally_positions:
				nearest_ally = minf(nearest_ally, cp.global_position.distance_to(ap))
			if nearest_ally < 2.8:
				score -= 12.0 # Avoid bunching up on adjacent cover
			elif cohesion_bonus > 0.0 and nearest_ally <= 10.0:
				score += cohesion_bonus

		if medic_bonus > 0.0:
			if not injured_positions.is_empty():
				var nearest_injured := INF
				for ip in injured_positions:
					nearest_injured = minf(nearest_injured, cp.global_position.distance_to(ip))
				if nearest_injured <= 8.5:
					score += medic_bonus
			if not ally_positions.is_empty() and dist_to_threat + 1.5 < avg_ally_threat_dist:
				score -= 10.0 # Medic avoids spearheading ahead of the squad

		score += randf_range(-2.0, 2.0) # Small tactical variety per bot
		if score > best_score:
			best_score = score
			best_cp = cp

	return best_cp


func _firing_eye_height() -> float:
	if crawling:
		return 0.42
	if abdomen_injured or immobilized:
		return 0.94
	return 1.38


func _cover_has_firing_lane(cp: CoverPoint, threat_pos: Vector3) -> bool:
	var eye_y := _firing_eye_height()
	var threat_y := 0.94 if (_has_visual_los and _target_disarmed_known) else 1.22
	var target_pt := threat_pos + Vector3(0.0, threat_y, 0.0)
	if cp.cover_type == CoverPoint.CoverType.LOW:
		return _point_has_los_to(cp.global_position + Vector3(0.0, eye_y, 0.0), target_pt)
	# High cover (building corner): check center and slight lateral corner peek
	var origin := cp.global_position + Vector3(0.0, eye_y, 0.0)
	if _point_has_los_to(origin, target_pt):
		return true
	var tangent := cp.protection_dir.cross(Vector3.UP).normalized()
	return _point_has_los_to(origin + tangent * 0.65, target_pt) or _point_has_los_to(origin - tangent * 0.65, target_pt)


func _get_visible_aim_point(other: SquadBot) -> Dictionary:
	var shooter_y := _firing_eye_height()
	var from := global_position + Vector3(0.0, shooter_y, 0.0)
	var precision := bool(_class_spec.get("precision_aim", false))
	var heights: Array[float]
	if other.crawling:
		heights = [0.38, 0.50]
	elif other.abdomen_injured:
		if precision:
			heights = [1.14, 0.94]
		else:
			heights = [0.94, 1.14]
	elif other.is_in_cover:
		if precision:
			heights = [1.24, 1.12, 1.34]
		else:
			heights = [1.24, 1.08]
	else:
		if precision:
			heights = [1.26, 1.18, 1.38]
		else:
			heights = [1.18, 1.32, 0.85]
	for h in heights:
		var pt := other.global_position + Vector3(0.0, h, 0.0)
		if _point_has_los_to(from, pt):
			return {"has_los": true, "aim_pos": pt}
	return {"has_los": false, "aim_pos": other.global_position + Vector3(0.0, heights[0], 0.0)}


func _has_line_of_sight(other: SquadBot) -> bool:
	return bool(_get_visible_aim_point(other)["has_los"])


func _point_has_los_to(from: Vector3, to: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collision_mask = ENV_BIT
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var hit := space.intersect_ray(query)
	return hit.is_empty()


func _update_overhead_ui() -> void:
	if _status_label:
		if state == State.DEAD:
			_status_label.text = ""
			return

		var injury_tags: Array[String] = []
		if stun_timer > 0.0:
			injury_tags.append("STUNNED")
		if stumble_timer > 0.0:
			injury_tags.append("STUMBLED")
		if bandaging:
			injury_tags.append("BANDAGING %d%%" % int(_bandage_progress / maxf(0.1, bandage_time) * 100.0))
		elif bleeding:
			injury_tags.append("BLEED %.0fs" % maxf(0.0, bleed_timer))
		if disarmed:
			injury_tags.append("DISARMED")
		elif arm_injured:
			injury_tags.append("ARM HIT")
		if crawling:
			injury_tags.append("CRAWLING")
		elif leg_hits >= 1:
			injury_tags.append("LIMP")
		if abdomen_injured:
			injury_tags.append("GUT HIT")

		var state_txt := ""
		if ready_hold_mode:
			state_txt = " [READY]"
			_status_label.modulate = Color(0.98, 0.92, 0.45)
		elif _treating_ally:
			state_txt = " [AIDING]"
			_status_label.modulate = Color(0.35, 1.0, 0.75)
		elif _assist_target != null:
			state_txt = " [MED-RUN]"
			_status_label.modulate = Color(0.45, 0.95, 0.75)
		elif not injury_tags.is_empty():
			state_txt = " [" + ", ".join(injury_tags) + "]"
			_status_label.modulate = Color(1.0, 0.36, 0.30)
		elif state == State.RELOADING:
			state_txt = " [RELOAD]"
			_status_label.modulate = Color(1.0, 0.85, 0.3)
		elif _assisting_suppress:
			state_txt = " [SUPPRESS]"
			_status_label.modulate = Color(1.0, 0.76, 0.25)
		elif suppression >= 0.65:
			state_txt = " [PINNED]"
			_status_label.modulate = Color(1.0, 0.52, 0.25)
		elif state == State.FLANKING:
			state_txt = " [FLANK]"
			_status_label.modulate = Color(0.55, 0.95, 1.0)
		elif is_in_cover:
			state_txt = " [COVER]"
			_status_label.modulate = Color(0.75, 0.95, 0.78)
		else:
			_status_label.modulate = Color(0.92, 0.94, 0.98)

		var ammo_txt := "NO AMMO" if out_of_ammo else ("%s%d/%d+%d" % ["[PISTOL] " if using_sidearm else "", ammo, mag_size, spare_mags.size()])
		_status_label.text = "%s [%s]%s\n%s" % [bot_name, class_tag, state_txt, ammo_txt]


func _update_tactical_aim_line() -> void:
	if _aim_line == null:
		return
	if not _tactical_overlay or not _has_intel:
		_aim_line.visible = false
		return
	_aim_line.visible = true
	var start := _muzzle_point.global_position
	var end := (_target_enemy.global_position if (_has_visual_los and _target_enemy != null and is_instance_valid(_target_enemy)) else _last_known_enemy_pos) + Vector3(0.0, 1.1, 0.0)
	var mid := (start + end) * 0.5
	var dist := start.distance_to(end)
	_aim_line.global_position = mid
	_aim_line.look_at(end, Vector3.UP)
	_aim_line.scale = Vector3(1.0, 1.0, maxf(0.1, dist))
