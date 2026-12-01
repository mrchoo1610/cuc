class_name CampConfig
extends Resource
## Cấu hình một kịch bản "Camp Raid" (thao trường). Trục: +Z = Nam, -Z = Bắc; đơn vị mét.

@export var preset_name := "L3 Garrison"
@export var seed := 1337
@export var map_size := Vector2(120, 100)
@export var camp_center := Vector3(0, 0, -12)
@export var camp_size := Vector2(60, 44)
@export_enum("wall", "chainlink") var fence_type := "wall"
@export var fence_height := 2.2
@export var gate_sides := PackedStringArray(["S", "E"])
@export var tower_count := 3
@export var tower_height := 3.5
@export var barrack_count := 3
@export var has_hq := true
@export var enemy_count := 50
@export var allocation := {"tower": 0.08, "gate": 0.12, "patrol": 0.16, "barrack": 0.48, "hq": 0.16}
@export var profile_mix := {"conscript": 0.70, "guard": 0.25, "veteran": 0.05}
@export var vegetation_density := 0.6
@export var clear_zone := 12.0
@export var hill_distance := 35.0
@export var hill_height := 3.0
@export var swat_count := 8
@export var insertion_sides := PackedStringArray(["S", "E"])
@export_enum("day", "dusk", "night") var time_of_day := "dusk"
@export var vision_mult := {"day": 1.0, "dusk": 0.75, "night": 0.5} # Phase sau áp vào vision_range


func get_vision_multiplier() -> float:
	return float(vision_mult.get(time_of_day, 1.0))


## Bản sao độc lập (để đổi seed mà không sửa file .tres gốc).
func clone() -> CampConfig:
	return duplicate(true) as CampConfig
