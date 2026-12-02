extends SceneTree
## Phase 7 tests: StackBreachDrill smoke screen geometry and entry-tool choice (pure functions).
##   Godot --headless --path . --script res://tools/test_room_entry.gd

const D := Drills.StackBreachDrill

var _fails := 0
var _checks := 0


func _init() -> void:
	call_deferred("_run")


func _ok(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		print("  FAIL: ", msg)


func _near(a: Vector3, b: Vector3, eps := 0.01) -> bool:
	return a.distance_to(b) <= eps


func _run() -> void:
	print("== screen_point")
	var from := Vector3(0, 0, 0)
	var to := Vector3(20, 0, 0)
	var p := D.screen_point(from, to, Vector3(10, 0, 8), 3.0)
	_ok(_near(p, Vector3(10, 0, 3)), "perpendicular threat -> midpoint + push (got %s)" % str(p))
	p = D.screen_point(from, to, Vector3(35, 0, 0), 3.0)
	_ok(_near(p, Vector3(23, 0, 0)), "threat beyond end: clamp to end, then push (got %s)" % str(p))
	p = D.screen_point(from, to, Vector3(-10, 0, 4), 3.0)
	_ok(p.x >= -3.0 and p.x <= 0.0 and absf(p.z) <= 3.0 and is_equal_approx(p.y, 0.0), "threat before start: clamp to start, then push (got %s)" % str(p))
	p = D.screen_point(Vector3(0, 5, 0), Vector3(20, 5, 0), Vector3(10, 7, 8), 3.0)
	_ok(is_equal_approx(p.y, 0.0), "y forced to 0")
	p = D.screen_point(from, to, Vector3(10, 0, 1.0), 3.0)
	_ok(_near(p, Vector3(10, 0, 1.0)), "push never overshoots the threat (got %s)" % str(p))

	print("== choose_entry_tool")
	var T := D.EntryTool
	_ok(D.choose_entry_tool(5, 9.0, true, true, true, true) == T.FLASH, "soft targets -> FLASH over frag")
	_ok(D.choose_entry_tool(5, 9.0, true, true, false, true) == T.NONE, "soft targets, no flash -> NONE")
	_ok(D.choose_entry_tool(2, 0.0, true, true, true, false) == T.FRAG, "combat + occupants>=2 -> FRAG")
	_ok(D.choose_entry_tool(0, D.FRAG_HEAT, true, true, true, false) == T.FRAG, "combat + heat -> FRAG")
	_ok(D.choose_entry_tool(1, 0.0, true, true, true, false) == T.FLASH, "1 occupant, low heat -> FLASH")
	_ok(D.choose_entry_tool(3, 9.0, false, true, true, false) == T.FLASH, "not combat -> FLASH")
	_ok(D.choose_entry_tool(1, 0.0, true, true, false, false) == T.FRAG, "no flash, combat, occ>=1 -> FRAG")
	_ok(D.choose_entry_tool(0, 0.0, true, true, false, false) == T.NONE, "no flash, no occupants -> NONE")
	_ok(D.choose_entry_tool(3, 9.0, true, false, true, false) == T.FLASH, "no frag -> FLASH")
	_ok(D.choose_entry_tool(3, 9.0, true, false, false, false) == T.NONE, "nothing -> NONE")

	print("== pick_hold_cover")
	var hc := [{"pos": Vector3(5, 0, 0), "protects": false}, {"pos": Vector3(3, 0, 0), "protects": false}]
	_ok(Drills.pick_hold_cover(Vector3.ZERO, hc, 10.0, 6.0) == 1, "no protects -> nearest")
	hc = [{"pos": Vector3(3, 0, 0), "protects": false}, {"pos": Vector3(7, 0, 0), "protects": true}]
	_ok(Drills.pick_hold_cover(Vector3.ZERO, hc, 10.0, 6.0) == 1, "protects farther (diff 4 < penalty 6) wins")
	hc = [{"pos": Vector3(1, 0, 0), "protects": false}, {"pos": Vector3(9, 0, 0), "protects": true}]
	_ok(Drills.pick_hold_cover(Vector3.ZERO, hc, 10.0, 6.0) == 0, "protects farther (diff 8 > penalty 6) loses")
	hc = [{"pos": Vector3(12, 0, 0), "protects": true}, {"pos": Vector3(0, 0, 11), "protects": false}]
	_ok(Drills.pick_hold_cover(Vector3.ZERO, hc, 10.0, 6.0) == -1, "all beyond max_d -> -1")
	_ok(Drills.pick_hold_cover(Vector3.ZERO, [], 10.0, 6.0) == -1, "empty -> -1")

	print("== known_threats")
	print("  (skipped: needs live SquadBot nodes; covered by the scenario smoke run)")

	print("RESULT: %d checks, %d failed" % [_checks, _fails])
	print("TEST_ROOM_ENTRY: %s" % ("PASS" if _fails == 0 else "FAIL"))
	quit(0 if _fails == 0 else 1)
