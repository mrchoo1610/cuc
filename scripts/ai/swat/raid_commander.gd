class_name RaidCommander
extends RefCounted
## Phase 4 campaign-level SWAT HQ:
## Phase machine: RECON -> INFILTRATE -> BREACH -> CLEAR -> CONSOLIDATE (or ABORT)
## Uses IntelMap + RaidPlanner (HTN-lite) + SwatSkills + Drills.StackBreachDrill / Drills.GateAssaultDrill.
## BREACH: both teams bound to the gate (assault -> staging point, support -> cross-fire spot), then GateAssaultDrill
## (support / smoke / rush / foothold). A failed drill retries another gate (MAX_GATE_ATTEMPTS).
## ABORT: withdraw to the rally point; once (with >= 3 alive) the survivors merge into one team and retry another gate.

enum Phase { RECON, INFILTRATE, BREACH, CLEAR, CONSOLIDATE, ABORT }
enum PlanBStage { OFF, TOWER_FLANK, GATE_STAGE, SYNC_ASSAULT }

const RECON_MAX_TIME := 5.0
const REPLAN_INTERVAL := 2.0
const SKILL_INTERVAL := 1.2
const ABORT_CASUALTY_FRAC := 0.75 # abort/regroup if >= 75% SWAT KIA
# [Unverified] starting values for the gate assault / peel back / regroup rules.
const DRILL_TRIGGER_DIST := 14.0 # start the gate drill when an assault member is this close to the staging point
const DRILL_FORCE_DIST := 30.0 # ... or after APPROACH_TIMEOUT when within this distance
const PLAN_B_SECURE_QUIET := 1.5
const PLAN_B_SECURE_MAX := 22.0
const PLAN_B_FLANK_MAX := 28.0
const PLAN_B_GATE_MAX := 16.0
const PLAN_B_GATE_THREAT_R := 24.0
const PLAN_B_RECON_MAX := 8.0 # [Unverified] UAV scan time before the pincer starts
const PLAN_B_ROUTE_LEN_W := 0.02 # [Unverified] metres -> heat units when scoring flank routes
const APPROACH_TIMEOUT := 60.0
const MAX_GATE_ATTEMPTS := 3
const PEEL_COOLDOWN := 15.0
const PEEL_MIN_SUPPRESSION := 0.5
const PEEL_LOSS_WINDOW := 6.0
const ABORT_REGROUP_TIME := 25.0
const ABORT_REGROUP_MIN_TIME := 8.0
const ABORT_RALLY_RADIUS := 10.0
## Step CLEAR: each team picks the nearest free room and starts the stack/breach as soon as it is close to the entry,
## instead of bounding across the courtyard to the planned room centre first (where most CLEAR deaths happened).
const ROOM_START_DIST := 45.0
const REGROUP_MIN_ALIVE := 3
## B7 SECURE: in contact at the start of CLEAR / after a cleared room, a team holds cover and fights until the courtyard is quiet.
const SECURE_QUIET := 4.0 # continuous quiet seconds that end SECURE
const SECURE_MAX := 12.0 # max seconds per SECURE (B7b: 25 -> 12, most SECUREs ended by timeout)
const SECURE_COVER_R := 10.0
const SECURE_THREAT_PENALTY := 6.0
## P9.16 D4 yard SECURE: known courtyard threats within YARD_THREAT_R of the team delay a room start; ends after YARD_CLEAR_T clear seconds.
const YARD_THREAT_R := 40.0
const YARD_CLEAR_T := 2.0

var phase: Phase = Phase.RECON
var intel := IntelMap.new()
var doctrine: SwatDoctrine = null
var current_plan: Dictionary = {}
var clear_queue: Array[RoomVolume] = []
var cleared_rooms: Dictionary = {} # room_id -> true
var phase_times: Dictionary = {}
var detected_at := -1.0
var log_cb := Callable()

var _camp: EnemyCamp = null
var _garrison: CampGarrison = null
var _fireteams: Array[FireteamLeader] = []
var _coord: SquadCoordinator = null
var _proj_parent: Node = null
var _bm: Node = null
var _vfx_parent: Node = null
var _nav_map := RID()
var _time := 0.0
var _phase_time := 0.0
var _replan_accum := 0.0
var _skill_accum := 0.0
var _prev_alert := 0
var _prev_alive := 8
var _initial_swat := 8
var _camp_rect := Rect2()
var _nade_cd := 0.0
var _peel_cd := 0.0
var _drone: ReconDrone = null
var _anvil_pushed := false
var _rooms_in_progress := {} # room_id -> FireteamLeader
var _team_room := {} # FireteamLeader -> RoomVolume it is moving to
## Step-0 raid metrics (run_scenario / eval_doctrine output). Times are commander time in s, -1 = never.
var metrics: Dictionary = {}
var _rally_pos := Vector3.ZERO
var _gate_drill: Drills.GateAssaultDrill = null
var _gate_drills: Dictionary = {} # FireteamLeader -> {"drill": Drills.GateAssaultDrill, "gate_idx": int}
var _breach_gate_idx := -1
var _breach_t := 0.0
var _plan_b_stage: PlanBStage = PlanBStage.OFF
var _plan_b_t := 0.0
var _plan_b_quiet := 0.0
var _plan_b_gate_b := -1
var _plan_b_a_done := false
var _plan_b_b_done := false
var _plan_b_a_quiet := 0.0
var _plan_b_b_quiet := 0.0
var _plan_b_tower_a := Vector3.ZERO
var _plan_b_tower_b := Vector3.ZERO
var _plan_b_flank_a := Vector3.ZERO
var _plan_b_flank_b := Vector3.ZERO
var _failed_gates: Dictionary = {} # gate idx -> true
var _gate_attempts := 0
var _regrouped := false
var _abort_base := 8
var _last_alive := 0
var _death_ctx := {} # bot -> context string at its last alive tick (diagnostics)
var _enemy_last_y := {} # enemy bot -> y at its last alive tick (elev_kills measurement)
var _fail_noted := {} # drill instance id -> true (room_fail counted once)
var _ft_alive: Array[int] = []
var _ft_loss_time: Array[float] = []
var _yard_used := {} # FireteamLeader -> room_id that already had its yard SECURE (P9.16)
var _team_secure := {} # FireteamLeader -> {"t0": float, "quiet": float, "n": int}
var _secure_seen := {} # FireteamLeader -> true (already handled once in CLEAR)
var _overwhelm_logged := false
var _dt := 0.0


func setup(
	camp: EnemyCamp,
	garrison: CampGarrison,
	fireteams: Array[FireteamLeader],
	coord: SquadCoordinator,
	proj_parent: Node,
	bm: Node,
	vfx_parent: Node,
	nav_map: RID,
	p_doctrine: SwatDoctrine = null
) -> void:
	_camp = camp
	_garrison = garrison
	_fireteams = fireteams
	_coord = coord
	_proj_parent = proj_parent
	_bm = bm
	_vfx_parent = vfx_parent
	_nav_map = nav_map
	doctrine = p_doctrine if p_doctrine != null else SwatDoctrine.new()
	phase = Phase.RECON
	_time = 0.0
	_phase_time = 0.0
	_replan_accum = 0.0
	_skill_accum = 0.0
	cleared_rooms.clear()
	phase_times.clear()
	detected_at = -1.0
	_anvil_pushed = false
	intel.clear()
	if _camp != null:
		var bb := _camp.get_camp_bounds()
		_camp_rect = Rect2(bb.position.x, bb.position.z, bb.size.x, bb.size.z)
	var elev_prio := doctrine.elev_priority if doctrine != null else 0.0
	var share_r := doctrine.ammo_share_range if doctrine != null else 0.0
	var scav_r := doctrine.ammo_scav_range if doctrine != null else 0.0
	for b in _alive_swat():
		b.elev_priority = elev_prio
		b.ammo_share_range = share_r
		b.ammo_scav_range = scav_r
	_initial_swat = _alive_swat().size()
	_abort_base = _initial_swat
	_last_alive = _initial_swat
	_gate_drill = null
	_gate_drills.clear()
	_breach_gate_idx = -1
	_breach_t = 0.0
	_plan_b_stage = PlanBStage.OFF
	_plan_b_t = 0.0
	_plan_b_quiet = 0.0
	_plan_b_gate_b = -1
	_plan_b_a_done = false
	_plan_b_b_done = false
	_plan_b_a_quiet = 0.0
	_plan_b_b_quiet = 0.0
	_failed_gates.clear()
	_gate_attempts = 0
	_regrouped = false
	_ft_alive.clear()
	_ft_loss_time.clear()
	_team_secure.clear()
	_yard_used.clear()
	_secure_seen.clear()
	_overwhelm_logged = false
	for ft in _fireteams:
		_ft_alive.append(ft.alive_members().size())
		_ft_loss_time.append(-99.0)
	metrics = {
		"t_gate": -1.0, "t_breach": -1.0, "t_clear": -1.0, "rooms_cleared": 0, "peel_backs": 0,
		"gate_assaults": 0, "gate_success": 0, "gate_fail": 0, "aborts": 0, "regroups": 0, "kia_by_phase": {},
		"approach_count": 0, "approach_dist_sum": 0.0, "approach_time_sum": 0.0, "exposed_time": 0.0, "elev_kills": 0, "room_fail": 0,
		"secure_count": 0, "secure_time_sum": 0.0, "secure_quiet_exit": 0, "secure_timeout": 0,
		"elev_hold_count": 0, "elev_hold_time_sum": 0.0, "elev_hold_quiet_exit": 0, "elev_hold_timeout": 0,
		"ammo_shared": 0, "ammo_scavenged": 0, "ammo_scav_aborted": 0, "primary_restored": 0,
		"rear_guard_count": 0, "rear_guard_kills": 0,
		"room_start_yard_known": 0, "yard_secure_count": 0, "yard_secure_clear_exit": 0, "yard_secure_timeout": 0, "yard_secure_time_sum": 0.0,
		"room_pick_count": 0, "room_pick_exposed": 0, "room_pick_diverted": 0,
		"swat_shots": 0, "swat_hits": 0, "swat_shots_ge30": 0, "swat_hits_ge30": 0, "enemy_shots": 0, "enemy_hits": 0,
	}
	_enemy_last_y.clear()
	_fail_noted.clear()
	_rally_pos = Vector3.ZERO
	for b in _alive_swat():
		_rally_pos += b.global_position
	if _initial_swat > 0:
		_rally_pos /= float(_initial_swat)
	_prev_alive = _initial_swat
	_prev_alert = _current_alert()
	_compute_plan("initial")
	var start_pos := _alive_swat()[0].global_position if not _alive_swat().is_empty() else Vector3.ZERO
	_drone = ReconDrone.launch(_vfx_parent, start_pos, _camp, intel)
	_log("Commander: RECON started — Flycam drone launched%s" % (" (Plan B: scan, then 2-gate pincer)" if _is_plan_b() else ""))


