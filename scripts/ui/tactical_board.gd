class_name TacticalBoard
extends Control
## Phase 8: live top-down tactical board for the SWAT leader (bottom-right of the Camp Raid screen).
## Shows only what SWAT knows (intel). Read-only: pulls get_board_state() at 10 Hz and redraws in _draw().

enum BoardMode { SMALL, NORMAL, LARGE, HIDDEN }

const SIZE_SMALL := Vector2(260.0, 220.0)
const SIZE_NORMAL := Vector2(380.0, 320.0)
const SIZE_LARGE := Vector2(620.0, 520.0)
const MARGIN := 12.0
const PAD := 8.0
const TITLE_H := 20.0
const LINE_H := 16.0
const UPDATE_INTERVAL := 0.1
const REDRAW_INTERVAL := 1.0 / 15.0 # redraw cap (blink stays smooth enough, keeps _draw cost low)
const WORLD_PAD := 12.0
const WORLD_MAX_PAD := 30.0
const COL_BG := Color(0.05, 0.07, 0.09, 0.82)
const COL_BORDER := Color(0.45, 0.5, 0.55, 0.9)
const COL_FENCE := Color(0.55, 0.57, 0.6, 0.9)
const COL_ROOM_OPEN := Color(0.5, 0.52, 0.55, 0.45)
const COL_CLEARED := Color(0.3, 0.8, 0.4)
const COL_RED := Color(1.0, 0.35, 0.3)
const COL_BLUE := Color(0.35, 0.6, 1.0)
const COL_OTHER := Color(0.9, 0.8, 0.4)
const COL_THREAT := Color(1.0, 0.15, 0.15)
const COL_GATE_BREACH := Color(1.0, 0.85, 0.2)
const GRID_COLS := 8
const GRID_ROWS := 8

var board_mode: BoardMode = BoardMode.SMALL
var last_draw_us := 0

var _mgr: Node = null
var _state: Dictionary = {}
var _world := Rect2()
var _camp_rect := Rect2()
var _gates: Array = []
var _room_rects: Dictionary = {} # room_id -> Rect2 (world x,z)
var _room_ids: Array = []
var _timer := 0.0
var _redraw_t := 0.0
var _corpses: Dictionary = {} # "team:idx" -> Vector3 last alive pos
var _team_colors: Dictionary = {} # team name -> Color
var _draw_us_sum := 0
var _draw_n := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_mode()


func set_source(mgr: Node) -> void:
	_mgr = mgr
	_room_rects.clear()
	_room_ids.clear()
	_corpses.clear()
	_state = {}


func set_board_mode(m: BoardMode) -> void:
	board_mode = m
	_apply_mode()


func cycle() -> void:
	set_board_mode(((int(board_mode) + 1) % BoardMode.size()) as BoardMode)


func get_avg_draw_us() -> float:
	return float(_draw_us_sum) / maxf(1.0, float(_draw_n))


func _apply_mode() -> void:
	visible = board_mode != BoardMode.HIDDEN
	var sz := SIZE_NORMAL
	match board_mode:
		BoardMode.SMALL:
			sz = SIZE_SMALL
		BoardMode.LARGE:
			sz = SIZE_LARGE
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = -(sz.x + MARGIN)
	offset_right = -MARGIN
	offset_top = -(sz.y + MARGIN)
	offset_bottom = -MARGIN
	queue_redraw()


# =================================================================================================
# Pure helpers
# =================================================================================================
## Uniform scale (board px per world metre) that fits `world` inside `board`, preserving aspect.
static func board_scale(world: Rect2, board: Rect2) -> float:
	if world.size.x <= 0.0001 or world.size.y <= 0.0001:
		return 1.0
	return minf(board.size.x / world.size.x, board.size.y / world.size.y)


