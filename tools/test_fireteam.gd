extends SceneTree
## Phase 3 (Fireteam) tests. Windowed (preferred) or headless; exits 0 on pass.
##   Godot --path . -s res://tools/test_fireteam.gd
## 1. Formation (pure)                      4. Scene: simulated contact -> BOUNDING, role swaps, back to TRAVEL
## 2. Pair split 4/3/2/1 (+ dead member)    5. Focus fire order (and unchanged score without a fireteam)
## 3. Scene l2: travel in formation 20 s    6. Regression: fireteam == null keeps the 5v5 search AI
## Long simulations run in the real scene with Engine.time_scale = SPEED; durations are game seconds
## (game time = physics frames x SPEED / physics_ticks_per_second, the raid runs at 30 Hz).

const SPEED := 2.0

var _fails := 0
var _checks := 0
var _scene: Node = null
var _mgr: RaidManager = null
var _units: Node = null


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


func _seconds(s: float) -> void:
	await _frames(int(round(s * float(Engine.physics_ticks_per_second) / Engine.time_scale)))


func _gdt() -> float:
	return Engine.time_scale / float(Engine.physics_ticks_per_second)


func _run() -> void:
	RaidManager.use_commander = false
	print("== 1. Formation (pure)")
	_test_formation()
	_scene = (load("res://scenes/camp_raid.tscn") as PackedScene).instantiate()
	root.add_child(_scene)
	_mgr = _scene.get_node("RaidManager") as RaidManager
	_units = _scene.get_node("Units")
	await _wait_built()
	_ok(_mgr.is_built, "camp never built")
	await _frames(3)
	print("== 2. Pair split")
	await _test_pairs()
	Engine.time_scale = SPEED
	print("== 3. Travel in formation (l2, 20 s)")
	await _test_travel()
	print("== 4. Contact -> bounding overwatch")
	await _test_contact()
	print("== 5. Focus fire")
	await _test_focus()
	print("== 6. Regression (no fireteam)")
	await _test_regression()
	Engine.time_scale = 1.0
	print("")
	print("RESULT: %d checks, %d failed" % [_checks, _fails])
	print("TEST_FIRETEAM: %s" % ("PASS" if _fails == 0 else "FAIL"))
	quit(0 if _fails == 0 else 1)


func _wait_built() -> void:
	var guard := 0
	while not _mgr.is_built and guard < 900:
		await physics_frame
		guard += 1


func _enemies() -> Array:
	var out: Array = []
	for n in _units.get_children():
		if n is SquadBot and (n as SquadBot).team == 1:
			out.append(n)
	return out


func _swats() -> Array:
	var out: Array = []
	for n in _units.get_children():
		if n is SquadBot and (n as SquadBot).team == 0:
			out.append(n)
	return out


## l2 preset, fresh units. SWAT released with a short vision (6 m) and enemies held with vision 1 m: nobody sees anybody, so
## any contact in a test is simulated by the test itself.
func _fresh_quiet(seed_value: int, preset := 1) -> void:
	_mgr.load_preset(preset)
	await physics_frame
	await _wait_built()
	await _frames(2)
	seed(seed_value)
	_mgr.spawn_units(true)
	for e in _enemies():
		(e as SquadBot).vision_range = 1.0
	for s in _swats():
		(s as SquadBot).vision_range = 6.0
	await _frames(3)
	for s in _swats():
		var sb := s as SquadBot
		sb._has_intel = false # a perception pass before the vision change must not leave intel behind
		sb._target_enemy = null
		sb._has_visual_los = false
		sb._intel_age = 99.0
		sb.set_ready_hold(false)
	_mgr.is_live = true
	if _mgr.garrison != null:
		_mgr.garrison.mark_live()


