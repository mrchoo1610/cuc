class_name WeaponSpecs
extends RefCounted
## Per-weapon ballistics, fire tempo, model selection, and ammunition data.
## Class-specific attributes (mobility, armor, awareness, cover bias) live in SwatClasses.
##
## visual_kind         animation grip/profile key ("ar", "smg", or "pistol")
## model_kind          3D GLB model key ("ar", "lmg", "dmr", "shotgun", "smg", "pistol")
## pellet_count        projectiles per shot (1 for rifles/SMGs, >1 for buckshot)
## damage              base projectile damage metadata
## fire_interval       seconds between rounds inside a burst (before SquadBot.FIRE_TEMPO)
## burst_min/max       rounds fired per burst
## base_spread         baseline angular dispersion (radians)
## projectile_speed    muzzle velocity in m/s
## suppression_power   multiplier applied to near-miss suppression
## armor_pen           0.0 .. 1.0; >= 0.50 defeats tactical torso armor plates
## mag_size            rounds a fresh magazine holds
## spare_mags          full spare magazines carried (not counting the one in the gun)
## chambered           true: a tactical reload keeps one round in the chamber (+1)
## reload_tactical     seconds to swap a magazine while rounds remain
## reload_empty        seconds to swap on an empty gun
## extended_mag_size   optional extended magazine capacity (0 = same as mag_size)
## noise_radius        metres a gunshot is audible to enemy bots (wakes dormant ones)
## suppressed          true: fitted with a suppressor (visual barrel + 70% weaker muzzle flash)

const _BASE_SPECS := {
	"ar": {
		"label": "Carbine",
		"caliber": "5.56x45",
		"visual_kind": "ar",
		"model_kind": "ar",
		"pellet_count": 1,
		"damage": 24.0,
		"fire_interval": 0.145,
		"burst_min": 3,
		"burst_max": 4,
		"base_spread": 0.033,
		"projectile_speed": 60.0,
		"suppression_power": 1.0,
		"armor_pen": 0.25,
		"mag_size": 30,
		"spare_mags": 6,
		"chambered": true,
		"reload_tactical": 2.2,
		"reload_empty": 2.9,
		"extended_mag_size": 40,
		"noise_radius": 34.0,
		"suppressed": false,
	},
	"ar_lmg": {
		"label": "SAW LMG",
		"caliber": "5.56x45",
		"visual_kind": "ar",
		"model_kind": "lmg",
		"pellet_count": 1,
		"damage": 21.0,
		"fire_interval": 0.10,
		"burst_min": 4,
		"burst_max": 6,
		"base_spread": 0.036,
		"projectile_speed": 58.0,
		"suppression_power": 1.45,
		"armor_pen": 0.28,
		"mag_size": 45,
		"spare_mags": 5,
		"chambered": false,
		"reload_tactical": 2.8,
		"reload_empty": 3.6,
		"extended_mag_size": 60,
		"noise_radius": 40.0,
		"suppressed": false,
	},
	"dmr": {
		"label": "Marksman DMR",
		"caliber": "7.62x51",
		"visual_kind": "ar",
		"model_kind": "dmr",
		"pellet_count": 1,
		"damage": 34.0,
		"fire_interval": 0.27,
		"burst_min": 1,
		"burst_max": 2,
		"base_spread": 0.011,
		"projectile_speed": 74.0,
		"suppression_power": 1.15,
		"armor_pen": 0.60,
		"mag_size": 20,
		"spare_mags": 5,
		"chambered": true,
		"reload_tactical": 2.3,
		"reload_empty": 3.1,
		"extended_mag_size": 0,
		"noise_radius": 45.0,
		"suppressed": false,
	},
	"shotgun": {
		"label": "Breacher Shotgun",
		"caliber": "12G Buck",
		"visual_kind": "ar",
		"model_kind": "shotgun",
		"pellet_count": 5,
		"damage": 16.0,
		"fire_interval": 0.34,
		"burst_min": 1,
		"burst_max": 2,
		"base_spread": 0.048,
		"projectile_speed": 50.0,
		"suppression_power": 0.95,
		"armor_pen": 0.25,
		"mag_size": 8,
		"spare_mags": 4,
		"chambered": true,
		"reload_tactical": 1.9,
		"reload_empty": 2.5,
		"extended_mag_size": 0,
		"noise_radius": 34.0,
		"suppressed": false,
	},
	"smg": {
		"label": "SMG",
		"caliber": "9x19",
		"visual_kind": "smg",
		"model_kind": "smg",
		"pellet_count": 1,
		"damage": 19.0,
		"fire_interval": 0.105,
		"burst_min": 3,
		"burst_max": 5,
		"base_spread": 0.036,
		"projectile_speed": 52.0,
		"suppression_power": 0.85,
		"armor_pen": 0.08,
		"mag_size": 30,
		"spare_mags": 5,
		"chambered": true,
		"reload_tactical": 1.7,
		"reload_empty": 2.3,
		"extended_mag_size": 0,
		"noise_radius": 28.0,
		"suppressed": false,
	},
	"smg_cqb": {
		"label": "CQB PDW",
		"caliber": "9x19 AP",
		"visual_kind": "smg",
		"model_kind": "smg",
		"pellet_count": 1,
		"damage": 22.0,
		"fire_interval": 0.095,
		"burst_min": 4,
		"burst_max": 6,
		"base_spread": 0.038,
		"projectile_speed": 55.0,
		"suppression_power": 0.95,
		"armor_pen": 0.22,
		"mag_size": 30,
		"spare_mags": 6,
		"chambered": true,
		"reload_tactical": 1.6,
		"reload_empty": 2.2,
		"extended_mag_size": 35,
		"noise_radius": 28.0,
		"suppressed": false,
	},
	"pistol": {
		"label": "Sidearm",
		"caliber": "9x19",
		"visual_kind": "pistol",
		"model_kind": "pistol",
		"pellet_count": 1,
		"damage": 16.0,
		"fire_interval": 0.19,
		"burst_min": 2,
		"burst_max": 3,
		"base_spread": 0.042,
		"projectile_speed": 48.0,
		"suppression_power": 0.65,
		"armor_pen": 0.05,
		"mag_size": 15,
		"spare_mags": 2,
		"chambered": true,
		"reload_tactical": 1.3,
		"reload_empty": 1.8,
		"extended_mag_size": 0,
		"noise_radius": 24.0,
		"suppressed": false,
	},
}

