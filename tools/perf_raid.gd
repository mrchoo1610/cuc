extends SceneTree
## Camp Raid performance probe (Phase 1a).
## Windowed:  Godot --path . --script res://tools/perf_raid.gd -- [--profile] [--opt=N] [--secs=10] [--novsync] [--tag=NAME]
## Headless:  Godot --headless --path . --fixed-fps 60 --script res://tools/perf_raid.gd -- ...
## Phases: empty camp -> preview (58 bots, ready_hold) -> live first N s -> live after 30 s (N s window).
## --no-garrison turns the Phase 2 garrison off (RaidManager.use_garrison = false) for an A/B comparison.
## --no-fireteam turns the Phase 3 SWAT fireteams off (RaidManager.use_fireteams = false).
## --profile enables SquadBot.PROFILE (per-function microsecond counters; adds its own overhead, so FPS numbers
## should be taken from a run without --profile). --opt=N sets SquadBot.opt_level (0 = original behaviour).

var _secs := 10.0
var _wait := 20.0
var _profile := false
var _opt := -1
var _novsync := false
var _tag := ""
var _preset := 2
var _mgr: RaidManager = null
var _results: Array[Dictionary] = []


func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--profile":
			_profile = true
		elif arg == "--no-vision-mult":
			RaidManager.apply_vision_mult = false
		elif arg == "--no-garrison":
			RaidManager.use_garrison = false
		elif arg == "--no-fireteam":
			RaidManager.use_fireteams = false
		elif arg == "--novsync":
			_novsync = true
		elif arg.begins_with("--opt="):
			_opt = int(arg.split("=")[1])
		elif arg.begins_with("--secs="):
			_secs = float(arg.split("=")[1])
		elif arg.begins_with("--wait="):
			_wait = float(arg.split("=")[1])
		elif arg.begins_with("--tag="):
			_tag = arg.split("=")[1]
		elif arg.begins_with("--preset="):
			_preset = int(arg.split("=")[1])
	call_deferred("_run")


func _run() -> void:
	if _novsync:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	if _opt >= 0:
		SquadBot.opt_level = _opt
	var packed := load("res://scenes/camp_raid.tscn") as PackedScene
	var scene := packed.instantiate()
	root.add_child(scene)
	_mgr = scene.get_node("RaidManager") as RaidManager
	var guard := 0
	while not _mgr.is_built and guard < 900:
		await process_frame
		guard += 1
	if _preset != 2:
		_mgr.load_preset(_preset)
		guard = 0
		await process_frame
		while not _mgr.is_built and guard < 900:
			await process_frame
			guard += 1
	print("PERF_START tag=%s profile=%s opt=%d window=%s secs=%.0f preset=%s" % [_tag, _profile, SquadBot.opt_level, DisplayServer.get_name(), _secs, _mgr.get_active_config().preset_name])
	await _measure("empty", 3.0, 1.0)
	SquadBot.PROFILE = _profile
	_mgr.spawn_units(true)
	await _measure("preview", _secs, 2.0)
	_mgr.start_live()
	await _measure("live_first", _secs, 0.0)
	await _wait_secs(_wait)
	await _measure("live_30s", _secs, 0.0)
	print("PERF_ALIVE swat=%d enemy=%d" % [_mgr.get_alive(0), _mgr.get_alive(1)])
	if _mgr.garrison != null:
		var gs := _mgr.garrison.get_stats()
		print("PERF_GARRISON level=%s polls=%d poll avg %.3f ms max %.3f ms" % [_mgr.garrison.level_name(), _mgr.garrison._poll_count, float(gs["poll_ms_avg"]), float(gs["poll_ms_max"])])
	print("PERF_DONE")
	quit(0)


func _wait_secs(s: float) -> void:
	var t0 := Time.get_ticks_usec()
	while float(Time.get_ticks_usec() - t0) < s * 1e6:
		await process_frame


func _measure(label: String, secs: float, settle: float) -> void:
	if settle > 0.0:
		await _wait_secs(settle)
	SquadBot.prof_reset()
	var frames := 0
	var proc_sum := 0.0
	var phys_sum := 0.0
	var draw_sum := 0.0
	var phys_frames0 := Engine.get_physics_frames()
	var t0 := Time.get_ticks_usec()
	var worst_ms := 0.0
	var last := t0
	var phys_list: Array[float] = []
	var proj_sum := 0.0
	var vfx_sum := 0.0
	var proj_root := _mgr.get_node("../Projectiles")
	var vfx_root := _mgr.get_node("../VFX")
	while float(Time.get_ticks_usec() - t0) < secs * 1e6:
		await process_frame
		var now := Time.get_ticks_usec()
		worst_ms = maxf(worst_ms, float(now - last) / 1000.0)
		last = now
		frames += 1
		proc_sum += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		var pms := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		phys_sum += pms
		phys_list.append(pms)
		proj_sum += proj_root.get_child_count()
		vfx_sum += vfx_root.get_child_count()
		draw_sum += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	var wall := float(Time.get_ticks_usec() - t0) / 1e6
	var steps := maxi(1, Engine.get_physics_frames() - phys_frames0)
	phys_list.sort()
	var res := {
		"label": label, "fps": float(frames) / wall,
		"physics_p50_ms": phys_list[phys_list.size() / 2] if not phys_list.is_empty() else 0.0,
		"physics_p95_ms": phys_list[int(phys_list.size() * 0.95)] if not phys_list.is_empty() else 0.0,
		"projectiles": proj_sum / maxf(1.0, float(frames)), "vfx": vfx_sum / maxf(1.0, float(frames)),
		"time_process_ms": proc_sum / maxf(1.0, float(frames)),
		"time_physics_ms": phys_sum / maxf(1.0, float(frames)),
		"steps_per_frame": float(steps) / maxf(1.0, float(frames)),
		"rays_per_s": float(SquadBot.ray_count) / wall,
		"perception_per_s": float(SquadBot.perception_calls) / wall,
		"draw_calls": draw_sum / maxf(1.0, float(frames)),
		"worst_frame_ms": worst_ms,
		"alive_swat": _mgr.get_alive(0), "alive_enemy": _mgr.get_alive(1),
	}
	_results.append(res)
	print("PERF %-10s fps=%6.1f process=%6.2fms physics=%6.2fms steps/frame=%.2f rays/s=%8.0f perception/s=%7.0f draws=%5.0f worst=%6.1fms alive=%d/%d" % [
		label, res["fps"], res["time_process_ms"], res["time_physics_ms"], res["steps_per_frame"],
		res["rays_per_s"], res["perception_per_s"], res["draw_calls"], res["worst_frame_ms"], res["alive_swat"], res["alive_enemy"]])
	print("  PERF %-10s physics p50=%.2fms p95=%.2fms  avg projectiles=%.1f vfx nodes=%.1f" % [label, res["physics_p50_ms"], res["physics_p95_ms"], res["projectiles"], res["vfx"]])
	if SquadBot.PROFILE:
		var keys: Array = SquadBot.prof_us.keys()
		keys.sort_custom(func(a, b): return SquadBot.prof_us[a] > SquadBot.prof_us[b])
		for k in keys:
			var us: int = SquadBot.prof_us[k]
			print("  PROF %-10s %-18s %8.3f ms/physics-step  %8.1f calls/step" % [label, k, float(us) / 1000.0 / float(steps), float(SquadBot.prof_calls[k]) / float(steps)])
