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
	_ok(SwatDoctrine.dim() == 27, "dim() == 27 (got %d)" % SwatDoctrine.dim())
	var ev0 := ed.to_vector()
	var ev1 := SwatDoctrine.from_vector(ev0).to_vector()
	var eerr := 0.0
	for i in ev0.size():
		eerr = maxf(eerr, absf(ev0[i] - ev1[i]))
	_ok(eerr < 1e-5, "round-trip with new genes error %.8f < 1e-5" % eerr)
	var old_v := PackedFloat32Array()
	old_v.resize(12)
	old_v.fill(0.5)
	var od := SwatDoctrine.from_vector(old_v)
	_ok(od.elev_priority == 0.0 and od.elev_suppress_time == 0.0, "12-element vector -> new genes 0")

	print("== ammo logistics (P9.14)")
	_ok(AmmoLogistics.is_low(29, 30) and not AmmoLogistics.is_low(30, 30) and AmmoLogistics.is_low(0, 30), "is_low: below one full magazine")
	_ok(AmmoLogistics.split_rounds(60, 30) == [30, 30], "split_rounds 60/30 -> [30, 30]")
	_ok(AmmoLogistics.split_rounds(45, 30) == [30, 15], "split_rounds 45/30 -> [30, 15]")
	_ok(AmmoLogistics.split_rounds(7, 30) == [7], "split_rounds 7/30 -> [7]")
	_ok(AmmoLogistics.split_rounds(0, 30).is_empty() and AmmoLogistics.split_rounds(-5, 30).is_empty(), "split_rounds <= 0 -> []")
	var dn := [
		{"dist": 3.0, "spares": 3, "rounds": 90, "caliber_ok": true, "safe": true},
		{"dist": 2.0, "spares": 1, "rounds": 200, "caliber_ok": true, "safe": true},
		{"dist": 2.0, "spares": 4, "rounds": 200, "caliber_ok": false, "safe": true},
		{"dist": 2.0, "spares": 4, "rounds": 200, "caliber_ok": true, "safe": false},
		{"dist": 9.0, "spares": 4, "rounds": 200, "caliber_ok": true, "safe": true},
		{"dist": 4.0, "spares": 2, "rounds": 120, "caliber_ok": true, "safe": true},
	]
	_ok(AmmoLogistics.pick_donor(dn, 5.0) == 5, "pick_donor: filters dist/spares/caliber/unsafe, picks most rounds")
	_ok(AmmoLogistics.pick_donor(dn, 3.5) == 0, "pick_donor: smaller range excludes the better donor")
	_ok(AmmoLogistics.pick_donor(dn, 1.0) == -1 and AmmoLogistics.pick_donor([], 5.0) == -1, "pick_donor: none -> -1")
	var dt := [{"dist": 4.0, "spares": 2, "rounds": 60, "caliber_ok": true, "safe": true}, {"dist": 2.0, "spares": 2, "rounds": 60, "caliber_ok": true, "safe": true}]
	_ok(AmmoLogistics.pick_donor(dt, 5.0) == 1, "pick_donor: tie on rounds -> nearer")
	var cp := [
		{"dist": 10.0, "rounds": 60, "caliber_ok": true, "claimed": false},
		{"dist": 2.0, "rounds": 0, "caliber_ok": true, "claimed": false},
		{"dist": 3.0, "rounds": 60, "caliber_ok": true, "claimed": true},
		{"dist": 4.0, "rounds": 60, "caliber_ok": false, "claimed": false},
		{"dist": 25.0, "rounds": 60, "caliber_ok": true, "claimed": false},
		{"dist": 6.0, "rounds": 30, "caliber_ok": true, "claimed": false},
	]
	_ok(AmmoLogistics.pick_corpse(cp, 15.0) == 5, "pick_corpse: filters rounds/claimed/caliber/dist, picks nearest")
	_ok(AmmoLogistics.pick_corpse(cp, 5.0) == -1 and AmmoLogistics.pick_corpse([], 15.0) == -1, "pick_corpse: none -> -1")
	var ad := SwatDoctrine.new()
	_ok(ad.ammo_share_range == 0.0 and ad.ammo_scav_range == 0.0, "ammo genes default to 0")
	var av := PackedFloat32Array()
	av.resize(14)
	av.fill(0.5)
	var ad2 := SwatDoctrine.from_vector(av)
	_ok(ad2.ammo_share_range == 0.0 and ad2.ammo_scav_range == 0.0, "14-element vector -> ammo genes 0")

	print("== rear guard (P9.15)")
	var rd := SwatDoctrine.new()
	_ok(rd.rear_guard_r == 0.0, "rear_guard_r defaults to 0")
	rd.apply_overrides({"rear_guard_r": 99})
	_ok(is_equal_approx(rd.rear_guard_r, 15.0), "rear_guard_r 99 clamps to 15")
	var rv := PackedFloat32Array()
	rv.resize(16)
	rv.fill(0.5)
	_ok(SwatDoctrine.from_vector(rv).rear_guard_r == 0.0, "16-element vector -> rear_guard_r 0")
	_ok(SwatDoctrine.dim() == 27, "dim() == 27")
	var SBD = Drills.StackBreachDrill
	_ok(SBD.pick_rear_guard([2.0, 9.0, 5.0], -1) == 1, "pick_rear_guard: farthest from the door")
	_ok(SBD.pick_rear_guard([2.0, 9.0, 5.0], 1) == 2, "pick_rear_guard: skips the flasher")
	_ok(SBD.pick_rear_guard([4.0], 0) == 0, "pick_rear_guard: only the flasher -> flasher")
	_ok(SBD.pick_rear_guard([], -1) == -1, "pick_rear_guard: empty -> -1")

	print("== yard secure (P9.16)")
	var yd := SwatDoctrine.new()
	_ok(yd.yard_secure_max == 0.0, "yard_secure_max defaults to 0")
	yd.apply_overrides({"yard_secure_max": 99})
	_ok(is_equal_approx(yd.yard_secure_max, 30.0), "yard_secure_max 99 clamps to 30")
	var yv := PackedFloat32Array()
	yv.resize(17)
	yv.fill(0.5)
	_ok(SwatDoctrine.from_vector(yv).yard_secure_max == 0.0, "17-element vector -> yard_secure_max 0")
	_ok(SwatDoctrine.dim() == 27, "dim() == 27 (yard)")
	var yrect := Rect2(0.0, 0.0, 100.0, 100.0)
	var yrooms: Array[AABB] = [AABB(Vector3(10.0, 0.0, 10.0), Vector3(10.0, 5.0, 10.0))]
	var ycen := Vector3(50.0, 0.0, 50.0)
	var ypts: Array = [Vector3(150.0, 1.0, 50.0), Vector3(15.0, 1.0, 15.0), Vector3(50.0, 1.0, 95.0), Vector3(60.0, 1.0, 50.0)]
	var yres := RaidCommander.filter_yard_threats(ypts, yrect, yrooms, ycen, 20.0)
	_ok(yres.size() == 1 and yres[0] == Vector3(60.0, 1.0, 50.0), "filter_yard_threats: outside rect / in room / too far dropped, valid kept (got %d)" % yres.size())
	_ok(RaidCommander.filter_yard_threats([], yrect, yrooms, ycen, 20.0).is_empty(), "filter_yard_threats: empty -> empty")

	print("== room exposure (P9.17)")
	var xd := SwatDoctrine.new()
	_ok(xd.w_exposure == 0.0, "w_exposure defaults to 0")
	xd.apply_overrides({"w_exposure": 99})
	_ok(is_equal_approx(xd.w_exposure, 30.0), "w_exposure 99 clamps to 30")
	var xv := PackedFloat32Array()
	xv.resize(18)
	xv.fill(0.5)
	_ok(SwatDoctrine.from_vector(xv).w_exposure == 0.0, "18-element vector -> w_exposure 0")
	_ok(SwatDoctrine.dim() == 27, "dim() == 27 (exposure)")
	_ok(is_equal_approx(RaidCommander.room_score(20.0, 2.0, 10.0), 40.0), "room_score(20, 2, 10) == 40")
	_ok(RaidCommander.pick_room_index([10.0, 20.0], [0, 0], 10.0) == 0, "pick_room_index: no exposure -> nearest")
	_ok(RaidCommander.pick_room_index([10.0, 20.0], [2, 0], 10.0) == 1, "pick_room_index: exposed near room loses")
	_ok(RaidCommander.pick_room_index([10.0, 20.0], [2, 0], 0.0) == 0, "pick_room_index: w=0 ignores exposure")
	_ok(RaidCommander.pick_room_index([10.0, 10.0], [0, 0], 5.0) == 0, "pick_room_index: tie -> lower index")
	_ok(RaidCommander.pick_room_index([], [], 5.0) == -1, "pick_room_index: empty -> -1")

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

	print("== doctrine v2 (P9.18 C)")
	var vd := SwatDoctrine.new()
	_ok(SwatDoctrine.dim() == 27, "dim() == 27 (v2)")
	_ok(vd.room_start_dist == RaidCommander.ROOM_START_DIST, "room_start_dist default == RaidCommander.ROOM_START_DIST")
	_ok(vd.drill_trigger_dist == RaidCommander.DRILL_TRIGGER_DIST, "drill_trigger_dist default == const")
	_ok(vd.secure_max == RaidCommander.SECURE_MAX, "secure_max default == const")
	_ok(vd.secure_quiet == RaidCommander.SECURE_QUIET, "secure_quiet default == const")
	_ok(vd.screen_min_dist == Drills.StackBreachDrill.SCREEN_MIN_DIST, "screen_min_dist default == const")
	_ok(vd.resmoke_cd == Drills.StackBreachDrill.RESMOKE_CD, "resmoke_cd default == const")
	_ok(vd.bound_timeout == FireteamLeader.BOUND_TIMEOUT, "bound_timeout default == const")
	_ok(vd.cohesion_factor == FireteamLeader.COHESION_FACTOR, "cohesion_factor default == const")
	var gnames: Array = []
	for g in SwatDoctrine.GENES:
		gnames.append(g[0])
	for dead in ["suppress_bias", "frag_min_targets_x2", "stealth_patience", "prio_officer", "prio_threat_ally"]:
		_ok(not gnames.has(dead), "dead gene removed: %s" % dead)
	_ok(gnames.slice(gnames.size() - 8) == ["room_start_dist", "drill_trigger_dist", "secure_max", "secure_quiet", "screen_min_dist", "resmoke_cd", "bound_timeout", "cohesion_factor"], "8 new genes at the end of GENES, in order")
	var rv2 := SwatDoctrine.from_vector(vd.to_vector())
	_ok(is_equal_approx(rv2.room_start_dist, 45.0) and is_equal_approx(rv2.cohesion_factor, 2.5) and is_equal_approx(rv2.bound_timeout, 7.0), "v2 round-trip keeps defaults")
	var ftd := FireteamLeader.new()
	_ok(ftd.bound_timeout == FireteamLeader.BOUND_TIMEOUT and ftd.cohesion_factor == FireteamLeader.COHESION_FACTOR, "FireteamLeader defaults == consts")
	var d2 := SwatDoctrine.new()
	d2.bound_timeout = 10.0
	d2.cohesion_factor = 3.5
	ftd.apply_doctrine(d2)
	_ok(is_equal_approx(ftd.bound_timeout, 10.0) and is_equal_approx(ftd.cohesion_factor, 3.5), "apply_doctrine assigns bound_timeout and cohesion_factor")
	var sd := SwatDoctrine.new()
	sd.apply_overrides({"room_start_dist": 20})
	_ok(is_equal_approx(sd.room_start_dist, 20.0), "room_start_dist override 20 -> 20")
	sd.apply_overrides({"room_start_dist": 100})
	_ok(is_equal_approx(sd.room_start_dist, 60.0), "room_start_dist 100 clamps to 60")

	print("RESULT: %d checks, %d failed" % [_checks, _fails])
	print("TEST_TUNING: %s" % ("PASS" if _fails == 0 else "FAIL"))
	quit(0 if _fails == 0 else 1)