func tick(delta: float, enemy_bots: Array) -> void:
	_dt = delta
	_time += delta
	_phase_time += delta
	_replan_accum += delta
	_skill_accum += delta
	var pname: String = Phase.keys()[phase]
	phase_times[pname] = float(phase_times.get(pname, 0.0)) + delta
	if detected_at < 0.0 and _current_alert() >= 2:
		detected_at = _time

	var swat := _alive_swat()
	if swat.is_empty():
		return

	intel.update_from_observations(swat, delta)
	_update_metrics(swat, pname)
	_measure_tick(delta, swat, enemy_bots)

	# Check abort/regroup on heavy casualties (base = team size at the start, or at the regroup)
	var abort_frac := doctrine.abort_casualty_ratio if doctrine != null else ABORT_CASUALTY_FRAC
	if _abort_base > 0 and float(_abort_base - swat.size()) / float(_abort_base) >= abort_frac:
		if phase != Phase.ABORT and phase != Phase.CONSOLIDATE:
			_begin_abort("heavy casualties (%d/%d)" % [swat.size(), _initial_swat])

	# Periodic re-plan check
	if _replan_accum >= REPLAN_INTERVAL:
		_replan_accum = 0.0
		var cur_alert := _current_alert()
		if RaidPlanner.needs_replan(_prev_alert, cur_alert, _prev_alive, swat.size(), intel):
			_prev_alert = cur_alert
			_prev_alive = swat.size()
			_compute_plan("replan (alert=%d, alive=%d)" % [cur_alert, swat.size()])
			_log("Commander: Re-plan -> %s" % str(current_plan.get("approach_kind", "assault")))

	# Skill evaluation (frag / smoke / flashbang / sync shot / peel back)
	_nade_cd = maxf(0.0, _nade_cd - delta)
	_peel_cd = maxf(0.0, _peel_cd - delta)
	if _skill_accum >= SKILL_INTERVAL:
		_skill_accum = 0.0
		_evaluate_team_skills(swat, enemy_bots)

	# Keep stealth_hold_fire active only during quiet INFILTRATE
	var hold_stealth := (phase == Phase.INFILTRATE and _current_alert() < 2)
	for b in swat:
		var team_hold := hold_stealth
		var tower_hold := false
		if _plan_b_stage == PlanBStage.TOWER_FLANK and _fireteams.size() >= 2:
			var is_a := b.fireteam == _fireteams[0]
			var tgt_t := _plan_b_tower_a if is_a else _plan_b_tower_b
			var done_t := _plan_b_a_done if is_a else _plan_b_b_done
			var ft_ref: FireteamLeader = _fireteams[0] if is_a else _fireteams[1]
			if not done_t and _team_has_frags(ft_ref):
				tower_hold = true
				# Stay quiet on the way to the tower, unless a ground enemy (e.g. an outside patrol) is in sight.
				var ground_contact := b.has_visual_contact() and b.get_threat_pos().y <= SquadBot.ELEV_Y
				if _current_alert() < 2 and not ground_contact and Vector2(b.global_position.x - tgt_t.x, b.global_position.z - tgt_t.z).length() > 22.0:
					team_hold = true
		b.stealth_hold_fire = team_hold
		b.hold_tower_fire = tower_hold

	match phase:
		Phase.RECON:
			var scan_done := true
			if _drone != null and is_instance_valid(_drone):
				scan_done = _drone.tick_scan(delta, enemy_bots)
			var recon_max := PLAN_B_RECON_MAX if _is_plan_b() else RECON_MAX_TIME
			if scan_done or _phase_time >= recon_max or _current_alert() >= 2:
				if _drone != null and is_instance_valid(_drone):
					_drone.finish()
					_drone = null
				if _is_plan_b():
					# Plan B: UAV intel picks the gate pair whose flank routes are coldest, then the pincer starts.
					_compute_plan("flycam_recon")
					_plan_b_pick_pair()
					_begin_breach(int(current_plan.get("gate_idx", 0)), "plan B after UAV recon")
					return
				_compute_plan("flycam_recon")
				_apply_plan_routes(false)
				_assign_coordinated_takedown(swat, enemy_bots)
				_enter(Phase.INFILTRATE, "flycam recon -> gate %d (%s)" % [int(current_plan.get("gate_idx", 0)), str(current_plan.get("approach_kind", "stealth"))])
		Phase.INFILTRATE:
			if _skill_accum < 0.05:
				_assign_coordinated_takedown(swat, enemy_bots)
			if _current_alert() >= 2 or _any_near_gate(swat, 10.0):
				_begin_breach(int(current_plan.get("gate_idx", 0)), "gate/contact")
		Phase.BREACH:
			_tick_breach(delta, swat)
		Phase.CLEAR:
			_tick_clear(enemy_bots)
		Phase.ABORT:
			_tick_abort(swat)
		Phase.CONSOLIDATE:
			pass


# =================================================================================================
# Step 0: metrics
# =================================================================================================
func _update_metrics(swat: Array[SquadBot], pname: String) -> void:
	if float(metrics.get("t_gate", -1.0)) < 0.0 and _any_near_gate(swat, 10.0):
		metrics["t_gate"] = snappedf(_time, 0.1)
	if float(metrics.get("t_breach", -1.0)) < 0.0 and _any_inside_camp(swat):
		metrics["t_breach"] = snappedf(_time, 0.1)
	if swat.size() < _last_alive:
		var kbp: Dictionary = metrics["kia_by_phase"]
		kbp[pname] = int(kbp.get(pname, 0)) + (_last_alive - swat.size())
		var kctx: Dictionary = metrics.get("kia_ctx", {})
		for b in _death_ctx.keys():
			if not is_instance_valid(b) or not (b as SquadBot).is_alive():
				var key: String = "%s/%s" % [pname, _death_ctx[b]]
				kctx[key] = int(kctx.get(key, 0)) + 1
				if is_instance_valid(b):
					var k_node = (b as SquadBot)._last_attacker
					var kk := "killer_unknown"
					if k_node is Node3D and is_instance_valid(k_node):
						var kp := (k_node as Node3D).global_position
						var in_room := false
						if _camp != null:
							for r in _camp.get_rooms():
								if (r as RoomVolume).contains_point(Vector3(kp.x, 1.0, kp.z)):
									in_room = true
									break
						var dist := kp.distance_to((b as SquadBot).global_position)
						kk = "killer_%s_%s_%s" % ["room" if in_room else ("camp" if _camp_rect.has_point(Vector2(kp.x, kp.z)) else "outside"), "elev" if kp.y > 2.5 else "ground", "lt15" if dist < 15.0 else ("lt30" if dist < 30.0 else "ge30")]
					kctx[kk] = int(kctx.get(kk, 0)) + 1
					kctx["x:%s|%s" % [key, _killer_tag(b as SquadBot, k_node)]] = int(kctx.get("x:%s|%s" % [key, _killer_tag(b as SquadBot, k_node)], 0)) + 1
		metrics["kia_ctx"] = kctx
	_last_alive = swat.size()
	_death_ctx.clear()
	for b in swat:
		_death_ctx[b] = _bot_ctx(b)
	for i in _fireteams.size():
		var n := _fireteams[i].alive_members().size()
		if i < _ft_alive.size():
			if n < _ft_alive[i]:
				_ft_loss_time[i] = _time
			_ft_alive[i] = n
	metrics["rooms_cleared"] = cleared_rooms.size()


## Measurement only (no behaviour change): exposed_time (alive SWAT in the camp rect with no held cover, seconds x bots),
## elev_kills (enemies killed by SWAT while above y = 2.5, same threshold as the killer_*_elev_* classification),
## room_fail (a room drill whose team was wiped; cancelled drills are counted at the cancel sites).
func _measure_tick(delta: float, swat: Array[SquadBot], enemy_bots: Array) -> void:
	var exposed := 0
	for b in swat:
		if _camp_rect.has_point(Vector2(b.global_position.x, b.global_position.z)) and b.get_current_cover() == null:
			exposed += 1
	metrics["exposed_time"] = float(metrics.get("exposed_time", 0.0)) + delta * float(exposed)
	# enemy_bots only holds living bots (SquadBot._die() leaves the registry), so deaths are detected on the
	# bots tracked from earlier ticks.
	for e in enemy_bots:
		if is_instance_valid(e) and e is SquadBot and (e as SquadBot).is_alive():
			_enemy_last_y[e] = (e as SquadBot).global_position.y
	for eb in _enemy_last_y.keys():
		if not is_instance_valid(eb):
			_enemy_last_y.erase(eb)
			continue
		if (eb as SquadBot).is_alive():
			continue
		var killer = (eb as SquadBot)._last_attacker
		if float(_enemy_last_y[eb]) > 2.5 and is_instance_valid(killer) and killer is SquadBot and (killer as SquadBot).team == 0:
			metrics["elev_kills"] = int(metrics.get("elev_kills", 0)) + 1
		_enemy_last_y.erase(eb)
	for ft in _fireteams:
		if ft._active_drill != null and ft.alive_members().is_empty():
			_note_room_fail(ft)


## Counts a room drill that ends without clearing its room (once per drill instance).
func _note_room_fail(ft: FireteamLeader) -> void:
	var d = ft._active_drill
	if d == null or _fail_noted.has(d.get_instance_id()):
		return
	_fail_noted[d.get_instance_id()] = true
	metrics["room_fail"] = int(metrics.get("room_fail", 0)) + 1


## Measurement only: cross-tab tag for a KIA — where the killer stood relative to the victim's drill target room
## (tgt = in the target room, room = another room, camp = courtyard, out = outside), elev/ground, distance band,
## and whether the victim was engaging that killer (seen) or not (unseen).
func _killer_tag(victim: SquadBot, k_node) -> String:
	if not (k_node is Node3D) or not is_instance_valid(k_node):
		return "unknown"
	var kp := (k_node as Node3D).global_position
	var p3 := Vector3(kp.x, 1.0, kp.z)
	var tgt: RoomVolume = null
	var ft = victim.fireteam
	if ft != null and is_instance_valid(ft) and ft._active_drill != null and ft._active_drill is Drills.StackBreachDrill:
		tgt = (ft._active_drill as Drills.StackBreachDrill).room
	var where := "camp" if _camp_rect.has_point(Vector2(kp.x, kp.z)) else "out"
	if tgt != null and is_instance_valid(tgt) and tgt.contains_point(p3):
		where = "tgt"
	elif _camp != null:
		for r in _camp.get_rooms():
			if (r as RoomVolume).contains_point(p3):
				where = "room"
				break
	var dist := kp.distance_to(victim.global_position)
	var band := "lt15" if dist < 15.0 else ("lt30" if dist < 30.0 else "ge30")
	var raw: Variant = victim._target_enemy
	var seen := "seen" if is_instance_valid(raw) and raw == k_node else "unseen"
	return "%s_%s_%s_%s" % [where, "elev" if kp.y > 2.5 else "ground", band, seen]


func _bot_ctx(b: SquadBot) -> String:
	var ft = b.fireteam
	if ft == null:
		return "solo"
	var m: String = FireteamLeader.Mode.keys()[ft.mode]
	if ft.mode == FireteamLeader.Mode.CLEARING and ft._active_drill != null:
		m += ":" + str(Drills.StackBreachDrill.Phase.keys()[ft._active_drill.phase])
		if b.rear_guard_active:
			m += ":RG"
	if bool(_team_secure.get(ft, {}).get("yard", false)):
		m += ":YARD"
	return m + ("_in" if _camp_rect.has_point(Vector2(b.global_position.x, b.global_position.z)) else "_out")


func get_metrics() -> Dictionary:
	var m := metrics.duplicate(true)
	m["rooms_cleared"] = cleared_rooms.size()
	m["gate_attempts_left_cycle"] = _gate_attempts
	for k in ["approach_dist_sum", "approach_time_sum", "exposed_time", "secure_time_sum", "yard_secure_time_sum"]:
		m[k] = snappedf(float(m.get(k, 0.0)), 0.01)
	return m


