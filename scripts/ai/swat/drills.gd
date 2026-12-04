class_name Drills
extends RefCounted
## Phase 4 CQB & tactical drills:
## - StackBreachDrill: Approach -> Stack -> Breach/Flash -> Enter (claim distinct sectors) -> Clear -> Done
## - PeelBack check for overwhelmed fireteams

class StackBreachDrill:
	extends RefCounted

	enum Phase { APPROACH, STACK, BREACH_FLASH, ENTER, CLEAR, DONE }
	enum EntryTool { NONE, FLASH, FRAG }

	const STACK_WAIT_MAX := 3.5
	const BREACH_WAIT := 1.05
	const OPEN_WAIT := 0.35
	const CLEAR_TIMEOUT := 10.0
	const APPROACH_SPEED := 1.2 # >1: sprint even in contact (squad_bot MOVE_TO rule)
	const SCREEN_MIN_DIST := 8.0
	const SCREEN_MAX_SMOKES := 2
	const SCREEN_SETTLE := 1.1 # fuse 0.85 + cloud bloom
	const APPROACH_MAX_SMOKES := 3 # total per drill (screen + re-smoke)
	const RESMOKE_CD := 3.0
	const RESMOKE_FIRE_WINDOW := 1.5
	const SMOKE_PUSH := 3.0
	const THREAT_DEDUPE := 6.0
	const FRAG_MIN_OCCUPANTS := 2
	## IntelMap heat: each bot with intel adds 1.2/s into the enemy cell, decay 4 %/s (steady state ~30 per bot).
	## 4.0 ~ one bot holding intel on the room for ~3 s; the plan's 1.5 (~1.2 s) would trigger on a glimpse.
	const FRAG_HEAT := 4.0
	const FRAG_ENTRY_WAIT := 1.4 # frag in, wait for the blast, then enter

	var room: RoomVolume = null
	var door: Door = null
	var door_b: Door = null
	var phase: Phase = Phase.APPROACH
	var phase_time := 0.0
	var _entry_outside := Vector3.ZERO
	var _entry_inside := Vector3.ZERO
	var _entry_normal := Vector3.FORWARD
	var _entry_outside_b := Vector3.ZERO
	var _entry_normal_b := Vector3.FORWARD
	var _nav_map := RID()
	var _proj_parent: Node = null
	var _bm: Node = null
	var _vfx_parent: Node = null
	var _coord: SquadCoordinator = null
	var _breached_or_opened := false
	var _flashed := false
	var _sectors: Array[Vector3] = []
	var approach_timeout := 14.0
	var _approach_smoked := false
	## Commander sets these: combat = camp alerted; intel = shared heat map; metrics = commander metrics dict (drill adds counters).
	var combat := false
	var intel: IntelMap = null
	var metrics: Dictionary = {}
	var log_cb := Callable()
	var approach_smokes := 0
	var _screen_t := -1.0
	var _resmoke_cd := 0.0
	var entry_tool: EntryTool = EntryTool.NONE
	var _tool_chosen := false
	var _fragged := false
	var _frag_wait := 0.0
	var _approach_logged := false # measurement only (approach_* metrics)

	# --- Rear guard (P9.15): one member peels off to a cover near the outer door and watches the courtyard. ---
	const RG_MIN_TEAM := 3
	const RG_FACE_INTERVAL := 0.5
	const RG_BACK := 4.0
	## Commander sets these: rear_guard_r (SwatDoctrine gene, 0 = off), the camp's cover points and rooms.
	var rear_guard_r := 0.0
	## Commander sets these from SwatDoctrine (P9.18); defaults are the old constants.
	var screen_min_dist := SCREEN_MIN_DIST
	var resmoke_cd_max := RESMOKE_CD
	var cover_points: Array = []
	var rooms: Array = []
	var rear_guard: SquadBot = null
	var _rg_picked := false
	var _rg_cover: CoverPoint = null
	var _rg_face_t := 0.0
	var _rg_home := Vector3.ZERO


	func setup(
		p_room: RoomVolume,
		p_door: Door,
		nav_map: RID,
		proj_parent: Node,
		bm: Node,
		vfx_parent: Node,
		coord: SquadCoordinator,
		team_pos: Vector3,
		all_doors: Array[Door] = []
	) -> void:
		room = p_room
		door = p_door
		door_b = null
		for d in all_doors:
			if d != null and is_instance_valid(d) and d != door:
				door_b = d
				break
		_nav_map = nav_map
		_proj_parent = proj_parent
		_bm = bm
		_vfx_parent = vfx_parent
		_coord = coord
		phase = Phase.APPROACH
		phase_time = 0.0
		_breached_or_opened = false
		_flashed = false

		var room_center := room.bounds.get_center()
		room_center.y = 0.0
		if door != null and is_instance_valid(door):
			var d_pos := door.door_pos
			d_pos.y = 0.0
			# Pick the side of door_normal that is OUTSIDE the room
			var p_plus := d_pos + door.door_normal * 1.35
			var p_minus := d_pos - door.door_normal * 1.35
			if room.contains_point(Vector3(p_plus.x, 1.0, p_plus.z)) and not room.contains_point(Vector3(p_minus.x, 1.0, p_minus.z)):
				_entry_outside = p_minus
				_entry_inside = p_plus
				_entry_normal = -door.door_normal
			else:
				_entry_outside = p_plus
				_entry_inside = p_minus
				_entry_normal = door.door_normal
		elif not room.entry_points.is_empty():
			var best_pt := room.entry_points[0]
			var best_d := INF
			for ep in room.entry_points:
				if not room.contains_point(Vector3(ep.x, 1.0, ep.z)):
					var d := team_pos.distance_to(ep)
					if d < best_d:
						best_d = d
						best_pt = ep
			_entry_outside = Vector3(best_pt.x, 0.0, best_pt.z)
			_entry_normal = (_entry_outside - room_center).normalized()
			if _entry_normal.length_squared() < 0.01:
				_entry_normal = Vector3.FORWARD
			_entry_inside = room_center
		else:
			_entry_outside = room_center + Vector3(0.0, 0.0, 3.0)
			_entry_inside = room_center
			_entry_normal = Vector3.BACK

		_sectors = _compute_room_sectors(room.bounds)
		approach_timeout = maxf(14.0, Vector2(team_pos.x - _entry_outside.x, team_pos.z - _entry_outside.z).length() / 2.2 + 6.0)
		_approach_smoked = false
		approach_smokes = 0
		_screen_t = -1.0
		_resmoke_cd = 0.0
		entry_tool = EntryTool.NONE
		_tool_chosen = false
		_fragged = false
		_frag_wait = 0.0
		_approach_logged = false
		if door_b != null:
			var db_pos := door_b.door_pos
			db_pos.y = 0.0
			var pb_plus := db_pos + door_b.door_normal * 1.35
			var pb_minus := db_pos - door_b.door_normal * 1.35
			if room.contains_point(Vector3(pb_plus.x, 1.0, pb_plus.z)) and not room.contains_point(Vector3(pb_minus.x, 1.0, pb_minus.z)):
				_entry_outside_b = pb_minus
				_entry_normal_b = -door_b.door_normal
			else:
				_entry_outside_b = pb_plus
				_entry_normal_b = door_b.door_normal


	func _compute_room_sectors(bb: AABB) -> Array[Vector3]:
		var inset := 1.15
		var x0 := bb.position.x + inset
		var x1 := bb.position.x + bb.size.x - inset
		var z0 := bb.position.z + inset
		var z1 := bb.position.z + bb.size.z - inset
		if x1 < x0:
			var mx := bb.get_center().x
			x0 = mx
			x1 = mx
		if z1 < z0:
			var mz := bb.get_center().z
			z0 = mz
			z1 = mz
		var pts: Array[Vector3] = [
			Vector3(x0, 0.0, z0),
			Vector3(x1, 0.0, z0),
			Vector3(x1, 0.0, z1),
			Vector3(x0, 0.0, z1),
		]
		# Order sectors so bots fan out (button-hook / cross) from entry
		pts.sort_custom(func(a: Vector3, b: Vector3) -> bool:
			return a.distance_to(_entry_inside) < b.distance_to(_entry_inside)
		)
		return pts


	## Measurement only: APPROACH count, centroid-to-entry distance at drill start, and time spent in APPROACH.
	func _measure_approach(delta: float, members: Array[SquadBot]) -> void:
		if metrics.is_empty():
			return
		if not _approach_logged:
			_approach_logged = true
			var c := Vector3.ZERO
			for m in members:
				c += m.global_position
			c /= float(members.size())
			metrics["approach_count"] = int(metrics.get("approach_count", 0)) + 1
			metrics["approach_dist_sum"] = float(metrics.get("approach_dist_sum", 0.0)) + Vector2(c.x - _entry_outside.x, c.z - _entry_outside.z).length()
		metrics["approach_time_sum"] = float(metrics.get("approach_time_sum", 0.0)) + delta


	func _snap(p: Vector3) -> Vector3:
		if _nav_map.is_valid():
			return NavigationServer3D.map_get_closest_point(_nav_map, p)
		return p


	func tick(delta: float, all_members: Array[SquadBot], enemy_bots: Array) -> void:
		if phase == Phase.DONE or all_members.is_empty():
			phase = Phase.DONE
			release_rear_guard()
			return
		phase_time += delta
		var center := room.bounds.get_center()
		center.y = 0.0
		# `members` = the team without the rear guard while one is active (identical to all_members otherwise).
		var members: Array[SquadBot] = _rear_guard_step(delta, all_members)

		var dual := door_b != null and is_instance_valid(door_b) and members.size() >= 3
		match phase:
			Phase.APPROACH:
				_measure_approach(delta, members)
				if not _approach_smoked:
					_approach_smoked = true
					if _screen_cover(members) > 0:
						_screen_t = SCREEN_SETTLE
						approach_timeout += SCREEN_SETTLE
				if _screen_t > 0.0:
					_screen_t -= delta
					for m_h in members:
						m_h.set_task(SquadBot.TaskKind.HOLD, m_h.global_position, m_h.get_current_cover(), center, 0.0)
					return
				_try_resmoke(delta, members)
				if dual:
					var split := members.size() / 2
					var sa := Formation.get_slots(Formation.Type.FILE, _snap(_entry_outside), -_entry_normal, split, 1.6)
					var sb := Formation.get_slots(Formation.Type.FILE, _snap(_entry_outside_b), -_entry_normal_b, members.size() - split, 1.6)
					for i in split:
						members[i].set_task(SquadBot.TaskKind.MOVE_TO, _snap(sa[i]), null, center, APPROACH_SPEED)
					for j in range(split, members.size()):
						members[j].set_task(SquadBot.TaskKind.MOVE_TO, _snap(sb[j - split]), null, center, APPROACH_SPEED)
				else:
					var slots := Formation.get_slots(Formation.Type.FILE, _snap(_entry_outside), -_entry_normal, members.size(), 1.8)
					for i in members.size():
						members[i].set_task(SquadBot.TaskKind.MOVE_TO, _snap(slots[i]), null, center, APPROACH_SPEED)
				if members[0].global_position.distance_to(_entry_outside) <= 4.0 or phase_time >= approach_timeout:
					phase = Phase.STACK
					phase_time = 0.0

			Phase.STACK:
				_try_resmoke(delta, members)
				var all_close := true
				if dual:
					var split := members.size() / 2
					var sa := Formation.get_slots(Formation.Type.STACK_LEFT, _snap(_entry_outside), -_entry_normal, split, 1.5)
					var sb := Formation.get_slots(Formation.Type.STACK_RIGHT, _snap(_entry_outside_b), -_entry_normal_b, members.size() - split, 1.5)
					for i in split:
						var sp := _snap(sa[i])
						members[i].set_task(SquadBot.TaskKind.MOVE_TO, sp, null, center, 0.85)
						if members[i].global_position.distance_to(sp) > 2.0:
							all_close = false
					for j in range(split, members.size()):
						var sp2 := _snap(sb[j - split])
						members[j].set_task(SquadBot.TaskKind.MOVE_TO, sp2, null, center, 0.85)
						if members[j].global_position.distance_to(sp2) > 2.0:
							all_close = false
				else:
					var stack_slots := Formation.get_slots(Formation.Type.STACK_LEFT, _snap(_entry_outside), -_entry_normal, members.size(), 1.6)
					for i in members.size():
						var sp := _snap(stack_slots[i])
						members[i].set_task(SquadBot.TaskKind.MOVE_TO, sp, null, center, 0.85)
						if members[i].global_position.distance_to(sp) > 2.0:
							all_close = false
				if all_close or phase_time >= STACK_WAIT_MAX:
					phase = Phase.BREACH_FLASH
					phase_time = 0.0

			Phase.BREACH_FLASH:
				for i in members.size():
					members[i].set_task(SquadBot.TaskKind.HOLD, members[i].global_position, null, center, 0.0)
				if not _breached_or_opened:
					_breached_or_opened = true
					for d_cur in [door, door_b]:
						if d_cur != null and is_instance_valid(d_cur) and d_cur.is_closed():
							var breacher := _find_role(members, SquadBot.Role.BREACHER)
							if breacher != null and breacher.breach_charges_left > 0 and _proj_parent != null:
								SwatSkills.execute(SwatSkills.SkillId.BREACH_CHARGE, {
									"bot": breacher,
									"door": d_cur,
									"target_pos": d_cur.door_pos,
									"projectile_parent": _proj_parent,
									"battle_manager": _bm,
									"vfx_parent": _vfx_parent,
								})
							else:
								d_cur.open()
				if not _tool_chosen:
					_tool_chosen = true
					_choose_and_throw(members, enemy_bots, center)
				var wait_t := BREACH_WAIT if (door != null and door.is_closed()) else OPEN_WAIT
				if phase_time >= wait_t:
					for d_cur in [door, door_b]:
						if d_cur != null and is_instance_valid(d_cur) and d_cur.is_closed():
							d_cur.open()
					if entry_tool == EntryTool.FRAG and not _fragged:
						_fragged = true
						if _throw_room_frag(members, center):
							_frag_wait = FRAG_ENTRY_WAIT
							_count("entry_frag")
							_log_entry("frag thrown")
						else:
							# frag_plan unsafe / out of range: fall back to a flash (never both)
							entry_tool = EntryTool.FLASH
							if _throw_room_flash(members, center):
								_count("entry_flash")
							else:
								entry_tool = EntryTool.NONE
								_count("entry_none")
							_log_entry("frag failed, fallback")
					if _frag_wait > 0.0:
						_frag_wait -= delta
					else:
						phase = Phase.ENTER
						phase_time = 0.0

			Phase.ENTER:
				for i in members.size():
					var bot := members[i]
					var sec_idx := i % _sectors.size()
					if _coord != null:
						var claimed := _coord.claim_sector(bot, room.room_id, sec_idx, _sectors.size())
						if claimed >= 0:
							sec_idx = claimed
					var sec_pos := _snap(_sectors[sec_idx])
					bot.set_task(SquadBot.TaskKind.MOVE_TO, sec_pos, null, center, 1.0)
				if phase_time >= 1.8:
					phase = Phase.CLEAR
					phase_time = 0.0

			Phase.CLEAR:
				for i in members.size():
					var bot := members[i]
					var sec_idx := i % _sectors.size()
					if _coord != null:
						var claimed := _coord.get_sector_claim(bot, room.room_id)
						if claimed >= 0:
							sec_idx = claimed
					var sec_pos := _snap(_sectors[sec_idx])
					bot.set_task(SquadBot.TaskKind.HOLD, sec_pos, null, center, 0.9)

				var enemies_in_room := 0
				for e in enemy_bots:
					if is_instance_valid(e) and e.has_method("is_alive") and e.is_alive() and not bool(e.get("surrendered")):
						var ep: Vector3 = (e as Node3D).global_position
						if room.contains_point(Vector3(ep.x, 1.0, ep.z)):
							enemies_in_room += 1
				if (enemies_in_room == 0 and phase_time >= 1.2) or phase_time >= CLEAR_TIMEOUT:
					phase = Phase.DONE
					if _coord != null:
						_coord.release_room_claims(room.room_id)


	## Index of the member farthest from the door (rear of the file); the flasher is skipped unless it is the only choice.
	## dists = flat distance of each member to the outer door point; flasher_idx = index of the flasher or -1. -1 when empty.
	static func pick_rear_guard(dists: Array, flasher_idx: int) -> int:
		var best := -1
		var best_d := -INF
		for i in dists.size():
			if i == flasher_idx:
				continue
			if float(dists[i]) > best_d:
				best_d = float(dists[i])
				best = i
		if best < 0 and flasher_idx >= 0 and flasher_idx < dists.size():
			return flasher_idx
		return best


	func _rg_phase_ok() -> bool:
		return phase == Phase.APPROACH or phase == Phase.STACK or phase == Phase.BREACH_FLASH


	## Drop the rear guard (public: FireteamLeader calls it when it abandons the drill).
	func release_rear_guard() -> void:
		var raw: Variant = rear_guard
		if raw != null and is_instance_valid(raw):
			(raw as SquadBot).rear_guard_active = false
		rear_guard = null


	## Picks / maintains the rear guard and returns the members the phase logic should use (guard excluded while active).
	func _rear_guard_step(delta: float, all: Array[SquadBot]) -> Array[SquadBot]:
		if not _rg_picked and phase == Phase.APPROACH:
			_rg_picked = true
			if rear_guard_r > 0.0 and combat and all.size() >= RG_MIN_TEAM:
				_rg_pick(all)
		var raw: Variant = rear_guard
		if raw == null:
			return all
		if not is_instance_valid(raw) or not (raw as SquadBot).is_alive() or not _rg_phase_ok():
			release_rear_guard()
			return all
		var guard := raw as SquadBot
		var team: Array[SquadBot] = []
		for m in all:
			if m != guard:
				team.append(m)
		if team.size() < 2:
			release_rear_guard()
			return all
		_rg_face_t -= delta
		if _rg_face_t <= 0.0:
			_rg_face_t = RG_FACE_INTERVAL
			_rg_hold(guard, all)
		return team


	func _rg_pick(all: Array[SquadBot]) -> void:
		var c := Vector3.ZERO
		for m in all:
			c += m.global_position
		c /= float(all.size())
		_rg_home = c
		var dists: Array = []
		for m in all:
			dists.append(Vector2(m.global_position.x - _entry_outside.x, m.global_position.z - _entry_outside.z).length())
		var flasher := _find_flasher(all)
		var idx := pick_rear_guard(dists, all.find(flasher) if flasher != null else -1)
		if idx < 0:
			return
		rear_guard = all[idx]
		rear_guard.rear_guard_active = true
		_count("rear_guard_count")
		_rg_cover = _rg_choose_cover(rear_guard, all)
		_rg_face_t = 0.0
		if log_cb.is_valid():
			log_cb.call("%s REAR GUARD %s" % [room.room_id, rear_guard.bot_name])


	## Nearest known threat (to `from`) that is not inside the target room; has=false when there is none.
	func _rg_threat(all: Array[SquadBot], from: Vector3) -> Dictionary:
		var best := INF
		var out := {"has": false, "pos": Vector3.ZERO}
		for t in known_threats(all):
			if _in_room_2d(t):
				continue
			var d := Vector2(t.x - from.x, t.z - from.z).length()
			if d < best:
				best = d
				out = {"has": true, "pos": t}
		return out


	func _rg_choose_cover(guard: SquadBot, all: Array[SquadBot]) -> CoverPoint:
		var th := _rg_threat(all, guard.global_position)
		var has_threat: bool = th["has"]
		var threat: Vector3 = th["pos"]
		var cands: Array = []
		var cps: Array[CoverPoint] = []
		for raw in cover_points:
			var cp := raw as CoverPoint
			if cp == null or not is_instance_valid(cp) or not cp.is_available(guard):
				continue
			var cpp := cp.global_position
			if Vector2(cpp.x - _entry_outside.x, cpp.z - _entry_outside.z).length() > rear_guard_r:
				continue
			var in_room := false
			for r in rooms:
				if (r as RoomVolume).contains_point(cpp):
					in_room = true
					break
			if in_room:
				continue
			cands.append({"pos": cpp, "protects": has_threat and cp.protects_from(threat)})
			cps.append(cp)
		var i := Drills.pick_hold_cover(_entry_outside, cands, rear_guard_r, 6.0 if has_threat else 0.0)
		return cps[i] if i >= 0 else null


	func _rg_hold(guard: SquadBot, all: Array[SquadBot]) -> void:
		if _rg_cover != null:
			var craw: Variant = _rg_cover
			if not is_instance_valid(craw) or not (craw as CoverPoint).is_available(guard):
				_rg_cover = _rg_choose_cover(guard, all)
		var cover: CoverPoint = _rg_cover
		if cover != null and not is_instance_valid(cover):
			cover = null
		var pos := cover.global_position if cover != null else _snap(_entry_outside + _entry_normal * RG_BACK)
		var th := _rg_threat(all, guard.global_position)
		# direction, like RaidCommander._secure_assign (task_face is added to the bot position)
		var face: Vector3
		if bool(th["has"]):
			var tp: Vector3 = th["pos"]
			face = Vector3(tp.x - guard.global_position.x, 0.0, tp.z - guard.global_position.z).normalized()
		else:
			face = Vector3(_rg_home.x - _entry_outside.x, 0.0, _rg_home.z - _entry_outside.z).normalized()
		guard.set_task(SquadBot.TaskKind.HOLD, pos, cover, face, 1.0)


	## Frag into the room centre by the member with a frag closest to the entry (SwatSkills checks range and friendly exposure).
	func _throw_room_frag(members: Array[SquadBot], center: Vector3) -> bool:
		if _proj_parent == null:
			return false
		var cands: Array[SquadBot] = []
		for m in members:
			if m.frags_left > 0:
				cands.append(m)
		cands.sort_custom(func(a: SquadBot, b: SquadBot) -> bool:
			return a.global_position.distance_to(_entry_outside) < b.global_position.distance_to(_entry_outside))
		for m in cands:
			if SwatSkills.execute(SwatSkills.SkillId.FRAG, {
				"bot": m,
				"target_pos": center,
				"projectile_parent": _proj_parent,
				"battle_manager": _bm,
				"vfx_parent": _vfx_parent,
			}):
				return true
		return false


	func _count(key: String, n := 1) -> void:
		if metrics != null:
			metrics[key] = int(metrics.get(key, 0)) + n


	func _log_entry(extra := "") -> void:
		if not log_cb.is_valid() or room == null:
			return
		var center := room.bounds.get_center()
		var heat := intel.sample(center) if intel != null else 0.0
		log_cb.call("%s entry -> %s: %s (heat=%.1f)" % [room.room_id, EntryTool.keys()[entry_tool], extra, heat])


	## Threat positions the team knows about (own intel, not ground truth), de-duplicated in 2D.
	static func known_threats(members: Array[SquadBot]) -> Array[Vector3]:
		var out: Array[Vector3] = []
		for m in members:
			if m == null or not is_instance_valid(m) or not m.has_intel():
				continue
			var t := m.get_threat_pos()
			var dup := false
			for o in out:
				if Vector2(o.x - t.x, o.z - t.z).length() < THREAT_DEDUPE:
					dup = true
					break
			if not dup:
				out.append(t)
		return out


	## Smoke point: closest point to `threat` on segment from->to (2D, y=0), pushed `push` m toward the threat.
	static func screen_point(from: Vector3, to: Vector3, threat: Vector3, push := SMOKE_PUSH) -> Vector3:
		var a := Vector2(from.x, from.z)
		var b := Vector2(to.x, to.z)
		var t := Vector2(threat.x, threat.z)
		var ab := b - a
		var l2 := ab.length_squared()
		var k := 0.0
		if l2 > 0.0001:
			k = clampf((t - a).dot(ab) / l2, 0.0, 1.0)
		var p := a + ab * k
		var dir := t - p
		if dir.length_squared() > 0.0001:
			p += dir.normalized() * minf(push, dir.length())
		return Vector3(p.x, 0.0, p.y)


	## Throw one smoke at `pos` from the member with a smoke closest to it (not in `used`). Returns true on success.
	func _throw_smoke_at(members: Array[SquadBot], pos: Vector3, used: Array[SquadBot]) -> bool:
		if _proj_parent == null:
			return false
		var cands: Array[SquadBot] = []
		for m in members:
			if m.smokes_left > 0 and not used.has(m):
				cands.append(m)
		cands.sort_custom(func(a: SquadBot, b: SquadBot) -> bool:
			return a.global_position.distance_to(pos) < b.global_position.distance_to(pos))
		for m in cands:
			if SwatSkills.execute(SwatSkills.SkillId.SMOKE, {
				"bot": m,
				"target_pos": pos,
				"projectile_parent": _proj_parent,
				"battle_manager": _bm,
				"vfx_parent": _vfx_parent,
			}):
				used.append(m)
				approach_smokes += 1
				_count("room_smokes")
				return true
		return false


	## SCREEN step: smoke between the team's path to the door and known threats. Returns the number thrown.
	func _screen_cover(members: Array[SquadBot]) -> int:
		if not combat or _proj_parent == null or members.is_empty():
			return 0
		var c := Vector3.ZERO
		for m in members:
			c += m.global_position
		c /= float(members.size())
		if Vector2(c.x - _entry_outside.x, c.z - _entry_outside.z).length() < screen_min_dist:
			return 0
		var threats := known_threats(members)
		var thrown := 0
		var used: Array[SquadBot] = []
		for t in threats:
			if thrown >= SCREEN_MAX_SMOKES or approach_smokes >= APPROACH_MAX_SMOKES:
				break
			var sp := screen_point(c, _entry_outside, t)
			if _throw_smoke_at(members, sp, used):
				thrown += 1
				if log_cb.is_valid():
					log_cb.call("%s SCREEN smoke at (%.0f, %.0f) vs threat (%.0f, %.0f)" % [room.room_id, sp.x, sp.z, t.x, t.z])
		return thrown


	## Re-smoke when a member with intel takes fire and the line to the threat is not already blocked.
	func _try_resmoke(delta: float, members: Array[SquadBot]) -> void:
		_resmoke_cd -= delta
		if _resmoke_cd > 0.0 or approach_smokes >= APPROACH_MAX_SMOKES or _proj_parent == null:
			return
		for m in members:
			if not m.has_intel() or not m.took_fire_recently(RESMOKE_FIRE_WINDOW):
				continue
			var threat := m.get_threat_pos()
			var eye := Vector3(0.0, 1.4, 0.0)
			if SmokeGrenade.blocks_segment(m.global_position + eye, threat + eye):
				continue
			var sp := screen_point(m.global_position, _entry_outside, threat)
			_resmoke_cd = resmoke_cd_max
			var used: Array[SquadBot] = []
			if _throw_smoke_at(members, sp, used) and log_cb.is_valid():
				log_cb.call("%s RESMOKE (under fire) at (%.0f, %.0f)" % [room.room_id, sp.x, sp.z])
			return


	func _in_room_2d(p: Vector3) -> bool:
		var bb := room.bounds
		return p.x >= bb.position.x - 1.0 and p.x <= bb.position.x + bb.size.x + 1.0 \
			and p.z >= bb.position.z - 1.0 and p.z <= bb.position.z + bb.size.z + 1.0


	## Live, not-surrendered enemies in the room that the team knows about (own intel or direct LOS).
	func estimate_occupants(members: Array[SquadBot], enemy_bots: Array) -> int:
		# Only what the team actually knows: enemies in the room a member can see, or distinct last-known threat
		# positions inside the room (one per 2 m) — never a count of every enemy standing in the room.
		var seen := 0
		for e in enemy_bots:
			if not is_instance_valid(e) or not e.has_method("is_alive") or not e.is_alive() or bool(e.get("surrendered")):
				continue
			var ep: Vector3 = (e as Node3D).global_position
			if not room.contains_point(Vector3(ep.x, 1.0, ep.z)):
				continue
			for m in members:
				if m.global_position.distance_to(ep) < 25.0 and m._point_has_los_to(m.global_position + Vector3(0.0, 1.5, 0.0), ep + Vector3(0.0, 1.2, 0.0)):
					seen += 1
					break
		var reported: Array[Vector3] = []
		for m in members:
			if not m.has_intel() or not _in_room_2d(m.get_threat_pos()):
				continue
			var tp := m.get_threat_pos()
			var dup := false
			for r in reported:
				if Vector2(r.x - tp.x, r.z - tp.z).length() < 2.0:
					dup = true
					break
			if not dup:
				reported.append(tp)
		return maxi(seen, reported.size())


	func room_has_surrendered(enemy_bots: Array) -> bool:
		for e in enemy_bots:
			if not is_instance_valid(e) or not e.has_method("is_alive") or not e.is_alive():
				continue
			if bool(e.get("surrendered")): # routing enemies are still armed: they do not rule out a frag
				var ep: Vector3 = (e as Node3D).global_position
				if room.contains_point(Vector3(ep.x, 1.0, ep.z)):
					return true
		return false


	static func choose_entry_tool(occupants: int, heat: float, combat_on: bool, has_frag: bool, has_flash: bool, soft_targets: bool) -> EntryTool:
		if soft_targets:
			return EntryTool.FLASH if has_flash else EntryTool.NONE
		if combat_on and has_frag and (occupants >= FRAG_MIN_OCCUPANTS or heat >= FRAG_HEAT):
			return EntryTool.FRAG
		if has_flash:
			return EntryTool.FLASH
		if has_frag and combat_on and occupants >= 1:
			return EntryTool.FRAG
		return EntryTool.NONE


	func _choose_and_throw(members: Array[SquadBot], enemy_bots: Array, center: Vector3) -> void:
		var has_frag := false
		var has_flash := false
		for m in members:
			if m.frags_left > 0:
				has_frag = true
			if m.flashbangs_left > 0:
				has_flash = true
		var occ := estimate_occupants(members, enemy_bots)
		var heat := intel.sample(center) if intel != null else 0.0
		entry_tool = choose_entry_tool(occ, heat, combat, has_frag, has_flash, room_has_surrendered(enemy_bots))
		match entry_tool:
			EntryTool.FLASH:
				if _throw_room_flash(members, center):
					_count("entry_flash")
				else:
					entry_tool = EntryTool.NONE
					_count("entry_none")
			EntryTool.NONE:
				_count("entry_none")
		if log_cb.is_valid():
			log_cb.call("%s entry %s: occ=%d heat=%.1f combat=%s" % [room.room_id, EntryTool.keys()[entry_tool], occ, heat, str(combat)])


	func _throw_room_flash(members: Array[SquadBot], center: Vector3) -> bool:
		if _proj_parent == null:
			return false
		var flasher := _find_flasher(members)
		if flasher == null:
			return false
		_flashed = true
		return SwatSkills.execute(SwatSkills.SkillId.FLASHBANG, {
			"bot": flasher,
			"target_pos": center,
			"projectile_parent": _proj_parent,
			"battle_manager": _bm,
			"vfx_parent": _vfx_parent,
		})


	static func _find_role(members: Array[SquadBot], r: int) -> SquadBot:
		for m in members:
			if m.role == r:
				return m
		return members[0] if not members.is_empty() else null


	static func _find_flasher(members: Array[SquadBot]) -> SquadBot:
		for m in members:
			if m.flashbangs_left > 0:
				return m
		return null