## World (x -> right, z -> down) to board coordinates, aspect preserved and centred (letterbox).
## Points outside `world` are pinned to the board edge.
static func world_to_board(p: Vector3, world: Rect2, board: Rect2) -> Vector2:
	var s := board_scale(world, board)
	var off := board.position + (board.size - world.size * s) * 0.5
	return (off + (Vector2(p.x, p.z) - world.position) * s).clamp(board.position, board.end)


## Converts a world position to an alphanumeric chessboard coordinate (e.g. "D5") over `world`.
static func world_to_grid_coord(p: Vector3, world: Rect2, cols: int = GRID_COLS, rows: int = GRID_ROWS) -> String:
	if world.size.x <= 0.0001 or world.size.y <= 0.0001 or cols <= 0 or rows <= 0:
		return ""
	var u := clampf((p.x - world.position.x) / world.size.x, 0.0, 0.9999)
	var v := clampf((p.z - world.position.y) / world.size.y, 0.0, 0.9999)
	var c := int(floor(u * float(cols)))
	var r := int(floor(v * float(rows))) + 1
	return "%s%d" % [String.chr(65 + c), r]


# =================================================================================================
# Update
# =================================================================================================
func _process(delta: float) -> void:
	if board_mode == BoardMode.HIDDEN:
		return
	_timer += delta
	if _timer >= UPDATE_INTERVAL or _state.is_empty():
		_timer = 0.0
		_refresh_state()
	_redraw_t += delta
	if _redraw_t >= REDRAW_INTERVAL:
		_redraw_t = 0.0
		queue_redraw()


func _refresh_state() -> void:
	if _mgr == null or not is_instance_valid(_mgr):
		return
	var camp = _mgr.call("get_camp")
	if camp == null:
		return
	if _room_ids.is_empty() or _room_rects.size() != camp.get_rooms().size():
		_cache_camp(camp)
	var cmd = _mgr.get("commander")
	if cmd != null and is_instance_valid(cmd):
		_state = cmd.get_board_state()
	else:
		var teams: Array[Dictionary] = []
		var fts = _mgr.get("fireteams")
		if fts != null:
			for ft in fts:
				teams.append((ft as FireteamLeader).get_board_info())
		_state = {"phase": "", "teams": teams, "rooms": {}, "known_threats": [], "breach_gate": -1}
	_update_world()


func _cache_camp(camp: EnemyCamp) -> void:
	var b := camp.get_camp_bounds()
	_camp_rect = Rect2(b.position.x, b.position.z, b.size.x, b.size.z)
	_gates = camp.get_gates()
	_room_rects.clear()
	_room_ids.clear()
	for r in camp.get_rooms():
		_room_rects[r.room_id] = Rect2(r.bounds.position.x, r.bounds.position.z, r.bounds.size.x, r.bounds.size.z)
		_room_ids.append(r.room_id)


func _update_world() -> void:
	var w := _camp_rect.grow(WORLD_PAD)
	for t in _state.get("teams", []):
		for m in t["members"]:
			if bool(m["alive"]):
				var p: Vector3 = m["pos"]
				w = w.expand(Vector2(p.x, p.z))
	if _state.has("rally"):
		var rp: Vector3 = _state["rally"]
		if rp != Vector3.ZERO:
			w = w.expand(Vector2(rp.x, rp.z))
	# Keep the camp large on the board: never show more than WORLD_MAX_PAD around it (far SWAT are pinned to the edge).
	_world = w.intersection(_camp_rect.grow(WORLD_MAX_PAD))


func _team_color(tname: String, idx: int) -> Color:
	if tname == "Red":
		return COL_RED
	if tname == "Blue":
		return COL_BLUE
	return COL_RED if idx % 2 == 0 else COL_BLUE