# =================================================================================================
# Step 1: BREACH = approach the gate, then GateAssaultDrill
# =================================================================================================
func _begin_breach(gate_idx: int, reason: String) -> void:
	var gates := _camp.get_gates() if _camp != null else []
	_breach_t = 0.0
	_gate_drill = null
	_gate_drills.clear()
	_plan_b_stage = PlanBStage.OFF
	_plan_b_t = 0.0
	_plan_b_quiet = 0.0
	_plan_b_gate_b = -1
	_plan_b_a_done = false
	_plan_b_b_done = false
	_plan_b_a_quiet = 0.0
	_plan_b_b_quiet = 0.0
	if gates.is_empty():
		_breach_gate_idx = -1
		_enter(Phase.BREACH, reason)
		return
	_breach_gate_idx = clampi(gate_idx, 0, gates.size() - 1)
	var use_plan_b := false
	if doctrine != null and doctrine.plan_b >= 0.5 and gates.size() >= 2 and _fireteams.size() >= 2:
		if _fireteams[0].alive_members().size() >= 2 and _fireteams[1].alive_members().size() >= 2:
			var gb := int(current_plan.get("gate_idx_b", -1))
			if gb < 0 or gb >= gates.size() or gb == _breach_gate_idx:
				gb = (_breach_gate_idx + 1) % gates.size()
			if not _failed_gates.has(gb):
				use_plan_b = true
				_plan_b_stage = PlanBStage.TOWER_FLANK
				_plan_b_gate_b = gb
				var info_a := _plan_b_corner_info(gates[_breach_gate_idx], gates[_plan_b_gate_b])
				var info_b := _plan_b_corner_info(gates[_plan_b_gate_b], gates[_breach_gate_idx])
				_plan_b_tower_a = info_a["tower"] as Vector3
				_plan_b_flank_a = info_a["flank"] as Vector3
				_plan_b_tower_b = info_b["tower"] as Vector3
				_plan_b_flank_b = info_b["flank"] as Vector3
				_route_plan_b_flanks(gates[_breach_gate_idx], gates[_plan_b_gate_b])
				_log("Commander: Plan B Stage 1 TOWER_FLANK (Red -> tower/gate %s, Blue -> tower/gate %s)" % [
					str(gates[_breach_gate_idx].get("side", _breach_gate_idx)),
					str(gates[_plan_b_gate_b].get("side", _plan_b_gate_b)),
				])
	if not use_plan_b:
		_route_to_gate()
	_enter(Phase.BREACH, "%s -> gate %s" % [reason, str(gates[_breach_gate_idx].get("side", _breach_gate_idx))])


## Assault team -> staging point outside the gate, support team -> its cross-fire spot (leaders bound there as usual).
func _route_to_gate() -> void:
	if _breach_gate_idx < 0 or _bm == null or not _bm.has_method("_build_fireteam_route") or not _nav_map.is_valid():
		return
	var g: Dictionary = _camp.get_gates()[_breach_gate_idx]
	var gp: Vector3 = g["pos"]
	var inward: Vector3 = g.get("inward", Vector3.FORWARD)
	var along: Vector3 = g.get("along", Vector3.RIGHT)
	var roles := _assault_support()
	var a_ft: FireteamLeader = roles[0]
	var s_ft: FireteamLeader = roles[1]
	if a_ft != null:
		var a_alive := a_ft.alive_members()
		var stage := gp - inward * Drills.GateAssaultDrill.STAGE_OUT
		a_ft.set_route(_bm._build_fireteam_route(_nav_map, a_alive[0].global_position, Vector3.INF, stage))
		a_ft.end_external("approach gate")
		a_ft.resume_travel("approach gate")
	if s_ft != null:
		var s_alive := s_ft.alive_members()
		var spot := gp - inward * Drills.GateAssaultDrill.SUPPORT_OUT + along * Drills.GateAssaultDrill.SUPPORT_SIDE
		var spot2 := gp - inward * Drills.GateAssaultDrill.SUPPORT_OUT - along * Drills.GateAssaultDrill.SUPPORT_SIDE
		if s_alive[0].global_position.distance_to(spot2) < s_alive[0].global_position.distance_to(spot):
			spot = spot2
		s_ft.set_route(_bm._build_fireteam_route(_nav_map, s_alive[0].global_position, Vector3.INF, spot))
		s_ft.end_external("support position")
		s_ft.resume_travel("support position")


## [assault team, support team] among the teams with living members (more members = assault). Support may be null.
func _assault_support() -> Array:
	var teams: Array[FireteamLeader] = []
	for ft in _fireteams:
		if not ft.alive_members().is_empty():
			teams.append(ft)
	if teams.is_empty():
		return [null, null]
	if teams.size() > 1 and teams[1].alive_members().size() > teams[0].alive_members().size():
		return [teams[1], teams[0]]
	return [teams[0], teams[1] if teams.size() > 1 else null]


func _tick_breach(delta: float, swat: Array[SquadBot]) -> void:
	if _plan_b_stage != PlanBStage.OFF:
		_tick_plan_b_breach(delta, swat)
		return
	if _gate_drill != null:
		var prev_phase := _gate_drill.phase
		_gate_drill.tick(delta)
		var ES := Drills.GateAssaultDrill.Phase.ELEV_SUPPRESS
		if prev_phase != ES and _gate_drill.phase == ES:
			_log("Commander: gate ELEV_SUPPRESS start (%d elevated threats)" % _gate_drill.elev_threat_count)
		elif prev_phase == ES and _gate_drill.phase != ES:
			_log("Commander: gate ELEV_SUPPRESS end %s after %.1fs" % [_gate_drill.elev_hold_exit, _gate_drill.elev_hold_time])
		if _gate_drill.phase == Drills.GateAssaultDrill.Phase.DONE:
			_record_elev_hold()
			metrics["gate_success"] = int(metrics["gate_success"]) + 1
			_log("Commander: gate assault succeeded (%.1fs, %d lost, %d smokes)" % [_gate_drill.total_time, _gate_drill.losses, _gate_drill.smokes_thrown])
			_enter_clear("foothold inside the perimeter")
		elif _gate_drill.phase == Drills.GateAssaultDrill.Phase.FAILED:
			_record_elev_hold()
			metrics["gate_fail"] = int(metrics["gate_fail"]) + 1
			_log("Commander: gate assault FAILED (%s)" % _gate_drill.fail_reason)
			_failed_gates[_breach_gate_idx] = true
			_end_gate_drill("drill failed")
			_retry_other_gate("gate assault failed")
		return
	if _any_inside_camp(swat):
		_enter_clear("inside perimeter")
		return
	_breach_t += delta
	if _breach_gate_idx < 0:
		return
	var g: Dictionary = _camp.get_gates()[_breach_gate_idx]
	var stage: Vector3 = (g["pos"] as Vector3) - (g.get("inward", Vector3.FORWARD) as Vector3) * Drills.GateAssaultDrill.STAGE_OUT
	var a_ft: FireteamLeader = _assault_support()[0]
	if a_ft == null:
		return
	var best := INF
	for b in a_ft.alive_members():
		best = minf(best, Vector2(b.global_position.x - stage.x, b.global_position.z - stage.z).length())
	if best <= (doctrine.drill_trigger_dist if doctrine != null else DRILL_TRIGGER_DIST) or (_breach_t >= APPROACH_TIMEOUT and best <= DRILL_FORCE_DIST) or (_breach_t >= APPROACH_TIMEOUT * 1.5 and best <= 45.0):
		_start_gate_drill(g)
	elif _breach_t >= APPROACH_TIMEOUT * 1.5:
		_breach_t = APPROACH_TIMEOUT * 0.5
		_route_to_gate()


func _start_gate_drill(gate: Dictionary) -> void:
	var roles := _assault_support()
	var a_ft: FireteamLeader = roles[0]
	var s_ft: FireteamLeader = roles[1]
	var assault: Array[SquadBot] = []
	var support: Array[SquadBot] = []
	if s_ft != null:
		assault = a_ft.alive_members()
		support = s_ft.alive_members()
	else:
		var alive := a_ft.alive_members()
		var half := (alive.size() + 1) / 2
		for i in alive.size():
			if i < half:
				assault.append(alive[i])
			else:
				support.append(alive[i])
	for ft in _fireteams:
		if not ft.alive_members().is_empty():
			ft.begin_external("gate assault")
	_gate_drill = Drills.GateAssaultDrill.new()
	_gate_drill.setup(gate, assault, support, _camp, _nav_map, _proj_parent, _bm, _vfx_parent)
	_gate_drill.elev_hold_max = doctrine.elev_suppress_time if doctrine != null else 0.0
	_gate_attempts += 1
	metrics["gate_assaults"] = int(metrics["gate_assaults"]) + 1
	_log("Commander: GATE ASSAULT %s (attempt %d): %d assault / %d support" % [str(gate.get("side", "?")), _gate_attempts, assault.size(), support.size()])


## Adds the finished gate drill's ELEV_SUPPRESS stats to the metrics (called on DONE / FAILED only).
func _record_elev_hold() -> void:
	var d := _gate_drill
	if d == null or d.elev_holds <= 0:
		return
	metrics["elev_hold_count"] = int(metrics.get("elev_hold_count", 0)) + d.elev_holds
	metrics["elev_hold_time_sum"] = float(metrics.get("elev_hold_time_sum", 0.0)) + d.elev_hold_time
	if d.elev_hold_exit == "quiet":
		metrics["elev_hold_quiet_exit"] = int(metrics.get("elev_hold_quiet_exit", 0)) + 1
	elif d.elev_hold_exit == "timeout":
		metrics["elev_hold_timeout"] = int(metrics.get("elev_hold_timeout", 0)) + 1


func _end_gate_drill(reason: String) -> void:
	_gate_drill = null
	for ft in _fireteams:
		ft.end_external(reason)


func _is_plan_b() -> bool:
	return doctrine != null and doctrine.plan_b >= 0.5


## After UAV recon: choose the (gate A, gate B) pair whose two flank routes cross the least intel heat
## (enemies the drone saw outside/around the camp), plus a small route-length term.
func _plan_b_pick_pair() -> void:
	var gates := _camp.get_gates() if _camp != null else []
	if gates.size() < 2 or _fireteams.size() < 2 or _bm == null or not _bm.has_method("_build_fireteam_route") or not _nav_map.is_valid():
		return
	var a_alive := _fireteams[0].alive_members()
	var b_alive := _fireteams[1].alive_members()
	if a_alive.is_empty() or b_alive.is_empty():
		return
	var best_cost := INF
	var best_a := -1
	var best_b := -1
	for ga in gates.size():
		if _failed_gates.has(ga):
			continue
		for gb in gates.size():
			if gb == ga or _failed_gates.has(gb):
				continue
			var info_a := _plan_b_corner_info(gates[ga], gates[gb])
			var info_b := _plan_b_corner_info(gates[gb], gates[ga])
			if (info_a["tower"] as Vector3).distance_to(info_b["tower"] as Vector3) < 1.0:
				continue # both teams would flank the same tower
			var ra: PackedVector3Array = _bm._build_fireteam_route(_nav_map, a_alive[0].global_position, Vector3.INF, info_a["flank"] as Vector3)
			var rb: PackedVector3Array = _bm._build_fireteam_route(_nav_map, b_alive[0].global_position, Vector3.INF, info_b["flank"] as Vector3)
			var cost := intel.path_heat(ra) + intel.path_heat(rb) + PLAN_B_ROUTE_LEN_W * (_route_len(ra) + _route_len(rb))
			if cost < best_cost:
				best_cost = cost
				best_a = ga
				best_b = gb
	if best_a < 0:
		return
	current_plan["gate_idx"] = best_a
	current_plan["gate_pos"] = (gates[best_a] as Dictionary).get("pos", Vector3.ZERO)
	current_plan["gate_idx_b"] = best_b
	current_plan["gate_pos_b"] = (gates[best_b] as Dictionary).get("pos", Vector3.ZERO)
	_log("Commander: Plan B UAV pick gates %s + %s (route cost %.1f)" % [
		str(gates[best_a].get("side", best_a)), str(gates[best_b].get("side", best_b)), best_cost])


static func _route_len(r: PackedVector3Array) -> float:
	var s := 0.0
	for i in range(1, r.size()):
		s += Vector2(r[i].x - r[i - 1].x, r[i].z - r[i - 1].z).length()
	return s


