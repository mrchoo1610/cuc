extends SceneTree
## Headless / fast single-match runner for Camp Raid training & evaluation.
##   Godot --headless --path . --fixed-fps 30 -s res://tools/run_scenario.gd -- --preset=1 --seed=1000 --cap=240 --out=user://res.json

var _doctrine_path := ""
var _preset := 2 # l3_garrison default
var _seed := 1000
var _cap := 240.0
var _speed := 4.0
var _out_path := ""
var _init_alert := -1
var _verbose := false
var _set_arg := "" # --set=name:value,... doctrine gene overrides


func _init() -> void:
	_parse_args()
	call_deferred("_run")


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--doctrine="):
			_doctrine_path = a.substr(11)
		elif a.begins_with("--preset="):
			_preset = int(a.substr(9))
		elif a.begins_with("--seed="):
			_seed = int(a.substr(7))
		elif a.begins_with("--cap="):
			_cap = float(a.substr(6))
		elif a.begins_with("--speed="):
			_speed = maxf(1.0, float(a.substr(8)))
		elif a.begins_with("--out="):
			_out_path = a.substr(6)
		elif a == "--log":
			_verbose = true
		elif a.begins_with("--alert="):
			_init_alert = int(a.substr(8))
		elif a.begins_with("--set="):
			_set_arg = a.substr(6)


func println_err(msg: String) -> void:
	printerr("ERROR: ", msg)
	print("ERROR: ", msg)


