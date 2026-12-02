extends SkeletonModifier3D
## Procedural upper-body modifier (Phase 2 + Phase 3) running after AnimationTree:
##   1. Stacking additive burst recoil on Chest / UpperChest / RightUpperArm / Head
##   2. Directional additive hit flinches (HEAD / TORSO / ABDOMEN / ARM_L / ARM_R) scaled by suppression
##   3. Additive suppression duck / flinch when pinned or under heavy fire
##   4. Analytical 2-bone Left-Arm IK locking LeftHand onto the weapon's Foregrip Marker3D

var foregrip_target: Marker3D = null
var ik_weight := 1.0
var suppress_level := 0.0
var peek_target := Vector2.ZERO # x: lateral corner peek (-1..1), y: low-cover rise peek (0..1)
var flank_lean := 0.0
## Phase 9: surrender "hands up" (0..1 target; blended in at HANDS_UP_RATE, runs after every other layer).
var hands_up_target := 0.0
var hands_up_delay := 0.0 # s to wait before raising (weapon drop plays first)
var _hands_up := 0.0
const HANDS_UP_RATE := 3.5
## Target directions in the torso frame (x = toward the arm's side, y = torso up, z = body forward).
const HANDS_UP_UPPER := Vector3(0.85, 0.30, 0.18) # elbow out to the side, a little above the shoulder
const HANDS_UP_LOWER := Vector3(0.10, 1.0, 0.12) # forearm vertical
const HANDS_UP_HAND := Vector3(0.05, 1.0, -0.05) # palm open, fingers up
var flank_head_yaw_deg := 0.0
var hit_gain := 1.0
var peek_gain := 1.0
var flank_lean_deg := 11.0
var suppress_gain := 1.0
var breathe_amp_deg := 1.15
var breathe_rate := 1.85
var breathe_phase := 0.0
var breathe_weight := 1.0
## 1 = fingers wrapped round the weapon, 0 = relaxed rest pose. The animator sets the targets; they are smoothed here.
var grip_right_target := 1.0
var grip_left_target := 1.0
var grip_rate := 14.0
## The mocap-style aim pose holds the right hand palm-down (like gripping a horizontal bar). A pistol grip is held
## with the palm facing inward and the thumb up, so the forearm/hand is rolled about its own axis (bone Y).
var wrist_roll_right_deg := 85.0
var wrist_roll_forearm_share := 0.45
## Left hand supports the handguard from underneath/inside: palm toward the gun (mirror of the right roll, smaller).
var wrist_roll_left_deg := -65.0
var _la_l2_idx := -1
var _rh_l_idx := -1
## When the foregrip is beyond arm reach, swing the left clavicle forward (up to this many degrees) before solving the IK.
var reach_assist_max_deg := 32.0
## The soldier's arms are short for the weapon, so the left arm may also lengthen slightly (bone-Y scale, hand kept at 1).
var reach_stretch_max := 1.12
## How far (m) the right hand is pulled toward the right shoulder so the weapon sits shouldered rather than at arm's length.
var right_pull_back := 0.14
var _left_arm_stretched := false
var _right_final: Array = []
var _roll_last := {} # bone index -> pose rotation we wrote, so an unchanged pose is not rolled twice
var _la_r_idx := -1
var _rh_r_idx := -1
# Thumb pose per joint (degrees): "fold" bends it onto the palm (-X), "swing" sweeps it across the palm (Z, mirrored
# for the right hand). Swat has 2 thumb bones (no metacarpal), soldier has 3. Plain vars so the lab can override them.
var thumb_fold_2: Array = [60.0, 65.0]
var thumb_swing_2: Array = [30.0, 10.0]
var thumb_fold_3: Array = [0.0, 0.0, 0.0] # soldier: folding pointed the thumb straight down, so it only swings across
var thumb_swing_3: Array = [60.0, 30.0, 20.0]

# Finger curl in degrees per joint (knuckle -> tip), rotated around the finger bone's local X axis
# (bone Y runs along the finger; +X folds the tip toward the palm for both hands).
const GRIP_RIGHT := {
	"Index": [24.0, 42.0, 22.0], "Middle": [64.0, 76.0, 50.0], "Ring": [72.0, 82.0, 52.0],
	"Pinky": [78.0, 84.0, 54.0], "Thumb": [],
}
const GRIP_LEFT := {
	"Index": [58.0, 72.0, 42.0], "Middle": [64.0, 78.0, 48.0], "Ring": [70.0, 82.0, 50.0],
	"Pinky": [74.0, 84.0, 52.0], "Thumb": [],
}
var _grip_r := 1.0
var _grip_l := 1.0
var _fingers_r: Array = [] # [[bone_idx...], angles Array]
var _fingers_l: Array = []