func _plan_b_blind_start() -> Vector3:
	if _camp == null:
		return Vector3.ZERO
	var bb := _camp.get_camp_bounds()
	var cc := bb.get_center()
	cc.y = 0.0
	var hw := bb.size.x * 0.5
	var hd := bb.size.z * 0.5
	var towers := _camp.get_tower_tops()
	var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)] # NW (B1) first
	var best_c: Vector2 = corners[0]
	var best_min_d := -INF
	for c in corners:
		var cp := Vector3(cc.x + c.x * (hw - 2.7), 0.0, cc.z + c.y * (hd - 2.7))
		var min_d := INF
		for t in towers:
			min_d = minf(min_d, Vector2(cp.x - t.x, cp.z - t.z).length())
		if min_d > best_min_d:
			best_min_d = min_d
			best_c = c
	var start := Vector3(cc.x + best_c.x * (hw - 2.0), 0.0, cc.z + best_c.y * (hd + 9.0))
	if _nav_map.is_valid():
		start = NavigationServer3D.map_get_closest_point(_nav_map, start)
	return start


func _plan_b_corner_info(gate_own: Dictionary, gate_other: Dictionary) -> Dictionary:
	var gp: Vector3 = gate_own["pos"]
	var g_other: Vector3 = gate_other["pos"]
	var camp_c := _camp.get_camp_bounds().get_center() if _camp != null else Vector3.ZERO
	camp_c.y = 0.0
	var towers := _camp.get_tower_tops() if _camp != null else []
	var best_tower := gp
	var best_sc := -INF
	for t in towers:
		var tv := Vector3(t.x, 0.0, t.z)
		var sc := tv.distance_to(g_other) - tv.distance_to(gp)
		if sc > best_sc:
			best_sc = sc
			best_tower = tv
	var out_dir := (best_tower - camp_c)
	out_dir.y = 0.0
	out_dir = out_dir.normalized() if out_dir.length_squared() > 0.01 else -(gate_own.get("inward", Vector3.FORWARD) as Vector3)
	var flank_pos := best_tower + out_dir * 16.0
	if _nav_map.is_valid():
		flank_pos = NavigationServer3D.map_get_closest_point(_nav_map, flank_pos)
	return {"tower": best_tower, "flank": flank_pos}


func _route_plan_b_flanks(gate_a: Dictionary, gate_b: Dictionary) -> void:
	if _bm == null or not _bm.has_method("_build_fireteam_route") or not _nav_map.is_valid():
		return
	var info_a := _plan_b_corner_info(gate_a, gate_b)
	var info_b := _plan_b_corner_info(gate_b, gate_a)
	var ft_a := _fireteams[0]
	var ft_b := _fireteams[1]
	var a_alive := ft_a.alive_members()
	var b_alive := ft_b.alive_members()
	if not a_alive.is_empty():
		ft_a.set_route(_bm._build_fireteam_route(_nav_map, a_alive[0].global_position, Vector3.INF, info_a["flank"] as Vector3))
		ft_a.end_external("plan B flank A6")
		ft_a.resume_travel("plan B flank A6")
	if not b_alive.is_empty():
		ft_b.set_route(_bm._build_fireteam_route(_nav_map, b_alive[0].global_position, Vector3.INF, info_b["flank"] as Vector3))
		ft_b.end_external("plan B flank G1")
		ft_b.resume_travel("plan B flank G1")


func _tick_plan_b_breach(delta: float, swat: Array[SquadBot]) -> void:
	_plan_b_t += delta
	var gates := _camp.get_gates() if _camp != null else []
	if gates.size() < 2 or _fireteams.size() < 2 or _breach_gate_idx < 0 or _plan_b_gate_b < 0:
		_plan_b_stage = PlanBStage.OFF
		return
	var ft_a := _fireteams[0]
	var ft_b := _fireteams[1]
	var a_alive := ft_a.alive_members()
	var b_alive := ft_b.alive_members()
	var gate_a: Dictionary = gates[_breach_gate_idx]
	var gate_b: Dictionary = gates[_plan_b_gate_b]
	var stage_a: Vector3 = (gate_a["pos"] as Vector3) - (gate_a.get("inward", Vector3.FORWARD) as Vector3) * Drills.GateAssaultDrill.STAGE_OUT
	var stage_b: Vector3 = (gate_b["pos"] as Vector3) - (gate_b.get("inward", Vector3.FORWARD) as Vector3) * Drills.GateAssaultDrill.STAGE_OUT

	match _plan_b_stage:
		PlanBStage.TOWER_FLANK:
			if a_alive.size() < 2 or b_alive.size() < 2:
				_plan_b_stage = PlanBStage.OFF
				_route_to_gate()
				_log("Commander: Plan B fallback to 1-gate (casualties)")
				return
			if _any_inside_camp(swat):
				_enter_clear("plan B inside perimeter")
				return
			var flank_a := _plan_b_flank_a
			var flank_b := _plan_b_flank_b
			var tower_a := _plan_b_tower_a
			var tower_b := _plan_b_tower_b
			if _nade_cd <= 0.0 and _try_tower_frag(swat):
				_nade_cd = 0.6
			if not _plan_b_a_done:
				var da := _min_flat_dist(a_alive, flank_a)
				_plan_b_a_quiet = (_plan_b_a_quiet + delta) if (da <= 16.0 and _plan_b_gate_clear(tower_a, a_alive)) else 0.0
				if (_plan_b_a_quiet >= PLAN_B_SECURE_QUIET and da <= 16.0) or _plan_b_t >= PLAN_B_SECURE_MAX:
					_plan_b_a_done = true
					if _bm != null and _bm.has_method("_build_fireteam_route") and _nav_map.is_valid():
						ft_a.set_route(_bm._build_fireteam_route(_nav_map, a_alive[0].global_position, Vector3.INF, stage_a))
						ft_a.resume_travel("plan B -> gate A")
					_log("Commander: Plan B Red cleared B6 -> moving to gate %s" % str(gate_a.get("side", _breach_gate_idx)))
			if not _plan_b_b_done:
				var db := _min_flat_dist(b_alive, flank_b)
				_plan_b_b_quiet = (_plan_b_b_quiet + delta) if (db <= 16.0 and _plan_b_gate_clear(tower_b, b_alive)) else 0.0
				if (_plan_b_b_quiet >= PLAN_B_SECURE_QUIET and db <= 16.0) or _plan_b_t >= PLAN_B_FLANK_MAX:
					_plan_b_b_done = true
					if _bm != null and _bm.has_method("_build_fireteam_route") and _nav_map.is_valid():
						ft_b.set_route(_bm._build_fireteam_route(_nav_map, b_alive[0].global_position, Vector3.INF, stage_b))
						ft_b.resume_travel("plan B -> gate B")
					_log("Commander: Plan B Blue cleared G2 -> moving to gate %s" % str(gate_b.get("side", _plan_b_gate_b)))
			if (_plan_b_a_done and _plan_b_b_done) or _plan_b_t >= PLAN_B_FLANK_MAX:
				_plan_b_stage = PlanBStage.GATE_STAGE
				_plan_b_t = 0.0
				_plan_b_quiet = 0.0
				_log("Commander: Plan B Stage 2 GATE_STAGE (converging on Gate A + Gate B + crossfire G6)")
		PlanBStage.GATE_STAGE:
			if a_alive.size() < 2 or b_alive.size() < 2:
				_plan_b_stage = PlanBStage.OFF
				_route_to_gate()
				_log("Commander: Plan B fallback to 1-gate (casualties)")
				return
			if _any_inside_camp(swat):
				_enter_clear("plan B inside perimeter")
				return
			var best_a := _min_flat_dist(a_alive, stage_a)
			var best_b := _min_flat_dist(b_alive, stage_b)
			var trig := doctrine.drill_trigger_dist if doctrine != null else DRILL_TRIGGER_DIST
			if best_a <= trig and best_b <= trig:
				_plan_b_quiet += delta
			else:
				_plan_b_quiet = 0.0
			if _plan_b_quiet >= 1.0 or _plan_b_t >= PLAN_B_GATE_MAX:
				_plan_b_stage = PlanBStage.SYNC_ASSAULT
				_plan_b_t = 0.0
				_start_team_gate_drill(ft_a, a_alive, _breach_gate_idx, gate_a)
				_start_team_gate_drill(ft_b, b_alive, _plan_b_gate_b, gate_b)
				_log("Commander: Plan B Stage 3 SYNC_ASSAULT (gate %s + gate %s)" % [
					str(gate_a.get("side", _breach_gate_idx)),
					str(gate_b.get("side", _plan_b_gate_b)),
				])
		PlanBStage.SYNC_ASSAULT:
			var any_done := false
			for ft in _gate_drills.keys():
				var st := _tick_team_gate_drill(ft, delta)
				if st == Drills.GateAssaultDrill.Phase.DONE:
					any_done = true
			if any_done or _any_inside_camp(swat):
				_enter_clear("plan B synchronized breach")
			elif _gate_drills.is_empty():
				_plan_b_stage = PlanBStage.OFF
				_retry_other_gate("plan B drills failed")


func _min_flat_dist(bots: Array[SquadBot], target: Vector3) -> float:
	var best := INF
	for b in bots:
		best = minf(best, Vector2(b.global_position.x - target.x, b.global_position.z - target.z).length())
	return best


func _plan_b_gate_clear(gate_pos: Vector3, swat: Array[SquadBot]) -> bool:
	for b in swat:
		if b.has_visual_contact():
			var tp := b.get_threat_pos()
			if Vector2(tp.x - gate_pos.x, tp.z - gate_pos.z).length() <= PLAN_B_GATE_THREAT_R:
				return false
	return true


func _plan_b_hold_gate_a(ft: FireteamLeader, alive: Array[SquadBot], gate: Dictionary) -> void:
	if ft.mode != FireteamLeader.Mode.DRILL:
		ft.begin_external("plan B hold gate A")
	var gp: Vector3 = gate["pos"]
	var inward: Vector3 = gate.get("inward", Vector3.FORWARD)
	var along: Vector3 = gate.get("along", Vector3.RIGHT)
	var stage := gp - inward * Drills.GateAssaultDrill.STAGE_OUT
	for i in alive.size():
		var off := along * (float(i) - float(alive.size() - 1) * 0.5) * 2.0
		var pos := stage + off
		if _nav_map.is_valid():
			pos = NavigationServer3D.map_get_closest_point(_nav_map, pos)
		var b := alive[i]
		if b.task_kind != SquadBot.TaskKind.HOLD or b.task_pos.distance_to(pos) > 2.5:
			b.set_task(SquadBot.TaskKind.HOLD, pos, null, inward, 1.0)


func _start_team_gate_drill(ft: FireteamLeader, alive: Array[SquadBot], gate_idx: int, gate: Dictionary) -> void:
	if alive.is_empty():
		return
	var assault: Array[SquadBot] = []
	var support: Array[SquadBot] = []
	var half := (alive.size() + 1) / 2
	for i in alive.size():
		if i < half:
			assault.append(alive[i])
		else:
			support.append(alive[i])
	ft.begin_external("plan B gate assault")
	var drill := Drills.GateAssaultDrill.new()
	drill.setup(gate, assault, support, _camp, _nav_map, _proj_parent, _bm, _vfx_parent)
	drill.elev_hold_max = doctrine.elev_suppress_time if doctrine != null else 0.0
	_gate_drills[ft] = {"drill": drill, "gate_idx": gate_idx}
	_gate_attempts += 1
	metrics["gate_assaults"] = int(metrics["gate_assaults"]) + 1
	_log("Commander: Plan B GATE ASSAULT %s (%s): %d assault / %d support" % [
		ft.name, str(gate.get("side", gate_idx)), assault.size(), support.size()
	])


