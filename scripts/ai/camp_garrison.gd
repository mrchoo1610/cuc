class_name CampGarrison
extends Node
## Phase 2: camp-wide alert level (CALM -> SUSPICIOUS -> ALERT -> COMBAT), stimulus handling, QRF, body discovery,
## patrol check-in and morale hooks. Only enemy bots with `bot.garrison == self` are affected (RaidManager sets it).
## Timers / thresholds are [Unverified] starting values (tuned in Phase 5). Heavy logic runs at 1 Hz (POLL),
## radio timers and level decay run every tick (cheap float compares).

enum Level { CALM, SUSPICIOUS, ALERT, COMBAT }
enum Stim { GUNSHOT_LOUD, GUNSHOT_SUPPRESSED, SAW_BODY, TOOK_HIT, CONTACT, PATROL_MISSING, NEAR_MISS }

signal level_changed(old_level: int, new_level: int, reason: String)

const POLL := 1.0
const RADIO_DELAY := 1.0 # s a reporter must stay alive (and a combatant) before CONTACT / TOOK_HIT counts
const SUSPICIOUS_DECAY := 45.0
const ALERT_DECAY := 90.0
const COMBAT_DECAY := 60.0 # COMBAT -> ALERT without any contact (not in the spec, see docs/GARRISON.md)
const PATROL_MISSING_DELAY := 30.0
const BODY_SEE_RANGE := 20.0
const QRF_SIZE := 12 # 2 teams x 6
const ALERT_WAKE_MIN := 5.0
const ALERT_WAKE_MAX := 10.0
const COMBAT_WAKE_MAX := 2.0
const BROADCAST_PERIOD := 2.0
const BROADCAST_JITTER := 3.0 # base error (m) of a radio relay
const BROADCAST_AGE_ERR := 1.0 # extra error (m) per second since the contact was seen
const BROADCAST_MAX_ERR := 12.0
const CONTACT_TTL := 15.0 # s: an older contact report is no longer relayed
## Only these groups (plus officers) are on the camp radio net; everyone else relies on the 28 m squad shout
## (SquadBot._broadcast_squad_intel) and searching around last_stimulus_pos.
const RADIO_NET_GROUPS := ["hq", "tower"]
const INVESTIGATE_COOLDOWN := 10.0
const WIDE_VISION_TIME := 10.0
const POSTED_GROUPS := ["tower", "gate", "hq"]

var level: int = Level.CALM
var last_stimulus_pos := Vector3.ZERO
var has_stimulus := false
var auto_tick := true # false: tests / tools drive tick() themselves
var camp: EnemyCamp = null
var bots: Array = [] # SquadBot (enemy team)

var _time := 0.0
var _live_t0 := 0.0
var _level_since := 0.0
var _last_stim_time := 0.0
var _poll_acc := 0.0
var _ever_combat := false
var _pending: Dictionary = {} # reporter instance id -> {kind, pos, t, who, enemy}
var _bodies: Array = []
var _patrol_pending: Array = []
var _t_first := {Level.SUSPICIOUS: -1.0, Level.ALERT: -1.0, Level.COMBAT: -1.0}
var _routs := 0
var _rallies := 0
var _surrenders := 0
var _qrf_sent := 0
var _bodies_found := 0
var _qrf_ids: Dictionary = {}
var _qrf_done: Dictionary = {}
var _home: Dictionary = {} # bot id -> [pos, yaw]
var _last_invest_time := -999.0
var _last_invest_pos := Vector3.ZERO
var _raise_t: Dictionary = {}
var _last_broadcast := -999.0
var _contact_pos := Vector3.ZERO # snapshot of the last SWAT position a garrison bot actually saw
var _contact_time := -999.0
var _officers: Array = []
var _rally_hq := Vector3.ZERO
var _has_hq_rally := false
var _poll_us_sum := 0
var _poll_us_max := 0
var _poll_count := 0


