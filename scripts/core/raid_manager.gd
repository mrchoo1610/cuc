class_name RaidManager
extends Node
## Điều phối thao trường Camp Raid (Phase 1): dựng trại từ CampConfig, spawn 8 SWAT vs N địch bằng AI
## SquadBot hiện có (Preview / Live test). Cài đủ interface mà SquadBot / projectile / flashbang gọi
## trên "battle manager". Chưa có AI chiến dịch (Phase 2+).

signal camp_built
signal event_logged(message: String)

const BOT_SCENE := preload("res://scenes/units/squad_bot.tscn")
const PRESET_PATHS: Array[String] = [
	"res://data/scenarios/l1_outpost.tres",
	"res://data/scenarios/l2_camp.tres",
	"res://data/scenarios/l3_garrison.tres",
	"res://data/scenarios/l4_fortress.tres",
]
const DEFAULT_PRESET := 2
const OPENING_FIRE_DELAY := 4.0
const STALEMATE_START := 20.0
const STALEMATE_TIMEOUT := 90.0
const GROUP_ORDER: Array[String] = ["tower", "gate", "patrol", "barrack", "hq"]
const UI_LOD_DIST := 45.0 # overhead labels hidden beyond this camera distance (Phase 1a)
const LOS_CACHE_FRAMES := 15 # 0.25 s at 60 Hz
const ANIM_LOD_MID := 35.0
const ANIM_LOD_FAR := 60.0
const ANIM_LOD_MID_INTERVAL := 3 # 20 Hz poses beyond ANIM_LOD_MID
const ANIM_LOD_FAR_INTERVAL := 6 # 10 Hz poses beyond ANIM_LOD_FAR / off-screen
const COVER_SEARCH_RADIUS := 45.0
const NVG_VISION_FLOOR := 0.95 # vision multiplier floor for bots with has_nvg

## Time-of-day vision multiplier is applied to every bot (both teams). Off only for tools/perf_raid.gd step-by-step measurements.
static var apply_vision_mult := true
## Phase 2a: asymmetric armour/skill profiles (SWAT vs conscript/guard/veteran/officer). Off = pre-2a behaviour
## (class-based armour, HQ SUPPORT roles); tools/lethality_report.gd uses it for the BEFORE run.
static var use_armor_profiles := true

@export var config: CampConfig

var is_built := false
var is_live := false
var _building := false
var units_spawned := false

var _cfg: CampConfig = null
var _preset_index := DEFAULT_PRESET
var _coordinators: Dictionary = {}
var _idle_time := 0.0
var _shots := 0
var _hits := 0
var _ricochets := 0
var _suppressions := 0
var _kills := 0
var _events_count: Dictionary = {}
var _overlay_on := false
var _roofs_on := true
var _hud_timer := 0.0
var _anim_tuning = null

@onready var _camp: EnemyCamp = get_node_or_null("../EnemyCamp") as EnemyCamp
@onready var _units_root: Node3D = get_node_or_null("../Units") as Node3D
@onready var _projectiles_root: Node3D = get_node_or_null("../Projectiles") as Node3D
@onready var _vfx_root: Node3D = get_node_or_null("../VFX") as Node3D
@onready var _hud: RaidHUD = get_node_or_null("../HUD") as RaidHUD
@onready var _env_node: WorldEnvironment = get_node_or_null("../WorldEnvironment") as WorldEnvironment
@onready var _sun: DirectionalLight3D = get_node_or_null("../DirectionalLight3D") as DirectionalLight3D
@onready var _fill: DirectionalLight3D = get_node_or_null("../SkyFillLight") as DirectionalLight3D


func _ready() -> void:
	if _env_node and _env_node.environment:
		_env_node.environment = _env_node.environment.duplicate()
	if config == null:
		config = load(PRESET_PATHS[DEFAULT_PRESET]) as CampConfig
	else:
		for i in PRESET_PATHS.size():
			if (load(PRESET_PATHS[i]) as CampConfig).preset_name == config.preset_name:
				_preset_index = i
	_cfg = config.clone()
	SquadBot.los_cache_frames = LOS_CACHE_FRAMES
	if SquadBot.opt_level >= 3:
		SquadBot.cover_search_radius = COVER_SEARCH_RADIUS
	call_deferred("rebuild")


