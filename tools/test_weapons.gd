extends SceneTree
## Phase 1b tests: suppressed weapons, raid loadouts, NVG vision, gunshot noise radius.
##   Godot --path . --script res://tools/test_weapons.gd        (windowed so the run can be watched)
## 1. every spec has noise_radius > 0; _sd variants: noise < 50% of base and suppressed == true
## 2. gunshot from ar_sd at 20 m does not wake a dormant barrack bot; ar does
## 3. raid SWAT get the loadout table; default (5v5-style) bots are unchanged
## 4. night + NVG: SWAT vision >= 0.95 x base, enemy = 0.5 x base
## 5. suppressor model + weaker muzzle flash

const L3 := "res://data/scenarios/l3_garrison.tres"
const BOT_SCENE := preload("res://scenes/units/squad_bot.tscn")
const BASE_OF := {"ar_sd": "ar", "dmr_sd": "dmr", "smg_sd": "smg", "pistol_sd": "pistol"}
const RAID_TABLE := {
	"BREACHER": {"w": "shotgun", "side": "pistol_sd", "frag": 0, "smoke": 0, "flash": 2, "breach": 2, "nvg": true},
	"RIFLEMAN": {"w": "ar_sd", "side": "pistol_sd", "frag": 2, "smoke": 0, "flash": 1, "breach": 0, "nvg": true},
	"SUPPORT": {"w": "ar_lmg", "side": "pistol_sd", "frag": 1, "smoke": 2, "flash": 0, "breach": 0, "nvg": true},
	"MARKSMAN": {"w": "dmr_sd", "side": "pistol_sd", "frag": 0, "smoke": 0, "flash": 0, "breach": 0, "nvg": true},
	"MEDIC": {"w": "smg_sd", "side": "pistol_sd", "frag": 0, "smoke": 2, "flash": 0, "breach": 0, "nvg": true},
}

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


