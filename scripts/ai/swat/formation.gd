class_name Formation
extends RefCounted
## Phase 3: pure formation maths (no scene access, no navmesh). Slot 0 is always the leader's position.
## The caller snaps the slots to the navmesh (FireteamLeader does it with NavigationServer3D.map_get_closest_point).

enum Type { WEDGE, FILE, LINE, STACK_LEFT, STACK_RIGHT }

const WEDGE_ANGLE_DEG := 35.0 # [Unverified] angle between a wedge arm and the reversed heading
const STACK_LATERAL := 0.6 # m, stack hugs the wall on one side
const STACK_MIN_GAP := 0.9


static func type_name(t: Type) -> String:
	return Type.keys()[t]


## Flat (XZ) unit heading; a zero / non-finite vector falls back to -Z.
static func flat_heading(heading: Vector3) -> Vector3:
	var h := Vector3(heading.x, 0.0, heading.z)
	if not is_finite(h.x) or not is_finite(h.z) or h.length_squared() < 1.0e-8:
		return Vector3(0.0, 0.0, -1.0)
	return h.normalized()


## n slots (n >= 1) for `type`. `heading` is the direction the leader faces / moves in.
static func get_slots(type: Type, leader_pos: Vector3, heading: Vector3, n: int, spacing: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var h := flat_heading(heading)
	var right := h.cross(Vector3.UP) # facing -Z => right = +X
	var sp := maxf(0.01, spacing)
	for k in maxi(0, n):
		if k == 0:
			out.append(leader_pos)
			continue
		var rank := float((k + 1) >> 1) # 1,1,2,2,3,3 ...
		var side := -1.0 if (k % 2 == 1) else 1.0 # odd slots left, even slots right
		var off := Vector3.ZERO
		match type:
			Type.WEDGE:
				var a := deg_to_rad(WEDGE_ANGLE_DEG)
				off = (-h * cos(a) + right * side * sin(a)) * sp * rank
			Type.FILE:
				off = -h * sp * float(k)
			Type.LINE:
				off = right * side * sp * rank
			Type.STACK_LEFT:
				off = -h * maxf(STACK_MIN_GAP, sp * 0.35) * float(k) - right * STACK_LATERAL
			Type.STACK_RIGHT:
				off = -h * maxf(STACK_MIN_GAP, sp * 0.35) * float(k) + right * STACK_LATERAL
		out.append(leader_pos + off)
	return out
