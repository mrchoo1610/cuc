extends SceneTree
## Phase 9 tests: doctrine override parsing / applying and vector round-trip (pure functions, no scene).
##   Godot --headless --path . --script res://tools/test_tuning.gd

var _fails := 0
var _checks := 0


func _init() -> void:
	call_deferred("_run")


func _ok(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		print("  FAIL: ", msg)


func _run() -> void:
	print("== parse_overrides")
	_ok(SwatDoctrine.parse_overrides("").is_empty(), "empty string -> empty dict")
	var p := SwatDoctrine.parse_overrides("aggression:0.9")
	_ok(p.size() == 1 and is_equal_approx(float(p["aggression"]), 0.9), "one pair")
	p = SwatDoctrine.parse_overrides("aggression:0.9,bound_length:12, w_risk : 2.5")
	_ok(p.size() == 3 and is_equal_approx(float(p["bound_length"]), 12.0) and is_equal_approx(float(p["w_risk"]), 2.5), "several pairs (whitespace tolerated)")
	p = SwatDoctrine.parse_overrides("aggression,w_risk:abc,:3,bound_length:9")
	_ok(p.size() == 1 and p.has("bound_length"), "malformed entries skipped (got %s)" % str(p))

	print("== apply_overrides")
	var d := SwatDoctrine.new()
	var errs := d.apply_overrides({"aggression": 0.9, "bound_length": 10.0})
	_ok(errs.is_empty() and is_equal_approx(d.aggression, 0.9) and is_equal_approx(d.bound_length, 10.0), "sets values")
	errs = d.apply_overrides({"aggression": 5.0, "bound_length": -3.0, "w_risk": 99.0})
	_ok(errs.is_empty(), "clamped values are not errors")
	_ok(is_equal_approx(d.aggression, 1.0), "clamp above max (aggression 1.0)")
	_ok(is_equal_approx(d.bound_length, 3.0), "clamp below min (bound_length 3.0)")
	_ok(is_equal_approx(d.w_risk, 5.0), "clamp above max (w_risk 5.0)")
	var before := d.to_vector()
	errs = d.apply_overrides({"nope": 1.0})
	_ok(errs.size() == 1 and errs[0].contains("nope"), "unknown gene -> error string")
	var after := d.to_vector()
	var same := true
	for i in before.size():
		if before[i] != after[i]:
			same = false
	_ok(same, "unknown gene leaves the doctrine unchanged")

	print("== vector round-trip")
	var base := SwatDoctrine.new()
	var rt := SwatDoctrine.from_vector(base.to_vector())
	var v0 := base.to_vector()
	var v1 := rt.to_vector()
	_ok(v0.size() == SwatDoctrine.dim(), "to_vector size == dim()")
	var max_err := 0.0
	for i in v0.size():
		max_err = maxf(max_err, absf(v0[i] - v1[i]))
	_ok(max_err < 1e-5, "round-trip error %.8f < 1e-5" % max_err)

	print("== SWAT skill profile (S1)")
	var sw := ArmorProfiles.get_profile("swat_marksman")
	_ok(float(sw.get("recoil_ctrl", 1.0)) < 1.0, "SWAT profiles (inherited) have trained recoil control")
	_ok(float(sw["spread_mult"]) < float(ArmorProfiles.get_profile("veteran")["spread_mult"]), "SWAT spread tighter than veteran")
	_ok(not ArmorProfiles.get_profile("conscript").has("recoil_ctrl"), "enemy profiles unchanged (no recoil_ctrl)")

	print("== elevated-target genes (B3)")
	var ed := SwatDoctrine.new()
	_ok(ed.elev_priority == 0.0 and ed.elev_suppress_time == 0.0, "new genes default to 0")
	ed.apply_overrides({"elev_priority": 50})
	_ok(is_equal_approx(ed.elev_priority, 30.0), "elev_priority 50 clamps to 30")
	ed.apply_overrides({"elev_suppress_time": 12})
	_ok(is_equal_approx(ed.elev_suppress_time, 12.0), "elev_suppress_time 12 kept")
	_ok(SwatDoctrine.dim() == 19, "dim() == 19 (got %d)" % SwatDoctrine.dim())
	var ev0 := ed.to_vector()
	var ev1 := SwatDoctrine.from_vector(ev0).to_vector()
	var eerr := 0.0
	for i in ev0.size():
		eerr = maxf(eerr, absf(ev0[i] - ev1[i]))
	_ok(eerr < 1e-5, "round-trip with new genes error %.8f < 1e-5" % eerr)
	var old_v := PackedFloat32Array()
	old_v.resize(17)
	old_v.fill(0.5)
	var od := SwatDoctrine.from_vector(old_v)
	_ok(od.elev_priority == 0.0 and od.elev_suppress_time == 0.0, "17-element vector -> new genes 0")

	print("== GateAssaultDrill ELEV_SUPPRESS (B3)")
	var ph: Dictionary = Drills.GateAssaultDrill.Phase
	_ok(ph.has("ELEV_SUPPRESS"), "Phase.ELEV_SUPPRESS exists")
	_ok(ph["SET_SUPPORT"] + 1 == ph["ELEV_SUPPRESS"] and ph["ELEV_SUPPRESS"] + 1 == ph["SMOKE"], "ELEV_SUPPRESS sits between SET_SUPPORT and SMOKE")
	var o_a := Node.new()
	var o_b := Node.new()
	var o_c := Node.new()
	var seen := {o_a: 10.0, o_b: 3.0, o_c: 9.0}
	var th := Drills.GateAssaultDrill.elev_threats(seen, 12.0, 6.0)
	_ok(th.size() == 2 and th.has(o_a) and th.has(o_c) and not th.has(o_b), "elev_threats filters by time window")
	o_c.free()
	th = Drills.GateAssaultDrill.elev_threats(seen, 12.0, 6.0)
	_ok(th.size() == 1 and th.has(o_a), "elev_threats drops freed keys")
	_ok(Drills.GateAssaultDrill.elev_threats({}, 12.0, 6.0).is_empty(), "elev_threats of empty dict is empty")
	o_a.free()
	o_b.free()

	print("RESULT: %d checks, %d failed" % [_checks, _fails])
	print("TEST_TUNING: %s" % ("PASS" if _fails == 0 else "FAIL"))
	quit(0 if _fails == 0 else 1)