func _exit_tree() -> void:
	# Leave SquadBot statics as BattleManager / DemoManager expect them.
	SquadBot.los_cache_frames = 0
	SquadBot.cover_search_radius = 1.0e9
	SquadBot.clear_caches()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match (event as InputEventKey).keycode:
		KEY_R:
			reseed()
		KEY_1:
			load_preset(0)
		KEY_2:
			load_preset(1)
		KEY_3:
			load_preset(2)
		KEY_4:
			load_preset(3)
		KEY_T:
			toggle_overlay()
		KEY_H:
			toggle_roofs()
		KEY_P:
			spawn_units(true)
		KEY_SPACE:
			start_live()
		KEY_TAB:
			get_tree().change_scene_to_file("res://scenes/demo_range.tscn")


# =================================================================================================
# Public control API
# =================================================================================================
func get_camp() -> EnemyCamp:
	return _camp


func get_active_config() -> CampConfig:
	return _cfg


func load_preset(index: int) -> void:
	_preset_index = clampi(index, 0, PRESET_PATHS.size() - 1)
	_cfg = (load(PRESET_PATHS[_preset_index]) as CampConfig).clone()
	rebuild()


func set_config(cfg: CampConfig) -> void:
	_cfg = cfg
	rebuild()


func reseed() -> void:
	_cfg.seed = randi() % 1000000
	rebuild()


func rebuild() -> void:
	if _building:
		return
	_building = true
	is_built = false
	_clear_units()
	if _camp == null:
		push_error("RaidManager: EnemyCamp node not found")
		_building = false
		return
	_apply_time_of_day(_cfg.time_of_day)
	await _camp.build_camp(_cfg)
	_camp.set_cover_overlay(_overlay_on)
	_camp.set_roofs_visible(_roofs_on)
	_building = false
	is_built = true
	_log("Camp built: %s (seed %d)" % [_cfg.preset_name, _cfg.seed])
	camp_built.emit()
	_refresh_hud()


func toggle_overlay() -> void:
	_overlay_on = not _overlay_on
	if _camp:
		_camp.set_cover_overlay(_overlay_on)
	if _units_root:
		for n in _units_root.get_children():
			if n is SquadBot:
				(n as SquadBot).set_tactical_overlay(_overlay_on)


func toggle_roofs() -> void:
	_roofs_on = not _roofs_on
	if _camp:
		_camp.set_roofs_visible(_roofs_on)


## Preview: spawn đủ địch + SWAT tại điểm spawn, đứng yên (ready_hold).
func spawn_units(hold: bool = true) -> void:
	if not is_built or _camp == null:
		return
	_clear_units()
	_coordinators = {0: SquadCoordinator.new(0), 1: SquadCoordinator.new(1)}
	_idle_time = 0.0
	_shots = 0
	_hits = 0
	_ricochets = 0
	_suppressions = 0
	_kills = 0
	_events_count.clear()
	_spawn_enemies(hold)
	_spawn_swat(hold)
	units_spawned = true
	is_live = not hold
	_log("Preview: %d enemies, %d SWAT" % [get_alive(1), get_alive(0)])
	_refresh_hud()


## Live test: bỏ ready_hold, AI hiện có đánh nhau.
func start_live() -> void:
	if not units_spawned:
		spawn_units(true)
	for n in _units_root.get_children():
		if n is SquadBot and (n as SquadBot).is_alive():
			(n as SquadBot).set_ready_hold(false)
	is_live = true
	_idle_time = 0.0
	_log("Live test started")


func get_alive(team_id: int) -> int:
	var c := 0
	if _units_root == null:
		return 0
	for n in _units_root.get_children():
		if n is SquadBot and (n as SquadBot).team == team_id and (n as SquadBot).is_alive():
			c += 1
	return c


func get_unit_count(team_id: int) -> int:
	var c := 0
	if _units_root == null:
		return 0
	for n in _units_root.get_children():
		if n is SquadBot and (n as SquadBot).team == team_id:
			c += 1
	return c