func _run() -> void:
	# 1 ---------------------------------------------------------------------------------------------
	print("  specs ...")
	for key in WeaponSpecs.SPECS:
		var spec: Dictionary = WeaponSpecs.SPECS[key]
		_ok(float(spec.get("noise_radius", 0.0)) > 0.0, "%s: noise_radius missing" % key)
		_ok(WeaponSpecs.noise_radius(key) == float(spec["noise_radius"]), "%s: noise_radius() helper mismatch" % key)
		_ok(spec.has("suppressed"), "%s: suppressed flag missing" % key)
	for sd in BASE_OF:
		var base: String = BASE_OF[sd]
		_ok(WeaponSpecs.noise_radius(sd) < 0.5 * WeaponSpecs.noise_radius(base), "%s noise %.1f not < 50%% of %s %.1f" % [sd, WeaponSpecs.noise_radius(sd), base, WeaponSpecs.noise_radius(base)])
		_ok(WeaponSpecs.is_suppressed(sd), sd + " not suppressed")
		_ok(not WeaponSpecs.is_suppressed(base), base + " should not be suppressed")
		_ok(WeaponSpecs.model_kind(sd) == WeaponSpecs.model_kind(base), sd + " model_kind differs from base")
	var exp_noise := {"ar": 34.0, "ar_lmg": 40.0, "dmr": 45.0, "shotgun": 34.0, "smg": 28.0, "smg_cqb": 28.0, "pistol": 24.0,
		"ar_sd": 12.0, "dmr_sd": 15.0, "smg_sd": 8.0, "pistol_sd": 6.0}
	for k in exp_noise:
		_ok(is_equal_approx(WeaponSpecs.noise_radius(k), exp_noise[k]), "%s noise_radius %.1f != %.1f" % [k, WeaponSpecs.noise_radius(k), exp_noise[k]])
	_ok(int(WeaponSpecs.get_spec("shotgun")["spare_mags"]) == 4, "shotgun spare_mags != 4")
	_ok(is_equal_approx(float(WeaponSpecs.get_spec("ar_sd")["damage"]), 22.0) and is_equal_approx(float(WeaponSpecs.get_spec("ar_sd")["projectile_speed"]), 55.0) and is_equal_approx(float(WeaponSpecs.get_spec("ar_sd")["suppression_power"]), 0.8), "ar_sd overrides wrong")
	_ok(is_equal_approx(float(WeaponSpecs.get_spec("dmr_sd")["damage"]), 32.0) and is_equal_approx(float(WeaponSpecs.get_spec("dmr_sd")["projectile_speed"]), 68.0), "dmr_sd overrides wrong")
	_ok(is_equal_approx(float(WeaponSpecs.get_spec("ar")["damage"]), 24.0) and is_equal_approx(float(WeaponSpecs.get_spec("ar")["projectile_speed"]), 60.0), "base ar changed")
	# default weapon keys unchanged
	for role in ["RIFLEMAN", "BREACHER", "SUPPORT", "MARKSMAN", "MEDIC"]:
		var want := {"RIFLEMAN": "ar", "BREACHER": "shotgun", "SUPPORT": "ar_lmg", "MARKSMAN": "dmr", "MEDIC": "smg"}[role] as String
		_ok(SwatClasses.default_weapon_for(role, "swat") == want, "default swat weapon for %s changed" % role)
		_ok(SwatClasses.default_weapon_for(role, "soldier") == want, "default soldier weapon for %s changed" % role)
		_ok(SwatClasses.default_weapon_for(role, "swat", "default") == want, "explicit default loadout for %s changed" % role)

	# scene -----------------------------------------------------------------------------------------
	var scene := (load("res://scenes/camp_raid.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	var mgr := scene.get_node("RaidManager") as RaidManager
	await _wait_built(mgr)
	mgr.load_preset(2)
	await physics_frame
	await _wait_built(mgr)
	var units := scene.get_node("Units")

	# 3 ---------------------------------------------------------------------------------------------
	print("  loadouts ...")
	mgr.spawn_units(true)
	await _frames(3)
	var swats := _bots(units, 0)
	var enemies := _bots(units, 1)
	_ok(swats.size() == 8, "expected 8 SWAT, got %d" % swats.size())
	var seen_roles := {}
	for b in swats:
		var rn: String = SquadBot.Role.keys()[b.role]
		seen_roles[rn] = true
		var t: Dictionary = RAID_TABLE[rn]
		_ok(b.loadout_mode == "raid", b.bot_name + " loadout_mode != raid")
		_ok(b.weapon_model == t["w"], "%s (%s) weapon %s != %s" % [b.bot_name, rn, b.weapon_model, t["w"]])
		_ok(b.sidearm_model == t["side"], "%s sidearm %s" % [b.bot_name, b.sidearm_model])
		_ok(b.frags_left == t["frag"] and b.smokes_left == t["smoke"] and b.flashbangs_left == t["flash"] and b.breach_charges_left == t["breach"], "%s gear F%d S%d FB%d B%d" % [b.bot_name, b.frags_left, b.smokes_left, b.flashbangs_left, b.breach_charges_left])
		_ok(b.has_nvg == t["nvg"], b.bot_name + " nvg flag")
		if rn == "BREACHER":
			_ok(b.spare_mags.size() == 4, "breacher shotgun spare mags %d != 4" % b.spare_mags.size())
		var sup_expected := WeaponSpecs.is_suppressed(b.weapon_model)
		_ok((b._weapon_node != null and b._weapon_node.get_node_or_null("Suppressor") != null) == sup_expected, "%s suppressor model presence != %s" % [b.bot_name, sup_expected])
	_ok(seen_roles.size() == 5, "raid roles covered: %d/5" % seen_roles.size())
	var defaults := {"RIFLEMAN": "ar", "BREACHER": "shotgun", "SUPPORT": "ar_lmg", "MARKSMAN": "dmr", "MEDIC": "smg"}
	for b in enemies:
		var rn2: String = SquadBot.Role.keys()[b.role]
		_ok(b.loadout_mode == "default", b.bot_name + " enemy loadout_mode != default")
		_ok(b.weapon_model == defaults[rn2], "enemy %s weapon %s != %s" % [b.bot_name, b.weapon_model, defaults[rn2]])
		_ok(not b.has_nvg and b.frags_left == 0 and b.smokes_left == 0 and b.breach_charges_left == 0, b.bot_name + " enemy has raid gear")
		_ok(b._weapon_node != null and b._weapon_node.get_node_or_null("Suppressor") == null, b.bot_name + " enemy weapon has suppressor")
	# standalone default bot (5v5 style, no RaidManager)
	for role_i in SquadBot.Role.values():
		var sb := BOT_SCENE.instantiate() as SquadBot
		sb.team = 0
		sb.role = role_i
		sb.bot_name = "T"
		sb._apply_role_stats()
		_ok(sb.loadout_mode == "default" and sb.weapon_model == defaults[SquadBot.Role.keys()[role_i]] and not sb.has_nvg and sb.sidearm_model == "pistol", "default-mode SWAT %s changed" % SquadBot.Role.keys()[role_i])
		sb.free()
	# sidearm swap uses the suppressed pistol
	var rifle: SquadBot = null
	for b in swats:
		if b.role == SquadBot.Role.RIFLEMAN:
			rifle = b
			break
	rifle._switch_to_sidearm()
	_ok(rifle.weapon_model == "pistol_sd" and rifle.using_sidearm, "sidearm switch did not pick pistol_sd")
	_ok(is_equal_approx(float(rifle._weapon_spec["noise_radius"]), 6.0), "pistol_sd noise on sidearm != 6")
	await _frames(2)
	_ok(rifle._weapon_node.get_node_or_null("Suppressor") != null, "pistol_sd has no suppressor model")
	# 5
	var flash_ok := true
	var fx_probe := ImpactVFX.spawn(scene.get_node("VFX"), Vector3.ZERO, Vector3.UP, ImpactVFX.Kind.MUZZLE_FLASH, Color.WHITE, 0.3)
	var fx_full := ImpactVFX.spawn(scene.get_node("VFX"), Vector3.ZERO, Vector3.UP, ImpactVFX.Kind.MUZZLE_FLASH)
	flash_ok = fx_probe._flash_mesh != null and fx_full._flash_mesh != null and is_equal_approx((fx_probe._flash_mesh.mesh as SphereMesh).radius, 0.3 * (fx_full._flash_mesh.mesh as SphereMesh).radius)
	_ok(flash_ok, "suppressed muzzle flash is not 30% of normal")
	fx_probe.queue_free()
	fx_full.queue_free()

	# 2 ---------------------------------------------------------------------------------------------
	print("  gunshot noise / dormant wake ...")
	var sleeper: SquadBot = null
	for b in enemies:
		if b.dormant:
			sleeper = b
			break
	_ok(sleeper != null, "no dormant barrack bot found")
	if sleeper != null:
		var shooter: SquadBot = swats[0]
		shooter.global_position = sleeper.global_position + Vector3(20.0, 0.0, 0.0)
		# Phase 2: with a garrison a heard shot no longer wakes the sleeper at once, it starts a wake countdown (_wake_delay >= 0).
		for key in ["ar_sd", "ar", "pistol_sd", "dmr_sd", "dmr"]:
			sleeper.set_dormant(true)
			sleeper._wake_delay = -1.0
			shooter.weapon_model = key
			shooter._apply_weapon_stats()
			shooter._emit_gunshot_audio()
			var woke := (not sleeper.dormant) or sleeper._wake_delay >= 0.0
			var should := WeaponSpecs.noise_radius(key) >= 20.0
			_ok(woke == should, "%s at 20 m: woke=%s expected %s" % [key, woke, should])
		# just inside radius for the suppressed rifle still wakes
		shooter.global_position = sleeper.global_position + Vector3(10.0, 0.0, 0.0)
		sleeper.set_dormant(true)
		shooter.weapon_model = "ar_sd"
		shooter._apply_weapon_stats()
		sleeper._wake_delay = -1.0
		shooter._emit_gunshot_audio()
		_ok((not sleeper.dormant) or sleeper._wake_delay >= 0.0, "ar_sd at 10 m should be heard (radius 12)")
		sleeper.set_dormant(true)
		sleeper._wake_delay = -1.0

	# 4 ---------------------------------------------------------------------------------------------
	print("  night vision ...")
	for tod in ["night", "dusk", "day"]:
		var cfg := (load(L3) as CampConfig).clone()
		cfg.time_of_day = tod
		mgr.set_config(cfg)
		await physics_frame
		await _wait_built(mgr)
		mgr.spawn_units(true)
		await _frames(3)
		var mult := cfg.get_vision_multiplier()
		var want_swat := maxf(mult, 0.95)
		for b in _bots(units, 0):
			var base := float(SwatClasses.get_spec(SquadBot.Role.keys()[b.role]).get("vision_range", 48.0))
			_ok(b.vision_range >= 0.95 * base - 0.001 and is_equal_approx(b.vision_range, base * want_swat), "[%s] SWAT %s vision %.1f vs base %.1f" % [tod, b.bot_name, b.vision_range, base])
		for b in _bots(units, 1):
			var base2 := float(SwatClasses.get_spec(SquadBot.Role.keys()[b.role]).get("vision_range", 48.0))
			_ok(is_equal_approx(b.vision_range, base2 * mult), "[%s] enemy %s vision %.1f vs base %.1f x %.2f" % [tod, b.bot_name, b.vision_range, base2, mult])
		print("    %s: mult %.2f -> SWAT x%.2f, enemy x%.2f" % [tod, mult, want_swat, mult])

	# short live run to watch the suppressed weapons work
	print("  live run (3 s) ...")
	mgr.start_live()
	await _frames(180)
	print("    alive SWAT %d, enemy %d" % [mgr.get_alive(0), mgr.get_alive(1)])

	scene.queue_free()
	await _frames(2)
	print("")
	print("RESULT: %d checks, %d failed" % [_checks, _fails])
	print("TEST_WEAPONS: %s" % ("PASS" if _fails == 0 else "FAIL"))
	quit(0 if _fails == 0 else 1)
