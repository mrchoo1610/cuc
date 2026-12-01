extends SceneTree
## Headless animation smoothness benchmark (Phase 0 / Phase 1).
## Prints a table of foot slip, pose jump, pose jerk, and state switch rate across every
## base state and key gameplay transition scenarios in one command:
##   Godot --headless --path . --script tools/anim_metrics_report.gd [-- --csv <out.csv>]

const DT := 1.0 / 30.0
const SIM_STEPS := 45 # 1.5s per scenario

var _ch: Node3D
var _anim: BotAnimator
var _tree: AnimationTree
var _csv_path := ""
var _started := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--csv" and i + 1 < args.size():
			_csv_path = args[i + 1]

	_ch = (load("res://assets/models/units/swat.glb") as PackedScene).instantiate() as Node3D
	_ch.rotation.y = PI
	root.add_child(_ch)
	_anim = BotAnimator.new()
	_anim.bind(_ch)
	_anim.set_auto_sample_metrics(false)
	_anim.attach_weapon((load("res://assets/models/weapons/ar_1.glb") as PackedScene).instantiate())
	_tree = _anim.get_animation_tree()
	_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true

	var rows: Array[Dictionary] = []
	for st in BotAnimator.BASE_STATES:
		rows.append(_bench_state(st))

	rows.append(_bench_8way_sweep())
	rows.append(_bench_stance_transitions())
	rows.append(_bench_combat_reactions())
	rows.append(_bench_turn_inplace())
	rows.append(_bench_start_stop_hysteresis())
	rows.append(_bench_injured_limp())
	rows.append(_bench_stun_stumble_disarm())
	rows.append(_bench_cover_peek_bandage())

	print("== ANIMATION SMOOTHNESS REPORT (swat, 30Hz, 1.5s-2.0s/case) ==")
	print("%-24s | %7s | %12s | %12s | %14s | %13s | %8s" % [
		"Scenario / State", "Samples", "SlipAvg(m/s)", "SlipMax(m/s)", "JumpMax(deg/s)", "JerkRMS(d/s2)", "Switch/s"
	])
	print("-".repeat(107))
	for r in rows:
		print("%-24s | %7d | %12.3f | %12.3f | %14.1f | %13.1f | %8.2f" % [
			r["name"], r["foot_slip_samples"], r["foot_slip_avg_mps"], r["foot_slip_max_mps"],
			r["pose_jump_max_deg_s"], r["pose_jerk_rms_deg_s2"], r["state_changes_per_s"]
		])

	if not _csv_path.is_empty():
		var dir := _csv_path.get_base_dir()
		if not dir.is_empty():
			DirAccess.make_dir_recursive_absolute(dir)
		var f := FileAccess.open(_csv_path, FileAccess.WRITE)
		if f:
			f.store_line("scenario,elapsed_s,frames,slip_samples,foot_slip_avg_mps,foot_slip_max_mps,pose_jump_max_deg_s,pose_jerk_rms_deg_s2,state_changes,state_changes_per_s")
			for r in rows:
				f.store_line("%s,%.2f,%d,%d,%.3f,%.3f,%.1f,%.1f,%d,%.2f" % [
					r["name"], r["elapsed_s"], r["frames"], r["foot_slip_samples"],
					r["foot_slip_avg_mps"], r["foot_slip_max_mps"],
					r["pose_jump_max_deg_s"], r["pose_jerk_rms_deg_s2"],
					r["state_changes"], r["state_changes_per_s"]
				])
			f.close()
			print("BASELINE_CSV ", ProjectSettings.globalize_path(_csv_path))

	_ch.queue_free()
	quit(0)
	return true


func _state_vel(st: String) -> Vector3:
	match st:
		"Walk", "Limp_Walk": return Vector3(0, 0, -1.17)
		"Jog_Fwd": return Vector3(0, 0, -3.0)
		"Jog_Fwd_R": return Vector3(2.12, 0, -2.12)
		"Jog_Fwd_L": return Vector3(-2.12, 0, -2.12)
		"Jog_Bwd": return Vector3(0, 0, 3.0)
		"Jog_Bwd_R": return Vector3(2.12, 0, 2.12)
		"Jog_Bwd_L": return Vector3(-2.12, 0, 2.12)
		"Jog_Left": return Vector3(-3.0, 0, 0)
		"Jog_Right": return Vector3(3.0, 0, 0)
		"Sprint": return Vector3(0, 0, -3.85)
		"Crouch_Fwd": return Vector3(0, 0, -0.8)
		"Crouch_Fwd_R": return Vector3(0.566, 0, -0.566)
		"Crouch_Fwd_L": return Vector3(-0.566, 0, -0.566)
		"Crouch_Bwd": return Vector3(0, 0, 0.8)
		"Crouch_Bwd_R": return Vector3(0.566, 0, 0.566)
		"Crouch_Bwd_L": return Vector3(-0.566, 0, 0.566)
		"Crouch_Left": return Vector3(-0.8, 0, 0)
		"Crouch_Right": return Vector3(0.8, 0, 0)
		"Crawl_Fwd": return Vector3(0, 0, -0.55)
		"Crawl_Bwd": return Vector3(0, 0, 0.55)
		"Crawl_Left": return Vector3(-0.55, 0, 0)
		"Crawl_Right": return Vector3(0.55, 0, 0)
	return Vector3.ZERO