var _peek_cur := Vector2.ZERO
var _flank_cur := 0.0
var _flank_head_cur := 0.0
var _recoil_deg := 0.0
var _recoil_max_deg := 11.0
var _recoil_decay := 13.0

# Additive hit reaction state (deg: x=pitch_back, y=twist, z=roll_tilt)
var _hit_chest_deg := Vector3.ZERO
var _hit_head_deg := Vector3.ZERO
var _hit_arm_l_deg := Vector3.ZERO
var _hit_arm_r_deg := Vector3.ZERO
var _hit_decay := 10.5

# Additive suppression duck state
var _duck_pulse := 0.0
var _duck_decay := 6.5


func apply_tuning(t) -> void:
	if t == null:
		return
	_recoil_max_deg = float(t.recoil_max_deg)
	_recoil_decay = float(t.recoil_decay)
	hit_gain = float(t.hit_gain)
	_hit_decay = float(t.hit_decay)
	peek_gain = float(t.peek_gain)
	flank_lean_deg = float(t.flank_lean_deg)
	suppress_gain = float(t.suppress_gain)
	_duck_decay = float(t.duck_decay)
	if "breathe_amp_deg" in t:
		breathe_amp_deg = float(t.breathe_amp_deg)

var _spine_idx := -1
var _chest_idx := -1
var _upper_chest_idx := -1
var _neck_idx := -1
var _head_idx := -1
var _ua_r_idx := -1
var _ua_l_idx := -1
var _la_l_idx := -1
var _lh_l_idx := -1
var _sh_l_idx := -1
var _bones_cached := false


## Finger chains per finger; bone names differ per unit (Index1..3 or Index2..4), so look up whatever exists.
func _collect_fingers(sk: Skeleton3D, side: String, table: Dictionary) -> Array:
	var out: Array = []
	for finger in table:
		var chain: Array = []
		for k in ["1", "2", "3", "4"]:
			var bi := sk.find_bone("%s%s.%s" % [finger, k, side])
			if bi >= 0:
				chain.append(bi)
		if not chain.is_empty():
			# [bones, curl degrees, is_thumb, side sign]; the sign mirrors the thumb's across-palm sweep
			out.append([chain, table[finger], finger == "Thumb", 1.0 if side == "L" else -1.0])
	return out


func _apply_finger_curl(sk: Skeleton3D, fingers: Array, w: float) -> void:
	for entry in fingers:
		var chain: Array = entry[0]
		var angles: Array = entry[1]
		for i in chain.size():
			var bi: int = chain[i]
			var deg: float = 0.0
			if not entry[2]:
				deg = angles[mini(i, angles.size() - 1)] * w
			var rest_q := sk.get_bone_rest(bi).basis.get_rotation_quaternion()
			var curl := Quaternion(Vector3.RIGHT, deg_to_rad(deg))
			if entry[2]:
				# The thumb's local X is mirrored vs the fingers: -X folds it onto the palm, and a little Z
				# swings it across the palm (measured with the thumb test in the session, see THUMB_*).
				var fold: Array = thumb_fold_2 if chain.size() <= 2 else thumb_fold_3
				var swing: Array = thumb_swing_2 if chain.size() <= 2 else thumb_swing_3
				var f: float = fold[mini(i, fold.size() - 1)] * w
				var sw: float = swing[mini(i, swing.size() - 1)] * w * float(entry[3])
				curl = Quaternion(Vector3.LEFT, deg_to_rad(f)) * Quaternion(Vector3.BACK, deg_to_rad(sw))
			sk.set_bone_pose_rotation(bi, (rest_q * curl).normalized())


func _roll_bone_local_y(sk: Skeleton3D, bi: int, deg: float) -> void:
	if bi < 0:
		return
	var q := sk.get_bone_pose_rotation(bi)
	if _roll_last.has(bi) and q.is_equal_approx(_roll_last[bi]):
		return # pose was not rewritten by the animation since our last roll
	var rolled := (q * Quaternion(Vector3.UP, deg_to_rad(deg))).normalized()
	sk.set_bone_pose_rotation(bi, rolled)
	_roll_last[bi] = rolled


func trigger_recoil(kick_deg: float, stance_mult: float = 1.0) -> void:
	_recoil_deg = minf(_recoil_max_deg, _recoil_deg + kick_deg * stance_mult)