# =================================================================================================
# Drawing
# =================================================================================================
func _draw() -> void:
	var t0 := Time.get_ticks_usec()
	var sz := size
	draw_rect(Rect2(Vector2.ZERO, sz), COL_BG, true)
	draw_rect(Rect2(Vector2.ZERO, sz), COL_BORDER, false, 1.0)
	var font := ThemeDB.fallback_font
	var fs := 13 if board_mode == BoardMode.LARGE else (10 if board_mode == BoardMode.SMALL else 12)
	var teams: Array = _state.get("teams", [])
	var n_lines := maxi(1, teams.size())
	var map_rect := Rect2(PAD, TITLE_H + 2.0, sz.x - PAD * 2.0, sz.y - TITLE_H - 2.0 - n_lines * LINE_H - PAD - 10.0) # 10 px gap: edge-pinned dots stay clear of the team lines
	_draw_title(font, fs)
	if _world.size.x > 0.0 and map_rect.size.x > 10.0 and map_rect.size.y > 10.0:
		_draw_map(map_rect, teams)
	_draw_team_lines(font, fs, teams, sz)
	var us := Time.get_ticks_usec() - t0
	last_draw_us = us
	_draw_us_sum += us
	_draw_n += 1


func _draw_title(font: Font, fs: int) -> void:
	var txt := "CMD: " + "—"
	if not _state.is_empty() and str(_state.get("phase", "")) != "":
		var alert := int(_state["alert"])
		var keys := CampGarrison.Level.keys()
		var cleared := 0
		for rid in _state["rooms"]:
			if _state["rooms"][rid]["state"] == "cleared":
				cleared += 1
		txt = "CMD: %s %ds | Alert %s | Rooms %d/%d" % [
			str(_state["phase"]), int(float(_state["phase_time"])), str(keys[clampi(alert, 0, keys.size() - 1)]),
			cleared, (_state["rooms"] as Dictionary).size()]
	draw_string(font, Vector2(PAD, 15.0), txt, HORIZONTAL_ALIGNMENT_LEFT, size.x - PAD * 2.0, fs, Color(0.94, 0.96, 1.0))


