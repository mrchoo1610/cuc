extends Node3D
## Interactive Phase 0 Animation Lab (scenes/anim_lab.tscn).
## Lets you pick unit (swat/soldier), weapon (ar/smg/none), play any individual clip or
## drive BotAnimator with stance x speed x direction x injury combinations, inspect live
## smoothness metrics, switch 3 camera views (1=Front, 2=Right, 3=Top, 4=3/4 Orbit),
## and capture 3-angle golden screenshots.

const UNITS := ["swat", "soldier"]
const WEAPONS := ["ar", "smg", "none"]
const DIRECTIONS := [
	["Fwd", Vector3(0, 0, -1)],
	["Fwd-R", Vector3(0.707, 0, -0.707)],
	["Right", Vector3(1, 0, 0)],
	["Bwd-R", Vector3(0.707, 0, 0.707)],
	["Bwd", Vector3(0, 0, 1)],
	["Bwd-L", Vector3(-0.707, 0, 0.707)],
	["Left", Vector3(-1, 0, 0)],
	["Fwd-L", Vector3(-0.707, 0, -0.707)],
]
const SPEEDS := [0.0, 0.9, 2.8, 4.6]
const CAM_VIEWS := [
	["orbit", Vector3(-2.0, 1.8, 2.6), Vector3(0, 1.0, 0), false],
	["front", Vector3(0.0, 1.15, 3.0), Vector3(0, 1.05, 0), true],
	["right", Vector3(-3.0, 1.15, 0.0), Vector3(0, 1.05, 0), true],
	["top", Vector3(0.0, 4.2, 0.01), Vector3(0, 1.05, 0), true],
]

@onready var _stage: Node3D = $Stage
@onready var _cam: Camera3D = $Camera3D
@onready var _hud: Control = $CanvasLayer/Panel

var _char_root: Node3D = null
var _animator: BotAnimator = null
var _ap: AnimationPlayer = null
var _tree: AnimationTree = null
var _clip_names: Array[String] = []

var _unit_idx := 0
var _weapon_idx := 0
var _combo_mode := true
var _clip_idx := 0
var _clip_paused := false
var _stance_idx := 0 # 0=Stand, 1=Crouch, 2=Crawl
var _speed_idx := 0
var _dir_idx := 0
var _arm_injured := false
var _limping := false
var _bleeding := false
var _bandaging := false
var _disarmed := false
var _reloading := false
var _reload_timer := 0.0
var _cam_idx := 0
var _orbit_yaw := -0.65
var _orbit_pitch := 0.28
var _orbit_dist := 3.4
var _dragging := false
var _shot_queue: Array[Dictionary] = []

var _opt_unit: OptionButton
var _opt_weapon: OptionButton
var _chk_combo: CheckBox
var _opt_clip: OptionButton
var _opt_stance: OptionButton
var _opt_speed: OptionButton
var _opt_dir: OptionButton
var _chk_arm: CheckBox
var _chk_limp: CheckBox
var _chk_bleed: CheckBox
var _chk_bandage: CheckBox
var _chk_disarm: CheckBox
var _lbl_metrics: Label


func _ready() -> void:
	_build_ui()
	_rebuild_unit()
	_apply_camera_view(0)