func reset_recoil() -> void:
	_recoil_deg = 0.0
	_hit_chest_deg = Vector3.ZERO
	_hit_head_deg = Vector3.ZERO
	_hit_arm_l_deg = Vector3.ZERO
	_hit_arm_r_deg = Vector3.ZERO
	_duck_pulse = 0.0
	_peek_cur = Vector2.ZERO
	_flank_cur = 0.0
	_flank_head_cur = 0.0


## Triggers a directional, part-specific additive flinch without overriding the aim layer.
## local_dir: incoming bullet travel direction in SquadBot local space (-Z forward, +X right).
func trigger_hit(part: String, local_dir: Vector3 = Vector3(0, 0, 1), suppression: float = 0.0) -> void:
	var scale := (1.0 + clampf(suppression, 0.0, 1.0) * 0.60) * hit_gain
	var d := Vector3(local_dir.x, 0.0, local_dir.z)
	if d.length_squared() < 0.001:
		d = Vector3(0.0, 0.0, 1.0) # default from front (+Z travel toward bot)
	else:
		d = d.normalized()
	# Bullet moving +Z (toward bot's back) pitches torso back; +X (toward bot's right) tilts right.
	var pitch_sign := 1.0 if d.z >= 0.0 else -0.8
	var side_sign := clampf(d.x, -1.0, 1.0)

	match part:
		"HEAD":
			_hit_head_deg += Vector3(26.0 * pitch_sign, -18.0 * side_sign, -14.0 * side_sign) * scale
			_hit_chest_deg += Vector3(8.0 * pitch_sign, -6.0 * side_sign, -4.0 * side_sign) * scale
		"ABDOMEN":
			_hit_chest_deg += Vector3(-20.0, -8.0 * side_sign, -6.0 * side_sign) * scale # double over forward
			_hit_head_deg += Vector3(-10.0, 0.0, 0.0) * scale
		"ARM_R":
			_hit_arm_r_deg += Vector3(22.0 * pitch_sign, -16.0, -18.0) * scale
			_hit_chest_deg += Vector3(7.0 * pitch_sign, 14.0, -8.0) * scale
		"ARM_L":
			_hit_arm_l_deg += Vector3(22.0 * pitch_sign, 16.0, 18.0) * scale
			_hit_chest_deg += Vector3(7.0 * pitch_sign, -14.0, 8.0) * scale
		_: # TORSO / LEG
			_hit_chest_deg += Vector3(15.0 * pitch_sign, -12.0 * side_sign, -10.0 * side_sign) * scale
			_hit_head_deg += Vector3(9.0 * pitch_sign, -5.0 * side_sign, 0.0) * scale

	_hit_chest_deg = _hit_chest_deg.clamp(Vector3(-40, -36, -30), Vector3(40, 36, 30))
	_hit_head_deg = _hit_head_deg.clamp(Vector3(-45, -38, -30), Vector3(45, 38, 30))
	_hit_arm_l_deg = _hit_arm_l_deg.clamp(Vector3(-45, -40, -40), Vector3(45, 40, 40))
	_hit_arm_r_deg = _hit_arm_r_deg.clamp(Vector3(-45, -40, -40), Vector3(45, 40, 40))


func trigger_suppress_duck(intensity: float = 1.0) -> void:
	_duck_pulse = minf(1.0, _duck_pulse + clampf(intensity, 0.2, 1.0))


func _cache_bones(sk: Skeleton3D) -> void:
	if _bones_cached:
		return
	_bones_cached = true
	_spine_idx = sk.find_bone("Spine")
	_chest_idx = sk.find_bone("Chest")
	_upper_chest_idx = sk.find_bone("UpperChest")
	_neck_idx = sk.find_bone("Neck")
	_head_idx = sk.find_bone("Head")
	_ua_r_idx = sk.find_bone("RightUpperArm")
	_ua_l_idx = sk.find_bone("LeftUpperArm")
	_la_l_idx = sk.find_bone("LeftLowerArm")
	_lh_l_idx = sk.find_bone("LeftHand")
	_sh_l_idx = sk.find_bone("LeftShoulder")
	_la_r_idx = sk.find_bone("RightLowerArm")
	_la_l2_idx = sk.find_bone("LeftLowerArm")
	_rh_l_idx = sk.find_bone("LeftHand")
	_rh_r_idx = sk.find_bone("RightHand")
	_fingers_r = _collect_fingers(sk, "R", GRIP_RIGHT)
	_fingers_l = _collect_fingers(sk, "L", GRIP_LEFT)


