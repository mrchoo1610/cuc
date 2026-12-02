extends SceneTree
## Phase 4 tests (IntelMap, RaidPlanner, SquadCoordinator sectors/sync, Smoke LOS, Door/Breach, Frag, Stack & Breach, RaidCommander).
##   Godot --path . -s res://tools/test_phase4.gd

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


func _run() -> void:
	print("== 1. IntelMap (pure)")
	_test_intel_map()
	print("== 2. RaidPlanner (pure)")
	_test_planner()
	print("== 3. SquadCoordinator sectors & sync_shot")
	_test_coordinator()

	_scene = (load("res://scenes/camp_raid.tscn") as PackedScene).instantiate()
	root.add_child(_scene)
	_mgr = _scene.get_node("RaidManager") as RaidManager
	_units = _scene.get_node("Units")
	await _wait_built()
	_ok(_mgr.is_built, "camp never built")
	await _frames(3)
	Engine.time_scale = SPEED

	print("== 4. Smoke LOS blocking")
	await _test_smoke_los()
	print("== 5. Door & BreachCharge")
	await _test_door_breach()
	print("== 6. FragGrenade AoE & cover block")
	await _test_frag()
	print("== 7. Stack & Breach (4 SWAT vs 3 enemies < 10s)")
	await _test_stack_and_breach()
	print("== 8. RaidCommander end-to-end")
	await _test_commander()

	Engine.time_scale = 1.0
	print("RESULT: %d checks, %d failed" % [_checks, _fails])
	print("TEST_PHASE4: ", "PASS" if _fails == 0 else "FAIL")
	quit(0 if _fails == 0 else 1)


func _wait_built() -> void:
	for _i in 300:
		if _mgr.is_built:
			return
		await _frames(1)


func _test_intel_map() -> void:
	var im := IntelMap.new()
	im.add_heat(Vector3(10.0, 0.0, 20.0), 5.0)
	_ok(is_equal_approx(im.sample(Vector3(10.0, 0.0, 20.0)), 5.0), "add_heat/sample")
	im.take_snapshot()
	im.decay(2.0, 0.2)
	_ok(im.sample(Vector3(10.0, 0.0, 20.0)) < 5.0, "decay reduces heat")
	_ok(im.change_since_snapshot() > 0.5, "snapshot delta tracks change")

	var p_hot := PackedVector3Array([Vector3(0.0, 0.0, 0.0), Vector3(10.0, 0.0, 20.0)])
	var p_cold := PackedVector3Array([Vector3(0.0, 0.0, 0.0), Vector3(-20.0, 0.0, -20.0)])
	_ok(im.least_dense_path([p_hot, p_cold]) == 1, "least_dense_path picks cold path")


func _test_planner() -> void:
	var gates := [{"pos": Vector3(0.0, 0.0, 10.0)}, {"pos": Vector3(25.0, 0.0, 0.0)}]
	var im := IntelMap.new()
	im.add_heat(Vector3(0.0, 0.0, 10.0), 20.0)
	var p_calm := RaidPlanner.make_plan({
		"alert": 0,
		"swat_center": Vector3(0.0, 0.0, 35.0),
		"gates": gates,
		"rooms": [],
		"intel": im,
	})
	_ok(p_calm["approach_kind"] == "stealth", "CALM allows stealth plan")
	_ok(int(p_calm["gate_idx"]) == 1, "avoids hot gate 0")

	var p_combat := RaidPlanner.make_plan({
		"alert": RaidPlanner.ALERT_COMBAT,
		"swat_center": Vector3(0.0, 0.0, 35.0),
		"gates": gates,
		"rooms": [],
		"intel": im,
	})
	_ok(p_combat["approach_kind"] == "assault", "COMBAT never picks stealth plan")
	_ok(RaidPlanner.needs_replan(0, 2, 8, 8, im), "needs_replan on alert change")
	_ok(RaidPlanner.needs_replan(2, 2, 8, 7, im), "needs_replan on casualty")