## Weapon table: base weapons plus suppressed (_sd) variants derived from them.
static var SPECS: Dictionary = _build_specs()


static func _build_specs() -> Dictionary:
	var specs: Dictionary = _BASE_SPECS.duplicate(true)
	specs["ar_sd"] = _variant(specs["ar"], {
		"label": "Carbine SD", "damage": 22.0, "projectile_speed": 55.0, "noise_radius": 12.0, "suppression_power": 0.8})
	specs["dmr_sd"] = _variant(specs["dmr"], {
		"label": "DMR SD", "damage": 32.0, "projectile_speed": 68.0, "noise_radius": 15.0})
	specs["smg_sd"] = _variant(specs["smg"], {
		"label": "SMG SD", "noise_radius": 8.0, "suppression_power": 0.7})
	specs["pistol_sd"] = _variant(specs["pistol"], {
		"label": "Sidearm SD", "noise_radius": 6.0})
	return specs


static func _variant(base: Dictionary, overrides: Dictionary) -> Dictionary:
	var v: Dictionary = base.duplicate(true)
	v["suppressed"] = true
	for k in overrides:
		v[k] = overrides[k]
	return v


## Metres a shot from this weapon can be heard by enemy bots.
static func noise_radius(weapon_kind: String) -> float:
	return float(get_spec(weapon_kind).get("noise_radius", 34.0))


static func is_suppressed(weapon_kind: String) -> bool:
	return bool(get_spec(weapon_kind).get("suppressed", false))


static func get_spec(weapon_kind: String) -> Dictionary:
	return SPECS.get(weapon_kind, SPECS["ar"])


static func visual_kind(weapon_kind: String) -> String:
	return String(get_spec(weapon_kind).get("visual_kind", "ar"))


static func model_kind(weapon_kind: String) -> String:
	return String(get_spec(weapon_kind).get("model_kind", visual_kind(weapon_kind)))


## Magazine capacity for a weapon, honouring the extended magazine for support gunners.
static func mag_capacity(weapon_kind: String, extended: bool) -> int:
	var spec := get_spec(weapon_kind)
	var ext := int(spec.get("extended_mag_size", 0))
	return ext if (extended and ext > 0) else int(spec["mag_size"])