func _process_modification_with_delta(delta: float) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	_cache_bones(sk)
	var paused_now := Engine.time_scale <= 0.0001 or (is_inside_tree() and get_tree().paused)
	var dt := 0.0 if paused_now else maxf(0.0, delta)

	# 0a. Per-unit randomized subtle breathing variation (desynchronizes idle squads)
	if breathe_weight > 0.01 and breathe_amp_deg > 0.01:
		breathe_phase = fmod(breathe_phase + dt * breathe_rate, TAU)
		var b_sin := sin(breathe_phase) * breathe_amp_deg * clampf(breathe_weight, 0.0, 1.0)
		if _chest_idx >= 0:
			var cb0 := sk.get_bone_global_pose(_chest_idx).basis
			_rotate_bone_global(sk, _chest_idx, Quaternion(-cb0.x.normalized(), deg_to_rad(b_sin * 0.85)), 1.0)
		if _head_idx >= 0:
			var hb0 := sk.get_bone_global_pose(_head_idx).basis
			_rotate_bone_global(sk, _head_idx, Quaternion(-hb0.x.normalized(), deg_to_rad(-b_sin * 0.35)), 1.0)

	# 0. Tactical Peek & Flank Lean (runs before recoil/hit/IK so IK tracks final weapon position)
	_peek_cur = _peek_cur.lerp(peek_target, clampf(dt * 9.0, 0.0, 1.0))
	_flank_cur = lerpf(_flank_cur, clampf(flank_lean, 0.0, 1.0), clampf(dt * 7.0, 0.0, 1.0))
	_flank_head_cur = lerpf(_flank_head_cur, clampf(flank_head_yaw_deg, -40.0, 40.0), clampf(dt * 8.0, 0.0, 1.0))
	if absf(_peek_cur.x) > 0.01 or _peek_cur.y > 0.01:
		_apply_peek_lean(sk, _peek_cur * peek_gain)
	if _flank_cur > 0.01:
		_apply_flank_lean(sk, _flank_cur, _flank_head_cur)

	# 1. Suppression duck / flinch (subtle hunch + head tuck without dropping weapon)
	var duck_w := clampf((_duck_pulse * 0.85 + maxf(0.0, suppress_level - 0.45) * 0.75) * suppress_gain, 0.0, 1.35)
	if duck_w > 0.01:
		_apply_suppress_duck(sk, duck_w)
	if _duck_pulse > 0.005:
		_duck_pulse *= exp(-dt * _duck_decay)
		if _duck_pulse < 0.005:
			_duck_pulse = 0.0

	# 2. Additive hit reaction impulses
	if _hit_chest_deg.length_squared() > 0.05 or _hit_head_deg.length_squared() > 0.05 or _hit_arm_l_deg.length_squared() > 0.05 or _hit_arm_r_deg.length_squared() > 0.05:
		_apply_hit_impulse(sk)
		var decay := exp(-dt * _hit_decay)
		_hit_chest_deg *= decay
		_hit_head_deg *= decay
		_hit_arm_l_deg *= decay
		_hit_arm_r_deg *= decay

	# 3. Stacking additive burst recoil
	if _recoil_deg > 0.01:
		_apply_recoil(sk, _recoil_deg)
		_recoil_deg *= exp(-dt * _recoil_decay)
		if _recoil_deg < 0.01:
			_recoil_deg = 0.0

	# 3b. Fingers wrap the weapon (rotations are local to each finger bone, so order vs the arm IK is irrelevant)
	var gk := clampf(dt * grip_rate, 0.0, 1.0)
	_grip_r = lerpf(_grip_r, grip_right_target, gk)
	_grip_l = lerpf(_grip_l, grip_left_target, gk)
	_shape_right_arm(sk)
	_apply_finger_curl(sk, _fingers_r, _grip_r)
	_apply_finger_curl(sk, _fingers_l, _grip_l)

	# 4. Left-arm 2-bone IK onto weapon Foregrip marker (runs last so it tracks final chest/recoil pose)
	if ik_weight > 0.001 and foregrip_target != null and is_instance_valid(foregrip_target) and foregrip_target.is_inside_tree():
		_solve_left_arm_ik(sk, clampf(ik_weight, 0.0, 1.0))
		var lroll := wrist_roll_left_deg * _grip_l * clampf(ik_weight, 0.0, 1.0)
		_roll_bone_local_y(sk, _la_l2_idx, lroll * wrist_roll_forearm_share)
		_roll_bone_local_y(sk, _rh_l_idx, lroll * (1.0 - wrist_roll_forearm_share))
	elif _left_arm_stretched and _ua_l_idx >= 0:
		_set_left_arm_stretch(sk, 1.0)

	# 5. Surrender: both arms up (overrides the animated arm pose)
	if hands_up_delay > 0.0:
		hands_up_delay = maxf(0.0, hands_up_delay - dt)
	elif dt > 0.0:
		_hands_up = move_toward(_hands_up, clampf(hands_up_target, 0.0, 1.0), dt * HANDS_UP_RATE)
	if _hands_up > 0.001:
		_apply_hands_up(sk, _hands_up)