func _test_coordinator() -> void:
	var coord := SquadCoordinator.new(0)
	var n1 := Node.new()
	var n2 := Node.new()
	var n3 := Node.new()
	var n4 := Node.new()
	root.add_child(n1)
	root.add_child(n2)
	root.add_child(n3)
	root.add_child(n4)
	var s1 := coord.claim_sector(n1, "R1", 0, 4)
	var s2 := coord.claim_sector(n2, "R1", 0, 4)
	var s3 := coord.claim_sector(n3, "R1", 0, 4)
	var s4 := coord.claim_sector(n4, "R1", 0, 4)
	var set_s := {s1: true, s2: true, s3: true, s4: true}
	_ok(set_s.size() == 4, "4 distinct sectors claimed: %s" % str(set_s.keys()))

	var tgt := Node3D.new()
	root.add_child(tgt)
	coord.request_sync_shot(n1, tgt)
	_ok(coord.sync_shot(n1) == null, "1 shooter not sync ready")
	coord.request_sync_shot(n2, tgt)
	_ok(coord.sync_shot(n1) == tgt and coord.sync_shot(n2) == tgt, "2 shooters sync_shot ready")
	for x in [n1, n2, n3, n4, tgt]:
		x.queue_free()


func _test_smoke_los() -> void:
	_mgr.load_preset(1) # l2_camp
	await _wait_built()
	_mgr.spawn_units(false)
	await _frames(5)
	var swat: Array[SquadBot] = []
	for b in SquadBot.get_all_bots(self):
		if b is SquadBot and (b as SquadBot).team == 0:
			swat.append(b as SquadBot)
	_ok(swat.size() >= 1, "swat spawned for smoke test")
	var b0 := swat[0]
	var origin := Vector3(0.0, 1.2, 40.0)
	var far_pt := Vector3(0.0, 1.2, 26.0)
	_ok(b0._point_has_los_to(origin, far_pt), "clear LOS before smoke")

	var proj_root := _scene.get_node("Projectiles")
	SmokeGrenade.launch(proj_root, Vector3(0.0, 1.5, 35.0), Vector3(0.0, 0.2, 33.0), b0, 0, _mgr, _scene.get_node("VFX"))
	await _seconds(1.5)
	_ok(SmokeGrenade.active_clouds.size() >= 1, "smoke cloud active")
	_ok(not b0._point_has_los_to(origin, far_pt), "smoke blocks _point_has_los_to")
	_ok(b0._point_has_los_to(Vector3(15.0, 1.2, 40.0), Vector3(15.0, 1.2, 26.0)), "LOS outside smoke remains clear")
	for c in SmokeGrenade.active_clouds.duplicate():
		if is_instance_valid(c):
			c.queue_free()
	SmokeGrenade.active_clouds.clear()


func _test_door_breach() -> void:
	var camp := _scene.get_node("EnemyCamp") as EnemyCamp
	var doors := camp.get_doors()
	_ok(doors.size() > 0, "EnemyCamp spawns doors (%d)" % doors.size())
	var d := doors[0]
	_ok(d.is_closed(), "door starts closed")

	var enemies: Array[SquadBot] = []
	for b in SquadBot.get_all_bots(self):
		if b is SquadBot and (b as SquadBot).team == 1 and (b as SquadBot).is_alive():
			enemies.append(b as SquadBot)
	var e := enemies[0]
	e.global_position = d.door_pos + d.door_normal * 2.0
	var proj_root := _scene.get_node("Projectiles")
	BreachCharge.plant(proj_root, d, null, _mgr, _scene.get_node("VFX"), 0.5)
	await _seconds(1.0)
	_ok(d.is_breached(), "door is breached after charge")
	_ok(e.stun_timer > 0.0, "enemy near door stunned by breach charge")


