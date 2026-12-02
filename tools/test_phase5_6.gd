extends SceneTree
## Phase 5 & 6 pure unit tests:
## 1. SwatDoctrine to_vector/from_vector round-trip (< 1e-5) & range clamp
## 2. ESOptimizer convergence on 10D sphere (< 1e-3 in 200 gens)
##   Godot --headless --path . -s res://tools/test_phase5_6.gd

var _checks := 0
var _fails := 0


func _init() -> void:
	call_deferred("_run")


func _ok(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		print("  FAIL: ", msg)


func _run() -> void:
	print("== 1. SwatDoctrine round-trip & clamp")
	var d := SwatDoctrine.new()
	d.w_stealth = 2.75
	d.bound_length = 11.4
	d.peel_threshold = 6.2
	d.u_frag = 2.1
	var v := d.to_vector()
	_ok(v.size() == SwatDoctrine.dim(), "vector dim=%d" % v.size())
	var d2 := SwatDoctrine.from_vector(v)
	var v2 := d2.to_vector()
	var max_err := 0.0
	for i in v.size():
		max_err = maxf(max_err, absf(v[i] - v2[i]))
	_ok(max_err < 1e-5, "round-trip max_err=%.8f < 1e-5" % max_err)

	var v_oob := PackedFloat32Array()
	v_oob.resize(SwatDoctrine.dim())
	v_oob.fill(2.5)
	var d_hi := SwatDoctrine.from_vector(v_oob)
	_ok(is_equal_approx(d_hi.w_stealth, 5.0) and is_equal_approx(d_hi.bound_length, 15.0), "upper clamp")
	v_oob.fill(-1.0)
	var d_lo := SwatDoctrine.from_vector(v_oob)
	_ok(is_equal_approx(d_lo.w_stealth, 0.0) and is_equal_approx(d_lo.bound_length, 3.0), "lower clamp")

	print("== 2. ESOptimizer 10D sphere convergence")
	var es := ESOptimizer.new(10, 16, 4, 0.5, false)
	var start_m := PackedFloat32Array()
	start_m.resize(10)
	start_m.fill(2.0)
	es.set_mean(start_m)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for _g in 200:
		var pop := es.ask(rng)
		var fits := PackedFloat32Array()
		fits.resize(pop.size())
		for i in pop.size():
			var s := 0.0
			for j in 10:
				s += pop[i][j] * pop[i][j]
			fits[i] = -s
		es.tell(pop, fits)
	var sphere_err := -es.best_fitness
	print("  10D sphere error after 200 gens: %.6f" % sphere_err)
	_ok(sphere_err < 1e-3, "ES 10D sphere < 1e-3 (got %.6f)" % sphere_err)

	print("RESULT: %d checks, %d failed" % [_checks, _fails])
	print("TEST_PHASE5_6: ", "PASS" if _fails == 0 else "FAIL")
	quit(0 if _fails == 0 else 1)