## Torso frame from the current pose: up = chest Y, side = right -> left shoulder, forward = side x up (checked with
## the toes so the sign does not depend on the rig). Each arm bone is turned so its Y axis points along the target.
func _apply_hands_up(sk: Skeleton3D, w: float) -> void:
	if _chest_idx < 0 or _ua_l_idx < 0 or _ua_r_idx < 0:
		return
	var up := sk.get_bone_global_pose(_chest_idx).basis.y.normalized()
	var side_l := sk.get_bone_global_pose(_ua_l_idx).origin - sk.get_bone_global_pose(_ua_r_idx).origin
	side_l = (side_l - up * side_l.dot(up)).normalized()
	var fwd := side_l.cross(up).normalized()
	var toes := sk.find_bone("LeftToes")
	var foot := sk.find_bone("LeftFoot")
	if toes >= 0 and foot >= 0 and (sk.get_bone_global_pose(toes).origin - sk.get_bone_global_pose(foot).origin).dot(fwd) < 0.0:
		fwd = -fwd
	# forearms / hands follow true vertical so they stay upright even when the torso hunches
	var world_up := (sk.global_basis.inverse() * Vector3.UP).normalized() if sk.is_inside_tree() else up
	for side in [1.0, -1.0]:
		var sx: Vector3 = side_l * float(side)
		var chain := [_ua_l_idx, _la_l_idx, _lh_l_idx] if side > 0.0 else [_ua_r_idx, _la_r_idx, _rh_r_idx]
		var dirs := [HANDS_UP_UPPER, HANDS_UP_LOWER, HANDS_UP_HAND]
		for i in chain.size():
			var bi: int = chain[i]
			if bi < 0:
				continue
			var d: Vector3 = dirs[i]
			var u := up if i == 0 else world_up
			var target := (sx * d.x + u * d.y + fwd * d.z).normalized()
			var cur := sk.get_bone_global_pose(bi).basis.y.normalized()
			if cur.dot(target) > 0.9999:
				continue
			_rotate_bone_global(sk, bi, Quaternion(cur, target), w)


func _apply_peek_lean(sk: Skeleton3D, peek: Vector2) -> void:
	# peek.x: lateral lean (-1 left, +1 right); peek.y: rise upright over low cover (0..1)
	var chest_deg := Vector3(13.0 * peek.y, -8.0 * peek.x, -16.0 * peek.x)
	if _spine_idx >= 0:
		var sb := sk.get_bone_global_pose(_spine_idx).basis
		_rotate_bone_global(sk, _spine_idx, _euler_deg_basis(sb, chest_deg * 0.40), 1.0)
	if _chest_idx >= 0:
		var cb := sk.get_bone_global_pose(_chest_idx).basis
		_rotate_bone_global(sk, _chest_idx, _euler_deg_basis(cb, chest_deg * 0.60), 1.0)
	if _head_idx >= 0 and absf(peek.x) > 0.01:
		var hb := sk.get_bone_global_pose(_head_idx).basis
		_rotate_bone_global(sk, _head_idx, _euler_deg_basis(hb, Vector3(0.0, 4.0 * peek.x, 8.0 * peek.x)), 1.0)


func _apply_flank_lean(sk: Skeleton3D, lean: float, head_yaw_deg: float) -> void:
	if _chest_idx >= 0:
		var cb := sk.get_bone_global_pose(_chest_idx).basis
		_rotate_bone_global(sk, _chest_idx, _euler_deg_basis(cb, Vector3(-flank_lean_deg * lean, 0.0, 0.0)), 1.0)
	if _neck_idx >= 0 and absf(head_yaw_deg) > 0.5:
		var nb := sk.get_bone_global_pose(_neck_idx).basis
		_rotate_bone_global(sk, _neck_idx, _euler_deg_basis(nb, Vector3(0.0, head_yaw_deg * 0.4 * lean, 0.0)), 1.0)
	if _head_idx >= 0 and absf(head_yaw_deg) > 0.5:
		var hb := sk.get_bone_global_pose(_head_idx).basis
		_rotate_bone_global(sk, _head_idx, _euler_deg_basis(hb, Vector3(0.0, head_yaw_deg * 0.6 * lean, 0.0)), 1.0)


