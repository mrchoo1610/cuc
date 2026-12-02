extends SceneTree
## Phase 2 (Garrison) tests. Windowed (preferred) or headless; exits 0 on pass.
##   Godot --path . -s res://tools/test_garrison.gd
## 1. EnemyMorale (pure)                    5. SD shot outside noise radius -> no level change
## 2. CampGarrison transitions (fake tick)  6. Patrol missing (+ body seen first variant)
## 3. Scene: calm 20 s (no wandering)       7. Surrender (+ 90 % neutralised win)
## 4. Scene: loud shot (ALERT, wake, QRF)   8. Regression: garrison == null keeps the 5v5 search AI
## Long simulations run in the real scene with Engine.time_scale = SPEED (2); durations are converted to game seconds
## (physics delta is scaled by time_scale, so game time = physics frames x SPEED / physics_ticks_per_second).

const SPEED := 2.0 # Engine.time_scale: physics delta = SPEED / physics_ticks_per_second s per physics frame

var _fails := 0
var _checks := 0
var _scene: Node = null
var _mgr: RaidManager = null
var _units: Node = null


class Stub:
	extends Node3D
	var alive := true
	var bot_name := "STUB"

	func is_combatant() -> bool:
		return alive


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


## Waits `s` game seconds (physics frames x delta, delta = Engine.time_scale / physics_ticks_per_second).
func _seconds(s: float) -> void:
	await _frames(int(round(s * float(Engine.physics_ticks_per_second) / Engine.time_scale)))


func _run() -> void:
	print("== 1. EnemyMorale")
	_test_morale()
	print("== 2. CampGarrison transitions")
	await _test_transitions()
	_scene = (load("res://scenes/camp_raid.tscn") as PackedScene).instantiate()
	root.add_child(_scene)
	_mgr = _scene.get_node("RaidManager") as RaidManager
	_units = _scene.get_node("Units")
	var guard := 0
	while not _mgr.is_built and guard < 900:
		await physics_frame
		guard += 1
	_ok(_mgr.is_built, "camp never built")
	await _frames(3)
	Engine.time_scale = SPEED
	print("== 3. calm 20 s")
	await _test_calm()
	print("== 4. loud gunshot")
	await _test_loud()
	print("== 5. suppressed gunshot")
	await _test_sd()
	print("== 6. patrol missing")
	await _test_patrol_missing()
	print("== 6b. body seen first")
	await _test_body_seen()
	print("== 6c. radio net (no camp-wide intel)")
	await _test_radio_net()
	print("== 6d. blind fire")
	await _test_blind_fire()
	print("== 7. surrender")
	await _test_surrender()
	print("== 8. regression (no garrison)")
	await _test_regression()
	Engine.time_scale = 1.0
	print("")
	print("RESULT: %d checks, %d failed" % [_checks, _fails])
	print("TEST_GARRISON: %s" % ("PASS" if _fails == 0 else "FAIL"))
	quit(0 if _fails == 0 else 1)


# =================================================================================================
# 1
# =================================================================================================
func _test_morale() -> void:
	var m := EnemyMorale.new("conscript")
	_ok(is_equal_approx(m.value, 40.0), "conscript base 40, got %.1f" % m.value)
	m.on_event("ally_died_near")
	m.on_event("ally_died_near")
	_ok(is_equal_approx(m.value, 10.0), "2x ally_died_near -> 10, got %.1f" % m.value)
	_ok(m.state(INF) == EnemyMorale.State.ROUT, "value 10 should ROUT")
	m.on_event("wounded")
	_ok(is_equal_approx(m.value, 0.0), "wounded -> 0 (clamped), got %.1f" % m.value)
	_ok(m.state(10.0) == EnemyMorale.State.ROUT, "SURRENDER needs enemy <= 6 m (10 m must stay ROUT)")
	_ok(m.state(6.0) == EnemyMorale.State.SURRENDER, "value 0 with enemy at 6 m must SURRENDER")
	_ok(m.state(6.5) == EnemyMorale.State.ROUT, "enemy at 6.5 m must not SURRENDER")
	# clamp
	var c := EnemyMorale.new("veteran")
	for _i in 10:
		c.on_event("camp_combat")
	_ok(c.value >= 0.0 and c.value <= 100.0, "morale clamp 0..100")
	var lo := EnemyMorale.new("conscript")
	for _i in 10:
		lo.on_event("officer_died")
	_ok(is_equal_approx(lo.value, 0.0), "morale floor 0, got %.1f" % lo.value)
	var hi := EnemyMorale.new("guard")
	for _i in 100:
		hi.tick(1.0, {"suppression": 0.0, "near_officer": true, "allies_near": 5, "enemies_visible": 0})
	_ok(hi.value <= 100.0 and is_equal_approx(hi.value, hi.base), "regen at full morale stays at base, got %.1f" % hi.value)
	# near officer for 10 s from 10: rises but never above base
	var o := EnemyMorale.new("conscript")
	o.on_event("ally_died_near")
	o.on_event("ally_died_near")
	var before := o.value
	for _i in 100:
		o.tick(0.1, {"suppression": 0.0, "near_officer": true, "allies_near": 0, "enemies_visible": 3})
	_ok(o.value > before, "near_officer for 10 s should raise morale (%.1f -> %.1f)" % [before, o.value])
	_ok(o.value <= o.base + 0.001, "near_officer must not exceed base (%.1f > %.1f)" % [o.value, o.base])
	for _i in 300:
		o.tick(0.1, {"suppression": 0.0, "near_officer": true, "allies_near": 0, "enemies_visible": 3})
	_ok(is_equal_approx(o.value, o.base), "long near_officer caps at base, got %.1f" % o.value)
	# suppression drain
	var s := EnemyMorale.new("veteran")
	s.tick(2.0, {"suppression": 0.8, "near_officer": false, "allies_near": 0, "enemies_visible": 2})
	_ok(is_equal_approx(s.value, 85.0 - 12.0), "suppression >= 0.6 drains 6/s, got %.1f" % s.value)
	# hysteresis: ROUT -> rally needs 35
	var h := EnemyMorale.new("conscript")
	h.value = 20.0
	_ok(h.state(INF) == EnemyMorale.State.ROUT and h.routing, "20 -> ROUT")
	h.value = 30.0
	_ok(h.state(INF) == EnemyMorale.State.ROUT, "30 while routing stays ROUT (hysteresis)")
	h.value = 34.9
	_ok(h.state(INF) == EnemyMorale.State.ROUT, "34.9 stays ROUT")
	h.value = 35.0
	_ok(h.state(INF) != EnemyMorale.State.ROUT and not h.routing, "35 rallies")
	h.value = 30.0
	_ok(h.state(INF) == EnemyMorale.State.SHAKEN, "30 after rally is SHAKEN (not ROUT again)")
	h.value = 60.0
	_ok(h.state(INF) == EnemyMorale.State.STEADY, ">= 50 STEADY")


