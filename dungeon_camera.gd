
extends Camera2D

@export var target_path: NodePath = NodePath("../Player")
@export var follow_speed: float = 5.0

var target: Node2D

func _ready() -> void:
	target = get_node_or_null(target_path) as Node2D
	enabled = true

	if target:
		global_position = target.global_position

func _process(delta: float) -> void:
	if not is_instance_valid(target):
		return

	var weight := 1.0 - exp(-follow_speed * delta)
	global_position = global_position.lerp(
		target.global_position,
		weight
	)