func _apply_suppress_duck(sk: Skeleton3D, w: float) -> void:
	# Hunch forward slightly & tuck chin into chest/shoulders
	if _chest_idx >= 0:
		var cb := sk.get_bone_global_pose(_chest_idx).basis
		_rotate_bone_global(sk, _chest_idx, Quaternion(-cb.x.normalized(), deg_to_rad(-9.0 * w)), 1.0)
	if _upper_chest_idx >= 0:
		var ucb := sk.get_bone_global_pose(_upper_chest_idx).basis
		_rotate_bone_global(sk, _upper_chest_idx, Quaternion(-ucb.x.normalized(), deg_to_rad(-8.0 * w)), 1.0)
	if _head_idx >= 0:
		var hb := sk.get_bone_global_pose(_head_idx).basis
		_rotate_bone_global(sk, _head_idx, Quaternion(-hb.x.normalized(), deg_to_rad(10.0 * w)), 1.0)


func _apply_hit_impulse(sk: Skeleton3D) -> void:
	if _chest_idx >= 0 and _hit_chest_deg.length_squared() > 0.02:
		var cb := sk.get_bone_global_pose(_chest_idx).basis
		var q := _euler_deg_basis(cb, _hit_chest_deg * 0.45)
		_rotate_bone_global(sk, _chest_idx, q, 1.0)
	if _upper_chest_idx >= 0 and _hit_chest_deg.length_squared() > 0.02:
		var ucb := sk.get_bone_global_pose(_upper_chest_idx).basis
		var q := _euler_deg_basis(ucb, _hit_chest_deg * 0.55)
		_rotate_bone_global(sk, _upper_chest_idx, q, 1.0)
	if _head_idx >= 0 and _hit_head_deg.length_squared() > 0.02:
		var hb := sk.get_bone_global_pose(_head_idx).basis
		_rotate_bone_global(sk, _head_idx, _euler_deg_basis(hb, _hit_head_deg), 1.0)
	if _ua_l_idx >= 0 and _hit_arm_l_deg.length_squared() > 0.02:
		var lb := sk.get_bone_global_pose(_ua_l_idx).basis
		_rotate_bone_global(sk, _ua_l_idx, _euler_deg_basis(lb, _hit_arm_l_deg), 1.0)
	if _ua_r_idx >= 0 and _hit_arm_r_deg.length_squared() > 0.02:
		var rb := sk.get_bone_global_pose(_ua_r_idx).basis
		_rotate_bone_global(sk, _ua_r_idx, _euler_deg_basis(rb, _hit_arm_r_deg), 1.0)


static func _euler_deg_basis(b: Basis, deg_vec: Vector3) -> Quaternion:
	# x: pitch back around -b.x, y: yaw around +b.y, z: roll around +b.z
	var qx := Quaternion(-b.x.normalized(), deg_to_rad(deg_vec.x))
	var qy := Quaternion(b.y.normalized(), deg_to_rad(deg_vec.y))
	var qz := Quaternion(b.z.normalized(), deg_to_rad(deg_vec.z))
	return (qy * qx * qz).normalized()


func _apply_recoil(sk: Skeleton3D, kick_deg: float) -> void:
	var pitch_axis := Vector3.LEFT
	if _chest_idx >= 0:
		var cb := sk.get_bone_global_pose(_chest_idx).basis
		pitch_axis = -cb.x.normalized()
		_rotate_bone_global(sk, _chest_idx, Quaternion(pitch_axis, deg_to_rad(kick_deg * 0.32)), 1.0)
	if _upper_chest_idx >= 0:
		_rotate_bone_global(sk, _upper_chest_idx, Quaternion(pitch_axis, deg_to_rad(kick_deg * 0.55)), 1.0)
	if _ua_r_idx >= 0:
		_rotate_bone_global(sk, _ua_r_idx, Quaternion(pitch_axis, deg_to_rad(kick_deg * 0.40)), 1.0)
	if _head_idx >= 0:
		_rotate_bone_global(sk, _head_idx, Quaternion(pitch_axis, deg_to_rad(-kick_deg * 0.25)), 1.0)


func _stretch_left_arm(sk: Skeleton3D, t_skel: Vector3, w: float) -> void:
	var p_s := sk.get_bone_global_pose(_ua_l_idx).origin
	var l1 := p_s.distance_to(sk.get_bone_global_pose(_la_l_idx).origin)
	var l2 := sk.get_bone_global_pose(_la_l_idx).origin.distance_to(sk.get_bone_global_pose(_lh_l_idx).origin)
	var reach := (l1 + l2) * 0.985
	var k := clampf((t_skel - p_s).length() / reach, 1.0, reach_stretch_max)
	k = lerpf(1.0, k, clampf(w, 0.0, 1.0))
	_set_left_arm_stretch(sk, k)


