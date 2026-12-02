extends CharacterBody2D

@onready var interaction_area: Area2D = $InteractionArea

var dialogue_active: bool = false
var dialogue_started: bool = false
var dialogue_index: int = 0
var player: CharacterBody2D

var is_typing: bool = false
var typing_id: int = 0
var typing_speed: float = 0.025

var dialogue_lines: Array[String] = [
	"Welcome, young prince. It is time to awaken your class.",
	"Let the ancient magic reveal your true potential!",
	"*The magic circle glows as the ritual begins...*",
	"Hmm... This can't be...",
	"Your awakened class is... Heavy Knight!",
	"A Heavy Knight? I never expected this result.",
	"You should report your awakening to your father, the King."
]

var dialogue_layer: CanvasLayer
var dialogue_panel: PanelContainer
var speaker_label: Label
var dialogue_label: Label
var continue_label: Label

const WIZARD_VO_PATH := "res://assets/audio/voice/wizard_vo.mp3"
const WIZARD_VO_SEGMENTS: Array = [
	[0.00, 4.30],   # 0: Welcome, young prince. It is time to awaken your class.
	[4.45, 8.19],   # 1: Let the ancient magic reveal your true potential!
	[],             # 2: *The magic circle glows as the ritual begins...*
	[8.55, 10.68],  # 3: Hmm... This can't be...
	[10.98, 14.04], # 4: Your awakened class is... Heavy Knight!
	[14.30, 17.75], # 5: A Heavy Knight? I never expected this result.
	[18.02, 21.32], # 6: You should report your awakening to your father, the King.
]

var voice_player: AudioStreamPlayer
var _voice_token: int = 0


func _ready() -> void:
	print("Wizard is ready.")

	_setup_voice_player()

	if not interaction_area.body_entered.is_connected(_on_body_entered):
		interaction_area.body_entered.connect(_on_body_entered)

	create_dialogue_ui()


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
	speaker_label.text = "Royal Wizard"
	speaker_label.add_theme_font_size_override("font_size", 24)
	container.add_child(speaker_label)

	dialogue_label = Label.new()
	dialogue_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialogue_label.add_theme_font_size_override("font_size", 18)
	dialogue_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	container.add_child(dialogue_label)

	continue_label = Label.new()
	continue_label.text = "Press Space or Enter to continue"
	continue_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	container.add_child(continue_label)

	dialogue_panel.hide()


func _on_body_entered(body: Node2D) -> void:
	if body.name != "Player":
		return

	if dialogue_started:
		return

	player = body as CharacterBody2D
	start_dialogue()


func start_dialogue() -> void:
	dialogue_started = true
	dialogue_active = true
	dialogue_index = 0

	if is_instance_valid(player):
		player.set_physics_process(false)

	dialogue_panel.show()
	show_current_line()


func show_current_line() -> void:
	typing_id += 1
	var current_id := typing_id

	dialogue_label.text = ""
	continue_label.text = "Click, Space, or Enter to skip"

	is_typing = true
	_play_voice_line(dialogue_index)
	type_text(dialogue_lines[dialogue_index], current_id)


func _setup_voice_player() -> void:
	voice_player = AudioStreamPlayer.new()
	voice_player.name = "VoicePlayer"
	voice_player.bus = GameSettings.BUS_SFX
	add_child(voice_player)
	if ResourceLoader.exists(WIZARD_VO_PATH):
		var stream := load(WIZARD_VO_PATH) as AudioStream
		if stream is AudioStreamMP3:
			(stream as AudioStreamMP3).loop = false
		voice_player.stream = stream
	else:
		push_warning("Wizard voice-over not found: " + WIZARD_VO_PATH)


func _play_voice_line(index: int) -> void:
	_stop_voice()
	if voice_player == null or voice_player.stream == null:
		return
	if index < 0 or index >= WIZARD_VO_SEGMENTS.size():
		return
	var seg: Array = WIZARD_VO_SEGMENTS[index]
	if seg.is_empty():
		return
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


func advance_dialogue() -> void:
	dialogue_index += 1

	if dialogue_index >= dialogue_lines.size():
		end_dialogue()
		return

	show_current_line()


func end_dialogue() -> void:
	typing_id += 1
	is_typing = false
	dialogue_active = false
	_stop_voice()
	dialogue_panel.hide()

	if is_instance_valid(player):
		player.set_physics_process(true)

	print("The class awakening dialogue has ended.")