func _tick_team_gate_drill(ft: FireteamLeader, delta: float) -> int:
	if not _gate_drills.has(ft):
		return -1
	var entry: Dictionary = _gate_drills[ft]
	var d: Drills.GateAssaultDrill = entry["drill"]
	d.tick(delta)
	if d.phase == Drills.GateAssaultDrill.Phase.DONE:
		metrics["gate_success"] = int(metrics["gate_success"]) + 1
		_log("Commander: %s gate assault succeeded (%.1fs, %d lost, %d smokes)" % [ft.name, d.total_time, d.losses, d.smokes_thrown])
		_gate_drills.erase(ft)
		ft.end_external("foothold inside the perimeter")
		return Drills.GateAssaultDrill.Phase.DONE
	if d.phase == Drills.GateAssaultDrill.Phase.FAILED:
		metrics["gate_fail"] = int(metrics["gate_fail"]) + 1
		_failed_gates[int(entry["gate_idx"])] = true
		_log("Commander: %s gate assault FAILED (%s)" % [ft.name, d.fail_reason])
		_gate_drills.erase(ft)
		ft.end_external("drill failed")
		return Drills.GateAssaultDrill.Phase.FAILED
	return int(d.phase)


func _retry_other_gate(reason: String) -> void:
	var gates := _camp.get_gates() if _camp != null else []
	if _gate_attempts >= MAX_GATE_ATTEMPTS or gates.is_empty():
		_begin_abort("%s, %d gate attempts" % [reason, _gate_attempts])
		return
	var center := Vector3.ZERO
	var swat := _alive_swat()
	for b in swat:
		center += b.global_position
	center /= float(maxi(1, swat.size()))
	var best_i := -1
	var best_d := INF
	for i in gates.size():
		if _failed_gates.has(i):
			continue
		var d := center.distance_to(gates[i]["pos"] as Vector3)
		if d < best_d:
			best_d = d
			best_i = i
	if best_i < 0: # every gate failed once: try another one than the gate we just failed at
		_failed_gates.clear()
		_failed_gates[_breach_gate_idx] = true
		best_i = (_breach_gate_idx + 1) % gates.size()
	_begin_breach(best_i, reason)


func _enter_clear(reason: String) -> void:
	_rooms_in_progress.clear()
	_team_room.clear()
	_team_secure.clear()
	_yard_used.clear()
	_secure_seen.clear()
	_overwhelm_logged = false
	if _gate_drill != null:
		_end_gate_drill(reason)
	if not _anvil_pushed:
		_anvil_pushed = true
		_apply_plan_routes(true)
	if float(metrics.get("t_clear", -1.0)) < 0.0:
		metrics["t_clear"] = snappedf(_time, 0.1)
	_enter(Phase.CLEAR, reason)


# =================================================================================================
# Step 3: ABORT = withdraw to the rally point, regroup once and retry another gate
# =================================================================================================
func _begin_abort(reason: String) -> void:
	if _gate_drill != null:
		_end_gate_drill("abort")
	for ft in _gate_drills.keys():
		ft.end_external("abort")
	_gate_drills.clear()
	_plan_b_stage = PlanBStage.OFF
	metrics["aborts"] = int(metrics["aborts"]) + 1
	for sft in _team_secure.keys():
		_secure_end(sft, "abort")
	_team_secure.clear()
	_rooms_in_progress.clear()
	_team_room.clear()
	if _breach_gate_idx >= 0:
		_failed_gates[_breach_gate_idx] = true
	for ft in _fireteams:
		var alive := ft.alive_members()
		if alive.is_empty():
			continue
		_note_room_fail(ft)
		ft.cancel_room_clear()
		if _bm != null and _bm.has_method("_build_fireteam_route") and _nav_map.is_valid():
			ft.set_route(_bm._build_fireteam_route(_nav_map, alive[0].global_position, Vector3.INF, _rally_pos))
		ft.end_external("abort")
		ft.resume_travel("withdraw")
	_enter(Phase.ABORT, reason)


func _tick_abort(swat: Array[SquadBot]) -> void:
	if _regrouped or swat.size() < REGROUP_MIN_ALIVE:
		return # withdraw and hold at the rally point until the end
	var at_rally := 0
	for b in swat:
		if Vector2(b.global_position.x - _rally_pos.x, b.global_position.z - _rally_pos.z).length() <= ABORT_RALLY_RADIUS:
			at_rally += 1
	var gathered := at_rally * 2 >= swat.size() and _phase_time >= ABORT_REGROUP_MIN_TIME
	if not gathered and _phase_time < ABORT_REGROUP_TIME:
		return
	# merge everybody into the team with the most survivors
	var main: FireteamLeader = _assault_support()[0]
	for ft in _fireteams:
		if ft != main:
			main.absorb(ft)
	_regrouped = true
	_abort_base = swat.size()
	_gate_attempts = 0
	metrics["regroups"] = int(metrics["regroups"]) + 1
	_log("Commander: REGROUP %d survivors into %s" % [swat.size(), main.name])
	var gates := _camp.get_gates() if _camp != null else []
	var next_i := 0
	if not gates.is_empty():
		next_i = (_breach_gate_idx + 1) % gates.size() if _breach_gate_idx >= 0 else int(current_plan.get("gate_idx", 0))
		var best_d := INF
		for i in gates.size():
			if _failed_gates.has(i):
				continue
			var d := _rally_pos.distance_to(gates[i]["pos"] as Vector3)
			if d < best_d:
				best_d = d
				next_i = i
	_begin_breach(next_i, "regrouped")


func _active_enemies(enemy_bots: Array) -> Array[SquadBot]:
	var out: Array[SquadBot] = []
	for e in enemy_bots:
		if is_instance_valid(e) and e.has_method("is_alive") and e.is_alive() and not bool(e.get("surrendered")) and e is SquadBot:
			out.append(e as SquadBot)
	return out


func _room_has_active_enemy(room: RoomVolume, active: Array[SquadBot]) -> bool:
	if room == null:
		return false
	for e in active:
		var ep := e.global_position
		if room.contains_point(Vector3(ep.x, 1.0, ep.z)):
			return true
	return false


func _is_overwhelming(swat_count: int, enemy_count: int) -> bool:
	return swat_count >= 2 and (swat_count >= enemy_count or (enemy_count <= 8 and swat_count >= 3))


func _assign_overwhelm_hunt(ft: FireteamLeader, alive: Array[SquadBot], active: Array[SquadBot]) -> void:
	if active.is_empty():
		return
	var c := _centroid(alive)
	var target: SquadBot = active[0]
	var best_d := INF
	for e in active:
		var d := Vector2(e.global_position.x - c.x, e.global_position.z - c.z).length()
		if d < best_d:
			best_d = d
			target = e
	ft.begin_external("overwhelm hunt")
	var tp := target.global_position
	if _nav_map.is_valid():
		tp = NavigationServer3D.map_get_closest_point(_nav_map, tp)
	for b in alive:
		if b.task_kind == SquadBot.TaskKind.MOVE_TO and b.task_pos.distance_to(tp) <= 2.0:
			continue
		var dir := Vector3(tp.x - b.global_position.x, 0.0, tp.z - b.global_position.z)
		dir.y = 0.0
		dir = dir.normalized() if dir.length_squared() > 0.01 else Vector3.FORWARD
		b.set_task(SquadBot.TaskKind.MOVE_TO, tp, null, dir, 1.15)


func _tick_clear(enemy_bots: Array) -> void:
	if _fireteams.is_empty():
		return
	_merge_lone_survivors()
	var swat_alive := _alive_swat()
	var active_enemies := _active_enemies(enemy_bots)
	var overwhelm := _is_overwhelming(swat_alive.size(), active_enemies.size())
	if overwhelm:
		if not _overwhelm_logged:
			_overwhelm_logged = true
			_log("Commander: OVERWHELM (%d SWAT vs %d enemies) -> all-out assault" % [swat_alive.size(), active_enemies.size()])
		for r in clear_queue:
			if not cleared_rooms.has(r.room_id) and not _room_has_active_enemy(r, active_enemies):
				cleared_rooms[r.room_id] = true
				_rooms_in_progress.erase(r.room_id)
	var any_alive := false
	for ft in _fireteams:
		var alive := ft.alive_members()
		if alive.is_empty():
			_release_team_rooms(ft)
			continue
		any_alive = true
		if _gate_drills.has(ft):
			_tick_team_gate_drill(ft, _dt)
			if _gate_drills.has(ft):
				continue
		if overwhelm:
			if _team_secure.has(ft):
				_secure_end(ft, "overwhelm")
			if ft.is_clearing_room() and ft._active_drill != null:
				if not _room_has_active_enemy(ft._active_drill.room, active_enemies) and ft._active_drill.phase <= Drills.StackBreachDrill.Phase.STACK:
					ft.cancel_room_clear()
					_release_team_rooms(ft)
		if ft.is_clearing_room():
			continue
		var first_seen := not _secure_seen.has(ft)
		_secure_seen[ft] = true
		var done := ft.consume_finished_room()
		if done != null:
			cleared_rooms[done.room_id] = true
			_rooms_in_progress.erase(done.room_id)
			_team_room.erase(ft)
			_log("Commander: %s cleared %s (%d/%d)" % [ft.name, done.room_id, cleared_rooms.size(), clear_queue.size()])
		if not overwhelm:
			if _team_secure.has(ft):
				if _secure_tick(ft, alive):
					continue
			elif ft.mode == FireteamLeader.Mode.DRILL:
				ft.end_external("overwhelm ended")
			elif alive.size() >= 2 and ((first_seen and doctrine != null and doctrine.plan_b >= 0.5) or ((first_seen or done != null) and ft._in_contact(alive))):
				var hold_max := 14.0 if (first_seen and doctrine != null and doctrine.plan_b >= 0.5) else -1.0
				_secure_begin(ft, alive, false, hold_max)
				continue
			if ft.mode == FireteamLeader.Mode.DRILL:
				continue
		var room := _pick_room_for(ft, alive)
		if room == null:
			if overwhelm and not active_enemies.is_empty():
				_assign_overwhelm_hunt(ft, alive, active_enemies)
			continue
		var entry := _room_entry(room)
		var c := _centroid(alive)
		var d_entry := Vector2(c.x - entry.x, c.z - entry.z).length()
		if (d_entry <= (doctrine.room_start_dist if doctrine != null else ROOM_START_DIST) and _any_inside_camp(alive)) or d_entry <= 6.0:
			if not overwhelm:
				var yt := _yard_threats(alive)
				if not yt.is_empty():
					metrics["room_start_yard_known"] = int(metrics.get("room_start_yard_known", 0)) + 1
					if doctrine != null and doctrine.yard_secure_max > 0.0 and alive.size() >= 2 and _yard_used.get(ft, "") != room.room_id:
						_yard_used[ft] = room.room_id
						_secure_begin(ft, alive, true)
						continue
			_rooms_in_progress[room.room_id] = ft
			_team_room.erase(ft)
			ft.start_room_clear(room, _find_room_door(room), _proj_parent, _bm, _vfx_parent, _coord, enemy_bots, _camp.get_doors_for_room(room.room_id) if _camp != null else [])
			if ft._active_drill != null:
				ft._active_drill.combat = _current_alert() >= 2
				ft._active_drill.intel = intel
				ft._active_drill.metrics = metrics
				ft._active_drill.log_cb = _log
				ft._active_drill.rear_guard_r = doctrine.rear_guard_r if doctrine != null else 0.0
				ft._active_drill.screen_min_dist = doctrine.screen_min_dist if doctrine != null else Drills.StackBreachDrill.SCREEN_MIN_DIST
				ft._active_drill.resmoke_cd_max = doctrine.resmoke_cd if doctrine != null else Drills.StackBreachDrill.RESMOKE_CD
				ft._active_drill.cover_points = _camp.get_cover_points() if _camp != null else []
				ft._active_drill.rooms = _camp.get_rooms() if _camp != null else []
			metrics["room_starts"] = int(metrics.get("room_starts", 0)) + 1
		elif _team_room.get(ft) != room or ft.mode == FireteamLeader.Mode.ARRIVED:
			_team_room[ft] = room
			_rooms_in_progress[room.room_id] = ft
			_route_team_to(ft, alive, entry)
			_log("Commander: %s -> room %s (%.0fm)" % [ft.name, room.room_id, d_entry])
	if not any_alive:
		return
	var all_done := true
	for r in clear_queue:
		if not cleared_rooms.has(r.room_id):
			all_done = false
			break
	if all_done and (not overwhelm or active_enemies.is_empty()):
		_enter(Phase.CONSOLIDATE, "all rooms cleared")



