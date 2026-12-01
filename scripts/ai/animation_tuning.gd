class_name AnimationTuning
extends Resource

## Externalized animation blending, speed matching, weapon offset, modifier, and LOD configuration.
## Edit assets/animations/animation_tuning.tres in the Godot Inspector to tune without code changes.

@export_group("Locomotion & Speed Matching")
@export var clip_speed: Dictionary = {
	"Walk": 1.17, "Limp_Walk": 0.95,
	"Jog_Fwd": 4.6, "Jog_Fwd_L": 4.5, "Jog_Fwd_R": 4.5,
	"Jog_Bwd": 4.2, "Jog_Bwd_L": 4.1, "Jog_Bwd_R": 4.1,
	"Jog_Left": 3.2, "Jog_Right": 3.2, "Sprint": 5.6,
	"Crouch_Fwd": 0.78, "Crouch_Fwd_L": 0.78, "Crouch_Fwd_R": 0.78,
	"Crouch_Bwd": 0.78, "Crouch_Bwd_L": 0.78, "Crouch_Bwd_R": 0.78,
	"Crouch_Left": 0.78, "Crouch_Right": 0.78,
	"Crawl_Fwd": 0.45, "Crawl_Bwd": 0.45, "Crawl_Left": 0.45, "Crawl_Right": 0.45,
}
@export var loco_scale_min: float = 0.60
@export var loco_scale_max: float = 1.60
@export var sprint_speed: float = 3.50
@export var move_enter_speed: float = 0.22
@export var move_exit_speed: float = 0.12
@export var turn_trigger_rad: float = 0.63
@export var turn_play_scale: float = 2.20

@export_group("Action & Stance Transitions")
@export var dodge_clip_length: float = 1.30
@export var default_dodge_duration: float = 0.65
@export var bandage_exit_duration: float = 0.45
@export var reload_clip_length: float = 1.75
@export var cover_crouch_action_scale: float = 2.0
@export var sling_blend_duration: float = 0.22
@export var transition_tuning: Dictionary = {
	"stand_to_crouch": 0.26,
	"crouch_to_stand": 0.30,
	"to_crawl": 0.38,
	"from_crawl": 0.42,
	"to_death": 0.12,
	"to_end_round": 0.22,
	"vel_accel_rate": 11.0,
	"vel_decel_rate": 8.0,
	"limp_blend_rate": 6.0,
	"tired_blend_rate": 5.0,
}

@export_group("Blend Rates")
@export var aim_lerp_rate: float = 10.0
@export var injured_aim_rate: float = 6.0
@export var crawl_aim_rate: float = 8.0
@export var disarm_mix_rate: float = 8.0
@export var bandage_mix_rate: float = 10.0
@export var upper_blend_rate: float = 10.0
@export var ik_weight_rate: float = 12.0

@export_group("Weapons")
@export var weapon_profiles: Dictionary = {
	"ar": {
		"scale": Vector3(0.46, 0.46, 0.46),
		"hand_pos": Vector3(0.0036, 0.1552, -0.0312),
		"hand_rot_deg": Vector3(-15.24, 178.99, 89.71),
		"foregrip_local": Vector3(0.65, 0.02, -0.15),
		"sling_pos": Vector3(-0.1133, -0.1738, 0.1476),
		"sling_rot_deg": Vector3(53.58, -161.74, -89.26),
		"recoil_deg": 3.4,
	},
	"smg": {
		"scale": Vector3(0.42, 0.42, 0.42),
		"hand_pos": Vector3(-0.0238, 0.1484, -0.0151),
		"hand_rot_deg": Vector3(-15.92, 174.83, 89.29),
		"foregrip_local": Vector3(0.2, 0.16, -0.12),
		"sling_pos": Vector3(-0.105, -0.165, 0.145),
		"sling_rot_deg": Vector3(53.58, -161.74, -89.26),
		"recoil_deg": 2.1,
	},
	"soldier:smg": {
		"scale": Vector3(0.42, 0.42, 0.42),
		"hand_pos": Vector3(-0.0238, 0.1484, -0.0151),
		"hand_rot_deg": Vector3(-15.92, 174.83, 89.29),
		"foregrip_local": Vector3(0.2, 0.16, -0.12),
		"sling_pos": Vector3(-0.095, -0.155, 0.135),
		"sling_rot_deg": Vector3(58.0, -164.0, -92.0),
		"recoil_deg": 2.1,
	},
	"soldier:ar": {
		"scale": Vector3(0.46, 0.46, 0.46),
		"hand_pos": Vector3(0.0036, 0.1552, -0.0312),
		"hand_rot_deg": Vector3(-15.24, 178.99, 89.71),
		"foregrip_local": Vector3(0.65, 0.02, -0.15),
		"sling_pos": Vector3(-0.102, -0.162, 0.138),
		"sling_rot_deg": Vector3(55.0, -162.0, -90.0),
		"recoil_deg": 3.4,
	},
	"pistol": {
		"scale": Vector3(0.46, 0.46, 0.46),
		"hand_pos": Vector3(0.004, 0.145, -0.025),
		"hand_rot_deg": Vector3(-15.24, 178.99, 89.71),
		"foregrip_local": Vector3(0.08, 0.0, -0.04),
		"sling_pos": Vector3(-0.10, -0.16, 0.14),
		"sling_rot_deg": Vector3(53.58, -161.74, -89.26),
		"recoil_deg": 2.8,
	},
}

@export_group("Idle Variation & Breathing")
@export var look_around_min_cd: float = 3.2
@export var look_around_max_cd: float = 7.5
@export var look_around_blend_max: float = 0.65
@export var breathe_amp_deg: float = 1.15

@export_group("UpperBodyModifier Amplitudes")
@export var recoil_gain: float = 1.6
@export var recoil_max_deg: float = 16.0
@export var recoil_decay: float = 9.0
@export var hit_gain: float = 1.8
@export var hit_decay: float = 6.0
@export var peek_gain: float = 2.0
@export var flank_lean_deg: float = 15.0
@export var suppress_gain: float = 1.6
@export var duck_decay: float = 4.5

@export_group("Animation LOD")
@export var lod_enabled: bool = true
## Distances are measured to the tactical camera (zoom 11..44 + lateral offset), so they must exceed zoom_max or
## every unit drops to 30/15 Hz poses at default zoom (measured: 100% of units were LOD>0 at zoom 26).
@export var lod_mid_dist: float = 70.0
@export var lod_far_dist: float = 100.0
@export var lod_mid_interval: int = 2
@export var lod_far_interval: int = 4