func _set_left_arm_stretch(sk: Skeleton3D, k: float) -> void:
	sk.set_bone_pose_scale(_ua_l_idx, Vector3(1.0, k, 1.0))
	sk.set_bone_pose_scale(_la_l_idx, Vector3.ONE)
	sk.set_bone_pose_scale(_lh_l_idx, Vector3(1.0, 1.0 / k, 1.0))
	_left_arm_stretched = k > 1.0001


## Protracts the left clavicle toward the target so a foregrip slightly out of reach can still be gripped.
func _assist_left_reach(sk: Skeleton3D, t_skel: Vector3, w: float) -> void:
	if _sh_l_idx < 0:
		return
	var g_ua := sk.get_bone_global_pose(_ua_l_idx)
	var l1 := g_ua.origin.distance_to(sk.get_bone_global_pose(_la_l_idx).origin)
	var l2 := sk.get_bone_global_pose(_la_l_idx).origin.distance_to(sk.get_bone_global_pose(_lh_l_idx).origin)
	var reach := (l1 + l2) * 0.985
	var d := t_skel - g_ua.origin
	var excess := d.length() - reach
	if excess <= 0.0:
		return
	var c := sk.get_bone_global_pose(_sh_l_idx).origin
	var r := g_ua.origin - c
	if r.length() < 0.01:
		return
	var r_new := (r + d.normalized() * excess).normalized() * r.length()
	var q := Quaternion(r.normalized(), r_new.normalized())
	var max_rad := deg_to_rad(reach_assist_max_deg)
	if q.get_angle() > max_rad:
		q = Quaternion.IDENTITY.slerp(q, max_rad / q.get_angle())
	_rotate_bone_global(sk, _sh_l_idx, q, w)


func _solve_left_arm_ik(sk: Skeleton3D, w: float) -> void:
	if _ua_l_idx < 0 or _la_l_idx < 0 or _lh_l_idx < 0:
		return
	var t_skel: Vector3 = sk.to_local(foregrip_target.global_position)
	_assist_left_reach(sk, t_skel, w)
	_stretch_left_arm(sk, t_skel, w)
	_solve_two_bone(sk, _ua_l_idx, _la_l_idx, _lh_l_idx, t_skel, Vector3(0.55, -0.75, -0.35), w)


## Pulls the weapon back toward the right shoulder (a shouldered stance: elbow bent instead of arm fully extended),
## keeping the hand's orientation so the grip fit stays valid. This also brings the foregrip within the left arm's reach.
## Right arm: pull the weapon toward the shoulder, then roll the wrist. Both are relative to the animated pose, so the
## result is cached and the work is skipped while the pose is still our own output (animation not rewritten yet).
func _shape_right_arm(sk: Skeleton3D) -> void:
	if _ua_r_idx < 0 or _la_r_idx < 0 or _rh_r_idx < 0:
		return
	var now := [sk.get_bone_pose_rotation(_ua_r_idx), sk.get_bone_pose_rotation(_la_r_idx), sk.get_bone_pose_rotation(_rh_r_idx)]
	if _right_final.size() == 3 and now[0].is_equal_approx(_right_final[0]) and now[1].is_equal_approx(_right_final[1]) and now[2].is_equal_approx(_right_final[2]):
		return
	var roll := wrist_roll_right_deg * _grip_r
	# 1) orientation the hand would have with only the wrist roll applied (this is what the grip fit was made for)
	_apply_right_roll(sk, roll)
	var q_target := sk.get_bone_global_pose(_rh_r_idx).basis.get_rotation_quaternion()
	# 2) start again from the animated pose, pull the arm back, roll, then restore that hand orientation
	sk.set_bone_pose_rotation(_ua_r_idx, now[0])
	sk.set_bone_pose_rotation(_la_r_idx, now[1])
	sk.set_bone_pose_rotation(_rh_r_idx, now[2])
	var pull_w := clampf((_grip_r - 0.2) / 0.8, 0.0, 1.0)
	if right_pull_back > 0.0 and pull_w > 0.001:
		_pull_right_arm(sk, pull_w)
		_apply_right_roll(sk, roll)
		var la_g := sk.get_bone_global_pose(_la_r_idx).basis.get_rotation_quaternion()
		sk.set_bone_pose_rotation(_rh_r_idx, (la_g.inverse() * q_target).normalized())
	else:
		_apply_right_roll(sk, roll)
	_right_final = [sk.get_bone_pose_rotation(_ua_r_idx), sk.get_bone_pose_rotation(_la_r_idx), sk.get_bone_pose_rotation(_rh_r_idx)]