# =================================================================================================
# 2
# =================================================================================================
func _new_garrison() -> CampGarrison:
	var g := CampGarrison.new()
	g.auto_tick = false
	root.add_child(g)
	g.setup(null, [])
	return g


func _stub() -> Stub:
	var st := Stub.new()
	root.add_child(st)
	return st


func _tick_for(g: CampGarrison, secs: float, step := 0.1) -> void:
	var t := 0.0
	while t < secs - 0.0001:
		g.tick(step)
		t += step


func _test_transitions() -> void:
	var rep := _stub()
	var swat := _stub()
	# loud -> ALERT, SD -> SUSPICIOUS
	var g := _new_garrison()
	g.report_stimulus(CampGarrison.Stim.GUNSHOT_LOUD, Vector3(3, 0, 4), rep, swat)
	_ok(g.level == CampGarrison.Level.ALERT, "loud shot -> ALERT, got %s" % g.level_name())
	var g2 := _new_garrison()
	g2.report_stimulus(CampGarrison.Stim.GUNSHOT_SUPPRESSED, Vector3.ZERO, rep, swat)
	_ok(g2.level == CampGarrison.Level.SUSPICIOUS, "SD shot -> SUSPICIOUS")
	var g3 := _new_garrison()
	g3.report_stimulus(CampGarrison.Stim.NEAR_MISS, Vector3.ZERO, rep, swat)
	_ok(g3.level == CampGarrison.Level.SUSPICIOUS, "near miss -> SUSPICIOUS")
	var g4 := _new_garrison()
	g4.report_stimulus(CampGarrison.Stim.SAW_BODY, Vector3.ZERO, rep, swat)
	_ok(g4.level == CampGarrison.Level.SUSPICIOUS, "saw body -> SUSPICIOUS")
	var g5 := _new_garrison()
	g5.report_stimulus(CampGarrison.Stim.PATROL_MISSING, Vector3.ZERO, null, swat)
	_ok(g5.level == CampGarrison.Level.ALERT, "patrol missing -> ALERT")
	# a lower-grade stimulus never lowers the level
	g.report_stimulus(CampGarrison.Stim.GUNSHOT_SUPPRESSED, Vector3.ZERO, rep, swat)
	_ok(g.level == CampGarrison.Level.ALERT, "SD after ALERT keeps ALERT")

	# decay SUSPICIOUS -> CALM at 45 s
	_tick_for(g2, 44.0)
	_ok(g2.level == CampGarrison.Level.SUSPICIOUS, "SUSPICIOUS still at 44 s (got %s)" % g2.level_name())
	_tick_for(g2, 1.2)
	_ok(g2.level == CampGarrison.Level.CALM, "SUSPICIOUS -> CALM after 45 s (got %s)" % g2.level_name())
	# decay ALERT -> SUSPICIOUS at 90 s
	_tick_for(g, 89.0)
	_ok(g.level == CampGarrison.Level.ALERT, "ALERT still at 89 s (got %s)" % g.level_name())
	_tick_for(g, 1.2)
	_ok(g.level == CampGarrison.Level.SUSPICIOUS, "ALERT -> SUSPICIOUS after 90 s (got %s)" % g.level_name())
	# a new stimulus restarts the timer
	var g6 := _new_garrison()
	g6.report_stimulus(CampGarrison.Stim.GUNSHOT_SUPPRESSED, Vector3.ZERO, rep, swat)
	_tick_for(g6, 40.0)
	g6.report_stimulus(CampGarrison.Stim.NEAR_MISS, Vector3.ZERO, rep, swat)
	_tick_for(g6, 40.0)
	_ok(g6.level == CampGarrison.Level.SUSPICIOUS, "fresh stimulus restarts decay (got %s)" % g6.level_name())

	# CONTACT: reporter dies before RADIO_DELAY
	var g7 := _new_garrison()
	var r1 := _stub()
	g7.report_contact(r1, swat)
	_tick_for(g7, 0.5)
	r1.alive = false
	_tick_for(g7, 2.0)
	_ok(g7.level == CampGarrison.Level.CALM, "reporter died before 1.0 s -> no COMBAT (got %s)" % g7.level_name())
	# CONTACT: reporter alive -> COMBAT in 1.0..1.2 s
	var g8 := _new_garrison()
	var r2 := _stub()
	g8.report_contact(r2, swat)
	var t := 0.0
	var dt := 1.0 / 60.0
	var t_combat := -1.0
	while t < 3.0:
		g8.tick(dt)
		t += dt
		if g8.level == CampGarrison.Level.COMBAT:
			t_combat = t
			break
	_ok(t_combat >= 1.0 - 0.001 and t_combat <= 1.2, "CONTACT -> COMBAT in 1.0-1.2 s, got %.3f" % t_combat)
	# floor: once COMBAT the level never goes below ALERT
	_tick_for(g8, 70.0)
	_ok(g8.level == CampGarrison.Level.ALERT, "COMBAT decays to ALERT (got %s)" % g8.level_name())
	_tick_for(g8, 600.0)
	_ok(g8.level == CampGarrison.Level.ALERT, "after COMBAT the floor is ALERT (got %s)" % g8.level_name())
	# TOOK_HIT like CONTACT but only ALERT, and only if the victim survives the radio delay
	var g9 := _new_garrison()
	var r3 := _stub()
	g9.report_stimulus(CampGarrison.Stim.TOOK_HIT, Vector3.ZERO, r3, swat)
	_tick_for(g9, 0.5)
	r3.alive = false
	_tick_for(g9, 1.0)
	_ok(g9.level == CampGarrison.Level.CALM, "TOOK_HIT victim died within 1 s -> no change (got %s)" % g9.level_name())
	var g10 := _new_garrison()
	var r4 := _stub()
	g10.report_stimulus(CampGarrison.Stim.TOOK_HIT, Vector3.ZERO, r4, swat)
	_tick_for(g10, 1.3)
	_ok(g10.level == CampGarrison.Level.ALERT, "TOOK_HIT survivor -> ALERT (got %s)" % g10.level_name())
	# force_level + stats
	var g11 := _new_garrison()
	g11.mark_live()
	g11.force_level(CampGarrison.Level.COMBAT, "test")
	var st := g11.get_stats()
	_ok(g11.level == CampGarrison.Level.COMBAT and float(st["t_combat"]) >= 0.0, "force_level(COMBAT) + stats t_combat")
	_ok(float(st["t_alert"]) >= 0.0, "t_alert also recorded when jumping to COMBAT")
	for n in [g, g2, g3, g4, g5, g6, g7, g8, g9, g10, g11, rep, swat, r1, r2, r3, r4]:
		(n as Node).queue_free()
	await _frames(2)