func setup(p_camp: EnemyCamp, p_bots: Array) -> void:
	camp = p_camp
	bots = p_bots.duplicate()
	_home.clear()
	_officers.clear()
	for raw in bots:
		var b := raw as SquadBot
		_home[b.get_instance_id()] = [b.global_position, b.rotation.y]
		if String(b.get_meta("profile", "")) == "officer":
			_officers.append(b)
	has_stimulus = false
	last_stimulus_pos = Vector3.ZERO
	_has_hq_rally = false
	if camp != null:
		var bb := camp.get_camp_bounds()
		last_stimulus_pos = bb.get_center()
		last_stimulus_pos.y = 0.0
		_compute_hq_rally()


func _physics_process(delta: float) -> void:
	if auto_tick:
		tick(delta)


## Marks "t = 0" for the t_suspicious / t_alert / t_combat statistics (RaidManager calls it when the live test starts).
func mark_live() -> void:
	_live_t0 = _time


func level_name(l: int = -1) -> String:
	return Level.keys()[level if l < 0 else l]


# =================================================================================================
# Reports
# =================================================================================================
## kind: Stim. `reporter` is the bot that perceived it (any Node with is_combatant()), `source` the culprit (shooter / dead
## bot) used for the log reason only.
func report_stimulus(kind: int, pos: Vector3, reporter = null, source = null) -> void:
	match kind:
		Stim.GUNSHOT_SUPPRESSED, Stim.NEAR_MISS, Stim.SAW_BODY:
			_raise(Level.SUSPICIOUS, kind, pos, reporter, source)
		Stim.GUNSHOT_LOUD, Stim.PATROL_MISSING:
			_raise(Level.ALERT, kind, pos, reporter, source)
		Stim.TOOK_HIT, Stim.CONTACT:
			_queue_report(kind, pos, reporter, null)


## Starts the radio count for "a bot saw a SWAT". COMBAT only if the reporter is still a combatant RADIO_DELAY later.
func report_contact(reporter, enemy) -> void:
	var epos: Vector3 = (enemy as Node3D).global_position if enemy != null and is_instance_valid(enemy) else last_stimulus_pos
	if enemy != null and is_instance_valid(enemy):
		_contact_pos = epos
		_contact_time = _time
	if level == Level.COMBAT:
		last_stimulus_pos = epos
		has_stimulus = true
		_last_stim_time = _time
		return
	_queue_report(Stim.CONTACT, epos, reporter, enemy)


func on_enemy_died(bot) -> void:
	var pos: Vector3 = (bot as Node3D).global_position
	_bodies.append({"bot": bot, "pos": pos, "seen": false})
	for raw in bots:
		var b := raw as SquadBot
		if b == bot or not b.is_alive() or b.morale == null:
			continue
		if b.global_position.distance_to(pos) <= 10.0:
			b.morale.on_event("ally_died_near")
	if _officers.has(bot):
		_officers.erase(bot)
		for raw in bots:
			var b2 := raw as SquadBot
			if b2 != bot and b2.is_alive() and b2.morale != null:
				b2.morale.on_event("officer_died")
	if String(bot.get_meta("group", "")) == "patrol":
		_patrol_pending.append({"bot": bot, "gid": int(bot.get_meta("group_id", -1)), "pos": pos, "t": _time})


func on_bot_routed(_bot) -> void:
	_routs += 1


func on_bot_rallied(_bot) -> void:
	_rallies += 1


func on_bot_surrendered(_bot) -> void:
	_surrenders += 1


func force_level(l: int, reason := "debug") -> void:
	_last_stim_time = _time
	if l == level:
		return
	_set_level(l, "forced (%s)" % reason)


func get_officers() -> Array:
	return _officers


