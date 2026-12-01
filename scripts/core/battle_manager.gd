class_name BattleManager
extends Node

signal stats_updated(stats: Dictionary)
signal event_logged(message: String)
signal round_ended(winner_team: int, stats: Dictionary)

const BOT_SCENE := preload("res://scenes/units/squad_bot.tscn")

@export var bots_per_squad: int = 5
@export var auto_restart_delay: float = 0.0 # Set > 0 to auto-start next skirmish

var _round_number := 0
## Balance tuning (values derived from match logs):
const OPENING_FIRE_DELAY := 4.0 # bots may not shoot for the first seconds, so they reach cover first
const STALEMATE_START := 20.0 # seconds without any wound before bots start pushing forward
const STALEMATE_TIMEOUT := 90.0 # seconds without any wound -> match ends by timeout

var _logger: MatchLogger = null
var _idle_time := 0.0 # seconds since the last wound
var _round_over := false
var _paused := false
var _time_scale := 1.0
var _overlay_enabled := false

var _shots_fired := 0
var _shots_hit := 0
var _ricochets := 0
var _suppressions := 0
var _alpha_alive := 0
var _bravo_alive := 0
var _coordinators: Dictionary = {}

@onready var _arena: UrbanArena = get_node("../UrbanArena")
@onready var _units_root: Node3D = get_node("../Units")
@onready var _projectiles_root: Node3D = get_node("../Projectiles")
@onready var _vfx_root: Node3D = get_node("../VFX")
@onready var _hud: BattleHUD = get_node("../HUD")


func _ready() -> void:
	if _hud:
		_hud.bind_manager(self)
	call_deferred("start_new_battle")


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_R:
				start_new_battle()
			KEY_SPACE:
				toggle_pause()
			KEY_1:
				set_speed(0.5)
			KEY_2:
				set_speed(1.0)
			KEY_3:
				set_speed(2.0)
			KEY_T:
				toggle_overlay()
			KEY_TAB:
				switch_to_demo_range()


func start_new_battle() -> void:
	_finish_log("aborted", -1)
	_round_number += 1
	_idle_time = 0.0
	_round_over = false
	_shots_fired = 0
	_shots_hit = 0
	_ricochets = 0
	_suppressions = 0

	_clear_node(_units_root)
	_clear_node(_projectiles_root)
	_clear_node(_vfx_root)

	if _arena:
		_arena.build_arena(randi())
		_arena.set_cover_overlay(_overlay_enabled)

	_begin_log("urban")
	_coordinators = {
		0: SquadCoordinator.new(0),
		1: SquadCoordinator.new(1),
	}
	_spawn_squad(0, Vector3(-21.5, 0.0, 0.0), "Alpha")
	_spawn_squad(1, Vector3(21.5, 0.0, 0.0), "Bravo")
	_recount_alive()
	_emit_stats()
	event_logged.emit("--- Skirmish #%d Started ---" % _round_number)


func switch_to_demo_range() -> void:
	Engine.time_scale = 1.0
	get_tree().change_scene_to_file("res://scenes/demo_range.tscn")


func toggle_pause() -> void:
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
	if _arena:
		_arena.set_cover_overlay(_overlay_enabled)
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
	if _ricochets % 3 == 1:
		event_logged.emit("Ricochet off urban cover!")
	_emit_stats()


func record_suppression(victim: Node) -> void:
	_suppressions += 1
	if _logger:
		_logger.suppression(_n(victim))
	if victim is SquadBot:
		event_logged.emit("%s pinned by suppressive fire" % (victim as SquadBot).bot_name)
	_emit_stats()


func record_body_hit(_shooter: Node, victim: Node, part_label: String, effect_label: String) -> void:
	if part_label != "BANDAGE":
		_idle_time = 0.0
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
	event_logged.emit("%s eliminated %s" % [k_name, v_name])
	_recount_alive()
	_emit_stats()
	_check_round_over()


