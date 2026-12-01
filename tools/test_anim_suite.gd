extends SceneTree

## Automated animation regression suite (Phase 5).
## Exercises stance x injury x action combinations, time_scale/pause, LOD, Tuning resource,
## and round-end animations, failing (exit code 1) if smoothness or behavioral checks regress.
## Usage: Godot --headless --path . --fixed-fps 60 --script tools/test_anim_suite.gd

const BotAnimScript := preload("res://scripts/ai/bot_animator.gd")
const TuningScript := preload("res://scripts/ai/animation_tuning.gd")
const SWAT_GLB := preload("res://assets/models/units/swat.glb")
const SOLDIER_GLB := preload("res://assets/models/units/soldier.glb")
const AR_GLB := preload("res://assets/models/weapons/ar_1.glb")
const SMG_GLB := preload("res://assets/models/weapons/smg_1.glb")

const DT := 1.0 / 60.0

var _failures: PackedStringArray = []


func _init() -> void:
	call_deferred("_run_all")


func _assert_true(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		print("FAIL  ", msg)


func _spawn_unit(unit_kind: String = "swat", weap_kind: String = "ar") -> Dictionary:
	var root_n := Node3D.new()
	var model := (SWAT_GLB if unit_kind == "swat" else SOLDIER_GLB).instantiate() as Node3D
	model.rotation.y = PI
	root_n.add_child(model)
	root.add_child(root_n)
	var anim = BotAnimScript.new()
	anim.bind(model, unit_kind)
	var weap := (AR_GLB if weap_kind == "ar" else SMG_GLB).instantiate() as Node3D
	anim.attach_weapon(weap, weap_kind)
	# Warmup 4 physics frames so initial T-pose settle is complete
	for _i in range(4):
		anim.update(DT, Vector3.ZERO, 4.6, false, false, false, false, false, false, false, false, false)
		await physics_frame
	anim.reset_metrics()
	return {"wrap": root_n, "model": model, "anim": anim, "weap": weap}


func _free_unit(u: Dictionary) -> void:
	var wrap: Node3D = u["wrap"]
	if is_instance_valid(wrap):
		wrap.queue_free()
	await process_frame


func _run_scenario(name: String, frames: int, step_cb: Callable, max_slip: float, max_jump: float, max_jerk: float, max_switches: float, unit_kind: String = "swat", weap_kind: String = "ar") -> Dictionary:
	var u := await _spawn_unit(unit_kind, weap_kind)
	var anim = u["anim"]
	var root_n: Node3D = u["wrap"]
	anim.reset_metrics()
	for f in range(frames):
		var lv: Vector3 = step_cb.call(anim, f)
		root_n.position += lv * DT
		await physics_frame
	var s: Dictionary = anim.get_metrics_summary()
	var slip := float(s.get("foot_slip_avg_mps", 0.0))
	var jump := float(s.get("pose_jump_max_deg_s", 0.0))
	var jerk := float(s.get("pose_jerk_rms_deg_s2", 0.0))
	var sw := float(s.get("state_changes_per_s", 0.0))
	var ok := slip <= max_slip and jump <= max_jump and jerk <= max_jerk and sw <= max_switches
	print("CASE  %-26s slip=%.3f (<=%.2f) jump=%.1f (<=%.0f) jerk=%.0f (<=%.0f) sw/s=%.2f (<=%.1f) -> %s" % [
		name, slip, max_slip, jump, max_jump, jerk, max_jerk, sw, max_switches, "PASS" if ok else "FAIL"
	])
	if not ok:
		_failures.append("%s exceeded smoothness threshold (slip=%.3f, jump=%.1f, jerk=%.0f, sw/s=%.2f)" % [name, slip, jump, jerk, sw])
	await _free_unit(u)
	return s


func _run_all() -> void:
	print("=== Phase 5 Automated Animation Regression Suite ===")

	# 1. Stance x Locomotion matrix (60 Hz)
	await _run_scenario("Stand_Ramp_Jog_Sprint", 180, func(a, f: int) -> Vector3:
		var spd := 0.0 if f < 30 else (1.2 if f < 70 else (2.8 if f < 115 else (4.6 if f < 150 else 0.0)))
		var lv := Vector3(0.0, 0.0, -spd)
		a.update(DT, lv, 4.6, false, false, false, false, false, false, false, false, false)
		return lv,
		1.65, 2600.0, 12000.0, 1.0)

	await _run_scenario("Crouch_Cover_Strafe", 150, func(a, f: int) -> Vector3:
		var sx := sin(float(f) * 0.08) * 1.2
		var lv := Vector3(sx, 0.0, 0.0)
		a.update(DT, lv, 4.6, false, true, false, false, false, false, false, false, false, false, 1.75, 0.0, 0.0, 0.0, 0.25, "", Vector3.ZERO, Vector2.ZERO, false, true)
		return lv,
		1.65, 1200.0, 8000.0, 1.0)

	await _run_scenario("Crawl_Move_And_Aim", 180, func(a, f: int) -> Vector3:
		var spd := 0.0 if f < 25 else (0.55 if f < 115 else 0.0)
		var lv := Vector3(0.0, 0.0, -spd)
		a.update(DT, lv, 4.6, false, false, true, false, false, false, false, false, false, false, 1.75, -5.0, 8.0)
		return lv,
		0.80, 1600.0, 10000.0, 1.0)

	await _run_scenario("Stance_Stand_Crouch_Crawl", 180, func(a, f: int) -> Vector3:
		var cr: bool = f >= 40 and f < 100
		var cw: bool = f >= 100
		a.update(DT, Vector3.ZERO, 4.6, false, cr, cw, false, false, false, false, false, false)
		return Vector3.ZERO,
		0.60, 1400.0, 10000.0, 1.0)

	# 2. Injury x Action matrix
	await _run_scenario("Injury_Leg_Limp_Walk", 120, func(a, _f: int) -> Vector3:
		var lv := Vector3(0.0, 0.0, -1.4)
		a.update(DT, lv, 4.6, false, false, false, false, false, false, false, true, false)
		return lv,
		1.50, 1200.0, 8000.0, 1.0)

	await _run_scenario("Injury_Arm_Aim_Shoot", 120, func(a, f: int) -> Vector3:
		if f % 18 == 5:
			a.trigger_recoil()
		a.update(DT, Vector3.ZERO, 4.6, false, false, false, false, false, false, true, false, true, false, 1.75, 6.0, -12.0, 0.85, 0.35)
		return Vector3.ZERO,
		0.40, 1200.0, 12000.0, 1.0)

	await _run_scenario("Action_Bandage_Cycle", 150, func(a, f: int) -> Vector3:
		var band: bool = f >= 20 and f < 110
		a.update(DT, Vector3.ZERO, 4.6, false, true, false, false, false, false, false, false, band, band)
		return Vector3.ZERO,
		0.50, 1400.0, 10000.0, 1.0)

	await _run_scenario("Action_Reload_Stand_Crouch", 180, func(a, f: int) -> Vector3:
		var rel: bool = (f >= 10 and f < 55) or (f >= 100 and f < 145)
		var cr: bool = f >= 80
		a.update(DT, Vector3.ZERO, 4.6, false, cr, false, false, rel, false, false, false, false, false, 0.75)
		return Vector3.ZERO,
		0.50, 2200.0, 12000.0, 1.0)

	await _run_scenario("Action_Combat_Reactions", 180, func(a, f: int) -> Vector3:
		if f == 10:
			a.trigger_dodge(1.0, 0.65)
		elif f == 55:
			a.trigger_stumble()
		elif f == 100:
			a.trigger_stun()
		elif f == 140:
			a.trigger_hit_flinch("HEAD", Vector3(0.4, 0.0, 0.9), 0.7)
		var lv := Vector3(0.0, 0.0, -1.0 if f < 55 else 0.0)
		a.update(DT, lv, 4.6, false, false, false, f >= 55 and f < 90, false, false, false, false, false, false, 1.75, 0.0, 0.0, 0.0, 0.6, "", Vector3.ZERO, Vector2(0.0, 1.0) if f >= 140 else Vector2.ZERO, false, f >= 140)
		return lv,
		1.20, 2600.0, 16000.0, 2.0)

	await _run_scenario("Injury_Disarm_Drop_Idle", 90, func(a, f: int) -> Vector3:
		if f == 10:
			a.trigger_disarm()
		a.update(DT, Vector3.ZERO, 4.6, false, f > 30, false, false, false, f >= 10, false, false, false)
		return Vector3.ZERO,
		0.50, 2200.0, 12000.0, 2.0)

	await _run_scenario("Soldier_SMG_Sprint_Peek", 180, func(a, f: int) -> Vector3:
		var spd := 4.4 if f < 90 else 0.0
		var lv := Vector3(0.0, 0.0, -spd)
		var pk := Vector2.ZERO if f < 105 else (Vector2(-1.0, 0.0) if f < 140 else Vector2(1.0, 0.0))
		a.update(DT, lv, 4.6, false, false, false, false, false, false, false, false, false, false, 1.75, 0.0, 10.0, 0.0, 0.15, "", Vector3.ZERO, pk, f < 90, f >= 105)
		return lv,
		1.85, 2600.0, 14000.0, 1.0, "soldier", "smg")

	# Idle LookAround + breathing variation check
	var u_var := await _spawn_unit("soldier", "smg")
	var anim_v = u_var["anim"]
	anim_v._look_timer = 0.05
	for _i in range(45):
		anim_v.update(DT, Vector3.ZERO, 4.6, false, false, false, false, false, false, false, false, false)
		await physics_frame
	_assert_true(float(anim_v.get_animation_tree().get("parameters/BaseState/Locomotion/LookAroundMix/blend_amount")) > 0.15, "Expected Idle_LookAround blend to activate when calm")
	_assert_true(absf(float(anim_v.get_upper_modifier().breathe_phase)) > 0.05, "Expected UpperBodyModifier breathing phase to advance")
	print("PHASE6 Variation+SmgMix -> PASS (look=%.2f smg_mix=%.2f)" % [
		float(anim_v.get_animation_tree().get("parameters/BaseState/Locomotion/LookAroundMix/blend_amount")),
		float(anim_v.get_animation_tree().get("parameters/SmgAimMix/blend_amount"))
	])
	await _free_unit(u_var)

	# 3. All 5 Death causes
	var causes := [
		["HEAD", false, "Death_Head"],
		["CHEST", false, "Death_Chest"],
		["ABDOMEN", false, "Death_Abdomen"],
		["BLEEDOUT", false, "Death_Bleedout"],
		["CRAWL", true, "Death_Crawl"],
	]
	for c in causes:
		var u := await _spawn_unit()
		var anim = u["anim"]
		for f in range(45):
			anim.update(DT, Vector3.ZERO, 4.6, f >= 5, false, bool(c[1]), false, false, false, false, false, false, false, 1.75, 0.0, 0.0, 0.0, 0.0, String(c[0]), Vector3(0.3, 0.0, 0.95))
			await physics_frame
		var st: String = anim.get_current_base_state()
		_assert_true(st == String(c[2]), "Death cause %s expected %s, got %s" % [c[0], c[2], st])
		print("DEATH %-10s -> %s (%s)" % [c[0], st, "PASS" if st == String(c[2]) else "FAIL"])
		await _free_unit(u)

	# 4. End-of-Round Victory & Defeat
	for outcome_pair in [[1, "Victory"], [-1, "Defeat"]]:
		var u := await _spawn_unit()
		var anim = u["anim"]
		for f in range(30):
			anim.update(DT, Vector3.ZERO, 4.6, false, false, false, false, false, false, false, false, false, false, 1.75, 0.0, 0.0, 0.0, 0.0, "", Vector3.ZERO, Vector2.ZERO, false, false, int(outcome_pair[0]))
			await physics_frame
		var st: String = anim.get_current_base_state()
		_assert_true(st == String(outcome_pair[1]), "Outcome %d expected %s, got %s" % [outcome_pair[0], outcome_pair[1], st])
		print("ROUND %-10s -> %s (%s)" % [outcome_pair[1], st, "PASS" if st == String(outcome_pair[1]) else "FAIL"])
		await _free_unit(u)

	var fail_before := _failures.size()
	# 5. AnimationTuning external resource + LOD + time_scale & pause audit
	var u_cfg := await _spawn_unit()
	var anim_cfg = u_cfg["anim"]
	var tree: AnimationTree = anim_cfg.get_animation_tree()
	_assert_true(tree.callback_mode_process == AnimationTree.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS, "LOD0 callback_mode_process must be PHYSICS")

	var custom_t = TuningScript.new()
	custom_t.lod_mid_dist = 20.0
	custom_t.lod_far_dist = 30.0
	custom_t.lod_far_interval = 4
	anim_cfg.set_tuning(custom_t)
	anim_cfg.set_lod_distance(25.0)
	_assert_true(anim_cfg.get_lod_level() == 1, "Expected LOD 1 at 25m")
	_assert_true(anim_cfg.get_upper_modifier().active == true, "Expected UpperBodyModifier active at LOD 1")
	anim_cfg.set_lod_distance(40.0)
	_assert_true(anim_cfg.get_lod_level() == 2, "Expected LOD 2 at 40m")
	_assert_true(anim_cfg.get_upper_modifier().active == false, "Expected UpperBodyModifier disabled at LOD 2")
	_assert_true(tree.callback_mode_process == AnimationTree.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL, "LOD2 callback_mode_process must be MANUAL")
	anim_cfg.set_lod_distance(12.0)
	_assert_true(anim_cfg.get_lod_level() == 0, "Expected LOD 0 back at 12m")
	_assert_true(tree.callback_mode_process == AnimationTree.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS, "LOD0 restored to PHYSICS")

	# Engine.time_scale 0.25 -> 2.0 -> paused freeze check
	var sk: Skeleton3D = anim_cfg.get_skeleton()
	var lf := sk.find_bone("LeftFoot")
	Engine.time_scale = 0.25
	for _i in range(6):
		anim_cfg.update(DT * Engine.time_scale, Vector3(0, 0, -2.5), 4.6, false, false, false, false, false, false, false, false, false)
		await physics_frame
	var p_slow := sk.get_bone_global_pose(lf).origin
	Engine.time_scale = 2.0
	for _i in range(6):
		anim_cfg.update(DT * Engine.time_scale, Vector3(0, 0, -2.5), 4.6, false, false, false, false, false, false, false, false, false)
		await physics_frame
	var p_fast := sk.get_bone_global_pose(lf).origin
	_assert_true(p_slow.distance_to(p_fast) > 0.05, "Expected foot pose to advance between slow-mo and 2x speed")

	Engine.time_scale = 1.0
	paused = true
	await process_frame
	var p_p0 := sk.get_bone_global_pose(lf).origin
	for _i in range(5):
		await process_frame
	var p_p1 := sk.get_bone_global_pose(lf).origin
	paused = false
	_assert_true(p_p0.distance_to(p_p1) < 0.0001, "Pose drifted while SceneTree.paused = true: %.6f" % p_p0.distance_to(p_p1))
	print("AUDIT Tuning+LOD+TimeScale+Pause -> %s (pause_drift=%.6f)" % [
		"PASS" if _failures.size() == fail_before else "FAIL", p_p0.distance_to(p_p1)
	])
	await _free_unit(u_cfg)

	print("=== SUMMARY: %d failure(s) ===" % _failures.size())
	quit(1 if not _failures.is_empty() else 0)