func _reset_actor(vel: Vector3, crouch: bool, crawl: bool, limp: bool = false, tired: bool = false) -> void:
	_ch.position = Vector3.ZERO
	_ch.rotation = Vector3(0.0, PI, 0.0)
	_anim._dead_played = false
	_anim._has_prev_yaw = false
	_anim._idle_yaw_accum = 0.0
	_anim._abort_turn()
	_tree.set("parameters/ActionOneShot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)
	var pb: AnimationNodeStateMachinePlayback = _tree.get("parameters/BaseState/playback")
	pb.start("Locomotion")
	_anim._smooth_vel = vel
	_anim._is_moving = vel.length() > 0.15
	_anim._stance = 1.0 if crawl else (0.5 if crouch else 0.0)
	_anim._limp_mix = 1.0 if (limp and _anim._is_moving) else 0.0
	_anim._tired_mix = 1.0 if (tired and not _anim._is_moving) else 0.0
	for _i in 10:
		_anim.update(DT, vel, 4.6, false, crouch, crawl, false, false, false, false, limp, tired, false, 0.0)
		_tree.advance(DT)
	_anim.reset_metrics()


func _bench_state(st: String) -> Dictionary:
	var vel := _state_vel(st)
	var is_crouch := st.begins_with("Crouch_")
	var is_crawl := st.begins_with("Crawl_")
	var is_dead := st.begins_with("Death")
	var is_victory := st == "Celebration"
	var is_tired := st == "Idle_Tired"
	var is_limp := st == "Limp_Walk"

	_reset_actor(vel, is_crouch, is_crawl, is_limp, is_tired)
	if is_dead:
		var pb: AnimationNodeStateMachinePlayback = _tree.get("parameters/BaseState/playback")
		pb.start(st)
		_anim._dead_played = true
		_anim.reset_metrics()
	elif is_victory:
		var pb: AnimationNodeStateMachinePlayback = _tree.get("parameters/BaseState/playback")
		pb.start("Victory")
		_anim._end_played = true
		_anim.reset_metrics()
	elif st == "Idle_LookAround":
		# Not in StandLoco BlendSpace2D, still verify library playback cleanly
		_anim.update(DT, Vector3.ZERO, 4.6, false, false, false, false, false, false, false, false, false, false, 0.0)

	for _step in SIM_STEPS:
		_ch.position += vel * DT
		if is_dead:
			_anim.update(DT, Vector3.ZERO, 4.6, true, false, false, false, false, false, false, false, false, false, 0.0)
		elif is_victory:
			_anim.update(DT, Vector3.ZERO, 4.6, false, false, false, false, false, false, false, false, false, false, 0.0, 0.0, 0.0, -1.0, 0.0, "", Vector3.ZERO, Vector2.ZERO, false, false, 1)
		else:
			_anim.update(DT, vel, 4.6, false, is_crouch, is_crawl, false, false, false, false, is_limp, is_tired, false, 0.0)
		_tree.advance(DT)
		_anim.sample_metrics_now(DT, is_crawl, is_crouch, is_dead)

	var out := _anim.get_metrics_summary()
	out["name"] = st
	return out


func _bench_8way_sweep() -> Dictionary:
	_reset_actor(Vector3(0, 0, -3.0), false, false)
	for step in 60:
		var ang := (float(step) / 60.0) * TAU
		var vel := Vector3(sin(ang), 0.0, -cos(ang)) * 3.0
		_ch.position += vel * DT
		_anim.update(DT, vel, 4.6, false, false, false, false, false, false, false, false, false, false, 0.0)
		_tree.advance(DT)
		_anim.sample_metrics_now(DT, false, false, false)
	var out := _anim.get_metrics_summary()
	out["name"] = "Sweep_8Way_Jog"
	return out


func _bench_stance_transitions() -> Dictionary:
	_reset_actor(Vector3.ZERO, false, false)
	for step in 60:
		var crouch := step >= 15 and step < 35
		var crawl := step >= 35
		_anim.update(DT, Vector3.ZERO, 4.6, false, crouch, crawl, false, false, false, false, false, false, false, 0.0)
		_tree.advance(DT)
		_anim.sample_metrics_now(DT, crawl, crouch, false)
	var out := _anim.get_metrics_summary()
	out["name"] = "Stance_StandCrouchCrawl"
	return out


func _bench_combat_reactions() -> Dictionary:
	_reset_actor(Vector3(0, 0, -2.8), false, false)
	for step in 60:
		if step == 8: _anim.trigger_recoil()
		if step == 18: _anim.trigger_hit_flinch("TORSO", Vector3(0.4, 0.0, 0.9), 0.7)
		if step == 24: _anim.trigger_suppress_duck(0.9)
		if step == 34: _anim.trigger_dodge(1.0, 0.65)
		var bandaging := step >= 45
		_anim.update(DT, Vector3(0, 0, -2.8), 4.6, false, bandaging, false, false, false, false, false, false, false, bandaging, 0.0)
		_tree.advance(DT)
		_anim.sample_metrics_now(DT, false, bandaging, false)
	var out := _anim.get_metrics_summary()
	out["name"] = "Combat_ShootHitDodge"
	return out


func _bench_stun_stumble_disarm() -> Dictionary:
	_reset_actor(Vector3.ZERO, false, false)
	for step in 60:
		if step == 4: _anim.trigger_stumble()
		if step == 24: _anim.trigger_stun()
		if step == 46: _anim.trigger_disarm()
		_anim.update(DT, Vector3.ZERO, 4.6, false, false, false, step >= 4 and step < 22, false, step >= 46, false, false, false, false, 0.0)
		_tree.advance(DT)
		_anim.sample_metrics_now(DT, false, false, false)
	var out := _anim.get_metrics_summary()
	out["name"] = "Combat_StunStumbleDisarm"
	return out


func _bench_cover_peek_bandage() -> Dictionary:
	_reset_actor(Vector3(0, 0, -2.8), false, false)
	for step in 75:
		var in_cov := step >= 15
		var crouch := step >= 15 and (step < 28 or step >= 45)
		var band := step >= 48 and step < 64
		var peek := Vector2(1.0, 0.0) if (step >= 28 and step < 45) else Vector2.ZERO
		var vel := Vector3(0, 0, -2.8) if step < 15 else Vector3.ZERO
		_ch.position += vel * DT
		_anim.update(DT, vel, 4.6, false, crouch, false, false, false, false, false, false, false, band, 0.0, 0.0, 0.0, 0.0, 0.0, "", Vector3.ZERO, peek, step < 15, in_cov)
		_tree.advance(DT)
		_anim.sample_metrics_now(DT, false, crouch, false)
	var out := _anim.get_metrics_summary()
	out["name"] = "Cover_Peek_Bandage"
	return out


func _bench_turn_inplace() -> Dictionary:
	_reset_actor(Vector3.ZERO, false, false)
	for step in 45:
		if step < 10:
			_ch.rotation.y += deg_to_rad(9.0)
		_anim.update(DT, Vector3.ZERO, 4.6, false, false, false, false, false, false, false, false, false, false, 0.0)
		_tree.advance(DT)
		_anim.sample_metrics_now(DT, false, false, false)
	var out := _anim.get_metrics_summary()
	out["name"] = "Turn_InPlace_90"
	return out


func _bench_start_stop_hysteresis() -> Dictionary:
	_reset_actor(Vector3.ZERO, false, false)
	for step in 45:
		var spd := 0.16 if (step % 4 < 2) else 0.08
		var vel := Vector3(0, 0, -spd)
		_anim.update(DT, vel, 4.6, false, false, false, false, false, false, false, false, false, false, 0.0)
		_tree.advance(DT)
		_anim.sample_metrics_now(DT, false, false, false)
	var out := _anim.get_metrics_summary()
	out["name"] = "StartStop_Hysteresis"
	return out


func _bench_injured_limp() -> Dictionary:
	_reset_actor(Vector3(0, 0, -1.2), false, false, true, true)
	for step in 45:
		var vel := Vector3(0, 0, -1.2)
		_ch.position += vel * DT
		_anim.update(DT, vel, 4.6, false, false, false, false, false, false, false, true, true, false, 0.0)
		_tree.advance(DT)
		_anim.sample_metrics_now(DT, false, false, false)
	var out := _anim.get_metrics_summary()
	out["name"] = "Injured_Limp_Blend"
	return out
