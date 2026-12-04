class_name FireteamLeader
extends RefCounted
## Phase 3 tactical layer (docs/FIRETEAM.md): one fireteam of 1-4 SquadBots.
##   TRAVEL    : point walks the route, the others hold a Formation slot, cohesion wait.
##   BOUNDING  : (any member has intel / was shot at) two pairs leapfrog between cover, one pair BOUND, the other OVERWATCH.
##   HOLD      : a lone survivor in contact.
##   ARRIVED   : point reached the last waypoint -> everybody takes cover around the objective (Phase 4 replaces this by room clearing).
## The leader only hands out tasks (SquadBot.set_task); shooting / reload / medic stay in the bot AI. Ticked at 4 Hz by RaidManager.

enum Mode { TRAVEL, BOUNDING, HOLD, ARRIVED, CLEARING, DRILL } # DRILL: tasks are handed out by the RaidCommander (gate assault)

const WAYPOINT_REACHED := 2.5
const COHESION_FACTOR := 2.5 # a follower farther than spacing x this from its slot makes the point wait
const COHESION_GIVEUP := 6.0 # s of waiting before the straggler is ignored
const COHESION_IGNORE_FOR := 20.0
const CONTACT_FIRE_WINDOW := 3.0 # was shot at within this many seconds = contact
const QUIET_FIRE_WINDOW := 1.0 # ... and for the "quiet" timer that returns to TRAVEL
const QUIET_TO_TRAVEL := 6.0
const BOUND_TIMEOUT := 7.0
const HOLD_SWAP_TIME := 2.5 # a pair that found no cover (HOLD fallback) hands over after this long
const OVERWATCH_READY_TIME := 0.8
const BOUND_MIN_DIST := 3.0
const BOUND_FORWARD_DOT := 0.3
const BOUND_PAIR_GAP := 4.0
const ARRIVE_COVER_RADIUS := 10.0
const STUCK_TIME := 8.0
const FILE_NEAR_CAMP := 4.0
const FILE_NEAR_GATE := 12.0

var name := "Red"
var members: Array[SquadBot] = []
var route := PackedVector3Array()
var mode: Mode = Mode.TRAVEL
var spacing := 3.0 # doctrine.formation_spacing (Phase 5)
var bound_length := 8.5 # doctrine.bound_length (Phase 5)
var aggression := 0.70 # doctrine.aggression (Phase 5): scales push cadence & leap distance
var bound_timeout := BOUND_TIMEOUT # doctrine.bound_timeout (P9.18); non-press bounds only
var cohesion_factor := COHESION_FACTOR # doctrine.cohesion_factor (P9.18)
var travel_speed := 0.65 # tactical walking pace in TRAVEL
var route_idx := 0
var formation_type: Formation.Type = Formation.Type.WEDGE
## Callable(String) for mode-change log lines (RaidManager hooks it to the HUD log).
var log_cb := Callable()

var _camp: EnemyCamp = null
var _nav_map := RID()
var _covers: Array = []
var _gates: Array[Vector3] = []
var _camp_rect := Rect2()
var _cum := PackedFloat32Array()
var _time := 0.0
var _heading := Vector3(0.0, 0.0, -1.0)
var _quiet := 0.0
var _wait_t := 0.0
var _ignore: Dictionary = {} # SquadBot -> game time until which cohesion ignores it
var _stuck_t := 0.0
var _stuck_ref := Vector3.INF
var _mover := 0 # which pair bounds: 0 = A, 1 = B
var _pairs: Array = [[], []]
var _paired_count := -1
var _bound_t := 0.0
var _ow_ready_t := 0.0
var _mover_hold := false
var _slots: Array[Vector3] = []
var _bound_targets: Array[Vector3] = []
var _progress := 0.0
var _swaps := 0
var _contact_time := 0.0
var _slot_err_sum := 0.0
var _slot_err_n := 0
var _spread_max := 0.0
var _spread_sum := 0.0
var _spread_n := 0
var _tick_us_max := 0
var _tick_us_sum := 0
var _tick_n := 0
var _arrived_assigned := false
var _active_drill: Drills.StackBreachDrill = null
var _drill_enemies: Array = []
var _finished_room: RoomVolume = null


