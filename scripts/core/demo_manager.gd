class_name DemoManager
extends Node

signal stats_updated(stats: Dictionary)
signal event_logged(message: String)
signal round_ended(winner_team: int, stats: Dictionary)

const BOT_SCENE := preload("res://scenes/units/squad_bot.tscn")

var _round_number := 0
var _logger: MatchLogger = null
var _round_over := false
var _combat_started := false
var _paused := false
var _time_scale := 1.0
var _overlay_enabled := false

var _shots_fired := 0
var _shots_hit := 0
var _ricochets := 0
var _suppressions := 0
var _alpha_alive := 1
var _bravo_alive := 1

@onready var _range: DemoRange = get_node("../DemoRange")
@onready var _units_root: Node3D = get_node("../Units")
@onready var _projectiles_root: Node3D = get_node("../Projectiles")
@onready var _vfx_root: Node3D = get_node("../VFX")
@onready var _hud: BattleHUD = get_node("../HUD")


func _ready() -> void:
	Engine.time_scale = 1.0
	if _hud:
		_hud.bind_manager(self)
	call_deferred("start_new_battle")
	if OS.get_cmdline_user_args().has("--verify-sim"):
		call_deferred("begin_combat")


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_SPACE:
				if not _combat_started and not _round_over:
					begin_combat()
				else:
					toggle_pause()
			KEY_R:
				start_new_battle()
			KEY_1:
				set_speed(0.5)
			KEY_2:
				set_speed(1.0)
			KEY_3:
				set_speed(2.0)
			KEY_T:
				toggle_overlay()
			KEY_TAB:
				switch_to_urban_5v5()


func start_new_battle() -> void:
	_finish_log("aborted", -1)
	_round_number += 1
	_round_over = false
	_combat_started = false
	_paused = false
	Engine.time_scale = _time_scale
	_shots_fired = 0
	_shots_hit = 0
	_ricochets = 0
	_suppressions = 0

	_clear_node(_units_root)
	_clear_node(_projectiles_root)
	_clear_node(_vfx_root)

	if _range:
		_range.build_range()
		_range.set_cover_overlay(_overlay_enabled)

	_begin_log("demo")
	_spawn_demo_pair()
	_recount_alive()
	_emit_stats()
	event_logged.emit("Range #%d Ready — Press [Space] to Combat!" % _round_number)


func begin_combat() -> void:
	if _combat_started or _round_over:
		return
	_combat_started = true
	for bot in _units_root.get_children():
		if bot is SquadBot:
			var b := bot as SquadBot
			b._burst_pause = randf_range(0.35, 0.85)
			b.set_ready_hold(false)
	_emit_stats()
	event_logged.emit("Combat Engaged: SWAT (AR-1) vs Soldier (SMG-1)!")


func switch_to_urban_5v5() -> void:
	Engine.time_scale = 1.0
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func toggle_pause() -> void:
	if not _combat_started:
		begin_combat()
		return
	_paused = not _paused
	Engine.time_scale = 0.0 if _paused else _time_scale
	_emit_stats()


func set_speed(spd: float) -> void:
	_time_scale = spd
	_paused = false
	Engine.time_scale = _time_scale
	_emit_stats()


func toggle_overlay() -> void:
	_overlay_enabled = not _overlay_enabled
	if _range:
		_range.set_cover_overlay(_overlay_enabled)
	for bot in _units_root.get_children():
		if bot is SquadBot:
			(bot as SquadBot).set_tactical_overlay(_overlay_enabled)
	_emit_stats()


func record_shot(_shooter: Node) -> void:
	_shots_fired += 1
	if _logger:
		_logger.shot(_n(_shooter))
	_emit_stats()


func record_hit(_shooter: Node, _victim: Node) -> void:
	_shots_hit += 1
	if _logger:
		_logger.hit(_n(_shooter), _n(_victim))
	_emit_stats()


func record_ricochet(_shooter: Node) -> void:
	_ricochets += 1
	if _logger:
		_logger.ricochet(_n(_shooter))
	if _ricochets % 2 == 1:
		event_logged.emit("Ricochet off range barrier!")
	_emit_stats()


func record_suppression(victim: Node) -> void:
	_suppressions += 1
	if _logger:
		_logger.suppression(_n(victim))
	if victim is SquadBot:
		event_logged.emit("%s suppressed behind cover!" % (victim as SquadBot).bot_name)
	_emit_stats()


func record_body_hit(_shooter: Node, victim: Node, part_label: String, effect_label: String) -> void:
	if _logger:
		_logger.body_hit(_n(_shooter), _n(victim), part_label, effect_label)
	var v_name := (victim as SquadBot).bot_name if victim is SquadBot else "Unit"
	event_logged.emit("[%s] %s -> %s" % [part_label, v_name, effect_label])
	_emit_stats()


func record_kill(killer: Node, victim: Node) -> void:
	if _logger:
		_logger.kill(_n(killer) if killer is SquadBot else "Stray Fire", _n(victim))
	var k_name := (killer as SquadBot).bot_name if killer is SquadBot else "Stray Fire"
	var v_name := (victim as SquadBot).bot_name if victim is SquadBot else "Unit"
	event_logged.emit("%s eliminated %s!" % [k_name, v_name])
	_recount_alive()
	_emit_stats()
	_check_round_over()