## Gate assault (commander BREACH phase): support element sets a cross-fire on the gate, smoke screens the gate mouth,
## the assault element rushes to a foothold inside the fence while the support overwatches, then the support follows.
## Tasks are handed out directly; the owning FireteamLeaders are in Mode.DRILL (external control) while this runs.
## All timings are [Unverified] starting values.
class GateAssaultDrill:
	extends RefCounted

	enum Phase { SET_SUPPORT, ELEV_SUPPRESS, SMOKE, RUSH, FOOTHOLD, DONE, FAILED }

	const STAGE_OUT := 8.0 # assault staging point: this far outside the gate
	const SUPPORT_OUT := 11.0 # support spots: this far outside ...
	const SUPPORT_SIDE := 7.0 # ... and this far to each side of the gate axis
	const SET_TIMEOUT := 9.0
	const SMOKE_WAIT := 1.6
	const RUSH_TIMEOUT := 14.0
	const RUSH_SPEED := 1.25
	const FOOTHOLD_HOLD := 3.0
	const FOOTHOLD_MIN_IN := 2.5 # a foothold is at least this far inside the gate line
	const FOOTHOLD_MAX_IN := 14.0
	const COVER_SNAP := 5.0
	const ELEV_QUIET := 3.0 # no elevated threat for this long ends ELEV_SUPPRESS
	const ELEV_SEEN_WINDOW := 6.0 # an elevated enemy counts as a threat this long after it was last seen
	const ELEV_MAX_RANGE := 70.0 # only elevated enemies within this flat range of the gate count

	## Max seconds in ELEV_SUPPRESS (commander sets it from doctrine.elev_suppress_time); 0 = phase disabled.
	var elev_hold_max := 0.0
	var elev_hold_time := 0.0 # total seconds spent in ELEV_SUPPRESS
	var elev_holds := 0
	var elev_hold_exit := "" # "quiet" | "timeout"
	var elev_threat_count := 0 # threats when ELEV_SUPPRESS started
	var _elev_seen := {} # enemy bot -> total_time it was last seen by a drill member
	var _elev_quiet_t := 0.0

	var phase: Phase = Phase.SET_SUPPORT
	var phase_time := 0.0
	var total_time := 0.0
	var gate_pos := Vector3.ZERO
	var inward := Vector3.FORWARD
	var along := Vector3.RIGHT
	var assault: Array[SquadBot] = []
	var support: Array[SquadBot] = []
	var fail_reason := ""
	var smokes_thrown := 0
	var losses := 0
	var _start_alive := 0
	var _nav_map := RID()
	var _covers: Array = []
	var _camp_rect := Rect2()
	var _proj_parent: Node = null
	var _bm: Node = null
	var _vfx_parent: Node = null
	var _foothold: Array = [] # [{pos, cover}] one per assault member
	var _support_spots: Array = []
	var _smoked := false


	func setup(gate: Dictionary, p_assault: Array[SquadBot], p_support: Array[SquadBot], camp: EnemyCamp, nav_map: RID, proj_parent: Node, bm: Node, vfx_parent: Node) -> void:
		gate_pos = gate.get("pos", Vector3.ZERO)
		gate_pos.y = 0.0
		inward = gate.get("inward", Vector3.FORWARD)
		along = gate.get("along", Vector3.RIGHT)
		assault = p_assault.duplicate()
		support = p_support.duplicate()
		_nav_map = nav_map
		_proj_parent = proj_parent
		_bm = bm
		_vfx_parent = vfx_parent
		if camp != null:
			_covers = camp.get_cover_points()
			var bb := camp.get_camp_bounds()
			_camp_rect = Rect2(bb.position.x, bb.position.z, bb.size.x, bb.size.z)
		_start_alive = _alive(assault).size() + _alive(support).size()
		phase = Phase.SET_SUPPORT
		phase_time = 0.0
		total_time = 0.0
		_smoked = false
		_support_spots.clear()
		for i in support.size():
			var side := -1.0 if i % 2 == 0 else 1.0
			var rank := float(i / 2)
			var p := gate_pos - inward * (SUPPORT_OUT + rank * 2.0) + along * side * SUPPORT_SIDE
			_support_spots.append(_cover_near(_snap(p), null))
		_foothold = _pick_footholds(assault.size())


	func is_finished() -> bool:
		return phase == Phase.DONE or phase == Phase.FAILED


	func staging_pos() -> Vector3:
		return _snap(gate_pos - inward * STAGE_OUT)


	func tick(delta: float) -> void:
		if is_finished():
			return
		phase_time += delta
		total_time += delta
		var a_alive := _alive(assault)
		var s_alive := _alive(support)
		losses = _start_alive - a_alive.size() - s_alive.size()
		_update_elev_seen(a_alive, s_alive)
		if a_alive.is_empty():
			if s_alive.size() >= 2:
				# the support becomes the assault element
				var half := (s_alive.size() + 1) / 2
				assault.clear()
				support.clear()
				for i in s_alive.size():
					if i < half:
						assault.append(s_alive[i])
					else:
						support.append(s_alive[i])
				_foothold = _pick_footholds(assault.size())
				_support_spots.clear()
				return
			_fail("assault element lost")
			return
		var face_in := inward
		match phase:
			Phase.SET_SUPPORT:
				_task_support(s_alive, face_in)
				var stage := staging_pos()
				for i in a_alive.size():
					var off := along * (float(i) - float(a_alive.size() - 1) * 0.5) * 1.6
					var spot: Dictionary = _cover_near(_snap(stage + off), null)
					var b := a_alive[i]
					b.set_task(SquadBot.TaskKind.BOUND, spot["pos"], spot["cover"], face_in, 1.0)
				var ready := _all_near(a_alive, stage, 6.0) and _support_ready(s_alive)
				if ready or phase_time >= SET_TIMEOUT:
					if elev_hold_max > 0.0 and not elev_threats(_elev_seen, total_time, ELEV_SEEN_WINDOW).is_empty():
						elev_holds += 1
						_elev_quiet_t = 0.0
						elev_threat_count = elev_threats(_elev_seen, total_time, ELEV_SEEN_WINDOW).size()
						_set_phase(Phase.ELEV_SUPPRESS)
					else:
						_set_phase(Phase.SMOKE)
			Phase.ELEV_SUPPRESS:
				var threats := elev_threats(_elev_seen, total_time, ELEV_SEEN_WINDOW)
				var stage := staging_pos()
				var face_pt := Vector3.ZERO
				var near_d := INF
				for t in threats:
					var tp: Vector3 = (t as Node3D).global_position
					var d := _flat(tp, stage)
					if d < near_d:
						near_d = d
						face_pt = tp
				_task_support(s_alive, face_in, face_pt)
				for i in a_alive.size():
					var off := along * (float(i) - float(a_alive.size() - 1) * 0.5) * 1.6
					var spot: Dictionary = _cover_near(_snap(stage + off), null)
					var face := face_in
					if face_pt != Vector3.ZERO:
						face = face_pt - (spot["pos"] as Vector3)
						face.y = 0.0
						face = face.normalized() if face.length_squared() > 0.01 else face_in
					a_alive[i].set_task(SquadBot.TaskKind.BOUND, spot["pos"], spot["cover"], face, 1.0)
				elev_hold_time += delta
				_elev_quiet_t = _elev_quiet_t + delta if threats.is_empty() else 0.0
				if _elev_quiet_t >= ELEV_QUIET:
					elev_hold_exit = "quiet"
					_set_phase(Phase.SMOKE)
				elif phase_time >= elev_hold_max:
					elev_hold_exit = "timeout"
					_set_phase(Phase.SMOKE)
			Phase.SMOKE:
				_task_support(s_alive, face_in)
				if not _smoked:
					_smoked = true
					var throwers: Array[SquadBot] = []
					throwers.append_array(a_alive)
					throwers.append_array(s_alive)
					_throw_smoke_screen(throwers)
				if phase_time >= (SMOKE_WAIT if smokes_thrown > 0 else 0.2):
					_set_phase(Phase.RUSH)
			Phase.RUSH:
				_task_support(s_alive, face_in)
				var arrived := 0
				for i in a_alive.size():
					var fh: Dictionary = _foothold[i % _foothold.size()]
					a_alive[i].set_task(SquadBot.TaskKind.MOVE_TO, fh["pos"], null, face_in, RUSH_SPEED)
					if _flat(a_alive[i].global_position, fh["pos"]) <= 2.5 or _inside(a_alive[i].global_position, FOOTHOLD_MIN_IN):
						arrived += 1
				if arrived * 2 >= a_alive.size():
					_set_phase(Phase.FOOTHOLD)
				elif phase_time >= RUSH_TIMEOUT:
					if arrived > 0:
						_set_phase(Phase.FOOTHOLD)
					else:
						_fail("rush timed out")
			Phase.FOOTHOLD:
				for i in a_alive.size():
					var fh: Dictionary = _foothold[i % _foothold.size()]
					a_alive[i].set_task(SquadBot.TaskKind.HOLD, fh["pos"], fh["cover"], face_in, 1.0)
				# support moves up through the gate behind the foothold
				var in_pt := _snap(gate_pos + inward * 2.5)
				for i in s_alive.size():
					var off := along * (float(i) - float(s_alive.size() - 1) * 0.5) * 1.6
					s_alive[i].set_task(SquadBot.TaskKind.MOVE_TO, _snap(in_pt + off), null, face_in, RUSH_SPEED)
				if phase_time >= FOOTHOLD_HOLD:
					_set_phase(Phase.DONE)


	## Records elevated enemies that a drill member currently sees (hidden info is never used).
	func _update_elev_seen(a_alive: Array[SquadBot], s_alive: Array[SquadBot]) -> void:
		for group in [a_alive, s_alive]:
			for m in group:
				var raw: Variant = m._target_enemy
				if raw == null or not is_instance_valid(raw) or not m._has_visual_los:
					continue
				var e := raw as SquadBot
				if e == null or not e.is_alive():
					continue
				if e.global_position.y <= SquadBot.ELEV_Y or _flat(e.global_position, gate_pos) > ELEV_MAX_RANGE:
					continue
				_elev_seen[e] = total_time


	## Keys of seen that were last seen within window, are still valid and alive (no is_alive method = alive).
	static func elev_threats(seen: Dictionary, now: float, window: float) -> Array:
		var out: Array = []
		for k in seen:
			if now - float(seen[k]) > window:
				continue
			if not is_instance_valid(k):
				continue
			if k.has_method("is_alive") and not k.is_alive():
				continue
			out.append(k)
		return out


	## face_override != ZERO: face that point instead of the gate mouth.
	func _task_support(s_alive: Array[SquadBot], face_in: Vector3, face_override := Vector3.ZERO) -> void:
		for i in s_alive.size():
			var spot: Dictionary = _support_spots[i % _support_spots.size()] if not _support_spots.is_empty() else {"pos": s_alive[i].global_position, "cover": null}
			var spot_pos: Vector3 = spot["pos"]
			var face: Vector3 = (face_override if face_override != Vector3.ZERO else gate_pos + inward * 6.0) - spot_pos
			face.y = 0.0
			face = face.normalized() if face.length_squared() > 0.01 else face_in
			var b := s_alive[i]
			if _flat(b.global_position, spot["pos"]) > 2.0 and not b.task_arrived():
				b.set_task(SquadBot.TaskKind.BOUND, spot["pos"], spot["cover"], face, 1.0)
			else:
				b.set_task(SquadBot.TaskKind.OVERWATCH, spot["pos"], spot["cover"], face, 1.0)


	func _support_ready(s_alive: Array[SquadBot]) -> bool:
		if _support_spots.is_empty():
			return true
		for i in s_alive.size():
			var spot: Dictionary = _support_spots[i % _support_spots.size()]
			if _flat(s_alive[i].global_position, spot["pos"]) > 3.0:
				return false
		return true


	## Two smokes inside the gate mouth (left / right of the axis): they cut the interior's view onto the gate.
	func _throw_smoke_screen(throwers: Array[SquadBot]) -> void:
		if _proj_parent == null:
			return
		var targets: Array[Vector3] = [gate_pos + inward * 4.0 - along * 3.0, gate_pos + inward * 4.0 + along * 3.0]
		var used := {}
		for t in targets:
			for b in throwers:
				if used.has(b) or b.smokes_left <= 0:
					continue
				if SwatSkills.execute(SwatSkills.SkillId.SMOKE, {
					"bot": b,
					"target_pos": t,
					"projectile_parent": _proj_parent,
					"battle_manager": _bm,
					"vfx_parent": _vfx_parent,
				}):
					used[b] = true
					smokes_thrown += 1
					break


	func _pick_footholds(n: int) -> Array:
		var cands: Array = []
		for raw in _covers:
			var cp := raw as CoverPoint
			if cp == null or not is_instance_valid(cp):
				continue
			var rel := cp.global_position - gate_pos
			rel.y = 0.0
			var depth := rel.dot(inward)
			if depth < FOOTHOLD_MIN_IN or depth > FOOTHOLD_MAX_IN:
				continue
			var lateral := absf(rel.dot(along))
			if lateral > 10.0:
				continue
			cands.append([depth * 0.6 + lateral, cp])
		cands.sort_custom(func(x, y): return x[0] < y[0])
		var out: Array = []
		for c in cands:
			if out.size() >= maxi(1, n):
				break
			out.append({"pos": (c[1] as CoverPoint).global_position, "cover": c[1]})
		var k := 0
		while out.size() < maxi(1, n):
			var side := -1.0 if k % 2 == 0 else 1.0
			out.append({"pos": _snap(gate_pos + inward * 5.0 + along * side * (1.5 + float(k / 2) * 1.5)), "cover": null})
			k += 1
		return out


	func _cover_near(p: Vector3, exclude: CoverPoint) -> Dictionary:
		var best: CoverPoint = null
		var best_d := COVER_SNAP
		for raw in _covers:
			var cp := raw as CoverPoint
			if cp == null or cp == exclude or not is_instance_valid(cp):
				continue
			var d := _flat(cp.global_position, p)
			if d < best_d:
				best_d = d
				best = cp
		return {"pos": best.global_position if best != null else p, "cover": best}


	func _inside(p: Vector3, depth: float) -> bool:
		var rel := p - gate_pos
		rel.y = 0.0
		return rel.dot(inward) >= depth


	func _all_near(bots: Array[SquadBot], p: Vector3, r: float) -> bool:
		for b in bots:
			if _flat(b.global_position, p) > r:
				return false
		return true


	func _set_phase(p: Phase) -> void:
		phase = p
		phase_time = 0.0


	func _fail(reason: String) -> void:
		fail_reason = reason
		phase = Phase.FAILED


	func _snap(p: Vector3) -> Vector3:
		if _nav_map.is_valid():
			return NavigationServer3D.map_get_closest_point(_nav_map, p)
		return p


	static func _flat(a: Vector3, b: Vector3) -> float:
		return Vector2(a.x - b.x, a.z - b.z).length()


	static func _alive(bots: Array[SquadBot]) -> Array[SquadBot]:
		var out: Array[SquadBot] = []
		for b in bots:
			if is_instance_valid(b) and b.is_alive():
				out.append(b)
		return out


static func should_peel_back(members: Array[SquadBot], peel_threshold: int = 5) -> bool:
	var seen := {}
	for m in members:
		if is_instance_valid(m) and m.is_alive() and bool(m.get("_has_visual_los")):
			var tgt = m.get("_target_enemy")
			if tgt != null and is_instance_valid(tgt):
				seen[tgt.get_instance_id()] = true
	return seen.size() >= peel_threshold


## SECURE (courtyard): index of the best hold-cover candidate, or -1. cands = [{"pos": Vector3, "protects": bool}].
## score = flat distance + penalty when the cover does not protect from the threat; candidates farther than max_d are skipped.
static func pick_hold_cover(from: Vector3, cands: Array, max_d: float, penalty: float) -> int:
	var best := -1
	var best_s := INF
	for i in cands.size():
		var c: Dictionary = cands[i]
		var pos: Vector3 = c["pos"]
		var d := Vector2(pos.x - from.x, pos.z - from.z).length()
		if d > max_d:
			continue
		var sc := d + (0.0 if bool(c.get("protects", false)) else penalty)
		if sc < best_s:
			best_s = sc
			best = i
	return best