# =================================================================================================
# Scene helpers
# =================================================================================================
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


func _group(b: SquadBot) -> String:
	return String(b.get_meta("group", ""))


## Fresh preview units (SWAT held), enemies optionally released. Optional seed for repeatability.
func _fresh(seed_value: int, release_enemies: bool) -> void:
	seed(seed_value)
	_mgr.spawn_units(true)
	await _frames(3)
	if release_enemies:
		for e in _enemies():
			(e as SquadBot).set_ready_hold(false)
	_mgr.is_live = true
	_mgr.garrison.mark_live()


func _nav(p: Vector3) -> Vector3:
	return NavigationServer3D.map_get_closest_point(_mgr.get_camp().get_navigation_map(), p)


## SWAT far away from the whole camp (outside any vision range) so nothing is seen.
func _park_swat_far() -> void:
	var bb := _mgr.get_camp().get_camp_bounds()
	var c := bb.get_center()
	var far := Vector3(c.x + bb.size.x * 0.5 + 70.0, 0.0, c.z + bb.size.z * 0.5 + 70.0)
	var i := 0
	for s in _swats():
		(s as SquadBot).global_position = far + Vector3(float(i) * 1.5, 0.0, 0.0)
		i += 1


## Distance to the patrol loop. The bots follow the navmesh path between waypoints, so the "polyline" is the chain of
## those paths (the straight chord may cross a wall). Both the chord and the nav chain are measured; the smaller counts.
func _dist_to_loop(route: PackedVector3Array, p: Vector3) -> float:
	var best := INF
	var q := Vector2(p.x, p.z)
	var map := _mgr.get_camp().get_navigation_map()
	for i in route.size():
		var wa := route[i]
		var wb := route[(i + 1) % route.size()]
		best = minf(best, q.distance_to(Geometry2D.get_closest_point_to_segment(q, Vector2(wa.x, wa.z), Vector2(wb.x, wb.z))))
		var pts: PackedVector3Array = NavigationServer3D.map_get_path(map, wa, wb, true)
		if pts.size() < 2:
			pts = PackedVector3Array([wa, wb])
		for k in range(pts.size() - 1):
			var a := Vector2(pts[k].x, pts[k].z)
			var b := Vector2(pts[k + 1].x, pts[k + 1].z)
			best = minf(best, q.distance_to(Geometry2D.get_closest_point_to_segment(q, a, b)))
	return best