func setup(p_name: String, bots: Array[SquadBot], p_route: PackedVector3Array, camp: EnemyCamp, nav_map: RID) -> void:
	name = p_name
	members = bots.duplicate()
	route = p_route
	_camp = camp
	_nav_map = nav_map
	_cum = PackedFloat32Array()
	var acc := 0.0
	for i in route.size():
		if i > 0:
			acc += Vector2(route[i].x - route[i - 1].x, route[i].z - route[i - 1].z).length()
		_cum.append(acc)
	route_idx = mini(1, maxi(0, route.size() - 1))
	_gates.clear()
	if camp != null:
		_covers = camp.get_cover_points()
		for g in camp.get_gates():
			_gates.append(g["pos"])
		var bb := camp.get_camp_bounds()
		_camp_rect = Rect2(bb.position.x, bb.position.z, bb.size.x, bb.size.z).grow(FILE_NEAR_CAMP)
	for b in members:
		b.fireteam = self
	if not members.is_empty() and route.size() >= 2:
		var d := Vector2(route[1].x - route[0].x, route[1].z - route[0].z)
		if d.length_squared() > 0.01:
			_heading = Vector3(d.x, 0.0, d.y).normalized()


func set_route(p_route: PackedVector3Array) -> void:
	route = p_route
	_cum = PackedFloat32Array()
	var acc := 0.0
	for i in route.size():
		if i > 0:
			acc += Vector2(route[i].x - route[i - 1].x, route[i].z - route[i - 1].z).length()
		_cum.append(acc)
	route_idx = mini(1, maxi(0, route.size() - 1))
	_stuck_t = 0.0
	_stuck_ref = Vector3.INF


func apply_doctrine(d: SwatDoctrine) -> void:
	if d == null:
		return
	spacing = d.formation_spacing
	bound_length = d.bound_length
	aggression = d.aggression
	bound_timeout = d.bound_timeout
	cohesion_factor = d.cohesion_factor


func alive_members() -> Array[SquadBot]:
	var out: Array[SquadBot] = []
	for b in members:
		if is_instance_valid(b) and b.is_alive():
			out.append(b)
	return out


## Pair split table (P3.4): indices into the alive list. 4 -> [0,1] [2,3]; 3 -> [0,1] [2]; 2 -> [0] [1]; 1 -> [0] [].
static func split_indices(n: int) -> Array:
	var a: Array = []
	var b: Array = []
	match n:
		0:
			pass
		1:
			a = [0]
		2:
			a = [0]
			b = [1]
		_:
			a = [0, 1]
			for i in range(2, n):
				b.append(i)
	return [a, b]


## The current pairs built from the living members.
func compute_pairs() -> Array:
	var alive := alive_members()
	var idx := split_indices(alive.size())
	var out: Array = [[], []]
	for k in 2:
		for i in idx[k]:
			(out[k] as Array).append(alive[i])
	return out


