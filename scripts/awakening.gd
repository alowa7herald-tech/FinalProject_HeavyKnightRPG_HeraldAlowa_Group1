extends Node2D
## Class awakening scene, in the castle main hall: the Royal Wizard reveals the prince's class.
## Each dialogue line has a "cue" that triggers the matching animation.

const WORLD_SCENE := "res://scenes/world.tscn"
const HALL_SPAWN := Vector2(640, 245) # where the prince appears when he comes back from the throne room
const RITUAL_SPAWN := Vector2(640, 420) # authored position inside the magic circle
const HALL_WALK_AREA := Rect2(50, 180, 1180, 480)
const DOOR_X := 640.0 # the door in the north wall leads to the throne room again
const DOOR_HALF_W := 64.0
const CIRCLE_SQUASH := 0.42 # Makes the circle look like it lies on the floor.

const COLOR_ARCANE := Color(0.55, 0.45, 1.0)
const COLOR_WARNING := Color(1.0, 0.35, 0.25)
const COLOR_AWAKENED := Color(1.0, 0.72, 0.3)
const COLOR_STAFF := Color(1.0, 0.75, 0.35)

@onready var stage: Node2D = $Stage
@onready var hall: MainHall = $Stage/Hall
@onready var circle: MagicCircle = $Stage/MagicCircle
@onready var beam: Sprite2D = $Stage/Beam
@onready var wizard: Node2D = $Stage/Wizard
@onready var wizard_sprite: AnimatedSprite2D = $Stage/Wizard/Sprite
@onready var staff_glow: Sprite2D = $Stage/Wizard/StaffGlow
@onready var player: CharacterBody2D = $Stage/Player
@onready var sparks: CPUParticles2D = $Stage/Sparks
@onready var burst: CPUParticles2D = $Stage/Burst

# Dialogue (same lines as the old wizard script, now with animation cues).
var dialogue_lines: Array[Dictionary] = [
	{"speaker": "Royal Wizard", "text": "Welcome, young prince. It is time to awaken your class.", "cue": "intro"},
	{"speaker": "Royal Wizard", "text": "Let the ancient magic reveal your true potential!", "cue": "raise"},
	{"speaker": "", "text": "*The magic circle glows as the ritual begins...*", "cue": "ritual"},
	{"speaker": "Royal Wizard", "text": "Hmm... This can't be...", "cue": "shock"},
	{"speaker": "Royal Wizard", "text": "Your awakened class is... Heavy Knight!", "cue": "reveal"},
	{"speaker": "Royal Wizard", "text": "A Heavy Knight? I never expected this result.", "cue": "settle"},
	{"speaker": "Royal Wizard", "text": "You should report your awakening to your father, the King.", "cue": "outro"},
]

var dialogue_active: bool = false
var dialogue_index: int = 0
var is_typing: bool = false
var typing_id: int = 0
var typing_speed: float = 0.03

# Dialogue UI.
var dialogue_layer: CanvasLayer
var dialogue_panel: PanelContainer
var speaker_label: Label
var dialogue_label: Label
var continue_label: Label

# Screen effects.
var fade_rect: ColorRect
var flash: Sprite2D # additive glow limited to the ritual strip, so a flash never washes over the court
var banner: VBoxContainer

# Animation state.
var glow_texture: GradientTexture2D
var glow_level: float = 0.8
var glow_color: Color = COLOR_STAFF
var wizard_home: Vector2
var player_home: Vector2

var pose_tween: Tween
var circle_tween: Tween
var player_tween: Tween
var stage_tween: Tween

# Sound effects & voice-over.
var charge_sound: AudioStreamPlayer
const WIZARD_VO_PATH := "res://assets/audio/voice/wizard_vo.mp3"
const WIZARD_VO_SEGMENTS: Array = [
	# One entry per dialogue_lines index; [] = narration line, no voice. Bounds sit inside the silent gaps.
	[0.00, 4.30],   # 0: Welcome, young prince. It is time to awaken your class.
	[4.45, 8.19],   # 1: Let the ancient magic reveal your true potential!
	[],             # 2: *The magic circle glows as the ritual begins...* (no VO)
	[8.55, 10.68],  # 3: Hmm... This can't be...
	[10.98, 14.04], # 4: Your awakened class is... Heavy Knight!
	[14.30, 17.75], # 5: A Heavy Knight? I never expected this result.
	[18.02, 21.32], # 6: You should report your awakening to your father, the King.
]
var voice_player: AudioStreamPlayer
var _voice_token: int = 0