# =================================================================================================
# 3 calm
# =================================================================================================
func _test_calm() -> void:
	await _fresh(4242, true)
	_park_swat_far()
	var enemies := _enemies()
	var start_pos := {}
	var travelled := {}
	for e in enemies:
		start_pos[e] = (e as SquadBot).global_position
		travelled[e] = 0.0
	var prev := start_pos.duplicate()
	var frames := int(20.0 * float(Engine.physics_ticks_per_second) / Engine.time_scale)
	for _i in frames:
		await physics_frame
		for e in enemies:
			var b := e as SquadBot
			travelled[e] += b.global_position.distance_to(prev[e])
			prev[e] = b.global_position
	var g := _mgr.garrison
	_ok(g.level == CampGarrison.Level.CALM, "calm: level after 20 s is %s" % g.level_name())
	var posts := 0
	var patrols := 0
	var worst_post := 0.0
	var worst_patrol_off := 0.0
	var min_patrol_walk := INF
	var sleepers := 0
	var routes := _mgr.get_camp().get_patrol_routes()
	for e in enemies:
		var b := e as SquadBot
		match b.duty:
			"post":
				posts += 1
				var d := Vector2(b.global_position.x - b.duty_pos.x, b.global_position.z - b.duty_pos.z).length()
				worst_post = maxf(worst_post, d)
				_ok(d <= 2.0, "calm: post bot %s is %.1f m from its post" % [b.bot_name, d])
			"patrol":
				patrols += 1
				var off := _dist_to_loop(b.duty_route, b.global_position)
				worst_patrol_off = maxf(worst_patrol_off, off)
				min_patrol_walk = minf(min_patrol_walk, float(travelled[e]))
				_ok(float(travelled[e]) >= 10.0, "calm: patrol bot %s walked only %.1f m" % [b.bot_name, float(travelled[e])])
				_ok(off <= 3.0, "calm: patrol bot %s is %.1f m off its route" % [b.bot_name, off])
			"sleep":
				sleepers += 1
				_ok(b.dormant, "calm: barrack bot %s woke up" % b.bot_name)
			_:
				_ok(false, "calm: bot %s has no duty ('%s', group %s)" % [b.bot_name, b.duty, _group(b)])
		_ok(not b.has_intel(), "calm: bot %s has intel" % b.bot_name)
	_ok(posts > 0, "calm: no post bots")
	_ok(patrols > 0 or routes.is_empty(), "calm: no patrol bots although %d routes" % routes.size())
	print("    posts %d (worst %.2f m), patrols %d (min walk %.1f m, worst off-route %.2f m), sleepers %d, level %s" % [posts, worst_post, patrols, min_patrol_walk, worst_patrol_off, sleepers, g.level_name()])


# =================================================================================================
# 4 loud shot
# =================================================================================================
func _arm_swat(s: SquadBot, weapon: String) -> void:
	s.weapon_model = weapon
	s._apply_weapon_stats()
	s._weapon_spec = WeaponSpecs.get_spec(weapon)


