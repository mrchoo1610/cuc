extends SceneTree
## Phase 2a lethality report: runs N Camp Raid battles (existing AI, no campaign AI) or 5v5 skirmishes and prints, per team,
## hits by body part, plate block rate, death causes, average hits taken before death and survival time.
##   Godot --headless --path . --fixed-fps 60 --script res://tools/lethality_report.gd -- --rounds=10 --profiles=1 [--cap=240] [--mode=raid|5v5] [--preset=2] [--seed0=1000] [--speed=4] [--out=file.json]
## --profiles=0  armour profiles OFF (pre-2a behaviour: class-based armour, HQ SUPPORT roles)
## --profiles=1  armour profiles ON  (SWAT vs conscript/guard/veteran/officer; in 5v5 mode: SWAT profiles vs "guard")
## --garrison=0  Phase 2 garrison OFF (Phase 2a behaviour: every enemy in the 5v5 search AI, win only at 0 enemies alive)
## --garrison=1  garrison ON (default): alert level, duties, QRF, morale; a round also ends at >= 90 % neutralised
## --fireteam=0  Phase 3 fireteams OFF (SWAT in the 5v5 search AI), --fireteam=1 ON (default): formation, bounding overwatch, focus fire
## Game time = physics ticks x --speed / 60 (Engine.time_scale scales the physics delta). Seeds are fixed (seed0 + round).

const PART_KEYS := ["HEAD", "TORSO", "ABDOMEN", "ARM_R", "ARM_L", "LEG"]

var _rounds := 10
var _cap := 240.0
var _profiles := true
var _garrison := true
var _fireteam := true
var _mode := "raid"
var _preset := 2
var _seed0 := 1000
var _speed := 1.0
var _out := ""
var _rb_scene: Node = null
var _mgr: RaidManager = null
var _bm: BattleManager = null
var _agg := {0: {}, 1: {}}
var _outcomes: Array[Dictionary] = []


func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--rounds="):
			_rounds = maxi(1, int(arg.split("=")[1]))
		elif arg.begins_with("--cap="):
			_cap = float(arg.split("=")[1])
		elif arg.begins_with("--profiles="):
			_profiles = int(arg.split("=")[1]) != 0
		elif arg.begins_with("--garrison="):
			_garrison = int(arg.split("=")[1]) != 0
		elif arg.begins_with("--fireteam="):
			_fireteam = int(arg.split("=")[1]) != 0
		elif arg.begins_with("--mode="):
			_mode = arg.split("=")[1]
		elif arg.begins_with("--preset="):
			_preset = int(arg.split("=")[1])
		elif arg.begins_with("--seed0="):
			_seed0 = int(arg.split("=")[1])
		elif arg.begins_with("--speed="):
			_speed = float(arg.split("=")[1])
		elif arg.begins_with("--out="):
			_out = arg.split("=")[1]
	call_deferred("_run")


func _new_agg() -> Dictionary:
	var parts := {}
	for k in PART_KEYS:
		parts[k] = 0
	return {
		"bots": 0, "dead": 0, "hits": 0, "parts": parts, "plate_blocked": 0, "plate_skipped": 0, "plate_pen": 0,
		"grazes": 0, "causes": {}, "hits_to_death": 0, "life_dead": 0.0, "life_all": 0.0, "kills_by_part": 0,
	}


func _collect(units: Node) -> void:
	for n in units.get_children():
		if not (n is SquadBot):
			continue
		var b := n as SquadBot
		var a: Dictionary = _agg[b.team]
		a["bots"] += 1
		a["hits"] += b.stat_hits_taken
		for k in b.stat_hits_by_part:
			a["parts"][k] = int(a["parts"].get(k, 0)) + int(b.stat_hits_by_part[k])
		a["plate_blocked"] += b.stat_plate_blocked
		a["plate_skipped"] += b.stat_plate_skipped
		a["plate_pen"] += b.stat_plate_penetrated
		a["grazes"] += b.stat_helmet_grazes
		a["life_all"] += (b.stat_lifetime if not b.is_alive() else b._alive_time)
		if not b.is_alive():
			a["dead"] += 1
			a["hits_to_death"] += b.stat_hits_taken
			a["life_dead"] += b.stat_lifetime
			var cause := b.stat_death_cause if b.stat_death_cause != "" else "OTHER"
			a["causes"][cause] = int(a["causes"].get(cause, 0)) + 1