# =================================================================================================
# Spawning
# =================================================================================================
func _enemy_role(group: String, idx_in_group: int, profile: String = "") -> SquadBot.Role:
	match group:
		"tower":
			return SquadBot.Role.MARKSMAN
		"hq":
			# Phase 2a: only veterans carry the LMG; conscripts/guards/officers are plain riflemen.
			if use_armor_profiles and profile != "veteran":
				return SquadBot.Role.RIFLEMAN
			return SquadBot.Role.SUPPORT if idx_in_group % 2 == 0 else SquadBot.Role.RIFLEMAN
	return SquadBot.Role.RIFLEMAN


## Armour profile for a SWAT role (Phase 2a).
static func swat_profile_for(role: SquadBot.Role) -> String:
	match role:
		SquadBot.Role.BREACHER:
			return "swat_breacher"
		SquadBot.Role.MARKSMAN:
			return "swat_marksman"
	return "swat"


func _spawn_enemies(hold: bool) -> void:
	var counters := {}
	var n := 0
	for sp in _camp.get_enemy_spawns():
		var group: String = sp["group"]
		var gi := int(counters.get(group, 0))
		counters[group] = gi + 1
		n += 1
		var eprofile := String(sp["profile"])
		var bot := _make_bot(1, _enemy_role(group, gi, eprofile), "E%03d-%s" % [n, group.substr(0, 3)], sp["pos"] as Vector3, float(sp["yaw"]), hold, eprofile)
		bot.set_meta("group", group)
		if group == "barrack" and SquadBot.opt_level >= 6:
			bot.set_dormant(true) # sleeping troops wake on gunshot / hit / radio / proximity
		bot.set_meta("group_id", int(sp["group_id"]))
		bot.set_meta("profile", String(sp["profile"]))


func _spawn_swat(hold: bool) -> void:
	var ins: Array[Dictionary] = _camp.get_swat_insertions()
	if ins.is_empty():
		return
	var total := _cfg.swat_count
	var per_team := [(total + 1) / 2, total / 2]
	var roles_a: Array[SquadBot.Role] = [SquadBot.Role.BREACHER, SquadBot.Role.RIFLEMAN, SquadBot.Role.MEDIC, SquadBot.Role.MARKSMAN]
	var roles_b: Array[SquadBot.Role] = [SquadBot.Role.BREACHER, SquadBot.Role.RIFLEMAN, SquadBot.Role.MEDIC, SquadBot.Role.SUPPORT]
	for t in 2:
		var spot: Dictionary = ins[t] if t < ins.size() else ins[0]
		var base: Vector3 = spot["pos"]
		var yaw: float = spot["yaw"]
		var right := Vector3(cos(yaw), 0.0, -sin(yaw)) # local +X of a node rotated by yaw
		var roles := roles_a if t == 0 else roles_b
		var cnt: int = per_team[t]
		for i in cnt:
			var off := (float(i) - float(cnt - 1) * 0.5) * 1.7
			var p := NavigationServer3D.map_get_closest_point(_camp.get_navigation_map(), base + right * off)
			_make_bot(0, roles[i % roles.size()], "S%d-%d" % [t + 1, i + 1], p, yaw, hold)