func _test_loud() -> void:
	await _fresh(777, true)
	for e in _enemies():
		(e as SquadBot).vision_range = 1.0 # nobody may see the shooter: only the noise counts
	_park_swat_far()
	var enemies := _enemies()
	# stand 18 m outside a gate guard (>= 8 m from every barrack bot)
	var gate: SquadBot = null
	for e in enemies:
		if _group(e) == "gate":
			gate = e
			break
	if gate == null:
		gate = enemies[0]
	var c := _mgr.get_camp().get_camp_bounds().get_center()
	var out_dir := gate.global_position - c
	out_dir.y = 0.0
	out_dir = out_dir.normalized()
	var shooter := _swats()[0] as SquadBot
	shooter.global_position = _nav(gate.global_position + out_dir * 18.0)
	_arm_swat(shooter, "ar")
	var noise := WeaponSpecs.noise_radius("ar")
	var heard := 0
	var min_barrack := INF
	for e in enemies:
		var d := shooter.global_position.distance_to((e as SquadBot).global_position)
		if d <= noise:
			heard += 1
		if _group(e) == "barrack":
			min_barrack = minf(min_barrack, d)
	_ok(heard >= 1, "loud: no enemy inside noise radius %.0f m" % noise)
	_ok(min_barrack > 8.0, "loud: shooter within proximity-wake range (%.1f m) of a barrack bot" % min_barrack)
	var g := _mgr.garrison
	_ok(g.level == CampGarrison.Level.CALM, "loud: level before the shot is %s" % g.level_name())
	var t0 := Engine.get_physics_frames()
	shooter._emit_gunshot_audio()
	await _frames(1)
	var gdt := Engine.time_scale / float(Engine.physics_ticks_per_second) # game seconds per physics frame
	var dt_alert := float(Engine.get_physics_frames() - t0) * gdt
	_ok(g.level == CampGarrison.Level.ALERT, "loud: level after shot is %s (want ALERT within 1 s)" % g.level_name())
	_ok(dt_alert <= 1.0, "loud: ALERT took %.2f s" % dt_alert)
	var barracks: Array = []
	for e in enemies:
		if _group(e) == "barrack":
			barracks.append(e)
	var wake_t := {}
	var qrf_checked := {}
	var qrf_far := 0
	var qrf_n := 0
	var asleep_at_5 := -1
	var frames := int(11.0 / gdt)
	for i in frames:
		await physics_frame
		var t := float(i + 2) * gdt
		for e in barracks:
			var b := e as SquadBot
			if not b.dormant and not wake_t.has(b):
				wake_t[b] = t
			if not b.dormant and b.duty == "" and b.has_intel() and not qrf_checked.has(b):
				qrf_checked[b] = true
				qrf_n += 1
				var dd := b._last_known_enemy_pos.distance_to(g.last_stimulus_pos)
				if dd > 8.0:
					qrf_far += 1
		if i == int(4.9 / gdt):
			asleep_at_5 = barracks.filter(func(x): return (x as SquadBot).dormant).size()
	var earliest := INF
	var latest := 0.0
	for e in barracks:
		if wake_t.has(e):
			earliest = minf(earliest, float(wake_t[e]))
			latest = maxf(latest, float(wake_t[e]))
	_ok(not barracks.is_empty(), "loud: camp has no barrack bots")
	_ok(wake_t.size() == barracks.size(), "loud: %d of %d barrack bots awake by 11 s" % [wake_t.size(), barracks.size()])
	_ok(earliest >= 4.9, "loud: a barrack bot woke at %.2f s (< 5 s)" % earliest)
	_ok(latest <= 11.0, "loud: last barrack bot woke at %.2f s" % latest)
	_ok(asleep_at_5 == barracks.size(), "loud: %d of %d barrack bots still asleep just before 5 s" % [asleep_at_5, barracks.size()])
	var stats := g.get_stats()
	_ok(int(stats["qrf_sent"]) <= 12, "loud: QRF %d > 12" % int(stats["qrf_sent"]))
	_ok(int(stats["qrf_sent"]) >= mini(12, barracks.size()) - 1, "loud: QRF only %d (barracks %d)" % [int(stats["qrf_sent"]), barracks.size()])
	_ok(qrf_n >= 1 and qrf_far == 0, "loud: QRF intel not at the stimulus (%d of %d too far)" % [qrf_far, qrf_n])
	_ok(g.level == CampGarrison.Level.ALERT, "loud: level at 11 s is %s (want ALERT, nobody saw the shooter)" % g.level_name())
	print("    heard by %d, barracks %d, first wake %.2f s, last %.2f s, QRF %d (intel ok %d), reason: stats %s" % [heard, barracks.size(), earliest, latest, int(stats["qrf_sent"]), qrf_n - qrf_far, str(stats["t_alert"])])


# =================================================================================================
# 5 SD shot
# =================================================================================================
func _test_sd() -> void:
	await _fresh(778, false) # enemies stay in ready_hold: they cannot walk into the 12 m radius while we measure
	var enemies := _enemies()
	for e in enemies:
		(e as SquadBot).vision_range = 0.5 # held bots still look around: nobody may see the shooter
	_park_swat_far()
	var shooter := _swats()[0] as SquadBot
	_arm_swat(shooter, "ar_sd")
	var noise := WeaponSpecs.noise_radius("ar_sd")
	_ok(is_equal_approx(noise, 12.0), "sd: ar_sd noise radius %.1f != 12" % noise)
	_ok(WeaponSpecs.is_suppressed("ar_sd"), "sd: ar_sd not flagged suppressed")
	var bb := _mgr.get_camp().get_camp_bounds()
	var c := bb.get_center()
	# walk a ray from far outside toward the camp centre until the nearest enemy is 15 m away
	var pos := Vector3.ZERO
	var min_d := INF
	for ang in range(0, 360, 15):
		var dir := Vector3(cos(deg_to_rad(float(ang))), 0.0, sin(deg_to_rad(float(ang))))
		var found := false
		var r := maxf(bb.size.x, bb.size.z) * 0.5 + 40.0
		while r > 5.0:
			var p := c + dir * r
			var md := INF
			for e in enemies:
				md = minf(md, Vector2(p.x, p.z).distance_to(Vector2((e as SquadBot).global_position.x, (e as SquadBot).global_position.z)))
			if md <= 15.2:
				if md >= 14.8:
					pos = p
					min_d = md
					found = true
				break
			r -= 0.25
		if found:
			break
	_ok(min_d < INF, "sd: could not find a spot 15 m from the nearest enemy")
	shooter.global_position = Vector3(pos.x, 0.0, pos.z)
	var real_min := INF
	for e in enemies:
		real_min = minf(real_min, shooter.global_position.distance_to((e as SquadBot).global_position))
	_ok(real_min >= 14.5, "sd: nearest enemy only %.1f m away" % real_min)
	var g := _mgr.garrison
	for _k in 6:
		shooter._emit_gunshot_audio()
		await _seconds(0.3)
	await _seconds(2.0)
	_ok(g.level == CampGarrison.Level.CALM, "sd: 15 m away SD shots changed the level to %s" % g.level_name())
	# positive control: within 6 m the same weapon is heard -> SUSPICIOUS (never ALERT)
	var near: SquadBot = enemies[0]
	shooter.global_position = near.global_position + Vector3(5.0, 0.0, 0.0)
	shooter._emit_gunshot_audio()
	await _frames(2)
	_ok(g.level == CampGarrison.Level.SUSPICIOUS, "sd control: SD shot 5 m away -> %s (want SUSPICIOUS)" % g.level_name())
	print("    nearest enemy at %.1f m: level stayed CALM; at 5 m: %s" % [real_min, g.level_name()])