func _wait_built() -> void:
	var guard := 0
	while not _mgr.is_built and guard < 1800:
		await physics_frame
		guard += 1
	for _i in 3:
		await physics_frame


func _run_raid_round(i: int) -> void:
	var cfg := (load(RaidManager.PRESET_PATHS[_preset]) as CampConfig).clone()
	cfg.seed = _seed0 + i
	_mgr.set_config(cfg)
	await physics_frame
	await _wait_built()
	seed(_seed0 + i)
	_mgr.spawn_units(false)
	var units := _rb_scene.get_node("Units")
	var ticks := 0
	var dt := _speed / float(Engine.physics_ticks_per_second)
	var cap_ticks := int(_cap / dt)
	var pf0 := Engine.get_physics_frames()
	var tm := _new_team_metrics()
	while ticks < cap_ticks:
		await physics_frame
		ticks = Engine.get_physics_frames() - pf0
		if ticks % 15 == 0:
			_sample_team_metrics(tm, ticks * dt)
		if ticks % 30 == 0 and (_mgr.get_alive(0) == 0 or _mgr.get_alive(1) == 0 or _mgr.camp_neutralized):
			break
	var a0 := _mgr.get_alive(0)
	var a1 := _mgr.get_alive(1)
	var total := _mgr.get_unit_count(1)
	var outcome := "timeout"
	if (a1 == 0 or _mgr.camp_neutralized) and a0 > 0:
		outcome = "swat_win"
	elif a0 == 0 and a1 > 0:
		outcome = "enemy_win"
	elif a0 == 0 and a1 == 0:
		outcome = "draw"
	_collect(units)
	var rec := {"round": i, "outcome": outcome, "time": ticks * dt, "swat_alive": a0, "enemy_alive": a1, "enemy_total": total,
		"neutralized": total - a1, "routs": -1, "surrenders": -1, "t_alert": -2.0, "t_combat": -2.0, "qrf": -1, "bodies": -1}
	_finish_team_metrics(tm, rec)
	var gline := ""
	if _mgr.garrison != null:
		var gs := _mgr.garrison.get_stats()
		var sm := _mgr.garrison.get_summary()
		rec["neutralized"] = int(sm["neutralized"])
		rec["routs"] = int(gs["routs"])
		rec["surrenders"] = int(gs["surrenders"])
		rec["t_alert"] = float(gs["t_alert"])
		rec["t_combat"] = float(gs["t_combat"])
		rec["qrf"] = int(gs["qrf_sent"])
		rec["bodies"] = int(gs["bodies_found"])
		rec["poll_ms_max"] = float(gs["poll_ms_max"])
		gline = "  neutralized %d/%d  routs %d  surr %d  t_alert %.0fs  t_combat %.0fs  QRF %d  final %s" % [rec["neutralized"], total, rec["routs"], rec["surrenders"], rec["t_alert"], rec["t_combat"], rec["qrf"], _mgr.garrison.level_name()]
	_outcomes.append(rec)
	print("  round %d seed %d: %s  t=%.0fs  SWAT %d/%d  enemy %d/%d%s" % [i + 1, _seed0 + i, outcome, ticks * dt, a0, _mgr.get_unit_count(0), a1, total, gline])


## Team metrics shared by both modes of the SWAT AI (fireteam on/off): straight-line advance of each SWAT team toward the
## camp centre, time until the first SWAT is within 12 m of a gate, and mean distance of members to their team centroid.
func _new_team_metrics() -> Dictionary:
	var tm := {"start": {}, "min_d": {}, "t_gate": -1.0, "spread_sum": 0.0, "spread_n": 0, "center": Vector3.ZERO, "gates": []}
	var camp := _mgr.get_camp()
	tm["center"] = camp.get_camp_bounds().get_center()
	var gates: Array[Vector3] = []
	for g in camp.get_gates():
		gates.append(g["pos"])
	tm["gates"] = gates
	return tm


