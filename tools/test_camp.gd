extends SceneTree
## Camp Raid Phase 1 tests (headless).
##   Godot --headless --path . --script res://tools/test_camp.gd
## 1. preset x 3 seed: build OK, spawn total == enemy_count, insertions >= 1, rooms >= barracks * 2
## 2. determinism (same seed -> same spawns / cover count)
## 3. spawn spacing >= 0.9m, spawn & insertion on navmesh (<= 0.6m)
## 4. reachability: insertion -> every gate and every room entry point (end point within 1.0m)
## 5. tower spawn height + reachable from inside the camp
## 6. no tree/rock inside the clear zone
## 7. perf smoke: l3, full units, 600 live physics frames
## 8. (P1a.3) insertions are >= vision_max * vision_mult + 6 m from every gate/tower/patrol spawn
## 9. (P1a.3) per preset: SWAT held at insertion, enemies released for 5 s -> no enemy gains intel on SWAT

const PRESETS := [
	"res://data/scenarios/l1_outpost.tres",
	"res://data/scenarios/l2_camp.tres",
	"res://data/scenarios/l3_garrison.tres",
	"res://data/scenarios/l4_fortress.tres",
]
const SEEDS := [11, 222, 3333]

var _fails := 0
var _checks := 0
var _camp: EnemyCamp = null


func _init() -> void:
	call_deferred("_run")


func _ok(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		print("  FAIL: ", msg)


func _frames(n: int) -> void:
	for _i in n:
		await physics_frame


func _build(preset: String, seed_value: int) -> CampConfig:
	var cfg := (load(preset) as CampConfig).clone()
	cfg.seed = seed_value
	var t0 := Time.get_ticks_msec()
	await _camp.build_camp(cfg)
	print("    build %s seed %d: %d ms, cover %d, rooms %d, spawns %d" % [cfg.preset_name, seed_value, Time.get_ticks_msec() - t0, _camp.get_cover_points().size(), _camp.get_rooms().size(), _camp.get_enemy_spawns().size()])
	await _frames(3)
	return cfg


func _path_end_dist(map: RID, from: Vector3, to: Vector3) -> float:
	var path := NavigationServer3D.map_get_path(map, from, to, true)
	if path.is_empty():
		return INF
	return path[path.size() - 1].distance_to(to)


func _spawn_signature(camp: EnemyCamp) -> String:
	var parts: PackedStringArray = []
	for sp in camp.get_enemy_spawns():
		var p: Vector3 = sp["pos"]
		parts.append("%s:%d:%s:%.2f,%.2f,%.2f" % [sp["group"], int(sp["group_id"]), sp["profile"], snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)])
	return "|".join(parts)