## B7: start SECURE for a team in contact: stop, take cover and fight until the courtyard is quiet.
## yard = P9.16 pre-room courtyard SECURE (own metrics, ends on a clear yard).
func _secure_begin(ft: FireteamLeader, alive: Array[SquadBot], yard := false, max_override := -1.0) -> void:
	_team_secure[ft] = {"t0": _time, "quiet": 0.0, "n": alive.size(), "yard": yard, "clear": 0.0, "max_t": max_override}
	ft.begin_external("secure courtyard")
	if yard:
		metrics["yard_secure_count"] = int(metrics.get("yard_secure_count", 0)) + 1
		_log("Commander: %s SECURE start (yard, threats=%d)" % [ft.name, _yard_threats(alive).size()])
	else:
		metrics["secure_count"] = int(metrics.get("secure_count", 0)) + 1
		_log("Commander: %s SECURE start (contact, n=%d)" % [ft.name, alive.size()])
	_secure_assign(alive)


## Returns true while the team stays in SECURE (caller skips normal handling this tick).
func _secure_tick(ft: FireteamLeader, alive: Array[SquadBot]) -> bool:
	var st: Dictionary = _team_secure[ft]
	st["quiet"] = (float(st["quiet"]) + _dt) if _secure_quiet(alive) else 0.0
	if bool(st.get("yard", false)):
		st["clear"] = (float(st["clear"]) + _dt) if _yard_threats(alive).is_empty() else 0.0
	var why := ""
	if alive.size() <= 1:
		why = "lone"
	elif bool(st.get("yard", false)) and float(st["clear"]) >= YARD_CLEAR_T:
		why = "yard_clear"
	elif float(st["quiet"]) >= (doctrine.secure_quiet if doctrine != null else SECURE_QUIET):
		why = "quiet"
	elif _time - float(st["t0"]) >= (float(st["max_t"]) if float(st.get("max_t", -1.0)) > 0.0 else (doctrine.yard_secure_max if bool(st.get("yard", false)) and doctrine != null else (doctrine.secure_max if doctrine != null else SECURE_MAX))):
		why = "timeout"
	if why != "":
		_secure_end(ft, why)
		return false
	if alive.size() != int(st["n"]):
		st["n"] = alive.size()
		_secure_assign(alive)
	return true


## P9.16: known threats of the team that stand in the courtyard (inside the camp rect, outside every room) within YARD_THREAT_R.
func _yard_threats(alive: Array[SquadBot]) -> Array[Vector3]:
	var boxes: Array[AABB] = []
	if _camp != null:
		for r in _camp.get_rooms():
			if r != null and is_instance_valid(r):
				boxes.append((r as RoomVolume).bounds)
	var out: Array[Vector3] = []
	for t in filter_yard_threats(Drills.StackBreachDrill.known_threats(alive), _camp_rect, boxes, _centroid(alive), YARD_THREAT_R):
		out.append(t)
	return out


## Pure filter: keeps threat points inside camp_rect (XZ), outside every room box and within max_r (flat) of center.
static func filter_yard_threats(threats: Array, camp_rect: Rect2, room_boxes: Array[AABB], center: Vector3, max_r: float) -> Array:
	var out: Array = []
	for t in threats:
		var tv: Vector3 = t
		if not camp_rect.has_point(Vector2(tv.x, tv.z)):
			continue
		var in_room := false
		for bx in room_boxes:
			if bx.has_point(Vector3(tv.x, 1.0, tv.z)):
				in_room = true
				break
		if in_room:
			continue
		if Vector2(tv.x - center.x, tv.z - center.z).length() > max_r:
			continue
		out.append(tv)
	return out


## B7b: quiet = nobody currently sees an enemy and nobody took fire in the last second. FireteamLeader._is_quiet() also
## requires no remembered intel (up to ~10 s), which almost never happened within SECURE_MAX.
func _secure_quiet(alive: Array[SquadBot]) -> bool:
	for b in alive:
		if b.has_visual_contact() or b.took_fire_recently(1.0):
			return false
	return true


func _secure_end(ft: FireteamLeader, why: String) -> void:
	var st: Dictionary = _team_secure.get(ft, {})
	_team_secure.erase(ft)
	var dur := _time - float(st.get("t0", _time))
	if bool(st.get("yard", false)):
		metrics["yard_secure_time_sum"] = float(metrics.get("yard_secure_time_sum", 0.0)) + dur
		if why == "yard_clear" or why == "quiet":
			metrics["yard_secure_clear_exit"] = int(metrics.get("yard_secure_clear_exit", 0)) + 1
		elif why == "timeout":
			metrics["yard_secure_timeout"] = int(metrics.get("yard_secure_timeout", 0)) + 1
	else:
		metrics["secure_time_sum"] = float(metrics.get("secure_time_sum", 0.0)) + dur
		if why == "quiet":
			metrics["secure_quiet_exit"] = int(metrics.get("secure_quiet_exit", 0)) + 1
		elif why == "timeout":
			metrics["secure_timeout"] = int(metrics.get("secure_timeout", 0)) + 1
	ft.end_external("secure: " + why)
	_team_room.erase(ft) # re-route to the room entry from the new position
	_log("Commander: %s SECURE end %s after %.1fs" % [ft.name, why, dur])


## HOLD task for every member: nearest available non-room cover within SECURE_COVER_R, preferring covers that protect from the threat.
func _secure_assign(alive: Array[SquadBot]) -> void:
	var team_threats := Drills.StackBreachDrill.known_threats(alive)
	var rooms: Array[RoomVolume] = _camp.get_rooms() if _camp != null else []
	var covers: Array[CoverPoint] = _camp.get_cover_points() if _camp != null else []
	var camp_c := Vector3(_camp_rect.get_center().x, 0.0, _camp_rect.get_center().y)
	for b in alive:
		var has_threat := false
		var threat := Vector3.ZERO
		if b.has_intel():
			threat = b.get_threat_pos()
			has_threat = true
		elif not team_threats.is_empty():
			var best_td := INF
			for t in team_threats:
				var td := Vector2(t.x - b.global_position.x, t.z - b.global_position.z).length()
				if td < best_td:
					best_td = td
					threat = t
			has_threat = true
		var cands: Array = []
		var cps: Array[CoverPoint] = []
		for cp in covers:
			if cp == null or not is_instance_valid(cp) or not cp.is_available(b):
				continue
			if Vector2(cp.global_position.x - b.global_position.x, cp.global_position.z - b.global_position.z).length() > SECURE_COVER_R:
				continue
			var in_room := false
			for r in rooms:
				if r.contains_point(cp.global_position):
					in_room = true
					break
			if in_room:
				continue
			cands.append({"pos": cp.global_position, "protects": has_threat and cp.protects_from(threat)})
			cps.append(cp)
		var face := Vector3(camp_c.x - b.global_position.x, 0.0, camp_c.z - b.global_position.z).normalized()
		if has_threat:
			face = Vector3(threat.x - b.global_position.x, 0.0, threat.z - b.global_position.z).normalized()
		var i := Drills.pick_hold_cover(b.global_position, cands, SECURE_COVER_R, SECURE_THREAT_PENALTY if has_threat else 0.0)
		var pick: CoverPoint = cps[i] if i >= 0 else null
		b.set_task(SquadBot.TaskKind.HOLD, pick.global_position if pick != null else b.global_position, pick, face, 1.0)


## CLEAR: a team down to its last member locks itself in HOLD (FireteamLeader "last member") and never follows the
## room routes, so it stays wherever it was (often outside the fence). Fold it into the strongest other team instead.
func _merge_lone_survivors() -> void:
	for lone in _fireteams:
		if lone.alive_members().size() != 1:
			continue
		var main: FireteamLeader = null
		for ft in _fireteams:
			if ft == lone or ft.alive_members().is_empty():
				continue
			if _team_secure.has(ft):
				continue # a SECURE team is not a merge target
			if main == null or (ft.is_clearing_room() and not main.is_clearing_room()) \
					or (ft.is_clearing_room() == main.is_clearing_room() and ft.alive_members().size() > main.alive_members().size()):
				main = ft
		if main == null:
			continue
		var b: SquadBot = lone.alive_members()[0]
		if _team_secure.has(lone):
			_secure_end(lone, "lone")
		_note_room_fail(lone)
		lone.cancel_room_clear()
		_release_team_rooms(lone)
		main.absorb(lone)
		metrics["clear_merges"] = int(metrics.get("clear_merges", 0)) + 1
		_log("Commander: %s last member %s joins %s" % [lone.name, b.name, main.name])
		if not main.is_clearing_room() and _team_room.get(main) != null:
			_route_team_to(main, main.alive_members(), _room_entry(_team_room[main]))


const EXPOSE_MAX_R := 60.0
const EXPOSE_SAMPLES: Array = [0.25, 0.5, 0.75, 1.0]
const EXPOSE_EYE := 1.5
const EXPOSE_BODY := 1.2


static func room_score(d_entry: float, exposure: float, w: float) -> float:
	return d_entry + w * exposure


## Index of the lowest room_score (ties -> lower index); -1 for an empty list.
static func pick_room_index(dists: Array, exposures: Array, w: float) -> int:
	var best := -1
	var best_s := INF
	for i in dists.size():
		var s := room_score(float(dists[i]), float(exposures[i]) if i < exposures.size() else 0.0, w)
		if s < best_s:
			best_s = s
			best = i
	return best


## Number of known threats (SWAT intel) with line of sight to some sample point of the route centroid -> entry.
## Threats already inside the target room are the drill's job and are skipped.
func _room_exposure(c: Vector3, entry: Vector3, threats: Array[Vector3], rooms_r: RoomVolume, probe: SquadBot) -> int:
	if probe == null or not is_instance_valid(probe) or not probe.is_inside_tree():
		return 0
	var n := 0
	for t in threats:
		if rooms_r != null and rooms_r.contains_point(Vector3(t.x, 1.0, t.z)):
			continue
		for k in EXPOSE_SAMPLES:
			var p := c.lerp(entry, float(k))
			p.y = 0.0
			if Vector2(t.x - p.x, t.z - p.z).length() > EXPOSE_MAX_R:
				continue
			if probe._point_has_los_to(t + Vector3(0.0, EXPOSE_EYE, 0.0), p + Vector3(0.0, EXPOSE_BODY, 0.0)):
				n += 1
				break
	return n