# Morning ceremony: king, court and sunbeams (see ceremony.gd).
const MORNING_TINT := Color(1.05, 0.97, 0.85)
var ceremony: Ceremony
var free_roam := false # coming back from the throne room: no ritual, the prince walks around
var leaving := false


func _ready() -> void:
	_setup_voice_player()
	glow_texture = _make_glow_texture()
	wizard_home = wizard.position
	player_home = player.position

	free_roam = GameSettings.returning_to_hall
	GameSettings.returning_to_hall = false
	# The player scene is reused across scenes; restore its visual state when
	# entering the awakening so a prior effect cannot leave the prince hidden.
	player.visible = true
	player.modulate = Color.WHITE
	var player_sprite := player.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if player_sprite != null:
		player_sprite.visible = true
		player_sprite.modulate = Color.WHITE

	# The prince only stands in the circle during the ritual; on a return visit he walks.
	if free_roam:
		player.position = HALL_SPAWN
	else:
		# Player._ready() restores the last saved position. A new game saves (0, 0),
		# which would place the prince offscreen unless the ritual spawn is restored.
		player.position = RITUAL_SPAWN
		player_home = RITUAL_SPAWN
		player.set_physics_process(false)
	if player_sprite != null and player_sprite.sprite_frames.has_animation("idle_down"):
		player_sprite.play("idle_down")

	# Morning in the main hall: daylight instead of night, with the court watching.
	hall.modulate = MORNING_TINT
	ceremony = Ceremony.new()
	ceremony.scattered = free_roam
	stage.add_child(ceremony)
	stage.move_child(ceremony, hall.get_index() + 1) # right above the hall, below the ritual

	# Circle starts hidden and small.
	circle.modulate.a = 0.0
	circle.scale = Vector2(0.3, 0.3 * CIRCLE_SQUASH)

	# Glow sprites use the generated radial texture.
	staff_glow.texture = glow_texture
	beam.texture = glow_texture
	beam.modulate = Color(COLOR_ARCANE.r, COLOR_ARCANE.g, COLOR_ARCANE.b, 0.0)

	_setup_particles()
	_create_dialogue_ui()
	_create_screen_effects()
	_create_banner()
	_start_idle()

	if free_roam:
		player.reparent(ceremony) # y-sorted with the court
		wizard.reparent(ceremony) # solid and y-sorted too, so the prince walks around him
		ceremony.block(wizard.position + Vector2(0, 75), 40.0)
		await _fade_from_black(0.8)
		return
	await _fade_from_black(1.2)
	_start_dialogue()


func _physics_process(_delta: float) -> void:
	if not free_roam or leaving:
		return
	player.position = player.position.clamp(HALL_WALK_AREA.position, HALL_WALK_AREA.end)
	if player.position.y < HALL_WALK_AREA.position.y + 8.0 and absf(player.position.x - DOOR_X) < DOOR_HALF_W:
		leaving = true
		player.set_physics_process(false)
		await _fade_to_black(0.8)
		get_tree().change_scene_to_file(WORLD_SCENE)


func _process(_delta: float) -> void:
	# Staff glow flickers like a flame; glow_level is tweened by the cues.
	var t := Time.get_ticks_msec() / 1000.0
	var pulse := 1.0 + 0.12 * sin(t * 6.0) + 0.05 * sin(t * 13.0)
	staff_glow.scale = Vector2.ONE * 0.55 * glow_level * pulse
	staff_glow.modulate = Color(
		glow_color.r,
		glow_color.g,
		glow_color.b,
		clampf(0.5 * glow_level, 0.0, 1.0)
	)


# ---------------------------------------------------------------------------
# Setup helpers
# ---------------------------------------------------------------------------

func _make_glow_texture() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 1))
	gradient.set_color(1, Color(1, 1, 1, 0))

	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 128
	tex.height = 128
	return tex


