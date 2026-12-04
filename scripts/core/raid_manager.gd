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
## Phase 2: enemy garrison (alert level, duties, QRF, morale, 90 % neutralised win). Off = Phase 2a behaviour
## (every bot released into the 5v5 search AI); tools/lethality_report.gd uses it for the BEFORE run.
## Physics tick rate while a raid scene is loaded (restored on exit). 58 skinned bots cost ~13-17 ms per physics
## step on the reference machine (RTX 2060), so 60 Hz cannot hold 60 FPS in a fight; 30 Hz + physics interpolation
## (enabled in project.godot) did in A/B runs. Tests may set 60 before loading the scene.
static var raid_physics_hz := 30
var _prev_physics_hz := 0
static var use_garrison := true
## Phase 3: SWAT fireteams (formation, bounding overwatch, focus fire; scripts/ai/swat/). Off = Phase 2 behaviour (every SWAT in
## the 5v5 search AI); tools/lethality_report.gd --fireteam=0 uses it for the BEFORE run.
static var use_fireteams := true
## Phase 4: RaidCommander (RECON/INFILTRATE/BREACH/CLEAR/CONSOLIDATE, RaidPlanner, IntelMap, Skills, Stack & Breach).
static var use_commander := true
static var active_doctrine: SwatDoctrine = null
## Doctrine used when nobody set active_doctrine (run_campaign.bat / editor / tests), so live play matches the evals.
## Override from the command line: run_campaign.bat -- --doctrine=res://training/<file>.tres
const DEFAULT_DOCTRINE_PATH := "res://training/baseline_doctrine.tres"
static var doctrine_source := ""
const FIRETEAM_TICK := 0.25 # leader tick period (4 Hz)
const FIRETEAM_WAYPOINT_GAP := 6.0
const FIRETEAM_NAMES: Array[String] = ["Red", "Blue"]
const NEUTRALIZED_WIN_FRACTION := 0.90
const PATROL_FOLLOW_GAP := 2.5 # follower spawns this far behind the leader along the route
const PATROL_FOLLOW_DELAY := 1.2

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
var garrison: CampGarrison = null
var fireteams: Array[FireteamLeader] = []
var commander: RaidCommander = null
var _ft_accum := 0.0
var _ft_overlay: MeshInstance3D = null
var _vision_mode := 0 # 0=OFF, 1=SWAT, 2=ENEMY, 3=BOTH
var _vision_overlay: MeshInstance3D = null
const VISION_MODE_NAMES: Array[String] = ["OFF", "SWAT", "ENEMY", "BOTH"]
## True once >= 90 % of the camp is dead or surrendered (Phase 2 win condition, logged once).
var camp_neutralized := false

@onready var _camp: EnemyCamp = get_node_or_null("../EnemyCamp") as EnemyCamp
@onready var _units_root: Node3D = get_node_or_null("../Units") as Node3D
@onready var _projectiles_root: Node3D = get_node_or_null("../Projectiles") as Node3D
@onready var _vfx_root: Node3D = get_node_or_null("../VFX") as Node3D
@onready var _hud: RaidHUD = get_node_or_null("../HUD") as RaidHUD
@onready var _env_node: WorldEnvironment = get_node_or_null("../WorldEnvironment") as WorldEnvironment
@onready var _sun: DirectionalLight3D = get_node_or_null("../DirectionalLight3D") as DirectionalLight3D
@onready var _fill: DirectionalLight3D = get_node_or_null("../SkyFillLight") as DirectionalLight3D


func _ready() -> void:
	_resolve_doctrine()
	_prev_physics_hz = Engine.physics_ticks_per_second
	if raid_physics_hz > 0:
		Engine.physics_ticks_per_second = raid_physics_hz
	if _env_node and _env_node.environment:
		_env_node.environment = _env_node.environment.duplicate()
	if config == null:
		config = load(PRESET_PATHS[DEFAULT_PRESET]) as CampConfig
	else:
		for i in PRESET_PATHS.size():
			if (load(PRESET_PATHS[i]) as CampConfig).preset_name == config.preset_name:
				_preset_index = i
	_cfg = config.clone()
	SquadBot.los_cache_frames = maxi(1, int(round(LOS_CACHE_FRAMES * Engine.physics_ticks_per_second / 60.0))) # 0.25 s at any tick rate
	if SquadBot.opt_level >= 3:
		SquadBot.cover_search_radius = COVER_SEARCH_RADIUS
	if _hud != null:
		_hud.plan_selected.connect(_set_deploy_plan)
	call_deferred("rebuild")


