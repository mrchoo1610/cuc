class_name ArmorProfiles
extends RefCounted
## Phase 2a: asymmetric armour / skill profiles ("die fast, but asymmetric").
## Pure data: no HP is added. SWAT advantage comes from plates with partial coverage + penetration rating,
## tighter spread, faster reaction and suppression resistance. Starting values, not yet calibrated (see docs/LETHALITY.md).
##
## helmet_deflect        chance the first head hit is a graze (stun) instead of a kill
## plates                torso plates (each stops one round that is not penetrating)
## plate_coverage        chance a torso hit lands on a plate (otherwise it slips past the edge = unarmoured torso)
## plate_rating          a plate stops a round when armor_pen < plate_rating
## spread_mult           multiplier on weapon base spread
## reaction              [min, max] seconds between acquiring a new target and the first shot
## suppression_resist_add added to the class suppression_resist
## bandage_mult          multiplier on bandage time
## ap_rounds_chance      chance a bot carries AP rounds (armor_pen = max(pen, AP_PEN))
## blind_fire_rate       (optional, default 0) starts / s of a blind-fire burst while pinned in cover (Phase 9 E2)
## recoil_ctrl           (optional, default 1.0) multiplier on the per-round burst bloom; < 1 = trained recoil control (Phase 9 S1)

const AP_PEN := 0.75
## Legacy behaviour (armor_profile == ""): fixed plate threshold and full plate coverage.
const LEGACY_PLATE_RATING := 0.50
const LEGACY_PLATE_COVERAGE := 1.0
## Optional: shots from behind / the flank (> REAR_ANGLE_DEG from the facing direction) halve plate coverage.
const REAR_ANGLE_DEG := 110.0
const REAR_COVERAGE_MULT := 0.5

const PROFILES := {
	"swat": {"helmet_deflect": 0.45, "plates": 2, "plate_coverage": 0.70, "plate_rating": 0.70, "spread_mult": 0.55, "reaction": [0.30, 0.50], "suppression_resist_add": 0.55, "bandage_mult": 0.65, "ap_rounds_chance": 0.0, "recoil_ctrl": 0.60},
	"swat_breacher": {"inherit": "swat", "plates": 3, "helmet_deflect": 0.55},
	"swat_marksman": {"inherit": "swat", "helmet_deflect": 0.35},
	"conscript": {"helmet_deflect": 0.08, "plates": 0, "plate_coverage": 0.0, "plate_rating": 0.0, "spread_mult": 2.80, "reaction": [1.05, 1.60], "suppression_resist_add": -0.30, "bandage_mult": 1.30, "ap_rounds_chance": 0.0, "blind_fire_rate": 0.6},
	"guard": {"helmet_deflect": 0.15, "plates": 0, "plate_coverage": 0.0, "plate_rating": 0.0, "spread_mult": 1.90, "reaction": [0.70, 1.00], "suppression_resist_add": 0.0, "bandage_mult": 1.30, "ap_rounds_chance": 0.0, "blind_fire_rate": 0.3},
	"veteran": {"helmet_deflect": 0.25, "plates": 1, "plate_coverage": 0.70, "plate_rating": 0.50, "spread_mult": 1.00, "reaction": [0.40, 0.60], "suppression_resist_add": 0.20, "bandage_mult": 1.30, "ap_rounds_chance": 0.0},
	"officer": {"inherit": "veteran", "ap_rounds_chance": 1.0},
}


static func has_profile(key: String) -> bool:
	return PROFILES.has(key)


## Returns the fully merged profile ("inherit" resolved). Unknown key -> empty dictionary.
static func get_profile(key: String) -> Dictionary:
	if not PROFILES.has(key):
		return {}
	var raw: Dictionary = PROFILES[key]
	var merged: Dictionary = {}
	if raw.has("inherit"):
		merged = get_profile(String(raw["inherit"]))
	for k in raw:
		if k == "inherit":
			continue
		merged[k] = raw[k]
	return merged
