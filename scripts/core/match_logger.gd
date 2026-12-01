class_name MatchLogger
extends RefCounted

## Records a detailed log of every match and writes it to disk when the match ends:
##   user://logs/match_<mode>_r<round>_<timestamp>.json   full timeline + per-bot stats + summary
##   user://logs/summary.csv                              one line per match (for trend analysis)
## Open the folder from Godot: Project > Open User Data Folder.

const LOG_DIR := "user://logs"
const SUMMARY_CSV := "user://logs/summary.csv"
## Frequent events are only counted per bot, not stored on the timeline.
const COUNT_ONLY := ["shot", "hit", "dodge", "ricochet", "pinned_hit"]

var mode := ""
var round_number := 0
var game_time := 0.0
var finished := false
var saved_path := ""

var _start_dt := ""
var _wall_start_ms := 0
var _config: Dictionary = {}
var _events: Array = []
var _bots: Dictionary = {}
var _last_cause: Dictionary = {}
var _first_blood := -1.0
var _suppress_events := 0
var _ricochets := 0


func begin(p_mode: String, p_round: int, config: Dictionary = {}) -> void:
	mode = p_mode
	round_number = p_round
	_config = config
	_start_dt = Time.get_datetime_string_from_system()
	_wall_start_ms = Time.get_ticks_msec()


func register_bot(bot_name: String, team: int, role: String, model: String, weapon: String) -> void:
	var b := _bot(bot_name)
	b["team"] = team
	b["role"] = role
	b["model"] = model
	b["weapon"] = weapon


func tick(delta: float) -> void:
	if not finished:
		game_time += delta


# --- recording ------------------------------------------------------------------------------
func shot(shooter: String) -> void:
	_count(shooter, "shot")
	_bot(shooter)["shots"] += 1


func hit(shooter: String, victim: String) -> void:
	_bot(shooter)["hits_dealt"] += 1
	_bot(victim)["hits_taken"] += 1


func ricochet(_shooter: String) -> void:
	_ricochets += 1


func suppression(victim: String) -> void:
	_suppress_events += 1
	_bot(victim)["times_pinned"] += 1
	_push({"type": "pinned", "bot": victim})


func body_hit(shooter: String, victim: String, part: String, effect: String) -> void:
	if part == "BANDAGE":
		_bot(victim)["bandage_done"] += 1
		_push({"type": "bandage_done", "bot": victim})
		return
	var v := _bot(victim)
	v["parts_hit"][part] = int(v["parts_hit"].get(part, 0)) + 1
	_last_cause[victim] = {"part": part, "effect": effect, "shooter": shooter}
	_push({"type": "body_hit", "shooter": shooter, "victim": victim, "part": part, "effect": effect})


func kill(killer: String, victim: String) -> void:
	var v := _bot(victim)
	var cause: Dictionary = _last_cause.get(victim, {})
	v["deaths"] += 1
	v["death_time"] = snappedf(game_time, 0.01)
	v["killed_by"] = killer
	v["death_cause"] = String(cause.get("part", "UNKNOWN"))
	if killer != "Stray Fire":
		_bot(killer)["kills"] += 1
	if _first_blood < 0.0:
		_first_blood = game_time
	_push({"type": "kill", "killer": killer, "victim": victim, "cause": v["death_cause"]})


## Generic event from a bot (bandage_start, bandage_interrupted, reload, cover_switch, dodge ...).
func event(bot_name: String, type: String, data: Dictionary = {}) -> void:
	_count(bot_name, type)
	var b := _bot(bot_name)
	if type == "bandage_start":
		b["bandage_started"] += 1
	elif type == "bandage_interrupted":
		b["bandage_interrupted"] += 1
	if type in COUNT_ONLY:
		return
	var e := {"type": type, "bot": bot_name}
	e.merge(data)
	_push(e)


func anim_metrics(bot_name: String, metrics: Dictionary) -> void:
	if metrics.is_empty():
		return
	_bot(bot_name)["animation"] = metrics


