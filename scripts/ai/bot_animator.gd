class_name BotAnimator
extends RefCounted

## Real motion-captured humanoid animator powered by AnimationLibrary_Godot.glb
## retargeted onto SkeletonProfileHumanoid (GeneralSkeleton).
## Phase 1 + 2 + 3 + 4 architecture:
##   - Stand / Crouch / Crawl BlendSpace2D blended via StandCrouchMix & CrouchCrawlMix
##   - TiredIdleMix & LimpMix for injured/bleeding locomotion
##   - Directional speed matching (LocoScale), hysteresis, Turn90_*_InPlace, TRANSITION_TUNING
##   - Upper-body AimSpace (2D), CrawlAimMix (Rifle_Aim_Crawl), InjuredAimMix, DisarmMix
##   - ReloadStanceMix (Stand/Crouch), BandageState (Bandage_Enter -> Bandage -> Bandage_Exit + chest sling)
##   - ActionOneShot + ActionScale: Dodge (0.65s), Stumble_Leg, Stun_Helmet, Disarm_Drop, Crawl_Enter, Crouch_Enter/Exit
##   - Cause/direction-aware Death variants (Death_Head, Death_Chest, Death_Abdomen, Death_Bleedout, Death_Crawl)
##   - UpperBodyModifier: Peek lean, Flank lean/head-look, additive recoil, directional hit, suppress duck, Foregrip IK

const ANIM_LIB_SCENE := preload("res://assets/animations/AnimationLibrary_Godot.glb")
## Rifle/combat motions authored in Blender (scripts/blender/build_unit_animations.py)
const RIFLE_LIB_SCENE := preload("res://assets/animations/RifleAnimations.glb")
const AnimMetricsScript := preload("res://scripts/ai/anim_metrics.gd")
const UpperBodyModifierScript := preload("res://scripts/ai/upper_body_modifier.gd")
const DEFAULT_TUNING := preload("res://assets/animations/animation_tuning.tres")

const LOOP_ANIMS := [
	"Idle", "Idle_LookAround", "Idle_Tired", "Walk", "Limp_Walk", "Disarm_Idle",
	"Jog_Fwd", "Jog_Fwd_L", "Jog_Fwd_R",
	"Jog_Bwd", "Jog_Bwd_L", "Jog_Bwd_R",
	"Jog_Left", "Jog_Right", "Sprint",
	"Crouch_Idle", "Crouch_Fwd", "Crouch_Fwd_L", "Crouch_Fwd_R",
	"Crouch_Bwd", "Crouch_Bwd_L", "Crouch_Bwd_R",
	"Crouch_Left", "Crouch_Right",
	"Crawl_Idle", "Crawl_Fwd", "Crawl_Bwd", "Crawl_Left", "Crawl_Right",
	"Pistol_Idle", "Pistol_Aim_Neutral",
	"Rifle_Aim", "Rifle_Aim_SMG", "Rifle_Aim_Up", "Rifle_Aim_Down", "Rifle_Aim_Left", "Rifle_Aim_Right",
	"Rifle_Aim_Crawl", "Rifle_Aim_Injured", "Rifle_Sprint", "Rifle_Peek_L", "Rifle_Peek_R", "Bandage",
]

const SPINE_SHARE := 0.5 # fraction of the mocap Chest bend moved onto Spine (source clips leave Spine static)

const UPPER_BODY_BONES := [
	"Spine", "Chest", "UpperChest", "Neck", "Head",
	"LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand",
	"RightShoulder", "RightUpperArm", "RightLowerArm", "RightHand",
]

const STAND_POINTS := [
	["Idle", Vector2(0.0, 0.0)],
	["Walk", Vector2(0.0, 1.17)],
	["Jog_Fwd", Vector2(0.0, 3.0)],
	["Jog_Fwd_R", Vector2(2.12, 2.12)],
	["Jog_Right", Vector2(3.0, 0.0)],
	["Jog_Bwd_R", Vector2(2.12, -2.12)],
	["Jog_Bwd", Vector2(0.0, -3.0)],
	["Jog_Bwd_L", Vector2(-2.12, -2.12)],
	["Jog_Left", Vector2(-3.0, 0.0)],
	["Jog_Fwd_L", Vector2(-2.12, 2.12)],
	["Sprint", Vector2(0.0, 3.85)],
]
const CROUCH_POINTS := [
	["Crouch_Idle", Vector2(0.0, 0.0)],
	["Crouch_Fwd", Vector2(0.0, 0.8)],
	["Crouch_Fwd_R", Vector2(0.566, 0.566)],
	["Crouch_Right", Vector2(0.8, 0.0)],
	["Crouch_Bwd_R", Vector2(0.566, -0.566)],
	["Crouch_Bwd", Vector2(0.0, -0.8)],
	["Crouch_Bwd_L", Vector2(-0.566, -0.566)],
	["Crouch_Left", Vector2(-0.8, 0.0)],
	["Crouch_Fwd_L", Vector2(-0.566, 0.566)],
]
const CRAWL_POINTS := [
	["Crawl_Idle", Vector2(0.0, 0.0)],
	["Crawl_Fwd", Vector2(0.0, 0.55)],
	["Crawl_Right", Vector2(0.55, 0.0)],
	["Crawl_Bwd", Vector2(0.0, -0.55)],
	["Crawl_Left", Vector2(-0.55, 0.0)],
]
const AIM_POINTS := [
	["Rifle_Aim", Vector2(0.0, 0.0)],
	["Rifle_Aim_Up", Vector2(0.0, 1.0)],
	["Rifle_Aim_Down", Vector2(0.0, -1.0)],
	["Rifle_Aim_Left", Vector2(-1.0, 0.0)],
	["Rifle_Aim_Right", Vector2(1.0, 0.0)],
]
const DEATH_STATES := [
	"Death01", "Death02", "Death_Head", "Death_Chest", "Death_Abdomen", "Death_Bleedout", "Death_Crawl",
]
const BASE_STATES := [
	"Idle", "Idle_LookAround", "Idle_Tired", "Walk", "Limp_Walk", "Disarm_Idle",
	"Jog_Fwd", "Jog_Fwd_L", "Jog_Fwd_R",
	"Jog_Bwd", "Jog_Bwd_L", "Jog_Bwd_R",
	"Jog_Left", "Jog_Right", "Sprint",
	"Crouch_Idle", "Crouch_Fwd", "Crouch_Fwd_L", "Crouch_Fwd_R",
	"Crouch_Bwd", "Crouch_Bwd_L", "Crouch_Bwd_R",
	"Crouch_Left", "Crouch_Right",
	"Crawl_Idle", "Crawl_Fwd", "Crawl_Bwd", "Crawl_Left", "Crawl_Right",
	"Celebration",
	"Death01", "Death02", "Death_Head", "Death_Chest", "Death_Abdomen", "Death_Bleedout", "Death_Crawl",
]
const TURN_NAMES := ["Turn90_L_InPlace", "Turn90_R_InPlace"]
const ACTION_NAMES := [
	"Dodge_Left", "Dodge_Right",
	"Stumble_Leg", "Stun_Helmet", "Disarm_Drop", "Crawl_Enter", "Crawl_Exit",
	"Crouch_Enter", "Crouch_Exit",
]
const UPPER_ANIMS := [
	"Rifle_Aim", "Rifle_Aim_SMG", "Rifle_Aim_Up", "Rifle_Aim_Down", "Rifle_Aim_Left", "Rifle_Aim_Right",
	"Rifle_Aim_Crawl", "Rifle_Aim_Injured", "Rifle_Sprint", "Rifle_Peek_L", "Rifle_Peek_R",
	"Rifle_Shoot", "Rifle_Reload", "Rifle_Reload_Crouch",
	"Bandage_Enter", "Bandage", "Bandage_Exit", "Disarm_Idle",
]

static var _shared_lib: AnimationLibrary = null

var _char_root: Node3D = null
var _sk: Skeleton3D = null
var _ap: AnimationPlayer = null
var _tree: AnimationTree = null
var _base_playback: AnimationNodeStateMachinePlayback = null
var _weapon_attach: BoneAttachment3D = null

var _smooth_vel := Vector3.ZERO
var _is_moving := false
var _stance := 0.0
var _tired_mix := 0.0
var _limp_mix := 0.0
var _current_base_state := "Idle"
var _upper_blend := 1.0
var _dead_played := false
var _death_turn_rem := 0.0
var _was_reloading := false
var _was_bandaging := false
var _was_in_cover := false
var _bandage_exit_timer := 0.0
var _injured_aim_mix := 0.0
var _crawl_aim_mix := 0.0
var _aim_coord := Vector2.ZERO
var _disarm_mix := 0.0
var _surrender_mix := 0.0
var _surrendered := false
var _bandage_mix := 0.0
var _action_full_body := false
var _weapon: Node3D = null
var _unit_kind := "swat"
var _weapon_kind := "ar"
var _foregrip_marker: Marker3D = null
var _sling_attach: BoneAttachment3D = null
var _slung := false
var _sling_blend := 1.0
var _has_prev_yaw := false
var _prev_world_yaw := 0.0
var _idle_yaw_accum := 0.0
var _upper_mod = null
var _ik_weight := 1.0
var _metrics = null
var _auto_sample_metrics := true
var _tuning = DEFAULT_TUNING
var _lod_level := 0
var _lod_dist := -1.0
var _lod_frame_idx := 0
var _lod_accum_dt := 0.0
var _lod_force_tick := false
var _lod_min_level := 0
var _lod_external_pacing := false
var _end_played := false
var _was_sprinting := false
var _was_crawling := false
var _sprint_aim_mix := 0.0
var _smg_aim_mix := 0.0
var _pistol_aim_mix := 0.0
var _peek_aim_mix := 0.0
var _look_mix := 0.0
var _look_timer := 0.0
var _look_active_rem := 0.0
var _sprint_fire_hold := 0.0


