extends Area2D
## Scene gate: stand in it and press Interact to travel. Used by the forest road
## (to Brackenfall), the village south exit (back to the forest) and the old east
## road (to Hollowmere Cemetery).
## Set the vars below before or right after add_child().

signal entering

var target_scene := "res://scenes/village.tscn"
var destination := "Brackenfall Village"
var needs_tutorial := true   # forest gate stays shut until the forest tutorial is done
## A locked gate still shows its name, but has no way through until opened.
var enabled := true
var locked_text := ""
var cutscene_video_path := ""
var cutscene_once_flag := ""
const FONT: Font = preload("res://assets/Fonts/Cinzel-VariableFont_wght.ttf")

var _prompt: Label
var _inside := false
var _player: Node2D
var _leaving := false
var _cutscene_skipped := false


func _ready() -> void:
	collision_layer = 0
	collision_mask = 1
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 120.0
	shape.shape = circle
	add_child(shape)
	_prompt = Label.new()
	_prompt.add_theme_font_override("font", FONT)
	_prompt.add_theme_font_size_override("font_size", 18)
	_prompt.add_theme_color_override("font_color", Color("#F2D38A"))
	_prompt.add_theme_color_override("font_outline_color", Color.BLACK)
	_prompt.add_theme_constant_override("outline_size", 6)
	_prompt.text = _prompt_text()
	_prompt.position = Vector2(-_prompt.get_minimum_size().x * 0.5, -150.0)
	_prompt.z_index = 100
	_prompt.visible = false
	add_child(_prompt)
	body_entered.connect(_on_body.bind(true))
	body_exited.connect(_on_body.bind(false))


func set_enabled(value: bool) -> void:
	enabled = value
	_refresh_prompt()


func set_locked_text(text: String) -> void:
	locked_text = text
	_refresh_prompt()


func _refresh_prompt() -> void:
	if _prompt != null:
		_prompt.text = _prompt_text()
		_prompt.position = Vector2(-_prompt.get_minimum_size().x * 0.5, -150.0)
		_prompt.visible = _inside and (is_open() or (not enabled and not locked_text.is_empty()))


func is_open() -> bool:
	return enabled and (not needs_tutorial or TutorialState.is_done("forest"))


func _prompt_text() -> String:
	if not enabled:
		return locked_text if not locked_text.is_empty() else "%s  -  the road is closed" % destination
	return "%s  -  press %s" % [destination, _interact_key()]


func _on_body(body: Node2D, entered: bool) -> void:
	if body.name != "Player":
		return
	_inside = entered
	_player = body
	_prompt.text = _prompt_text()
	_prompt.position = Vector2(-_prompt.get_minimum_size().x * 0.5, -150.0)
	_prompt.visible = entered and (is_open() or (not enabled and not locked_text.is_empty()))


func _unhandled_input(event: InputEvent) -> void:
	if _inside and not _leaving and is_open() and event.is_action_pressed(&"interact"):
		get_viewport().set_input_as_handled()
		_enter()


func _enter() -> void:
	_leaving = true
	entering.emit()
	_player.set_physics_process(false)
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	var black := ColorRect.new()
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	black.color = Color(0, 0, 0, 0)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(black)
	var fade := create_tween()
	fade.tween_property(black, "color:a", 1.0, 0.65)
	await fade.finished

	if not cutscene_video_path.is_empty() and ResourceLoader.exists(cutscene_video_path):
		var should_play := cutscene_once_flag.is_empty() or not TutorialState.is_done(cutscene_once_flag)
		if should_play:
			var stream := load(cutscene_video_path) as VideoStream
			if stream != null:
				await _play_gate_cutscene(layer, stream)
			if not cutscene_once_flag.is_empty():
				TutorialState.mark_done(cutscene_once_flag)

	if is_inside_tree():
		get_tree().change_scene_to_file(target_scene)


func _play_gate_cutscene(layer: CanvasLayer, stream: VideoStream) -> void:
	var vid := VideoStreamPlayer.new()
	vid.stream = stream
	vid.expand = true
	vid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(vid)
	vid.play()

	var skip_btn := Button.new()
	skip_btn.text = "SKIP  >>"
	skip_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	skip_btn.offset_left = -150.0
	skip_btn.offset_top = -56.0
	skip_btn.offset_right = -24.0
	skip_btn.offset_bottom = -18.0
	skip_btn.add_theme_font_size_override("font_size", 15)
	skip_btn.add_theme_color_override("font_color", Color(0.92, 0.94, 0.98))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.015, 0.045, 0.085, 0.85)
	sb.border_color = Color(0.18, 0.78, 1.0, 0.9)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(5)
	skip_btn.add_theme_stylebox_override("normal", sb)
	var sb_hov := sb.duplicate() as StyleBoxFlat
	sb_hov.bg_color = Color(0.08, 0.22, 0.36, 0.95)
	skip_btn.add_theme_stylebox_override("hover", sb_hov)
	layer.add_child(skip_btn)

	_cutscene_skipped = false
	skip_btn.pressed.connect(func() -> void: _cutscene_skipped = true)

	while is_instance_valid(vid) and vid.is_playing() and not _cutscene_skipped:
		if Input.is_action_just_pressed(&"ui_accept") or Input.is_key_pressed(KEY_SPACE):
			_cutscene_skipped = true
			break
		await get_tree().process_frame
		if not is_inside_tree():
			return

	vid.stop()
	var out := create_tween()
	out.tween_property(vid, "modulate:a", 0.0, 0.3)
	out.parallel().tween_property(skip_btn, "modulate:a", 0.0, 0.25)
	await out.finished
	vid.queue_free()
	skip_btn.queue_free()


func _interact_key() -> String:
	for e in InputMap.action_get_events(&"interact"):
		if e is InputEventKey:
			return (e as InputEventKey).as_text_physical_keycode()
	return "E"
