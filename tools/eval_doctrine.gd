extends SceneTree
## Held-out evaluation / baseline runner for a SwatDoctrine across N seeds in parallel.
##   Godot --headless --path . --script res://tools/eval_doctrine.gd -- --doctrine=res://training/baseline_doctrine.tres --seeds=12 --preset=2 --jobs=4

var _doctrine_path := "res://training/baseline_doctrine.tres"
var _num_seeds := 12
var _start_seed := 2000
var _preset := 2
var _cap := 240.0
var _speed := 4.0
var _jobs := 4
var _out_path := ""
var _tag := ""
var _set_arg := "" # --set=name:value,... doctrine gene overrides (passed to every match)

const FITNESS_VERSION := 1


func _init() -> void:
	_parse_args()
	call_deferred("_run")


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--doctrine="):
			_doctrine_path = a.substr(11)
		elif a.begins_with("--seeds="):
			_num_seeds = maxi(1, int(a.substr(8)))
		elif a.begins_with("--start_seed="):
			_start_seed = int(a.substr(13))
		elif a.begins_with("--preset="):
			_preset = int(a.substr(9))
		elif a.begins_with("--cap="):
			_cap = float(a.substr(6))
		elif a.begins_with("--speed="):
			_speed = maxf(1.0, float(a.substr(8)))
		elif a.begins_with("--jobs="):
			_jobs = maxi(1, int(a.substr(7)))
		elif a.begins_with("--out="):
			_out_path = a.substr(6)
		elif a.begins_with("--tag="):
			_tag = a.substr(6)
		elif a.begins_with("--set="):
			_set_arg = a.substr(6)


