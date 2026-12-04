extends SceneTree
## Phase 8 tests: tactical board pure helpers + integration + screenshots (run WINDOWED).
##   Godot --path . --script res://tools/test_tactical_board.gd

var _fails := 0
var _checks := 0


func _init() -> void:
	call_deferred("_run")


func _ok(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		print("  FAIL: ", msg)


func _near(a: Vector2, b: Vector2) -> bool:
	return a.distance_to(b) < 0.01


func _finish() -> void:
	print("RESULT: %d checks, %d failed" % [_checks, _fails])
	print("TEST_TACTICAL_BOARD: ", "PASS" if _fails == 0 else "FAIL")
	quit(0 if _fails == 0 else 1)


func _run() -> void:
	# --- world_to_board ---
	var board := Rect2(10, 20, 200, 100)
	var sq := Rect2(0, 0, 50, 50)
	_ok(_near(TacticalBoard.world_to_board(Vector3(25, 0, 25), sq, board), Vector2(110, 70)), "square world centre -> board centre")
	_ok(_near(TacticalBoard.world_to_board(Vector3(0, 0, 0), sq, board), Vector2(60, 20)), "square world origin letterboxed")
	_ok(_near(TacticalBoard.world_to_board(Vector3(50, 0, 50), sq, board), Vector2(160, 120)), "square world far corner letterboxed")
	var wide := Rect2(-100, -10, 400, 100)
	_ok(_near(TacticalBoard.world_to_board(Vector3(-100, 0, -10), wide, board), Vector2(10, 45)), "wide world top-left -> board top-left")
	_ok(_near(TacticalBoard.world_to_board(Vector3(300, 0, 90), wide, board), Vector2(210, 95)), "wide world bottom-right -> board bottom-right")
	_ok(_near(TacticalBoard.world_to_board(Vector3(100, 0, 40), wide, board), Vector2(110, 70)), "wide world centre -> board centre")
	var tall := Rect2(0, 0, 40, 200)
	var p := TacticalBoard.world_to_board(Vector3(20, 0, 100), tall, board)
	_ok(_near(p, Vector2(110, 70)), "tall world centre")
	_ok(is_equal_approx(TacticalBoard.board_scale(tall, board), 0.5), "tall scale keeps aspect")

	# --- room_state ---
	var cleared := {"a": true}
	var prog := {"b": null, "c": null}
	var clr := {"c": "Red"}
	_ok(RaidCommander.room_state("a", cleared, prog, clr) == "cleared", "room cleared")
	_ok(RaidCommander.room_state("c", cleared, prog, clr) == "clearing", "room clearing")
	_ok(RaidCommander.room_state("b", cleared, prog, clr) == "assigned", "room assigned")
	_ok(RaidCommander.room_state("d", cleared, prog, clr) == "open", "room open")

	# --- integration ---
	RaidManager.active_doctrine = SwatDoctrine.new()
	RaidManager.use_fireteams = true
	RaidManager.use_commander = true
	var scene := (load("res://scenes/camp_raid.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	var mgr := scene.get_node("RaidManager") as RaidManager
	for _i in 300:
		if mgr.is_built:
			break
		await physics_frame
	var cfg := (load(RaidManager.PRESET_PATHS[1]) as CampConfig).clone()
	cfg.seed = 2000
	mgr.config = cfg
	mgr._cfg = cfg.clone()
	mgr._preset_index = 1
	mgr.rebuild()
	for _i in 300:
		if mgr.is_built:
			break
		await physics_frame
	mgr.spawn_units(false)
	mgr.start_live()
	Engine.time_scale = 4.0
	var hz := float(Engine.physics_ticks_per_second)
	var dt := 4.0 / hz
	var sim := 0.0
	while sim < 150.0:
		await physics_frame
		sim += dt
		if mgr.commander != null and mgr.commander.phase >= RaidCommander.Phase.CLEAR:
			break
	Engine.time_scale = 1.0
	print("Sim time: %.1f  phase: %s" % [sim, mgr.commander.get_phase_name() if mgr.commander else "-"])

	_ok(mgr.commander != null, "commander exists")
	var hud := scene.get_node("HUD") as RaidHUD
	var bd: TacticalBoard = hud.get_board()
	_ok(bd != null, "board exists in HUD")
	_ok(bd != null and bd.visible and bd.board_mode == TacticalBoard.BoardMode.SMALL, "board visible in SMALL")
	if mgr.commander != null:
		var st := mgr.commander.get_board_state()
		_ok((st["teams"] as Array).size() == 2, "2 teams in board state")
		_ok((st["rooms"] as Dictionary).size() > 0, "rooms in board state")
		var modes := FireteamLeader.Mode.keys()
		for t in st["teams"]:
			_ok(str(t["mode"]) in modes, "valid mode %s" % str(t["mode"]))
			_ok(int(t["total"]) > 0, "team total > 0")
	for _i in 6:
		await process_frame
	var dump_normal := ProjectSettings.globalize_path("user://tactical_board_normal.png")
	root.get_viewport().get_texture().get_image().save_png("user://tactical_board_normal.png")
	print("SCREENSHOT: ", dump_normal)

	# time the draw
	for _i in 60:
		await process_frame
	print("DRAW_US avg: %.0f  last: %d  (target < 300)" % [bd.get_avg_draw_us(), bd.last_draw_us])
	if bd.get_avg_draw_us() > 300.0:
		print("WARN: _draw exceeds 0.3 ms")

	hud.cycle_board()
	_ok(bd.board_mode == TacticalBoard.BoardMode.NORMAL, "cycle -> NORMAL")
	hud.cycle_board()
	_ok(bd.board_mode == TacticalBoard.BoardMode.LARGE, "cycle -> LARGE")
	for _i in 4:
		await process_frame
	var dump_large := ProjectSettings.globalize_path("user://tactical_board_large.png")
	root.get_viewport().get_texture().get_image().save_png("user://tactical_board_large.png")
	print("SCREENSHOT: ", dump_large)
	hud.cycle_board()
	_ok(bd.board_mode == TacticalBoard.BoardMode.HIDDEN and not bd.visible, "cycle -> HIDDEN")
	hud.cycle_board()
	_ok(bd.board_mode == TacticalBoard.BoardMode.SMALL and bd.visible, "cycle -> SMALL")
	_finish()