# =================================================================================================
# 1
# =================================================================================================
func _test_formation() -> void:
	var lp := Vector3(10.0, 0.0, -5.0)
	var heads: Array[Vector3] = [Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0.6, 0.0, 0.8), Vector3(-1, 0, 1)]
	var spacing := 3.0
	for type in [Formation.Type.WEDGE, Formation.Type.FILE, Formation.Type.LINE, Formation.Type.STACK_LEFT, Formation.Type.STACK_RIGHT]:
		var tname := Formation.type_name(type)
		for h in heads:
			var hn := Formation.flat_heading(h)
			var right := hn.cross(Vector3.UP)
			for n in range(1, 7):
				var slots := Formation.get_slots(type, lp, h, n, spacing)
				_ok(slots.size() == n, "%s n=%d: got %d slots" % [tname, n, slots.size()])
				if slots.is_empty():
					continue
				_ok(slots[0].is_equal_approx(lp), "%s n=%d: slot 0 is not the leader" % [tname, n])
				var min_gap := 0.9 * spacing
				if type == Formation.Type.STACK_LEFT or type == Formation.Type.STACK_RIGHT:
					min_gap = 0.85
				for i in slots.size():
					_ok(is_finite(slots[i].x) and is_finite(slots[i].z), "%s n=%d: NaN slot %d" % [tname, n, i])
					for j in range(i + 1, slots.size()):
						_ok(slots[i].distance_to(slots[j]) >= min_gap, "%s n=%d: slots %d/%d only %.2f m apart (min %.2f)" % [tname, n, i, j, slots[i].distance_to(slots[j]), min_gap])
					if i == 0:
						continue
					var off := slots[i] - lp
					match type:
						Formation.Type.WEDGE, Formation.Type.FILE:
							_ok(off.dot(hn) < 0.0, "%s n=%d: slot %d is not behind the leader" % [tname, n, i])
						Formation.Type.LINE:
							_ok(absf(off.dot(hn)) < 0.2 * spacing, "%s n=%d: slot %d is not abreast (%.2f)" % [tname, n, i, off.dot(hn)])
						Formation.Type.STACK_LEFT:
							_ok(off.dot(right) < 0.0, "STACK_LEFT n=%d: slot %d not on the left" % [n, i])
						Formation.Type.STACK_RIGHT:
							_ok(off.dot(right) > 0.0, "STACK_RIGHT n=%d: slot %d not on the right" % [n, i])
	# zero heading must not give NaN (falls back to -Z)
	for type in [Formation.Type.WEDGE, Formation.Type.FILE, Formation.Type.LINE, Formation.Type.STACK_LEFT, Formation.Type.STACK_RIGHT]:
		var z := Formation.get_slots(type, lp, Vector3.ZERO, 4, spacing)
		var ok := z.size() == 4
		for p in z:
			ok = ok and is_finite(p.x) and is_finite(p.y) and is_finite(p.z)
		_ok(ok, "%s with zero heading gives NaN / wrong size" % Formation.type_name(type))
		var up_only := Formation.get_slots(type, lp, Vector3(0, 5, 0), 3, spacing)
		_ok(up_only.size() == 3 and is_finite(up_only[1].x), "%s with vertical heading" % Formation.type_name(type))
	var f0 := Formation.get_slots(Formation.Type.FILE, lp, Vector3.ZERO, 3, spacing)
	_ok(f0[1].is_equal_approx(lp + Vector3(0, 0, spacing)), "zero heading means -Z: FILE slot 1 should be +Z behind, got %s" % str(f0[1]))
	_ok(Formation.get_slots(Formation.Type.WEDGE, lp, Vector3(0, 0, -1), 0, spacing).is_empty(), "n=0 gives no slots")