func _sample_team_metrics(tm: Dictionary, t: float) -> void:
	var groups := {}
	for n in _rb_scene.get_node("Units").get_children():
		if n is SquadBot and (n as SquadBot).team == 0 and (n as SquadBot).is_alive():
			var key := (n as SquadBot).bot_name.substr(0, 2)
			if not groups.has(key):
				groups[key] = []
			(groups[key] as Array).append(n)
	var c: Vector3 = tm["center"]
	for key in groups:
		var arr: Array = groups[key]
		var cen := Vector3.ZERO
		for b in arr:
			cen += (b as SquadBot).global_position
		cen /= float(arr.size())
		var d := Vector2(cen.x - c.x, cen.z - c.z).length()
		if not tm["start"].has(key):
			tm["start"][key] = d
			tm["min_d"][key] = d
		tm["min_d"][key] = minf(float(tm["min_d"][key]), d)
		if arr.size() >= 2:
			var s := 0.0
			for b in arr:
				s += Vector2((b as SquadBot).global_position.x - cen.x, (b as SquadBot).global_position.z - cen.z).length()
			tm["spread_sum"] = float(tm["spread_sum"]) + s / float(arr.size())
			tm["spread_n"] = int(tm["spread_n"]) + 1
		if float(tm["t_gate"]) < 0.0:
			for b in arr:
				for gp in (tm["gates"] as Array):
					var p := (b as SquadBot).global_position
					if Vector2(p.x - gp.x, p.z - gp.z).length() <= 12.0:
						tm["t_gate"] = t
						break
				if float(tm["t_gate"]) >= 0.0:
					break


func _finish_team_metrics(tm: Dictionary, rec: Dictionary) -> void:
	var adv := 0.0
	var k := 0
	for key in tm["start"]:
		adv += float(tm["start"][key]) - float(tm["min_d"][key])
		k += 1
	rec["advance_m"] = adv / maxf(1.0, float(k))
	rec["t_gate"] = float(tm["t_gate"])
	rec["spread_avg"] = float(tm["spread_sum"]) / maxf(1.0, float(tm["spread_n"]))
	rec["swaps"] = 0
	rec["contact_time"] = 0.0
	rec["ft_progress"] = 0.0
	if _mgr.fireteams.size() > 0:
		var sw := 0
		var ct := 0.0
		var pr := 0.0
		for ft in _mgr.fireteams:
			var st: Dictionary = ft.get_stats()
			sw += int(st["swaps"])
			ct += float(st["contact_time"])
			pr += float(st["progress_m"])
		rec["swaps"] = sw
		rec["contact_time"] = ct / float(_mgr.fireteams.size())
		rec["ft_progress"] = pr / float(_mgr.fireteams.size())


func _run_5v5_round(i: int) -> void:
	seed(_seed0 + i)
	_bm.start_new_battle()
	await physics_frame
	var units := _rb_scene.get_node("Units")
	if _profiles:
		for n in units.get_children():
			if n is SquadBot:
				var b := n as SquadBot
				b.armor_profile = RaidManager.swat_profile_for(b.role) if b.team == 0 else "guard"
				b.reapply_armor_profile()
	var ticks := 0
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	var cap_ticks := int(_cap / dt)
	var pf0 := Engine.get_physics_frames()
	while ticks < cap_ticks:
		await physics_frame
		ticks = Engine.get_physics_frames() - pf0
		if ticks % 30 == 0 and (_bm._alpha_alive == 0 or _bm._bravo_alive == 0):
			break
	var a0 := 0
	var a1 := 0
	for n in units.get_children():
		if n is SquadBot and (n as SquadBot).is_alive():
			if (n as SquadBot).team == 0:
				a0 += 1
			else:
				a1 += 1
	var outcome := "timeout"
	if a1 == 0 and a0 > 0:
		outcome = "swat_win"
	elif a0 == 0 and a1 > 0:
		outcome = "enemy_win"
	elif a0 == 0 and a1 == 0:
		outcome = "draw"
	_collect(units)
	_outcomes.append({"round": i, "outcome": outcome, "time": ticks * dt, "swat_alive": a0, "enemy_alive": a1, "enemy_total": 5})
	print("  round %d seed %d: %s  t=%.0fs  alpha %d  bravo %d" % [i + 1, _seed0 + i, outcome, ticks * dt, a0, a1])


