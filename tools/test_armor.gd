extends SceneTree
## Phase 2a tests: armour / skill profiles.
##   Godot --path . --script res://tools/test_armor.gd        (windowed so the run can be watched)
## 1. ArmorProfiles.get_profile merges "inherit"
## 2. empty profile -> stats identical to pre-2a (fixed 0.50 plate threshold, 100% coverage)
## 3. SWAT plate vs DMR 0.60: blocked ~70% (+-5%, 2000 seeded samples); AP 0.75 always penetrates
## 4. conscript: first chest hit always causes bleeding
## 5. reaction: conscript does not fire earlier than 0.9 s after seeing a new target
## 6. profile wiring in RaidManager (SWAT roles, enemy profiles, HQ roles), AP officer, rear coverage flag

const L3 := "res://data/scenarios/l3_garrison.tres"
const BOT_SCENE := preload("res://scenes/units/squad_bot.tscn")
const SAMPLES := 2000

var _fails := 0
var _checks := 0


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


func _wait_built(mgr: RaidManager) -> void:
	var guard := 0
	while not mgr.is_built and guard < 900:
		await physics_frame
		guard += 1
	await _frames(3)


func _bots(units: Node, team_id: int) -> Array[SquadBot]:
	var out: Array[SquadBot] = []
	for n in units.get_children():
		if n is SquadBot and (n as SquadBot).team == team_id:
			out.append(n as SquadBot)
	return out


## Fires SAMPLES chest hits with the given penetration at a fresh-plated bot; returns the number blocked by a plate.
func _chest_samples(b: SquadBot, pen: float, n: int = SAMPLES) -> int:
	var blocked := 0
	for _i in n:
		b.torso_plate_left = 3
		b.torso_hits = 0
		b.hp = b.max_hp
		b.bleeding = false
		b.bleed_timer = 0.0
		var before := b.torso_plate_left
		b.take_anatomical_hit(AnatomicalHitbox.BodyPart.TORSO, b.global_position + Vector3(0, 1.1, 0), Vector3(0, 0, 1), null, pen)
		if b.torso_plate_left < before:
			blocked += 1
	b.torso_hits = 0
	b.bleeding = false
	return blocked


func _make_standalone(team_id: int, role_i: int, profile: String) -> SquadBot:
	var sb := BOT_SCENE.instantiate() as SquadBot
	sb.team = team_id
	sb.role = role_i
	sb.bot_name = "T"
	sb.armor_profile = profile
	sb._apply_role_stats()
	return sb