func _setup_particles() -> void:
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 1, 1, 0))

	# Continuous sparks rising from the circle.
	sparks.texture = glow_texture
	sparks.emitting = false
	sparks.amount = 70
	sparks.lifetime = 2.2
	sparks.explosiveness = 0.0
	sparks.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	sparks.emission_rect_extents = Vector2(100, 25)
	sparks.direction = Vector2.UP
	sparks.spread = 10.0
	sparks.gravity = Vector2.ZERO
	sparks.initial_velocity_min = 40.0
	sparks.initial_velocity_max = 110.0
	sparks.scale_amount_min = 0.06
	sparks.scale_amount_max = 0.16
	sparks.color = COLOR_ARCANE
	sparks.color_ramp = fade

	# One-shot burst for the class reveal.
	burst.texture = glow_texture
	burst.emitting = false
	burst.one_shot = true
	burst.amount = 90
	burst.lifetime = 1.3
	burst.explosiveness = 1.0
	burst.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	burst.emission_sphere_radius = 20.0
	burst.direction = Vector2.UP
	burst.spread = 180.0
	burst.gravity = Vector2.ZERO
	burst.initial_velocity_min = 70.0
	burst.initial_velocity_max = 140.0
	burst.scale_amount_min = 0.06
	burst.scale_amount_max = 0.2
	burst.color = COLOR_AWAKENED
	burst.color_ramp = fade

	# Self-check (debug builds): sideways reach of every particle effect stays inside the ritual strip.
	var spark_reach := sparks.emission_rect_extents.x + sparks.initial_velocity_max * sparks.lifetime \
		* sin(deg_to_rad(sparks.spread)) + sparks.scale_amount_max * 64.0
	var burst_reach := burst.emission_sphere_radius + burst.initial_velocity_max * burst.lifetime \
		+ burst.scale_amount_max * 64.0
	var circle_reach := circle.radius * 1.1 + 10.0 # biggest circle size (the reveal) plus its rune marks
	assert(maxf(circle_reach, maxf(spark_reach, burst_reach)) <= Ceremony.RITUAL_HALF_W + 0.5, # +0.5: float rounding (200*1.1+10 lands a hair over 230)
		"particle effects reach past the ritual strip")


func _create_dialogue_ui() -> void:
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
	speaker_label.add_theme_font_size_override("font_size", 24)
	container.add_child(speaker_label)

	dialogue_label = Label.new()
	dialogue_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialogue_label.add_theme_font_size_override("font_size", 18)
	dialogue_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	container.add_child(dialogue_label)

	continue_label = Label.new()
	continue_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	container.add_child(continue_label)

	dialogue_panel.hide()


func _create_screen_effects() -> void:
	# White flash: a glow over the ritual circle only (see `flash`), never the whole screen.
	flash = Sprite2D.new()
	flash.texture = glow_texture
	flash.material = circle.material
	flash.position = circle.position
	flash.scale = Vector2.ONE * (2.0 * Ceremony.RITUAL_HALF_W / glow_texture.width)
	flash.modulate.a = 0.0
	stage.add_child(flash)

	# Black fade used for entering and leaving the scene.
	var fade_layer := CanvasLayer.new()
	fade_layer.layer = 100
	add_child(fade_layer)

	fade_rect = ColorRect.new()
	fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade_rect.color = Color(0, 0, 0, 1)
	fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade_layer.add_child(fade_rect)


func _create_banner() -> void:
	var banner_layer := CanvasLayer.new()
	banner_layer.layer = 20
	add_child(banner_layer)

	banner = VBoxContainer.new()
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var title := Label.new()
	title.text = "CLASS AWAKENED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(1.0, 0.9, 0.6))
	title.add_theme_color_override("font_outline_color", Color.BLACK)
	title.add_theme_constant_override("outline_size", 8)
	banner.add_child(title)

	var class_name_label := Label.new()
	class_name_label.text = "HEAVY KNIGHT"
	class_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	class_name_label.add_theme_font_size_override("font_size", 64)
	class_name_label.add_theme_color_override("font_color", COLOR_AWAKENED)
	class_name_label.add_theme_color_override("font_outline_color", Color.BLACK)
	class_name_label.add_theme_constant_override("outline_size", 12)
	banner.add_child(class_name_label)

	banner_layer.add_child(banner)
	banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE)
	banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	banner.offset_top = 50
	banner.modulate.a = 0.0


# ---------------------------------------------------------------------------
# Wizard idle animation
# ---------------------------------------------------------------------------

func _start_idle() -> void:
	# Gentle breathing: the sprite bobs up and stretches slightly, then settles.
	var base := wizard_sprite.scale
	var idle := create_tween().set_loops()
	idle.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	idle.tween_property(wizard_sprite, "position:y", -4.0, 1.4)
	idle.parallel().tween_property(wizard_sprite, "scale", Vector2(base.x, base.y * 1.025), 1.4)
	idle.tween_property(wizard_sprite, "position:y", 0.0, 1.4)
	idle.parallel().tween_property(wizard_sprite, "scale", base, 1.4)


# ---------------------------------------------------------------------------
# Dialogue flow
# ---------------------------------------------------------------------------

func _start_dialogue() -> void:
	dialogue_active = true
	dialogue_index = 0
	dialogue_panel.show()
	_show_current_line()