# =================================================================================================
# 2
# =================================================================================================
func _test_pairs() -> void:
	var t := FireteamLeader.split_indices(4)
	_ok(t[0] == [0, 1] and t[1] == [2, 3], "split 4 = %s" % str(t))
	t = FireteamLeader.split_indices(3)
	_ok(t[0] == [0, 1] and t[1] == [2], "split 3 = %s" % str(t))
	t = FireteamLeader.split_indices(2)
	_ok(t[0] == [0] and t[1] == [1], "split 2 = %s" % str(t))
	t = FireteamLeader.split_indices(1)
	_ok(t[0] == [0] and t[1] == [], "split 1 = %s" % str(t))
	_mgr.spawn_units(true)
	await _frames(3)
	_ok(_mgr.fireteams.size() == 2, "RaidManager made %d fireteams, want 2" % _mgr.fireteams.size())
	if _mgr.fireteams.size() < 2:
		return
	var ft := _mgr.fireteams[0]
	var m := ft.members
	_ok(m.size() == 4 and ft.name == "Red", "Red has %d members" % m.size())
	_ok(m[0].bot_name.begins_with("S1-") and _mgr.fireteams[1].members[0].bot_name.begins_with("S2-") and _mgr.fireteams[1].name == "Blue", "team naming / membership")
	var pr := ft.compute_pairs()
	_ok(pr[0] == [m[0], m[1]] and pr[1] == [m[2], m[3]], "4 alive: A = 0,1  B = 2,3")
	m[1].state = SquadBot.State.DEAD
	pr = ft.compute_pairs()
	_ok(pr[0] == [m[0], m[2]] and pr[1] == [m[3]], "3 alive (one died): re-split A = 0,2  B = 3 (got %d / %d)" % [pr[0].size(), pr[1].size()])
	m[2].state = SquadBot.State.DEAD
	pr = ft.compute_pairs()
	_ok(pr[0] == [m[0]] and pr[1] == [m[3]], "2 alive: A = 0  B = 3")
	m[3].state = SquadBot.State.DEAD
	pr = ft.compute_pairs()
	_ok(pr[0] == [m[0]] and pr[1] == [], "1 alive: single, no pair B")
	m[0].state = SquadBot.State.DEAD
	pr = ft.compute_pairs()
	_ok(pr[0] == [] and pr[1] == [], "0 alive: nothing")
	# a leader whose members all died keeps ticking without errors
	ft.tick(0.25)
	_ok(ft.alive_members().is_empty(), "alive_members after wipe")


# =================================================================================================
# 3
# =================================================================================================
func _test_travel() -> void:
	await _fresh_quiet(4242)
	_ok(_mgr.fireteams.size() == 2, "fireteams made")
	await _seconds(20.0)
	for ft in _mgr.fireteams:
		var st := ft.get_stats()
		var alive := ft.alive_members()
		print("    %s: mode %s, progress %.1f m, slot err avg %.2f m, max spread %.1f m (limit %.1f), formation %s, route %d wp, idx %d, bots %d" % [
			ft.name, FireteamLeader.Mode.keys()[ft.mode], float(st["progress_m"]), float(st["avg_slot_err"]), float(st["max_spread"]),
			4.0 * ft.spacing, Formation.type_name(ft.formation_type), ft.route.size(), ft.route_idx, alive.size()])
		var who := ""
		for k in alive.size():
			who += " %s(%.0f,%.0f)->%s" % [alive[k].bot_name, alive[k].global_position.x, alive[k].global_position.z, SquadBot.TaskKind.keys()[alive[k].task_kind]]
		print("      members:" + who)
		_ok(alive.size() == ft.members.size(), "%s lost members during a quiet travel" % ft.name)
		_ok(float(st["progress_m"]) >= 15.0, "%s advanced only %.1f m in 20 s" % [ft.name, float(st["progress_m"])])
		_ok(float(st["avg_slot_err"]) <= 3.0, "%s average slot error %.2f m > 3" % [ft.name, float(st["avg_slot_err"])])
		_ok(float(st["max_spread"]) <= 4.0 * ft.spacing, "%s max spread %.1f m > %.1f" % [ft.name, float(st["max_spread"]), 4.0 * ft.spacing])
		_ok(ft.mode == FireteamLeader.Mode.TRAVEL, "%s mode is %s, want TRAVEL" % [ft.name, FireteamLeader.Mode.keys()[ft.mode]])
		_ok(float(st["tick_ms_max"]) < 5.0, "%s leader tick took %.2f ms" % [ft.name, float(st["tick_ms_max"])])
		for b in alive:
			_ok(b.fireteam == ft, "%s: fireteam not set on %s" % [ft.name, b.bot_name])
	for e in _enemies():
		_ok((e as SquadBot).fireteam == null, "enemy %s has a fireteam" % (e as SquadBot).bot_name)