func _run() -> void:
	# 1 ---------------------------------------------------------------------------------------------
	print("  profile merge ...")
	var sw := ArmorProfiles.get_profile("swat")
	var br := ArmorProfiles.get_profile("swat_breacher")
	var mk := ArmorProfiles.get_profile("swat_marksman")
	_ok(int(br["plates"]) == 3 and is_equal_approx(float(br["helmet_deflect"]), 0.55), "swat_breacher override")
	_ok(is_equal_approx(float(br["plate_rating"]), float(sw["plate_rating"])) and is_equal_approx(float(br["spread_mult"]), 0.8) and br["reaction"] == sw["reaction"], "swat_breacher inherits swat")
	_ok(is_equal_approx(float(mk["helmet_deflect"]), 0.35) and int(mk["plates"]) == 2 and is_equal_approx(float(mk["plate_coverage"]), 0.7), "swat_marksman merge")
	var off := ArmorProfiles.get_profile("officer")
	var vet := ArmorProfiles.get_profile("veteran")
	_ok(is_equal_approx(float(off["ap_rounds_chance"]), 1.0) and is_equal_approx(float(vet["ap_rounds_chance"]), 0.0), "officer AP chance")
	_ok(int(off["plates"]) == 1 and is_equal_approx(float(off["plate_rating"]), 0.5) and off["reaction"] == vet["reaction"], "officer inherits veteran")
	_ok(ArmorProfiles.get_profile("nope").is_empty(), "unknown profile should be empty")
	for key in ["swat", "swat_breacher", "swat_marksman", "conscript", "guard", "veteran", "officer"]:
		var p := ArmorProfiles.get_profile(key)
		for field in ["helmet_deflect", "plates", "plate_coverage", "plate_rating", "spread_mult", "reaction", "suppression_resist_add", "bandage_mult", "ap_rounds_chance"]:
			_ok(p.has(field), "%s missing %s" % [key, field])
		_ok(not p.has("inherit"), key + " still has inherit")

	# 2 ---------------------------------------------------------------------------------------------
	print("  empty profile regression ...")
	for team_id in [0, 1]:
		for role_i in SquadBot.Role.values():
			var sb := _make_standalone(team_id, role_i, "")
			var rn: String = SquadBot.Role.keys()[role_i]
			var cs := SwatClasses.get_spec(rn)
			var unit_swat: bool = team_id == 0
			var tag := "[t%d %s] " % [team_id, rn]
			var want_helm := clampf(float(cs.get("helmet_deflect", 0.30)) + (0.10 if unit_swat else 0.0), 0.0, 0.85)
			_ok(is_equal_approx(sb.helmet_deflect, want_helm), tag + "helmet_deflect %.3f != %.3f" % [sb.helmet_deflect, want_helm])
			_ok(sb.torso_plate_left == int(cs.get("torso_plate_hits", 0)), tag + "plates changed")
			_ok(is_equal_approx(sb.plate_rating, 0.50) and is_equal_approx(sb.plate_coverage, 1.0), tag + "plate rating/coverage")
			_ok(is_equal_approx(sb.spread_mult, 1.0) and is_equal_approx(sb.base_spread, float(sb._weapon_spec.get("base_spread", 0.03))), tag + "spread changed")
			_ok(is_equal_approx(sb.suppression_resist, float(cs.get("suppression_resist", 0.0))), tag + "suppression_resist changed")
			_ok(is_equal_approx(sb.bandage_time, SquadBot.BANDAGE_TIME * float(cs.get("bandage_time_mult", 1.0))), tag + "bandage_time changed")
			_ok(is_equal_approx(sb.armor_pen, float(sb._weapon_spec.get("armor_pen", 0.25))) and not sb.has_ap_rounds, tag + "armor_pen changed")
			_ok(sb.reaction_max == 0.0, tag + "reaction delay active")
			sb.free()

	# scene -----------------------------------------------------------------------------------------
	var scene := (load("res://scenes/camp_raid.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	var mgr := scene.get_node("RaidManager") as RaidManager
	await _wait_built(mgr)
	mgr.load_preset(2)
	await physics_frame
	await _wait_built(mgr)
	var units := scene.get_node("Units")
	mgr.spawn_units(true)
	await _frames(3)
	var swats := _bots(units, 0)
	var enemies := _bots(units, 1)

	# 6 (wiring) ------------------------------------------------------------------------------------
	print("  raid profile wiring ...")
	var seen_profiles := {}
	for b in swats:
		var want := "swat_breacher" if b.role == SquadBot.Role.BREACHER else ("swat_marksman" if b.role == SquadBot.Role.MARKSMAN else "swat")
		_ok(b.armor_profile == want, "%s (%s) profile %s != %s" % [b.bot_name, SquadBot.Role.keys()[b.role], b.armor_profile, want])
		var p := ArmorProfiles.get_profile(want)
		_ok(b.torso_plate_left == int(p["plates"]) and is_equal_approx(b.helmet_deflect, float(p["helmet_deflect"])), b.bot_name + " plates/helmet from profile")
		_ok(is_equal_approx(b.plate_rating, 0.70) and is_equal_approx(b.plate_coverage, 0.70), b.bot_name + " plate rating/coverage")
		_ok(b.reaction_min >= 0.3 - 0.001 and b.reaction_max <= 0.5 + 0.001, b.bot_name + " reaction")
	var ap_count := 0
	for b in enemies:
		var meta_p := String(b.get_meta("profile", ""))
		seen_profiles[meta_p] = int(seen_profiles.get(meta_p, 0)) + 1
		_ok(b.armor_profile == meta_p, "%s profile %s != meta %s" % [b.bot_name, b.armor_profile, meta_p])
		if String(b.get_meta("group", "")) == "hq" and b.role == SquadBot.Role.SUPPORT:
			_ok(meta_p == "veteran", "%s HQ SUPPORT but profile %s" % [b.bot_name, meta_p])
		if meta_p == "officer":
			_ok(b.has_ap_rounds and b.armor_pen >= 0.75 - 0.0001, b.bot_name + " officer without AP")
			ap_count += 1
		else:
			_ok(not b.has_ap_rounds, b.bot_name + " non-officer with AP")
		if meta_p == "conscript" or meta_p == "guard":
			_ok(b.torso_plate_left == 0 and b.role != SquadBot.Role.SUPPORT, "%s %s should have no plates / no LMG" % [b.bot_name, meta_p])
	print("    enemy profiles: ", seen_profiles, "  AP officers: ", ap_count)
	_ok(ap_count >= 1, "no officer found")
	var tower_dmr: SquadBot = null
	for b in enemies:
		if String(b.get_meta("group", "")) == "tower":
			tower_dmr = b
			break
	if tower_dmr != null:
		_ok(tower_dmr.armor_pen < 0.70, "tower DMR pen %.2f should be < SWAT plate rating 0.70 (unless AP)" % tower_dmr.armor_pen)

	# 3 ---------------------------------------------------------------------------------------------
	print("  plate coverage statistics ...")
	var target: SquadBot = null
	for b in swats:
		if b.role == SquadBot.Role.RIFLEMAN:
			target = b
			break
	var dmr_pen := float(WeaponSpecs.get_spec("dmr")["armor_pen"])
	_ok(is_equal_approx(dmr_pen, 0.60), "dmr armor_pen changed: %.2f" % dmr_pen)
	seed(20260101)
	var blocked := _chest_samples(target, dmr_pen)
	var rate := float(blocked) / SAMPLES
	print("    SWAT vs DMR 0.60: %.1f%% blocked (%d/%d)" % [rate * 100.0, blocked, SAMPLES])
	_ok(absf(rate - 0.70) <= 0.05, "SWAT plate block rate %.3f not within 0.70 +- 0.05" % rate)
	var ap_blocked := _chest_samples(target, 0.75)
	_ok(ap_blocked == 0, "AP 0.75 was stopped %d times by a SWAT plate" % ap_blocked)
	var ar_blocked := _chest_samples(target, float(WeaponSpecs.get_spec("ar")["armor_pen"]))
	_ok(absf(float(ar_blocked) / SAMPLES - 0.70) <= 0.05, "SWAT vs AR block rate %.3f" % (float(ar_blocked) / SAMPLES))
	# veteran plate rating is 0.50: a 0.60 round penetrates, a 0.25 round is stopped ~70%
	var vet_bot: SquadBot = null
	for b in enemies:
		if b.armor_profile == "veteran":
			vet_bot = b
			break
	if vet_bot != null:
		_ok(_chest_samples(vet_bot, 0.60, 300) == 0, "veteran plate stopped a 0.60 round")
		var vr := float(_chest_samples(vet_bot, 0.25)) / SAMPLES
		_ok(absf(vr - 0.70) <= 0.05, "veteran plate block rate %.3f" % vr)
	# legacy profile ("") bot: fixed 0.50 threshold and full coverage
	var legacy := enemies[0]
	var saved_profile := legacy.armor_profile
	legacy.armor_profile = ""
	legacy.reapply_armor_profile()
	_ok(_chest_samples(legacy, 0.45, 500) == 500, "legacy bot: pen 0.45 not always blocked")
	_ok(_chest_samples(legacy, 0.50, 500) == 0, "legacy bot: pen 0.50 should penetrate")
	legacy.armor_profile = saved_profile
	legacy.reapply_armor_profile()
	# rear coverage flag halves coverage
	target.rear_coverage_penalty = true
	target.rotation = Vector3.ZERO # facing -Z; Vector3(0,0,1) travels toward +Z = came from the front... flip for rear
	var front := 0
	var rear := 0
	seed(77)
	for _i in 1000:
		target.torso_plate_left = 3
		target.torso_hits = 0
		target.hp = target.max_hp
		target.take_anatomical_hit(AnatomicalHitbox.BodyPart.TORSO, target.global_position, Vector3(0, 0, 1), null, 0.6)
		front += 1 if target.torso_plate_left < 3 else 0
		target.torso_plate_left = 3
		target.torso_hits = 0
		target.hp = target.max_hp
		target.take_anatomical_hit(AnatomicalHitbox.BodyPart.TORSO, target.global_position, Vector3(0, 0, -1), null, 0.6)
		rear += 1 if target.torso_plate_left < 3 else 0
	target.torso_hits = 0
	target.bleeding = false
	target.rear_coverage_penalty = false
	print("    rear flag: front %.1f%%, rear %.1f%%" % [front / 10.0, rear / 10.0])
	_ok(absf(front / 1000.0 - 0.70) <= 0.05 and absf(rear / 1000.0 - 0.35) <= 0.05, "rear coverage penalty front %d rear %d" % [front, rear])

	# 4 ---------------------------------------------------------------------------------------------
	print("  conscript first chest hit ...")
	var cons: SquadBot = null
	for b in enemies:
		if b.armor_profile == "conscript":
			cons = b
			break
	_ok(cons != null, "no conscript in camp")
	if cons != null:
		var all_bleed := true
		for pen in [0.0, 0.05, 0.25, 0.60, 0.75]:
			cons.torso_hits = 0
			cons.hp = cons.max_hp
			cons.bleeding = false
			cons.torso_plate_left = int(cons.torso_plate_left)
			cons.take_anatomical_hit(AnatomicalHitbox.BodyPart.TORSO, cons.global_position, Vector3(0, 0, 1), null, pen)
			all_bleed = all_bleed and cons.bleeding and cons.torso_hits == 1
			cons.torso_hits = 0
			cons.hp = cons.max_hp
			cons.bleeding = false
		_ok(cons.torso_plate_left == 0 and all_bleed, "conscript first chest hit did not always bleed (plates %d)" % cons.torso_plate_left)

	scene.queue_free()
	await _frames(2)

	# 5 ---------------------------------------------------------------------------------------------
	print("  reaction delay ...")
	for prof in ["conscript", "guard", "swat", ""]:
		var t_first := await _first_shot_time(prof)
		var rmin := float(ArmorProfiles.get_profile(prof).get("reaction", [0.0, 0.0])[0]) if prof != "" else 0.0
		print("    %-9s first shot %.2f s after spawn (reaction min %.2f)" % [prof if prof != "" else "(none)", t_first, rmin])
		_ok(t_first >= 0.0, "%s never fired" % prof)
		if prof == "conscript":
			_ok(t_first >= 0.9, "conscript fired after %.2f s < 0.9 s" % t_first)
		if prof == "guard":
			_ok(t_first >= 0.6, "guard fired after %.2f s < 0.6 s" % t_first)

	print("")
	print("RESULT: %d checks, %d failed" % [_checks, _fails])
	print("TEST_ARMOR: %s" % ("PASS" if _fails == 0 else "FAIL"))
	quit(0 if _fails == 0 else 1)


## Builds a bare arena (floor + shooter + stationary victim 15 m ahead), returns the game time until the shooter's
## first round. Returns -1.0 if it never fires within 6 s. The same time includes perception latency, so it is a
## lower bound for "time after seeing the target" only in the other direction: the check is >= reaction min.
func _first_shot_time(profile: String) -> float:
	var arena := Node3D.new()
	root.add_child(arena)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80.0, 1.0, 80.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	arena.add_child(floor_body)
	var projectiles := Node3D.new()
	var vfx := Node3D.new()
	arena.add_child(projectiles)
	arena.add_child(vfx)
	seed(99)

	var shooter := BOT_SCENE.instantiate() as SquadBot
	shooter.team = 1
	shooter.role = SquadBot.Role.RIFLEMAN
	shooter.bot_name = "RS"
	shooter.armor_profile = profile
	shooter.position = Vector3(0.0, 0.05, 0.0)
	shooter.rotation.y = 0.0 # faces -Z
	arena.add_child(shooter)
	shooter.setup(1, "RS", SquadBot.Role.RIFLEMAN, null, null, projectiles, vfx)
	var victim := BOT_SCENE.instantiate() as SquadBot
	victim.team = 0
	victim.role = SquadBot.Role.RIFLEMAN
	victim.bot_name = "RV"
	victim.position = Vector3(0.0, 0.05, -15.0)
	arena.add_child(victim)
	victim.setup(0, "RV", SquadBot.Role.RIFLEMAN, null, null, projectiles, vfx)
	victim.set_ready_hold(true)
	shooter._burst_pause = 0.0
	shooter.set_ready_hold(false)
	var start_ammo := shooter.ammo
	var t := 0.0
	var result := -1.0
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	while t < 6.0:
		await physics_frame
		t += dt
		if shooter.ammo < start_ammo:
			result = t
			break
	arena.queue_free()
	await _frames(2)
	return result