func _show_current_line() -> void:
	typing_id += 1
	var current_id := typing_id

	var line: Dictionary = dialogue_lines[dialogue_index]
	var speaker := str(line["speaker"])
	speaker_label.text = speaker
	speaker_label.visible = speaker != ""
	dialogue_label.text = ""
	continue_label.text = "Click, Space, or Enter to skip"

	_run_cue(str(line["cue"]))
	_play_voice_line(dialogue_index)

	is_typing = true
	_type_text(str(line["text"]), current_id)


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


func _type_text(line: String, current_id: int) -> void:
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
	_advance_dialogue()


func _advance_dialogue() -> void:
	dialogue_index += 1

	if dialogue_index >= dialogue_lines.size():
		_end_scene()
		return

	_show_current_line()


func _end_scene() -> void:
	typing_id += 1
	is_typing = false
	dialogue_active = false
	_stop_voice()
	dialogue_panel.hide()

	# Let the last glow die down, then leave for the throne room (the King waits there).
	_fade_circle(0.0, 0.8)
	_tween_banner(0.0, 0.8)
	GameSettings.fade_out_player(charge_sound, 0.5)
	await get_tree().create_timer(0.6).timeout
	await _fade_to_black(1.2)

	get_tree().change_scene_to_file(WORLD_SCENE)


# ---------------------------------------------------------------------------
# Animation cues (one per dialogue line)
# ---------------------------------------------------------------------------

func _run_cue(cue: String) -> void:
	match cue:
		"intro":
			pass
		"raise":
			_cue_raise()
		"ritual":
			_cue_ritual()
		"shock":
			_cue_shock()
		"reveal":
			_cue_reveal()
		"settle":
			_cue_settle()
		"outro":
			_cue_outro()


func _cue_raise() -> void:
	# The wizard lifts his staff and the circle faintly appears.
	_pose(Vector2(0, -14), -0.07, Vector2(1.03, 1.03), 0.7)
	_tween_glow(1.4, COLOR_ARCANE, 0.7)
	_show_circle(0.35, 0.55, COLOR_ARCANE, 0.5, 1.2)


func _cue_ritual() -> void:
	# Full ritual: circle blazes, sparks rise, the prince floats.
	_pose(Vector2(0, -20), -0.09, Vector2(1.05, 1.05), 1.0)
	_tween_glow(2.0, COLOR_ARCANE, 1.0)
	_show_circle(1.0, 1.0, COLOR_ARCANE, 1.3, 1.5)
	_tween_beam(0.45, COLOR_ARCANE, 1.5)
	sparks.color = COLOR_ARCANE
	sparks.emitting = true
	_levitate_player(true)

	# Rising magical hum while the prince is being awakened.
	GameSettings.fade_out_player(charge_sound, 0.2)
	charge_sound = GameSettings.play_sfx(GameSettings.AWAKENING_CHARGE, -4.0)


func _cue_shock() -> void:
	# Something is wrong: the circle flickers red and the wizard recoils.
	_pose(Vector2(14, -6), 0.12, Vector2(1.08, 1.08), 0.18)
	_tween_glow(0.4, COLOR_WARNING, 0.2)
	_tween_beam(0.2, COLOR_WARNING, 0.3)
	sparks.color = COLOR_WARNING
	circle.tint = COLOR_WARNING
	_flicker_circle()
	_shake_stage(10.0, 0.6)
	ceremony.gasp()

	# The ritual goes wrong: cut the hum and play the discordant warning.
	GameSettings.fade_out_player(charge_sound, 0.15)
	charge_sound = null
	GameSettings.play_sfx(GameSettings.AWAKENING_WARNING, -3.0)


func _cue_reveal() -> void:
	# Heavy Knight! Flash, golden burst, and the class banner appears.
	_flash(0.9)
	_shake_stage(14.0, 0.4)
	ceremony.gasp()
	_show_circle(1.0, 1.1, COLOR_AWAKENED, 1.8, 0.4)
	_tween_beam(0.9, COLOR_AWAKENED, 0.3)
	_tween_glow(1.8, COLOR_AWAKENED, 0.3)
	_pose(Vector2(0, -8), 0.0, Vector2(1.0, 1.0), 0.4)
	sparks.color = COLOR_AWAKENED
	burst.restart()
	burst.emitting = true
	_tween_banner(1.0, 0.6)
	GameSettings.play_sfx(GameSettings.AWAKENING_REVEAL)

	# Golden flash on the prince.
	player.modulate = Color(2.4, 1.9, 1.0)
	var glow_tween := create_tween()
	glow_tween.tween_property(player, "modulate", Color.WHITE, 1.4)