func _run() -> void:
	var doc := SwatDoctrine.new()
	if not _doctrine_path.is_empty():
		var loaded := ResourceLoader.load(_doctrine_path)
		if loaded is SwatDoctrine:
			doc = loaded as SwatDoctrine
	if not _set_arg.is_empty():
		doc = doc.duplicate() as SwatDoctrine # never modify the cached/on-disk resource
		var ov := SwatDoctrine.parse_overrides(_set_arg)
		var errs := doc.apply_overrides(ov)
		if ov.size() != _set_arg.split(",", false).size():
			errs.append("malformed --set entry in '%s'" % _set_arg)
		if not errs.is_empty():
			for e in errs:
				println_err(e)
			quit(1)
			return

	RaidManager.active_doctrine = doc
	RaidManager.use_fireteams = true
	RaidManager.use_commander = true

	var scene := (load("res://scenes/camp_raid.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	var mgr := scene.get_node("RaidManager") as RaidManager

	for _i in 300:
		if mgr.is_built:
			break
		await physics_frame

	var cfg := (load(RaidManager.PRESET_PATHS[clampi(_preset, 0, RaidManager.PRESET_PATHS.size() - 1)]) as CampConfig).clone()
	cfg.seed = _seed
	mgr.config = cfg
	mgr._cfg = cfg.clone()
	mgr._preset_index = _preset
	mgr.rebuild()
	for _i in 300:
		if mgr.is_built:
			break
		await physics_frame

	mgr.spawn_units(false)
	mgr.start_live()
	if _verbose:
		mgr.event_logged.connect(func(m: String) -> void: print("[LOG] ", m))
	if _init_alert >= 0 and mgr.garrison != null:
		mgr.garrison.force_level(_init_alert, "scenario init")

	Engine.time_scale = _speed
	var hz := float(Engine.physics_ticks_per_second)
	var sim_time := 0.0
	var dt := _speed / hz
	var max_frames := int(ceil(_cap / dt))

	var swat_bots: Array[SquadBot] = []
	var enemy_bots: Array[SquadBot] = []
	for b in SquadBot.get_all_bots(self):
		if b is SquadBot:
			var sb := b as SquadBot
			if sb.team == 0:
				swat_bots.append(sb)
			else:
				enemy_bots.append(sb)

	for _f in max_frames:
		await physics_frame
		sim_time += dt
		var swat_alive := 0
		var enemy_active := 0
		for sb in swat_bots:
			if is_instance_valid(sb) and sb.is_alive():
				swat_alive += 1
		for sb in enemy_bots:
			if is_instance_valid(sb) and sb.is_alive() and not sb.surrendered:
				enemy_active += 1
		if swat_alive == 0 or enemy_active == 0 or mgr.camp_neutralized:
			break

	Engine.time_scale = 1.0

	var swat_kia := 0
	var swat_wia := 0
	var enemy_killed := 0
	var enemy_surrendered := 0
	for sb in swat_bots:
		if not is_instance_valid(sb) or not sb.is_alive():
			swat_kia += 1
		elif sb.bleeding or sb.crawling or sb.torso_hits > 0 or sb.leg_hits > 0 or sb.arm_injured:
			swat_wia += 1
	for sb in enemy_bots:
		if not is_instance_valid(sb) or not sb.is_alive():
			enemy_killed += 1
		elif sb.surrendered:
			enemy_surrendered += 1

	var ammo_state := {"swat": _ammo_summary(swat_bots), "enemy": _ammo_summary(enemy_bots)}
	var enemy_total := enemy_bots.size()
	var win := mgr.camp_neutralized or (enemy_total > 0 and float(enemy_killed + enemy_surrendered) / float(enemy_total) >= 0.90)
	var det := sim_time
	var phase_times := {}
	if mgr.commander != null:
		if mgr.commander.detected_at >= 0.0:
			det = mgr.commander.detected_at
		phase_times = mgr.commander.phase_times.duplicate()
	var raid_metrics := {}
	if mgr.commander != null and mgr.commander.has_method("get_metrics"):
		raid_metrics = mgr.commander.get_metrics()

	var result := {
		"seed": _seed,
		"preset": _preset,
		"win": win,
		"duration": snappedf(sim_time, 0.1),
		"time_limit": _cap,
		"swat_kia": swat_kia,
		"swat_wia": swat_wia,
		"enemy_killed": enemy_killed,
		"enemy_surrendered": enemy_surrendered,
		"detected_at": snappedf(det, 0.1),
		"phase_times": phase_times,
		"metrics": raid_metrics,
		"ammo": ammo_state,
	}
	result["frag_stats"] = FragGrenade.stats.duplicate()
	result["fitness"] = snappedf(SwatDoctrine.compute_fitness(result), 0.01)

	var json_str := JSON.stringify(result)
	if not _out_path.is_empty():
		var f := FileAccess.open(_out_path, FileAccess.WRITE)
		if f != null:
			f.store_string(json_str)
			f.close()
	print("SCENARIO_JSON: ", json_str)
	quit(0)


## Diagnostics: ammunition state of the living, armed bots at the end of the match.
## alive, sidearm (primary empty, pistol drawn), out (no rounds at all), primary_left (mean fraction of the primary
## weapon's starting rounds still carried, bots on their primary only).
func _ammo_summary(bots: Array) -> Dictionary:
	var alive := 0
	var sidearm := 0
	var out := 0
	var frac_sum := 0.0
	var frac_n := 0
	for raw in bots:
		if not is_instance_valid(raw) or not (raw as SquadBot).is_alive() or (raw as SquadBot).surrendered:
			continue
		var b := raw as SquadBot
		alive += 1
		if b.out_of_ammo:
			out += 1
		elif b.using_sidearm:
			sidearm += 1
		else:
			var spec: Dictionary = b.get("_weapon_spec")
			var cap := float(int(spec.get("mag_size", 30)) * (int(spec.get("spare_mags", 0)) + 1))
			var left := float(b.ammo)
			for m in b.spare_mags:
				left += float(m)
			frac_sum += clampf(left / maxf(1.0, cap), 0.0, 1.5)
			frac_n += 1
	return {"alive": alive, "sidearm": sidearm, "out": out, "primary_left": snappedf(frac_sum / float(maxi(1, frac_n)), 0.01)}
