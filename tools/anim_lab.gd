extends SceneTree
## Animation lab (Phase 0): renders a clip pose (or full golden suite) from front / right / top
## and saves PNGs to user://anim_lab/ (or custom directory).
##   Single: Godot --path . --script tools/anim_lab.gd -- <Anim> <time_s> <prefix> [swat|soldier] [ar|smg] [sling]
##   Add "handsup" to preview the surrender arm layer (UpperBodyModifier.hands_up).
##   Golden: Godot --path . --script tools/anim_lab.gd -- --golden [out_dir]
## Needs a window (not --headless). Output folder: Project > Open User Data Folder > anim_lab.

const GOLDEN_SHOTS := [
	["idle", "Idle", 0.5, false, "swat", "ar"],
	["walk", "Walk", 0.35, false, "swat", "ar"],
	["jog_fwd", "Jog_Fwd", 0.25, false, "swat", "ar"],
	["sprint", "Sprint", 0.20, false, "swat", "ar"],
	["crouch_idle", "Crouch_Idle", 0.5, false, "swat", "ar"],
	["crouch_fwd", "Crouch_Fwd", 0.4, false, "swat", "ar"],
	["crawl_idle", "Crawl_Idle", 0.5, false, "swat", "ar"],
	["crawl_fwd", "Crawl_Fwd", 0.4, false, "swat", "ar"],
	["rifle_aim", "Rifle_Aim", 0.0, false, "swat", "ar"],
	["soldier_smg_aim", "Rifle_Aim_SMG", 0.0, false, "soldier", "smg"],
	["soldier_smg_sling", "Bandage", 0.3, true, "soldier", "smg"],
	["rifle_sprint", "Rifle_Sprint", 0.16, false, "swat", "ar"],
	["rifle_peek_l", "Rifle_Peek_L", 0.0, false, "swat", "ar"],
	["rifle_peek_r", "Rifle_Peek_R", 0.0, false, "swat", "ar"],
	["rifle_aim_crawl", "Rifle_Aim_Crawl", 0.0, false, "swat", "ar"],
	["rifle_aim_inj", "Rifle_Aim_Injured", 0.5, false, "swat", "ar"],
	["rifle_shoot", "Rifle_Shoot", 0.07, false, "swat", "ar"],
	["rifle_reload_mid", "Rifle_Reload", 0.75, false, "swat", "ar"],
	["bandage_sling", "Bandage", 0.3, true, "swat", "ar"],
	["hit_chest", "Hit_Chest", 0.15, false, "swat", "ar"],
	["dodge_left", "Dodge_Left", 0.35, false, "swat", "ar"],
	["death01", "Death01", 1.2, false, "swat", "ar"],
	["victory", "Celebration", 1.5, true, "swat", "ar"],
]