func _build_ui() -> void:
	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 10
	vbox.offset_top = 10
	vbox.offset_right = -10
	vbox.offset_bottom = -10
	vbox.add_theme_constant_override("separation", 6)
	_hud.add_child(vbox)

	var title := Label.new()
	title.text = "ANIM LAB (Phase 0)  |  1-4: Camera  |  S: 3-Angle Shot  |  R: Reset Metrics"
	vbox.add_child(title)

	var row1 := HBoxContainer.new()
	vbox.add_child(row1)
	_opt_unit = OptionButton.new()
	for u in UNITS: _opt_unit.add_item(u)
	_opt_unit.item_selected.connect(func(i: int): _unit_idx = i; _rebuild_unit())
	row1.add_child(_opt_unit)

	_opt_weapon = OptionButton.new()
	for w in WEAPONS: _opt_weapon.add_item(w)
	_opt_weapon.item_selected.connect(func(i: int): _weapon_idx = i; _rebuild_unit())
	row1.add_child(_opt_weapon)

	_chk_combo = CheckBox.new()
	_chk_combo.text = "Combo (BotAnimator)"
	_chk_combo.button_pressed = _combo_mode
	_chk_combo.toggled.connect(_on_mode_toggled)
	row1.add_child(_chk_combo)

	_opt_clip = OptionButton.new()
	var lib := BotAnimator.get_library()
	var names := lib.get_animation_list()
	names.sort()
	for n in names:
		_clip_names.append(n)
		_opt_clip.add_item(n)
	_opt_clip.item_selected.connect(func(i: int): _clip_idx = i; _play_single_clip())
	vbox.add_child(_opt_clip)

	var row2 := HBoxContainer.new()
	vbox.add_child(row2)
	_opt_stance = OptionButton.new()
	for s in ["Stand", "Crouch", "Crawl"]: _opt_stance.add_item(s)
	_opt_stance.item_selected.connect(func(i: int): _stance_idx = i)
	row2.add_child(_opt_stance)

	_opt_speed = OptionButton.new()
	for sp in ["Idle (0.0)", "Walk (0.9)", "Jog (2.8)", "Sprint (4.6)"]: _opt_speed.add_item(sp)
	_opt_speed.item_selected.connect(func(i: int): _speed_idx = i)
	row2.add_child(_opt_speed)

	_opt_dir = OptionButton.new()
	for d in DIRECTIONS: _opt_dir.add_item(d[0])
	_opt_dir.item_selected.connect(func(i: int): _dir_idx = i)
	row2.add_child(_opt_dir)

	var row3 := HBoxContainer.new()
	vbox.add_child(row3)
	_chk_arm = CheckBox.new(); _chk_arm.text = "ArmInj"; _chk_arm.toggled.connect(func(v): _arm_injured = v); row3.add_child(_chk_arm)
	_chk_limp = CheckBox.new(); _chk_limp.text = "Limp"; _chk_limp.toggled.connect(func(v): _limping = v); row3.add_child(_chk_limp)
	_chk_bleed = CheckBox.new(); _chk_bleed.text = "Bleed"; _chk_bleed.toggled.connect(func(v): _bleeding = v); row3.add_child(_chk_bleed)
	_chk_bandage = CheckBox.new(); _chk_bandage.text = "Bandage"; _chk_bandage.toggled.connect(func(v): _bandaging = v); row3.add_child(_chk_bandage)
	_chk_disarm = CheckBox.new(); _chk_disarm.text = "Disarm"; _chk_disarm.toggled.connect(func(v): _disarmed = v); row3.add_child(_chk_disarm)

	var row4 := HBoxContainer.new()
	vbox.add_child(row4)
	_add_btn(row4, "Shoot", func(): if _animator: _animator.trigger_recoil())
	_add_btn(row4, "Reload", _trigger_reload)
	_add_btn(row4, "Hit", func(): if _animator: _animator.trigger_hit_flinch("TORSO", Vector3(0.4, 0, 0.9), 0.7))
	_add_btn(row4, "Stun", func(): if _animator: _animator.trigger_stun())
	_add_btn(row4, "Stumble", func(): if _animator: _animator.trigger_stumble())
	_add_btn(row4, "Dodge L", func(): if _animator: _animator.trigger_dodge(-1.0, 0.65))
	_add_btn(row4, "Dodge R", func(): if _animator: _animator.trigger_dodge(1.0, 0.65))
	_add_btn(row4, "3-Angle Shot", _queue_three_angle_shot)
	_add_btn(row4, "Reset", func(): if _animator: _animator.reset_metrics())

	_lbl_metrics = Label.new()
	_lbl_metrics.text = "Metrics loading..."
	vbox.add_child(_lbl_metrics)
	_sync_controls_enabled()