func _exit_tree() -> void:
	# Leave SquadBot statics as BattleManager / DemoManager expect them.
	SquadBot.los_cache_frames = 0
	SquadBot.cover_search_radius = 1.0e9
	SquadBot.clear_caches()
	if _prev_physics_hz > 0:
		Engine.physics_ticks_per_second = _prev_physics_hz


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
		KEY_V:
			cycle_vision_overlay()
		KEY_H:
			toggle_roofs()
		KEY_B:
			if not is_live:
				var next_plan := 0 if (active_doctrine != null and active_doctrine.plan_b >= 0.5) else 1
				_set_deploy_plan(next_plan)
		KEY_M:
			if _hud != null:
				_hud.cycle_board()
		KEY_P:
			spawn_units(true)
		KEY_SPACE:
			start_live()
		KEY_G:
			if garrison != null:
				garrison.force_level((garrison.level + 1) % 4, "key G")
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
	if _hud != null:
		_hud.set_board_source(self)
	camp_built.emit()
	_refresh_hud()


func toggle_overlay() -> void:
	_overlay_on = not _overlay_on
	_update_fireteam_overlay()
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
	camp_neutralized = false
	_spawn_enemies(hold)
	_spawn_swat(hold)
	units_spawned = true
	is_live = not hold
	if garrison != null and not hold:
		garrison.mark_live()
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
	if garrison != null:
		garrison.mark_live()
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
	var enemy_bots: Array = []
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
		enemy_bots.append(bot)
	if use_garrison:
		_setup_garrison(enemy_bots)


## Phase 2: garrison node, morale and duties (tower / gate / HQ = post, patrol = route, barrack = sleep).
func _setup_garrison(enemy_bots: Array) -> void:
	garrison = CampGarrison.new()
	garrison.name = "CampGarrison"
	add_child(garrison)
	garrison.level_changed.connect(_on_alert_changed)
	var routes := _camp.get_patrol_routes()
	var patrol_members: Dictionary = {} # group_id -> Array of bots (spawn order)
	var clean_routes: Dictionary = {} # group_id -> navmesh-reachable waypoints
	var nav_ref := _nav_reference()
	for raw in enemy_bots:
		var bot := raw as SquadBot
		var group := String(bot.get_meta("group"))
		bot.morale = EnemyMorale.new(String(bot.get_meta("profile")))
		match group:
			"patrol":
				var gid := int(bot.get_meta("group_id"))
				if gid >= 0 and gid < routes.size() and not clean_routes.has(gid):
					clean_routes[gid] = _reachable_waypoints(routes[gid], nav_ref)
				var route: PackedVector3Array = clean_routes.get(gid, PackedVector3Array())
				if route.size() >= 2:
					var members: Array = patrol_members.get(gid, [])
					var k := members.size()
					members.append(bot)
					patrol_members[gid] = members
					if k == 0 and not _nav_reachable(nav_ref, bot.position):
						bot.position = route[0] # the generated spawn slot sits on a navmesh pocket: start on the loop instead
					if k > 0:
						_place_patrol_follower(bot, members[0] as SquadBot, route, k)
					bot.set_duty("patrol", bot.position, bot.rotation.y, route)
					bot.set_duty_start_delay(PATROL_FOLLOW_DELAY * float(k))
				else:
					bot.set_duty("post", bot.position, bot.rotation.y)
			"barrack":
				bot.set_duty("sleep", bot.position, bot.rotation.y)
			_:
				bot.set_duty("post", bot.position, bot.rotation.y)
	garrison.setup(_camp, enemy_bots)
	for raw in enemy_bots:
		(raw as SquadBot).garrison = garrison


## Navmesh point every patrol route is validated against (camp centre: towers / rooms / gates are reachable from it).
func _nav_reference() -> Vector3:
	var c := _camp.get_camp_bounds().get_center()
	return NavigationServer3D.map_get_closest_point(_camp.get_navigation_map(), Vector3(c.x, 0.0, c.z))


func _nav_reachable(ref: Vector3, p: Vector3) -> bool:
	var path := NavigationServer3D.map_get_path(_camp.get_navigation_map(), ref, p, true)
	return not path.is_empty() and path[path.size() - 1].distance_to(p) <= 1.0


