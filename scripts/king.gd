extends CharacterBody2D

@onready var interaction_area: Area2D = $InteractionArea

var player: CharacterBody2D
var dialogue_active := false
var cutscene_started := false
var dialogue_index := 0

var is_typing := false
var typing_id := 0
var typing_speed := 0.035

var dialogue_lines: Array[Dictionary] = [
	{"speaker": "Prince", "text": "Father, the Royal Wizard has completed my class awakening."},
	{"speaker": "King", "text": "Very well. Tell me, what class have you awakened?"},
	{"speaker": "Prince", "text": "I awakened as a... Heavy Knight."},
	{"speaker": "King", "text": "A Heavy Knight?! Is this some kind of joke?"},
	{"speaker": "Prince", "text": "Father, please. I can still prove my worth."},
	{"speaker": "King", "text": "Enough! I expected greatness from my own son."},
	{"speaker": "King", "text": "Instead, you bring shame upon the royal family."},
	{"speaker": "Prince", "text": "But Father..."},
	{"speaker": "King", "text": "You are no longer worthy of standing beside the royal heirs."},
	{"speaker": "King", "text": "You will be sent to the neglected quarters of this castle."},
	{"speaker": "King", "text": "Leave my sight. You are no longer welcome here."},
	{"speaker": "Prince", "text": "...Understood, Your Majesty."}
]

var dialogue_layer: CanvasLayer
var dialogue_panel: PanelContainer
var speaker_label: Label
var dialogue_label: Label
var continue_label: Label

var fade_layer: CanvasLayer
var fade_rect: ColorRect

var cinematic_layer: CanvasLayer
var video_player: VideoStreamPlayer
var cinematic_audio: AudioStreamPlayer
var _cinematic_active := false
var _skip_cinematic := false

# Rain/thunder is timed to the video's lightning. If the sound ever feels
# early or late on your machine, nudge this (seconds). Positive = sound later.
const CINEMATIC_AUDIO_OFFSET := 0.0

# The open-world forest the prince is sent to after the rain cinematic.
const FOREST_SCENE := "res://scenes/forest.tscn"

const THRONE_VO_PATH := "res://assets/audio/voice/throne_room_vo.mp3"
const THRONE_VO_SEGMENTS: Array = [
	[0.00, 3.76],   # 0: Prince - Father, the Royal Wizard has completed my class awakening.
	[3.85, 7.90],   # 1: King   - Very well. Tell me, what class have you awakened?
	[7.94, 11.02],   # 2: Prince - I awakened as a... Heavy Knight.
	[11.31, 14.67],   # 3: King   - A Heavy Knight?! Is this some kind of joke?
	[14.75, 18.15],   # 4: Prince - Father, please. I can still prove my worth.
	[18.20, 22.12],   # 5: King   - Enough! I expected greatness from my own son.
	[22.29, 25.68],   # 6: King   - Instead, you bring shame upon the royal family.
	[25.78, 26.78],   # 7: Prince - But Father...
	[26.85, 30.89],   # 8: King   - You are no longer worthy of standing beside the royal heirs.
	[31.05, 34.43],   # 9: King   - You will be sent to the neglected quarters of this castle.
	[34.61, 37.80],  # 10: King  - Leave my sight. You are no longer welcome here.
	[38.04, 39.65],  # 11: Prince - ...Understood, Your Majesty.
]

var voice_player: AudioStreamPlayer
var _voice_token := 0


func _ready() -> void:
	print("King is ready.")

	_setup_voice_player()
	create_fade_overlay()
	create_dialogue_ui()

	if not interaction_area.body_entered.is_connected(
		_on_interaction_area_body_entered
	):
		interaction_area.body_entered.connect(
			_on_interaction_area_body_entered
		)


func create_fade_overlay() -> void:
	fade_layer = CanvasLayer.new()
	fade_layer.name = "KingFadeLayer"
	fade_layer.layer = 100
	get_tree().root.add_child.call_deferred(fade_layer)

	fade_rect = ColorRect.new()
	fade_rect.name = "KingFadeRect"
	fade_rect.set_anchors_and_offsets_preset(
		Control.PRESET_FULL_RECT
	)
	fade_rect.color = Color(0, 0, 0, 0)
	fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade_layer.add_child.call_deferred(fade_rect)