func _apply_right_roll(sk: Skeleton3D, roll: float) -> void:
	var q_la := sk.get_bone_pose_rotation(_la_r_idx) * Quaternion(Vector3.UP, deg_to_rad(roll * wrist_roll_forearm_share))
	var q_h := sk.get_bone_pose_rotation(_rh_r_idx) * Quaternion(Vector3.UP, deg_to_rad(roll * (1.0 - wrist_roll_forearm_share)))
	sk.set_bone_pose_rotation(_la_r_idx, q_la.normalized())
	sk.set_bone_pose_rotation(_rh_r_idx, q_h.normalized())


func _pull_right_arm(sk: Skeleton3D, w: float) -> void:
	if _ua_r_idx < 0 or _la_r_idx < 0 or _rh_r_idx < 0 or right_pull_back <= 0.0 or w < 0.001:
		return
	var g_h := sk.get_bone_global_pose(_rh_r_idx)
	var p_s := sk.get_bone_global_pose(_ua_r_idx).origin
	var q_hand := g_h.basis.get_rotation_quaternion()
	var target := g_h.origin + (p_s - g_h.origin).normalized() * right_pull_back * w
	_solve_two_bone(sk, _ua_r_idx, _la_r_idx, _rh_r_idx, target, Vector3(-0.55, -0.75, -0.35), 1.0)
	var la_q := sk.get_bone_global_pose(_la_r_idx).basis.get_rotation_quaternion()
	sk.set_bone_pose_rotation(_rh_r_idx, (la_q.inverse() * q_hand).normalized())


func _solve_two_bone(sk: Skeleton3D, ua: int, la: int, hand: int, t_skel: Vector3, pole: Vector3, w: float) -> void:
	var g_ua := sk.get_bone_global_pose(ua)
	var g_la := sk.get_bone_global_pose(la)
	var g_lh := sk.get_bone_global_pose(hand)
	var p_s := g_ua.origin
	var p_e := g_la.origin
	var p_h := g_lh.origin
	var l1 := p_s.distance_to(p_e)
	var l2 := p_e.distance_to(p_h)
	if l1 < 0.01 or l2 < 0.01:
		return
	var d := t_skel - p_s
	var dist := clampf(d.length(), absf(l1 - l2) + 0.002, (l1 + l2) * 0.995)
	var u := d.normalized()
	var a := (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist)
	var hgt := sqrt(maxf(0.0, l1 * l1 - a * a))

	var pole_local := pole
	if _chest_idx >= 0:
		pole_local = sk.get_bone_global_pose(_chest_idx).basis * pole_local
	var pv := pole_local - u * pole_local.dot(u)
	if pv.length_squared() < 1e-6:
		pv = Vector3.DOWN - u * Vector3.DOWN.dot(u)
	pv = pv.normalized()

	var e_des := p_s + u * a + pv * hgt
	var t_des := p_s + u * dist

	var q1 := Quaternion((p_e - p_s).normalized(), (e_des - p_s).normalized())
	var q1_w := Quaternion.IDENTITY.slerp(q1, w)
	var p_ua := sk.get_bone_parent(ua)
	var p_ua_q := sk.get_bone_global_pose(p_ua).basis.get_rotation_quaternion() if p_ua >= 0 else Quaternion.IDENTITY
	var new_ua_g := (q1_w * g_ua.basis.get_rotation_quaternion()).normalized()
	sk.set_bone_pose_rotation(ua, (p_ua_q.inverse() * new_ua_g).normalized())

	var new_e := p_s + q1_w * (p_e - p_s)
	var new_la_g0 := (q1_w * g_la.basis.get_rotation_quaternion()).normalized()
	var new_h0 := new_e + q1_w * (p_h - p_e)
	var q2 := Quaternion((new_h0 - new_e).normalized(), (t_des - new_e).normalized())
	var q2_w := Quaternion.IDENTITY.slerp(q2, w)
	var new_la_g := (q2_w * new_la_g0).normalized()
	sk.set_bone_pose_rotation(la, (new_ua_g.inverse() * new_la_g).normalized())


static func _rotate_bone_global(sk: Skeleton3D, b_idx: int, q_world: Quaternion, w: float) -> void:
	var q_weighted := Quaternion.IDENTITY.slerp(q_world, w)
	var p_idx := sk.get_bone_parent(b_idx)
	var p_basis := sk.get_bone_global_pose(p_idx).basis if p_idx >= 0 else Basis.IDENTITY
	var g_basis := sk.get_bone_global_pose(b_idx).basis
	var new_g := (q_weighted * g_basis.get_rotation_quaternion()).normalized()
	var ref_q := p_basis.get_rotation_quaternion()
	sk.set_bone_pose_rotation(b_idx, (ref_q.inverse() * new_g).normalized())