static func default_tuning():
	return DEFAULT_TUNING


func set_tuning(tuning) -> void:
	_tuning = tuning if tuning != null else DEFAULT_TUNING
	if _upper_mod:
		_upper_mod.apply_tuning(_tuning)
	if _tree:
		_tree.set("parameters/TurnScale/scale", float(_tuning.turn_play_scale))


func get_tuning():
	return _tuning


func set_lod_distance(dist: float) -> void:
	_lod_dist = dist
	var next_lod := 0
	if _tuning.lod_enabled and dist >= 0.0:
		if dist > _tuning.lod_far_dist:
			next_lod = 2
		elif dist > _tuning.lod_mid_dist:
			next_lod = 1
	next_lod = maxi(next_lod, _lod_min_level)
	if next_lod == _lod_level:
		return
	_lod_level = next_lod
	if _upper_mod:
		_upper_mod.active = (_lod_level < 2) or _surrendered # hands up must read at any distance
	if _tree:
		if _lod_level == 0:
			if _lod_accum_dt > 0.0:
				_tree.advance(_lod_accum_dt)
				_lod_accum_dt = 0.0
			_tree.callback_mode_process = AnimationTree.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
		else:
			_tree.callback_mode_process = AnimationTree.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL


func get_lod_level() -> int:
	return _lod_level


## Raises the LOD floor (e.g. dormant bots never need full-rate animation).
func set_lod_min_level(level: int) -> void:
	_lod_min_level = clampi(level, 0, 2)
	if _lod_level < _lod_min_level:
		set_lod_distance(_lod_dist if _lod_dist >= 0.0 else 0.0)


## true: the caller (SquadBot) already skips update() on LOD-skipped frames, so update() must not skip again.
func set_external_pacing(enabled: bool) -> void:
	_lod_external_pacing = enabled


func get_lod_interval() -> int:
	if _lod_level == 1:
		return maxi(1, int(_tuning.lod_mid_interval))
	if _lod_level == 2:
		return maxi(1, int(_tuning.lod_far_interval))
	return 1


func is_lod_forced() -> bool:
	return _lod_force_tick


static func required_animations() -> PackedStringArray:
	var out := PackedStringArray()
	for group in [BASE_STATES, TURN_NAMES, ACTION_NAMES, UPPER_ANIMS]:
		for n in group:
			if not out.has(n):
				out.append(n)
	return out


static func is_loop_animation(anim_name: String) -> bool:
	return LOOP_ANIMS.has(anim_name)


static func get_library() -> AnimationLibrary:
	return _get_shared_library()


static func _get_shared_library() -> AnimationLibrary:
	if _shared_lib != null:
		return _shared_lib
	var inst := ANIM_LIB_SCENE.instantiate()
	var src_ap := inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var raw_lib := src_ap.get_animation_library("")
	var lib := raw_lib.duplicate(true) as AnimationLibrary
	var rifle_inst := RIFLE_LIB_SCENE.instantiate()
	var rifle_ap := rifle_inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if rifle_ap:
		var rifle_lib := rifle_ap.get_animation_library("")
		for rname in rifle_lib.get_animation_list():
			lib.add_animation(rname, rifle_lib.get_animation(rname).duplicate(true))
	rifle_inst.free()

	if lib.has_animation("Walk") and not lib.has_animation("Limp_Walk"):
		lib.add_animation("Limp_Walk", _build_limp_walk_clip(lib.get_animation("Walk")))
	if lib.has_animation("Turn90_L") and not lib.has_animation("Turn90_L_InPlace"):
		lib.add_animation("Turn90_L_InPlace", _build_inplace_turn_clip(lib.get_animation("Turn90_L")))
	if lib.has_animation("Turn90_R") and not lib.has_animation("Turn90_R_InPlace"):
		lib.add_animation("Turn90_R_InPlace", _build_inplace_turn_clip(lib.get_animation("Turn90_R")))

	if lib.has_animation("Hit_Stomach") and not lib.has_animation("Stumble_Leg"):
		lib.add_animation("Stumble_Leg", _build_stumble_clip(lib.get_animation("Hit_Stomach")))
	if lib.has_animation("Hit_Head") and not lib.has_animation("Stun_Helmet"):
		lib.add_animation("Stun_Helmet", _build_stun_clip(lib.get_animation("Hit_Head")))
	if lib.has_animation("Hit_Shoulder_R") and not lib.has_animation("Disarm_Drop"):
		lib.add_animation("Disarm_Drop", _build_disarm_drop_clip(lib.get_animation("Hit_Shoulder_R")))
	if lib.has_animation("Idle_Tired") and not lib.has_animation("Disarm_Idle"):
		lib.add_animation("Disarm_Idle", _build_disarm_idle_clip(lib.get_animation("Idle_Tired")))
	if lib.has_animation("Death01"):
		var d1 := lib.get_animation("Death01")
		lib.add_animation("Death_Chest", d1.duplicate(true))
		lib.add_animation("Death_Head", _build_death_head_clip(d1))
		lib.add_animation("Death_Bleedout", _build_death_bleedout_clip(d1))
	if lib.has_animation("Death02"):
		lib.add_animation("Death_Abdomen", _build_death_abdomen_clip(lib.get_animation("Death02")))
	if lib.has_animation("Crawl_Idle"):
		lib.add_animation("Death_Crawl", _build_death_crawl_clip(lib.get_animation("Crawl_Idle")))

	_distribute_spine_bend(lib)

	for aname in LOOP_ANIMS:
		if lib.has_animation(aname):
			lib.get_animation(aname).loop_mode = Animation.LOOP_LINEAR
	for oneshot in [
		"Dodge_Left", "Dodge_Right",
		"Hit_Head", "Hit_Chest", "Hit_Stomach", "Hit_Shoulder_L", "Hit_Shoulder_R",
		"Stumble_Leg", "Stun_Helmet", "Disarm_Drop", "Crawl_Enter",
		"Crouch_Enter", "Crouch_Exit",
		"Pistol_Shoot", "Pistol_Reload",
		"Death01", "Death02", "Death_Head", "Death_Chest", "Death_Abdomen", "Death_Bleedout", "Death_Crawl",
		"Rifle_Shoot", "Rifle_Reload", "Rifle_Reload_Crouch", "Bandage_Enter", "Bandage_Exit",
		"Turn90_L_InPlace", "Turn90_R_InPlace",
	]:
		if lib.has_animation(oneshot):
			lib.get_animation(oneshot).loop_mode = Animation.LOOP_NONE
	inst.free()
	_shared_lib = lib
	return _shared_lib


## The mocap clips animate Chest/UpperChest but leave Spine at identity, so the torso bends at only two joints.
## Move SPINE_SHARE of each Chest key onto Spine and compensate Chest so UpperChest and everything above keeps
## exactly the same orientation (Spine * Chest' == Chest). Skips clips where Spine is already animated.
static func _distribute_spine_bend(lib: AnimationLibrary) -> void:
	for aname in lib.get_animation_list():
		var a := lib.get_animation(aname)
		var ci := -1
		var si := -1
		for i in a.get_track_count():
			if a.track_get_type(i) != Animation.TYPE_ROTATION_3D:
				continue
			var p := String(a.track_get_path(i))
			if p.ends_with(":Chest"):
				ci = i
			elif p.ends_with(":Spine"):
				si = i
		if ci < 0 or (si >= 0 and a.track_get_key_count(si) > 1):
			continue
		var spine_path := NodePath(String(a.track_get_path(ci)).replace(":Chest", ":Spine"))
		if si >= 0:
			a.remove_track(si)
			if si < ci:
				ci -= 1
		si = a.add_track(Animation.TYPE_ROTATION_3D)
		a.track_set_path(si, spine_path)
		a.track_set_interpolation_type(si, a.track_get_interpolation_type(ci))
		for k in a.track_get_key_count(ci):
			var t := a.track_get_key_time(ci, k)
			var q: Quaternion = a.track_get_key_value(ci, k)
			var sq := Quaternion.IDENTITY.slerp(q, SPINE_SHARE)
			a.rotation_track_insert_key(si, t, sq)
			a.track_set_key_value(ci, k, (sq.inverse() * q).normalized())


static func _retime_clip(src: Animation, target_len: float) -> Animation:
	var clip := src.duplicate(true) as Animation
	var old_len := maxf(0.01, clip.length)
	var scale := target_len / old_len
	for ti in clip.get_track_count():
		var kc := clip.track_get_key_count(ti)
		var times: Array[float] = []
		var vals: Array = []
		for ki in kc:
			times.append(clip.track_get_key_time(ti, ki) * scale)
			vals.append(clip.track_get_key_value(ti, ki))
		while clip.track_get_key_count(ti) > 0:
			clip.track_remove_key(ti, 0)
		for ki in kc:
			clip.track_insert_key(ti, times[ki], vals[ki])
	clip.length = target_len
	return clip


static func _mod_rot_keys(clip: Animation, bone_suffix: String, fn: Callable) -> void:
	var len := maxf(0.01, clip.length)
	for ti in clip.get_track_count():
		if clip.track_get_type(ti) == Animation.TYPE_ROTATION_3D and String(clip.track_get_path(ti)).ends_with(":" + bone_suffix):
			for ki in clip.track_get_key_count(ti):
				var u := clampf(clip.track_get_key_time(ti, ki) / len, 0.0, 1.0)
				var q: Quaternion = clip.track_get_key_value(ti, ki)
				var dq: Quaternion = fn.call(u)
				clip.track_set_key_value(ti, ki, (q * dq).normalized())