func _add_btn(parent: Control, label_txt: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = label_txt
	b.pressed.connect(cb)
	parent.add_child(b)


func _on_mode_toggled(combo: bool) -> void:
	_combo_mode = combo
	if _tree:
		_tree.active = combo
	if not combo:
		_play_single_clip()
	_sync_controls_enabled()


func _sync_controls_enabled() -> void:
	_opt_clip.disabled = _combo_mode
	_opt_stance.disabled = not _combo_mode
	_opt_speed.disabled = not _combo_mode
	_opt_dir.disabled = not _combo_mode


func _rebuild_unit() -> void:
	if _char_root and is_instance_valid(_char_root):
		_char_root.queue_free()
	var unit_name: String = UNITS[_unit_idx]
	_char_root = (load("res://assets/models/units/%s.glb" % unit_name) as PackedScene).instantiate()
	_stage.add_child(_char_root)
	_animator = BotAnimator.new()
	_animator.bind(_char_root)
	var wname: String = WEAPONS[_weapon_idx]
	if wname != "none":
		_animator.attach_weapon((load("res://assets/models/weapons/%s_1.glb" % wname) as PackedScene).instantiate(), wname)
	_ap = _char_root.get_node("MocapAnimPlayer") as AnimationPlayer
	_tree = _char_root.get_node("MocapAnimTree") as AnimationTree
	_tree.active = _combo_mode
	if not _combo_mode:
		_play_single_clip()


func _play_single_clip() -> void:
	if _ap == null or _clip_names.is_empty():
		return
	var cname := _clip_names[_clip_idx]
	_ap.play(cname)
	if _clip_paused:
		_ap.pause()


func _trigger_reload() -> void:
	_reloading = true
	_reload_timer = 1.75 * (2.2 if _arm_injured else 1.0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1: _apply_camera_view(1)
			KEY_2: _apply_camera_view(2)
			KEY_3: _apply_camera_view(3)
			KEY_4: _apply_camera_view(0)
			KEY_S: _queue_three_angle_shot()
			KEY_R:
				if _animator: _animator.reset_metrics()
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and _cam_idx == 0:
			_orbit_dist = maxf(1.2, _orbit_dist - 0.25)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and _cam_idx == 0:
			_orbit_dist = minf(8.0, _orbit_dist + 0.25)
	elif event is InputEventMouseMotion and _dragging and _cam_idx == 0:
		_orbit_yaw -= event.relative.x * 0.01
		_orbit_pitch = clampf(_orbit_pitch + event.relative.y * 0.01, -0.4, 1.3)


func _apply_camera_view(idx: int) -> void:
	_cam_idx = idx
	var v: Array = CAM_VIEWS[idx]
	if v[3]:
		_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		_cam.size = 2.2
		_cam.position = v[1]
		_cam.look_at(v[2], Vector3.UP if idx < 3 else Vector3(0, 0, -1))
	else:
		_cam.projection = Camera3D.PROJECTION_PERSPECTIVE
		_cam.fov = 45.0


func _queue_three_angle_shot() -> void:
	var tag := "%s_%s_%s" % [UNITS[_unit_idx], WEAPONS[_weapon_idx], _animator.get_current_base_state() if _combo_mode else _clip_names[_clip_idx]]
	DirAccess.make_dir_recursive_absolute("user://anim_lab")
	for v_idx in [1, 2, 3]:
		_shot_queue.append({"view": v_idx, "path": "user://anim_lab/%s_%s.png" % [tag, CAM_VIEWS[v_idx][0]], "wait": 2})


func _process(delta: float) -> void:
	if _cam_idx == 0 and _shot_queue.is_empty():
		var cp := Vector3(sin(_orbit_yaw) * cos(_orbit_pitch), sin(_orbit_pitch), cos(_orbit_yaw) * cos(_orbit_pitch)) * _orbit_dist + Vector3(0, 1.0, 0)
		_cam.position = cp
		_cam.look_at(Vector3(0, 1.0, 0), Vector3.UP)

	if _reloading:
		_reload_timer -= delta
		if _reload_timer <= 0.0:
			_reloading = false

	if _combo_mode and _animator:
		var spd: float = SPEEDS[_speed_idx]
		var dir: Vector3 = DIRECTIONS[_dir_idx][1]
		var vel: Vector3 = dir * spd
		var reload_total := 1.75 * (2.2 if _arm_injured else 1.0)
		_animator.update(
			delta, vel, 4.6, false,
			_stance_idx == 1, _stance_idx == 2, false,
			_reloading, _disarmed, _arm_injured, _limping, _bleeding, _bandaging, reload_total
		)
		var m := _animator.get_metrics_summary()
		_lbl_metrics.text = "State: %s | Slip avg/max: %.3f / %.3f m/s | Jump max: %.1f deg/s | Jerk RMS: %.1f | Switches/s: %.2f" % [
			_animator.get_current_base_state(),
			m.get("foot_slip_avg_mps", 0.0), m.get("foot_slip_max_mps", 0.0),
			m.get("pose_jump_max_deg_s", 0.0), m.get("pose_jerk_rms_deg_s2", 0.0),
			m.get("state_changes_per_s", 0.0),
		]
	elif _ap:
		_lbl_metrics.text = "Single clip: %s (%.2fs / %.2fs)" % [_clip_names[_clip_idx], _ap.current_animation_position, _ap.current_animation_length]

	if not _shot_queue.is_empty():
		var item: Dictionary = _shot_queue[0]
		if item["wait"] == 2:
			_apply_camera_view(item["view"])
		item["wait"] -= 1
		if item["wait"] <= 0:
			get_viewport().get_texture().get_image().save_png(item["path"])
			print("LAB_SHOT ", ProjectSettings.globalize_path(item["path"]))
			_shot_queue.pop_front()
			if _shot_queue.is_empty():
				_apply_camera_view(0)