func _run() -> void:
	_camp = EnemyCamp.new()
	root.add_child(_camp)

	for preset in PRESETS:
		for sd in SEEDS:
			var cfg: CampConfig = await _build(preset, sd)
			var tag := "[%s/%d] " % [cfg.preset_name, sd]
			var map := _camp.get_navigation_map()
			var spawns := _camp.get_enemy_spawns()

			# 1
			_ok(spawns.size() == cfg.enemy_count, tag + "spawn total %d != enemy_count %d" % [spawns.size(), cfg.enemy_count])
			_ok(_camp.get_swat_insertions().size() >= 1, tag + "no insertions")
			_ok(_camp.get_rooms().size() >= cfg.barrack_count * 2, tag + "rooms %d < %d" % [_camp.get_rooms().size(), cfg.barrack_count * 2])
			_ok(_camp.get_cover_points().size() > 20, tag + "too few cover points: %d" % _camp.get_cover_points().size())
			_ok(NavigationServer3D.map_get_iteration_id(map) > 0, tag + "navmap never synced")

			# 3
			var min_d := INF
			for i in spawns.size():
				for j in range(i + 1, spawns.size()):
					min_d = minf(min_d, (spawns[i]["pos"] as Vector3).distance_to(spawns[j]["pos"] as Vector3))
			_ok(min_d >= 0.9 - 0.001, tag + "min spawn distance %.3f < 0.9" % min_d)
			var worst_nav := 0.0
			for sp in spawns:
				var p: Vector3 = sp["pos"]
				worst_nav = maxf(worst_nav, NavigationServer3D.map_get_closest_point(map, p).distance_to(p))
			for ins in _camp.get_swat_insertions():
				var p2: Vector3 = ins["pos"]
				worst_nav = maxf(worst_nav, NavigationServer3D.map_get_closest_point(map, p2).distance_to(p2))
			_ok(worst_nav <= 0.6, tag + "spawn/insertion %.2f m from navmesh" % worst_nav)

			# 4
			var targets: Array[Vector3] = []
			for g in _camp.get_gates():
				targets.append(g["pos"] as Vector3)
			for rv in _camp.get_rooms():
				for ep in rv.entry_points:
					targets.append(ep)
			var worst_reach := 0.0
			var unreachable := 0
			for ins in _camp.get_swat_insertions():
				for t in targets:
					var d := _path_end_dist(map, ins["pos"] as Vector3, t)
					worst_reach = maxf(worst_reach, d)
					if d > 1.0:
						unreachable += 1
						if unreachable <= 3:
							print("    unreachable from %s -> %s (end dist %.2f)" % [ins["name"], t, d])
			_ok(unreachable == 0, tag + "%d unreachable targets (worst %.2f)" % [unreachable, worst_reach])

			# 5
			var tops := _camp.get_tower_tops()
			var tower_spawns := 0
			var cc := cfg.camp_center
			for sp in spawns:
				if sp["group"] == "tower":
					tower_spawns += 1
					var tp: Vector3 = sp["pos"]
					_ok(tp.y >= cfg.tower_height - 0.5, tag + "tower spawn y %.2f too low" % tp.y)
					var d2 := _path_end_dist(map, Vector3(cc.x, 0.0, cc.z), tp)
					_ok(d2 <= 1.0, tag + "tower spawn unreachable from camp center (%.2f)" % d2)
			_ok(tower_spawns == mini(cfg.tower_count, tops.size()) or tower_spawns > 0 or cfg.tower_count == 0, tag + "tower spawn count %d" % tower_spawns)

			# 6
			var clear_rect := Rect2(cc.x - cfg.camp_size.x * 0.5, cc.z - cfg.camp_size.y * 0.5, cfg.camp_size.x, cfg.camp_size.y).grow(cfg.clear_zone)
			var violations := 0
			var counted := 0
			for it in _camp.get_scatter_items():
				if it["kind"] == "tree" or it["kind"] == "rock" or it["kind"] == "bush":
					counted += 1
					var ip: Vector3 = it["pos"]
					if clear_rect.has_point(Vector2(ip.x, ip.z)):
						violations += 1
			_ok(violations == 0, tag + "%d scatter items inside clear zone" % violations)
			_ok(counted > 0, tag + "no vegetation/rocks generated")

			# 8 insertion safety distance
			var need := _camp.insertion_min_distance()
			var worst_gap := INF
			for ins in _camp.get_swat_insertions():
				var ip3: Vector3 = ins["pos"]
				for sp in spawns:
					if sp["group"] == "gate" or sp["group"] == "tower" or sp["group"] == "patrol":
						var sp_pos: Vector3 = sp["pos"]
						worst_gap = minf(worst_gap, Vector2(ip3.x, ip3.z).distance_to(Vector2(sp_pos.x, sp_pos.z)))
			_ok(worst_gap >= need, tag + "insertion only %.1f m from nearest outer spawn (need %.1f)" % [worst_gap, need])

			# misc sanity
			_ok(_camp.get_overwatch_points().size() >= 1, tag + "no overwatch points")
			var opath := _path_end_dist(map, (_camp.get_swat_insertions()[0]["pos"] as Vector3), _camp.get_overwatch_points()[0] if _camp.get_overwatch_points().size() > 0 else Vector3.ZERO)
			_ok(opath <= 1.0, tag + "overwatch point unreachable (%.2f)" % opath)

	# 2 determinism
	print("  determinism ...")
	var l3 := "res://data/scenarios/l3_garrison.tres"
	await _build(l3, 777)
	var sig_a := _spawn_signature(_camp)
	var cover_a := _camp.get_cover_points().size()
	var rooms_a := _camp.get_rooms().size()
	await _build(l3, 778)
	var sig_other := _spawn_signature(_camp)
	await _build(l3, 777)
	_ok(sig_a == _spawn_signature(_camp), "determinism: spawn list differs for same seed")
	_ok(cover_a == _camp.get_cover_points().size(), "determinism: cover count differs (%d vs %d)" % [cover_a, _camp.get_cover_points().size()])
	_ok(rooms_a == _camp.get_rooms().size(), "determinism: room count differs")
	_ok(sig_a != sig_other, "different seed produced identical spawns")

	# 9 exposure test
	print("  initial exposure (5 s live, SWAT held) ...")
	_camp.queue_free()
	_camp = null
	await _frames(2)
	await _exposure_test()

	# 7 perf smoke
	print("  perf smoke ...")
	await _perf()

	print("")
	print("RESULT: %d checks, %d failed" % [_checks, _fails])
	print("TEST_CAMP: %s" % ("PASS" if _fails == 0 else "FAIL"))
	quit(0 if _fails == 0 else 1)


