extends Area2D
## The pathway at the bottom of the throne room: walking onto it leads back to the main hall
## (awakening.tscn), where the court has scattered (see Ceremony.scattered).

const HALL_SCENE := "res://scenes/awakening.tscn"

var leaving := false


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node2D) -> void:
	if leaving or body.name != "Player":
		return
	leaving = true
	body.set_physics_process(false)
	GameSettings.returning_to_hall = true

	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	var black := ColorRect.new()
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	black.color = Color(0, 0, 0, 0)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(black)

	var fade := create_tween()
	fade.tween_property(black, "color:a", 1.0, 0.8)
	await fade.finished
	get_tree().change_scene_to_file(HALL_SCENE)
