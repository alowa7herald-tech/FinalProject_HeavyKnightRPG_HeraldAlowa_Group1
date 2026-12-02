extends Control

@onready var color_rect: ColorRect = $ColorRect

var tween: Tween


func _ready() -> void:
	# Cover the entire game viewport.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# Make both nodes visible.
	visible = true
	color_rect.visible = true

	# Arrive from the black the previous scene faded to, then reveal the world.
	color_rect.color = Color(0, 0, 0, 1)

	# Do not block mouse input.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	color_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE

	await fade_from_black(1.0)
	visible = false


func fade_to_black(duration: float = 1.0) -> void:
	print("ScreenFade: Fading to black.")

	if tween != null and tween.is_running():
		tween.kill()

	tween = create_tween()
	tween.tween_property(
		color_rect,
		"color",
		Color(0, 0, 0, 1),
		duration
	)

	await tween.finished
	print("ScreenFade: Black screen reached.")


func fade_from_black(duration: float = 1.0) -> void:
	print("ScreenFade: Fading from black.")

	if tween != null and tween.is_running():
		tween.kill()

	tween = create_tween()
	tween.tween_property(
		color_rect,
		"color",
		Color(0, 0, 0, 0),
		duration
	)

	await tween.finished
	print("ScreenFade: Fade completed.")