## Trình tự spawn giống BattleManager._spawn_squad (team/role/name đặt trước add_child, rồi setup()).
func _make_bot(team_id: int, role: SquadBot.Role, bot_name: String, pos: Vector3, yaw: float, hold: bool, profile: String = "") -> SquadBot:
	var bot := BOT_SCENE.instantiate() as SquadBot
	bot.position = pos
	bot.rotation.y = yaw
	bot.team = team_id
	bot.role = role
	bot.bot_name = bot_name
	if team_id == 0:
		bot.loadout_mode = "raid" # SWAT raid kit (suppressed weapons, grenades, NVG) - Phase 1b
		if use_armor_profiles:
			profile = swat_profile_for(role)
	if use_armor_profiles and ArmorProfiles.has_profile(profile):
		bot.armor_profile = profile
	if SquadBot.opt_level >= 7:
		bot.ui_lod_dist = UI_LOD_DIST
	bot.anim_lod_pacing = SquadBot.opt_level >= 8
	_units_root.add_child(bot)
	bot.setup(team_id, bot_name, role, self, _camp, _projectiles_root, _vfx_root)
	if apply_vision_mult:
		var vmult := _cfg.get_vision_multiplier()
		if bot.has_nvg:
			vmult = maxf(vmult, NVG_VISION_FLOOR) # night-vision goggles: SWAT keep (almost) full vision at night/dusk
		bot.vision_range *= vmult
	if SquadBot.opt_level >= 8:
		bot.set_anim_tuning(_get_anim_tuning())
	bot._burst_pause = OPENING_FIRE_DELAY
	bot.set_tactical_overlay(_overlay_on)
	bot.set_ready_hold(hold)
	return bot


## Animation tuning copy with tighter LOD distances for the 120 m map seen from above (original .tres untouched).
func _get_anim_tuning():
	if _anim_tuning == null:
		_anim_tuning = BotAnimator.default_tuning().duplicate()
		_anim_tuning.lod_mid_dist = ANIM_LOD_MID
		_anim_tuning.lod_far_dist = ANIM_LOD_FAR
		_anim_tuning.lod_mid_interval = ANIM_LOD_MID_INTERVAL
		_anim_tuning.lod_far_interval = ANIM_LOD_FAR_INTERVAL
	return _anim_tuning


func _clear_units() -> void:
	units_spawned = false
	is_live = false
	SquadBot.clear_caches()
	for root in [_units_root, _projectiles_root, _vfx_root]:
		if root == null:
			continue
		for c in (root as Node).get_children():
			(root as Node).remove_child(c)
			c.queue_free()


# =================================================================================================
# Lighting by time of day
# =================================================================================================
func _apply_time_of_day(tod: String) -> void:
	var env: Environment = _env_node.environment if _env_node else null
	match tod:
		"night":
			if _sun:
				_sun.light_energy = 0.25
				_sun.light_color = Color(0.55, 0.65, 1.0)
			if _fill:
				_fill.light_energy = 0.08
			if env:
				env.ambient_light_color = Color(0.10, 0.14, 0.28)
				env.ambient_light_energy = 0.55
				env.fog_light_color = Color(0.10, 0.14, 0.26)
		"dusk":
			if _sun:
				_sun.light_energy = 0.9
				_sun.light_color = Color(1.0, 0.74, 0.52)
				_sun.rotation_degrees = Vector3(-25.0, 40.0, 0.0)
			if _fill:
				_fill.light_energy = 0.18
			if env:
				env.ambient_light_color = Color(0.56, 0.52, 0.58)
				env.ambient_light_energy = 0.55
				env.fog_light_color = Color(0.80, 0.58, 0.42) # warm, not grey
		_:
			if _sun:
				_sun.light_energy = 1.65
				_sun.light_color = Color(1.0, 0.94, 0.85)
			if _fill:
				_fill.light_energy = 0.32
			if env:
				env.ambient_light_color = Color(0.62, 0.7, 0.82)
				env.ambient_light_energy = 0.65
				env.fog_light_color = Color(0.6, 0.67, 0.75)
	if _sun:
		_sun.directional_shadow_max_distance = 160.0
	if env:
		env.fog_density = 0.0015


# =================================================================================================
# "Battle manager" interface used by SquadBot / projectile / flashbang
# =================================================================================================
func get_coordinator(team_id: int) -> SquadCoordinator:
	return _coordinators.get(team_id, null) as SquadCoordinator


func get_stalemate_level() -> float:
	return clampf((_idle_time - STALEMATE_START) / (STALEMATE_TIMEOUT - STALEMATE_START), 0.0, 1.0)


func record_shot(_shooter: Node) -> void:
	_shots += 1


func record_hit(_shooter: Node, _victim: Node) -> void:
	_hits += 1


func record_ricochet(_shooter: Node) -> void:
	_ricochets += 1


func record_suppression(_victim: Node) -> void:
	_suppressions += 1