## Nearest uncleared room not claimed by another team (or lowest exposure-weighted score when w_exposure > 0);
## if every free room is taken, help the team clearing the nearest one.
func _pick_room_for(ft: FireteamLeader, alive: Array[SquadBot]) -> RoomVolume:
	var cur = _team_room.get(ft)
	if cur != null and not cleared_rooms.has((cur as RoomVolume).room_id) and _rooms_in_progress.get((cur as RoomVolume).room_id) == ft:
		return cur
	var c := _centroid(alive)
	var cands: Array[RoomVolume] = []
	var dists: Array = []
	var entries: Array[Vector3] = []
	var fallback: RoomVolume = null
	var fb_d := INF
	for r in clear_queue:
		if cleared_rooms.has(r.room_id):
			continue
		var e := _room_entry(r)
		var d := Vector2(c.x - e.x, c.z - e.z).length()
		var owner = _rooms_in_progress.get(r.room_id)
		if owner != null and owner != ft and is_instance_valid(owner) and not (owner as FireteamLeader).alive_members().is_empty():
			if d < fb_d:
				fb_d = d
				fallback = r
			continue
		cands.append(r)
		dists.append(d)
		entries.append(e)
	var best: RoomVolume = null
	if not cands.is_empty():
		var w := doctrine.w_exposure if doctrine != null else 0.0
		var exposures: Array = []
		exposures.resize(cands.size())
		exposures.fill(0)
		var bi := 0
		if w > 0.0:
			var swat := _alive_swat()
			var threats := Drills.StackBreachDrill.known_threats(swat)
			var probe: SquadBot = swat[0] if not swat.is_empty() else null
			if not threats.is_empty() and probe != null:
				for i in cands.size():
					exposures[i] = _room_exposure(c, entries[i], threats, cands[i], probe)
			bi = pick_room_index(dists, exposures, w)
			var ni := pick_room_index(dists, exposures, 0.0)
			if cur != cands[bi]:
				metrics["room_pick_exposed"] = int(metrics.get("room_pick_exposed", 0)) + int(exposures[bi])
				if bi != ni:
					metrics["room_pick_diverted"] = int(metrics.get("room_pick_diverted", 0)) + 1
					_log("Commander: %s room pick %s (exp %d) over nearest %s (exp %d)" % [ft.name, cands[bi].room_id, int(exposures[bi]), cands[ni].room_id, int(exposures[ni])])
		else:
			bi = pick_room_index(dists, exposures, 0.0)
		best = cands[bi]
	if best != null:
		if cur != best:
			metrics["room_pick_count"] = int(metrics.get("room_pick_count", 0)) + 1
			_release_team_rooms(ft)
		return best
	if fallback != null and _team_room.get(ft) != fallback:
		# follow the other team to its room (support) without starting a duplicate clear
		_team_room[ft] = fallback
		_route_team_to(ft, alive, _room_entry(fallback))
	return null


func _release_team_rooms(ft: FireteamLeader) -> void:
	for rid in _rooms_in_progress.keys():
		if _rooms_in_progress[rid] == ft:
			_rooms_in_progress.erase(rid)
	_team_room.erase(ft)


func _room_entry(room: RoomVolume) -> Vector3:
	var door := _find_room_door(room)
	var p := room.bounds.get_center()
	if door != null and is_instance_valid(door):
		p = door.door_pos
	p.y = 0.0
	return p


func _centroid(bots: Array[SquadBot]) -> Vector3:
	var c := Vector3.ZERO
	for b in bots:
		c += b.global_position
	return c / float(maxi(1, bots.size()))


func _route_team_to(ft: FireteamLeader, alive: Array[SquadBot], target: Vector3) -> void:
	if _bm == null or not _bm.has_method("_build_fireteam_route") or not _nav_map.is_valid():
		return
	var start := alive[0].global_position
	var g_pt := Vector3.INF
	if not _camp_rect.has_point(Vector2(start.x, start.z)):
		var gates := _camp.get_gates() if _camp != null else []
		if _breach_gate_idx >= 0 and _breach_gate_idx < gates.size():
			g_pt = gates[_breach_gate_idx]["pos"]
	ft.set_route(_bm._build_fireteam_route(_nav_map, start, g_pt, target))
	if ft.mode == FireteamLeader.Mode.ARRIVED:
		ft.resume_travel("next room")


func _find_room_door(room: RoomVolume) -> Door:
	if _camp == null or room == null:
		return null
	var doors := _camp.get_doors_for_room(room.room_id)
	for d in doors:
		if is_instance_valid(d) and d.is_closed():
			return d
	return doors[0] if not doors.is_empty() else null


## Step 2: peel back only when the team is really losing: enough visible targets AND pinned AND recent casualties.
## Never during the gate assault drill (that would undo the rush) nor while clearing a room.
func _should_peel(fi: int, members: Array[SquadBot], peel_n: int) -> bool:
	if _peel_cd > 0.0 or members.size() < 2 or _gate_drill != null:
		return false
	var ft := _fireteams[fi]
	if ft.mode == FireteamLeader.Mode.DRILL or ft.is_clearing_room():
		return false
	if not Drills.should_peel_back(members, peel_n):
		return false
	var sup := 0.0
	var bleeding := 0
	for b in members:
		sup += b.suppression
		if b.bleeding:
			bleeding += 1
	if sup / float(members.size()) < PEEL_MIN_SUPPRESSION:
		return false
	var recent_loss := fi < _ft_loss_time.size() and _time - _ft_loss_time[fi] <= PEEL_LOSS_WINDOW
	return recent_loss or bleeding >= 2


func _evaluate_team_skills(swat: Array[SquadBot], enemy_bots: Array = []) -> void:
	if _proj_parent == null:
		return
	# Peel back check: deploy smoke + step back when overwhelmed
	var peel_n := int(round(doctrine.peel_threshold)) if doctrine != null else 5
	for fi in _fireteams.size():
		var ft := _fireteams[fi]
		var members := ft.alive_members()
		if not _should_peel(fi, members, peel_n):
			continue
		_peel_cd = PEEL_COOLDOWN
		ft.peel_back(1)
		metrics["peel_backs"] = int(metrics["peel_backs"]) + 1
		for b in members:
			if b.smokes_left > 0 and b.get("_has_intel"):
				var tgt_pos: Vector3 = b.get("_last_known_enemy_pos")
				var smoke_pos := b.global_position.lerp(tgt_pos, 0.45)
				if SwatSkills.execute(SwatSkills.SkillId.SMOKE, {
					"bot": b,
					"target_pos": smoke_pos,
					"projectile_parent": _proj_parent,
					"battle_manager": _bm,
					"vfx_parent": _vfx_parent,
				}):
					_log("Commander: %s deploys peel-back SMOKE" % b.bot_name)
					break

	# Team-level frag: any SWAT with a frag may hit the densest enemy cluster somebody can see
	if _nade_cd <= 0.0 and _try_tower_frag(swat):
		_nade_cd = 0.6 if _plan_b_stage == PlanBStage.TOWER_FLANK else CLUSTER_FRAG_CD
		return
	if _nade_cd <= 0.0 and _try_cluster_frag(swat, enemy_bots):
		return

	# Frag / Flashbang / Smoke / Coordinated takedown checks
	for b in swat:
		if not bool(b.get("_has_intel")):
			continue
		var tgt_obj = b.get("_target_enemy")
		var tgt_bot: SquadBot = tgt_obj as SquadBot if (tgt_obj is SquadBot and is_instance_valid(tgt_obj) and (tgt_obj as SquadBot).is_alive()) else null
		var tgt_pos: Vector3 = tgt_bot.global_position if tgt_bot != null else b.get("_last_known_enemy_pos")

		var near_tgt := 0
		var close_to_bot := 0
		for e in enemy_bots:
			if not is_instance_valid(e) or not e.has_method("is_alive") or not e.is_alive() or bool(e.get("surrendered")):
				continue
			var ep := (e as Node3D).global_position
			if ep.distance_to(tgt_pos) <= 5.5:
				near_tgt += 1
			if ep.distance_to(b.global_position) <= 18.0:
				close_to_bot += 1

		var on_tower := tgt_bot != null and tgt_bot.global_position.y > SquadBot.ELEV_Y
		var besieged := b.suppression >= 0.45 or close_to_bot >= 2 or near_tgt >= 2 or on_tower
		var ctx := {
			"bot": b,
			"target_pos": Vector3(tgt_pos.x, 0.3, tgt_pos.z) if on_tower else tgt_pos,
			"target_bot": tgt_bot,
			"enemies_near_target": maxi(1, near_tgt),
			"in_cover_target": tgt_bot != null and tgt_bot.is_in_cover,
			"exposed_to_tower": b.suppression > 0.45 or on_tower,
			"is_room_entry": besieged,
			"stealth_mode": current_plan.get("approach_kind", "assault") == "stealth",
			"projectile_parent": _proj_parent,
			"battle_manager": _bm,
			"vfx_parent": _vfx_parent,
			"coordinator": _coord,
		}
		var sw := doctrine.skill_weights() if doctrine != null else {}
		if _nade_cd <= 0.0:
			var frag_u := SwatSkills.utility(SwatSkills.SkillId.FRAG, ctx, sw)
			if frag_u >= 0.45 and (besieged or randf() < 0.70):
				if SwatSkills.execute(SwatSkills.SkillId.FRAG, ctx):
					_nade_cd = 2.8
					_log("Commander: %s throws FRAG (near=%d)" % [b.bot_name, near_tgt])
					return
			var flash_u := SwatSkills.utility(SwatSkills.SkillId.FLASHBANG, ctx, sw)
			if besieged and flash_u >= 0.50:
				if SwatSkills.execute(SwatSkills.SkillId.FLASHBANG, ctx):
					_nade_cd = 2.8
					_log("Commander: %s throws FLASHBANG" % b.bot_name)
					return
		if b.suppression >= 0.55 and not bool(b.get("_has_visual_los")) and SwatSkills.utility(SwatSkills.SkillId.SMOKE, ctx, sw) >= 0.40 and randf() < 0.40:
			if SwatSkills.execute(SwatSkills.SkillId.SMOKE, ctx):
				_log("Commander: %s throws SMOKE" % b.bot_name)
				return
		if tgt_bot != null and SwatSkills.can_use(SwatSkills.SkillId.COORDINATED_TAKEDOWN, ctx):
			SwatSkills.execute(SwatSkills.SkillId.COORDINATED_TAKEDOWN, ctx)


const CLUSTER_RADIUS := 5.0
const CLUSTER_FRAG_CD := 2.0


## Best cluster among the enemies the team currently sees: >= 2 enemies within CLUSTER_RADIUS, or 1 enemy in cover
## that keeps a teammate pinned. Thrown at the cluster centroid by the nearest SWAT whose simulated throw is safe.
func _team_has_frags(ft: FireteamLeader) -> bool:
	if ft == null:
		return false
	for m in ft.alive_members():
		if m.frags_left > 0:
			return true
	return false


func _try_tower_frag(swat: Array[SquadBot]) -> bool:
	if _camp == null or _proj_parent == null:
		return false
	var towers := _camp.get_tower_tops()
	if towers.is_empty():
		return false
	var best_bot: SquadBot = null
	var best_target := Vector3.ZERO
	var best_d := INF
	for t in towers:
		var target_pt := Vector3(t.x, 0.3, t.z)
		for b in swat:
			if b.frags_left <= 0:
				continue
			var d := b.global_position.distance_to(target_pt)
			if d < 5.0 or d > 24.0:
				continue
			if d < best_d and SwatSkills.can_use(SwatSkills.SkillId.FRAG, {"bot": b, "target_pos": target_pt, "projectile_parent": _proj_parent}):
				best_d = d
				best_bot = b
				best_target = target_pt
	if best_bot == null:
		return false
	if SwatSkills.execute(SwatSkills.SkillId.FRAG, {
		"bot": best_bot,
		"target_pos": best_target,
		"projectile_parent": _proj_parent,
		"battle_manager": _bm,
		"vfx_parent": _vfx_parent,
	}):
		_log("Commander: %s throws FRAG at watchtower" % best_bot.bot_name)
		return true
	return false