func _run() -> void:
	RaidManager.use_armor_profiles = _profiles
	RaidManager.use_garrison = _garrison
	RaidManager.use_fireteams = _fireteam
	Engine.time_scale = _speed
	if _mode == "5v5":
		_rb_scene = (load("res://scenes/main.tscn") as PackedScene).instantiate()
		root.add_child(_rb_scene)
		_bm = _rb_scene.get_node("BattleManager") as BattleManager
		_bm.auto_restart_delay = 0.0
	else:
		_rb_scene = (load("res://scenes/camp_raid.tscn") as PackedScene).instantiate()
		root.add_child(_rb_scene)
		_mgr = _rb_scene.get_node("RaidManager") as RaidManager
		await _wait_built()
	_agg = {0: _new_agg(), 1: _new_agg()}
	var t0 := Time.get_ticks_msec()
	print("LETHALITY mode=%s profiles=%s garrison=%s fireteam=%s rounds=%d cap=%.0fs preset=%d seed0=%d" % [_mode, "ON" if _profiles else "OFF", ("ON" if _garrison else "OFF") if _mode == "raid" else "n/a", ("ON" if _fireteam else "OFF") if _mode == "raid" else "n/a", _rounds, _cap, _preset, _seed0])
	for i in _rounds:
		if _mode == "5v5":
			await _run_5v5_round(i)
		else:
			await _run_raid_round(i)
	_report(float(Time.get_ticks_msec() - t0) / 1000.0)
	quit(0)


func _team_label(t: int) -> String:
	if _mode == "5v5":
		return "alpha(SWAT)" if t == 0 else "bravo(soldier)"
	return "SWAT" if t == 0 else "enemy"