static func _build_limp_walk_clip(walk_anim: Animation) -> Animation:
	var limp := walk_anim.duplicate(true) as Animation
	var len := maxf(0.01, limp.length)
	for ti in limp.get_track_count():
		var path := String(limp.track_get_path(ti))
		var ttype := limp.track_get_type(ti)
		if ttype == Animation.TYPE_POSITION_3D and path.ends_with(":Hips"):
			for ki in limp.track_get_key_count(ti):
				var t := limp.track_get_key_time(ti, ki)
				var ph := (t / len) * TAU
				var dip := -0.045 * maxf(0.0, sin(ph))
				var p: Vector3 = limp.track_get_key_value(ti, ki)
				limp.track_set_key_value(ti, ki, p + Vector3(0.025 * sin(ph), dip, 0.0))
		elif ttype == Animation.TYPE_ROTATION_3D:
			for ki in limp.track_get_key_count(ti):
				var t := limp.track_get_key_time(ti, ki)
				var ph := (t / len) * TAU
				var w := maxf(0.0, sin(ph))
				var q: Quaternion = limp.track_get_key_value(ti, ki)
				var dq := Quaternion.IDENTITY
				if path.ends_with(":Hips"):
					dq = Quaternion.from_euler(Vector3(deg_to_rad(8.0 * w), 0.0, deg_to_rad(6.0 * sin(ph))))
				elif path.ends_with(":Spine") or path.ends_with(":Chest"):
					dq = Quaternion.from_euler(Vector3(deg_to_rad(11.0 + 4.0 * w), 0.0, deg_to_rad(-5.0 * sin(ph))))
				elif path.ends_with(":RightUpperLeg"):
					dq = Quaternion.from_euler(Vector3(deg_to_rad(12.0 * w), 0.0, deg_to_rad(-4.0)))
				elif path.ends_with(":RightLowerLeg"):
					dq = Quaternion.from_euler(Vector3(deg_to_rad(-16.0 * w), 0.0, 0.0))
				if dq != Quaternion.IDENTITY:
					limp.track_set_key_value(ti, ki, (q * dq).normalized())
	return limp


static func _build_inplace_turn_clip(src_anim: Animation) -> Animation:
	var clip := src_anim.duplicate(true) as Animation
	var hips_rot := -1
	for ti in clip.get_track_count():
		if clip.track_get_type(ti) == Animation.TYPE_ROTATION_3D and String(clip.track_get_path(ti)).ends_with(":Hips"):
			hips_rot = ti
			break
	if hips_rot >= 0 and clip.track_get_key_count(hips_rot) >= 2:
		var kc := clip.track_get_key_count(hips_rot)
		var y0: float = (clip.track_get_key_value(hips_rot, 0) as Quaternion).get_euler().y
		var y1: float = (clip.track_get_key_value(hips_rot, kc - 1) as Quaternion).get_euler().y
		var delta_y := wrapf(y1 - y0, -PI, PI)
		var len := maxf(0.01, clip.length)
		for ki in kc:
			var t := clip.track_get_key_time(hips_rot, ki)
			var q: Quaternion = clip.track_get_key_value(hips_rot, ki)
			var cancel := Quaternion(Vector3.UP, -delta_y * (t / len))
			clip.track_set_key_value(hips_rot, ki, (cancel * q).normalized())
	return clip


static func _build_stumble_clip(hit_stomach: Animation) -> Animation:
	var clip := _retime_clip(hit_stomach, 0.65)
	_mod_rot_keys(clip, "Chest", func(u: float) -> Quaternion:
		var w := sin(u * PI)
		return Quaternion.from_euler(Vector3(deg_to_rad(18.0 * w), 0.0, deg_to_rad(10.0 * sin(u * TAU)))))
	_mod_rot_keys(clip, "RightUpperLeg", func(u: float) -> Quaternion:
		return Quaternion.from_euler(Vector3(deg_to_rad(-22.0 * sin(u * PI)), 0.0, 0.0)))
	_mod_rot_keys(clip, "RightLowerLeg", func(u: float) -> Quaternion:
		return Quaternion.from_euler(Vector3(deg_to_rad(32.0 * sin(u * PI)), 0.0, 0.0)))
	return clip


static func _build_stun_clip(hit_head: Animation) -> Animation:
	var clip := _retime_clip(hit_head, 1.20)
	_mod_rot_keys(clip, "Head", func(u: float) -> Quaternion:
		var sway := sin(u * PI * 3.0) * (1.0 - u)
		return Quaternion.from_euler(Vector3(deg_to_rad(-20.0 * exp(-u * 4.0) + 12.0 * sway), deg_to_rad(18.0 * sway), deg_to_rad(12.0 * sway))))
	_mod_rot_keys(clip, "LeftUpperArm", func(u: float) -> Quaternion:
		var raise := sin(clampf(u / 0.85, 0.0, 1.0) * PI)
		return Quaternion.from_euler(Vector3(deg_to_rad(-55.0 * raise), 0.0, deg_to_rad(-25.0 * raise))))
	_mod_rot_keys(clip, "LeftLowerArm", func(u: float) -> Quaternion:
		var raise := sin(clampf(u / 0.85, 0.0, 1.0) * PI)
		return Quaternion.from_euler(Vector3(deg_to_rad(-65.0 * raise), 0.0, 0.0)))
	return clip


static func _build_disarm_drop_clip(hit_sr: Animation) -> Animation:
	var clip := _retime_clip(hit_sr, 0.55)
	_mod_rot_keys(clip, "RightUpperArm", func(u: float) -> Quaternion:
		var w := sin(u * PI)
		return Quaternion.from_euler(Vector3(deg_to_rad(15.0 * w), 0.0, deg_to_rad(40.0 * w))))
	_mod_rot_keys(clip, "LeftUpperArm", func(u: float) -> Quaternion:
		var w := sin(u * PI)
		return Quaternion.from_euler(Vector3(deg_to_rad(-25.0 * w), deg_to_rad(-30.0 * w), 0.0)))
	return clip


static func _build_disarm_idle_clip(idle_tired: Animation) -> Animation:
	var clip := idle_tired.duplicate(true) as Animation
	_mod_rot_keys(clip, "Chest", func(_u: float) -> Quaternion:
		return Quaternion.from_euler(Vector3(deg_to_rad(12.0), 0.0, 0.0)))
	_mod_rot_keys(clip, "RightUpperArm", func(_u: float) -> Quaternion:
		return Quaternion.from_euler(Vector3(deg_to_rad(-30.0), deg_to_rad(25.0), deg_to_rad(-18.0))))
	_mod_rot_keys(clip, "RightLowerArm", func(_u: float) -> Quaternion:
		return Quaternion.from_euler(Vector3(deg_to_rad(-65.0), 0.0, 0.0)))
	_mod_rot_keys(clip, "LeftUpperArm", func(_u: float) -> Quaternion:
		return Quaternion.from_euler(Vector3(deg_to_rad(-28.0), deg_to_rad(-28.0), deg_to_rad(15.0))))
	_mod_rot_keys(clip, "LeftLowerArm", func(_u: float) -> Quaternion:
		return Quaternion.from_euler(Vector3(deg_to_rad(-55.0), 0.0, 0.0)))
	return clip


static func _build_death_head_clip(death01: Animation) -> Animation:
	var clip := _retime_clip(death01, 1.15)
	_mod_rot_keys(clip, "Head", func(u: float) -> Quaternion:
		return Quaternion.from_euler(Vector3(deg_to_rad(-30.0 * exp(-u * 6.0)), 0.0, 0.0)))
	return clip


static func _build_death_bleedout_clip(death01: Animation) -> Animation:
	var clip := _retime_clip(death01, 3.20)
	_mod_rot_keys(clip, "Chest", func(u: float) -> Quaternion:
		var slump := clampf(u * 2.0, 0.0, 1.0)
		return Quaternion.from_euler(Vector3(deg_to_rad(18.0 * slump * (1.0 - u)), 0.0, 0.0)))
	return clip


static func _build_death_abdomen_clip(death02: Animation) -> Animation:
	var clip := _retime_clip(death02, 2.20)
	_mod_rot_keys(clip, "Spine", func(u: float) -> Quaternion:
		var bend := sin(clampf(u * 2.2, 0.0, 1.0) * PI)
		return Quaternion.from_euler(Vector3(deg_to_rad(26.0 * bend), 0.0, 0.0)))
	_mod_rot_keys(clip, "Chest", func(u: float) -> Quaternion:
		var bend := sin(clampf(u * 2.2, 0.0, 1.0) * PI)
		return Quaternion.from_euler(Vector3(deg_to_rad(22.0 * bend), 0.0, 0.0)))
	return clip


static func _build_death_crawl_clip(crawl_idle: Animation) -> Animation:
	var clip := _retime_clip(crawl_idle, 0.95)
	for ti in clip.get_track_count():
		if clip.track_get_type(ti) == Animation.TYPE_POSITION_3D and String(clip.track_get_path(ti)).ends_with(":Hips"):
			for ki in clip.track_get_key_count(ti):
				var u := clampf(clip.track_get_key_time(ti, ki) / 0.95, 0.0, 1.0)
				var k := u * u * (3.0 - 2.0 * u)
				var p: Vector3 = clip.track_get_key_value(ti, ki)
				clip.track_set_key_value(ti, ki, p + Vector3(0.0, -0.09 * k, 0.0))
	_mod_rot_keys(clip, "Chest", func(u: float) -> Quaternion:
		return Quaternion.from_euler(Vector3(deg_to_rad(22.0 * minf(1.0, u * 1.4)), 0.0, deg_to_rad(12.0 * minf(1.0, u * 1.4)))))
	_mod_rot_keys(clip, "Head", func(u: float) -> Quaternion:
		return Quaternion.from_euler(Vector3(deg_to_rad(32.0 * minf(1.0, u * 1.5)), deg_to_rad(20.0 * minf(1.0, u * 1.5)), 0.0)))
	_mod_rot_keys(clip, "LeftUpperArm", func(u: float) -> Quaternion:
		return Quaternion.from_euler(Vector3(0.0, 0.0, deg_to_rad(25.0 * minf(1.0, u * 1.4)))))
	_mod_rot_keys(clip, "RightUpperArm", func(u: float) -> Quaternion:
		return Quaternion.from_euler(Vector3(0.0, 0.0, deg_to_rad(-25.0 * minf(1.0, u * 1.4)))))
	return clip


