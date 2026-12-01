class_name AnimMetrics
extends RefCounted

## Tracks per-unit animation smoothness metrics at runtime and in benchmark tools:
##   - Foot slip (horizontal world-space foot velocity while planted near the ground)
##   - Pose jump / jerk (first & second derivatives of representative bone rotations)
##   - Locomotion state switch rate (transitions / second)

const TRACKED_BONES := [
	"Hips", "Spine", "Chest", "UpperChest",
	"LeftUpperArm", "RightUpperArm",
	"LeftUpperLeg", "RightUpperLeg",
	"LeftFoot", "RightFoot",
]

## Foot is considered planted when within this height above the lowest observed foot pose.
const PLANTED_MARGIN_M := 0.065
## Ignore foot slip while crawling/dead where feet drag intentionally.
const STAND_GROUND_MAX_Y := 0.24
const CROUCH_GROUND_MAX_Y := 0.26

var _sk: Skeleton3D = null
var _tracked_idx: PackedInt32Array = PackedInt32Array()
var _left_foot_idx := -1
var _right_foot_idx := -1

var _has_prev := false
var _prev_rot: Array[Quaternion] = []
var _prev_vel: PackedFloat32Array = PackedFloat32Array()
var _prev_lfoot_world := Vector3.ZERO
var _prev_rfoot_world := Vector3.ZERO
var _last_state := ""

var _elapsed := 0.0
var _frames := 0
var _state_changes := 0

var _slip_sum := 0.0
var _slip_max := 0.0
var _slip_samples := 0

var _jump_max_deg_s := 0.0
var _jerk_sq_sum := 0.0
var _jerk_samples := 0


func bind(sk: Skeleton3D, initial_state: String = "Idle") -> void:
	_sk = sk
	_last_state = initial_state
	_tracked_idx.clear()
	_prev_rot.clear()
	if _sk == null:
		return
	for bname in TRACKED_BONES:
		var idx := _sk.find_bone(bname)
		if idx >= 0:
			_tracked_idx.append(idx)
	_left_foot_idx = _sk.find_bone("LeftFoot")
	_right_foot_idx = _sk.find_bone("RightFoot")
	_prev_vel.resize(_tracked_idx.size())
	_prev_vel.fill(0.0)
	reset(initial_state)


func reset(initial_state: String = "") -> void:
	_has_prev = false
	_prev_rot.clear()
	_prev_vel.fill(0.0)
	_elapsed = 0.0
	_frames = 0
	_state_changes = 0
	_slip_sum = 0.0
	_slip_max = 0.0
	_slip_samples = 0
	_jump_max_deg_s = 0.0
	_jerk_sq_sum = 0.0
	_jerk_samples = 0
	if not initial_state.is_empty():
		_last_state = initial_state


func record_state(state_name: String) -> void:
	if state_name.is_empty() or state_name == "Start":
		return
	if state_name != _last_state:
		if not _last_state.is_empty():
			_state_changes += 1
		_last_state = state_name


## Samples current Skeleton3D bone poses. Call once per frame after AnimationTree evaluates.
func sample(delta: float, is_crawling: bool = false, is_crouching: bool = false, is_dead: bool = false) -> void:
	if _sk == null or not is_instance_valid(_sk) or not _sk.is_inside_tree() or delta <= 0.0001:
		return
	_frames += 1
	if _frames <= 2:
		return # skip initial Rest -> Idle spawn snap
	_elapsed += delta

	var cur_rot: Array[Quaternion] = []
	cur_rot.resize(_tracked_idx.size())
	for i in _tracked_idx.size():
		cur_rot[i] = _sk.get_bone_pose_rotation(_tracked_idx[i])

	var l_world := Vector3.ZERO
	var r_world := Vector3.ZERO
	var l_local_y := 999.0
	var r_local_y := 999.0
	if _left_foot_idx >= 0:
		var lp := _sk.get_bone_global_pose(_left_foot_idx).origin
		l_local_y = lp.y
		l_world = _sk.global_transform * lp
	if _right_foot_idx >= 0:
		var rp := _sk.get_bone_global_pose(_right_foot_idx).origin
		r_local_y = rp.y
		r_world = _sk.global_transform * rp

	if _has_prev:
		for i in _tracked_idx.size():
			var dot := clampf(absf(cur_rot[i].dot(_prev_rot[i])), 0.0, 1.0)
			var ang_deg := rad_to_deg(2.0 * acos(dot))
			var ang_vel := ang_deg / delta
			if ang_vel > _jump_max_deg_s:
				_jump_max_deg_s = ang_vel
			if _frames >= 5:
				var jerk := (ang_vel - _prev_vel[i]) / delta
				_jerk_sq_sum += jerk * jerk
				_jerk_samples += 1
			_prev_vel[i] = ang_vel

		if not is_crawling and not is_dead and _left_foot_idx >= 0 and _right_foot_idx >= 0:
			var max_y := CROUCH_GROUND_MAX_Y if is_crouching else STAND_GROUND_MAX_Y
			var min_y := minf(l_local_y, r_local_y)
			var plant_thresh := minf(max_y, min_y + PLANTED_MARGIN_M)
			if l_local_y <= plant_thresh:
				var dv := l_world - _prev_lfoot_world
				var slip := Vector2(dv.x, dv.z).length() / delta
				_slip_sum += slip
				_slip_samples += 1
				_slip_max = maxf(_slip_max, slip)
			if r_local_y <= plant_thresh:
				var dv := r_world - _prev_rfoot_world
				var slip := Vector2(dv.x, dv.z).length() / delta
				_slip_sum += slip
				_slip_samples += 1
				_slip_max = maxf(_slip_max, slip)

	_prev_rot = cur_rot
	_prev_lfoot_world = l_world
	_prev_rfoot_world = r_world
	_has_prev = true


func get_summary() -> Dictionary:
	var slip_avg := _slip_sum / float(_slip_samples) if _slip_samples > 0 else 0.0
	var jerk_rms := sqrt(_jerk_sq_sum / float(_jerk_samples)) if _jerk_samples > 0 else 0.0
	var switches_per_s := float(_state_changes) / _elapsed if _elapsed > 0.001 else 0.0
	return {
		"elapsed_s": snappedf(_elapsed, 0.01),
		"frames": _frames,
		"foot_slip_avg_mps": snappedf(slip_avg, 0.001),
		"foot_slip_max_mps": snappedf(_slip_max, 0.001),
		"foot_slip_samples": _slip_samples,
		"pose_jump_max_deg_s": snappedf(_jump_max_deg_s, 0.1),
		"pose_jerk_rms_deg_s2": snappedf(jerk_rms, 0.1),
		"state_changes": _state_changes,
		"state_changes_per_s": snappedf(switches_per_s, 0.01),
	}