# --- output ---------------------------------------------------------------------------------
## result: "win" | "draw" | "aborted"; winner: team id or -1; bots: SquadBot nodes still in the scene.
func finish(result: String, winner: int, bots: Array) -> String:
	if finished:
		return saved_path
	finished = true

	var survivors: Array = []
	for n in bots:
		if n == null or not is_instance_valid(n) or not n.has_method("is_alive"):
			continue
		var b := _bot(String(n.get("bot_name")))
		b["alive_at_end"] = n.is_alive()
		b["ammo_left"] = int(n.get("ammo"))
		b["spare_mags_left"] = (n.get("spare_mags") as Array).size() if n.get("spare_mags") != null else 0
		b["out_of_ammo"] = bool(n.get("out_of_ammo"))
		b["injuries"] = {
			"head": int(n.get("head_hits")), "torso": int(n.get("torso_hits")),
			"abdomen": int(n.get("abdomen_hits")), "arm_r": int(n.get("arm_r_hits")),
			"arm_l": int(n.get("arm_l_hits")), "leg": int(n.get("leg_hits")),
			"bleeding": bool(n.get("bleeding")), "disarmed": bool(n.get("disarmed")),
			"crawling": bool(n.get("crawling")),
		}
		if n.is_alive():
			survivors.append(String(n.get("bot_name")))

	var summary := _build_summary(result, winner, survivors)
	var doc := {
		"meta": {
			"mode": mode, "round": round_number, "started": _start_dt, "result": result, "winner_team": winner,
			"game_duration_s": snappedf(game_time, 0.01),
			"wall_duration_s": snappedf((Time.get_ticks_msec() - _wall_start_ms) / 1000.0, 0.1),
			"godot_version": Engine.get_version_info().get("string", ""),
		},
		"config": _config,
		"summary": summary,
		"bots": _bots,
		"timeline": _events,
	}

	DirAccess.make_dir_recursive_absolute(LOG_DIR)
	var stamp := _start_dt.replace(":", "-").replace("T", "_")
	saved_path = "%s/match_%s_r%d_%s.json" % [LOG_DIR, mode, round_number, stamp]
	var f := FileAccess.open(saved_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(doc, "\t"))
		f.close()
	_append_csv(result, winner, summary)
	var abs_path := ProjectSettings.globalize_path(saved_path)
	print("MATCH_LOG: ", abs_path)
	return abs_path


func _build_summary(result: String, winner: int, survivors: Array) -> Dictionary:
	var teams := {}
	var roles := {}
	var causes := {}
	var shots_total := 0
	var hits_total := 0
	var bandage_started := 0
	var bandage_done := 0
	var bandage_interrupted := 0
	var death_times: Array = []
	var anim_slip_sum := 0.0
	var anim_slip_max := 0.0
	var anim_jump_max := 0.0
	var anim_jerk_sum := 0.0
	var anim_switch_sum := 0
	var anim_switch_rate_sum := 0.0
	var anim_bot_count := 0
	for bname in _bots:
		var b: Dictionary = _bots[bname]
		var t := str(b["team"])
		if not teams.has(t):
			teams[t] = {"shots": 0, "hits": 0, "kills": 0, "deaths": 0, "alive": 0}
		teams[t]["shots"] += b["shots"]
		teams[t]["hits"] += b["hits_dealt"]
		teams[t]["kills"] += b["kills"]
		teams[t]["deaths"] += b["deaths"]
		if b.get("alive_at_end", false):
			teams[t]["alive"] += 1
		var r := String(b["role"])
		if not roles.has(r):
			roles[r] = {"shots": 0, "hits": 0, "kills": 0, "deaths": 0}
		roles[r]["shots"] += b["shots"]
		roles[r]["hits"] += b["hits_dealt"]
		roles[r]["kills"] += b["kills"]
		roles[r]["deaths"] += b["deaths"]
		shots_total += b["shots"]
		hits_total += b["hits_dealt"]
		bandage_started += b["bandage_started"]
		bandage_done += b["bandage_done"]
		bandage_interrupted += b["bandage_interrupted"]
		if b["deaths"] > 0:
			var c := String(b["death_cause"])
			causes[c] = int(causes.get(c, 0)) + 1
			death_times.append(b["death_time"])
		if b.has("animation") and b["animation"] is Dictionary:
			var am: Dictionary = b["animation"]
			anim_bot_count += 1
			anim_slip_sum += float(am.get("foot_slip_avg_mps", 0.0))
			anim_slip_max = maxf(anim_slip_max, float(am.get("foot_slip_max_mps", 0.0)))
			anim_jump_max = maxf(anim_jump_max, float(am.get("pose_jump_max_deg_s", 0.0)))
			anim_jerk_sum += float(am.get("pose_jerk_rms_deg_s2", 0.0))
			anim_switch_sum += int(am.get("state_changes", 0))
			anim_switch_rate_sum += float(am.get("state_changes_per_s", 0.0))
	for t in teams:
		teams[t]["accuracy_pct"] = snappedf(100.0 * teams[t]["hits"] / maxf(1.0, teams[t]["shots"]), 0.1)
	for r in roles:
		roles[r]["accuracy_pct"] = snappedf(100.0 * roles[r]["hits"] / maxf(1.0, roles[r]["shots"]), 0.1)

	var avg_death := 0.0
	for dt in death_times:
		avg_death += float(dt)
	if not death_times.is_empty():
		avg_death /= death_times.size()

	var flags: Array = []
	if result != "aborted" and game_time < 20.0:
		flags.append("very_short_match (<20s): consider lowering lethality / slowing tempo")
	if shots_total > 0 and float(hits_total) / shots_total < 0.08:
		flags.append("low_accuracy (<8%): bots miss a lot, fights drag on")
	if int(causes.get("HEAD", 0)) >= 2 and int(causes.get("HEAD", 0)) >= _bots.size() * 0.3:
		flags.append("many_headshot_deaths")
	if int(causes.get("BLEEDOUT", 0)) > 0 and bandage_done == 0:
		flags.append("bleedout_deaths_without_any_successful_bandage")
	if bandage_started > 0 and bandage_done == 0:
		flags.append("bandage_never_completed: check interruption conditions")
	if _first_blood > 0.0 and _first_blood < 5.0:
		flags.append("first_blood_before_5s")

	var anim_summary := {
		"units_measured": anim_bot_count,
		"avg_foot_slip_mps": snappedf(anim_slip_sum / maxf(1.0, anim_bot_count), 0.001),
		"max_foot_slip_mps": snappedf(anim_slip_max, 0.001),
		"max_pose_jump_deg_s": snappedf(anim_jump_max, 0.1),
		"avg_pose_jerk_rms_deg_s2": snappedf(anim_jerk_sum / maxf(1.0, anim_bot_count), 0.1),
		"total_state_changes": anim_switch_sum,
		"avg_state_changes_per_s": snappedf(anim_switch_rate_sum / maxf(1.0, anim_bot_count), 0.01),
	}

	return {
		"shots": shots_total, "hits": hits_total,
		"accuracy_pct": snappedf(100.0 * hits_total / maxf(1.0, shots_total), 0.1),
		"ricochets": _ricochets, "pinned_events": _suppress_events,
		"first_blood_s": snappedf(_first_blood, 0.01) if _first_blood >= 0.0 else -1.0,
		"avg_time_of_death_s": snappedf(avg_death, 0.01),
		"death_causes": causes, "teams": teams, "roles": roles,
		"bandage": {"started": bandage_started, "completed": bandage_done, "interrupted": bandage_interrupted},
		"animation": anim_summary,
		"survivors": survivors, "flags": flags,
	}