func get_stats() -> Dictionary:
	return {
		"level": level,
		"t_suspicious": _rel(_t_first[Level.SUSPICIOUS]),
		"t_alert": _rel(_t_first[Level.ALERT]),
		"t_combat": _rel(_t_first[Level.COMBAT]),
		"routs": _routs,
		"rallies": _rallies,
		"surrenders": _surrenders,
		"qrf_sent": _qrf_sent,
		"bodies_found": _bodies_found,
		"poll_ms_avg": (float(_poll_us_sum) / maxf(1.0, float(_poll_count))) / 1000.0,
		"poll_ms_max": float(_poll_us_max) / 1000.0,
	}


func get_time_in_level() -> float:
	return _time - _level_since


## HUD / tools summary: living-combatant morale average, bots currently routing, surrendered / dead counts.
func get_summary() -> Dictionary:
	var msum := 0.0
	var mcount := 0
	var routing_now := 0
	var surr := 0
	var dead := 0
	for raw in bots:
		var b := raw as SquadBot
		if not is_instance_valid(b):
			continue
		if not b.is_alive():
			dead += 1
			continue
		if b.surrendered:
			surr += 1
			continue
		if b.morale != null:
			msum += b.morale.value
			mcount += 1
		if b.routing:
			routing_now += 1
	return {
		"level": level, "time_in_level": get_time_in_level(),
		"morale_avg": msum / maxf(1.0, float(mcount)), "routing": routing_now,
		"surrendered": surr, "dead": dead, "neutralized": dead + surr, "total": bots.size(),
	}


func _rel(t: float) -> float:
	return -1.0 if t < 0.0 else t - _live_t0


# =================================================================================================
# Tick
# =================================================================================================
func tick(delta: float) -> void:
	_time += delta
	_tick_pending(delta)
	_decay()
	_poll_acc += delta
	if _poll_acc >= POLL:
		_poll_acc = 0.0
		var t0 := Time.get_ticks_usec()
		_poll()
		var us := Time.get_ticks_usec() - t0
		_poll_us_sum += us
		_poll_us_max = maxi(_poll_us_max, us)
		_poll_count += 1


func _queue_report(kind: int, pos: Vector3, reporter, enemy) -> void:
	if reporter == null:
		return
	if level == Level.COMBAT or (kind == Stim.TOOK_HIT and level >= Level.ALERT):
		last_stimulus_pos = pos
		has_stimulus = true
		_last_stim_time = _time
		return
	var id: int = reporter.get_instance_id()
	if _pending.has(id):
		return
	_pending[id] = {"kind": kind, "pos": pos, "t": RADIO_DELAY, "who": reporter, "enemy": enemy}


func _tick_pending(delta: float) -> void:
	if _pending.is_empty():
		return
	var done: Array = []
	for id in _pending:
		var e: Dictionary = _pending[id]
		e["t"] = float(e["t"]) - delta
		if float(e["t"]) <= 0.0:
			done.append(id)
	for id in done:
		var e: Dictionary = _pending[id]
		_pending.erase(id)
		var who = e["who"]
		if who == null or not is_instance_valid(who) or not who.is_combatant():
			continue # the reporter died / surrendered before the radio call went out
		if int(e["kind"]) == Stim.CONTACT:
			_patrol_pending.clear()
			_raise(Level.COMBAT, Stim.CONTACT, e["pos"], who, e["enemy"])
		else:
			_raise(Level.ALERT, Stim.TOOK_HIT, e["pos"], who, null)


func _decay() -> void:
	if level == Level.CALM:
		return
	var since := _time - maxf(_last_stim_time, _level_since)
	match level:
		Level.SUSPICIOUS:
			if since >= SUSPICIOUS_DECAY:
				_set_level(Level.CALM, "no stimulus for %.0f s" % SUSPICIOUS_DECAY)
		Level.ALERT:
			if not _ever_combat and since >= ALERT_DECAY:
				_set_level(Level.SUSPICIOUS, "no stimulus for %.0f s" % ALERT_DECAY)
		Level.COMBAT:
			if since >= COMBAT_DECAY:
				_set_level(Level.ALERT, "no contact for %.0f s" % COMBAT_DECAY)