# =================================================================================================
# 6 patrol missing / body seen
# =================================================================================================
func _find_patrol_pair() -> Array:
	var leaders := {}
	var out: Array = []
	for e in _enemies():
		var b := e as SquadBot
		if b.duty == "patrol":
			var gid := int(b.get_meta("group_id"))
			if leaders.has(gid):
				return [leaders[gid], b]
			leaders[gid] = b
	return out


func _test_patrol_missing() -> void:
	await _fresh(991, true)
	_park_swat_far()
	var pair := _find_patrol_pair()
	_ok(pair.size() == 2, "patrol: no patrol pair in this camp")
	if pair.size() < 2:
		return
	var victim := pair[1] as SquadBot
	var bb := _mgr.get_camp().get_camp_bounds()
	victim.global_position = Vector3(bb.get_center().x - bb.size.x * 0.5 - 45.0, 0.0, bb.get_center().z - bb.size.z * 0.5 - 45.0)
	var g := _mgr.garrison
	var reasons: Array[String] = []
	g.level_changed.connect(func(_o, _n, r): reasons.append(r))
	await _seconds(1.0)
	victim._die(null)
	await _seconds(25.0)
	_ok(g.level == CampGarrison.Level.CALM, "patrol: level %s before 30 s (should still be CALM)" % g.level_name())
	await _seconds(7.0)
	_ok(g.level == CampGarrison.Level.ALERT, "patrol: level %s after 32 s, want ALERT" % g.level_name())
	var found := false
	for r in reasons:
		if r.begins_with("PATROL_MISSING"):
			found = true
	_ok(found, "patrol: no PATROL_MISSING reason in %s" % str(reasons))
	print("    reasons: %s" % str(reasons))


## COMBAT relays the seen SWAT position only to the radio net (hq / tower / officers); patrols and gate posts that saw
## nothing and are > 28 m (squad shout) from the reporter get no intel. Contacts older than CONTACT_TTL are not relayed.
func _test_radio_net() -> void:
	await _fresh(992, true)
	_park_swat_far()
	var g := _mgr.garrison
	var swat := _swats()[0] as SquadBot
	var reporter: SquadBot = null
	for e in _enemies():
		var b := e as SquadBot
		if b.is_combatant() and not b.dormant and g.is_on_radio_net(b) == false and String(b.get_meta("group", "")) != "barrack":
			reporter = b
			break
	_ok(reporter != null, "radio: no awake off-net reporter")
	if reporter == null:
		return
	g.report_contact(reporter, swat)
	await _seconds(4.0)
	_ok(g.level == CampGarrison.Level.COMBAT, "radio: level %s, want COMBAT" % g.level_name())
	var on_net_intel := 0
	var leaked := 0
	for e in _enemies():
		var b := e as SquadBot
		if b == reporter or not b.is_combatant() or b.dormant or String(b.get_meta("group", "")) == "barrack":
			continue
		if g.is_on_radio_net(b):
			if b.has_intel():
				on_net_intel += 1
		elif b.has_intel() and b.global_position.distance_to(reporter.global_position) > SquadBot.RADIO_RADIUS:
			leaked += 1
	_ok(on_net_intel >= 1, "radio: no radio-net bot got the relayed contact")
	_ok(leaked == 0, "radio: %d off-net bots far from the reporter got intel" % leaked)
	print("    on-net with intel %d, off-net leaks %d" % [on_net_intel, leaked])