func _report(wall: float) -> void:
	var counts := {"swat_win": 0, "enemy_win": 0, "draw": 0, "timeout": 0}
	var dur := 0.0
	var enemy_killed_frac := 0.0
	for o in _outcomes:
		counts[o["outcome"]] += 1
		dur += float(o["time"])
		enemy_killed_frac += 1.0 - float(o["enemy_alive"]) / maxf(1.0, float(o["enemy_total"]))
	var n := float(_outcomes.size())
	print("")
	print("=== LETHALITY REPORT mode=%s profiles=%s rounds=%d (wall %.0fs) ===" % [_mode, "ON" if _profiles else "OFF", _outcomes.size(), wall])
	print("OUTCOMES swat_win=%d enemy_win=%d draw=%d timeout=%d avg_time=%.1fs avg_enemy_killed=%.0f%%" % [counts["swat_win"], counts["enemy_win"], counts["draw"], counts["timeout"], dur / maxf(1.0, n), 100.0 * enemy_killed_frac / maxf(1.0, n)])
	var garrison_result := {}
	if _mode == "raid":
		var neutral_pct := 0.0
		var routs := 0
		var surr := 0
		var qrf := 0
		var bodies := 0
		var ta: Array[float] = []
		var tc: Array[float] = []
		var never_alert := 0
		var never_combat := 0
		for o in _outcomes:
			neutral_pct += float(o["neutralized"]) / maxf(1.0, float(o["enemy_total"]))
			if int(o["routs"]) >= 0:
				routs += int(o["routs"])
				surr += int(o["surrenders"])
				qrf += int(o["qrf"])
				bodies += int(o["bodies"])
				if float(o["t_alert"]) >= 0.0:
					ta.append(float(o["t_alert"]))
				else:
					never_alert += 1
				if float(o["t_combat"]) >= 0.0:
					tc.append(float(o["t_combat"]))
				else:
					never_combat += 1
		var ta_avg := 0.0
		for v in ta:
			ta_avg += v
		var tc_avg := 0.0
		for v in tc:
			tc_avg += v
		garrison_result = {"neutralized_pct": neutral_pct / maxf(1.0, n), "routs": routs, "surrenders": surr, "qrf_total": qrf, "bodies": bodies,
			"t_alert_avg": ta_avg / maxf(1.0, float(ta.size())), "t_alert_rounds": ta.size(), "t_combat_avg": tc_avg / maxf(1.0, float(tc.size())), "t_combat_rounds": tc.size()}
		print("GARRISON %s neutralized_avg=%.0f%%  routs=%d surrenders=%d  t_alert avg %.1fs (%d/%d rounds)  t_combat avg %.1fs (%d/%d rounds)  QRF total %d (avg %.1f)  bodies found %d" % [
			"ON" if _garrison else "OFF(neutralized = dead only)", 100.0 * neutral_pct / maxf(1.0, n), routs, surr,
			ta_avg / maxf(1.0, float(ta.size())), ta.size(), _outcomes.size(), tc_avg / maxf(1.0, float(tc.size())), tc.size(), _outcomes.size(), qrf, float(qrf) / maxf(1.0, n), bodies])
	var fireteam_result := {}
	if _mode == "raid":
		var adv := 0.0
		var spread := 0.0
		var swaps := 0.0
		var contact := 0.0
		var gate_t := 0.0
		var gate_n := 0
		var swat_alive := 0.0
		for o in _outcomes:
			adv += float(o["advance_m"])
			spread += float(o["spread_avg"])
			swaps += float(o["swaps"])
			contact += float(o["contact_time"])
			swat_alive += float(o["swat_alive"])
			if float(o["t_gate"]) >= 0.0:
				gate_t += float(o["t_gate"])
				gate_n += 1
		fireteam_result = {"advance_m": adv / maxf(1.0, n), "spread_avg": spread / maxf(1.0, n), "swaps_avg": swaps / maxf(1.0, n), "contact_time_avg": contact / maxf(1.0, n),
			"t_gate_avg": gate_t / maxf(1.0, float(gate_n)), "t_gate_rounds": gate_n, "swat_alive_avg": swat_alive / maxf(1.0, n)}
		print("FIRETEAM %s advance_avg=%.1fm  spread_avg=%.1fm  swaps_avg=%.1f  contact_time_avg=%.0fs  t_gate avg %.0fs (%d/%d rounds)  swat_alive_avg=%.2f" % [
			"ON" if _fireteam else "OFF", adv / maxf(1.0, n), spread / maxf(1.0, n), swaps / maxf(1.0, n), contact / maxf(1.0, n),
			gate_t / maxf(1.0, float(gate_n)), gate_n, _outcomes.size(), swat_alive / maxf(1.0, n)])
	var result := {"fireteam": fireteam_result, "fireteam_on": _fireteam, "garrison": garrison_result, "mode": _mode, "profiles": _profiles, "rounds": _outcomes.size(), "outcomes": counts, "avg_time": dur / maxf(1.0, n), "avg_enemy_killed": enemy_killed_frac / maxf(1.0, n), "teams": {}, "per_round": _outcomes}
	var htd := {}
	for t in [0, 1]:
		var a: Dictionary = _agg[t]
		var plate_total := int(a["plate_blocked"]) + int(a["plate_skipped"]) + int(a["plate_pen"])
		var dead := maxf(1.0, float(a["dead"]))
		htd[t] = float(a["hits_to_death"]) / dead
		var parts_s := []
		for k in PART_KEYS:
			parts_s.append("%s=%d" % [k, int(a["parts"].get(k, 0))])
		print("TEAM %-14s bots=%d dead=%d hits_taken=%d  parts: %s" % [_team_label(t), a["bots"], a["dead"], a["hits"], " ".join(parts_s)])
		print("     plates: blocked=%d skipped(coverage)=%d penetrated(AP/pen)=%d -> block rate %.0f%% of %d plated torso hits; helmet grazes=%d" % [a["plate_blocked"], a["plate_skipped"], a["plate_pen"], 100.0 * float(a["plate_blocked"]) / maxf(1.0, float(plate_total)), plate_total, a["grazes"]])
		print("     deaths: %s   avg hits-to-death %.2f   avg lifetime of dead %.1fs   avg time alive (all bots) %.1fs" % [JSON.stringify(a["causes"]), htd[t], float(a["life_dead"]) / dead, float(a["life_all"]) / maxf(1.0, float(a["bots"]))])
		result["teams"][_team_label(t)] = {
			"bots": a["bots"], "dead": a["dead"], "hits": a["hits"], "parts": a["parts"],
			"plate_blocked": a["plate_blocked"], "plate_skipped": a["plate_skipped"], "plate_pen": a["plate_pen"],
			"grazes": a["grazes"], "causes": a["causes"], "avg_hits_to_death": htd[t],
			"avg_life_dead": float(a["life_dead"]) / dead, "avg_time_alive": float(a["life_all"]) / maxf(1.0, float(a["bots"])),
		}
	var ratio: float = htd[0] / maxf(0.01, htd[1])
	print("RATIO SWAT/enemy hits-to-death = %.2f  (reference 1.8-2.5x)" % ratio)
	result["ratio_hits_to_death"] = ratio
	if _out != "":
		var f := FileAccess.open(_out, FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify(result, "  "))
			f.close()