func bind(char_root: Node3D, unit_kind: String = "swat") -> void:
	_char_root = char_root
	_unit_kind = unit_kind if not unit_kind.is_empty() else "swat"
	var sks := char_root.find_children("*", "Skeleton3D", true, false)
	if sks.is_empty():
		return
	_sk = sks[0] as Skeleton3D
	_sk.unique_name_in_owner = true

	_ap = AnimationPlayer.new()
	_ap.name = "MocapAnimPlayer"
	char_root.add_child(_ap)
	_ap.root_node = NodePath("..")
	_ap.add_animation_library("", _get_shared_library())

	_build_animation_tree()
	_char_root.move_child(_tree, 0)
	_tree.process_priority = -10
	_create_right_hand_attachment()
	_upper_mod = UpperBodyModifierScript.new()
	_upper_mod.name = "UpperBodyModifier"
	_upper_mod.apply_tuning(_tuning)
	_upper_mod.breathe_phase = randf() * TAU
	_upper_mod.breathe_rate = randf_range(1.6, 2.2)
	_sk.add_child(_upper_mod)
	_look_timer = randf_range(float(_tuning.look_around_min_cd), float(_tuning.look_around_max_cd))
	_metrics = AnimMetricsScript.new()
	_metrics.bind(_sk, "Locomotion")


func _create_right_hand_attachment() -> void:
	if _sk == null:
		return
	_weapon_attach = BoneAttachment3D.new()
	_weapon_attach.name = "RightHandWeaponAttach"
	_weapon_attach.bone_name = "RightHand"
	_sk.add_child(_weapon_attach)
	_sling_attach = BoneAttachment3D.new()
	_sling_attach.name = "WeaponSlingAttach"
	_sling_attach.bone_name = "UpperChest"
	_sk.add_child(_sling_attach)


func _resolve_weapon_profile(unit_kind: String, weapon_kind: String) -> Dictionary:
	var profiles: Dictionary = _tuning.weapon_profiles
	var combo := "%s:%s" % [unit_kind, weapon_kind]
	if profiles.has(combo):
		return profiles[combo]
	if profiles.has(weapon_kind):
		return profiles[weapon_kind]
	return profiles["ar"]


func attach_weapon(weapon_node: Node3D, weapon_kind: String = "ar") -> void:
	if _weapon_attach == null or weapon_node == null:
		return
	if _weapon != null and is_instance_valid(_weapon) and _weapon != weapon_node:
		_weapon.queue_free()
	var profiles: Dictionary = _tuning.weapon_profiles
	_weapon_kind = weapon_kind if profiles.has(weapon_kind) else "ar"
	var prof: Dictionary = _resolve_weapon_profile(_unit_kind, _weapon_kind)
	if weapon_node.get_parent():
		weapon_node.get_parent().remove_child(weapon_node)
	_weapon_attach.add_child(weapon_node)
	_weapon = weapon_node
	_slung = false
	_sling_blend = 1.0
	weapon_node.scale = prof["scale"]
	weapon_node.position = prof["hand_pos"]
	weapon_node.rotation_degrees = prof["hand_rot_deg"]

	var existing := weapon_node.get_node_or_null("Foregrip") as Marker3D
	if existing == null:
		existing = Marker3D.new()
		existing.name = "Foregrip"
		weapon_node.add_child(existing)
	existing.position = prof["foregrip_local"]
	_foregrip_marker = existing
	if _upper_mod:
		_upper_mod.foregrip_target = _foregrip_marker


func get_skeleton() -> Skeleton3D:
	return _sk


func get_animation_tree() -> AnimationTree:
	return _tree


func get_current_base_state() -> String:
	return _current_base_state


func get_upper_modifier():
	return _upper_mod


func reset_metrics() -> void:
	if _metrics:
		var node_name := String(_base_playback.get_current_node()) if _base_playback else "Locomotion"
		_metrics.reset("Locomotion" if node_name.is_empty() else node_name)


func set_auto_sample_metrics(enabled: bool) -> void:
	_auto_sample_metrics = enabled


func get_metrics_summary() -> Dictionary:
	return _metrics.get_summary() if _metrics else {}


func sample_metrics_now(delta: float, is_crawling: bool = false, is_crouching: bool = false, is_dead: bool = false) -> void:
	if _metrics:
		_metrics.sample(delta, is_crawling, is_crouching, is_dead)


func _make_blend_space_2d(points: Array, min_sp: Vector2, max_sp: Vector2) -> AnimationNodeBlendSpace2D:
	var bs := AnimationNodeBlendSpace2D.new()
	bs.blend_mode = AnimationNodeBlendSpace2D.BLEND_MODE_INTERPOLATED
	bs.min_space = min_sp
	bs.max_space = max_sp
	for pt in points:
		var an := AnimationNodeAnimation.new()
		an.animation = pt[0]
		bs.add_blend_point(an, pt[1], -1, pt[0])
	return bs