# =================================================================================================
# 4
# =================================================================================================
func _test_contact() -> void:
	await _fresh_quiet(777)
	var ft := _mgr.fireteams[0]
	var blue := _mgr.fireteams[1]
	# a real enemy far ahead on Red's route is the "shooter"
	var goal := ft.route[ft.route.size() - 1]
	var shooter: SquadBot = null
	var best := INF
	for e in _enemies():
		var d := (e as SquadBot).global_position.distance_to(goal)
		if d < best:
			best = d
			shooter = e as SquadBot
	_ok(shooter != null, "no enemy found")
	await _seconds(3.0) # settle in TRAVEL
	_ok(ft.mode == FireteamLeader.Mode.TRAVEL, "before contact: %s" % FireteamLeader.Mode.keys()[ft.mode])
	var p0 := ft.get_stats()["progress_m"] as float
	var gdt := _gdt()
	var t := 0.0
	var t_bounding := -1.0
	var next_refresh := 0.0
	var both_bound := 0
	var samples := 0
	var total := 25.0
	var frames := int(total / gdt)
	for i in frames:
		if t >= next_refresh:
			next_refresh = t + 0.5
			for b in ft.alive_members():
				b.on_incoming_fire(shooter)
		await physics_frame
		t = float(i + 1) * gdt
		if t_bounding < 0.0 and ft.mode == FireteamLeader.Mode.BOUNDING:
			t_bounding = t
		if ft.mode == FireteamLeader.Mode.BOUNDING:
			var pr := ft.compute_pairs()
			var a_bound := false
			var b_bound := false
			for b in pr[0]:
				a_bound = a_bound or (b as SquadBot).task_kind == SquadBot.TaskKind.BOUND
			for b in pr[1]:
				b_bound = b_bound or (b as SquadBot).task_kind == SquadBot.TaskKind.BOUND
			samples += 1
			if a_bound and b_bound:
				both_bound += 1
	var st := ft.get_stats()
	print("    Red: BOUNDING after %.2f s, swaps %d, progress +%.1f m, contact time %.0f s, both-pairs-BOUND samples %d/%d, alive %d, tick max %.2f ms" % [
		t_bounding, int(st["swaps"]), float(st["progress_m"]) - p0, float(st["contact_time"]), both_bound, samples, ft.alive_members().size(), float(st["tick_ms_max"])])
	_ok(t_bounding >= 0.0 and t_bounding <= 0.5 + 2.0 * gdt, "BOUNDING reached after %.2f s (want <= 0.5)" % t_bounding)
	_ok(int(st["swaps"]) >= 2, "only %d role swaps in 25 s" % int(st["swaps"]))
	_ok(both_bound == 0 and samples > 10, "both pairs BOUND at the same time in %d of %d samples" % [both_bound, samples])
	_ok(float(st["progress_m"]) - p0 >= 5.0, "bounding advanced only %.1f m" % (float(st["progress_m"]) - p0))
	print("    Blue (not poked by the test): %s" % FireteamLeader.Mode.keys()[blue.mode])
	# drop the intel (and move the held enemies out of sight, the squad has bounded up to the gate by now): back to TRAVEL
	var k := 0
	for e in _enemies():
		(e as SquadBot).global_position = Vector3(300.0 + float(k), 0.0, 300.0)
		k += 1
	for b in ft.alive_members():
		b._has_intel = false
		b._target_enemy = null
		b._intel_age = 99.0
	await _seconds(8.0)
	_ok(ft.mode == FireteamLeader.Mode.TRAVEL, "after the contact ended Red is %s, want TRAVEL" % FireteamLeader.Mode.keys()[ft.mode])
	for b in ft.alive_members():
		_ok(b.task_kind == SquadBot.TaskKind.MOVE_TO or b.task_kind == SquadBot.TaskKind.FOLLOW_SLOT, "%s task %s after returning to TRAVEL" % [b.bot_name, SquadBot.TaskKind.keys()[b.task_kind]])