## Phase 9 E2: a pinned garrison bot with blind_fire_rate > 0 sprays at the last known threat; rate 0 (veteran /
## SWAT) or no garrison never does. Bots are held (ready_hold) so only _process_blind_fire drives the shots.
func _test_blind_fire() -> void:
	await _fresh(993, false)
	_park_swat_far()
	var target := (_swats()[0] as SquadBot).global_position
	var shooter: SquadBot = null
	var vet: SquadBot = null
	for e in _enemies():
		var b := e as SquadBot
		if not b.is_combatant():
			continue
		if shooter == null and b.blind_fire_rate > 0.0:
			shooter = b
		elif vet == null and b.blind_fire_rate <= 0.0:
			vet = b
	_ok(shooter != null, "blind: no conscript / guard with blind_fire_rate > 0")
	_ok(vet != null, "blind: no veteran / officer with blind_fire_rate 0")
	if shooter == null or vet == null:
		return
	var conscript_rate := float(ArmorProfiles.get_profile("conscript").get("blind_fire_rate", 0.0))
	_ok(conscript_rate > float(ArmorProfiles.get_profile("guard").get("blind_fire_rate", 0.0)), "blind: conscript rate must exceed guard rate")
	_ok(float(ArmorProfiles.get_profile("swat").get("blind_fire_rate", 0.0)) == 0.0, "blind: SWAT must never blind fire")
	shooter.blind_fire_rate = 5.0 # near-certain start inside the test window
	var ammo0: int = shooter.ammo + shooter.spare_mags.reduce(func(acc, m): return acc + int(m), 0)
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	for _i in int(3.0 / dt):
		for b in [shooter, vet]:
			b._last_known_enemy_pos = target
			b._last_seen_timer = 0.5
			b._process_blind_fire(dt)
		await physics_frame
	var ammo1: int = shooter.ammo + shooter.spare_mags.reduce(func(acc, m): return acc + int(m), 0)
	_ok(shooter.blind_fire_rounds > 0, "blind: pinned conscript / guard never blind fired")
	_ok(ammo1 < ammo0, "blind: blind fire must use ammunition")
	_ok(vet.blind_fire_rounds == 0, "blind: rate-0 bot fired %d blind rounds" % vet.blind_fire_rounds)
	# stale intel: nothing to spray at
	var before := shooter.blind_fire_rounds
	shooter._blind_fire_timer = 0.0
	for _i in int(2.0 / dt):
		shooter._last_seen_timer = SquadBot.BLIND_FIRE_MEMORY + 1.0
		shooter._process_blind_fire(dt)
		await physics_frame
	_ok(shooter.blind_fire_rounds == before, "blind: fired with threat intel older than BLIND_FIRE_MEMORY")
	# no garrison (5v5): never
	var g := shooter.garrison
	shooter.garrison = null
	for _i in int(2.0 / dt):
		shooter._last_seen_timer = 0.5
		shooter._process_blind_fire(dt)
		await physics_frame
	shooter.garrison = g
	_ok(shooter.blind_fire_rounds == before, "blind: fired without a garrison")
	print("    blind rounds %d (ammo %d -> %d)" % [shooter.blind_fire_rounds, ammo0, ammo1])


func _test_body_seen() -> void:
	await _fresh(992, true)
	_park_swat_far()
	var pair := _find_patrol_pair()
	if pair.size() < 2:
		_ok(false, "body: no patrol pair")
		return
	var witness := pair[0] as SquadBot
	var victim := pair[1] as SquadBot
	var g := _mgr.garrison
	var reasons: Array[String] = []
	g.level_changed.connect(func(_o, _n, r): reasons.append(r))
	await _seconds(1.0)
	var fwd := -witness.global_basis.z
	fwd.y = 0.0
	victim.global_position = _nav(witness.global_position + fwd.normalized() * 6.0)
	victim._die(null)
	await _seconds(2.5)
	_ok(g.level == CampGarrison.Level.SUSPICIOUS, "body: level %s after a bot saw the body (want SUSPICIOUS)" % g.level_name())
	var investigating := 0
	for e in _enemies():
		if (e as SquadBot).is_investigating():
			investigating += 1
	_ok(investigating >= 1 and investigating <= 2, "body: %d bots investigating (want 1-2)" % investigating)
	_ok(int(g.get_stats()["bodies_found"]) == 1, "body: bodies_found %d" % int(g.get_stats()["bodies_found"]))
	await _seconds(32.0) # past the 30 s patrol timer: the seen body must have cancelled PATROL_MISSING
	_ok(g.level < CampGarrison.Level.ALERT, "body: level %s after 30 s, PATROL_MISSING must not fire for a seen body" % g.level_name())
	print("    reasons: %s, investigating %d" % [str(reasons), investigating])


