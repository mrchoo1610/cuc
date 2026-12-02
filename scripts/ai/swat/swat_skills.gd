class_name SwatSkills
extends RefCounted
## Utility-based tactical skills for SWAT bots (Phase 4):
## Frag grenade, Smoke grenade, Flashbang, Breach charge, Sniper overwatch, Coordinated takedown.

enum SkillId {
	NONE,
	FRAG,
	SMOKE,
	FLASHBANG,
	BREACH_CHARGE,
	SNIPER_OVERWATCH,
	COORDINATED_TAKEDOWN,
}


static func can_use(skill_id: SkillId, ctx: Dictionary) -> bool:
	var bot: SquadBot = ctx.get("bot") as SquadBot
	if bot == null or not is_instance_valid(bot) or not bot.is_alive():
		return false
	if bot.bleeding or bot.bandaging or bot.crawling or bot.disarmed or bot.stun_timer > 0.0:
		return false

	var target_pos: Vector3 = ctx.get("target_pos", Vector3.ZERO)
	var dist := bot.global_position.distance_to(target_pos)
	var proj_parent: Node = ctx.get("projectile_parent")

	match skill_id:
		SkillId.FRAG:
			if bot.frags_left <= 0 or proj_parent == null:
				return false
			if dist < 4.5 or dist > 24.0:
				return false
			return frag_plan(bot, target_pos) != FRAG_NO_THROW
		SkillId.SMOKE:
			if bot.smokes_left <= 0 or proj_parent == null:
				return false
			return dist >= 3.5 and dist <= 22.0
		SkillId.FLASHBANG:
			if bot.flashbangs_left <= 0 or proj_parent == null:
				return false
			if dist < 3.0 or dist > 17.5:
				return false
			return not _ally_near(bot, target_pos, 3.0)
		SkillId.BREACH_CHARGE:
			var door: Door = ctx.get("door") as Door
			if bot.breach_charges_left <= 0 or door == null or not is_instance_valid(door):
				return false
			return door.is_closed() and bot.global_position.distance_to(door.door_pos) <= 3.5
		SkillId.SNIPER_OVERWATCH:
			return bot.role == SquadBot.Role.MARKSMAN
		SkillId.COORDINATED_TAKEDOWN:
			var coord: SquadCoordinator = ctx.get("coordinator") as SquadCoordinator
			var tgt: SquadBot = ctx.get("target_bot") as SquadBot
			return coord != null and tgt != null and is_instance_valid(tgt) and tgt.is_alive()
	return false


static func utility(skill_id: SkillId, ctx: Dictionary, weights: Dictionary = {}) -> float:
	if not can_use(skill_id, ctx):
		return -1.0
	var bot: SquadBot = ctx.get("bot") as SquadBot
	var frag_bias := float(weights.get("frag_bias", 0.6))
	var smoke_bias := float(weights.get("smoke_bias", 0.5))
	var flash_bias := float(weights.get("flash_bias", 0.7))

	match skill_id:
		SkillId.FRAG:
			var count := int(ctx.get("enemies_near_target", 1))
			var in_cov := 0.35 if bool(ctx.get("in_cover_target", false)) else 0.0
			var pinned := 0.35 if bot.suppression >= 0.45 else 0.0
			return frag_bias * (0.45 + 0.30 * float(count) + in_cov + pinned)
		SkillId.SMOKE:
			var exposed := 0.55 if bool(ctx.get("exposed_to_tower", false)) else 0.15
			var sup := bot.suppression * 0.6
			return smoke_bias * (exposed + sup)
		SkillId.FLASHBANG:
			var breach := 0.5 if bool(ctx.get("is_room_entry", false)) else 0.2
			return flash_bias * (0.5 + breach)
		SkillId.BREACH_CHARGE:
			return 1.2
		SkillId.SNIPER_OVERWATCH:
			return 0.8 if bool(ctx.get("has_overwatch_pos", false)) else 0.2
		SkillId.COORDINATED_TAKEDOWN:
			return 0.75 if bool(ctx.get("stealth_mode", false)) else 0.25
	return 0.0


