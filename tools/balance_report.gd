extends SceneTree
## Runs N randomized 5v5 urban skirmishes headless and prints aggregated per-team,
## per-class, death-cause, and teamwork event metrics for tactical tuning.
## Usage: Godot --headless --path . --fixed-fps 60 --script res://tools/balance_report.gd [-- --rounds=50] [--opt=0|8]

var _target_rounds := 10
var _mgr: BattleManager = null
var _rounds_done := 0
var _team_wins := {0: 0, 1: 0, -1: 0}
var _role_stats := {}
var _death_causes := {}
var _events := {
	"flashbang_thrown": 0,
	"flashbang_hit": 0,
	"medic_aid_done": 0,
	"sidearm_drawn": 0,
	"bandage_started": 0,
	"bandage_done": 0,
	"bandage_interrupted": 0,
	"cover_switch": 0,
	"reload": 0,
}
var _durations: Array[float] = []
var _first_bloods: Array[float] = []
var _timeouts := 0


func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--rounds="):
			_target_rounds = maxi(1, int(arg.split("=")[1]))
		elif arg.begins_with("--opt="):
			SquadBot.opt_level = int(arg.split("=")[1]) # 0 = original AI behaviour, 8 = all Phase 1a optimisations
	call_deferred("_start")


func _start() -> void:
	var packed := load("res://scenes/main.tscn") as PackedScene
	var scene := packed.instantiate()
	get_root().add_child(scene)
	_mgr = scene.get_node("BattleManager") as BattleManager
	_mgr.round_ended.connect(_on_round_ended)
	Engine.time_scale = 4.0


func _on_round_ended(winner_team: int, _stats: Dictionary) -> void:
	_rounds_done += 1
	_team_wins[winner_team] = int(_team_wins.get(winner_team, 0)) + 1
	var logger: MatchLogger = _mgr._logger
	if logger:
		_durations.append(logger.game_time)
		if logger._first_blood > 0.0:
			_first_bloods.append(logger._first_blood)
		if _mgr._idle_time >= BattleManager.STALEMATE_TIMEOUT:
			_timeouts += 1
		for bname in logger._bots:
			var b: Dictionary = logger._bots[bname]
			var r := String(b.get("role", ""))
			if not _role_stats.has(r):
				_role_stats[r] = {
					"n": 0, "shots": 0, "hits": 0, "kills": 0, "deaths": 0,
					"pinned": 0, "bleedout": 0, "head_d": 0, "chest_d": 0, "abd_d": 0,
					"disarmed": 0, "crawling": 0,
				}
			var rs: Dictionary = _role_stats[r]
			rs["n"] += 1
			rs["shots"] += int(b.get("shots", 0))
			rs["hits"] += int(b.get("hits_dealt", 0))
			rs["kills"] += int(b.get("kills", 0))
			rs["deaths"] += int(b.get("deaths", 0))
			rs["pinned"] += int(b.get("times_pinned", 0))
			var inj: Dictionary = b.get("injuries", {})
			if bool(inj.get("disarmed", false)):
				rs["disarmed"] += 1
			if bool(inj.get("crawling", false)):
				rs["crawling"] += 1
			if int(b.get("deaths", 0)) > 0:
				var dc := String(b.get("death_cause", "UNKNOWN"))
				_death_causes[dc] = int(_death_causes.get(dc, 0)) + 1
				if dc == "BLEEDOUT":
					rs["bleedout"] += 1
				elif dc == "HEAD":
					rs["head_d"] += 1
				elif dc == "CHEST":
					rs["chest_d"] += 1
				elif dc == "ABDOMEN":
					rs["abd_d"] += 1
			var counters: Dictionary = b.get("counters", {})
			for ek in _events:
				if ek in ["bandage_done", "bandage_started", "bandage_interrupted"]:
					continue
				_events[ek] += int(counters.get(ek, 0))
			_events["bandage_started"] += int(b.get("bandage_started", 0))
			_events["bandage_done"] += int(b.get("bandage_done", 0))
			_events["bandage_interrupted"] += int(b.get("bandage_interrupted", 0))

	if _rounds_done >= _target_rounds:
		var avg_dur := 0.0
		for d in _durations:
			avg_dur += d
		avg_dur /= maxf(1.0, float(_durations.size()))
		var avg_fb := 0.0
		for fb in _first_bloods:
			avg_fb += fb
		avg_fb /= maxf(1.0, float(_first_bloods.size()))
		print("=== BALANCE REPORT (%d ROUNDS) ===" % _rounds_done)
		print("TEAM_WINS alpha=%d bravo=%d draw=%d timeouts=%d avg_dur=%.1fs avg_first_blood=%.1fs" % [
			_team_wins[0], _team_wins[1], _team_wins[-1], _timeouts, avg_dur, avg_fb
		])
		print("EVENTS ", JSON.stringify(_events))
		print("DEATH_CAUSES ", JSON.stringify(_death_causes))
		for r in _role_stats:
			var rs: Dictionary = _role_stats[r]
			var acc := 100.0 * float(rs["hits"]) / maxf(1.0, float(rs["shots"]))
			var kd := float(rs["kills"]) / maxf(1.0, float(rs["deaths"]))
			print("ROLE %-9s shots=%5d hits=%4d acc=%4.1f%% kills=%3d deaths=%3d K/D=%.2f pin=%3d bleedD=%2d headD=%2d chestD=%2d abdD=%2d disarm=%2d" % [
				r, rs["shots"], rs["hits"], acc, rs["kills"], rs["deaths"], kd,
				rs["pinned"], rs["bleedout"], rs["head_d"], rs["chest_d"], rs["abd_d"], rs["disarmed"]
			])
		quit()
	else:
		_mgr.call_deferred("start_new_battle")