func _cue_settle() -> void:
	# The magic calms. The wizard shakes his head in disbelief.
	sparks.emitting = false
	_show_circle(0.55, 1.0, COLOR_AWAKENED, 0.8, 1.2)
	_tween_beam(0.0, COLOR_AWAKENED, 1.2)
	_tween_glow(0.8, COLOR_STAFF, 1.2)
	_levitate_player(false)

	if pose_tween != null and pose_tween.is_valid():
		pose_tween.kill()
	pose_tween = create_tween()
	pose_tween.tween_property(wizard, "position", wizard_home, 0.4)
	pose_tween.parallel().tween_property(wizard, "scale", Vector2.ONE, 0.4)
	for angle in [0.05, -0.05, 0.04, -0.04, 0.0]:
		pose_tween.tween_property(wizard, "rotation", angle, 0.12)


func _cue_outro() -> void:
	_fade_circle(0.0, 2.0)
	_tween_glow(0.8, COLOR_STAFF, 1.0)


# ---------------------------------------------------------------------------
# Animation building blocks
# ---------------------------------------------------------------------------

func _pose(offset: Vector2, rot: float, scl: Vector2, duration: float) -> void:
	if pose_tween != null and pose_tween.is_valid():
		pose_tween.kill()
	pose_tween = create_tween().set_parallel(true)
	pose_tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pose_tween.tween_property(wizard, "position", wizard_home + offset, duration)
	pose_tween.tween_property(wizard, "rotation", rot, duration)
	pose_tween.tween_property(wizard, "scale", scl, duration)


func _tween_glow(level: float, color: Color, duration: float) -> void:
	var t := create_tween().set_parallel(true)
	t.tween_property(self, "glow_level", level, duration)
	t.tween_property(self, "glow_color", color, duration)


func _show_circle(alpha: float, size: float, color: Color, power: float, duration: float) -> void:
	if circle_tween != null and circle_tween.is_valid():
		circle_tween.kill()
	circle.tint = color
	circle_tween = create_tween().set_parallel(true)
	circle_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	circle_tween.tween_property(circle, "modulate:a", alpha, duration)
	circle_tween.tween_property(circle, "scale", Vector2(size, size * CIRCLE_SQUASH), duration)
	circle_tween.tween_property(circle, "intensity", power, duration)


func _fade_circle(alpha: float, duration: float) -> void:
	if circle_tween != null and circle_tween.is_valid():
		circle_tween.kill()
	circle_tween = create_tween()
	circle_tween.tween_property(circle, "modulate:a", alpha, duration)


func _flicker_circle() -> void:
	if circle_tween != null and circle_tween.is_valid():
		circle_tween.kill()
	circle.modulate.a = 1.0
	circle_tween = create_tween()
	for level in [0.1, 1.8, 0.2, 1.5, 0.3, 1.4]:
		circle_tween.tween_property(circle, "intensity", level, 0.09)


func _tween_beam(alpha: float, color: Color, duration: float) -> void:
	var t := create_tween()
	t.tween_property(beam, "modulate", Color(color.r, color.g, color.b, alpha), duration)


func _levitate_player(up: bool) -> void:
	if player_tween != null and player_tween.is_valid():
		player_tween.kill()
	player_tween = create_tween()

	if up:
		var float_y := player_home.y - 18.0
		player_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		player_tween.tween_property(player, "position:y", float_y, 1.2)
		for i in range(8):
			player_tween.tween_property(player, "position:y", float_y - 5.0, 0.7)
			player_tween.tween_property(player, "position:y", float_y, 0.7)
		player.modulate = Color(1.3, 1.3, 1.8)
	else:
		player_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		player_tween.tween_property(player, "position:y", player_home.y, 0.9)


func _shake_stage(strength: float, duration: float) -> void:
	if stage_tween != null and stage_tween.is_valid():
		stage_tween.kill()
	stage_tween = create_tween()

	var step := 0.04
	var steps := int(duration / step)
	for i in range(steps):
		var falloff := 1.0 - float(i) / float(steps)
		var jitter := Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * strength * falloff
		stage_tween.tween_property(stage, "position", jitter, step)
	stage_tween.tween_property(stage, "position", Vector2.ZERO, step)


func _flash(strength: float) -> void:
	flash.modulate.a = strength
	var t := create_tween()
	t.tween_property(flash, "modulate:a", 0.0, 0.8)


func _tween_banner(alpha: float, duration: float) -> void:
	var t := create_tween()
	t.tween_property(banner, "modulate:a", alpha, duration)


func _fade_from_black(duration: float) -> void:
	var t := create_tween()
	t.tween_property(fade_rect, "color", Color(0, 0, 0, 0), duration)
	await t.finished


func _fade_to_black(duration: float) -> void:
	var t := create_tween()
	t.tween_property(fade_rect, "color", Color(0, 0, 0, 1), duration)
	await t.finished