func create_dialogue_ui() -> void:
	dialogue_layer = CanvasLayer.new()
	dialogue_layer.layer = 10
	add_child(dialogue_layer)

	dialogue_panel = PanelContainer.new()
	dialogue_panel.anchor_left = 0.05
	dialogue_panel.anchor_top = 1.0
	dialogue_panel.anchor_right = 0.95
	dialogue_panel.anchor_bottom = 1.0
	dialogue_panel.offset_top = -180
	dialogue_panel.offset_bottom = -25
	dialogue_layer.add_child(dialogue_panel)

	var container := VBoxContainer.new()
	dialogue_panel.add_child(container)

	speaker_label = Label.new()
	speaker_label.text = "King"
	speaker_label.add_theme_font_size_override("font_size", 24)
	container.add_child(speaker_label)

	dialogue_label = Label.new()
	dialogue_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialogue_label.add_theme_font_size_override("font_size", 18)
	dialogue_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	container.add_child(dialogue_label)

	continue_label = Label.new()
	continue_label.text = "..."
	continue_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	container.add_child(continue_label)

	dialogue_panel.hide()


func _on_interaction_area_body_entered(body: Node2D) -> void:
	if body.name != "Player" or cutscene_started:
		return

	player = body as CharacterBody2D
	start_rejection_scene()


func start_rejection_scene() -> void:
	cutscene_started = true
	dialogue_active = true
	dialogue_index = 0

	if is_instance_valid(player):
		player.set_physics_process(false)

	dialogue_panel.show()
	show_current_line()


func show_current_line() -> void:
	typing_id += 1
	var current_id := typing_id

	var line: Dictionary = dialogue_lines[dialogue_index]
	speaker_label.text = str(line["speaker"])
	dialogue_label.text = ""
	continue_label.text = "Click, Space, or Enter to skip"

	is_typing = true
	_play_voice_line(dialogue_index)
	type_text(str(line["text"]), current_id)


func _setup_voice_player() -> void:
	voice_player = AudioStreamPlayer.new()
	voice_player.name = "VoicePlayer"
	voice_player.bus = GameSettings.BUS_SFX
	add_child(voice_player)
	if ResourceLoader.exists(THRONE_VO_PATH):
		var stream := load(THRONE_VO_PATH) as AudioStream
		if stream is AudioStreamMP3:
			(stream as AudioStreamMP3).loop = false
		voice_player.stream = stream
	else:
		push_warning("Throne room voice-over not found: " + THRONE_VO_PATH)


func _play_voice_line(index: int) -> void:
	_stop_voice()
	if voice_player == null or voice_player.stream == null:
		return
	if index < 0 or index >= THRONE_VO_SEGMENTS.size():
		return
	var seg: Array = THRONE_VO_SEGMENTS[index]
	var start_sec := float(seg[0])
	var end_sec := float(seg[1])
	var token := _voice_token
	voice_player.play(start_sec)
	_watch_voice_segment(end_sec, token)


func _watch_voice_segment(end_sec: float, token: int) -> void:
	while is_inside_tree() and token == _voice_token and is_instance_valid(voice_player) and voice_player.playing:
		if voice_player.get_playback_position() >= end_sec:
			voice_player.stop()
			return
		await get_tree().process_frame


func _stop_voice() -> void:
	_voice_token += 1
	if is_instance_valid(voice_player) and voice_player.playing:
		voice_player.stop()


func type_text(line: String, current_id: int) -> void:
	for i in range(line.length()):
		if current_id != typing_id or not dialogue_active:
			return

		dialogue_label.text += line[i]
		await get_tree().create_timer(typing_speed).timeout

	if current_id != typing_id or not dialogue_active:
		return

	is_typing = false
	continue_label.text = "Click, Space, or Enter to continue"


func _input(event: InputEvent) -> void:
	if not dialogue_active:
		return

	var clicked: bool = event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and event.pressed and not event.is_echo()
	var accepted: bool = event.is_action_pressed("ui_accept") and not event.is_echo()
	if not clicked and not accepted:
		return

	get_viewport().set_input_as_handled()
	typing_id += 1
	is_typing = false
	_stop_voice()
	advance_dialogue()


func _unhandled_input(event: InputEvent) -> void:
	if _cinematic_active and (event.is_action_pressed(&"ui_accept") or (event is InputEventKey and event.pressed and event.keycode == KEY_SPACE)):
		_skip_cinematic = true
		get_viewport().set_input_as_handled()
		return


func advance_dialogue() -> void:
	dialogue_index += 1

	if dialogue_index >= dialogue_lines.size():
		end_rejection_scene()
		return

	show_current_line()