var ch: Node3D
var ap: AnimationPlayer
var cam: Camera3D
var an: BotAnimator
var step := 0
var views := [
	["front", Vector3(0, 1.3, 3.0), Vector3(0, 1.15, 0)],
	["right", Vector3(-3.0, 1.3, 0), Vector3(0, 1.15, 0)],
	["top", Vector3(0, 4.2, 0.01), Vector3(0, 1.15, 0)],
]
var _jobs: Array = []
var _job_idx := 0
var _out_dir := "user://anim_lab"
var _sub_step := 0


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var unit := "swat"
	var weapon := "ar"

	if a.has("--golden"):
		var gi := a.find("--golden")
		_out_dir = a[gi + 1] if gi + 1 < a.size() and not a[gi + 1].begins_with("--") else "user://anim_lab/golden"
		for g in GOLDEN_SHOTS:
			_jobs.append({"prefix": g[0], "anim": g[1], "time": g[2], "sling": g[3], "unit": g[4], "weapon": g[5]})
	else:
		var anim := a[0] if a.size() > 0 else "Rifle_Aim"
		var t := float(a[1]) if a.size() > 1 else 0.0
		var prefix := a[2] if a.size() > 2 else "lab"
		if a.size() > 3: unit = a[3]
		if a.size() > 4: weapon = a[4]
		_jobs.append({"prefix": prefix, "anim": anim, "time": t, "sling": a.has("sling"), "unit": unit, "weapon": weapon})

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.35, 0.4, 0.45)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.8, 0.8, 0.8)
	env.environment = e
	root.add_child(env)
	var l := DirectionalLight3D.new()
	l.rotation_degrees = Vector3(-50, 30, 0)
	root.add_child(l)
	ch = load("res://assets/models/units/%s.glb" % unit).instantiate()
	ch.set_meta("unit_kind", unit)
	ch.set_meta("weapon_kind", weapon)
	root.add_child(ch)
	an = BotAnimator.new()
	an.bind(ch, unit)
	var weapon_node: Node3D = load("res://assets/models/weapons/%s_1.glb" % weapon).instantiate()
	an.attach_weapon(weapon_node, weapon)
	if a.has("handsup"):
		weapon_node.visible = false # a surrendered bot has dropped its weapon
	var use_tree := a.has("--tree")
	ch.get_node("MocapAnimTree").active = use_tree
	if a.has("crawl") or (a.size() > 0 and a[0].begins_with("Crawl_")):
		views = [
			["front", Vector3(0, 0.45, 3.0), Vector3(0, 0.35, 0)],
			["right", Vector3(-3.0, 0.45, 0), Vector3(0, 0.35, 0)],
			["top", Vector3(0, 4.2, 0.01), Vector3(0, 0.35, 0)],
		]
	if use_tree:
		var tree := an.get_animation_tree()
		var crouch := a.has("crouch")
		var crawl := a.has("crawl")
		var pitch := 25.0 if a.has("up") else (-25.0 if a.has("down") else 0.0)
		for _k in 20:
			an.update(0.05, Vector3.ZERO, 4.6, false, crouch, crawl, false, false, false, false, false, false, false, 0.0, pitch, 0.0, 0.0)
			tree.advance(0.05)
	ap = ch.get_node("MocapAnimPlayer")
	if a.has("handsup"):
		an.trigger_surrender(0.0)
		an._upper_mod._hands_up = 1.0
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 2.2
	root.add_child(cam)
	cam.make_current()
	root.size = Vector2i(560, 640)
	DirAccess.make_dir_recursive_absolute(_out_dir)


func _process(_d: float) -> bool:
	step += 1
	if step < 3:
		return false
	if _job_idx >= _jobs.size():
		quit(0)
		return true

	var job: Dictionary = _jobs[_job_idx]
	if _sub_step == 0:
		var req_unit := String(job.get("unit", "swat"))
		var req_weap := String(job.get("weapon", "ar"))
		if ch.get_meta("unit_kind", "") != req_unit or ch.get_meta("weapon_kind", "") != req_weap:
			ch.free()
			ch = load("res://assets/models/units/%s.glb" % req_unit).instantiate()
			ch.set_meta("unit_kind", req_unit)
			ch.set_meta("weapon_kind", req_weap)
			root.add_child(ch)
			an = BotAnimator.new()
			an.bind(ch, req_unit)
			an.attach_weapon(load("res://assets/models/weapons/%s_1.glb" % req_weap).instantiate(), req_weap)
			var use_tree_now := OS.get_cmdline_user_args().has("--tree")
			ch.get_node("MocapAnimTree").active = use_tree_now
			ap = ch.get_node("MocapAnimPlayer")
			if use_tree_now:
				var a := OS.get_cmdline_user_args()
				var crouch := a.has("crouch")
				var crawl := a.has("crawl")
				var pitch := 25.0 if a.has("up") else (-25.0 if a.has("down") else 0.0)
				for _k in 20:
					an.update(0.05, Vector3.ZERO, 4.6, false, crouch, crawl, false, false, false, false, false, false, false, 0.0, pitch, 0.0, 0.0)
					ch.get_node("MocapAnimTree").advance(0.05)
		if not ch.get_node("MocapAnimTree").active:
			ap.play(job["anim"])
			ap.seek(job["time"], true)
			an._update_weapon_sling(1.0, bool(job["sling"]))
			an._update_weapon_sling(1.0, bool(job["sling"]))
	else:
		var view_slot := _sub_step - 1
		var i := view_slot / 3
		var phase := view_slot % 3
		if i < views.size():
			var v: Array = views[i]
			if not ch.get_node("MocapAnimTree").active:
				ap.seek(job["time"], true)
			if phase == 0:
				cam.position = v[1]
				cam.look_at(v[2], Vector3.UP if i < 2 else Vector3(0, 0, -1))
			elif phase == 2:
				var path := "%s/%s_%s.png" % [_out_dir, job["prefix"], v[0]]
				root.get_viewport().get_texture().get_image().save_png(path)
				print("LAB_SHOT ", ProjectSettings.globalize_path(path))
		else:
			_job_idx += 1
			_sub_step = -1
	_sub_step += 1
	return false