func _exposure_test() -> void:
	var packed := load("res://scenes/camp_raid.tscn") as PackedScene
	var scene := packed.instantiate()
	root.add_child(scene)
	var mgr := scene.get_node("RaidManager") as RaidManager
	var guard := 0
	while not mgr.is_built and guard < 600:
		await physics_frame
		guard += 1
	for i in PRESETS.size():
		mgr.load_preset(i)
		await physics_frame
		guard = 0
		while not mgr.is_built and guard < 600:
			await physics_frame
			guard += 1
		await _frames(3)
		mgr.spawn_units(true)
		await _frames(3)
		var units: Node = scene.get_node("Units")
		for n in units.get_children():
			if n is SquadBot and (n as SquadBot).team == 1:
				(n as SquadBot).set_ready_hold(false)
		mgr.is_live = true
		var exposed := 0
		var worst_name := ""
		for _k in 300:
			await physics_frame
			for n in units.get_children():
				if n is SquadBot and (n as SquadBot).team == 1 and (n as SquadBot)._has_intel:
					exposed += 1
					worst_name = (n as SquadBot).bot_name
		_ok(exposed == 0, "[%s] exposure: enemy intel on SWAT during first 5 s (%d samples, e.g. %s)" % [mgr.get_active_config().preset_name, exposed, worst_name])
		print("    %s: exposed samples %d" % [mgr.get_active_config().preset_name, exposed])
	scene.queue_free()
	await _frames(2)


func _perf() -> void:
	var packed := load("res://scenes/camp_raid.tscn") as PackedScene
	var scene := packed.instantiate()
	root.add_child(scene)
	var mgr := scene.get_node("RaidManager") as RaidManager
	var guard := 0
	while not mgr.is_built and guard < 600:
		await physics_frame
		guard += 1
	_ok(mgr.is_built, "perf: RaidManager did not build camp")
	if not mgr.is_built:
		return
	mgr.spawn_units(true)
	await _frames(5)
	_ok(mgr.get_unit_count(1) == mgr.get_active_config().enemy_count, "perf: enemy units %d != %d" % [mgr.get_unit_count(1), mgr.get_active_config().enemy_count])
	_ok(mgr.get_unit_count(0) == mgr.get_active_config().swat_count, "perf: swat units %d != %d" % [mgr.get_unit_count(0), mgr.get_active_config().swat_count])
	mgr.start_live()
	var frames := 600
	var phys_ms_sum := 0.0
	var wall_t0 := Time.get_ticks_usec()
	for _i in frames:
		await physics_frame
		phys_ms_sum += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	var wall_ms := float(Time.get_ticks_usec() - wall_t0) / 1000.0
	print("  PERF: l3 live %d physics frames, units %d+%d, avg physics process %.2f ms/frame, wall %.1f ms/frame" % [
		frames, mgr.get_unit_count(0), mgr.get_unit_count(1), phys_ms_sum / float(frames), wall_ms / float(frames)])
	print("  PERF: alive after live test: SWAT %d, enemy %d" % [mgr.get_alive(0), mgr.get_alive(1)])
	# preview / rebuild path
	mgr.load_preset(0)
	guard = 0
	while not mgr.is_built and guard < 600:
		await physics_frame
		guard += 1
	_ok(mgr.is_built and mgr.get_unit_count(1) == 0, "perf: preset switch should rebuild and clear units")
	mgr.toggle_overlay()
	mgr.toggle_roofs()
	scene.queue_free()