func _raise(target: int, kind: int, pos: Vector3, reporter, source) -> void:
	last_stimulus_pos = pos
	has_stimulus = true
	_last_stim_time = _time
	var raised := target > level
	if not raised:
		# every bot in earshot reports every shot: coalesce repeats of the same kind within 0.25 s
		if _time - float(_raise_t.get(kind, -9.0)) < 0.25:
			return
		_raise_t[kind] = _time
	if raised:
		var by = source if source != null else reporter
		var who := String(by.bot_name) if by != null and is_instance_valid(by) and "bot_name" in by else "?"
		_set_level(target, "%s by %s @ (%.0f,%.0f)" % [Stim.keys()[kind], who, pos.x, pos.z])
	if level < Level.COMBAT and kind != Stim.CONTACT and kind != Stim.TOOK_HIT:
		_maybe_investigate(pos)


func _set_level(new_level: int, reason: String) -> void:
	var old := level
	level = new_level
	_level_since = _time
	if new_level == Level.COMBAT:
		_ever_combat = true
	if new_level > old:
		for l in _t_first:
			if int(l) <= new_level and float(_t_first[l]) < 0.0:
				_t_first[l] = _time
	level_changed.emit(old, new_level, reason)
	if new_level > old:
		_widen_vision()
		if new_level >= Level.ALERT and old < Level.ALERT:
			_alert_entry()
		if new_level == Level.COMBAT and old < Level.COMBAT:
			_combat_entry()
	elif new_level == Level.CALM:
		_stand_down()


# =================================================================================================
# Level effects
# =================================================================================================
func _widen_vision() -> void:
	for raw in bots:
		var b := raw as SquadBot
		if is_instance_valid(b) and b.is_alive() and not b.dormant:
			b.widen_vision(WIDE_VISION_TIME)


func _group_of(b: SquadBot) -> String:
	return String(b.get_meta("group", ""))


func _alert_entry() -> void:
	var barracks: Array = []
	for raw in bots:
		var b := raw as SquadBot
		if not is_instance_valid(b) or not b.is_alive() or b.surrendered or _group_of(b) != "barrack":
			continue
		barracks.append(b)
		if b.dormant:
			b.schedule_wake(randf_range(ALERT_WAKE_MIN, ALERT_WAKE_MAX))
	# QRF: up to 2 teams x 6, nearest to the stimulus first
	barracks.sort_custom(func(a, c): return a.global_position.distance_squared_to(last_stimulus_pos) < c.global_position.distance_squared_to(last_stimulus_pos))
	_qrf_ids.clear()
	for i in mini(QRF_SIZE, barracks.size()):
		_qrf_ids[(barracks[i] as SquadBot).get_instance_id()] = true


func _combat_entry() -> void:
	for raw in bots:
		var b := raw as SquadBot
		if not is_instance_valid(b) or not b.is_alive() or b.surrendered:
			continue
		if b.dormant:
			b.schedule_wake(randf_range(0.3, COMBAT_WAKE_MAX))
		if b.morale != null:
			b.morale.on_event("camp_combat")
	_last_broadcast = -999.0
	_combat_broadcast()


func _stand_down() -> void:
	for raw in bots:
		var b := raw as SquadBot
		if not is_instance_valid(b) or not b.is_alive() or b.surrendered or b.dormant or b.routing:
			continue
		if b.duty == "":
			var h: Array = _home.get(b.get_instance_id(), [b.global_position, b.rotation.y])
			b.set_duty("post", h[0], h[1])