func _build_animation_tree() -> void:
	_tree = AnimationTree.new()
	_tree.name = "MocapAnimTree"
	_char_root.add_child(_tree)
	_tree.anim_player = _tree.get_path_to(_ap)
	_tree.root_node = NodePath("..")

	var blend_tree := AnimationNodeBlendTree.new()

	# 1. Locomotion BlendSpaces
	var loco_tree := AnimationNodeBlendTree.new()
	loco_tree.add_node("StandLoco", _make_blend_space_2d(STAND_POINTS, Vector2(-3.5, -3.5), Vector2(3.5, 4.2)))
	var look_anim := AnimationNodeAnimation.new()
	look_anim.animation = "Idle_LookAround"
	loco_tree.add_node("IdleLookAnim", look_anim)
	loco_tree.add_node("LookAroundMix", AnimationNodeBlend2.new())
	loco_tree.connect_node("LookAroundMix", 0, "StandLoco")
	loco_tree.connect_node("LookAroundMix", 1, "IdleLookAnim")

	var tired_anim := AnimationNodeAnimation.new()
	tired_anim.animation = "Idle_Tired"
	loco_tree.add_node("TiredIdleAnim", tired_anim)
	loco_tree.add_node("TiredMix", AnimationNodeBlend2.new())
	loco_tree.connect_node("TiredMix", 0, "LookAroundMix")
	loco_tree.connect_node("TiredMix", 1, "TiredIdleAnim")

	var limp_anim := AnimationNodeAnimation.new()
	limp_anim.animation = "Limp_Walk"
	loco_tree.add_node("LimpAnim", limp_anim)
	loco_tree.add_node("LimpMix", AnimationNodeBlend2.new())
	loco_tree.connect_node("LimpMix", 0, "TiredMix")
	loco_tree.connect_node("LimpMix", 1, "LimpAnim")

	var crouch_bs := _make_blend_space_2d(CROUCH_POINTS, Vector2(-1.0, -1.0), Vector2(1.0, 1.0))
	var crawl_bs := _make_blend_space_2d(CRAWL_POINTS, Vector2(-0.7, -0.7), Vector2(0.7, 0.7))
	loco_tree.add_node("CrouchLoco", crouch_bs)
	loco_tree.add_node("CrawlLoco", crawl_bs)

	loco_tree.add_node("StandCrouchMix", AnimationNodeBlend2.new())
	loco_tree.connect_node("StandCrouchMix", 0, "LimpMix")
	loco_tree.connect_node("StandCrouchMix", 1, "CrouchLoco")

	loco_tree.add_node("CrouchCrawlMix", AnimationNodeBlend2.new())
	loco_tree.connect_node("CrouchCrawlMix", 0, "StandCrouchMix")
	loco_tree.connect_node("CrouchCrawlMix", 1, "CrawlLoco")
	loco_tree.connect_node("output", 0, "CrouchCrawlMix")

	var sm := AnimationNodeStateMachine.new()
	sm.add_node("Locomotion", loco_tree)
	var tt: Dictionary = _tuning.transition_tuning
	for dname in DEATH_STATES:
		var dn := AnimationNodeAnimation.new()
		dn.animation = dname
		sm.add_node(dname, dn)
		var dtr := AnimationNodeStateMachineTransition.new()
		dtr.xfade_time = float(tt["to_death"])
		sm.add_transition("Locomotion", dname, dtr)
	var vic := AnimationNodeAnimation.new()
	vic.animation = "Celebration"
	sm.add_node("Victory", vic)
	var v_in := AnimationNodeStateMachineTransition.new()
	v_in.xfade_time = float(tt.get("to_end_round", 0.22))
	sm.add_transition("Locomotion", "Victory", v_in)
	var v_out := AnimationNodeStateMachineTransition.new()
	v_out.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_AT_END
	v_out.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	v_out.xfade_time = 0.25
	sm.add_transition("Victory", "Locomotion", v_out)

	var def_an := AnimationNodeAnimation.new()
	def_an.animation = "Idle_Tired"
	sm.add_node("Defeat", def_an)
	var def_in := AnimationNodeStateMachineTransition.new()
	def_in.xfade_time = float(tt.get("to_end_round", 0.22))
	sm.add_transition("Locomotion", "Defeat", def_in)

	var start_tr := AnimationNodeStateMachineTransition.new()
	start_tr.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	sm.add_transition("Start", "Locomotion", start_tr)
	blend_tree.add_node("BaseState", sm)

	var loco_scale := AnimationNodeTimeScale.new()
	blend_tree.add_node("LocoScale", loco_scale)
	blend_tree.connect_node("LocoScale", 0, "BaseState")

	# 2. In-place Turn OneShot
	var turn_sm := AnimationNodeStateMachine.new()
	for tn in TURN_NAMES:
		var tan := AnimationNodeAnimation.new()
		tan.animation = tn
		turn_sm.add_node(tn, tan)
		var tend := AnimationNodeStateMachineTransition.new()
		tend.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_AT_END
		tend.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
		turn_sm.add_transition(tn, "End", tend)
	var t_start := AnimationNodeStateMachineTransition.new()
	t_start.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	turn_sm.add_transition("Start", "Turn90_L_InPlace", t_start)
	blend_tree.add_node("TurnState", turn_sm)
	var turn_scale := AnimationNodeTimeScale.new()
	blend_tree.add_node("TurnScale", turn_scale)
	blend_tree.connect_node("TurnScale", 0, "TurnState")
	var turn_oneshot := AnimationNodeOneShot.new()
	turn_oneshot.fadein_time = 0.12
	turn_oneshot.fadeout_time = 0.20
	blend_tree.add_node("TurnOneShot", turn_oneshot)
	blend_tree.connect_node("TurnOneShot", 0, "LocoScale")
	blend_tree.connect_node("TurnOneShot", 1, "TurnScale")

	# 3. Action OneShot + ActionScale (Dodge, Stumble, Stun, Disarm_Drop, Crawl_Enter, Crouch_Enter/Exit)
	var action_state := AnimationNodeStateMachine.new()
	for act_name in ACTION_NAMES:
		var an := AnimationNodeAnimation.new()
		an.animation = act_name
		action_state.add_node(act_name, an)
		var aend := AnimationNodeStateMachineTransition.new()
		aend.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_AT_END
		aend.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
		action_state.add_transition(act_name, "End", aend)
	var act_start := AnimationNodeStateMachineTransition.new()
	act_start.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	action_state.add_transition("Start", "Stumble_Leg", act_start)
	for a_from in ACTION_NAMES:
		for a_to in ACTION_NAMES:
			if a_from != a_to:
				var atr := AnimationNodeStateMachineTransition.new()
				atr.xfade_time = 0.08
				action_state.add_transition(a_from, a_to, atr)
	blend_tree.add_node("ActionState", action_state)

	var action_scale := AnimationNodeTimeScale.new()
	blend_tree.add_node("ActionScale", action_scale)
	blend_tree.connect_node("ActionScale", 0, "ActionState")

	var action_oneshot := AnimationNodeOneShot.new()
	action_oneshot.fadein_time = 0.08
	action_oneshot.fadeout_time = 0.18
	blend_tree.add_node("ActionOneShot", action_oneshot)
	blend_tree.connect_node("ActionOneShot", 0, "TurnOneShot")
	blend_tree.connect_node("ActionOneShot", 1, "ActionScale")

	# 4. Upper-body AimSpace -> SmgAimMix -> PeekMix -> InjuredAimMix -> CrawlAimMix -> SprintAimMix -> DisarmMix
	blend_tree.add_node("AimSpace", _make_blend_space_2d(AIM_POINTS, Vector2(-1.0, -1.0), Vector2(1.0, 1.0)))
	var smg_aim_anim := AnimationNodeAnimation.new()
	smg_aim_anim.animation = "Rifle_Aim_SMG"
	blend_tree.add_node("SmgAimAnim", smg_aim_anim)
	var smg_aim_mix := AnimationNodeBlend2.new()
	blend_tree.add_node("SmgAimMix", smg_aim_mix)
	blend_tree.connect_node("SmgAimMix", 0, "AimSpace")
	blend_tree.connect_node("SmgAimMix", 1, "SmgAimAnim")

	var pistol_aim_anim := AnimationNodeAnimation.new()
	pistol_aim_anim.animation = "Pistol_Idle"
	blend_tree.add_node("PistolAimAnim", pistol_aim_anim)
	var pistol_aim_mix := AnimationNodeBlend2.new()
	blend_tree.add_node("PistolAimMix", pistol_aim_mix)
	blend_tree.connect_node("PistolAimMix", 0, "SmgAimMix")
	blend_tree.connect_node("PistolAimMix", 1, "PistolAimAnim")

	var peek_space := AnimationNodeBlendSpace1D.new()
	peek_space.min_space = -1.0
	peek_space.max_space = 1.0
	var pk_l := AnimationNodeAnimation.new()
	pk_l.animation = "Rifle_Peek_L"
	peek_space.add_blend_point(pk_l, -1.0, -1, "Rifle_Peek_L")
	var pk_r := AnimationNodeAnimation.new()
	pk_r.animation = "Rifle_Peek_R"
	peek_space.add_blend_point(pk_r, 1.0, -1, "Rifle_Peek_R")
	blend_tree.add_node("PeekSpace", peek_space)
	var peek_mix := AnimationNodeBlend2.new()
	blend_tree.add_node("PeekMix", peek_mix)
	blend_tree.connect_node("PeekMix", 0, "PistolAimMix")
	blend_tree.connect_node("PeekMix", 1, "PeekSpace")

	var inj_anim := AnimationNodeAnimation.new()
	inj_anim.animation = "Rifle_Aim_Injured"
	blend_tree.add_node("InjuredAimAnim", inj_anim)
	var inj_mix := AnimationNodeBlend2.new()
	blend_tree.add_node("InjuredAimMix", inj_mix)
	blend_tree.connect_node("InjuredAimMix", 0, "PeekMix")
	blend_tree.connect_node("InjuredAimMix", 1, "InjuredAimAnim")

	var crawl_aim_anim := AnimationNodeAnimation.new()
	crawl_aim_anim.animation = "Rifle_Aim_Crawl"
	blend_tree.add_node("CrawlAimAnim", crawl_aim_anim)
	var crawl_aim_mix := AnimationNodeBlend2.new()
	blend_tree.add_node("CrawlAimMix", crawl_aim_mix)
	blend_tree.connect_node("CrawlAimMix", 0, "InjuredAimMix")
	blend_tree.connect_node("CrawlAimMix", 1, "CrawlAimAnim")

	var sprint_aim_anim := AnimationNodeAnimation.new()
	sprint_aim_anim.animation = "Rifle_Sprint"
	blend_tree.add_node("SprintAimAnim", sprint_aim_anim)
	var sprint_aim_mix := AnimationNodeBlend2.new()
	blend_tree.add_node("SprintAimMix", sprint_aim_mix)
	blend_tree.connect_node("SprintAimMix", 0, "CrawlAimMix")
	blend_tree.connect_node("SprintAimMix", 1, "SprintAimAnim")

	var disarm_anim := AnimationNodeAnimation.new()
	disarm_anim.animation = "Disarm_Idle"
	blend_tree.add_node("DisarmIdleAnim", disarm_anim)
	var disarm_mix := AnimationNodeBlend2.new()
	blend_tree.add_node("DisarmMix", disarm_mix)
	blend_tree.connect_node("DisarmMix", 0, "SprintAimMix")
	blend_tree.connect_node("DisarmMix", 1, "DisarmIdleAnim")

	var upper_shoot_anim := AnimationNodeAnimation.new()
	upper_shoot_anim.animation = "Rifle_Shoot"
	blend_tree.add_node("UpperShootAnim", upper_shoot_anim)
	var pistol_shoot_anim := AnimationNodeAnimation.new()
	pistol_shoot_anim.animation = "Pistol_Shoot"
	blend_tree.add_node("PistolShootAnim", pistol_shoot_anim)
	var shoot_weapon_mix := AnimationNodeBlend2.new()
	blend_tree.add_node("ShootWeaponMix", shoot_weapon_mix)
	blend_tree.connect_node("ShootWeaponMix", 0, "UpperShootAnim")
	blend_tree.connect_node("ShootWeaponMix", 1, "PistolShootAnim")
	var upper_shoot := AnimationNodeOneShot.new()
	upper_shoot.fadein_time = 0.03
	upper_shoot.fadeout_time = 0.10
	blend_tree.add_node("UpperShoot", upper_shoot)
	# Phase 9: surrender = kneel (Crouch_Idle) under the procedural hands-up arm layer
	var surrender_anim := AnimationNodeAnimation.new()
	surrender_anim.animation = "Crouch_Idle"
	blend_tree.add_node("SurrenderAnim", surrender_anim)
	var surrender_mix := AnimationNodeBlend2.new()
	blend_tree.add_node("SurrenderMix", surrender_mix)
	blend_tree.connect_node("SurrenderMix", 0, "DisarmMix")
	blend_tree.connect_node("SurrenderMix", 1, "SurrenderAnim")
	blend_tree.connect_node("UpperShoot", 0, "SurrenderMix")
	blend_tree.connect_node("UpperShoot", 1, "ShootWeaponMix")

	var reload_stand := AnimationNodeAnimation.new()
	reload_stand.animation = "Rifle_Reload"
	blend_tree.add_node("ReloadStandAnim", reload_stand)
	var reload_crouch := AnimationNodeAnimation.new()
	reload_crouch.animation = "Rifle_Reload_Crouch"
	blend_tree.add_node("ReloadCrouchAnim", reload_crouch)
	var reload_stance_mix := AnimationNodeBlend2.new()
	blend_tree.add_node("ReloadStanceMix", reload_stance_mix)
	blend_tree.connect_node("ReloadStanceMix", 0, "ReloadStandAnim")
	blend_tree.connect_node("ReloadStanceMix", 1, "ReloadCrouchAnim")
	var pistol_reload_anim := AnimationNodeAnimation.new()
	pistol_reload_anim.animation = "Pistol_Reload"
	blend_tree.add_node("PistolReloadAnim", pistol_reload_anim)
	var reload_weapon_mix := AnimationNodeBlend2.new()
	blend_tree.add_node("ReloadWeaponMix", reload_weapon_mix)
	blend_tree.connect_node("ReloadWeaponMix", 0, "ReloadStanceMix")
	blend_tree.connect_node("ReloadWeaponMix", 1, "PistolReloadAnim")

	var reload_scale := AnimationNodeTimeScale.new()
	blend_tree.add_node("ReloadScale", reload_scale)
	blend_tree.connect_node("ReloadScale", 0, "ReloadWeaponMix")

	var upper_reload := AnimationNodeOneShot.new()
	upper_reload.fadein_time = 0.10
	upper_reload.fadeout_time = 0.15
	blend_tree.add_node("UpperReload", upper_reload)
	blend_tree.connect_node("UpperReload", 0, "UpperShoot")
	blend_tree.connect_node("UpperReload", 1, "ReloadScale")

	# Full Bandage cycle: Bandage_Enter -> Bandage (loop) -> Bandage_Exit
	var band_sm := AnimationNodeStateMachine.new()
	for bn in ["Bandage_Enter", "Bandage", "Bandage_Exit"]:
		var ban := AnimationNodeAnimation.new()
		ban.animation = bn
		band_sm.add_node(bn, ban)
	var b_start := AnimationNodeStateMachineTransition.new()
	b_start.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	band_sm.add_transition("Start", "Bandage_Enter", b_start)
	var b_enter_loop := AnimationNodeStateMachineTransition.new()
	b_enter_loop.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_AT_END
	b_enter_loop.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	b_enter_loop.xfade_time = 0.08
	band_sm.add_transition("Bandage_Enter", "Bandage", b_enter_loop)
	for b_from in ["Bandage_Enter", "Bandage"]:
		var b_exit := AnimationNodeStateMachineTransition.new()
		b_exit.xfade_time = 0.10
		band_sm.add_transition(b_from, "Bandage_Exit", b_exit)
	blend_tree.add_node("BandageState", band_sm)

	var bandage_mix := AnimationNodeBlend2.new()
	blend_tree.add_node("BandageMix", bandage_mix)
	blend_tree.connect_node("BandageMix", 0, "UpperReload")
	blend_tree.connect_node("BandageMix", 1, "BandageState")

	# 5. Upper-body filtered Blend2 over lower-body locomotion
	var upper_blend := AnimationNodeBlend2.new()
	upper_blend.filter_enabled = true
	for bname in UPPER_BODY_BONES:
		upper_blend.set_filter_path(NodePath("%GeneralSkeleton:" + bname), true)
	blend_tree.add_node("UpperBlend", upper_blend)
	blend_tree.connect_node("UpperBlend", 0, "ActionOneShot")
	blend_tree.connect_node("UpperBlend", 1, "BandageMix")
	blend_tree.connect_node("output", 0, "UpperBlend")

	_tree.tree_root = blend_tree
	_tree.callback_mode_process = AnimationTree.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	_tree.active = true
	_tree.set("parameters/TurnScale/scale", float(_tuning.turn_play_scale))
	_tree.set("parameters/ActionScale/scale", 1.0)
	_base_playback = _tree.get("parameters/BaseState/playback")