func _run() -> void:
	var overrides := {}
	if not _set_arg.is_empty():
		overrides = SwatDoctrine.parse_overrides(_set_arg)
		var errs := SwatDoctrine.new().apply_overrides(overrides)
		if overrides.size() != _set_arg.split(",", false).size():
			errs.append("malformed --set entry in '%s' (expected name:value,name2:value2)" % _set_arg)
		if not errs.is_empty():
			for e in errs:
				printerr("ERROR: ", e)
				print("ERROR: ", e)
			quit(1)
			return
	if _out_path.is_empty() and not _tag.is_empty():
		var dt := Time.get_datetime_dict_from_system()
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://training/evals"))
		_out_path = "res://training/evals/%04d%02d%02d_%s.json" % [int(dt["year"]), int(dt["month"]), int(dt["day"]), _tag]
	var godot_exe := OS.get_executable_path()
	var tmp_dir := ProjectSettings.globalize_path("res://training/runs/eval_tmp")
	DirAccess.make_dir_recursive_absolute(tmp_dir)

	var tasks: Array[Dictionary] = []
	for i in _num_seeds:
		var s := _start_seed + i
		tasks.append({
			"seed": s,
			"out": "%s/eval_%d.json" % [tmp_dir, s],
			"pid": -1,
		})

	var next_idx := 0
	var active: Array[Dictionary] = []
	while next_idx < tasks.size() or not active.is_empty():
		while active.size() < _jobs and next_idx < tasks.size():
			var t := tasks[next_idx]
			next_idx += 1
			var args := PackedStringArray([
				"--headless", "--path", ".", "--fixed-fps", "30",
				"-s", "res://tools/run_scenario.gd", "--",
				"--doctrine=%s" % _doctrine_path,
				"--preset=%d" % _preset,
				"--seed=%d" % int(t["seed"]),
				"--cap=%.1f" % _cap,
				"--speed=%.1f" % _speed,
				"--out=%s" % t["out"],
			])
			if not _set_arg.is_empty():
				args.append("--set=%s" % _set_arg)
			t["pid"] = OS.create_process(godot_exe, args, false)
			active.append(t)
		OS.delay_msec(120)
		for i in range(active.size() - 1, -1, -1):
			var pid := int(active[i]["pid"])
			if pid <= 0 or not OS.is_process_running(pid):
				active.remove_at(i)

	var wins := 0
	var kia_sum := 0.0
	var wia_sum := 0.0
	var ek_sum := 0.0
	var es_sum := 0.0
	var dur_sum := 0.0
	var fit_sum := 0.0
	var n := 0
	var rows: Array[Dictionary] = []
	# Step-0 raid metrics (missing in older runs -> treated as never reached / 0)
	var reach := {"t_gate": 0, "t_breach": 0, "t_clear": 0}
	var reach_sum := {"t_gate": 0.0, "t_breach": 0.0, "t_clear": 0.0}
	var count_sum := {"rooms_cleared": 0.0, "peel_backs": 0.0, "gate_assaults": 0.0, "gate_success": 0.0, "gate_fail": 0.0, "aborts": 0.0, "regroups": 0.0,
		"approach_count": 0.0, "approach_dist_sum": 0.0, "approach_time_sum": 0.0, "exposed_time": 0.0, "elev_kills": 0.0, "room_fail": 0.0,
		"secure_count": 0.0, "secure_time_sum": 0.0, "secure_quiet_exit": 0.0, "secure_timeout": 0.0,
		"elev_hold_count": 0.0, "elev_hold_time_sum": 0.0, "elev_hold_quiet_exit": 0.0, "elev_hold_timeout": 0.0,
		"swat_shots": 0.0, "swat_hits": 0.0, "swat_shots_ge30": 0.0, "swat_hits_ge30": 0.0, "enemy_shots": 0.0, "enemy_hits": 0.0,
		"ammo_shared": 0.0, "ammo_scavenged": 0.0, "ammo_scav_aborted": 0.0, "primary_restored": 0.0,
		"rear_guard_count": 0.0, "rear_guard_kills": 0.0,
		"room_start_yard_known": 0.0, "yard_secure_count": 0.0, "yard_secure_clear_exit": 0.0, "yard_secure_timeout": 0.0, "yard_secure_time_sum": 0.0,
		"room_pick_count": 0.0, "room_pick_exposed": 0.0, "room_pick_diverted": 0.0}
	# Ammo diagnostics (run_scenario "ammo" block): sums of sidearm / out over all matches, primary_left over matches with bots on their primary
	var ammo_sum := {}
	for side in ["swat", "enemy"]:
		ammo_sum[side] = {"n": 0, "sidearm": 0.0, "out": 0.0, "pl_n": 0, "pl": 0.0}
	var kia_phase := {}

	for t in tasks:
		var f := FileAccess.open(t["out"], FileAccess.READ)
		if f != null:
			var parsed = JSON.parse_string(f.get_as_text())
			f.close()
			if parsed is Dictionary:
				var d := parsed as Dictionary
				rows.append(d)
				n += 1
				if bool(d.get("win", false)):
					wins += 1
				kia_sum += float(d.get("swat_kia", 0))
				wia_sum += float(d.get("swat_wia", 0))
				ek_sum += float(d.get("enemy_killed", 0))
				es_sum += float(d.get("enemy_surrendered", 0))
				dur_sum += float(d.get("duration", 0.0))
				fit_sum += float(d.get("fitness", 0.0))
				var m: Dictionary = d.get("metrics", {})
				for k in reach:
					var tv := float(m.get(k, -1.0))
					if tv >= 0.0:
						reach[k] = int(reach[k]) + 1
						reach_sum[k] = float(reach_sum[k]) + tv
				for k in count_sum:
					count_sum[k] = float(count_sum[k]) + float(m.get(k, 0))
				var am = d.get("ammo", null)
				if am is Dictionary:
					for side in ["swat", "enemy"]:
						var sd = (am as Dictionary).get(side, null)
						if sd is Dictionary:
							var a: Dictionary = ammo_sum[side]
							var s_alive := int((sd as Dictionary).get("alive", 0))
							var s_side := int((sd as Dictionary).get("sidearm", 0))
							var s_out := int((sd as Dictionary).get("out", 0))
							a["n"] = int(a["n"]) + 1
							a["sidearm"] = float(a["sidearm"]) + float(s_side)
							a["out"] = float(a["out"]) + float(s_out)
							if s_alive - s_side - s_out > 0:
								a["pl_n"] = int(a["pl_n"]) + 1
								a["pl"] = float(a["pl"]) + float((sd as Dictionary).get("primary_left", 0.0))
				var kbp: Dictionary = m.get("kia_by_phase", {})
				for k in kbp:
					kia_phase[k] = float(kia_phase.get(k, 0.0)) + float(kbp[k])
		DirAccess.remove_absolute(t["out"])

	var summary := {
		"doctrine": _doctrine_path,
		"preset": _preset,
		"seeds": n,
		"win_rate": float(wins) / float(maxi(1, n)),
		"avg_swat_kia": kia_sum / float(maxi(1, n)),
		"avg_swat_wia": wia_sum / float(maxi(1, n)),
		"avg_enemy_killed": ek_sum / float(maxi(1, n)),
		"avg_enemy_surrendered": es_sum / float(maxi(1, n)),
		"avg_duration": dur_sum / float(maxi(1, n)),
		"avg_fitness": fit_sum / float(maxi(1, n)),
		"overrides": overrides,
	"fitness_version": FITNESS_VERSION,
	"matches": rows,
	}
	var nn := float(maxi(1, n))
	var mt := {}
	for k in reach:
		mt[k + "_rate"] = float(reach[k]) / nn
		mt[k + "_avg"] = float(reach_sum[k]) / float(maxi(1, int(reach[k])))
	for k in count_sum:
		mt["avg_" + k] = float(count_sum[k]) / nn
	if float(count_sum["approach_count"]) > 0.0:
		mt["approach_dist_avg"] = float(count_sum["approach_dist_sum"]) / float(count_sum["approach_count"])
		mt["approach_time_avg"] = float(count_sum["approach_time_sum"]) / float(count_sum["approach_count"])
	for side in ["swat", "enemy"]:
		if float(count_sum[side + "_shots"]) > 0.0:
			mt[side + "_hit_rate"] = float(count_sum[side + "_hits"]) / float(count_sum[side + "_shots"])
	if float(count_sum["swat_shots_ge30"]) > 0.0:
		mt["swat_hit_rate_ge30"] = float(count_sum["swat_hits_ge30"]) / float(count_sum["swat_shots_ge30"])
	for side in ["swat", "enemy"]:
		var a: Dictionary = ammo_sum[side]
		if int(a["n"]) > 0:
			mt["avg_%s_sidearm_end" % side] = float(a["sidearm"]) / float(a["n"])
			mt["avg_%s_out_end" % side] = float(a["out"]) / float(a["n"])
		if int(a["pl_n"]) > 0:
			mt["avg_%s_primary_left" % side] = float(a["pl"]) / float(a["pl_n"])
	for k in kia_phase:
		kia_phase[k] = float(kia_phase[k]) / nn
	mt["avg_kia_by_phase"] = kia_phase
	summary["metrics"] = mt
	if not _out_path.is_empty():
		var out_f := FileAccess.open(_out_path, FileAccess.WRITE)
		if out_f != null:
			out_f.store_string(JSON.stringify(summary, "\t"))
			out_f.close()

	print("EVAL_DOCTRINE [%s] preset=%d seeds=%d: win=%.1f%% kia=%.2f wia=%.2f enemy_k=%.1f enemy_s=%.1f dur=%.1fs fit=%.2f" % [
		_doctrine_path, _preset, n,
		float(summary["win_rate"]) * 100.0,
		float(summary["avg_swat_kia"]),
		float(summary["avg_swat_wia"]),
		float(summary["avg_enemy_killed"]),
		float(summary["avg_enemy_surrendered"]),
		float(summary["avg_duration"]),
		float(summary["avg_fitness"]),
	])
	print("EVAL_METRICS ", JSON.stringify(mt))
	quit(0)