func end_rejection_scene() -> void:
	typing_id += 1
	is_typing = false
	dialogue_active = false
	_stop_voice()
	dialogue_panel.hide()

	# Fade to black.
	await get_tree().process_frame
	await get_tree().process_frame

	if not is_instance_valid(fade_rect):
		push_error("Fade overlay is missing.")
		restore_player()
		return

	fade_rect.color = Color(0, 0, 0, 0)

	var fade_to_black := create_tween()
	fade_to_black.tween_property(
		fade_rect,
		"color",
		Color(0, 0, 0, 1),
		1.0
	)
	await fade_to_black.finished

	# Keep the screen black briefly before showing the video.
	await get_tree().create_timer(0.5).timeout

	play_cinematic()


func play_cinematic() -> void:
	var video_path := "res://assets/videos/cinematic.ogv"

	if not ResourceLoader.exists(video_path):
		push_error("Cinematic video not found: " + video_path)
		restore_player()
		return

	var video_stream = load(video_path) as VideoStream

	if video_stream == null:
		push_error("Could not load the OGV video.")
		restore_player()
		return

	# Put the video on a layer above the game and below the black fade.
	cinematic_layer = CanvasLayer.new()
	cinematic_layer.name = "CinematicLayer"
	cinematic_layer.layer = 99
	get_tree().root.add_child(cinematic_layer)

	video_player = VideoStreamPlayer.new()
	video_player.name = "CinematicVideo"
	video_player.set_anchors_and_offsets_preset(
		Control.PRESET_FULL_RECT
	)
	video_player.expand = true
	video_player.stream = video_stream
	video_player.loop = false
	cinematic_layer.add_child(video_player)

	var skip_layer := CanvasLayer.new()
	skip_layer.name = "CinematicSkipLayer"
	skip_layer.layer = 101
	get_tree().root.add_child(skip_layer)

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
	skip_btn.pressed.connect(func() -> void: _skip_cinematic = true)
	skip_layer.add_child(skip_btn)

	_cinematic_active = true
	_skip_cinematic = false

	# Start the video (and its score) while the screen is black.
	video_player.play()
	cinematic_audio = GameSettings.play_music_once(
		GameSettings.CINEMATIC_MUSIC
	)
	_keep_cinematic_audio_synced()

	# Give the player a moment to initialize.
	await get_tree().process_frame

	# Fade away the black overlay to reveal the video.
	var reveal_video := create_tween()
	reveal_video.tween_property(
		fade_rect,
		"color",
		Color(0, 0, 0, 0),
		1.0
	)
	await reveal_video.finished

	print("Cinematic video is playing.")

	# Wait until the video finishes or Skip is pressed.
	while is_instance_valid(video_player) and video_player.is_playing() and not _skip_cinematic:
		await get_tree().process_frame
		if not is_inside_tree():
			return

	_cinematic_active = false
	var was_skipped := _skip_cinematic
	print("Cinematic video finished." if not was_skipped else "Cinematic video skipped.")

	# Cover the screen before we clean up the video.
	var cover_video := create_tween()
	cover_video.tween_property(
		fade_rect,
		"color",
		Color(0, 0, 0, 1),
		0.35 if was_skipped else 1.0
	)
	await cover_video.finished

	video_player.stop()
	cinematic_layer.queue_free()
	if is_instance_valid(skip_layer):
		skip_layer.queue_free()
	GameSettings.fade_out_player(cinematic_audio, 0.4)

	# Let the rain die away on a black screen, then wake up in the forest.
	# The black fade overlay lives on the root, so it survives the scene change;
	# forest.gd fades it out and removes it.
	await get_tree().create_timer(0.15 if was_skipped else 0.8).timeout
	print("Cinematic finished. Entering the forest.")
	get_tree().change_scene_to_file(FOREST_SCENE)


func restore_player() -> void:
	if is_instance_valid(player):
		player.set_physics_process(true)


## Keeps the rain/thunder locked to the video so lightning and thunder line up
## even if the video starts a little late or drifts. Runs until the video ends.
func _keep_cinematic_audio_synced() -> void:
	while is_instance_valid(video_player) and video_player.is_playing():
		await get_tree().create_timer(0.25).timeout
		if not is_instance_valid(video_player) or not is_instance_valid(cinematic_audio):
			return
		var target := video_player.stream_position - CINEMATIC_AUDIO_OFFSET
		var drift := cinematic_audio.get_playback_position() - target
		if absf(drift) > 0.06 and target >= 0.0 \
				and target < cinematic_audio.stream.get_length():
			cinematic_audio.seek(target)