func trigger_recoil() -> void:
	_sprint_fire_hold = 0.35
	if _lod_level >= 2:
		return
	if _tree:
		_tree.set("parameters/UpperShoot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
	if _upper_mod:
		var prof: Dictionary = _resolve_weapon_profile(_unit_kind, _weapon_kind)
		var stance_mult := 0.45 if _stance >= 0.75 else (0.68 if _stance >= 0.25 else 1.0)
		_upper_mod.trigger_recoil(float(prof["recoil_deg"]) * float(_tuning.recoil_gain), stance_mult)


func trigger_dodge(side_sign: float, duration: float = -1.0) -> void:
	if _tree == null:
		return
	var dur := float(_tuning.default_dodge_duration) if duration <= 0.0 else duration
	var scale := clampf(float(_tuning.dodge_clip_length) / maxf(0.25, dur), 1.0, 2.4)
	_fire_action("Dodge_Right" if side_sign >= 0.0 else "Dodge_Left", scale, true)


func trigger_hit_flinch(part: String = "TORSO", local_hit_dir: Vector3 = Vector3(0, 0, 1), suppression: float = 0.0) -> void:
	if _upper_mod and _lod_level < 2:
		_upper_mod.trigger_hit(part, local_hit_dir, suppression)


func trigger_stumble() -> void:
	_fire_action("Stumble_Leg", 1.0, true)


func trigger_stun() -> void:
	_fire_action("Stun_Helmet", 1.0, true)


func trigger_disarm() -> void:
	_weapon = null
	_foregrip_marker = null
	if _upper_mod:
		_upper_mod.foregrip_target = null
	_fire_action("Disarm_Drop", 1.0, true)


## Phase 9: hands-up surrender pose (procedural arm layer in UpperBodyModifier). Call after trigger_disarm(): the
## arms start rising once the weapon drop (Disarm_Drop, 0.55 s) has played.
const SURRENDER_RAISE_DELAY := 0.6


func trigger_surrender(raise_delay: float = SURRENDER_RAISE_DELAY) -> void:
	_surrendered = true
	if _upper_mod:
		_upper_mod.foregrip_target = null
		_upper_mod.hands_up_target = 1.0
		_upper_mod.hands_up_delay = raise_delay
		_upper_mod.active = true


func trigger_crawl_enter() -> void:
	_fire_action("Crawl_Enter", 1.0, true)


func trigger_suppress_duck(intensity: float = 1.0) -> void:
	if _upper_mod:
		_upper_mod.trigger_suppress_duck(intensity)


func _fire_action(act_name: String, time_scale: float = 1.0, full_body: bool = true) -> void:
	if _tree == null:
		return
	_abort_turn()
	_lod_force_tick = true
	_action_full_body = full_body
	_tree.set("parameters/ActionScale/scale", time_scale)
	var act_pb: AnimationNodeStateMachinePlayback = _tree.get("parameters/ActionState/playback")
	if act_pb:
		act_pb.start(act_name)
	_tree.set("parameters/ActionOneShot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


func _abort_turn() -> void:
	_idle_yaw_accum = 0.0
	if _tree and bool(_tree.get("parameters/TurnOneShot/active")):
		_tree.set("parameters/TurnOneShot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)


func _pick_death_anim(cause: String, is_crawling: bool) -> String:
	if is_crawling or cause == "CRAWL":
		return "Death_Crawl"
	match cause:
		"HEAD": return "Death_Head"
		"ABDOMEN": return "Death_Abdomen"
		"BLEEDOUT": return "Death_Bleedout"
		"CHEST", "TORSO": return "Death_Chest"
	return "Death01" if randf() < 0.5 else "Death02"


func update(
	delta: float,
	local_vel: Vector3,
	move_speed: float,
	is_dead: bool,
	is_crouching: bool,
	is_crawling: bool,
	is_stumbling: bool,
	is_reloading: bool,
	is_disarmed: bool,
	is_arm_injured: bool,
	is_limping: bool,
	is_bleeding: bool,
	is_bandaging: bool = false,
	reload_total: float = 0.0,
	aim_pitch_deg: float = 0.0,
	aim_yaw_deg: float = 0.0,
	arm_injury_level: float = -1.0,
	suppression_level: float = 0.0,
	death_cause: String = "",
	death_hit_local_dir: Vector3 = Vector3.ZERO,
	peek_vec: Vector2 = Vector2.ZERO,
	is_flanking: bool = false,
	is_in_cover: bool = false,
	match_outcome: int = 0
) -> void:
	if _tree == null or _base_playback == null:
		return
	if is_dead and _surrendered:
		_surrendered = false
		if _upper_mod:
			_upper_mod.hands_up_target = 0.0
			_upper_mod._hands_up = 0.0
			_upper_mod.active = (_lod_level < 2)

	_lod_accum_dt += delta
	_lod_frame_idx += 1
	var urgent := _lod_force_tick or (is_dead and not _dead_played) or (match_outcome != 0 and not _end_played)
	var interval := 1
	if _lod_level == 1:
		interval = maxi(1, int(_tuning.lod_mid_interval))
	elif _lod_level == 2:
		interval = maxi(1, int(_tuning.lod_far_interval))
	if not urgent and interval > 1 and not _lod_external_pacing and (_lod_frame_idx % interval) != 0:
		return
	_lod_force_tick = false
	var dt := _lod_accum_dt
	_lod_accum_dt = 0.0
	if ((is_dead and not _dead_played) or (match_outcome != 0 and not _end_played)) and _lod_level > 0:
		_tree.callback_mode_process = AnimationTree.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	elif _lod_level > 0:
		_tree.advance(dt)

	if _metrics and _auto_sample_metrics:
		_metrics.sample(dt, is_crawling, is_crouching, is_dead)

	if is_dead:
		_abort_turn()
		_tree.set("parameters/LocoScale/scale", 1.0)
		_tree.set("parameters/UpperBlend/blend_amount", 0.0)
		if _upper_mod:
			_upper_mod.ik_weight = 0.0
			_upper_mod.suppress_level = 0.0
			_upper_mod.peek_target = Vector2.ZERO
			_upper_mod.flank_lean = 0.0
			_upper_mod.reset_recoil()
		if not _dead_played:
			_dead_played = true
			_tree.set("parameters/ActionOneShot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)
			_current_base_state = _pick_death_anim(death_cause, is_crawling)
			_base_playback.travel(_current_base_state)
			if not is_crawling and death_hit_local_dir.length_squared() > 0.01:
				var flat := Vector2(death_hit_local_dir.x, death_hit_local_dir.z).normalized()
				_death_turn_rem = clampf(atan2(flat.x, flat.y), -1.3, 1.3)
			if _metrics:
				_metrics.record_state(_current_base_state)
		elif absf(_death_turn_rem) > 0.005 and _char_root:
			var step_yaw := _death_turn_rem * clampf(dt * 8.0, 0.0, 1.0)
			_char_root.rotation.y += step_yaw
			_death_turn_rem -= step_yaw
		return

	if match_outcome != 0:
		_abort_turn()
		_tree.set("parameters/LocoScale/scale", 1.0)
		_tree.set("parameters/UpperBlend/blend_amount", 0.0)
		_tree.set("parameters/BandageMix/blend_amount", 0.0)
		if not is_disarmed:
			_update_weapon_sling(dt, true)
		if _upper_mod:
			_upper_mod.ik_weight = 0.0
			_upper_mod.suppress_level = 0.0
			_upper_mod.peek_target = Vector2.ZERO
			_upper_mod.flank_lean = 0.0
			_upper_mod.reset_recoil()
		if not _end_played:
			_end_played = true
			_tree.set("parameters/ActionOneShot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)
			_current_base_state = "Victory" if match_outcome > 0 else "Defeat"
			_base_playback.travel(_current_base_state)
			if _metrics:
				_metrics.record_state(_current_base_state)
		return

	if is_disarmed:
		_weapon = null
		_foregrip_marker = null
		if _upper_mod:
			_upper_mod.foregrip_target = null

	var tt: Dictionary = _tuning.transition_tuning

	# Smooth 2D aim offset, Soldier+SMG grip blend, peek cant, sprint carry, injured/crawl/disarmed
	var target_aim := Vector2(clampf(aim_yaw_deg / 26.0, -1.0, 1.0), clampf(aim_pitch_deg / 30.0, -1.0, 1.0))
	_aim_coord = _aim_coord.lerp(target_aim, clampf(dt * float(_tuning.aim_lerp_rate), 0.0, 1.0))
	_tree.set("parameters/AimSpace/blend_position", _aim_coord)

	var want_pistol := 1.0 if _weapon_kind == "pistol" else 0.0
	_pistol_aim_mix = lerpf(_pistol_aim_mix, want_pistol, clampf(dt * 10.0, 0.0, 1.0))
	_tree.set("parameters/PistolAimMix/blend_amount", _pistol_aim_mix)
	_tree.set("parameters/ShootWeaponMix/blend_amount", want_pistol)
	_tree.set("parameters/ReloadWeaponMix/blend_amount", want_pistol)

	var want_smg_aim := 1.0 if ((_unit_kind == "soldier" or _weapon_kind == "smg") and _weapon_kind != "pistol") else 0.0
	var aim_mag := _aim_coord.length()
	var target_smg_mix := want_smg_aim * clampf(1.0 - maxf(0.0, aim_mag - 0.35) * 1.1, 0.25, 0.90)
	_smg_aim_mix = lerpf(_smg_aim_mix, target_smg_mix, clampf(dt * 8.0, 0.0, 1.0))
	_tree.set("parameters/SmgAimMix/blend_amount", _smg_aim_mix)

	var peek_x := clampf(peek_vec.x, -1.0, 1.0)
	var target_peek := 0.75 * absf(peek_x) if (not is_crawling and not is_disarmed and absf(peek_x) > 0.1) else 0.0
	_peek_aim_mix = lerpf(_peek_aim_mix, target_peek, clampf(dt * 9.0, 0.0, 1.0))
	if absf(peek_x) > 0.05:
		_tree.set("parameters/PeekSpace/blend_position", peek_x)
	_tree.set("parameters/PeekMix/blend_amount", _peek_aim_mix)

	var target_inj := arm_injury_level if arm_injury_level >= 0.0 else (1.0 if is_arm_injured else 0.0)
	_injured_aim_mix = lerpf(_injured_aim_mix, clampf(target_inj, 0.0, 1.0), clampf(dt * float(_tuning.injured_aim_rate), 0.0, 1.0))
	_tree.set("parameters/InjuredAimMix/blend_amount", _injured_aim_mix)

	# Bandage Enter -> Loop -> Exit + synchronized chest sling
	var band_pb: AnimationNodeStateMachinePlayback = _tree.get("parameters/BandageState/playback")
	if is_bandaging and not _was_bandaging:
		_bandage_exit_timer = 0.0
		if band_pb:
			band_pb.start("Bandage_Enter")
	elif not is_bandaging and _was_bandaging:
		_bandage_exit_timer = float(_tuning.bandage_exit_duration)
		if band_pb:
			band_pb.travel("Bandage_Exit")
	_was_bandaging = is_bandaging
	if _bandage_exit_timer > 0.0:
		_bandage_exit_timer = maxf(0.0, _bandage_exit_timer - dt)

	var band_active := is_bandaging or _bandage_exit_timer > 0.0
	_bandage_mix = lerpf(_bandage_mix, 1.0 if band_active else 0.0, clampf(dt * float(_tuning.bandage_mix_rate), 0.0, 1.0))
	_tree.set("parameters/BandageMix/blend_amount", _bandage_mix)
	var keep_slung := (is_bandaging or _bandage_exit_timer > 0.22) and not is_disarmed
	_update_weapon_sling(dt, keep_slung)

	# Velocity smoothing with asymmetric accel/decel & hysteresis near zero
	var raw_flat := Vector2(local_vel.x, local_vel.z).length()
	var smooth_rate: float = float(tt["vel_accel_rate"]) if raw_flat > _smooth_vel.length() else float(tt["vel_decel_rate"])
	_smooth_vel = _smooth_vel.lerp(local_vel, clampf(dt * smooth_rate, 0.0, 1.0))
	var flat_speed := Vector2(_smooth_vel.x, _smooth_vel.z).length()
	var move_enter := float(_tuning.move_enter_speed)
	var move_exit := float(_tuning.move_exit_speed)
	if _is_moving:
		if flat_speed < move_exit and raw_flat < move_exit:
			_is_moving = false
	else:
		if raw_flat > move_enter or flat_speed > move_enter:
			_is_moving = true

	var target_crawl_aim := 1.0 if (is_crawling and not _is_moving and not is_disarmed and not band_active) else 0.0
	_crawl_aim_mix = lerpf(_crawl_aim_mix, target_crawl_aim, clampf(dt * float(_tuning.crawl_aim_rate), 0.0, 1.0))
	_tree.set("parameters/CrawlAimMix/blend_amount", _crawl_aim_mix)

	_disarm_mix = lerpf(_disarm_mix, 1.0 if is_disarmed else 0.0, clampf(dt * float(_tuning.disarm_mix_rate), 0.0, 1.0))
	_tree.set("parameters/DisarmMix/blend_amount", _disarm_mix)
	_surrender_mix = lerpf(_surrender_mix, 1.0 if (_surrendered and not is_dead) else 0.0, clampf(dt * float(_tuning.disarm_mix_rate), 0.0, 1.0))
	_tree.set("parameters/SurrenderMix/blend_amount", _surrender_mix)

	# Cover entry/exit & Crawl_Exit (lower-body transitions while keeping aim)
	var action_active := bool(_tree.get("parameters/ActionOneShot/active"))
	var cov_scale := float(_tuning.cover_crouch_action_scale)
	var is_sprinting := _is_moving and flat_speed > float(_tuning.sprint_speed) and not is_crouching and not is_crawling and not is_bleeding and not is_limping and not is_reloading and not is_disarmed
	if not is_crawling and _was_crawling and not action_active:
		_fire_action("Crawl_Exit", 1.8, true)
	elif not is_crawling and not action_active:
		if is_in_cover and not _was_in_cover and is_crouching:
			_fire_action("Crouch_Enter", cov_scale, false)
		elif not is_in_cover and _was_in_cover and not is_crouching:
			_fire_action("Crouch_Exit", cov_scale, false)
	_was_in_cover = is_in_cover
	_was_sprinting = is_sprinting
	_was_crawling = is_crawling

	if _sprint_fire_hold > 0.0:
		_sprint_fire_hold = maxf(0.0, _sprint_fire_hold - dt)
	var target_sprint_aim := 0.85 if (is_sprinting and _sprint_fire_hold <= 0.0) else 0.0
	_sprint_aim_mix = lerpf(_sprint_aim_mix, target_sprint_aim, clampf(dt * 9.0, 0.0, 1.0))
	_tree.set("parameters/SprintAimMix/blend_amount", _sprint_aim_mix)

	var target_stance := 1.0 if is_crawling else (0.5 if (is_crouching or is_stumbling) else 0.0)
	var stance_dur := 0.25
	if target_stance > 0.75 or _stance > 0.75:
		stance_dur = float(tt["to_crawl"] if target_stance > _stance else tt["from_crawl"])
	elif target_stance > _stance:
		stance_dur = float(tt["stand_to_crouch"])
	else:
		stance_dur = float(tt["crouch_to_stand"])
	_stance = move_toward(_stance, target_stance, dt / maxf(0.05, stance_dur))

	var stand_to_crouch := clampf(_stance * 2.0, 0.0, 1.0)
	var crouch_to_crawl := clampf((_stance - 0.5) * 2.0, 0.0, 1.0)
	_tree.set("parameters/BaseState/Locomotion/StandCrouchMix/blend_amount", stand_to_crouch)
	_tree.set("parameters/BaseState/Locomotion/CrouchCrawlMix/blend_amount", crouch_to_crawl)
	_tree.set("parameters/ReloadStanceMix/blend_amount", stand_to_crouch)

	if is_reloading and not _was_reloading:
		var rs := float(_tuning.reload_clip_length) / reload_total if reload_total > 0.1 else 1.0
		_tree.set("parameters/ReloadScale/scale", clampf(rs, 0.4, 2.0))
		_tree.set("parameters/UpperReload/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
	_was_reloading = is_reloading

	var dir_vec := Vector2(_smooth_vel.x, -_smooth_vel.z) if _is_moving else Vector2.ZERO
	var stand_vec := dir_vec
	if stand_vec.length() > 0.01 and (is_limping or is_bleeding) and stand_vec.length() > 1.8:
		stand_vec = stand_vec.normalized() * 1.8
	_tree.set("parameters/BaseState/Locomotion/StandLoco/blend_position", stand_vec)

	var crouch_vec := dir_vec.limit_length(0.8) if dir_vec.length() > 0.8 else dir_vec
	_tree.set("parameters/BaseState/Locomotion/CrouchLoco/blend_position", crouch_vec)

	var crawl_vec := dir_vec.limit_length(0.55) if dir_vec.length() > 0.55 else dir_vec
	_tree.set("parameters/BaseState/Locomotion/CrawlLoco/blend_position", crawl_vec)

	var target_tired := 1.0 if (not _is_moving and (is_bleeding or is_limping) and _stance < 0.25) else 0.0
	_tired_mix = lerpf(_tired_mix, target_tired, clampf(dt * float(tt["tired_blend_rate"]), 0.0, 1.0))
	_tree.set("parameters/BaseState/Locomotion/TiredMix/blend_amount", _tired_mix)

	# Calm stationary Idle_LookAround variation (desynchronized per unit)
	var calm_idle := not _is_moving and not is_crouching and not is_crawling and not is_disarmed and not is_bleeding and not is_limping and suppression_level < 0.25 and _stance < 0.1
	var target_look := 0.0
	if calm_idle:
		if _look_active_rem > 0.0:
			_look_active_rem = maxf(0.0, _look_active_rem - dt)
			target_look = float(_tuning.look_around_blend_max)
		else:
			_look_timer -= dt
			if _look_timer <= 0.0:
				_look_active_rem = randf_range(2.6, 4.2)
				_look_timer = randf_range(float(_tuning.look_around_min_cd), float(_tuning.look_around_max_cd))
	else:
		_look_active_rem = 0.0
	_look_mix = lerpf(_look_mix, target_look, clampf(dt * (3.5 if target_look > 0.0 else 6.0), 0.0, 1.0))
	_tree.set("parameters/BaseState/Locomotion/LookAroundMix/blend_amount", _look_mix)

	var injury_weight := 1.0 if is_limping else (0.55 if is_bleeding else 0.0)
	var target_limp := injury_weight if (_is_moving and _stance < 0.25) else 0.0
	_limp_mix = lerpf(_limp_mix, target_limp, clampf(dt * float(tt["limp_blend_rate"]), 0.0, 1.0))
	_tree.set("parameters/BaseState/Locomotion/LimpMix/blend_amount", _limp_mix)

	var label := _describe_loco_label(is_crawling, is_crouching, is_stumbling, is_limping, is_bleeding, is_disarmed, flat_speed)
	if label != _current_base_state:
		_current_base_state = label
	if _metrics:
		var node_name := String(_base_playback.get_current_node()) if _base_playback else "Locomotion"
		if not node_name.is_empty():
			_metrics.record_state(node_name)

	_apply_locomotion_scale(flat_speed, dir_vec)
	_update_idle_turn(dt, is_crawling or is_crouching or is_stumbling)

	# UpperBlend: full 1.0 during stationary crawl aiming (uses Rifle_Aim_Crawl), 0.0 during crawl movement or full-body actions
	action_active = bool(_tree.get("parameters/ActionOneShot/active"))
	var reload_active := is_reloading or bool(_tree.get("parameters/UpperReload/active"))
	var target_upper := 0.0 if ((action_active and _action_full_body) or (is_crawling and (_is_moving or band_active))) else 1.0
	_upper_blend = lerpf(_upper_blend, target_upper, clampf(dt * float(_tuning.upper_blend_rate), 0.0, 1.0))
	_tree.set("parameters/UpperBlend/blend_amount", _upper_blend)

	var want_ik := (
		_foregrip_marker != null
		and _weapon_kind != "pistol"
		and not is_disarmed
		and not reload_active
		and not band_active
		and not (action_active and _action_full_body)
		and not (is_crawling and _is_moving)
		and _injured_aim_mix < 0.75
	)
	_ik_weight = lerpf(_ik_weight, 1.0 if want_ik else 0.0, clampf(dt * float(_tuning.ik_weight_rate), 0.0, 1.0))
	if _upper_mod:
		_upper_mod.suppress_level = clampf(suppression_level, 0.0, 1.0)
		_upper_mod.peek_target = Vector2.ZERO if (is_crawling or is_disarmed or band_active) else peek_vec
		_upper_mod.flank_lean = 1.0 if (is_flanking and _is_moving and _stance < 0.25 and not band_active) else 0.0
		_upper_mod.flank_head_yaw_deg = aim_yaw_deg
		_upper_mod.ik_weight = _ik_weight * _upper_blend
		var holding := not is_disarmed and not _slung
		var open_hand := 0.0 if _upper_mod.hands_up_target > 0.0 else 0.2
		_upper_mod.grip_right_target = 1.0 if holding else open_hand
		_upper_mod.grip_left_target = (0.55 if reload_active else 1.0) if holding else open_hand
		_upper_mod.breathe_weight = 0.0 if (action_active or reload_active or band_active or (is_crawling and _is_moving)) else (1.0 - _sprint_aim_mix * 0.7)


func _update_idle_turn(delta: float, suppressed_posture: bool) -> void:
	if _char_root == null or not _char_root.is_inside_tree():
		return
	var cur_yaw := atan2(-_char_root.global_basis.z.x, -_char_root.global_basis.z.z)
	if not _has_prev_yaw:
		_has_prev_yaw = true
		_prev_world_yaw = cur_yaw
		return
	var dyaw := wrapf(cur_yaw - _prev_world_yaw, -PI, PI)
	_prev_world_yaw = cur_yaw

	if _is_moving or suppressed_posture or _stance > 0.25:
		_abort_turn()
		return

	_idle_yaw_accum += dyaw
	_idle_yaw_accum = lerpf(_idle_yaw_accum, 0.0, clampf(delta * 1.5, 0.0, 1.0))
	if absf(_idle_yaw_accum) >= float(_tuning.turn_trigger_rad) and not bool(_tree.get("parameters/TurnOneShot/active")):
		var turn_pb: AnimationNodeStateMachinePlayback = _tree.get("parameters/TurnState/playback")
		if turn_pb:
			turn_pb.start("Turn90_L_InPlace" if _idle_yaw_accum > 0.0 else "Turn90_R_InPlace")
		_tree.set("parameters/TurnOneShot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
		_idle_yaw_accum = 0.0


func _describe_loco_label(is_crawling: bool, is_crouching: bool, is_stumbling: bool, is_limping: bool, is_bleeding: bool, is_disarmed: bool, flat_speed: float) -> String:
	if is_crawling:
		return "Crawl_Move" if _is_moving else "Crawl_Idle"
	if is_stumbling:
		return "Stumble"
	if is_crouching:
		return "Crouch_Move" if _is_moving else "Crouch_Idle"
	if is_disarmed and not _is_moving:
		return "Disarm_Idle"
	if not _is_moving:
		return "Idle_Tired" if (is_bleeding or is_limping) else "Idle"
	if is_limping:
		return "Limp_Walk"
	if flat_speed > float(_tuning.sprint_speed) and not is_bleeding:
		return "Sprint"
	if flat_speed > 1.55:
		return "Jog"
	return "Walk"


func _expected_clip_speed(dir_vec: Vector2) -> float:
	var cs: Dictionary = _tuning.clip_speed
	if _stance >= 0.75:
		return float(cs["Crawl_Fwd"])
	if _stance >= 0.25:
		return float(cs["Crouch_Fwd"])
	if _limp_mix > 0.5:
		return float(cs["Limp_Walk"])
	var spd := dir_vec.length()
	if spd < 0.01:
		return 0.0
	var n := dir_vec / spd
	var fwd_w := maxf(0.0, n.y)
	var bwd_w := maxf(0.0, -n.y)
	var side_w := absf(n.x)
	var jog_ref := (fwd_w * float(cs["Jog_Fwd"]) + bwd_w * float(cs["Jog_Bwd"]) + side_w * float(cs["Jog_Left"])) / maxf(0.001, fwd_w + bwd_w + side_w)
	if spd <= 1.25:
		return lerpf(float(cs["Walk"]), jog_ref, clampf((spd - 0.8) / 0.45, 0.0, 1.0)) * fwd_w + jog_ref * (1.0 - fwd_w)
	var sprint_spd := float(_tuning.sprint_speed)
	if spd >= sprint_spd and fwd_w > 0.6:
		return lerpf(jog_ref, float(cs["Sprint"]), clampf((spd - sprint_spd) / 0.6, 0.0, 1.0))
	return jog_ref


func _apply_locomotion_scale(flat_speed: float, dir_vec: Vector2) -> void:
	var ref := _expected_clip_speed(dir_vec)
	var loco := 1.0
	var move_exit := float(_tuning.move_exit_speed)
	if _is_moving and ref > 0.0 and flat_speed > move_exit:
		var target_scale := clampf(flat_speed / ref, float(_tuning.loco_scale_min), float(_tuning.loco_scale_max))
		var w := clampf((flat_speed - move_exit) / 0.25, 0.0, 1.0)
		loco = lerpf(1.0, target_scale, w)
	_tree.set("parameters/LocoScale/scale", loco)


func _update_weapon_sling(delta: float, slung: bool) -> void:
	if _weapon == null or not is_instance_valid(_weapon) or _sling_attach == null or _weapon_attach == null:
		return
	var prof: Dictionary = _resolve_weapon_profile(_unit_kind, _weapon_kind)
	if slung != _slung:
		_slung = slung
		_weapon.reparent(_sling_attach if slung else _weapon_attach, true)
		_sling_blend = 0.0
	if _sling_blend < 1.0:
		_sling_blend = minf(1.0, _sling_blend + delta / maxf(0.05, float(_tuning.sling_blend_duration)))
		var k := _smooth(_sling_blend)
		var target_pos: Vector3 = prof["sling_pos"] if _slung else prof["hand_pos"]
		var target_deg: Vector3 = prof["sling_rot_deg"] if _slung else prof["hand_rot_deg"]
		var target_rot := Quaternion.from_euler(target_deg * (PI / 180.0))
		_weapon.position = _weapon.position.lerp(target_pos, k)
		_weapon.quaternion = _weapon.quaternion.slerp(target_rot, k)


static func _smooth(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)
