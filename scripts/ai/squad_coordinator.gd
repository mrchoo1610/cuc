class_name SquadCoordinator
extends RefCounted
## Per-team tactical blackboard enabling inter-class coordination:
## - Suppression requests (from reloading, bandaging, flanking, or medic-aid teammates)
## - Medic buddy-aid assignment so only one medic rushes each bleeding teammate
## - Shared enemy vulnerability intel & focus-fire target selection

var team_id: int = 0
var _suppression_requests: Array[Dictionary] = []
var _medic_claims: Dictionary = {} # medic_instance_id -> patient_bot
var _enemy_openings: Dictionary = {} # enemy_instance_id -> { "bot": SquadBot, "pos": Vector3, "ttl": float }
var _focus_target: Node3D = null
var _focus_ttl := 0.0
var _room_sectors: Dictionary = {} # room_id -> { sector_idx -> bot_instance_id }
var _sync_shots: Dictionary = {} # target_instance_id -> { "target": Node3D, "shooters": Array[Node], "ttl": float }


func _init(p_team_id: int = 0) -> void:
	team_id = p_team_id


func tick(delta: float) -> void:
	if _focus_ttl > 0.0:
		_focus_ttl = maxf(0.0, _focus_ttl - delta)
	if _focus_ttl <= 0.0 or _focus_target == null or not is_instance_valid(_focus_target) or (_focus_target.has_method("is_alive") and not _focus_target.is_alive()):
		_focus_target = null
		_focus_ttl = 0.0

	for i in range(_suppression_requests.size() - 1, -1, -1):
		var req: Dictionary = _suppression_requests[i]
		req["ttl"] = float(req["ttl"]) - delta
		var bot: Object = req.get("requester")
		if req["ttl"] <= 0.0 or bot == null or not is_instance_valid(bot) or (bot.has_method("is_alive") and not bot.is_alive()):
			_suppression_requests.remove_at(i)

	var dead_openings: Array = []
	for eid in _enemy_openings:
		var entry: Dictionary = _enemy_openings[eid]
		entry["ttl"] = float(entry["ttl"]) - delta
		var ebot: Object = entry.get("bot")
		if entry["ttl"] <= 0.0 or ebot == null or not is_instance_valid(ebot) or (ebot.has_method("is_alive") and not ebot.is_alive()):
			dead_openings.append(eid)
	for eid in dead_openings:
		_enemy_openings.erase(eid)

	var dead_claims: Array = []
	for mid in _medic_claims:
		var patient: Object = _medic_claims[mid]
		if patient == null or not is_instance_valid(patient) or (patient.has_method("is_alive") and not patient.is_alive()) or not bool(patient.get("bleeding")):
			dead_claims.append(mid)
	for mid in dead_claims:
		_medic_claims.erase(mid)

	var dead_sync: Array = []
	for tid in _sync_shots:
		var entry: Dictionary = _sync_shots[tid]
		entry["ttl"] = float(entry["ttl"]) - delta
		var tgt: Object = entry.get("target")
		if entry["ttl"] <= 0.0 or tgt == null or not is_instance_valid(tgt) or (tgt.has_method("is_alive") and not tgt.is_alive()):
			dead_sync.append(tid)
	for tid in dead_sync:
		_sync_shots.erase(tid)


func request_cover_fire(requester: Node, target_pos: Vector3, duration: float = 3.0, priority: float = 1.0) -> void:
	if requester == null or not is_instance_valid(requester):
		return
	for req in _suppression_requests:
		if req.get("requester") == requester:
			req["pos"] = target_pos
			req["ttl"] = maxf(float(req["ttl"]), duration)
			req["priority"] = maxf(float(req["priority"]), priority)
			return
	_suppression_requests.append({
		"requester": requester,
		"pos": target_pos,
		"ttl": duration,
		"priority": priority,
	})


func get_suppression_target(supporter: Node3D) -> Dictionary:
	var best: Dictionary = {}
	var best_score := -INF
	for req in _suppression_requests:
		var requester: Object = req.get("requester")
		if requester == supporter or requester == null or not is_instance_valid(requester):
			continue
		var pos: Vector3 = req["pos"]
		var dist := supporter.global_position.distance_to(pos)
		if dist > 36.0:
			continue
		var score := float(req.get("priority", 1.0)) * 20.0 - dist * 0.4
		if score > best_score:
			best_score = score
			best = {"active": true, "pos": pos, "requester": requester}
	return best


func report_focus_target(enemy: Node3D, ttl: float = 2.0) -> void:
	if enemy == null or not is_instance_valid(enemy):
		return
	if _focus_target == null or not is_instance_valid(_focus_target) or _focus_ttl <= 0.4:
		_focus_target = enemy
		_focus_ttl = ttl
	elif _focus_target == enemy:
		_focus_ttl = maxf(_focus_ttl, ttl)


func get_focus_target() -> Node3D:
	if _focus_target != null and is_instance_valid(_focus_target):
		return _focus_target
	return null


func report_enemy_opening(enemy: Node3D, pos: Vector3, ttl: float = 2.5) -> void:
	if enemy == null or not is_instance_valid(enemy):
		return
	_enemy_openings[enemy.get_instance_id()] = {
		"bot": enemy,
		"pos": pos,
		"ttl": ttl,
	}