# =================================================================================================
# 7 surrender
# =================================================================================================
func _test_surrender() -> void:
	await _fresh(31337, true)
	_park_swat_far()
	var target: SquadBot = null
	for e in _enemies():
		var b := e as SquadBot
		if b.duty == "post" and _group(b) == "gate" and not b.dormant:
			target = b
			break
	if target == null:
		for e in _enemies():
			if not (e as SquadBot).dormant and _group(e) != "tower":
				target = e
				break
	_ok(target != null, "surrender: no candidate bot")
	if target == null:
		return
	var swat := _swats()[0] as SquadBot
	var fwd := -target.global_basis.z
	fwd.y = 0.0
	swat.global_position = _nav(target.global_position + fwd.normalized() * 4.0)
	await _frames(2)
	_ok(swat._can_see_enemy(target), "surrender: control - SWAT 4 m away should see the bot before it surrenders")
	var neutral_before := _mgr.get_neutralized()
	var combatants_before := 0
	for e in _enemies():
		if (e as SquadBot).is_combatant():
			combatants_before += 1
	target.morale.value = 5.0
	await _seconds(1.0)
	_ok(target.surrendered, "surrender: bot did not surrender (morale %.1f)" % target.morale.value)
	_ok(target.disarmed, "surrender: bot not disarmed")
	_ok(not target.is_combatant(), "surrender: is_combatant() still true")
	_ok(target.is_alive(), "surrender: bot must stay alive")
	_ok(not swat._can_see_enemy(target), "surrender: SWAT still sees the surrendered bot")
	swat._update_perception()
	_ok(swat._target_enemy != target, "surrender: SWAT picked the surrendered bot as target")
	_ok(_mgr.get_neutralized() == neutral_before + 1, "surrender: neutralized %d -> %d" % [neutral_before, _mgr.get_neutralized()])
	_ok(int(_mgr.garrison.get_stats()["surrenders"]) == 1, "surrender: stats surrenders %d" % int(_mgr.garrison.get_stats()["surrenders"]))
	_ok(target._status_label.text.contains("SURR"), "surrender: overhead label lacks SURR ('%s')" % target._status_label.text.replace("\n", "|"))
	var p0 := target.global_position
	await _seconds(1.0)
	_ok(target.global_position.distance_to(p0) < 0.2, "surrender: surrendered bot moved")
	# hands-up pose (Phase 9): kneel blend in, both hands above the head
	var sk := target._animator._sk if target._animator != null else null
	_ok(sk != null, "surrender: no skeleton")
	if sk != null:
		# modifier output is only visible while the skeleton updates (it is restored afterwards): sample in the signal
		var ys := {}
		var sample := func() -> void:
			if ys.is_empty():
				for bn in ["Head", "LeftHand", "RightHand"]:
					ys[bn] = (sk.global_transform * sk.get_bone_global_pose(sk.find_bone(bn))).origin.y
		sk.skeleton_updated.connect(sample)
		for _i in 30:
			if not ys.is_empty():
				break
			await process_frame
		sk.skeleton_updated.disconnect(sample)
		var head_y: float = ys.get("Head", 0.0)
		var lh_y: float = ys.get("LeftHand", 0.0)
		var rh_y: float = ys.get("RightHand", 0.0)
		_ok(lh_y > head_y and rh_y > head_y, "surrender: hands not above head (L %.2f R %.2f head %.2f)" % [lh_y, rh_y, head_y])
		_ok(target._animator._surrender_mix > 0.9, "surrender: kneel blend %.2f" % target._animator._surrender_mix)
		print("    hands-up: L %.2f R %.2f head %.2f, kneel %.2f" % [lh_y, rh_y, head_y, target._animator._surrender_mix])
	# rout path: morale 20 far from SWAT -> RUN
	var runner: SquadBot = null
	for e in _enemies():
		var b2 := e as SquadBot
		if b2 != target and b2.is_combatant() and not b2.dormant and _group(b2) == "patrol":
			runner = b2
			break
	if runner != null:
		runner.morale.value = 15.0
		await _seconds(1.0)
		_ok(runner.routing, "rout: bot with morale 15 is not routing")
		await _seconds(3.0)
		print("    rout: runner %s routing=%s morale %.1f" % [runner.bot_name, runner.routing, runner.morale.value])
	# 90 % neutralised win rule
	var total := _mgr.get_unit_count(1)
	var need := int(ceil(0.9 * float(total)))
	var killed := 0
	for e in _enemies():
		var b3 := e as SquadBot
		if _mgr.get_neutralized() >= need:
			break
		if b3.is_alive() and not b3.surrendered:
			b3._die(null)
			killed += 1
			if _mgr.get_neutralized() < need:
				_ok(not _mgr.camp_neutralized, "win: flagged neutralized at %d/%d (< 90%%)" % [_mgr.get_neutralized(), total])
	_ok(_mgr.camp_neutralized, "win: camp_neutralized false at %d/%d" % [_mgr.get_neutralized(), total])
	print("    neutralized %d/%d (killed %d + 1 surrendered), camp_neutralized=%s" % [_mgr.get_neutralized(), total, killed, _mgr.camp_neutralized])


# =================================================================================================
# 8 regression
# =================================================================================================
func _test_regression() -> void:
	RaidManager.use_garrison = false
	seed(555)
	_mgr.spawn_units(true)
	await _frames(3)
	_ok(_mgr.garrison == null, "regress: garrison created although use_garrison = false")
	var searching := 0
	var awake := 0
	for e in _enemies():
		var b := e as SquadBot
		_ok(b.garrison == null and b.duty == "" and b.morale == null, "regress: %s has garrison state" % b.bot_name)
		b.set_ready_hold(false)
	_mgr.is_live = true
	await _seconds(4.0)
	for e in _enemies():
		var b := e as SquadBot
		if not b.dormant and b.is_alive():
			awake += 1
			if b._current_cover != null or b._has_search_target or b._has_intel:
				searching += 1
	_ok(awake > 0 and float(searching) >= 0.8 * float(awake), "regress: only %d of %d awake enemies run the cover search AI" % [searching, awake])
	var probe := _enemies()[0] as SquadBot
	var ref := probe._default_advance_reference()
	var opp_x := -10.0 if probe.global_position.x > 3.0 else (10.0 if probe.global_position.x < -3.0 else 0.0)
	_ok(ref.is_equal_approx(Vector3(opp_x, 0.0, clampf(probe.global_position.z * 0.65, -10.0, 10.0))), "regress: _default_advance_reference changed without garrison")
	RaidManager.use_garrison = true
	# 5v5 scene (BattleManager frees every bot in the "squad_bots" group, so drop the camp scene first)
	_scene.queue_free()
	await _frames(3)
	var main := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _seconds(3.0)
	var any_g := 0
	var bots := 0
	for n in main.get_node("Units").get_children():
		if n is SquadBot:
			bots += 1
			if (n as SquadBot).garrison != null or (n as SquadBot).routing or (n as SquadBot).surrendered:
				any_g += 1
	_ok(bots > 0 and any_g == 0, "regress: 5v5 has %d garrison bots of %d" % [any_g, bots])
	main.queue_free()
	await _frames(2)
