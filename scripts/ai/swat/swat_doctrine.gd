class_name SwatDoctrine
extends Resource
## Trainable tactical genome for SWAT Camp Raid (Phase 5/6).
## All parameters have explicit [min, max] ranges and round-trip cleanly via to_vector() / from_vector().

# Planner
@export_range(0.0, 5.0) var w_stealth := 1.5
@export_range(0.0, 5.0) var w_risk := 1.0
@export_range(0.0, 5.0) var w_time := 0.3
@export_range(0.0, 5.0) var w_obj := 1.0

# Tactical
@export_range(3.0, 15.0) var bound_length := 8.0
@export_range(1.5, 6.0) var formation_spacing := 3.0
@export_range(0.0, 1.0) var aggression := 0.5
@export_range(0.0, 1.0) var suppress_bias := 0.5
@export_range(1.0, 8.0) var peel_threshold := 4.0
@export_range(0.0, 1.0) var abort_casualty_ratio := 0.75

# Skill utilities
@export_range(0.0, 3.0) var u_flash := 1.0
@export_range(0.0, 3.0) var u_frag := 1.0
@export_range(0.0, 3.0) var u_smoke := 1.0
@export_range(4.0, 20.0) var frag_min_targets_x2 := 4.0
@export_range(0.0, 1.0) var stealth_patience := 0.6

# Targeting
@export_range(0.0, 3.0) var prio_officer := 1.5
@export_range(0.0, 3.0) var prio_threat_ally := 2.0

# Elevated targets (Phase 9 B3); 0 = off. Appended at the end of GENES to keep old vectors readable.
## Extra target score for visible enemies when the bot stands on elevation (tower top).
@export_range(0.0, 30.0) var elev_priority := 0.0
## Max seconds the gate drill waits for elevated threats to go quiet before the smoke/rush.
@export_range(0.0, 20.0) var elev_suppress_time := 0.0

# Ammunition logistics (Phase 9 P9.14); 0 = off.
## Max distance (m) to a teammate who hands over a spare magazine when this bot is low on ammo.
@export_range(0.0, 8.0) var ammo_share_range := 0.0
## Max distance (m) to a dead teammate whose magazines a low-ammo bot goes to collect.
@export_range(0.0, 20.0) var ammo_scav_range := 0.0

# Rear guard at the room door (Phase 9 P9.15 D2'); 0 = off.
## Radius (m) around the outer door point to find cover for one rear-guard member during APPROACH/STACK/BREACH_FLASH.
@export_range(0.0, 15.0) var rear_guard_r := 0.0

# Courtyard clean-up before a room drill (Phase 9 P9.16 D4); 0 = off.
## Max seconds of a yard SECURE (hold cover, return fire) before a team starts a room drill with known threats in the courtyard.
@export_range(0.0, 30.0) var yard_secure_max := 0.0

# Room choice by exposure (Phase 9 P9.17 B2); 0 = off (nearest room).
## Equivalent metres added to a room's distance for each known threat that can see the route to its door.
@export_range(0.0, 30.0) var w_exposure := 0.0

const GENES: Array = [
	["w_stealth", 0.0, 5.0],
	["w_risk", 0.0, 5.0],
	["w_time", 0.0, 5.0],
	["w_obj", 0.0, 5.0],
	["bound_length", 3.0, 15.0],
	["formation_spacing", 1.5, 6.0],
	["aggression", 0.0, 1.0],
	["suppress_bias", 0.0, 1.0],
	["peel_threshold", 1.0, 8.0],
	["abort_casualty_ratio", 0.0, 1.0],
	["u_flash", 0.0, 3.0],
	["u_frag", 0.0, 3.0],
	["u_smoke", 0.0, 3.0],
	["frag_min_targets_x2", 4.0, 20.0],
	["stealth_patience", 0.0, 1.0],
	["prio_officer", 0.0, 3.0],
	["prio_threat_ally", 0.0, 3.0],
	["elev_priority", 0.0, 30.0],
	["elev_suppress_time", 0.0, 20.0],
	["ammo_share_range", 0.0, 8.0],
	["ammo_scav_range", 0.0, 20.0],
	["rear_guard_r", 0.0, 15.0],
	["yard_secure_max", 0.0, 30.0],
	["w_exposure", 0.0, 30.0],
]


static func dim() -> int:
	return GENES.size()


func to_vector() -> PackedFloat32Array:
	var v := PackedFloat32Array()
	v.resize(GENES.size())
	for i in GENES.size():
		var g: Array = GENES[i]
		var val := float(get(g[0]))
		var lo := float(g[1])
		var hi := float(g[2])
		v[i] = clampf((val - lo) / (hi - lo), 0.0, 1.0)
	return v


static func from_vector(v: PackedFloat32Array) -> SwatDoctrine:
	var d := SwatDoctrine.new()
	var n := mini(v.size(), GENES.size())
	for i in n:
		var g: Array = GENES[i]
		var lo := float(g[1])
		var hi := float(g[2])
		var x := clampf(v[i], 0.0, 1.0)
		d.set(g[0], lerpf(lo, hi, x))
	return d


## Parses "name:value,name2:value2" into {name: float}. Malformed entries (no ':', empty name, non-numeric value) are skipped.
static func parse_overrides(s: String) -> Dictionary:
	var out := {}
	for part in s.split(",", false):
		var kv := part.strip_edges().split(":")
		if kv.size() != 2:
			continue
		var key := kv[0].strip_edges()
		var val := kv[1].strip_edges()
		if key.is_empty() or not val.is_valid_float():
			continue
		out[key] = val.to_float()
	return out


## Applies {gene: value} overrides, clamping each value to the gene's range. Returns one error string per unknown gene
## (unknown genes are not applied).
func apply_overrides(d: Dictionary) -> PackedStringArray:
	var errors := PackedStringArray()
	for key in d:
		var found := false
		for g in GENES:
			if g[0] == str(key):
				set(g[0], clampf(float(d[key]), float(g[1]), float(g[2])))
				found = true
				break
		if not found:
			errors.append("unknown gene: %s" % str(key))
	return errors


func planner_weights() -> Dictionary:
	return {
		"w_stealth": w_stealth,
		"w_risk": w_risk,
		"w_time": w_time,
		"w_obj": w_obj,
	}


func skill_weights() -> Dictionary:
	return {
		"frag_bias": u_frag * 0.6,
		"smoke_bias": u_smoke * 0.5,
		"flash_bias": u_flash * 0.7,
	}


static func compute_fitness(res: Dictionary) -> float:
	var win := 1.0 if bool(res.get("win", false)) else 0.0
	var kia := float(res.get("swat_kia", 0))
	var wia := float(res.get("swat_wia", 0))
	var ek := float(res.get("enemy_killed", 0))
	var es := float(res.get("enemy_surrendered", 0))
	var dur := float(res.get("duration", 0.0))
	var det := float(res.get("detected_at", 0.0))
	var cap := maxf(1.0, float(res.get("time_limit", 240.0)))
	return (
		100.0 * win
		- 25.0 * kia
		- 8.0 * wia
		+ 0.5 * (ek + 1.5 * es)
		- 0.05 * dur
		+ 10.0 * (det / cap)
	)