func get_best_enemy_opening(from_pos: Vector3, max_dist: float = 18.0) -> Dictionary:
	var best: Dictionary = {}
	var best_dist := max_dist
	for eid in _enemy_openings:
		var entry: Dictionary = _enemy_openings[eid]
		var pos: Vector3 = entry["pos"]
		var d := from_pos.distance_to(pos)
		if d <= best_dist:
			best_dist = d
			best = entry
	return best


func claim_wounded_ally(medic: Node, candidates: Array) -> Node:
	if medic == null or not is_instance_valid(medic):
		return null
	var medic_id := medic.get_instance_id()
	var existing: Object = _medic_claims.get(medic_id)
	if existing != null and is_instance_valid(existing) and existing.has_method("is_alive") and existing.is_alive() and bool(existing.get("bleeding")):
		return existing as Node

	var claimed_ids: Dictionary = {}
	for mid in _medic_claims:
		if mid == medic_id:
			continue
		var p: Object = _medic_claims[mid]
		if p != null and is_instance_valid(p):
			claimed_ids[p.get_instance_id()] = true

	var best_patient: Node = null
	var best_score := -INF
	var medic_pos := (medic as Node3D).global_position
	for c in candidates:
		if c == null or not is_instance_valid(c) or c == medic:
			continue
		if not c.has_method("is_alive") or not c.is_alive():
			continue
		if int(c.get("team")) != team_id or not bool(c.get("bleeding")):
			continue
		if claimed_ids.has(c.get_instance_id()):
			continue
		var bleed_left := float(c.get("bleed_timer"))
		var dist := medic_pos.distance_to((c as Node3D).global_position)
		if dist > 26.0:
			continue
		# Prefer patients in cover or close by so Medic does not cross open fire needlessly.
		var in_cov := bool(c.get("is_in_cover"))
		var score := (30.0 - clampf(bleed_left, 0.0, 30.0)) * 2.0 - dist * 0.75 + (14.0 if in_cov else -8.0)
		if bool(c.get("crawling")):
			score += 6.0
		if score > best_score:
			best_score = score
			best_patient = c as Node

	if best_patient != null:
		_medic_claims[medic_id] = best_patient
	else:
		_medic_claims.erase(medic_id)
	return best_patient


func release_medic_claim(medic: Node) -> void:
	if medic != null:
		_medic_claims.erase(medic.get_instance_id())


## Assigns a distinct sector index (0..3) in a room to `bot` during Stack & Breach.
func claim_sector(bot: Node, room_id: String, preferred_idx: int = -1, max_sectors: int = 4) -> int:
	if bot == null or not is_instance_valid(bot) or room_id.is_empty():
		return -1
	var bid := bot.get_instance_id()
	if not _room_sectors.has(room_id):
		_room_sectors[room_id] = {}
	var claims: Dictionary = _room_sectors[room_id]
	# Return existing claim if bot already claimed one
	for s_idx in claims:
		if int(claims[s_idx]) == bid:
			return int(s_idx)
	if preferred_idx >= 0 and preferred_idx < max_sectors and not claims.has(preferred_idx):
		claims[preferred_idx] = bid
		return preferred_idx
	for i in range(max_sectors):
		if not claims.has(i):
			claims[i] = bid
			return i
	return -1


func get_sector_claim(bot: Node, room_id: String) -> int:
	if bot == null or not is_instance_valid(bot) or not _room_sectors.has(room_id):
		return -1
	var bid := bot.get_instance_id()
	var claims: Dictionary = _room_sectors[room_id]
	for s_idx in claims:
		if int(claims[s_idx]) == bid:
			return int(s_idx)
	return -1


func get_room_sector_claims(room_id: String) -> Dictionary:
	return (_room_sectors.get(room_id, {}) as Dictionary).duplicate()


func release_room_claims(room_id: String) -> void:
	_room_sectors.erase(room_id)


func request_sync_shot(bot: Node, target: Node3D, ttl: float = 2.0) -> void:
	if bot == null or target == null or not is_instance_valid(bot) or not is_instance_valid(target):
		return
	var tid := target.get_instance_id()
	if not _sync_shots.has(tid):
		_sync_shots[tid] = {"target": target, "shooters": [bot], "ttl": ttl}
	else:
		var entry: Dictionary = _sync_shots[tid]
		var shooters: Array = entry["shooters"]
		if not shooters.has(bot):
			shooters.append(bot)
		entry["ttl"] = maxf(float(entry["ttl"]), ttl)


func sync_shot(bot: Node) -> Node3D:
	if bot == null or not is_instance_valid(bot):
		return null
	for tid in _sync_shots:
		var entry: Dictionary = _sync_shots[tid]
		var shooters: Array = entry["shooters"]
		if shooters.size() >= 2 and shooters.has(bot):
			var tgt: Object = entry.get("target")
			if tgt != null and is_instance_valid(tgt) and (not tgt.has_method("is_alive") or tgt.is_alive()):
				return tgt as Node3D
	return null
