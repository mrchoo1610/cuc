class_name RaidPlanner
extends RefCounted
## Pure HTN-lite campaign planner for Camp Raid.
## Scores candidate (approach_kind x gate) plans and orders buildings/rooms to clear.

const DEFAULT_WEIGHTS := {
	"w_stealth": 1.5,
	"w_risk": 1.0,
	"w_time": 0.3,
	"w_obj": 1.0,
}

const ALERT_COMBAT := 3 # matches CampGarrison.Alert.COMBAT


## ctx: {
##   "alert": int (0..3),
##   "swat_center": Vector3,
##   "gates": Array[Dictionary] (each {"pos": Vector3, ...}),
##   "rooms": Array[RoomVolume],
##   "intel": IntelMap (optional),
##   "weights": Dictionary (optional),
## }
static func make_plan(ctx: Dictionary) -> Dictionary:
	var alert := int(ctx.get("alert", 0))
	var swat_center: Vector3 = ctx.get("swat_center", Vector3.ZERO)
	var gates: Array = ctx.get("gates", [])
	var rooms: Array = ctx.get("rooms", [])
	var intel: IntelMap = ctx.get("intel", null)
	var w: Dictionary = ctx.get("weights", DEFAULT_WEIGHTS)
	var w_stealth := float(w.get("w_stealth", 1.5))
	var w_risk := float(w.get("w_risk", 1.0))
	var w_time := float(w.get("w_time", 0.3))
	var w_obj := float(w.get("w_obj", 1.0))

	# Never pick stealth when garrison is in COMBAT
	var modes: Array[String] = []
	if alert >= ALERT_COMBAT:
		modes = ["assault"]
	else:
		modes = ["stealth", "assault"]

	var best_plan := {
		"approach_kind": "assault",
		"gate_idx": 0,
		"gate_pos": Vector3.ZERO,
		"gate_idx_b": -1,
		"gate_pos_b": Vector3.ZERO,
		"clear_order": _order_rooms(rooms, Vector3.ZERO),
		"score": -INF,
	}

	if gates.is_empty():
		var fallback_mode := "assault" if alert >= ALERT_COMBAT else "stealth"
		best_plan["approach_kind"] = fallback_mode
		best_plan["score"] = 0.0
		return best_plan

	for gi in gates.size():
		var g_pos: Vector3 = (gates[gi] as Dictionary).get("pos", Vector3.ZERO)
		var path_pts := PackedVector3Array([swat_center, g_pos])
		var risk := intel.path_heat(path_pts) if intel != null else 0.0
		var dist := swat_center.distance_to(g_pos)

		for mode in modes:
			var p_undetected := 0.85 if (mode == "stealth" and alert == 0) else (0.45 if mode == "stealth" else 0.05)
			var est_time := (dist / 3.0) if mode == "stealth" else (dist / 4.5)
			var obj_val := 10.0
			var sc := w_stealth * p_undetected * 10.0 - w_risk * risk - w_time * est_time + w_obj * obj_val
			if sc > float(best_plan["score"]):
				best_plan = {
					"approach_kind": mode,
					"gate_idx": gi,
					"gate_pos": g_pos,
					"gate_idx_b": -1,
					"gate_pos_b": Vector3.ZERO,
					"clear_order": _order_rooms(rooms, g_pos),
					"score": sc,
				}
	if gates.size() >= 2:
		var gi_a := int(best_plan["gate_idx"])
		var g_a: Vector3 = best_plan["gate_pos"]
		var best_b := -1
		var best_b_score := -INF
		for gi in gates.size():
			if gi == gi_a:
				continue
			var g_pos: Vector3 = (gates[gi] as Dictionary).get("pos", Vector3.ZERO)
			var risk := intel.path_heat(PackedVector3Array([g_a, g_pos])) if intel != null else 0.0
			var sep := g_a.distance_to(g_pos)
			var b_score := sep - w_risk * risk
			if b_score > best_b_score:
				best_b_score = b_score
				best_b = gi
		if best_b >= 0:
			best_plan["gate_idx_b"] = best_b
			best_plan["gate_pos_b"] = (gates[best_b] as Dictionary).get("pos", Vector3.ZERO)
	return best_plan


static func _order_rooms(rooms: Array, from_pos: Vector3) -> Array[RoomVolume]:
	var barracks: Array[RoomVolume] = []
	var hq: Array[RoomVolume] = []
	for r in rooms:
		if not (r is RoomVolume):
			continue
		var rv := r as RoomVolume
		if rv.building_id.begins_with("HQ"):
			hq.append(rv)
		else:
			barracks.append(rv)
	barracks.sort_custom(func(a: RoomVolume, b: RoomVolume) -> bool:
		return a.bounds.get_center().distance_to(from_pos) < b.bounds.get_center().distance_to(from_pos)
	)
	hq.sort_custom(func(a: RoomVolume, b: RoomVolume) -> bool:
		var a_hall := a.room_id.ends_with("HALL")
		var b_hall := b.room_id.ends_with("HALL")
		if a_hall != b_hall:
			return a_hall # clear hall first in HQ, then side rooms
		return a.bounds.get_center().distance_to(from_pos) < b.bounds.get_center().distance_to(from_pos)
	)
	var out: Array[RoomVolume] = []
	out.append_array(barracks)
	out.append_array(hq)
	return out


static func needs_replan(prev_alert: int, cur_alert: int, prev_alive: int, cur_alive: int, intel: IntelMap, intel_threshold: float = 8.0) -> bool:
	if prev_alert != cur_alert:
		return true
	if cur_alive < prev_alive:
		return true
	if intel != null and intel.change_since_snapshot() >= intel_threshold:
		return true
	return false