static func execute(skill_id: SkillId, ctx: Dictionary) -> bool:
	if not can_use(skill_id, ctx):
		return false
	var bot: SquadBot = ctx.get("bot") as SquadBot
	var target_pos: Vector3 = ctx.get("target_pos", Vector3.ZERO)
	var proj_parent: Node = ctx.get("projectile_parent")
	var bm: Node = ctx.get("battle_manager")
	var vfx_parent: Node = ctx.get("vfx_parent", proj_parent)
	var start_pos := bot.global_position + Vector3(0.0, 1.45, 0.0)

	match skill_id:
		SkillId.FRAG:
			var lob := frag_plan(bot, target_pos) == FRAG_LOB
			FragGrenade.launch(proj_parent, start_pos, target_pos + Vector3(0.0, 0.25, 0.0), bot, bot.team, bm, vfx_parent, lob)
			bot.frags_left -= 1
			return true
		SkillId.SMOKE:
			SmokeGrenade.launch(proj_parent, start_pos, target_pos + Vector3(0.0, 0.25, 0.0), bot, bot.team, bm, vfx_parent)
			bot.smokes_left -= 1
			return true
		SkillId.FLASHBANG:
			Flashbang.launch(proj_parent, start_pos, target_pos + Vector3(0.0, 0.25, 0.0), bot, bot.team, bm, vfx_parent)
			bot.flashbangs_left -= 1
			return true
		SkillId.BREACH_CHARGE:
			var door: Door = ctx.get("door") as Door
			BreachCharge.plant(proj_parent, door, bot, bm, vfx_parent, 0.85)
			bot.breach_charges_left -= 1
			return true
		SkillId.COORDINATED_TAKEDOWN:
			var coord: SquadCoordinator = ctx.get("coordinator") as SquadCoordinator
			var tgt: SquadBot = ctx.get("target_bot") as SquadBot
			coord.request_sync_shot(bot, tgt)
			return true
	return false


static func _ally_near(bot: SquadBot, pos: Vector3, radius: float) -> bool:
	var tree := bot.get_tree()
	if tree == null:
		return false
	for node in SquadBot.get_all_bots(tree):
		if node is SquadBot and (node as SquadBot).team == bot.team and (node as SquadBot).is_alive():
			if (node as SquadBot).global_position.distance_to(pos) < radius:
				return true
	return false


const FRAG_NO_THROW := 0
const FRAG_FLAT := 1
const FRAG_LOB := 2


## Simulates the throw (flat first, then lob): it must detonate within LOB_MAX_DRIFT of the target and no ally may be
## exposed to the blast at the predicted point (radius FRAG_RADIUS, walls block it, like FragGrenade._detonate).
static func frag_plan(bot: SquadBot, target_pos: Vector3) -> int:
	if not bot.is_inside_tree():
		return FRAG_NO_THROW
	var space := bot.get_world_3d().direct_space_state
	var start := bot.global_position + Vector3(0.0, 1.45, 0.0)
	var tgt := target_pos + Vector3(0.0, 0.25, 0.0)
	for mode in [FRAG_FLAT, FRAG_LOB]:
		var p := FragGrenade.predict_detonation(space, start, tgt, mode == FRAG_LOB)
		if Vector2(p.x - target_pos.x, p.z - target_pos.z).length() > FragGrenade.LOB_MAX_DRIFT:
			continue
		if _ally_exposed(bot, p, FragGrenade.FRAG_RADIUS + 0.5):
			return FRAG_NO_THROW
		return mode
	return FRAG_NO_THROW


## A living ally within `radius` of `pos` with no wall between (same raycast as FragGrenade._detonate). The thrower counts too.
static func _ally_exposed(bot: SquadBot, pos: Vector3, radius: float) -> bool:
	var tree := bot.get_tree()
	if tree == null:
		return false
	var space := bot.get_world_3d().direct_space_state
	var origin := pos + Vector3(0.0, 0.35, 0.0)
	for node in SquadBot.get_all_bots(tree):
		if not (node is SquadBot):
			continue
		var ally := node as SquadBot
		if ally.team != bot.team or not ally.is_alive():
			continue
		if ally.global_position.distance_to(pos) >= radius:
			continue
		var q := PhysicsRayQueryParameters3D.create(origin, ally.global_position + Vector3(0.0, 1.0, 0.0))
		q.collision_mask = FragGrenade.ENV_BIT
		if space.intersect_ray(q).is_empty():
			return true
	return false
