class_name AmmoLogistics
extends RefCounted
## Pure helpers for ammunition sharing between teammates and scavenging dead teammates' magazines (Phase 9, P9.14).
## No scene access: SquadBot gathers the candidate data and applies the result.

const SHARE_TIME := 2.0 ## seconds both bots stand still (no firing) while a magazine changes hands
const SHARE_COOLDOWN := 8.0 ## seconds before the same bot may share / scavenge again
const SCAV_LOOT_TIME := 2.5 ## seconds spent next to a corpse to take its magazines
const SCAV_TIMEOUT := 15.0 ## give up a scavenge trip after this long
const SCAV_ABORT_COOLDOWN := 6.0
const CHECK_INTERVAL := 1.0
const SAFE_SUPPRESSION := 0.4
const SAFE_FIRE_WINDOW := 2.0
const ARRIVE_DIST := 1.2


## True when the bot carries less than one full magazine (rounds in the weapon included).
static func is_low(primary_rounds: int, mag_size: int) -> bool:
	return primary_rounds < mag_size


## Splits rounds into magazines of at most mag_size (60/30 -> [30, 30]; 45/30 -> [30, 15]; 7/30 -> [7]; <= 0 -> []).
static func split_rounds(rounds: int, mag_size: int) -> Array[int]:
	var out: Array[int] = []
	if rounds <= 0 or mag_size <= 0:
		return out
	var left := rounds
	while left > 0:
		var n := mini(left, mag_size)
		out.append(n)
		left -= n
	return out


## cands: [{"dist", "spares", "rounds", "caliber_ok", "safe"}]. Index of the valid donor with the most rounds (tie: nearer), or -1.
static func pick_donor(cands: Array, max_d: float) -> int:
	var best := -1
	for i in cands.size():
		var c: Dictionary = cands[i]
		if float(c["dist"]) > max_d or int(c["spares"]) < 2 or not bool(c["caliber_ok"]) or not bool(c["safe"]):
			continue
		if best < 0:
			best = i
			continue
		var b: Dictionary = cands[best]
		if int(c["rounds"]) > int(b["rounds"]) or (int(c["rounds"]) == int(b["rounds"]) and float(c["dist"]) < float(b["dist"])):
			best = i
	return best


## cands: [{"dist", "rounds", "caliber_ok", "claimed"}]. Index of the nearest valid corpse, or -1.
static func pick_corpse(cands: Array, max_d: float) -> int:
	var best := -1
	for i in cands.size():
		var c: Dictionary = cands[i]
		if float(c["dist"]) > max_d or int(c["rounds"]) <= 0 or not bool(c["caliber_ok"]) or bool(c["claimed"]):
			continue
		if best < 0 or float(c["dist"]) < float((cands[best] as Dictionary)["dist"]):
			best = i
	return best