# =================================================================================================
# 5
# =================================================================================================
func _test_focus() -> void:
	await _fresh_quiet(31337)
	var s: SquadBot = null
	for b in _swats():
		if (b as SquadBot).role == SquadBot.Role.RIFLEMAN and (b as SquadBot).bot_name.begins_with("S1-"):
			s = b as SquadBot
			break
	_ok(s != null, "no SWAT rifleman")
	var mate: SquadBot = null
	for b in _swats():
		if b != s:
			mate = b as SquadBot
			break
	var en := _enemies()
	_ok(en.size() >= 4, "need 4 enemies")
	var spots: Array[Vector3] = []
	for k in 4:
		var a := TAU * float(k) / 4.0
		spots.append(NavigationServer3D.map_get_closest_point(_mgr.get_camp().get_navigation_map(), s.global_position + Vector3(cos(a), 0.0, sin(a)) * 20.0))
	var foes := {}
	var kinds := ["targeting", "officer", "support", "plain"]
	for k in 4:
		var e := en[k] as SquadBot
		e.global_position = spots[k]
		e.is_in_cover = false
		e.state = SquadBot.State.SEEK_COVER
		e.disarmed = false
		e.suppression = 0.0
		e.bandaging = false
		e.role = SquadBot.Role.RIFLEMAN
		e.set_meta("profile", "guard")
		e._target_enemy = null
		e._has_visual_los = false
		foes[kinds[k]] = e
	(foes["officer"] as SquadBot).set_meta("profile", "officer")
	(foes["support"] as SquadBot).role = SquadBot.Role.SUPPORT
	(foes["targeting"] as SquadBot)._target_enemy = mate
	(foes["targeting"] as SquadBot)._has_visual_los = true
	s._press_valid = true # no ally pressure lists: the base score then only depends on the enemy state
	s._press_all = PackedVector3Array()
	s._press_injured = PackedVector3Array()
	var coord := _mgr.get_coordinator(0)
	coord._focus_target = null
	coord._focus_ttl = 0.0
	var dist := 20.0
	_ok(s.fireteam != null, "SWAT has no fireteam")
	var sc := {}
	for k in kinds:
		sc[k] = s._score_visible_enemy(foes[k] as SquadBot, dist)
	print("    with fireteam: targeting %.1f  officer %.1f  support %.1f  plain %.1f" % [sc["targeting"], sc["officer"], sc["support"], sc["plain"]])
	_ok(sc["targeting"] > sc["officer"] and sc["officer"] > sc["support"] and sc["support"] > sc["plain"], "focus order a > b > c > d violated")
	_ok(is_equal_approx(sc["targeting"] - sc["plain"], SquadBot.FOCUS_TARGETING_ALLY), "targeting bonus %.1f" % (sc["targeting"] - sc["plain"]))
	_ok(is_equal_approx(sc["officer"] - sc["plain"], SquadBot.FOCUS_OFFICER), "officer bonus %.1f" % (sc["officer"] - sc["plain"]))
	_ok(is_equal_approx(sc["support"] - sc["plain"], SquadBot.FOCUS_SUPPORT_MG), "support bonus %.1f" % (sc["support"] - sc["plain"]))
	# an enemy that targets a mate but has no line of sight to him gets no bonus
	(foes["targeting"] as SquadBot)._has_visual_los = false
	_ok(is_equal_approx(s._score_visible_enemy(foes["targeting"] as SquadBot, dist), sc["plain"]), "targeting bonus without LOS")
	(foes["targeting"] as SquadBot)._has_visual_los = true
	# no fireteam: every score equals the plain (pre-Phase-3) score
	var saved := s.fireteam
	s.fireteam = null
	var ok_same := true
	for k in kinds:
		var v := s._score_visible_enemy(foes[k] as SquadBot, dist)
		ok_same = ok_same and is_equal_approx(v, sc["plain"])
	_ok(ok_same, "without a fireteam the score must not change by role / profile / targeting")
	s.fireteam = saved


# =================================================================================================
# 6
# =================================================================================================
func _test_regression() -> void:
	RaidManager.use_fireteams = false
	await _fresh_quiet(99)
	_ok(_mgr.fireteams.is_empty(), "use_fireteams = false still made fireteams")
	await _seconds(6.0)
	for b in _swats():
		var bot := b as SquadBot
		_ok(bot.fireteam == null and bot.task_kind == SquadBot.TaskKind.NONE, "%s has fireteam/task although fireteams are off" % bot.bot_name)
		_ok(bot.get_current_cover() != null or bot._has_search_target, "%s did not run the search AI (no cover, no search target)" % bot.bot_name)
	RaidManager.use_fireteams = true
	# a SWAT with a fireteam but no task also falls back to the search AI
	await _fresh_quiet(100)
	var bot2 := _swats()[0] as SquadBot
	_ok(bot2.fireteam != null, "fireteam on again")
	_mgr.fireteams.clear() # stop the leaders
	bot2.clear_task()
	bot2._current_cover = null
	bot2._has_search_target = false
	bot2._rethink_timer = 0.0
	await _seconds(1.5)
	_ok(bot2.get_current_cover() != null or bot2._has_search_target, "fireteam bot with task NONE did not fall back to the search AI")