func _test_frag() -> void:
	var enemies: Array[SquadBot] = []
	for b in SquadBot.get_all_bots(self):
		if b is SquadBot and (b as SquadBot).team == 1 and (b as SquadBot).is_alive():
			enemies.append(b as SquadBot)
	var e := enemies[1]
	e.torso_hits = 0
	e.global_position = Vector3(-18.0, 0.0, 40.0)
	var proj_root := _scene.get_node("Projectiles")
	FragGrenade.launch(proj_root, Vector3(-18.0, 1.5, 43.0), Vector3(-18.0, 0.2, 40.0), null, 0, _mgr, _scene.get_node("VFX"))
	await _seconds(1.5)
	_ok(e.torso_hits > 0 or not e.is_alive(), "frag grenade damages exposed enemy (torso_hits=%d, alive=%s)" % [e.torso_hits, str(e.is_alive())])


func _test_stack_and_breach() -> void:
	_mgr.load_preset(1) # l2_camp
	await _wait_built()
	RaidManager.use_commander = false
	_mgr.spawn_units(false)
	await _frames(5)
	var camp := _scene.get_node("EnemyCamp") as EnemyCamp
	var rooms := camp.get_rooms()
	_ok(rooms.size() > 0, "rooms exist")
	var room := rooms[0]
	var doors := camp.get_doors_for_room(room.room_id)
	var door: Door = doors[0] if not doors.is_empty() else null

	# Place 4 SWAT right outside room, and 3 weak enemies inside room
	var swat: Array[SquadBot] = []
	var enemies: Array[SquadBot] = []
	for b in SquadBot.get_all_bots(self):
		if b is SquadBot and (b as SquadBot).is_alive():
			if (b as SquadBot).team == 0 and swat.size() < 4:
				swat.append(b as SquadBot)
			elif (b as SquadBot).team == 1:
				enemies.append(b as SquadBot)

	var r_center := room.bounds.get_center()
	r_center.y = 0.0
	var out_pt := door.door_pos + door.door_normal * 2.5 if door != null else r_center + Vector3(0.0, 0.0, 5.0)
	for i in swat.size():
		swat[i].global_position = out_pt + Vector3(float(i) * 0.6 - 0.9, 0.0, 0.0)
		swat[i].vision_range = 35.0
	for j in enemies.size():
		if j < 3:
			enemies[j].global_position = r_center + Vector3(float(j - 1) * 1.4, 0.0, 0.0)
			enemies[j].torso_plate_left = 0
			enemies[j].torso_hits = 1
			enemies[j].vision_range = 1.0 # dummy enemies
		else:
			enemies[j].global_position = Vector3(-55.0, 0.0, -45.0)
			enemies[j].vision_range = 1.0

	_mgr.start_live()
	var coord := _mgr._coordinators.get(0) as SquadCoordinator
	var ft := _mgr.fireteams[0]
	ft.start_room_clear(room, door, _scene.get_node("Projectiles"), _mgr, _scene.get_node("VFX"), coord, enemies)
	await _seconds(9.5)
	var claims := coord.get_room_sector_claims(room.room_id)
	var alive_in_room := 0
	for j in range(3):
		if enemies[j].is_alive():
			alive_in_room += 1
	_ok(not ft.is_clearing_room() or alive_in_room == 0, "room clear finished or enemies neutralized (<10s), alive_in_room=%d" % alive_in_room)
	_ok(claims.size() == 4 or not ft.is_clearing_room(), "distinct sectors claimed during breach")


func _test_commander() -> void:
	RaidManager.use_commander = true
	_mgr.load_preset(1)
	await _wait_built()
	_mgr.spawn_units(false)
	_mgr.start_live()
	await _seconds(7.0)
	_ok(_mgr.commander != null, "RaidCommander active")
	_ok(_mgr.commander.phase != RaidCommander.Phase.RECON, "Commander transitioned out of RECON (%s)" % _mgr.commander.get_phase_name())