## Relays the last seen SWAT position to the camp radio net (RADIO_NET_GROUPS + officers) without intel,
## 1 per BROADCAST_PERIOD. Error grows with the age of the report; reports older than CONTACT_TTL are dropped.
## No live / omniscient positions: only what a garrison bot saw (report_contact snapshot).
func _combat_broadcast() -> void:
	if _time - _last_broadcast < BROADCAST_PERIOD:
		return
	_last_broadcast = _time
	var age := _time - _contact_time
	if age > CONTACT_TTL:
		return
	var err := minf(BROADCAST_JITTER + BROADCAST_AGE_ERR * age, BROADCAST_MAX_ERR)
	for raw in bots:
		var b := raw as SquadBot
		if not is_instance_valid(b) or not b.is_combatant() or b.dormant or b.routing or b.has_intel():
			continue
		if not is_on_radio_net(b):
			continue
		b.receive_garrison_intel(_contact_pos + Vector3(randf_range(-err, err), 0.0, randf_range(-err, err)))


func is_on_radio_net(b: SquadBot) -> bool:
	return RADIO_NET_GROUPS.has(_group_of(b)) or _officers.has(b)


## SUSPICIOUS-grade response: the 2 nearest awake bots (no towers; at ALERT+ only bots without a post) go and look.
func _maybe_investigate(pos: Vector3) -> void:
	if _time - _last_invest_time < INVESTIGATE_COOLDOWN and pos.distance_to(_last_invest_pos) < 12.0:
		return
	var cands: Array = []
	for raw in bots:
		var b := raw as SquadBot
		if not is_instance_valid(b) or not b.is_combatant() or b.dormant or b.routing or b.ready_hold_mode:
			continue
		if _group_of(b) == "tower" or b.has_intel() or b.is_investigating():
			continue
		if level >= Level.ALERT and b.duty == "post":
			continue
		cands.append(b)
	if cands.is_empty():
		return
	_last_invest_time = _time
	_last_invest_pos = pos
	cands.sort_custom(func(a, c): return a.global_position.distance_squared_to(pos) < c.global_position.distance_squared_to(pos))
	for i in mini(2, cands.size()):
		(cands[i] as SquadBot).investigate(pos)


# =================================================================================================
# 1 Hz poll
# =================================================================================================
func _poll() -> void:
	_prune()
	if level >= Level.SUSPICIOUS:
		_widen_vision()
	if level < Level.COMBAT and not _bodies.is_empty():
		_check_bodies()
	_check_patrol_missing()
	if level >= Level.ALERT:
		_manage_barracks()
	if level == Level.COMBAT:
		_combat_broadcast()


func _prune() -> void:
	if _bodies.size() > 64:
		_bodies = _bodies.filter(func(b): return not bool(b["seen"]))


func _check_bodies() -> void:
	for body in _bodies:
		if bool(body["seen"]):
			continue
		var bpos: Vector3 = body["pos"]
		for raw in bots:
			var b := raw as SquadBot
			if not is_instance_valid(b) or not b.is_combatant() or b.dormant or b.ready_hold_mode or b == body["bot"]:
				continue
			var to := bpos - b.global_position
			to.y = 0.0
			var d := to.length()
			if d > BODY_SEE_RANGE:
				continue
			if d > 7.0 and b.get_alert_timer() <= 0.0:
				var fwd := -b.global_basis.z
				fwd.y = 0.0
				if fwd.length_squared() > 0.001 and fwd.normalized().dot(to.normalized()) < -0.15:
					continue
			var eye := b.global_position + Vector3(0.0, 1.38, 0.0)
			if not b.has_los_point(eye, bpos + Vector3(0.0, 0.3, 0.0)):
				continue
			body["seen"] = true
			_bodies_found += 1
			_patrol_pending = _patrol_pending.filter(func(p): return p["bot"] != body["bot"])
			report_stimulus(Stim.SAW_BODY, bpos, b, body["bot"])
			break


func _check_patrol_missing() -> void:
	if _patrol_pending.is_empty():
		return
	var keep: Array = []
	for p in _patrol_pending:
		if _time - float(p["t"]) >= PATROL_MISSING_DELAY:
			if level < Level.COMBAT:
				report_stimulus(Stim.PATROL_MISSING, p["pos"], null, p["bot"])
		else:
			keep.append(p)
	_patrol_pending = keep