func _append_csv(result: String, winner: int, s: Dictionary) -> void:
	var header := "started,mode,round,result,winner,game_s,shots,hits,accuracy_pct,first_blood_s,head_deaths,bleedout_deaths,bandage_started,bandage_done,survivors,avg_foot_slip_mps,max_pose_jump_deg_s,avg_state_changes_per_s,flags\n"
	var exists := FileAccess.file_exists(SUMMARY_CSV)
	if exists:
		var rf := FileAccess.open(SUMMARY_CSV, FileAccess.READ)
		var content := rf.get_as_text() if rf else ""
		if rf:
			rf.close()
		if not content.is_empty() and not content.begins_with(header.strip_edges()):
			var lines := content.split("\n", false)
			var migrated: PackedStringArray = [header.strip_edges()]
			for idx in range(1, lines.size()):
				var parts := lines[idx].split(",")
				if parts.size() >= 16:
					var prefix := ",".join(parts.slice(0, 15))
					var tail := ",".join(parts.slice(15))
					migrated.append("%s,0.000,0.0,0.00,%s" % [prefix, tail])
			var wf := FileAccess.open(SUMMARY_CSV, FileAccess.WRITE)
			if wf:
				wf.store_string("\n".join(migrated) + "\n")
				wf.close()
	var f := FileAccess.open(SUMMARY_CSV, FileAccess.READ_WRITE if exists else FileAccess.WRITE)
	if f == null:
		return
	if exists:
		f.seek_end()
	else:
		f.store_string(header)
	var causes: Dictionary = s["death_causes"]
	var anim: Dictionary = s.get("animation", {})
	f.store_string("%s,%s,%d,%s,%d,%.1f,%d,%d,%.1f,%.1f,%d,%d,%d,%d,%d,%.3f,%.1f,%.2f,\"%s\"\n" % [
		_start_dt, mode, round_number, result, winner, game_time, s["shots"], s["hits"], s["accuracy_pct"],
		s["first_blood_s"], int(causes.get("HEAD", 0)), int(causes.get("BLEEDOUT", 0)),
		s["bandage"]["started"], s["bandage"]["completed"], s["survivors"].size(),
		float(anim.get("avg_foot_slip_mps", 0.0)),
		float(anim.get("max_pose_jump_deg_s", 0.0)),
		float(anim.get("avg_state_changes_per_s", 0.0)),
		"; ".join(s["flags"]),
	])
	f.close()


# --- helpers --------------------------------------------------------------------------------
func _bot(bot_name: String) -> Dictionary:
	if not _bots.has(bot_name):
		_bots[bot_name] = {
			"team": -1, "role": "", "model": "", "weapon": "",
			"shots": 0, "hits_dealt": 0, "hits_taken": 0, "kills": 0, "deaths": 0,
			"death_time": -1.0, "killed_by": "", "death_cause": "",
			"parts_hit": {}, "times_pinned": 0,
			"bandage_started": 0, "bandage_done": 0, "bandage_interrupted": 0,
			"counters": {},
		}
	return _bots[bot_name]


func _count(bot_name: String, type: String) -> void:
	var c: Dictionary = _bot(bot_name)["counters"]
	c[type] = int(c.get(type, 0)) + 1


func _push(e: Dictionary) -> void:
	e["t"] = snappedf(game_time, 0.01)
	_events.append(e)
