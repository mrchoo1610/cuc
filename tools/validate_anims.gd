extends SceneTree
## Animation validator (Phase 0). Fails (exit code 1) when the animator would play a missing clip.
##   Godot --headless --path . --script tools/validate_anims.gd
## Checks, for every unit model:
##   1. every animation name the animator needs exists in the shared library
##   2. loop mode matches intent (looping states loop, one-shots do not)
##   3. every AnimationNodeAnimation inside the built AnimationTree resolves to a valid clip
##   4. every animation track resolves to a bone/node of the unit skeleton
##   5. clip lengths vs gameplay timers (reload, stumble, stun, dodge) are cross-checked

const UNITS := {
	"swat": "res://assets/models/units/swat.glb",
	"soldier": "res://assets/models/units/soldier.glb",
}

const GAMEPLAY_TIMERS := {
	"Rifle_Reload": ["reload_duration", 1.75, 1.0],
	"Stumble_Leg": ["stumble_timer", 0.65, 1.0],
	"Stun_Helmet": ["stun_timer", 1.20, 1.0],
	"Disarm_Drop": ["disarm_drop", 0.55, 1.0],
	"Dodge_Left": ["_dodge_timer", 0.65, 2.0],
	"Dodge_Right": ["_dodge_timer", 0.65, 2.0],
	"Crouch_Enter": ["cover crouch", 0.42, 2.0],
	"Crouch_Exit": ["cover exit", 0.42, 2.0],
	"Bandage_Enter": ["bandage enter", 0.45, 1.0],
	"Bandage_Exit": ["bandage exit", 0.45, 1.0],
	"Crawl_Enter": ["crawl transition", 2.13, 1.0],
}

var _errors := 0
var _warnings := 0


func _fail(msg: String) -> void:
	_errors += 1
	print("FAIL  ", msg)


func _warn(msg: String) -> void:
	_warnings += 1
	print("WARN  ", msg)


func _audit_tree_node(node: AnimationNode, lib: AnimationLibrary, node_path: String, checked: Dictionary) -> void:
	if node is AnimationNodeAnimation:
		var an := node as AnimationNodeAnimation
		var anim_name := String(an.animation)
		checked[node_path] = anim_name
		if not lib.has_animation(anim_name):
			_fail("AnimationTree node '%s' references missing animation '%s'" % [node_path, anim_name])
		elif lib.get_animation(anim_name).length <= 0.0:
			_fail("AnimationTree node '%s' references zero-length animation '%s'" % [node_path, anim_name])
	elif node is AnimationNodeStateMachine:
		var sm := node as AnimationNodeStateMachine
		for child_name in sm.get_node_list():
			_audit_tree_node(sm.get_node(child_name), lib, "%s/%s" % [node_path, child_name], checked)
	elif node is AnimationNodeBlendTree:
		var bt := node as AnimationNodeBlendTree
		for child_name in bt.get_node_list():
			_audit_tree_node(bt.get_node(child_name), lib, "%s/%s" % [node_path, child_name], checked)
	elif node is AnimationNodeBlendSpace2D:
		var bs := node as AnimationNodeBlendSpace2D
		for i in bs.get_blend_point_count():
			_audit_tree_node(bs.get_blend_point_node(i), lib, "%s[pt%d]" % [node_path, i], checked)
	elif node is AnimationNodeBlendSpace1D:
		var bs1 := node as AnimationNodeBlendSpace1D
		for i in bs1.get_blend_point_count():
			_audit_tree_node(bs1.get_blend_point_node(i), lib, "%s[pt%d]" % [node_path, i], checked)


func _initialize() -> void:
	var lib: AnimationLibrary = BotAnimator.get_library()
	print("== names / loop modes ==")
	for n in BotAnimator.required_animations():
		if not lib.has_animation(n):
			_fail("missing animation '%s'" % n)
			continue
		var anim := lib.get_animation(n)
		var wants_loop := BotAnimator.is_loop_animation(n)
		var is_loop := anim.loop_mode != Animation.LOOP_NONE
		if wants_loop != is_loop:
			_fail("'%s' loop mismatch (wants %s, has %s)" % [n, wants_loop, is_loop])
	print("%d clips checked" % BotAnimator.required_animations().size())

	print("== AnimationTree node audit ==")
	var tree_inst := (load(UNITS["swat"]) as PackedScene).instantiate() as Node3D
	root.add_child(tree_inst)
	var animator := BotAnimator.new()
	animator.bind(tree_inst)
	var tree := animator.get_animation_tree()
	if tree == null or tree.tree_root == null:
		_fail("BotAnimator failed to build AnimationTree")
	else:
		var checked := {}
		_audit_tree_node(tree.tree_root, lib, "root", checked)
		print("%d AnimationTree leaf clips verified" % checked.size())
	tree_inst.queue_free()

	print("== tracks vs skeleton ==")
	for unit_name in UNITS:
		var inst: Node3D = (load(UNITS[unit_name]) as PackedScene).instantiate()
		root.add_child(inst)
		var sks := inst.find_children("*", "Skeleton3D", true, false)
		if sks.is_empty():
			_fail("%s: no Skeleton3D" % unit_name)
			continue
		var sk := sks[0] as Skeleton3D
		var bad := 0
		for n in BotAnimator.required_animations():
			if not lib.has_animation(n):
				continue
			var anim := lib.get_animation(n)
			for i in anim.get_track_count():
				var path := String(anim.track_get_path(i))
				var colon := path.find(":")
				if colon < 0:
					continue
				var bone := path.substr(colon + 1)
				if bone.contains("/"):
					continue
				if bone.begins_with("DEF-f_") or bone.begins_with("DEF-thumb"):
					continue
				if sk.find_bone(bone) < 0:
					bad += 1
					if bad <= 5:
						_warn("%s: '%s' track '%s' has no bone" % [unit_name, n, path])
		if bad > 0:
			_warn("%s: %d unresolved tracks in total" % [unit_name, bad])
		else:
			print("%s: all tracks resolve" % unit_name)
		inst.queue_free()

	print("== gameplay timer cross-check ==")
	var reload_len := lib.get_animation("Rifle_Reload").length if lib.has_animation("Rifle_Reload") else -1.0
	var exp_reload: float = float(BotAnimator.default_tuning().reload_clip_length)
	print("Rifle_Reload clip %.2fs, tuning.reload_clip_length %.2fs (scaled at runtime by reload_total)" % [reload_len, exp_reload])
	if absf(reload_len - exp_reload) > 0.05:
		_fail("tuning.reload_clip_length does not match the Rifle_Reload clip length")
	for clip_name in GAMEPLAY_TIMERS:
		if not lib.has_animation(clip_name):
			continue
		var info: Array = GAMEPLAY_TIMERS[clip_name]
		var clip_len := lib.get_animation(clip_name).length
		var timer_val: float = float(info[1])
		var scale_val: float = float(info[2])
		var effective_len := clip_len / maxf(0.01, scale_val)
		var ratio := effective_len / maxf(0.01, timer_val)
		print("  %-14s clip=%.2fs (x%.1f=%.2fs) vs %-16s=%.2fs (ratio=%.2fx)" % [clip_name, clip_len, scale_val, effective_len, info[0], timer_val, ratio])
		if absf(ratio - 1.0) > 0.20:
			_warn("%s effective length (%.2fs) differs from %s (%.2fs)" % [clip_name, effective_len, info[0], timer_val])

	print("RESULT errors=%d warnings=%d" % [_errors, _warnings])
	quit(1 if _errors > 0 else 0)
