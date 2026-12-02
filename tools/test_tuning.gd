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

	print("RESULT: %d checks, %d failed" % [_checks, _fails])
	print("TEST_TUNING: %s" % ("PASS" if _fails == 0 else "FAIL"))
	quit(0 if _fails == 0 else 1)
