class_name AnatomicalHitbox
extends Area3D

enum BodyPart {
	HEAD,
	TORSO,
	ABDOMEN,
	ARM_R,
	ARM_L,
	LEG,
}

@export var body_part: BodyPart = BodyPart.TORSO
@export var owner_bot: Node = null


func _ready() -> void:
	collision_layer = 16 # Layer 5: Hitboxes
	collision_mask = 0
	monitoring = false
	monitorable = true