## ALERT+: barrack bots that are awake now become QRF (with intel at the stimulus) or hold a post at the nearest door.
func _manage_barracks() -> void:
	for raw in bots:
		var b := raw as SquadBot
		if not is_instance_valid(b) or not b.is_combatant() or b.dormant or _group_of(b) != "barrack" or b.duty != "sleep":
			continue
		var id := b.get_instance_id()
		if _qrf_ids.has(id):
			b.duty = ""
			if not _qrf_done.has(id):
				_qrf_done[id] = true
				_qrf_sent += 1
			b.receive_garrison_intel(last_stimulus_pos + Vector3(randf_range(-2.0, 2.0), 0.0, randf_range(-2.0, 2.0)))
		else:
			var door := _door_for(b)
			b.set_duty("post", door[0], door[1])


## [pos, yaw] of the barrack entry point nearest to the bot; falls back to the bot's home.
func _door_for(b: SquadBot) -> Array:
	var best_p := Vector3.ZERO
	var best_d := INF
	var best_c := Vector3.ZERO
	if camp != null:
		var bid := "B%d" % int(b.get_meta("group_id", 0))
		for rv in camp.get_rooms():
			if rv.building_id != bid:
				continue
			for ep in rv.entry_points:
				var d := ep.distance_squared_to(b.global_position)
				if d < best_d:
					best_d = d
					best_p = ep
					best_c = rv.bounds.get_center()
	if best_d == INF:
		var h: Array = _home.get(b.get_instance_id(), [b.global_position, b.rotation.y])
		return [h[0], h[1]]
	var out := best_p - best_c
	out.y = 0.0
	var yaw := atan2(-out.x, -out.z) if out.length_squared() > 0.01 else b.rotation.y
	return [best_p, yaw]


# =================================================================================================
# Rally point
# =================================================================================================
func _compute_hq_rally() -> void:
	var hall: RoomVolume = null
	var sum := Vector3.ZERO
	var n := 0
	for rv in camp.get_rooms():
		if rv.room_id == "HQ_HALL":
			hall = rv
		elif rv.room_id.begins_with("HQ_R"):
			sum += rv.bounds.get_center()
			n += 1
	var c := Vector3.ZERO
	if hall != null:
		c = hall.bounds.get_center()
	elif n > 0:
		c = sum / float(n)
	else:
		return
	c.y = 0.0
	_rally_hq = NavigationServer3D.map_get_closest_point(camp.get_navigation_map(), c)
	_has_hq_rally = true


## Rout destination: centre of the HQ; without an HQ the camp point farthest from the nearest SWAT.
func get_rally_point(from: Vector3 = Vector3.ZERO) -> Vector3:
	if _has_hq_rally:
		return _rally_hq
	if camp == null:
		return from
	var bb := camp.get_camp_bounds()
	var c := bb.get_center()
	var e := bb.size * 0.3
	var cands: Array[Vector3] = [c, c + Vector3(e.x, 0, e.z), c + Vector3(-e.x, 0, e.z), c + Vector3(e.x, 0, -e.z), c + Vector3(-e.x, 0, -e.z)]
	var best := c
	var best_score := -INF
	var swats: Array = []
	for node in SquadBot.get_all_bots(get_tree()):
		var s := node as SquadBot
		if s.team == 0 and s.is_alive():
			swats.append(s.global_position)
	for p in cands:
		var q := Vector3(p.x, 0.0, p.z)
		var md := INF
		for sp in swats:
			md = minf(md, q.distance_to(sp))
		if md == INF:
			md = 0.0
		if md > best_score:
			best_score = md
			best = q
	return NavigationServer3D.map_get_closest_point(camp.get_navigation_map(), best)