func _try_cluster_frag(swat: Array[SquadBot], enemy_bots: Array) -> bool:
	var has_frag := false
	var pinned := false
	for b in swat:
		if b.frags_left > 0:
			has_frag = true
		if b.suppression >= 0.45:
			pinned = true
	if not has_frag:
		return false
	var seen := {}
	for b in swat:
		if not bool(b.get("_has_visual_los")):
			continue
		var t = b.get("_target_enemy")
		if t is SquadBot and is_instance_valid(t) and (t as SquadBot).is_alive() and not (t as SquadBot).surrendered:
			seen[t] = true
	var best_pos := Vector3.INF
	var best_score := 0.0
	for t in seen.keys():
		var tp := (t as SquadBot).global_position
		var n := 0
		var cen := Vector3.ZERO
		for e in enemy_bots:
			if not is_instance_valid(e) or not e.has_method("is_alive") or not e.is_alive() or bool(e.get("surrendered")):
				continue
			var ep := (e as Node3D).global_position
			if ep.distance_to(tp) <= CLUSTER_RADIUS:
				n += 1
				cen += ep
		if n == 0:
			continue
		cen /= float(n)
		var score := float(n) + (0.6 if (t as SquadBot).is_in_cover else 0.0)
		if n < 2 and not ((t as SquadBot).is_in_cover and pinned):
			continue
		if score > best_score:
			best_score = score
			best_pos = cen
	if best_pos == Vector3.INF:
		return false
	var throwers: Array[SquadBot] = []
	for b in swat:
		if b.frags_left > 0:
			throwers.append(b)
	throwers.sort_custom(func(a: SquadBot, c: SquadBot) -> bool:
		return a.global_position.distance_to(best_pos) < c.global_position.distance_to(best_pos))
	for b in throwers:
		if SwatSkills.execute(SwatSkills.SkillId.FRAG, {
			"bot": b,
			"target_pos": best_pos,
			"projectile_parent": _proj_parent,
			"battle_manager": _bm,
			"vfx_parent": _vfx_parent,
		}):
			_nade_cd = CLUSTER_FRAG_CD
			metrics["cluster_frags"] = int(metrics.get("cluster_frags", 0)) + 1
			_log("Commander: %s throws cluster FRAG (score %.1f)" % [b.bot_name, best_score])
			return true
	return false


func _compute_plan(reason: String) -> void:
	var swat := _alive_swat()
	var center := Vector3.ZERO
	if not swat.is_empty():
		for b in swat:
			center += b.global_position
		center /= float(swat.size())
	var gates: Array = _camp.get_gates() if _camp != null else []
	var rooms: Array = _camp.get_rooms() if _camp != null else []
	current_plan = RaidPlanner.make_plan({
		"alert": _current_alert(),
		"swat_center": center,
		"gates": gates,
		"rooms": rooms,
		"intel": intel,
		"weights": doctrine.planner_weights() if doctrine != null else RaidPlanner.DEFAULT_WEIGHTS,
	})
	clear_queue = current_plan.get("clear_order", [])
	intel.take_snapshot()


func _assign_coordinated_takedown(swat: Array[SquadBot], enemy_bots: Array) -> void:
	if _coord == null or swat.size() < 2 or enemy_bots.is_empty():
		return
	var best_enemy: SquadBot = null
	var best_dist := INF
	for e in enemy_bots:
		if not is_instance_valid(e) or not e.has_method("is_alive") or not e.is_alive() or bool(e.get("surrendered")):
			continue
		var eb := e as SquadBot
		# Prefer isolated outer guards/towers/patrols (<= 1 other enemy within 10 m)
		var neighbors := 0
		for e2 in enemy_bots:
			if e2 != e and is_instance_valid(e2) and e2.has_method("is_alive") and e2.is_alive():
				if (e2 as Node3D).global_position.distance_to(eb.global_position) <= 10.0:
					neighbors += 1
					if neighbors > 1:
						break
		if neighbors > 1:
			continue
		var d := swat[0].global_position.distance_to(eb.global_position)
		if d <= 45.0 and d < best_dist:
			best_dist = d
			best_enemy = eb
	if best_enemy == null:
		return
	# Pair up 2 SWAT (prefer Marksman + nearest Assaulter) for simultaneous SD takedown
	var shooters: Array[SquadBot] = []
	for b in swat:
		if b.role == SquadBot.Role.MARKSMAN:
			shooters.append(b)
			break
	for b in swat:
		if not shooters.has(b) and b.global_position.distance_to(best_enemy.global_position) <= 42.0:
			shooters.append(b)
			if shooters.size() >= 2:
				break
	if shooters.size() >= 2:
		_coord.request_sync_shot(shooters[0], best_enemy, 3.0)
		_coord.request_sync_shot(shooters[1], best_enemy, 3.0)


func _apply_plan_routes(anvil_push: bool = false) -> void:
	if _camp == null or not _nav_map.is_valid() or clear_queue.is_empty():
		return
	var gate_pos: Vector3 = current_plan.get("gate_pos", Vector3.INF)
	var target_c: Vector3 = clear_queue[0].bounds.get_center()
	target_c.y = 0.0
	var ow_pts := _camp.get_overwatch_points()
	var gates := _camp.get_gates()
	if not anvil_push and doctrine != null and doctrine.plan_b >= 0.5 and gates.size() >= 2 and _fireteams.size() >= 2:
		var gi_a := clampi(int(current_plan.get("gate_idx", 0)), 0, gates.size() - 1)
		var gi_b := int(current_plan.get("gate_idx_b", -1))
		if gi_b < 0 or gi_b >= gates.size() or gi_b == gi_a:
			gi_b = (gi_a + 1) % gates.size()
		_route_plan_b_flanks(gates[gi_a], gates[gi_b])
		return
	for i in _fireteams.size():
		var ft := _fireteams[i]
		var alive := ft.alive_members()
		if alive.is_empty():
			continue
		var start := alive[0].global_position
		if i == 0 or anvil_push:
			# Hammer (Red) or Anvil joining CLEAR: push through weakest/secondary gate into camp buildings
			var g_pt := gate_pos
			if _breach_gate_idx >= 0 and _breach_gate_idx < gates.size():
				g_pt = gates[_breach_gate_idx]["pos"] # the gate the assault actually took
			elif i > 0 and gates.size() > 1:
				var alt_idx := (int(current_plan.get("gate_idx", 0)) + i) % gates.size()
				g_pt = gates[alt_idx]["pos"]
			if _camp_rect.has_point(Vector2(start.x, start.z)):
				g_pt = Vector3.INF # already inside: no detour back through a gate
			var room_c := target_c
			if i > 0 and clear_queue.size() > 1:
				room_c = clear_queue[mini(i, clear_queue.size() - 1)].bounds.get_center()
				room_c.y = 0.0
			if _bm != null and _bm.has_method("_build_fireteam_route"):
				var r: PackedVector3Array = _bm._build_fireteam_route(_nav_map, start, g_pt, room_c)
				ft.set_route(r)
		else:
			# Anvil (Blue) during INFILTRATE/BREACH: take overwatch hill or flank gate edge to pin defenders
			var ow_target := gate_pos
			if not ow_pts.is_empty():
				ow_target = ow_pts[0]
			elif gates.size() > 1:
				var alt_idx := (int(current_plan.get("gate_idx", 0)) + 1) % gates.size()
				var gp2: Vector3 = gates[alt_idx]["pos"]
				ow_target = gp2 + (gp2 - target_c).normalized() * 14.0
			if _bm != null and _bm.has_method("_build_fireteam_route"):
				var r_ow: PackedVector3Array = _bm._build_fireteam_route(_nav_map, start, Vector3.INF, ow_target)
				ft.set_route(r_ow)


func _enter(new_phase: Phase, reason: String) -> void:
	if new_phase == phase:
		return
	var old_name: String = Phase.keys()[phase]
	var new_name: String = Phase.keys()[new_phase]
	phase = new_phase
	_phase_time = 0.0
	_log("Commander: %s -> %s (%s)" % [old_name, new_name, reason])


func _current_alert() -> int:
	return int(_garrison.level) if _garrison != null else 0


func _alive_swat() -> Array[SquadBot]:
	var out: Array[SquadBot] = []
	for ft in _fireteams:
		out.append_array(ft.alive_members())
	return out


func _any_swat_has_intel(swat: Array[SquadBot]) -> bool:
	for b in swat:
		if bool(b.get("_has_intel")):
			return true
	return false


func _any_near_gate(swat: Array[SquadBot], radius: float) -> bool:
	if _camp == null:
		return false
	for g in _camp.get_gates():
		var gp: Vector3 = g["pos"]
		for b in swat:
			if b.global_position.distance_to(gp) <= radius:
				return true
	return false


func _any_inside_camp(swat: Array[SquadBot]) -> bool:
	if _camp_rect.size == Vector2.ZERO:
		return false
	for b in swat:
		if _camp_rect.has_point(Vector2(b.global_position.x, b.global_position.z)):
			return true
	return false


func get_phase_name() -> String:
	return Phase.keys()[phase]


func get_debug() -> Dictionary:
	return {
		"phase": get_phase_name(),
		"approach": current_plan.get("approach_kind", "stealth"),
		"cleared": cleared_rooms.size(),
		"total_rooms": clear_queue.size(),
	}


func _log(msg: String) -> void:
	if log_cb.is_valid():
		log_cb.call(msg)


## Pure room-state derivation for the tactical board (Phase 8).
static func room_state(room_id: String, cleared: Dictionary, in_progress: Dictionary, clearing_rooms: Dictionary) -> String:
	if cleared.has(room_id):
		return "cleared"
	if clearing_rooms.has(room_id):
		return "clearing"
	if in_progress.has(room_id):
		return "assigned"
	return "open"


## Read-only snapshot for the tactical board (Phase 8). Must not change behaviour.
func get_board_state() -> Dictionary:
	var teams: Array[Dictionary] = []
	var clearing := {}
	for ft in _fireteams:
		var info := ft.get_board_info()
		teams.append(info)
		if ft.is_clearing_room() and str(info["drill_room"]) != "":
			clearing[str(info["drill_room"])] = ft.name
	var owner_name := {}
	for rid in _rooms_in_progress:
		var o = _rooms_in_progress[rid]
		if o is FireteamLeader:
			owner_name[rid] = (o as FireteamLeader).name
	var rooms := {}
	if _camp != null:
		for r in _camp.get_rooms():
			var st := RaidCommander.room_state(r.room_id, cleared_rooms, _rooms_in_progress, clearing)
			var tm := ""
			if clearing.has(r.room_id):
				tm = str(clearing[r.room_id])
			elif owner_name.has(r.room_id):
				tm = str(owner_name[r.room_id])
			rooms[r.room_id] = {"state": st, "team": tm}
	var team_target := {}
	for ft in _team_room:
		var rv = _team_room[ft]
		if is_instance_valid(ft) and rv != null and is_instance_valid(rv):
			team_target[(ft as FireteamLeader).name] = (rv as RoomVolume).room_id
	var threats: Array[Vector3] = []
	for b in _alive_swat():
		if not b.has_intel():
			continue
		var tp := b.get_threat_pos()
		var dup := false
		for q in threats:
			if q.distance_to(tp) < 4.0:
				dup = true
				break
		if not dup:
			threats.append(tp)
	# BREACH: which team is the assault / support element, the gate side and the gate drill step
	var team_role := {}
	var gate_side := ""
	var gate_step := ""
	if phase == Phase.BREACH:
		var roles := _assault_support()
		if roles[0] != null:
			team_role[(roles[0] as FireteamLeader).name] = "ASSAULT"
		if roles.size() > 1 and roles[1] != null:
			team_role[(roles[1] as FireteamLeader).name] = "SUPPORT"
		if _camp != null and _breach_gate_idx >= 0 and _breach_gate_idx < _camp.get_gates().size():
			gate_side = str(_camp.get_gates()[_breach_gate_idx].get("side", ""))
		if _gate_drill != null:
			gate_step = str(Drills.GateAssaultDrill.Phase.keys()[_gate_drill.phase])
	return {
		"team_role": team_role, "gate_side": gate_side, "gate_step": gate_step,
		"phase": get_phase_name(), "phase_time": _phase_time, "time": _time,
		"approach": str(current_plan.get("approach_kind", "stealth")), "alert": _current_alert(),
		"breach_gate": _breach_gate_idx, "rally": _rally_pos,
		"rooms": rooms, "team_target": team_target, "known_threats": threats, "teams": teams,
	}