func _spawn_squad(team_id: int, anchor: Vector3, prefix: String) -> void:
	var roles := [
		SquadBot.Role.BREACHER,
		SquadBot.Role.RIFLEMAN,
		SquadBot.Role.SUPPORT,
		SquadBot.Role.MEDIC,
		SquadBot.Role.MARKSMAN,
	]
	for i in range(bots_per_squad):
		var bot := BOT_SCENE.instantiate() as SquadBot
		var z_offset := (float(i) - float(bots_per_squad - 1) * 0.5) * 2.8
		var x_jitter := randf_range(-1.4, 1.4)
		bot.position = anchor + Vector3(x_jitter, 0.0, z_offset)
		bot.rotation.y = -PI * 0.5 if team_id == 0 else PI * 0.5
		var assigned_role: SquadBot.Role = roles[i % roles.size()]
		# Team/role must be known before _ready(): it picks the unit model, weapon and magazine from them.
		bot.team = team_id
		bot.role = assigned_role
		bot.bot_name = "%s-%d" % [prefix, i + 1]
		_units_root.add_child(bot)
		bot.setup(
			team_id,
			"%s-%d" % [prefix, i + 1],
			assigned_role,
			self,
			_arena,
			_projectiles_root,
			_vfx_root
		)
		_register_log_bot(bot)
		bot._burst_pause = OPENING_FIRE_DELAY
		bot.set_tactical_overlay(_overlay_enabled)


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
		var winner := -1 # -1 = draw (both squads eliminated)
		if _alpha_alive > 0:
			winner = 0
		elif _bravo_alive > 0:
			winner = 1
		if winner == -1:
			event_logged.emit("Draw: both squads eliminated!")
		else:
			var w_name := "ALPHA SQUAD (BLUE)" if winner == 0 else "BRAVO SQUAD (RED)"
			event_logged.emit("Victory: %s!" % w_name)
		_finish_log("draw" if winner == -1 else "win", winner)
		_apply_round_end_outcomes(winner)
		round_ended.emit(winner, _build_stats_dict())
		if auto_restart_delay > 0.0:
			await get_tree().create_timer(auto_restart_delay).timeout
			if _round_over:
				start_new_battle()


func _emit_stats() -> void:
	stats_updated.emit(_build_stats_dict())


func _build_stats_dict() -> Dictionary:
	var acc := (float(_shots_hit) / float(maxi(1, _shots_fired))) * 100.0
	var alpha_roster: Array = []
	var bravo_roster: Array = []
	if _units_root:
		for node in _units_root.get_children():
			if node is SquadBot:
				var bot := node as SquadBot
				var entry := {
					"tag": bot.class_tag,
					"alive": bot.is_alive(),
					"injured": bot.bleeding or bot.crawling or bot.disarmed,
				}
				if bot.team == 0:
					alpha_roster.append(entry)
				else:
					bravo_roster.append(entry)
	return {
		"mode": "urban",
		"ready_waiting": false,
		"round": _round_number,
		"alpha_alive": _alpha_alive,
		"bravo_alive": _bravo_alive,
		"max_per_squad": bots_per_squad,
		"alpha_roster": alpha_roster,
		"bravo_roster": bravo_roster,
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


func get_stalemate_level() -> float:
	return clampf((_idle_time - STALEMATE_START) / (STALEMATE_TIMEOUT - STALEMATE_START), 0.0, 1.0)


func _end_by_timeout() -> void:
	_round_over = true
	var winner := -1
	if _alpha_alive > _bravo_alive:
		winner = 0
	elif _bravo_alive > _alpha_alive:
		winner = 1
	event_logged.emit("Timeout: no wounds for %.0fs - decided on survivors" % STALEMATE_TIMEOUT)
	_finish_log("timeout", winner)
	_apply_round_end_outcomes(winner)
	round_ended.emit(winner, _build_stats_dict())


func _apply_round_end_outcomes(winner: int) -> void:
	for node in _units_root.get_children():
		if node is SquadBot and (node as SquadBot).is_alive():
			var bot := node as SquadBot
			bot.set_match_outcome(1 if (winner != -1 and bot.team == winner) else -1)


func get_coordinator(team_id: int) -> SquadCoordinator:
	return _coordinators.get(team_id, null) as SquadCoordinator


func _physics_process(delta: float) -> void:
	if _logger and not _round_over:
		_logger.tick(delta)
	if _round_over or _round_number == 0:
		return
	for coord in _coordinators.values():
		if coord is SquadCoordinator:
			(coord as SquadCoordinator).tick(delta)
	_idle_time += delta
	if _idle_time >= STALEMATE_TIMEOUT:
		_end_by_timeout()


func _exit_tree() -> void:
	_finish_log("aborted", -1)
	if OS.get_cmdline_user_args().has("--verify-sim"):
		print("VERIFY_SIM: ", JSON.stringify(_build_stats_dict()))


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
	match type:
		"flashbang_thrown":
			event_logged.emit("%s tossed a Flashbang!" % _n(bot))
		"flashbang_hit":
			event_logged.emit("%s's Flashbang stunned %d!" % [_n(bot), int(data.get("stunned", 1))])
		"medic_aid_done":
			event_logged.emit("%s stabilized %s!" % [_n(bot), String(data.get("patient", "ally"))])
		"sidearm_drawn":
			event_logged.emit("%s switched to Sidearm!" % _n(bot))