func _draw_map(map_rect: Rect2, teams: Array) -> void:
	var w := _world
	var s := board_scale(w, map_rect)
	var now := Time.get_ticks_msec() / 1000.0
	_draw_chess_grid(w, map_rect)
	# 1. camp fence + gates
	var a := world_to_board(Vector3(_camp_rect.position.x, 0.0, _camp_rect.position.y), w, map_rect)
	var b := world_to_board(Vector3(_camp_rect.end.x, 0.0, _camp_rect.end.y), w, map_rect)
	draw_rect(Rect2(a, b - a), COL_FENCE, false, 1.5)
	var breach := int(_state.get("breach_gate", -1))
	for gi in _gates.size():
		var g: Dictionary = _gates[gi]
		var gp := world_to_board(g["pos"], w, map_rect)
		var along: Vector3 = g["along"]
		var half := Vector2(along.x, along.z) * (float(g["width"]) * 0.5 * s)
		var col := COL_GATE_BREACH if gi == breach else Color(0.8, 0.8, 0.8)
		draw_line(gp - half, gp + half, col, 4.0 if gi == breach else 3.0)
	# 2. rooms
	var rooms: Dictionary = _state.get("rooms", {})
	for rid in _room_ids:
		var rr: Rect2 = _room_rects[rid]
		var p0 := world_to_board(Vector3(rr.position.x, 0.0, rr.position.y), w, map_rect)
		var p1 := world_to_board(Vector3(rr.end.x, 0.0, rr.end.y), w, map_rect)
		var r := Rect2(p0, p1 - p0)
		var info: Dictionary = rooms.get(rid, {})
		var st := str(info.get("state", "open"))
		var tcol := _name_color(str(info.get("team", "")), teams)
		match st:
			"cleared":
				draw_rect(r, Color(COL_CLEARED.r, COL_CLEARED.g, COL_CLEARED.b, 0.28), true)
				draw_rect(r, Color(COL_CLEARED.r, COL_CLEARED.g, COL_CLEARED.b, 0.7), false, 1.0)
				var c := r.get_center()
				var k := minf(minf(r.size.x, r.size.y) * 0.25, 6.0)
				draw_line(c + Vector2(-k, 0.0), c + Vector2(-k * 0.3, k * 0.8), COL_CLEARED, 2.0)
				draw_line(c + Vector2(-k * 0.3, k * 0.8), c + Vector2(k, -k * 0.8), COL_CLEARED, 2.0)
			"clearing":
				var al := 0.65 + 0.35 * sin(now * 6.0)
				draw_rect(r, Color(tcol.r, tcol.g, tcol.b, 0.12 + 0.1 * al), true)
				draw_rect(r, Color(tcol.r, tcol.g, tcol.b, al), false, 3.0)
			"assigned":
				draw_rect(r, tcol, false, 1.5)
			_:
				draw_rect(r, COL_ROOM_OPEN, false, 1.0)
	# 3. smoke
	var rad := SmokeGrenade.SMOKE_RADIUS * s
	for c in SmokeGrenade.active_clouds:
		if is_instance_valid(c) and c.is_cloud_active():
			draw_circle(world_to_board(c.global_position, w, map_rect), rad, Color(0.75, 0.75, 0.78, 0.4))
	# 4. routes + bound targets
	for i in teams.size():
		var t: Dictionary = teams[i]
		var col := _team_color(str(t["name"]), i)
		_draw_route(t["route_rest"], col, w, map_rect)
		for bt in t["bound_targets"]:
			draw_circle(world_to_board(bt, w, map_rect), 2.5, Color(1.0, 0.9, 0.2))
	# 5. known threats
	for tp in _state.get("known_threats", []):
		var q := world_to_board(tp, w, map_rect)
		draw_line(q + Vector2(-3, -3), q + Vector2(3, 3), COL_THREAT, 2.0)
		draw_line(q + Vector2(-3, 3), q + Vector2(3, -3), COL_THREAT, 2.0)
	# 6. rally
	if _state.has("rally") and (_state["rally"] as Vector3) != Vector3.ZERO:
		var rp := world_to_board(_state["rally"], w, map_rect)
		draw_colored_polygon(PackedVector2Array([rp + Vector2(0, -5), rp + Vector2(5, 4), rp + Vector2(-5, 4)]), Color.WHITE)
	# 7. SWAT
	for i in teams.size():
		var t: Dictionary = teams[i]
		var col := _team_color(str(t["name"]), i)
		var first := true
		var members: Array = t["members"]
		for mi in members.size():
			var m: Dictionary = members[mi]
			var key := "%s:%d" % [t["name"], mi]
			var pos: Vector3 = m["pos"]
			if bool(m["alive"]):
				_corpses[key] = pos
				var pp := world_to_board(pos, w, map_rect)
				var crawling := bool(m["crawling"])
				draw_circle(pp, 2.5 if crawling else 4.0, col)
				if first:
					draw_arc(pp, 5.5, 0.0, TAU, 14, Color.WHITE, 1.5)
					first = false
			else:
				var dp: Vector3 = _corpses.get(key, pos)
				var q2 := world_to_board(dp, w, map_rect)
				var gc := Color(0.6, 0.6, 0.6)
				draw_line(q2 + Vector2(-3, -3), q2 + Vector2(3, 3), gc, 1.5)
				draw_line(q2 + Vector2(-3, 3), q2 + Vector2(3, -3), gc, 1.5)