func _spawn_demo_pair() -> void:
	# Unit 1: SWAT with AR-1 Assault Rifle behind West sandbag cover
	var swat := BOT_SCENE.instantiate() as SquadBot
	swat.position = Vector3(-7.5, 0.0, -0.35)
	swat.rotation.y = -PI * 0.5
	swat.unit_model = "swat"
	swat.weapon_model = "ar"
	swat.ready_hold_mode = true
	_units_root.add_child(swat)
	swat.setup(0, "SWAT [AR-1]", SquadBot.Role.RIFLEMAN, self, _range, _projectiles_root, _vfx_root)
	swat.base_spread = 0.048
	if _range and _range.alpha_ready_cover:
		swat.assign_initial_cover(_range.alpha_ready_cover)
	_register_log_bot(swat)
	swat.set_tactical_overlay(_overlay_enabled)

	# Unit 2: Soldier with SMG-1 Submachine Gun behind East concrete cover
	var soldier := BOT_SCENE.instantiate() as SquadBot
	soldier.position = Vector3(7.5, 0.0, 0.35)
	soldier.rotation.y = PI * 0.5
	soldier.unit_model = "soldier"
	soldier.weapon_model = "smg"
	soldier.ready_hold_mode = true
	_units_root.add_child(soldier)
	soldier.setup(1, "SOLDIER [SMG-1]", SquadBot.Role.BREACHER, self, _range, _projectiles_root, _vfx_root)
	soldier.base_spread = 0.044
	if _range and _range.bravo_ready_cover:
		soldier.assign_initial_cover(_range.bravo_ready_cover)
	_register_log_bot(soldier)
	soldier.set_tactical_overlay(_overlay_enabled)


func _recount_alive() -> void:
	var a := 0
	var b := 0
	for node in _units_root.get_children():
		if node is SquadBot and (node as SquadBot).is_alive():
			if (node as SquadBot).team == 0:
				a += 1
			else:
				b += 1
	_alpha_alive = a
	_bravo_alive = b


func _check_round_over() -> void:
	if _round_over:
		return
	if _alpha_alive == 0 or _bravo_alive == 0:
		_round_over = true
		var winner := -1 # -1 = draw (both eliminated)
		if _alpha_alive > 0:
			winner = 0
		elif _bravo_alive > 0:
			winner = 1
		if winner == -1:
			event_logged.emit("Draw: both units eliminated!")
		else:
			var w_name := "SWAT [AR-1]" if winner == 0 else "SOLDIER [SMG-1]"
			event_logged.emit("Winner: %s!" % w_name)
		_finish_log("draw" if winner == -1 else "win", winner)
		for node in _units_root.get_children():
			if node is SquadBot and (node as SquadBot).is_alive():
				var bot := node as SquadBot
				bot.set_match_outcome(1 if (winner != -1 and bot.team == winner) else -1)
		round_ended.emit(winner, _build_stats_dict())


func _emit_stats() -> void:
	stats_updated.emit(_build_stats_dict())


func _build_stats_dict() -> Dictionary:
	var acc := (float(_shots_hit) / float(maxi(1, _shots_fired))) * 100.0
	return {
		"mode": "demo",
		"ready_waiting": not _combat_started and not _round_over,
		"round": _round_number,
		"alpha_alive": _alpha_alive,
		"bravo_alive": _bravo_alive,
		"max_per_squad": 1,
		"shots": _shots_fired,
		"hits": _shots_hit,
		"accuracy": acc,
		"ricochets": _ricochets,
		"suppressions": _suppressions,
		"paused": _paused,
		"speed": _time_scale,
		"overlay": _overlay_enabled,
		"round_over": _round_over,
	}


func _physics_process(delta: float) -> void:
	if _logger and _combat_started and not _round_over:
		_logger.tick(delta)


func _exit_tree() -> void:
	_finish_log("aborted", -1)
	if OS.get_cmdline_user_args().has("--verify-sim"):
		print("VERIFY_DEMO: ", JSON.stringify(_build_stats_dict()))


func _clear_node(node: Node) -> void:
	if node == null:
		return
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


# --- match logging (see match_logger.gd) ---------------------------------------------------------
func _n(node: Node) -> String:
	return (node as SquadBot).bot_name if node is SquadBot else "Unknown"


func _begin_log(mode_name: String) -> void:
	_logger = MatchLogger.new()
	_logger.begin(mode_name, _round_number, {
		"move_tempo": SquadBot.MOVE_TEMPO, "fire_tempo": SquadBot.FIRE_TEMPO, "pause_tempo": SquadBot.PAUSE_TEMPO,
		"bandage_time": SquadBot.BANDAGE_TIME, "bandage_max_suppression": SquadBot.BANDAGE_MAX_SUPPRESSION,
		"bandage_keep_suppression": SquadBot.BANDAGE_KEEP_SUPPRESSION,
	})


func _register_log_bot(bot: SquadBot) -> void:
	if _logger:
		_logger.register_bot(bot.bot_name, bot.team, SquadBot.Role.keys()[bot.role], bot.unit_model, bot.weapon_model)


func _finish_log(result: String, winner: int) -> void:
	if _logger == null or _logger.finished:
		return
	if result == "aborted" and _logger.game_time < 1.0:
		_logger.finished = true # nothing worth saving
		return
	for n in _units_root.get_children():
		if n is SquadBot:
			_logger.anim_metrics((n as SquadBot).bot_name, (n as SquadBot).get_anim_metrics())
	var path := _logger.finish(result, winner, _units_root.get_children())
	event_logged.emit("Match log saved: %s" % path.get_file())


func record_event(bot: Node, type: String, data: Dictionary = {}) -> void:
	if _logger:
		_logger.event(_n(bot), type, data)