func record_body_hit(_shooter: Node, _victim: Node, part_label: String, _effect_label: String) -> void:
	if part_label != "BANDAGE":
		_idle_time = 0.0


func record_kill(killer: Node, victim: Node) -> void:
	_kills += 1
	var k := (killer as SquadBot).bot_name if killer is SquadBot else "Stray Fire"
	var v := (victim as SquadBot).bot_name if victim is SquadBot else "Unit"
	_log("%s eliminated %s" % [k, v])
	if get_alive(1) == 0 and units_spawned:
		_log("Camp cleared!")
	elif get_alive(0) == 0 and units_spawned:
		_log("SWAT eliminated")


func record_event(bot: Node, type: String, _data: Dictionary = {}) -> void:
	_events_count[type] = int(_events_count.get(type, 0)) + 1
	if type == "flashbang_thrown" or type == "sidearm_drawn":
		_log("%s: %s" % [(bot as SquadBot).bot_name if bot is SquadBot else "Unit", type])


func _physics_process(delta: float) -> void:
	if not is_live:
		return
	for coord in _coordinators.values():
		if coord is SquadCoordinator:
			(coord as SquadCoordinator).tick(delta)
	_idle_time += delta


func _process(delta: float) -> void:
	_hud_timer += delta
	if _hud_timer >= 0.25:
		_hud_timer = 0.0
		_refresh_hud()


# =================================================================================================
# HUD
# =================================================================================================
func _log(msg: String) -> void:
	event_logged.emit(msg)
	if _hud:
		_hud.push_event(msg)


## Remaining SWAT grenades / charges (display only; Phase 1b).
func _swat_kit_line() -> String:
	var frags := 0
	var smokes := 0
	var flashes := 0
	var charges := 0
	var nvg := 0
	if _units_root:
		for n in _units_root.get_children():
			if n is SquadBot and (n as SquadBot).team == 0:
				var b := n as SquadBot
				frags += b.frags_left
				smokes += b.smokes_left
				flashes += b.flashbangs_left
				charges += b.breach_charges_left
				nvg += 1 if b.has_nvg else 0
	return "SWAT kit  Frag %d  Smoke %d  Flash %d  Breach %d  NVG %d" % [frags, smokes, flashes, charges, nvg]


func _refresh_hud() -> void:
	if _hud == null or _camp == null or _cfg == null:
		return
	var groups := {}
	for sp in _camp.get_enemy_spawns():
		groups[sp["group"]] = int(groups.get(sp["group"], 0)) + 1
	var parts: Array[String] = []
	for g in GROUP_ORDER:
		parts.append("%s %d" % [g, int(groups.get(g, 0))])
	var lines: Array[String] = []
	lines.append("CAMP RAID - %s   [seed %d]   %s" % [_cfg.preset_name, _cfg.seed, _cfg.time_of_day])
	lines.append("Enemies planned: %d  (%s)" % [_camp.get_enemy_spawns().size(), ", ".join(parts)])
	lines.append("Cover: %d   Rooms: %d   Gates: %d   Insertions: %d   Overwatch: %d" % [
		_camp.get_cover_points().size(), _camp.get_rooms().size(), _camp.get_gates().size(),
		_camp.get_swat_insertions().size(), _camp.get_overwatch_points().size()])
	lines.append("FPS: %d   Physics: %.2f ms" % [Engine.get_frames_per_second(), Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0])
	lines.append("Alive  SWAT: %d/%d   Enemy: %d/%d   %s" % [get_alive(0), get_unit_count(0), get_alive(1), get_unit_count(1), "LIVE" if is_live else ("PREVIEW" if units_spawned else "no units")])
	lines.append("Shots %d  Hits %d  Kills %d" % [_shots, _hits, _kills])
	lines.append(_swat_kit_line())
	lines.append("")
	lines.append("[R] new seed  [1-4] preset  [T] overlay  [H] roofs")
	lines.append("[P] preview units  [Space] live test  [Tab] demo range")
	lines.append("[WASD] pan  [Q/E] rotate  [wheel] zoom")
	_hud.set_info("\n".join(lines))