func _draw_chess_grid(w: Rect2, map_rect: Rect2) -> void:
	var s := board_scale(w, map_rect)
	var off := map_rect.position + (map_rect.size - w.size * s) * 0.5
	var gsize := w.size * s
	if gsize.x < 24.0 or gsize.y < 24.0:
		return
	var cw := gsize.x / float(GRID_COLS)
	var ch := gsize.y / float(GRID_ROWS)
	var col_tint := Color(1.0, 1.0, 1.0, 0.03)
	for r in GRID_ROWS:
		for c in GRID_COLS:
			if (r + c) % 2 == 1:
				draw_rect(Rect2(off + Vector2(c * cw, r * ch), Vector2(cw, ch)), col_tint, true)
	var col_line := Color(0.6, 0.68, 0.75, 0.18)
	for c in GRID_COLS + 1:
		var x := off.x + float(c) * cw
		draw_line(Vector2(x, off.y), Vector2(x, off.y + gsize.y), col_line, 1.0)
	for r in GRID_ROWS + 1:
		var y := off.y + float(r) * ch
		draw_line(Vector2(off.x, y), Vector2(off.x + gsize.x, y), col_line, 1.0)
	var font := ThemeDB.fallback_font
	var lfs := 9 if board_mode == BoardMode.SMALL else 10
	var col_lbl := Color(0.78, 0.84, 0.9, 0.65)
	for c in GRID_COLS:
		draw_string(font, Vector2(off.x + float(c) * cw + cw * 0.5 - 3.0, off.y + 10.0), String.chr(65 + c), HORIZONTAL_ALIGNMENT_LEFT, -1, lfs, col_lbl)
	for r in GRID_ROWS:
		draw_string(font, Vector2(off.x + 2.0, off.y + float(r) * ch + ch * 0.5 + 4.0), str(r + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, lfs, col_lbl)


func _name_color(tname: String, teams: Array) -> Color:
	for i in teams.size():
		if str(teams[i]["name"]) == tname:
			return _team_color(tname, i)
	return COL_OTHER


func _draw_route(route: PackedVector3Array, col: Color, w: Rect2, map_rect: Rect2) -> void:
	if route.size() < 2:
		return
	var c := Color(col.r, col.g, col.b, 0.6)
	for i in route.size() - 1:
		var p0 := world_to_board(route[i], w, map_rect)
		var p1 := world_to_board(route[i + 1], w, map_rect)
		var len := p0.distance_to(p1)
		if len < 1.0:
			continue
		var dir := (p1 - p0) / len
		var d := 0.0
		while d < len:
			draw_line(p0 + dir * d, p0 + dir * minf(d + 5.0, len), c, 1.5)
			d += 9.0
	var e := world_to_board(route[route.size() - 1], w, map_rect)
	var prev := world_to_board(route[route.size() - 2], w, map_rect)
	var hd := (e - prev)
	if hd.length() > 0.5:
		hd = hd.normalized()
		var nrm := Vector2(-hd.y, hd.x)
		draw_colored_polygon(PackedVector2Array([e + hd * 5.0, e - hd * 3.0 + nrm * 3.5, e - hd * 3.0 - nrm * 3.5]), c)


func _draw_team_lines(font: Font, fs: int, teams: Array, sz: Vector2) -> void:
	var target: Dictionary = _state.get("team_target", {})
	var y := sz.y - PAD - (maxi(1, teams.size()) - 1) * LINE_H - 3.0
	for i in teams.size():
		var t: Dictionary = teams[i]
		var tn := str(t["name"])
		var mode := str(t["mode"])
		var txt := "%s %d/%d  " % [tn.to_upper(), int(t["alive"]), int(t["total"])]
		if str(t["drill_room"]) != "":
			txt += "CLEARING %s · %s" % [t["drill_room"], t["drill_phase"]]
			if str(t["entry_tool"]) != "" and str(t["entry_tool"]) != "NONE":
				txt += " · " + str(t["entry_tool"])
		else:
			var role := str((_state.get("team_role", {}) as Dictionary).get(tn, ""))
			if role != "":
				txt += role + " · "
			txt += mode
			if target.has(tn):
				txt += " → " + str(target[tn])
			elif role != "" and str(_state.get("gate_side", "")) != "":
				txt += " → gate " + str(_state["gate_side"])
				if role == "ASSAULT" and str(_state.get("gate_step", "")) != "":
					txt += " · " + str(_state["gate_step"])
		draw_string(font, Vector2(PAD, y + i * LINE_H), txt, HORIZONTAL_ALIGNMENT_LEFT, sz.x - PAD * 2.0, fs, _team_color(tn, i))