# =================================================================================================
# Tick
# =================================================================================================
func tick(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_time += delta
	var alive := alive_members()
	if not alive.is_empty():
		if mode == Mode.CLEARING and _active_drill != null:
			_active_drill.tick(delta, alive, _drill_enemies)
			if _active_drill.phase == Drills.StackBreachDrill.Phase.DONE:
				_finished_room = _active_drill.room
				_active_drill.release_rear_guard()
				_active_drill = null
				_enter(Mode.ARRIVED, "room cleared")
		elif mode == Mode.DRILL:
			_update_route(alive) # progress stats only; the commander's drill owns the tasks
		else:
			_update_route(alive)
			var arrived := route.size() > 0 and route_idx >= route.size()
			if arrived and not alive.is_empty():
				var c := Vector3.ZERO
				for b in alive:
					c += b.global_position
				c /= float(alive.size())
				if _flat_dist(c, route[route.size() - 1]) > ARRIVE_COVER_RADIUS:
					arrived = false
			var contact := _in_contact(alive)
			var quiet_now := _is_quiet(alive)
			if quiet_now:
				_quiet += delta
			else:
				_quiet = 0.0
			if mode == Mode.BOUNDING or mode == Mode.HOLD:
				_contact_time += delta
			if arrived and mode != Mode.ARRIVED:
				_enter(Mode.ARRIVED, "reached objective")
			match mode:
				Mode.TRAVEL:
					if contact:
						_enter(Mode.HOLD if alive.size() == 1 else Mode.BOUNDING, "contact")
				Mode.BOUNDING, Mode.HOLD:
					if _quiet >= QUIET_TO_TRAVEL:
						_enter(Mode.TRAVEL, "quiet %ds" % int(QUIET_TO_TRAVEL))
					elif alive.size() == 1 and mode == Mode.BOUNDING:
						_enter(Mode.HOLD, "last member")
			match mode:
				Mode.TRAVEL:
					_tick_travel(alive, delta)
				Mode.BOUNDING:
					_tick_bounding(alive, delta)
				Mode.HOLD:
					_tick_hold(alive)
				Mode.ARRIVED:
					_tick_arrived(alive)
	var us := Time.get_ticks_usec() - t0
	_tick_us_max = maxi(_tick_us_max, us)
	_tick_us_sum += us
	_tick_n += 1


func is_clearing_room() -> bool:
	return mode == Mode.CLEARING and _active_drill != null


## Tactical Peel Back: step back 1-2 waypoints and bound the front pair toward rear cover.
func peel_back(steps: int = 1) -> void:
	if mode == Mode.CLEARING or route.is_empty():
		return
	route_idx = maxi(0, route_idx - maxi(1, steps))
	var alive := alive_members()
	if alive.size() < 2:
		return
	if _pairs[0].is_empty() and _pairs[1].is_empty():
		_pairs = compute_pairs()
		_paired_count = alive.size()
	var back_pt := _snap(route[route_idx])
	var mover: Array = _pairs[_mover]
	var other: Array = _pairs[1 - _mover]
	var face := -_heading
	for raw in other:
		var b := raw as SquadBot
		if is_instance_valid(b) and b.is_alive():
			var cp := _held_cover(b)
			b.set_task(SquadBot.TaskKind.OVERWATCH, cp.global_position if cp != null else b.global_position, cp, _heading, 1.0)
	for i in mover.size():
		var b := mover[i] as SquadBot
		if is_instance_valid(b) and b.is_alive():
			var off := _heading.cross(Vector3.UP) * (float(i) * 1.6 - 0.8)
			b.set_task(SquadBot.TaskKind.BOUND, _snap(back_pt + off), null, face, 1.0)
	if log_cb.is_valid():
		log_cb.call("%s: PEEL BACK -> wp %d" % [name, route_idx])


## The RaidCommander takes over task assignment (gate assault drill). The leader stops handing out tasks until end_external().
func begin_external(reason: String) -> void:
	if mode == Mode.CLEARING:
		return
	_enter(Mode.DRILL, reason)


func end_external(reason: String) -> void:
	if mode == Mode.DRILL:
		_enter(Mode.TRAVEL, reason)


## After a new route (commander): restart from TRAVEL (contact flips it back to BOUNDING on the next tick).
func resume_travel(reason: String) -> void:
	if mode == Mode.CLEARING:
		return
	_enter(Mode.TRAVEL, reason)


## Drop an unfinished room-clear drill (commander abort). Room claims stay with the coordinator's timeout.
func cancel_room_clear() -> void:
	if mode == Mode.CLEARING:
		if _active_drill != null:
			_active_drill.release_rear_guard()
		_active_drill = null
		_enter(Mode.TRAVEL, "room clear cancelled")


## Moves the living members of `other` into this team (regroup after heavy losses). `other` keeps no members.
func absorb(other: FireteamLeader) -> void:
	if other == null or other == self:
		return
	for b in other.alive_members():
		if not members.has(b):
			members.append(b)
			b.fireteam = self
	other.members.clear()
	_paired_count = -1
	_pairs = compute_pairs()
	_arrived_assigned = false


func consume_finished_room() -> RoomVolume:
	var r := _finished_room
	_finished_room = null
	return r


func start_room_clear(
	room: RoomVolume,
	door: Door,
	proj_parent: Node,
	bm: Node,
	vfx_parent: Node,
	coord: SquadCoordinator,
	enemy_bots: Array,
	all_doors: Array[Door] = []
) -> void:
	if room == null:
		return
	var alive := alive_members()
	var center := alive[0].global_position if not alive.is_empty() else Vector3.ZERO
	_drill_enemies = enemy_bots
	_active_drill = Drills.StackBreachDrill.new()
	_active_drill.setup(room, door, _nav_map, proj_parent, bm, vfx_parent, coord, center, all_doors)
	_enter(Mode.CLEARING, "clear %s" % room.room_id)


func _enter(new_mode: Mode, reason: String) -> void:
	if new_mode == mode:
		return
	var old := mode
	mode = new_mode
	_paired_count = -1
	_bound_t = 0.0
	_ow_ready_t = 0.0
	_mover = 0
	_mover_hold = false
	_wait_t = 0.0
	_stuck_t = 0.0
	_stuck_ref = Vector3.INF
	_arrived_assigned = false
	if new_mode == Mode.TRAVEL:
		_quiet = 0.0
	if log_cb.is_valid():
		log_cb.call("%s: %s -> %s (%s)" % [name, Mode.keys()[old], Mode.keys()[new_mode], reason])


func _in_contact(alive: Array[SquadBot]) -> bool:
	for b in alive:
		if b.has_intel() or b.took_fire_recently(CONTACT_FIRE_WINDOW):
			return true
	return false


func _is_quiet(alive: Array[SquadBot]) -> bool:
	for b in alive:
		if b.has_intel() or b.took_fire_recently(QUIET_FIRE_WINDOW):
			return false
	return true


func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _snap(p: Vector3) -> Vector3:
	if _nav_map.is_valid():
		return NavigationServer3D.map_get_closest_point(_nav_map, p)
	return p


# =================================================================================================
# Route
# =================================================================================================
func _update_route(alive: Array[SquadBot]) -> void:
	var guard := 0
	while route_idx < route.size() and guard < 4:
		var wp := route[route_idx]
		var close := false
		for b in alive:
			if _flat_dist(b.global_position, wp) < WAYPOINT_REACHED:
				close = true
				break
		if not close:
			break
		route_idx += 1
		guard += 1
	for b in alive:
		_progress = maxf(_progress, _project(b.global_position))


## Arc length along the route of the point on the segments around route_idx closest to `pos`.
func _project(pos: Vector3) -> float:
	if route.size() < 2:
		return 0.0
	var lo := maxi(0, route_idx - 2)
	var hi := mini(route.size() - 2, route_idx + 1)
	var best_d := INF
	var best_s := 0.0
	var p := Vector2(pos.x, pos.z)
	for i in range(lo, hi + 1):
		var a := Vector2(route[i].x, route[i].z)
		var ab := Vector2(route[i + 1].x, route[i + 1].z) - a
		var l2 := ab.length_squared()
		var t := 0.0 if l2 < 1.0e-6 else clampf((p - a).dot(ab) / l2, 0.0, 1.0)
		var d := p.distance_to(a + ab * t)
		if d < best_d:
			best_d = d
			best_s = _cum[i] + t * sqrt(l2)
	return best_s


## World point `s` metres along the route (clamped).
func _route_point_at(s: float) -> Vector3:
	if route.is_empty():
		return Vector3.ZERO
	if s <= 0.0 or route.size() == 1:
		return route[0]
	for i in range(1, route.size()):
		if s <= _cum[i]:
			var seg := _cum[i] - _cum[i - 1]
			var t := 0.0 if seg < 0.001 else (s - _cum[i - 1]) / seg
			return route[i - 1].lerp(route[i], t)
	return route[route.size() - 1]


func _route_heading(from: Vector3) -> Vector3:
	if route.is_empty():
		return _heading
	var wp := route[mini(route_idx, route.size() - 1)]
	var d := Vector3(wp.x - from.x, 0.0, wp.z - from.z)
	if d.length_squared() > 0.25:
		_heading = d.normalized()
	return _heading


func _near_camp_or_gate(p: Vector3) -> bool:
	if _camp_rect.has_point(Vector2(p.x, p.z)):
		return true
	for g in _gates:
		if _flat_dist(p, g) <= FILE_NEAR_GATE:
			return true
	return false


# =================================================================================================
# TRAVEL
# =================================================================================================
func _tick_travel(alive: Array[SquadBot], delta: float) -> void:
	var point := alive[0]
	var ppos := point.global_position
	var wp := route[mini(route_idx, route.size() - 1)] if not route.is_empty() else ppos
	var heading := _route_heading(ppos)
	formation_type = Formation.Type.FILE if _near_camp_or_gate(ppos) else Formation.Type.WEDGE
	var slots := Formation.get_slots(formation_type, ppos, heading, alive.size(), spacing)
	for i in range(1, slots.size()):
		slots[i] = _snap(slots[i])
	_slots = slots
	var right := heading.cross(Vector3.UP)

	# cohesion: the point waits for a straggler
	var worst := 0.0
	var worst_bot: SquadBot = null
	var err_sum := 0.0
	var spread := 0.0
	for i in range(1, alive.size()):
		var b := alive[i]
		var e := _flat_dist(b.global_position, slots[i])
		err_sum += e
		spread = maxf(spread, _flat_dist(b.global_position, ppos))
		if _ignore.has(b) and float(_ignore[b]) > _time:
			continue
		if e > worst:
			worst = e
			worst_bot = b
	if alive.size() > 1:
		_slot_err_sum += err_sum / float(alive.size() - 1)
		_slot_err_n += 1
		_spread_max = maxf(_spread_max, spread)
		_spread_sum += spread
		_spread_n += 1
	var wait := worst > spacing * cohesion_factor
	if wait:
		_wait_t += delta
		if _wait_t > COHESION_GIVEUP and worst_bot != null:
			_ignore[worst_bot] = _time + COHESION_IGNORE_FOR
			_wait_t = 0.0
			wait = false
	else:
		_wait_t = 0.0

	point.set_task(SquadBot.TaskKind.MOVE_TO, wp, null, heading, 0.0 if wait else travel_speed)
	for i in range(1, alive.size()):
		var b := alive[i]
		var face := heading
		if i == alive.size() - 1:
			face = -heading # the last man watches the rear
		elif i % 2 == 1:
			face = (-right + heading * 0.4).normalized()
		else:
			face = (right + heading * 0.4).normalized()
		var spd := travel_speed * 1.15
		if _flat_dist(b.global_position, slots[i]) > spacing * 0.7:
			spd = 1.0 # catch up
		b.set_task(SquadBot.TaskKind.FOLLOW_SLOT, slots[i], null, face, spd)

	# a point that cannot make progress skips the waypoint
	if wait:
		_stuck_t = 0.0
		_stuck_ref = ppos
	elif _stuck_ref == Vector3.INF or _flat_dist(ppos, _stuck_ref) > 0.6:
		_stuck_ref = ppos
		_stuck_t = 0.0
	else:
		_stuck_t += delta
		if _stuck_t >= STUCK_TIME and route_idx < route.size():
			route_idx += 1
			_stuck_t = 0.0
			if log_cb.is_valid():
				log_cb.call("%s: waypoint %d skipped (blocked)" % [name, route_idx])


# =================================================================================================
# BOUNDING
# =================================================================================================
func _tick_bounding(alive: Array[SquadBot], delta: float) -> void:
	if alive.size() != _paired_count:
		_pairs = compute_pairs()
		_paired_count = alive.size()
		_assign_roles(alive)
		return
	_bound_t += delta
	var mover: Array = _pairs[_mover]
	var other: Array = _pairs[1 - _mover]
	var ow_ok := true
	for b in other:
		if not (b as SquadBot).task_arrived():
			ow_ok = false
			break
	_ow_ready_t = (_ow_ready_t + delta) if ow_ok else 0.0
	var mover_done := true
	if _mover_hold:
		mover_done = _bound_t >= HOLD_SWAP_TIME
	else:
		for b in mover:
			if not (b as SquadBot).task_arrived():
				mover_done = false
				break
	var press := _has_momentum(alive)
	var eff_ow_ready := 0.25 if press else OVERWATCH_READY_TIME
	var eff_timeout := 3.5 if press else bound_timeout
	if (mover_done and _ow_ready_t >= eff_ow_ready) or _bound_t >= eff_timeout:
		_mover = 1 - _mover
		_swaps += 1
		_assign_roles(alive)


func _has_momentum(alive: Array[SquadBot]) -> bool:
	if alive.size() < 2 or aggression < 0.45:
		return false
	var sup_sum := 0.0
	var vis := {}
	for b in alive:
		sup_sum += b.suppression
		if bool(b.get("_has_visual_los")):
			var t = b.get("_target_enemy")
			if t != null and is_instance_valid(t):
				vis[t.get_instance_id()] = true
	return (sup_sum / float(alive.size())) < 0.28 and vis.size() <= 1


## (Re)assign BOUND to the moving pair and OVERWATCH to the other one.
func _assign_roles(alive: Array[SquadBot]) -> void:
	_bound_t = 0.0
	_ow_ready_t = 0.0
	_mover_hold = false
	_bound_targets.clear()
	var mover: Array = _pairs[_mover]
	var other: Array = _pairs[1 - _mover]
	if mover.is_empty() and not other.is_empty(): # e.g. only pair A exists
		_mover = 1 - _mover
		mover = _pairs[_mover]
		other = _pairs[1 - _mover]
	var heading := _heading
	if not alive.is_empty():
		heading = _route_heading(alive[0].global_position)
	for raw in other:
		var b := raw as SquadBot
		var cp := _held_cover(b)
		b.set_task(SquadBot.TaskKind.OVERWATCH, cp.global_position if cp != null else b.global_position, cp, heading, 1.0)
	if mover.is_empty():
		return
	var center := Vector3.ZERO
	for raw in mover:
		center += (raw as SquadBot).global_position
	center /= float(mover.size())
	var lead_s := 0.0
	for b in alive:
		lead_s = maxf(lead_s, _project(b.global_position))
	var eff_len := bound_length * (1.45 if _has_momentum(alive) else 1.0)
	var has_straggler := false
	for raw in mover:
		if _project((raw as SquadBot).global_position) < lead_s - bound_length * 1.5:
			has_straggler = true
			break
	var picks := _pick_bound_targets(mover, center, heading, alive) if not has_straggler else []
	if picks.is_empty():
		# Hold in place while someone has LOS (unless a straggler needs to catch up), otherwise push along the route.
		if _anyone_sees_enemy(alive) and not has_straggler:
			_mover_hold = true
			for raw in mover:
				var b := raw as SquadBot
				var cp := _held_cover(b)
				b.set_task(SquadBot.TaskKind.HOLD, cp.global_position if cp != null else b.global_position, cp, heading, 1.0)
			return
		var right := heading.cross(Vector3.UP)
		for i in mover.size():
			var b := mover[i] as SquadBot
			var base_s := _project(b.global_position) if has_straggler else _project(center)
			var target := _snap(_route_point_at(base_s + eff_len))
			var p := _snap(target + right * 1.8 * (float(i) - float(mover.size() - 1) * 0.5))
			b.set_task(SquadBot.TaskKind.BOUND, p, null, heading, 1.0)
			_bound_targets.append(p)
		return
	# match members to targets by distance (greedy for 2)
	var order: Array = mover.duplicate()
	if order.size() == 2 and picks.size() >= 2:
		var b0 := order[0] as SquadBot
		var d_same := _flat_dist(b0.global_position, picks[0]["pos"]) + _flat_dist((order[1] as SquadBot).global_position, picks[1]["pos"])
		var d_swap := _flat_dist(b0.global_position, picks[1]["pos"]) + _flat_dist((order[1] as SquadBot).global_position, picks[0]["pos"])
		if d_swap < d_same:
			picks = [picks[1], picks[0]]
	for i in order.size():
		var b := order[i] as SquadBot
		var pk: Dictionary = picks[i] if i < picks.size() else {"pos": _snap(picks[0]["pos"] + heading.cross(Vector3.UP) * 1.6), "cover": null}
		b.set_task(SquadBot.TaskKind.BOUND, pk["pos"], pk["cover"], heading, 1.0)
		_bound_targets.append(pk["pos"])


## The cover a member is actually in (not one it is still walking to).
func _held_cover(b: SquadBot) -> CoverPoint:
	return b.get_current_cover() if b.is_in_cover else null


func _anyone_sees_enemy(alive: Array[SquadBot]) -> bool:
	for b in alive:
		if b.has_visual_contact():
			return true
	return false


## Nearest known threat position of the team (intel holders only), or Vector3.INF.
func _threat_pos(alive: Array[SquadBot], from: Vector3) -> Vector3:
	var best := Vector3.INF
	var best_d := INF
	for b in alive:
		if b.has_intel():
			var p := b.get_threat_pos()
			var d := _flat_dist(from, p)
			if d < best_d:
				best_d = d
				best = p
	return best


## Up to two {pos, cover} targets for the moving pair (one per member). Empty = no valid cover.
func _pick_bound_targets(mover: Array, center: Vector3, heading: Vector3, alive: Array[SquadBot]) -> Array:
	var threat := _threat_pos(alive, center)
	var has_threat := threat != Vector3.INF
	var requester := mover[0] as SquadBot
	var cands: Array = []
	for raw in _covers:
		var cp := raw as CoverPoint
		if cp == null or not is_instance_valid(cp) or not cp.is_available(requester):
			continue
		var cpos := cp.global_position
		var dx := cpos.x - center.x
		var dz := cpos.z - center.z
		var d := sqrt(dx * dx + dz * dz)
		if d < BOUND_MIN_DIST or d > bound_length:
			continue
		var fwd := (dx * heading.x + dz * heading.z) / d
		if fwd <= BOUND_FORWARD_DOT:
			continue
		var score := fwd * 6.0 - absf(d - bound_length * 0.7) * 0.8
		if has_threat and cp.protects_from(threat):
			score += 30.0
		cands.append([score, cp])
	if cands.is_empty():
		return []
	cands.sort_custom(func(a, b): return a[0] > b[0])
	var first: CoverPoint = cands[0][1]
	var out: Array = [{"pos": first.global_position, "cover": first}]
	if mover.size() >= 2:
		for c in cands:
			var cp2: CoverPoint = c[1]
			if cp2 != first and _flat_dist(cp2.global_position, first.global_position) <= BOUND_PAIR_GAP:
				out.append({"pos": cp2.global_position, "cover": cp2})
				break
	return out


# =================================================================================================
# HOLD (lone survivor) / ARRIVED
# =================================================================================================
func _tick_hold(alive: Array[SquadBot]) -> void:
	if alive.size() != _paired_count:
		_paired_count = alive.size()
		var heading := _route_heading(alive[0].global_position)
		for b in alive:
			var cp := _held_cover(b)
			b.set_task(SquadBot.TaskKind.HOLD, cp.global_position if cp != null else b.global_position, cp, heading, 1.0)


func _tick_arrived(alive: Array[SquadBot]) -> void:
	if _arrived_assigned and alive.size() == _paired_count:
		return
	_arrived_assigned = true
	_paired_count = alive.size()
	var target := route[route.size() - 1] if not route.is_empty() else alive[0].global_position
	var k := 0
	for b in alive:
		var best: CoverPoint = null
		var best_d := INF
		for raw in _covers:
			var cp := raw as CoverPoint
			if cp == null or not is_instance_valid(cp) or not cp.is_available(b):
				continue
			if _flat_dist(cp.global_position, target) > ARRIVE_COVER_RADIUS:
				continue
			var d := _flat_dist(cp.global_position, b.global_position)
			if d < best_d:
				best_d = d
				best = cp
		var out_dir := Vector3.ZERO
		if best != null:
			out_dir = best.global_position - target
		else:
			var a := TAU * float(k) / float(maxi(1, alive.size()))
			out_dir = Vector3(cos(a), 0.0, sin(a))
		out_dir.y = 0.0
		out_dir = out_dir.normalized() if out_dir.length_squared() > 0.01 else Vector3(0.0, 0.0, -1.0)
		var pos := best.global_position if best != null else _snap(target + out_dir * 3.0)
		b.set_task(SquadBot.TaskKind.HOLD, pos, best, out_dir, 1.0)
		k += 1


# =================================================================================================
# Debug / stats
# =================================================================================================
func get_progress() -> float:
	return _progress


func get_debug() -> Dictionary:
	var pairs_names: Array = []
	for pr in _pairs:
		var names: Array = []
		for b in pr:
			names.append((b as SquadBot).bot_name)
		pairs_names.append(names)
	return {
		"mode": Mode.keys()[mode], "formation": Formation.type_name(formation_type), "slots": _slots, "bound_targets": _bound_targets,
		"pairs": pairs_names, "mover": _mover, "route_idx": route_idx, "progress_m": _progress, "route": route,
	}


func get_stats() -> Dictionary:
	return {
		"progress_m": _progress, "swaps": _swaps, "contact_time": _contact_time,
		"avg_slot_err": _slot_err_sum / maxf(1.0, float(_slot_err_n)), "max_spread": _spread_max,
		"avg_spread": _spread_sum / maxf(1.0, float(_spread_n)),
		"tick_ms_max": float(_tick_us_max) / 1000.0, "tick_ms_avg": float(_tick_us_sum) / 1000.0 / maxf(1.0, float(_tick_n)),
	}


## Read-only snapshot for the tactical board (Phase 8). Must not change behaviour.
func get_board_info() -> Dictionary:
	var mem: Array[Dictionary] = []
	var alive_n := 0
	var leader_pos := Vector3.ZERO
	var have_leader := false
	for b in members:
		if not is_instance_valid(b):
			continue
		var al := b.is_alive()
		if al:
			alive_n += 1
			if not have_leader:
				leader_pos = b.global_position
				have_leader = true
		mem.append({
			"pos": b.global_position, "alive": al, "role": b.class_tag, "crawling": b.crawling,
			"task": SquadBot.TaskKind.keys()[b.task_kind],
		})
	var rest := PackedVector3Array()
	if route_idx < route.size():
		rest = route.slice(route_idx)
	var d_room := ""
	var d_phase := ""
	var d_tool := ""
	if _active_drill != null and mode == Mode.CLEARING:
		d_room = _active_drill.room.room_id if _active_drill.room != null else ""
		d_phase = Drills.StackBreachDrill.Phase.keys()[_active_drill.phase]
		d_tool = Drills.StackBreachDrill.EntryTool.keys()[_active_drill.entry_tool]
	return {
		"name": name, "mode": Mode.keys()[mode], "alive": alive_n, "total": members.size(), "leader_pos": leader_pos,
		"members": mem, "route_rest": rest, "bound_targets": _bound_targets.duplicate(),
		"drill_room": d_room, "drill_phase": d_phase, "entry_tool": d_tool,
	}