## EnemyCamp routes can contain waypoints on isolated navmesh pockets; patrols only use the reachable ones.
func _reachable_waypoints(route: PackedVector3Array, ref: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	for p in route:
		if _nav_reachable(ref, p):
			out.append(p)
	return out


## The second (third, ...) member of a patrol trails the leader by ~2.5 m along the route instead of starting half a loop away.
func _place_patrol_follower(bot: SquadBot, leader: SquadBot, route: PackedVector3Array, k: int) -> void:
	var best := 0
	var best_d := INF
	for i in route.size():
		var d := Vector2(route[i].x - leader.position.x, route[i].z - leader.position.z).length()
		if d < best_d:
			best_d = d
			best = i
	var prev := route[(best - 1 + route.size()) % route.size()]
	var back := prev - leader.position
	back.y = 0.0
	if back.length_squared() < 0.01:
		return
	var target := leader.position + back.normalized() * PATROL_FOLLOW_GAP * float(k)
	bot.position = NavigationServer3D.map_get_closest_point(_camp.get_navigation_map(), target)
	bot.rotation.y = leader.rotation.y


func _on_alert_changed(old_level: int, new_level: int, reason: String) -> void:
	_log("Alert %s -> %s: %s" % [garrison.level_name(old_level), garrison.level_name(new_level), reason])


func _spawn_swat(hold: bool) -> void:
	var ins: Array[Dictionary] = _camp.get_swat_insertions()
	if ins.is_empty():
		return
	var total := _cfg.swat_count
	var per_team := [(total + 1) / 2, total / 2]
	var roles_a: Array[SquadBot.Role] = [SquadBot.Role.BREACHER, SquadBot.Role.RIFLEMAN, SquadBot.Role.MEDIC, SquadBot.Role.MARKSMAN]
	var roles_b: Array[SquadBot.Role] = [SquadBot.Role.BREACHER, SquadBot.Role.RIFLEMAN, SquadBot.Role.MEDIC, SquadBot.Role.SUPPORT]
	var swat_teams: Array = []
	for t in 2:
		var spot: Dictionary = ins[t] if t < ins.size() else ins[0]
		var base: Vector3 = spot["pos"]
		var yaw: float = spot["yaw"]
		var right := Vector3(cos(yaw), 0.0, -sin(yaw)) # local +X of a node rotated by yaw
		var roles := roles_a if t == 0 else roles_b
		var cnt: int = per_team[t]
		var team_bots: Array[SquadBot] = []
		for i in cnt:
			var off := (float(i) - float(cnt - 1) * 0.5) * 1.7
			var p := NavigationServer3D.map_get_closest_point(_camp.get_navigation_map(), base + right * off)
			team_bots.append(_make_bot(0, roles[i % roles.size()], "S%d-%d" % [t + 1, i + 1], p, yaw, hold))
		swat_teams.append(team_bots)
	if use_fireteams:
		_setup_fireteams(swat_teams)


# =================================================================================================
# Phase 3 fireteams
# =================================================================================================
## One FireteamLeader per SWAT team ("Red" = S1-*, "Blue" = S2-*) with a fixed route: insertion -> nearest gate -> HQ room
## centre (placeholder until the Phase 4 RaidCommander). The two teams prefer different gates / HQ rooms.
func _setup_fireteams(teams: Array) -> void:
	fireteams.clear()
	commander = null
	_ft_accum = 0.0
	var nav := _camp.get_navigation_map()
	var gates := _camp.get_gates()
	var hq_rooms: Array[RoomVolume] = []
	for rv in _camp.get_rooms():
		if rv.room_id.begins_with("HQ"):
			hq_rooms.append(rv)
	var camp_c := _camp.get_camp_bounds().get_center()
	var taken_gate := -1
	for t in teams.size():
		var bots: Array[SquadBot] = teams[t]
		if bots.is_empty():
			continue
		var start := NavigationServer3D.map_get_closest_point(nav, bots[0].global_position)
		var gi := -1
		var best := INF
		for i in gates.size():
			if i == taken_gate and gates.size() >= 2:
				continue
			var d := start.distance_to(gates[i]["pos"] as Vector3)
			if d < best:
				best = d
				gi = i
		taken_gate = gi
		var gate_pos := (gates[gi]["pos"] as Vector3) if gi >= 0 else camp_c
		var target := Vector3(camp_c.x, 0.0, camp_c.z)
		if not hq_rooms.is_empty():
			var hq_sorted := hq_rooms.duplicate()
			hq_sorted.sort_custom(func(a: RoomVolume, b: RoomVolume): return a.bounds.get_center().distance_to(gate_pos) < b.bounds.get_center().distance_to(gate_pos))
			var c: Vector3 = (hq_sorted[t % hq_sorted.size()] as RoomVolume).bounds.get_center()
			target = Vector3(c.x, 0.0, c.z)
		var route := _build_fireteam_route(nav, start, gate_pos if gi >= 0 else Vector3.INF, target)
		var ft := FireteamLeader.new()
		ft.setup(FIRETEAM_NAMES[t % FIRETEAM_NAMES.size()], bots, route, _camp, nav)
		if active_doctrine != null:
			ft.apply_doctrine(active_doctrine)
		ft.log_cb = Callable(self, "_log")
		fireteams.append(ft)
	if use_commander and not fireteams.is_empty():
		commander = RaidCommander.new()
		commander.log_cb = Callable(self, "_log")
		commander.setup(_camp, garrison, fireteams, _coordinators.get(0) as SquadCoordinator, _projectiles_root, self, _vfx_root, nav, active_doctrine)
		_apply_swat_plan_positions()
	else:
		commander = null


const FT_COLORS: Array[Color] = [Color(1.0, 0.35, 0.3), Color(0.35, 0.6, 1.0)]


## Overlay (key T): route, formation slots, bound targets / overwatch markers of each fireteam. One ImmediateMesh, redrawn at 4 Hz
## only while the overlay is on.
func _update_fireteam_overlay() -> void:
	if not _overlay_on or fireteams.is_empty():
		if _ft_overlay != null:
			_ft_overlay.visible = false
		return
	if _ft_overlay == null:
		_ft_overlay = MeshInstance3D.new()
		_ft_overlay.name = "FireteamOverlay"
		_ft_overlay.mesh = ImmediateMesh.new()
		_ft_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
		mat.no_depth_test = true
		mat.render_priority = 10
		_ft_overlay.material_override = mat
		add_child(_ft_overlay)
	_ft_overlay.visible = true
	var im := _ft_overlay.mesh as ImmediateMesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	var up := Vector3(0.0, 0.45, 0.0)
	for k in fireteams.size():
		var ft := fireteams[k]
		var col := FT_COLORS[k % FT_COLORS.size()]
		var dbg := ft.get_debug()
		var rt: PackedVector3Array = dbg["route"]
		for i in range(1, rt.size()):
			_ov_line(im, rt[i - 1] + up, rt[i] + up, col)
		for i in rt.size():
			_ov_cross(im, rt[i] + up, 0.5 if i >= int(dbg["route_idx"]) else 0.25, col)
		if ft.mode == FireteamLeader.Mode.TRAVEL:
			for s in (dbg["slots"] as Array):
				_ov_cross(im, (s as Vector3) + up, 0.35, col.lightened(0.45))
		var alive := ft.alive_members()
		for b in alive:
			var bp := b.global_position + up
			match b.task_kind:
				SquadBot.TaskKind.BOUND:
					_ov_line(im, bp, b.task_pos + up, Color(1.0, 0.85, 0.1))
					_ov_cross(im, b.task_pos + up, 0.45, Color(1.0, 0.85, 0.1))
				SquadBot.TaskKind.OVERWATCH, SquadBot.TaskKind.HOLD:
					_ov_line(im, bp, bp + Vector3(0.0, 1.6, 0.0), Color(0.3, 1.0, 0.45))
				SquadBot.TaskKind.FOLLOW_SLOT:
					_ov_line(im, bp, b.task_pos + up, col.lightened(0.45))
				SquadBot.TaskKind.MOVE_TO:
					_ov_line(im, bp, b.task_pos + up, col)
		var pr: Array = dbg["pairs"] if ft.mode == FireteamLeader.Mode.BOUNDING else []
		if pr.size() == 2:
			for pair in ft.compute_pairs():
				var pa: Array = pair
				if pa.size() == 2:
					_ov_line(im, (pa[0] as SquadBot).global_position + up * 0.6, (pa[1] as SquadBot).global_position + up * 0.6, Color(1, 1, 1))
	im.surface_end()


func _ov_line(im: ImmediateMesh, a: Vector3, b: Vector3, c: Color) -> void:
	im.surface_set_color(c)
	im.surface_add_vertex(a)
	im.surface_set_color(c)
	im.surface_add_vertex(b)


func _ov_cross(im: ImmediateMesh, p: Vector3, r: float, c: Color) -> void:
	_ov_line(im, p + Vector3(-r, 0.0, 0.0), p + Vector3(r, 0.0, 0.0), c)
	_ov_line(im, p + Vector3(0.0, 0.0, -r), p + Vector3(0.0, 0.0, r), c)


func cycle_vision_overlay() -> void:
	_vision_mode = (_vision_mode + 1) % 4
	_update_vision_overlay()
	_refresh_hud()
	_log("Vision overlay: %s" % VISION_MODE_NAMES[_vision_mode])


## Vision overlay (key V): draws vision cone/circle & active LOS sightlines for SWAT / Enemy / Both.
func _update_vision_overlay() -> void:
	if _vision_mode == 0:
		if _vision_overlay != null:
			_vision_overlay.visible = false
		return
	if _vision_overlay == null:
		_vision_overlay = MeshInstance3D.new()
		_vision_overlay.name = "VisionOverlay"
		_vision_overlay.mesh = ImmediateMesh.new()
		_vision_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.no_depth_test = true
		mat.render_priority = 9
		_vision_overlay.material_override = mat
		add_child(_vision_overlay)
	_vision_overlay.visible = true
	var im := _vision_overlay.mesh as ImmediateMesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	var up := Vector3(0.0, 0.25, 0.0)
	for raw in SquadBot.get_all_bots(get_tree()):
		if not (raw is SquadBot):
			continue
		var b := raw as SquadBot
		if not b.is_alive() or b.surrendered:
			continue
		if _vision_mode == 1 and b.team != 0:
			continue
		if _vision_mode == 2 and b.team != 1:
			continue
		var col := Color(0.25, 0.85, 1.0, 0.45) if b.team == 0 else Color(1.0, 0.38, 0.20, 0.38)
		var origin := b.global_position + up
		var r := b.vision_range
		var full_360 := b.get_alert_timer() > 0.0 or b.has_intel()
		var fwd := -b.global_basis.z
		fwd.y = 0.0
		var base_ang := atan2(fwd.z, fwd.x) if fwd.length_squared() > 0.001 else -PI * 0.5
		var half_span := PI if full_360 else deg_to_rad(100.0)
		var segs := 18 if full_360 else 12
		var prev := Vector3.ZERO
		for s in range(segs + 1):
			var a := base_ang - half_span + (2.0 * half_span) * (float(s) / float(segs))
			var pt := origin + Vector3(cos(a) * r, 0.0, sin(a) * r)
			if s > 0:
				_ov_line(im, prev, pt, col)
			prev = pt
		if not full_360:
			var p_left := origin + Vector3(cos(base_ang - half_span) * r, 0.0, sin(base_ang - half_span) * r)
			var p_right := origin + Vector3(cos(base_ang + half_span) * r, 0.0, sin(base_ang + half_span) * r)
			_ov_line(im, origin, p_left, col)
			_ov_line(im, origin, p_right, col)
		if bool(b.get("_has_visual_los")):
			var tgt = b.get("_target_enemy")
			if tgt is Node3D and is_instance_valid(tgt):
				var sight_col := Color(0.25, 1.0, 0.45, 0.90) if b.team == 0 else Color(1.0, 0.15, 0.15, 0.90)
				_ov_line(im, b.global_position + Vector3(0.0, 1.2, 0.0), (tgt as Node3D).global_position + Vector3(0.0, 1.2, 0.0), sight_col)
	im.surface_end()


## Navmesh path start -> gate -> target, thinned so consecutive waypoints are >= FIRETEAM_WAYPOINT_GAP apart.
func _build_fireteam_route(nav: RID, start: Vector3, gate: Vector3, target: Vector3) -> PackedVector3Array:
	var raw := PackedVector3Array()
	var legs: Array[Vector3] = [start]
	if gate != Vector3.INF:
		legs.append(NavigationServer3D.map_get_closest_point(nav, gate))
	legs.append(NavigationServer3D.map_get_closest_point(nav, target))
	for i in range(1, legs.size()):
		var path := NavigationServer3D.map_get_path(nav, legs[i - 1], legs[i], true)
		for k in path.size():
			if i > 1 and k == 0:
				continue # junction already added by the previous leg
			raw.append(path[k])
	if raw.size() < 2:
		raw = PackedVector3Array([legs[0], legs[legs.size() - 1]])
	var out := PackedVector3Array([raw[0]])
	for k in range(1, raw.size()):
		var is_last := k == raw.size() - 1
		var d := Vector2(raw[k].x - out[out.size() - 1].x, raw[k].z - out[out.size() - 1].z).length()
		if is_last:
			if d < 1.0 and out.size() > 1:
				out[out.size() - 1] = raw[k]
			else:
				out.append(raw[k])
		elif d >= FIRETEAM_WAYPOINT_GAP:
			out.append(raw[k])
	return out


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
		_anim_tuning.lod_mid_interval = maxi(1, int(round(ANIM_LOD_MID_INTERVAL * Engine.physics_ticks_per_second / 60.0))) # same pose rate at any tick rate
		_anim_tuning.lod_far_interval = maxi(1, int(round(ANIM_LOD_FAR_INTERVAL * Engine.physics_ticks_per_second / 60.0))) # same pose rate at any tick rate
	return _anim_tuning


func _clear_units() -> void:
	units_spawned = false
	is_live = false
	if garrison != null:
		garrison.auto_tick = false
		garrison.queue_free()
		garrison = null
	camp_neutralized = false
	fireteams.clear()
	commander = null
	_ft_accum = 0.0
	if _ft_overlay != null:
		(_ft_overlay.mesh as ImmediateMesh).clear_surfaces()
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


func record_shot(shooter: Node) -> void:
	_shots += 1
	if commander != null and shooter is SquadBot:
		var sb := shooter as SquadBot
		var tgt: Variant = sb.get("_target_enemy")
		var d := -1.0
		if tgt != null and is_instance_valid(tgt):
			d = sb.global_position.distance_to((tgt as Node3D).global_position)
		_bump_fire_metric(sb.team, "shots", d)


func record_hit(shooter: Node, victim: Node) -> void:
	_hits += 1
	if commander != null and shooter is SquadBot and victim is SquadBot and is_instance_valid(shooter):
		var sb := shooter as SquadBot
		if (victim as SquadBot).team != sb.team:
			_bump_fire_metric(sb.team, "hits", sb.global_position.distance_to((victim as SquadBot).global_position))


## Phase 9 G1 diagnostics: shots / enemy hits per side, and the >= 30 m subset (distance to the current target for
## shots, to the victim for hits). Keys: swat_shots, swat_hits, swat_shots_ge30, swat_hits_ge30, enemy_shots, enemy_hits.
func _bump_fire_metric(team_id: int, kind: String, dist: float) -> void:
	var side := "swat" if team_id == 0 else "enemy"
	var m := commander.metrics
	var k := "%s_%s" % [side, kind]
	m[k] = int(m.get(k, 0)) + 1
	if side == "swat" and dist >= 30.0:
		m[k + "_ge30"] = int(m.get(k + "_ge30", 0)) + 1


func record_ricochet(_shooter: Node) -> void:
	_ricochets += 1


func record_suppression(_victim: Node) -> void:
	_suppressions += 1


func record_body_hit(_shooter: Node, _victim: Node, part_label: String, _effect_label: String) -> void:
	if part_label != "BANDAGE":
		_idle_time = 0.0


func record_kill(killer: Node, victim: Node) -> void:
	_kills += 1
	if commander != null and killer is SquadBot and (killer as SquadBot).team == 0 and (killer as SquadBot).rear_guard_active:
		commander.metrics["rear_guard_kills"] = int(commander.metrics.get("rear_guard_kills", 0)) + 1
	var k := (killer as SquadBot).bot_name if killer is SquadBot else "Stray Fire"
	var v := (victim as SquadBot).bot_name if victim is SquadBot else "Unit"
	_log("%s eliminated %s" % [k, v])
	if get_alive(1) == 0 and units_spawned:
		_log("Camp cleared!")
	elif get_alive(0) == 0 and units_spawned:
		_log("SWAT eliminated")
	_check_neutralized()


## Dead + surrendered enemies (Phase 2). 0 without a garrison.
func get_neutralized() -> int:
	return int(garrison.get_summary()["neutralized"]) if garrison != null else 0


## Win rule A4: >= 90 % of the enemies dead or surrendered. Logged once; the "Camp cleared!" log above stays for 100 % kills.
func _check_neutralized() -> void:
	if camp_neutralized or garrison == null or not units_spawned:
		return
	var total := get_unit_count(1)
	if total <= 0:
		return
	var neutral := get_neutralized()
	if float(neutral) >= NEUTRALIZED_WIN_FRACTION * float(total):
		camp_neutralized = true
		_log("Camp neutralized (%d%%)" % int(round(100.0 * float(neutral) / float(total))))


func record_event(bot: Node, type: String, _data: Dictionary = {}) -> void:
	_events_count[type] = int(_events_count.get(type, 0)) + 1
	if commander != null and bot is SquadBot and (bot as SquadBot).team == 0 and (type == "ammo_shared" or type == "ammo_scavenged" or type == "ammo_scav_aborted" or type == "primary_restored"):
		commander.metrics[type] = int(commander.metrics.get(type, 0)) + 1
	if type == "flashbang_thrown" or type == "sidearm_drawn" or type == "surrendered" or type == "routed" or type == "rallied":
		_log("%s: %s" % [(bot as SquadBot).bot_name if bot is SquadBot else "Unit", type])
	if type == "surrendered":
		_check_neutralized()


func _physics_process(delta: float) -> void:
	if not is_live:
		return
	for coord in _coordinators.values():
		if coord is SquadCoordinator:
			(coord as SquadCoordinator).tick(delta)
	_idle_time += delta
	if not fireteams.is_empty():
		_ft_accum += delta
		if _ft_accum >= FIRETEAM_TICK - 0.0001:
			if commander != null:
				var enemies: Array = []
				for b in SquadBot.get_all_bots(get_tree()):
					if b is SquadBot and (b as SquadBot).team == 1:
						enemies.append(b)
				commander.tick(_ft_accum, enemies)
			for ft in fireteams:
				ft.tick(_ft_accum)
			_ft_accum = 0.0
			if _overlay_on:
				_update_fireteam_overlay()
			if _vision_mode > 0:
				_update_vision_overlay()


func _process(delta: float) -> void:
	_hud_timer += delta
	if _hud_timer >= 0.25:
		_hud_timer = 0.0
		_refresh_hud()


# =================================================================================================
# HUD
# =================================================================================================
## Keeps a doctrine set by the caller (run_scenario / tests); otherwise loads --doctrine=<path> or DEFAULT_DOCTRINE_PATH.
func _resolve_doctrine() -> void:
	if active_doctrine != null:
		doctrine_source = active_doctrine.resource_path if not active_doctrine.resource_path.is_empty() else "(set by caller)"
		return
	var path := DEFAULT_DOCTRINE_PATH
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--doctrine="):
			path = a.substr(11)
	var res: Resource = ResourceLoader.load(path) if ResourceLoader.exists(path) else null
	if res is SwatDoctrine:
		active_doctrine = res as SwatDoctrine
		doctrine_source = path
	else:
		push_warning("RaidManager: doctrine '%s' not found or not a SwatDoctrine; using code defaults" % path)
		doctrine_source = "code defaults (failed: %s)" % path
	print("RaidManager: doctrine = %s" % doctrine_source)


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
	lines.append("Doctrine: %s" % doctrine_source.get_file() if doctrine_source.begins_with("res://") else "Doctrine: %s" % doctrine_source)
	lines.append("Enemies planned: %d  (%s)" % [_camp.get_enemy_spawns().size(), ", ".join(parts)])
	lines.append("Cover: %d   Rooms: %d   Gates: %d   Insertions: %d   Overwatch: %d" % [
		_camp.get_cover_points().size(), _camp.get_rooms().size(), _camp.get_gates().size(),
		_camp.get_swat_insertions().size(), _camp.get_overwatch_points().size()])
	lines.append("FPS: %d   Physics: %.2f ms" % [Engine.get_frames_per_second(), Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0])
	lines.append("Alive  SWAT: %d/%d   Enemy: %d/%d   %s" % [get_alive(0), get_unit_count(0), get_alive(1), get_unit_count(1), "LIVE" if is_live else ("PREVIEW" if units_spawned else "no units")])
	lines.append("Shots %d  Hits %d  Kills %d" % [_shots, _hits, _kills])
	if garrison != null:
		var gs := garrison.get_summary()
		lines.append("Alert: %s (t=%ds) | Morale avg %d | Rout %d | Surr %d | Neutralized %d/%d" % [
			garrison.level_name(), int(gs["time_in_level"]), int(round(float(gs["morale_avg"]))), int(gs["routing"]),
			int(gs["surrendered"]), int(gs["neutralized"]), int(gs["total"])])
	lines.append(_swat_kit_line())
	if commander != null:
		var cd := commander.get_debug()
		lines.append("CMD: %s (%s, %d/%d rooms)" % [str(cd["phase"]), str(cd["approach"]), int(cd["cleared"]), int(cd["total_rooms"])])
	if not fireteams.is_empty():
		var parts_ft: Array[String] = []
		for ft in fireteams:
			var st := ft.get_stats()
			var txt := "%s: %s" % [ft.name, FireteamLeader.Mode.keys()[ft.mode]]
			if ft.mode == FireteamLeader.Mode.BOUNDING:
				txt += " swaps %d" % int(st["swaps"])
			txt += " prog %dm" % int(round(float(st["progress_m"])))
			parts_ft.append(txt)
		lines.append(" | ".join(parts_ft))
	lines.append("")
	lines.append("[R] new seed  [1-4] preset  [T] overlay  [V] vision: %s  [H] roofs  [M] board" % VISION_MODE_NAMES[_vision_mode])
	lines.append("[P] preview units  [B] plan: %s  [Space] live test  [G] alert level +1  [Tab] demo range" % ("Plan B" if (active_doctrine != null and active_doctrine.plan_b >= 0.5) else "Plan A"))
	lines.append("[WASD] pan  [Q/E] rotate  [wheel] zoom")
	_hud.set_info("\n".join(lines))
	_hud.set_plan_ui(1 if (active_doctrine != null and active_doctrine.plan_b >= 0.5) else 0, is_live)


func _set_deploy_plan(plan_idx: int) -> void:
	if is_live:
		return
	if active_doctrine == null:
		active_doctrine = SwatDoctrine.new()
	elif not active_doctrine.resource_path.is_empty():
		active_doctrine = active_doctrine.duplicate() as SwatDoctrine
	active_doctrine.plan_b = 1.0 if plan_idx == 1 else 0.0
	if commander != null:
		commander.doctrine = active_doctrine
	if units_spawned:
		spawn_units(true)
	_log("Deploy plan -> %s" % ("Plan B (2-Gate Pincer)" if plan_idx == 1 else "Plan A (1-Gate)"))
	_refresh_hud()


func _apply_swat_plan_positions() -> void:
	if active_doctrine == null or active_doctrine.plan_b < 0.5 or _camp == null or commander == null or fireteams.size() < 2:
		return
	var gates := _camp.get_gates()
	if gates.size() < 2:
		return
	var nav := _camp.get_navigation_map()
	var gi_a := clampi(int(commander.current_plan.get("gate_idx", 0)), 0, gates.size() - 1)
	var gi_b := int(commander.current_plan.get("gate_idx_b", -1))
	if gi_b < 0 or gi_b >= gates.size() or gi_b == gi_a:
		gi_b = (gi_a + 1) % gates.size()
	var start_pos := commander._plan_b_blind_start()
	var infos := [
		commander._plan_b_corner_info(gates[gi_a], gates[gi_b]),
		commander._plan_b_corner_info(gates[gi_b], gates[gi_a]),
	]
	for t in 2:
		var bots := fireteams[t].alive_members()
		if bots.is_empty():
			continue
		var flank: Vector3 = infos[t]["flank"]
		var fwd := Vector3(flank.x - start_pos.x, 0.0, flank.z - start_pos.z)
		fwd = fwd.normalized() if fwd.length_squared() > 0.01 else Vector3.FORWARD
		var right := fwd.cross(Vector3.UP).normalized()
		var team_base := start_pos + fwd * 1.5 + right * (0.0 if t == 0 else 2.2)
		var yaw := atan2(-fwd.x, -fwd.z)
		for i in bots.size():
			var off := (float(i) - float(bots.size() - 1) * 0.5) * 1.6
			var p := team_base + right * off
			if nav.is_valid():
				p = NavigationServer3D.map_get_closest_point(nav, p)
			bots[i].global_position = p
			bots[i].rotation.y = yaw
	# Teams wait at the start while the UAV scans; flank routes are set when RECON ends.
