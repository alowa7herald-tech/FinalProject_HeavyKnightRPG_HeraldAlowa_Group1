extends Node2D
## Main menu for Heavy Knight RPG.
## Animated throne-room backdrop: slow camera drift, flickering candle and
## torch light, light shafts from the stained-glass windows, rising embers,
## floating dust and a slowly turning golden ritual circle.
## Everything is built in code (same style as awakening.gd), so the .tscn
## only holds this script.

const START_SCENE := "res://scenes/awakening.tscn"
const CASTLE_TEXTURE := "res://assets/characters/castle.png"

# Names shown in the credits screen.
const CREDITS_NAMES: Array[String] = [
	"Hareld Evan Alowa",
	"Mikko C. Lambo",
	"Michael Belena Jr.",
]

# Palette taken from the castle art.
const COLOR_GOLD := Color(1.0, 0.8, 0.4)
const COLOR_GOLD_DIM := Color(0.85, 0.68, 0.38)
const COLOR_CRIMSON := Color(0.55, 0.08, 0.1)
const COLOR_CRIMSON_BRIGHT := Color(0.75, 0.14, 0.14)
const COLOR_STONE := Color(0.07, 0.065, 0.1)
const COLOR_FLAME := Color(1.0, 0.62, 0.22)
const COLOR_WINDOW := Color(0.55, 0.68, 1.0)

# Castle art is 1536x1024. Light positions below were picked on a
# 1344x896 preview of it, so they are scaled by this factor.
const ART_SIZE := Vector2(1536.0, 1024.0)
const PREVIEW_TO_ART := 1536.0 / 1344.0

# [position on preview, glow size, brightness]
const LIGHTS: Array = [
	[Vector2(572, 160), 1.3, 0.55],  # candelabra by the throne
	[Vector2(770, 160), 1.3, 0.55],
	[Vector2(272, 232), 1.3, 0.5],   # candelabra by the side tables
	[Vector2(1070, 228), 1.3, 0.5],
	[Vector2(407, 405), 1.4, 0.55],  # pillar candles
	[Vector2(935, 405), 1.4, 0.55],
	[Vector2(407, 660), 1.4, 0.55],
	[Vector2(935, 660), 1.4, 0.55],
	[Vector2(108, 182), 1.9, 0.6],   # wall torches
	[Vector2(1232, 182), 1.9, 0.6],
	[Vector2(65, 420), 1.9, 0.6],
	[Vector2(1278, 420), 1.9, 0.6],
	[Vector2(100, 665), 1.3, 0.5],   # candelabra by the statues
	[Vector2(1240, 665), 1.3, 0.5],
	[Vector2(560, 775), 2.3, 0.75],  # braziers by the entrance
	[Vector2(775, 775), 2.3, 0.75],
]

# [window centre x on preview, window bottom y on preview]
const WINDOWS: Array = [
	[450.0, 155.0],
	[630.0, 140.0],
	[712.0, 140.0],
	[890.0, 155.0],
]

var busy: bool = false
var time: float = 0.0

# Background nodes.
var backdrop: Sprite2D
var glow_texture: GradientTexture2D
var flickers: Array[Dictionary] = []
var shafts: Array[Polygon2D] = []
var circle: MagicCircle
var title_glow: Sprite2D
var embers: CPUParticles2D
var dust: CPUParticles2D
var parallax: Vector2 = Vector2.ZERO

# UI.
var ui_layer: CanvasLayer
var ui_root: Control
var title_box: VBoxContainer
var title_label: Label
var menu_box: VBoxContainer
var hint_label: Label
var buttons: Array[Button] = []
var button_texts: Dictionary = {}
var credits_panel: Control
var credits_back: Button
var credits_button: Button
var settings_button: Button
var settings_panel: Control
var settings_back: Button
var master_slider: HSlider
var music_slider: HSlider
var sfx_slider: HSlider
var fullscreen_button: Button
var fade_rect: ColorRect

# New-game confirmation (shown only when a save would be overwritten).
var start_button: Button
var new_game_panel: Control
var confirm_start_button: Button
var confirm_cancel_button: Button


func _ready() -> void:
	glow_texture = _make_glow_texture()

	_build_backdrop()
	_build_light_shafts()
	_build_lights()
	_build_circle()
	_build_particles()
	_build_ui()
	_build_credits()
	_build_settings()
	_build_confirm()
	_build_fade()

	get_viewport().size_changed.connect(_layout)
	_layout()

	# Background music (keeps playing if it is already running).
	GameSettings.play_music(GameSettings.MENU_MUSIC, 3.0)

	await _intro()


func _process(delta: float) -> void:
	time += delta
	var vp := get_viewport_rect().size

	# --- Camera: slow zoom and drift, plus a little mouse parallax. ---
	var cover := maxf(vp.x / ART_SIZE.x, vp.y / ART_SIZE.y)
	var zoom := cover * (1.09 + 0.035 * sin(time * 0.11))
	var mouse_offset := (get_viewport().get_mouse_position() - vp * 0.5) / vp
	parallax = parallax.lerp(-mouse_offset * 14.0, minf(delta * 2.0, 1.0))
	var drift := Vector2(sin(time * 0.07) * 14.0, cos(time * 0.05) * 9.0)
	backdrop.scale = Vector2(zoom, zoom)
	backdrop.position = vp * 0.5 + drift + parallax

	# --- Candle and torch flicker. ---
	for f in flickers:
		var spr: Sprite2D = f["sprite"]
		var speed: float = f["speed"]
		var phase: float = f["phase"]
		var level := 0.86 + 0.14 * sin(time * speed + phase)
		level += 0.07 * sin(time * speed * 2.7 + phase * 1.7)
		var base_scale: float = f["scale"]
		var base_alpha: float = f["alpha"]
		spr.scale = Vector2.ONE * base_scale * level
		spr.modulate = Color(COLOR_FLAME.r, COLOR_FLAME.g, COLOR_FLAME.b, base_alpha * level)

	# --- Window light shafts slowly breathe. ---
	for i in range(shafts.size()):
		var a := 0.62 + 0.38 * sin(time * 0.35 + float(i) * 1.7)
		shafts[i].modulate.a = a

	# --- Ritual circle glow and title shimmer. ---
	if circle != null:
		circle.intensity = 0.75 + 0.2 * sin(time * 0.9)
	if title_glow != null:
		var pulse := 0.85 + 0.15 * sin(time * 1.3)
		title_glow.modulate = Color(1.0, 0.55, 0.2, 0.28 * pulse)
	if title_label != null:
		var shimmer := 1.0 + 0.05 * sin(time * 1.6)
		title_label.modulate = Color(shimmer, shimmer, shimmer, title_label.modulate.a)


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if new_game_panel != null and new_game_panel.visible:
		get_viewport().set_input_as_handled()
		_close_confirm()
	elif credits_panel != null and credits_panel.visible:
		get_viewport().set_input_as_handled()
		_close_credits()
	elif settings_panel != null and settings_panel.visible:
		get_viewport().set_input_as_handled()
		_close_settings()


# ---------------------------------------------------------------------------
# Background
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


func _additive() -> CanvasItemMaterial:
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return mat


func _preview_to_local(p: Vector2) -> Vector2:
	# Converts a point on the 1344x896 preview into the backdrop's local space
	# (the sprite is centred, so its origin is the middle of the picture).
	return p * PREVIEW_TO_ART - ART_SIZE * 0.5


func _build_backdrop() -> void:
	backdrop = Sprite2D.new()
	backdrop.name = "Backdrop"
	backdrop.texture = load(CASTLE_TEXTURE) as Texture2D
	# Slightly darkened and cooled so the lights and the title stand out.
	backdrop.modulate = Color(0.62, 0.6, 0.78)
	add_child(backdrop)


func _build_light_shafts() -> void:
	# Soft beams of moonlight falling from the stained-glass windows.
	for w in WINDOWS:
		var centre_x: float = w[0]
		var bottom_y: float = w[1]
		var lean := signf(672.0 - centre_x) * 70.0
		var floor_y := 560.0

		var top_left := _preview_to_local(Vector2(centre_x - 22.0, bottom_y))
		var top_right := _preview_to_local(Vector2(centre_x + 22.0, bottom_y))
		var low_right := _preview_to_local(Vector2(centre_x + lean + 80.0, floor_y))
		var low_left := _preview_to_local(Vector2(centre_x + lean - 80.0, floor_y))

		var poly := Polygon2D.new()
		poly.polygon = PackedVector2Array([top_left, top_right, low_right, low_left])
		var top_color := Color(COLOR_WINDOW.r, COLOR_WINDOW.g, COLOR_WINDOW.b, 0.3)
		var low_color := Color(COLOR_WINDOW.r, COLOR_WINDOW.g, COLOR_WINDOW.b, 0.0)
		poly.vertex_colors = PackedColorArray([top_color, top_color, low_color, low_color])
		poly.material = _additive()
		backdrop.add_child(poly)
		shafts.append(poly)


func _build_lights() -> void:
	# Warm flickering glows laid over every candle, torch and brazier.
	var index := 0
	for l in LIGHTS:
		var spr := Sprite2D.new()
		spr.texture = glow_texture
		spr.material = _additive()
		spr.position = _preview_to_local(l[0])
		backdrop.add_child(spr)

		flickers.append({
			"sprite": spr,
			"scale": float(l[1]) * 1.6,
			"alpha": float(l[2]),
			"speed": randf_range(5.0, 9.0),
			"phase": float(index) * 1.37 + randf() * TAU,
		})
		index += 1


func _build_circle() -> void:
	# The same ritual circle from the awakening scene, lying on the throne
	# room floor in gold, turning slowly.
	circle = MagicCircle.new()
	circle.tint = COLOR_GOLD
	circle.intensity = 0.8
	circle.spin_speed = 0.22
	circle.material = _additive()
	circle.modulate.a = 0.45
	add_child(circle)

	# A warm halo behind the title.
	title_glow = Sprite2D.new()
	title_glow.texture = glow_texture
	title_glow.material = _additive()
	add_child(title_glow)


func _build_particles() -> void:
	# Embers drifting up from the braziers across the whole hall.
	var ember_fade := Gradient.new()
	ember_fade.offsets = PackedFloat32Array([0.0, 0.12, 0.6, 1.0])
	ember_fade.colors = PackedColorArray([
		Color(1.0, 0.85, 0.5, 0.0),
		Color(1.0, 0.7, 0.3, 1.0),
		Color(1.0, 0.4, 0.12, 0.7),
		Color(0.8, 0.15, 0.05, 0.0),
	])

	embers = CPUParticles2D.new()
	embers.texture = glow_texture
	embers.material = _additive()
	embers.amount = 70
	embers.lifetime = 9.0
	embers.preprocess = 9.0
	embers.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	embers.direction = Vector2.UP
	embers.spread = 22.0
	embers.gravity = Vector2(10.0, -6.0)
	embers.initial_velocity_min = 30.0
	embers.initial_velocity_max = 85.0
	embers.scale_amount_min = 0.025
	embers.scale_amount_max = 0.07
	embers.color_ramp = ember_fade
	add_child(embers)

	# Pale motes of dust hanging in the moonlight.
	var dust_fade := Gradient.new()
	dust_fade.offsets = PackedFloat32Array([0.0, 0.3, 0.7, 1.0])
	dust_fade.colors = PackedColorArray([
		Color(0.7, 0.8, 1.0, 0.0),
		Color(0.7, 0.8, 1.0, 0.35),
		Color(0.7, 0.8, 1.0, 0.35),
		Color(0.7, 0.8, 1.0, 0.0),
	])

	dust = CPUParticles2D.new()
	dust.texture = glow_texture
	dust.material = _additive()
	dust.amount = 45
	dust.lifetime = 11.0
	dust.preprocess = 11.0
	dust.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	dust.direction = Vector2.UP
	dust.spread = 180.0
	dust.gravity = Vector2.ZERO
	dust.initial_velocity_min = 4.0
	dust.initial_velocity_max = 14.0
	dust.scale_amount_min = 0.03
	dust.scale_amount_max = 0.08
	dust.color_ramp = dust_fade
	add_child(dust)


func _layout() -> void:
	# Keeps the effects centred if the window is resized.
	var vp := get_viewport_rect().size

	circle.position = Vector2(vp.x * 0.5, vp.y * 0.74)
	var circle_scale := vp.x / 1280.0 * 1.35
	circle.scale = Vector2(circle_scale, circle_scale * 0.42)

	title_glow.position = Vector2(vp.x * 0.5, vp.y * 0.24)
	title_glow.scale = Vector2(vp.x / 1280.0 * 8.0, vp.y / 720.0 * 2.2)

	embers.position = Vector2(vp.x * 0.5, vp.y + 20.0)
	embers.emission_rect_extents = Vector2(vp.x * 0.5, 10.0)

	dust.position = vp * 0.5
	dust.emission_rect_extents = vp * 0.5


# ---------------------------------------------------------------------------
# UI
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	ui_layer = CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)

	ui_root = Control.new()
	ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(ui_root)

	# Dark vignette around the edges of the screen.
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
void fragment() {
	vec2 uv = (UV - vec2(0.5)) * vec2(1.0, 1.15);
	float d = dot(uv, uv);
	float v = smoothstep(0.1, 0.55, d);
	COLOR = vec4(0.02, 0.0, 0.05, v * 0.9);
}
"""
	var vignette := ColorRect.new()
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vignette_mat := ShaderMaterial.new()
	vignette_mat.shader = shader
	vignette.material = vignette_mat
	ui_root.add_child(vignette)

	_build_title()
	_build_menu()

	hint_label = Label.new()
	hint_label.text = "Up / Down or Mouse to choose     Enter to confirm"
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.add_theme_font_size_override("font_size", 14)
	hint_label.add_theme_color_override("font_color", Color(0.7, 0.62, 0.5, 0.7))
	hint_label.anchor_left = 0.0
	hint_label.anchor_right = 1.0
	hint_label.anchor_top = 1.0
	hint_label.anchor_bottom = 1.0
	hint_label.offset_top = -40
	hint_label.offset_bottom = -14
	hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(hint_label)


func _build_title() -> void:
	title_box = VBoxContainer.new()
	title_box.anchor_left = 0.0
	title_box.anchor_right = 1.0
	title_box.anchor_top = 0.1
	title_box.anchor_bottom = 0.1
	title_box.grow_vertical = Control.GROW_DIRECTION_END
	title_box.add_theme_constant_override("separation", 2)
	title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(title_box)

	title_label = Label.new()
	title_label.text = "HEAVY KNIGHT"
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.add_theme_font_size_override("font_size", 96)
	title_label.add_theme_color_override("font_color", COLOR_GOLD)
	title_label.add_theme_color_override("font_outline_color", Color(0.18, 0.02, 0.04))
	title_label.add_theme_constant_override("outline_size", 18)
	title_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	title_label.add_theme_constant_override("shadow_offset_x", 0)
	title_label.add_theme_constant_override("shadow_offset_y", 6)
	title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_box.add_child(title_label)

	# Gold divider with a diamond in the middle, then the subtitle.
	var divider := HBoxContainer.new()
	divider.alignment = BoxContainer.ALIGNMENT_CENTER
	divider.add_theme_constant_override("separation", 14)
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_box.add_child(divider)

	divider.add_child(_make_line(190.0))
	divider.add_child(_make_diamond(14.0))
	divider.add_child(_make_line(190.0))

	var subtitle := Label.new()
	subtitle.text = "R   P   G"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 24)
	subtitle.add_theme_color_override("font_color", COLOR_GOLD_DIM)
	subtitle.add_theme_color_override("font_outline_color", Color(0.1, 0.0, 0.02))
	subtitle.add_theme_constant_override("outline_size", 6)
	subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_box.add_child(subtitle)


func _make_line(width: float) -> ColorRect:
	var line := ColorRect.new()
	line.custom_minimum_size = Vector2(width, 2)
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.color = Color(COLOR_GOLD.r, COLOR_GOLD.g, COLOR_GOLD.b, 0.7)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line


func _make_diamond(size_px: float) -> ColorRect:
	var diamond := ColorRect.new()
	diamond.custom_minimum_size = Vector2(size_px, size_px)
	diamond.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	diamond.pivot_offset = Vector2(size_px, size_px) * 0.5
	diamond.rotation = PI / 4.0
	diamond.color = COLOR_GOLD
	diamond.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return diamond


func _build_menu() -> void:
	menu_box = VBoxContainer.new()
	menu_box.anchor_left = 0.5
	menu_box.anchor_right = 0.5
	# Place the full button stack below the subtitle with room for the footer hint.
	menu_box.anchor_top = 0.4
	menu_box.anchor_bottom = 0.4
	menu_box.offset_left = -170
	menu_box.offset_right = 170
	menu_box.offset_top = 0
	menu_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	menu_box.grow_vertical = Control.GROW_DIRECTION_END
	menu_box.add_theme_constant_override("separation", 14)
	ui_root.add_child(menu_box)

	start_button = _make_button("NEW GAME", _on_start_pressed)
	var continue_button := _make_button("CONTINUE", _on_continue_pressed)
	continue_button.disabled = not SaveManager.has_save()
	settings_button = _make_button("SETTINGS", _on_settings_pressed)
	credits_button = _make_button("CREDITS", _on_credits_pressed)
	var quit_button := _make_button("QUIT", _on_quit_pressed)

	# Keyboard / gamepad focus loops through the menu.
	start_button.focus_neighbor_top = quit_button.get_path()
	quit_button.focus_neighbor_bottom = start_button.get_path()
	start_button.focus_neighbor_bottom = continue_button.get_path()
	continue_button.focus_neighbor_top = start_button.get_path()
	continue_button.focus_neighbor_bottom = settings_button.get_path()

	start_button.grab_focus.call_deferred()


func _make_style(bg: Color, border: Color, border_width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(3)
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	style.shadow_color = Color(0, 0, 0, 0.5)
	style.shadow_size = 6
	return style


func _make_button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(340, 58)
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_size_override("font_size", 26)
	button.add_theme_color_override("font_color", COLOR_GOLD_DIM)
	button.add_theme_color_override("font_hover_color", Color(1.0, 0.93, 0.7))
	button.add_theme_color_override("font_focus_color", Color(1.0, 0.93, 0.7))
	button.add_theme_color_override("font_pressed_color", Color.WHITE)

	var normal := _make_style(Color(COLOR_STONE.r, COLOR_STONE.g, COLOR_STONE.b, 0.78), Color(0.45, 0.36, 0.2, 0.9), 2)
	var hover := _make_style(Color(COLOR_CRIMSON.r, COLOR_CRIMSON.g, COLOR_CRIMSON.b, 0.9), COLOR_GOLD, 2)
	var pressed := _make_style(COLOR_CRIMSON_BRIGHT, Color(1.0, 0.9, 0.6), 3)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("focus", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("disabled", normal)

	button_texts[button] = text
	button.pressed.connect(_play_confirm)
	button.pressed.connect(callback)
	button.mouse_entered.connect(button.grab_focus)
	button.focus_entered.connect(_on_button_focus.bind(button, true))
	button.focus_exited.connect(_on_button_focus.bind(button, false))

	menu_box.add_child(button)
	buttons.append(button)
	return button


func _on_button_focus(button: Button, focused: bool) -> void:
	var base: String = button_texts[button]
	button.text = ("> " + base + " <") if focused else base
	if focused and not busy:
		GameSettings.play_ui(GameSettings.UI_HOVER)


func _play_confirm() -> void:
	GameSettings.play_ui(GameSettings.UI_CONFIRM)


# ---------------------------------------------------------------------------
# Credits
# ---------------------------------------------------------------------------

func _build_credits() -> void:
	credits_panel = Control.new()
	credits_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	credits_panel.visible = false
	credits_panel.modulate.a = 0.0
	ui_root.add_child(credits_panel)

	# Dim everything behind and block clicks to the menu.
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.0, 0.05, 0.82)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	credits_panel.add_child(dim)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -300
	panel.offset_right = 300
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var panel_style := _make_style(Color(COLOR_STONE.r, COLOR_STONE.g, COLOR_STONE.b, 0.95), COLOR_GOLD_DIM, 3)
	panel_style.content_margin_left = 40
	panel_style.content_margin_right = 40
	panel_style.content_margin_top = 34
	panel_style.content_margin_bottom = 34
	panel_style.shadow_size = 24
	panel.add_theme_stylebox_override("panel", panel_style)
	credits_panel.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	panel.add_child(box)

	var heading := Label.new()
	heading.text = "CREDITS"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 48)
	heading.add_theme_color_override("font_color", COLOR_GOLD)
	heading.add_theme_color_override("font_outline_color", Color(0.18, 0.02, 0.04))
	heading.add_theme_constant_override("outline_size", 10)
	box.add_child(heading)

	var divider := HBoxContainer.new()
	divider.alignment = BoxContainer.ALIGNMENT_CENTER
	divider.add_theme_constant_override("separation", 12)
	box.add_child(divider)
	divider.add_child(_make_line(140.0))
	divider.add_child(_make_diamond(12.0))
	divider.add_child(_make_line(140.0))

	for person in CREDITS_NAMES:
		var name_label := Label.new()
		name_label.text = person
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.add_theme_font_size_override("font_size", 30)
		name_label.add_theme_color_override("font_color", Color(0.96, 0.9, 0.78))
		name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		name_label.add_theme_constant_override("outline_size", 4)
		box.add_child(name_label)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 8)
	box.add_child(spacer)

	credits_back = Button.new()
	credits_back.text = "BACK"
	credits_back.custom_minimum_size = Vector2(220, 52)
	credits_back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	credits_back.add_theme_font_size_override("font_size", 24)
	credits_back.add_theme_color_override("font_color", COLOR_GOLD_DIM)
	credits_back.add_theme_color_override("font_hover_color", Color(1.0, 0.93, 0.7))
	credits_back.add_theme_color_override("font_focus_color", Color(1.0, 0.93, 0.7))
	var back_normal := _make_style(Color(COLOR_STONE.r, COLOR_STONE.g, COLOR_STONE.b, 0.9), Color(0.45, 0.36, 0.2), 2)
	var back_hover := _make_style(Color(COLOR_CRIMSON.r, COLOR_CRIMSON.g, COLOR_CRIMSON.b, 0.95), COLOR_GOLD, 2)
	credits_back.add_theme_stylebox_override("normal", back_normal)
	credits_back.add_theme_stylebox_override("hover", back_hover)
	credits_back.add_theme_stylebox_override("focus", back_hover)
	credits_back.add_theme_stylebox_override("pressed", back_hover)
	credits_back.pressed.connect(_close_credits)
	credits_back.mouse_entered.connect(credits_back.grab_focus)
	box.add_child(credits_back)


func _on_credits_pressed() -> void:
	if busy:
		return
	credits_panel.visible = true
	credits_back.grab_focus()
	menu_box.visible = false
	hint_label.visible = false

	var t := create_tween()
	t.tween_property(credits_panel, "modulate:a", 1.0, 0.3)


func _close_credits() -> void:
	if not credits_panel.visible:
		return
	var t := create_tween()
	t.tween_property(credits_panel, "modulate:a", 0.0, 0.2)
	await t.finished

	credits_panel.visible = false
	menu_box.visible = true
	hint_label.visible = true
	# Put the focus back on the Credits button.
	credits_button.grab_focus()


# ---------------------------------------------------------------------------
# Settings
# ---------------------------------------------------------------------------

func _make_knob(color: Color, radius: int) -> ImageTexture:
	# A round slider handle with a dark rim, drawn once in code.
	var size_px := radius * 2 + 2
	var img := Image.create(size_px, size_px, false, Image.FORMAT_RGBA8)
	var centre := Vector2(size_px, size_px) * 0.5 - Vector2(0.5, 0.5)
	for y in range(size_px):
		for x in range(size_px):
			var d := Vector2(x, y).distance_to(centre)
			var edge := clampf(float(radius) - d + 0.5, 0.0, 1.0)
			if edge <= 0.0:
				continue
			var rim := clampf(d - float(radius - 3), 0.0, 1.0)
			var c := color.lerp(Color(0.18, 0.02, 0.04), rim)
			c.a = edge
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


func _style_slider(slider: HSlider) -> void:
	var track := _make_style(Color(0.16, 0.13, 0.1, 0.95), Color(0.3, 0.24, 0.14), 1)
	track.shadow_size = 0
	track.set_corner_radius_all(5)
	track.content_margin_top = 5
	track.content_margin_bottom = 5

	var fill := _make_style(COLOR_GOLD_DIM, COLOR_GOLD_DIM, 0)
	fill.shadow_size = 0
	fill.set_corner_radius_all(5)
	fill.content_margin_top = 5
	fill.content_margin_bottom = 5

	var fill_hi := fill.duplicate() as StyleBoxFlat
	fill_hi.bg_color = COLOR_GOLD

	slider.add_theme_stylebox_override("slider", track)
	slider.add_theme_stylebox_override("grabber_area", fill)
	slider.add_theme_stylebox_override("grabber_area_highlight", fill_hi)
	var knob := _make_knob(COLOR_GOLD_DIM, 12)
	var knob_hi := _make_knob(Color(1.0, 0.93, 0.7), 14)
	slider.add_theme_icon_override("grabber", knob)
	slider.add_theme_icon_override("grabber_disabled", knob)
	slider.add_theme_icon_override("grabber_highlight", knob_hi)


func _style_small_button(button: Button, font_size: int) -> void:
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", COLOR_GOLD_DIM)
	button.add_theme_color_override("font_hover_color", Color(1.0, 0.93, 0.7))
	button.add_theme_color_override("font_focus_color", Color(1.0, 0.93, 0.7))
	button.add_theme_color_override("font_pressed_color", Color.WHITE)
	button.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
	var normal := _make_style(Color(COLOR_STONE.r, COLOR_STONE.g, COLOR_STONE.b, 0.9), Color(0.45, 0.36, 0.2), 2)
	var hover := _make_style(Color(COLOR_CRIMSON.r, COLOR_CRIMSON.g, COLOR_CRIMSON.b, 0.95), COLOR_GOLD, 2)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("focus", hover)
	button.add_theme_stylebox_override("pressed", hover)
	button.add_theme_stylebox_override("hover_pressed", hover)
	button.mouse_entered.connect(button.grab_focus)


func _make_section_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 20)
	label.add_theme_color_override("font_color", COLOR_GOLD_DIM)
	label.add_theme_color_override("font_outline_color", Color(0.1, 0.0, 0.02))
	label.add_theme_constant_override("outline_size", 4)
	return label


func _make_row_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(150, 0)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.add_theme_font_size_override("font_size", 26)
	label.add_theme_color_override("font_color", Color(0.96, 0.9, 0.78))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	label.add_theme_constant_override("outline_size", 4)
	return label


func _add_slider_row(parent: Control, text: String, callback: Callable) -> HSlider:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	parent.add_child(row)

	row.add_child(_make_row_label(text))

	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size = Vector2(0, 32)
	slider.focus_mode = Control.FOCUS_ALL
	_style_slider(slider)
	row.add_child(slider)

	var value_label := Label.new()
	value_label.custom_minimum_size = Vector2(64, 0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	value_label.add_theme_font_size_override("font_size", 24)
	value_label.add_theme_color_override("font_color", COLOR_GOLD)
	row.add_child(value_label)
	slider.set_meta("value_label", value_label)

	slider.value_changed.connect(func(v: float) -> void:
		value_label.text = "%d%%" % roundi(v * 100.0)
		callback.call(v)
	)
	slider.mouse_entered.connect(slider.grab_focus)
	return slider


func _build_settings() -> void:
	settings_panel = Control.new()
	settings_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	settings_panel.visible = false
	settings_panel.modulate.a = 0.0
	ui_root.add_child(settings_panel)

	# Dim everything behind and block clicks to the menu.
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.0, 0.05, 0.82)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	settings_panel.add_child(dim)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -340
	panel.offset_right = 340
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var panel_style := _make_style(Color(COLOR_STONE.r, COLOR_STONE.g, COLOR_STONE.b, 0.95), COLOR_GOLD_DIM, 3)
	panel_style.content_margin_left = 44
	panel_style.content_margin_right = 44
	panel_style.content_margin_top = 28
	panel_style.content_margin_bottom = 28
	panel_style.shadow_size = 24
	panel.add_theme_stylebox_override("panel", panel_style)
	settings_panel.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)

	var heading := Label.new()
	heading.text = "SETTINGS"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 48)
	heading.add_theme_color_override("font_color", COLOR_GOLD)
	heading.add_theme_color_override("font_outline_color", Color(0.18, 0.02, 0.04))
	heading.add_theme_constant_override("outline_size", 10)
	box.add_child(heading)

	var divider := HBoxContainer.new()
	divider.alignment = BoxContainer.ALIGNMENT_CENTER
	divider.add_theme_constant_override("separation", 12)
	box.add_child(divider)
	divider.add_child(_make_line(160.0))
	divider.add_child(_make_diamond(12.0))
	divider.add_child(_make_line(160.0))

	box.add_child(_make_section_label("AUDIO"))
	master_slider = _add_slider_row(box, "Master", GameSettings.set_master_volume)
	music_slider = _add_slider_row(box, "Music", GameSettings.set_music_volume)
	sfx_slider = _add_slider_row(box, "Effects", _on_sfx_volume_changed)

	box.add_child(_make_section_label("DISPLAY"))
	var display_row := HBoxContainer.new()
	display_row.add_theme_constant_override("separation", 16)
	box.add_child(display_row)
	display_row.add_child(_make_row_label("Fullscreen"))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	display_row.add_child(spacer)
	fullscreen_button = Button.new()
	fullscreen_button.toggle_mode = true
	fullscreen_button.custom_minimum_size = Vector2(140, 48)
	_style_small_button(fullscreen_button, 24)
	fullscreen_button.toggled.connect(_on_fullscreen_toggled)
	fullscreen_button.pressed.connect(_play_confirm)
	display_row.add_child(fullscreen_button)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	box.add_child(gap)

	var buttons_row := HBoxContainer.new()
	buttons_row.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons_row.add_theme_constant_override("separation", 20)
	box.add_child(buttons_row)

	var reset_button := Button.new()
	reset_button.text = "DEFAULTS"
	reset_button.custom_minimum_size = Vector2(220, 52)
	_style_small_button(reset_button, 22)
	reset_button.pressed.connect(_play_confirm)
	reset_button.pressed.connect(_on_settings_reset)
	buttons_row.add_child(reset_button)

	settings_back = Button.new()
	settings_back.text = "BACK"
	settings_back.custom_minimum_size = Vector2(220, 52)
	_style_small_button(settings_back, 22)
	settings_back.pressed.connect(_play_confirm)
	settings_back.pressed.connect(_close_settings)
	buttons_row.add_child(settings_back)

	var hint := Label.new()
	hint.text = "Left / Right to adjust     Esc to go back"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 14)
	hint.add_theme_color_override("font_color", Color(0.7, 0.62, 0.5, 0.7))
	box.add_child(hint)


func _refresh_settings_ui() -> void:
	# Pushes the current values into the controls without firing their signals.
	_set_slider(master_slider, GameSettings.master_volume)
	_set_slider(music_slider, GameSettings.music_volume)
	_set_slider(sfx_slider, GameSettings.sfx_volume)
	fullscreen_button.set_pressed_no_signal(GameSettings.fullscreen)
	fullscreen_button.text = "ON" if GameSettings.fullscreen else "OFF"


func _set_slider(slider: HSlider, value: float) -> void:
	slider.set_value_no_signal(value)
	var value_label: Label = slider.get_meta("value_label")
	value_label.text = "%d%%" % roundi(value * 100.0)


func _on_sfx_volume_changed(value: float) -> void:
	GameSettings.set_sfx_volume(value)
	GameSettings.play_ui(GameSettings.UI_CONFIRM)  # So the new level can be heard.


func _on_fullscreen_toggled(pressed: bool) -> void:
	GameSettings.set_fullscreen(pressed)
	fullscreen_button.text = "ON" if pressed else "OFF"


func _on_settings_reset() -> void:
	GameSettings.reset_to_defaults()
	_refresh_settings_ui()


func _on_settings_pressed() -> void:
	if busy:
		return
	_refresh_settings_ui()
	settings_panel.visible = true
	master_slider.grab_focus()
	menu_box.visible = false
	hint_label.visible = false

	var t := create_tween()
	t.tween_property(settings_panel, "modulate:a", 1.0, 0.3)


func _close_settings() -> void:
	if not settings_panel.visible:
		return
	GameSettings.save_settings()

	var t := create_tween()
	t.tween_property(settings_panel, "modulate:a", 0.0, 0.2)
	await t.finished

	settings_panel.visible = false
	menu_box.visible = true
	hint_label.visible = true
	settings_button.grab_focus()


# ---------------------------------------------------------------------------
# New-game confirmation
# ---------------------------------------------------------------------------

func _build_confirm() -> void:
	new_game_panel = Control.new()
	new_game_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	new_game_panel.visible = false
	new_game_panel.modulate.a = 0.0
	ui_root.add_child(new_game_panel)

	# Dim everything behind and block clicks to the menu.
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.0, 0.05, 0.82)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	new_game_panel.add_child(dim)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -330
	panel.offset_right = 330
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var panel_style := _make_style(Color(COLOR_STONE.r, COLOR_STONE.g, COLOR_STONE.b, 0.96), COLOR_GOLD_DIM, 3)
	panel_style.content_margin_left = 44
	panel_style.content_margin_right = 44
	panel_style.content_margin_top = 30
	panel_style.content_margin_bottom = 30
	panel_style.shadow_size = 24
	panel.add_theme_stylebox_override("panel", panel_style)
	new_game_panel.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	panel.add_child(box)

	var heading := Label.new()
	heading.text = "NEW GAME"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 44)
	heading.add_theme_color_override("font_color", COLOR_GOLD)
	heading.add_theme_color_override("font_outline_color", Color(0.18, 0.02, 0.04))
	heading.add_theme_constant_override("outline_size", 10)
	box.add_child(heading)

	var divider := HBoxContainer.new()
	divider.alignment = BoxContainer.ALIGNMENT_CENTER
	divider.add_theme_constant_override("separation", 12)
	box.add_child(divider)
	divider.add_child(_make_line(150.0))
	divider.add_child(_make_diamond(12.0))
	divider.add_child(_make_line(150.0))

	var warning := Label.new()
	warning.text = "A saved adventure already exists.\n\nStarting a new game will erase your current progress and cannot be undone."
	warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	warning.custom_minimum_size = Vector2(520, 0)
	warning.add_theme_font_size_override("font_size", 22)
	warning.add_theme_color_override("font_color", Color(0.96, 0.9, 0.78))
	warning.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	warning.add_theme_constant_override("outline_size", 4)
	box.add_child(warning)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	box.add_child(gap)

	var buttons_row := HBoxContainer.new()
	buttons_row.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons_row.add_theme_constant_override("separation", 20)
	box.add_child(buttons_row)

	confirm_start_button = Button.new()
	confirm_start_button.text = "START NEW GAME"
	confirm_start_button.custom_minimum_size = Vector2(240, 52)
	_style_small_button(confirm_start_button, 22)
	confirm_start_button.add_theme_color_override("font_color", Color(1.0, 0.7, 0.6))
	confirm_start_button.pressed.connect(_play_confirm)
	confirm_start_button.pressed.connect(_confirm_start)
	buttons_row.add_child(confirm_start_button)

	confirm_cancel_button = Button.new()
	confirm_cancel_button.text = "CANCEL"
	confirm_cancel_button.custom_minimum_size = Vector2(240, 52)
	_style_small_button(confirm_cancel_button, 22)
	confirm_cancel_button.pressed.connect(_play_confirm)
	confirm_cancel_button.pressed.connect(_close_confirm)
	buttons_row.add_child(confirm_cancel_button)


func _open_confirm() -> void:
	if busy or new_game_panel.visible:
		return
	new_game_panel.visible = true
	menu_box.visible = false
	hint_label.visible = false
	# Focus the safe action, so a stray Enter cancels instead of erasing.
	confirm_cancel_button.grab_focus()

	var t := create_tween()
	t.tween_property(new_game_panel, "modulate:a", 1.0, 0.3)


func _close_confirm() -> void:
	if not new_game_panel.visible:
		return
	var t := create_tween()
	t.tween_property(new_game_panel, "modulate:a", 0.0, 0.2)
	await t.finished

	new_game_panel.visible = false
	menu_box.visible = true
	hint_label.visible = true
	start_button.grab_focus()


func _confirm_start() -> void:
	if busy:
		return
	new_game_panel.visible = false
	_begin_new_game()


# ---------------------------------------------------------------------------
# Intro and transitions
# ---------------------------------------------------------------------------

func _build_fade() -> void:
	var fade_layer := CanvasLayer.new()
	fade_layer.layer = 100
	add_child(fade_layer)

	fade_rect = ColorRect.new()
	fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade_rect.color = Color(0, 0, 0, 1)
	fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade_layer.add_child(fade_rect)


func _intro() -> void:
	busy = true

	# Reveal in order: background, then title, then the buttons.
	title_label.modulate.a = 0.0
	menu_box.modulate.a = 0.0
	hint_label.modulate.a = 0.0

	var fade := create_tween()
	fade.tween_property(fade_rect, "color", Color(0, 0, 0, 0), 1.6)
	await fade.finished

	var title_tween := create_tween()
	title_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	title_tween.tween_property(title_label, "modulate:a", 1.0, 1.2)
	await get_tree().create_timer(0.7).timeout

	var menu_tween := create_tween().set_parallel(true)
	menu_tween.tween_property(menu_box, "modulate:a", 1.0, 0.8)
	menu_tween.tween_property(hint_label, "modulate:a", 1.0, 0.8)
	await menu_tween.finished

	busy = false


func _on_start_pressed() -> void:
	if busy:
		return
	# A save exists: never wipe it on a single click. Ask first.
	if SaveManager.has_save():
		_open_confirm()
		return
	_begin_new_game()


func _begin_new_game() -> void:
	if busy:
		return
	busy = true
	SaveManager.start_new_game()
	GameSettings.save_settings()
	GameSettings.stop_music(1.0)

	var t := create_tween()
	t.tween_property(fade_rect, "color", Color(0, 0, 0, 1), 1.0)
	await t.finished

	get_tree().change_scene_to_file(START_SCENE)


func _on_continue_pressed() -> void:
	if busy or not SaveManager.has_save():
		return
	busy = true
	GameSettings.save_settings()
	GameSettings.stop_music(1.0)
	var t := create_tween()
	t.tween_property(fade_rect, "color", Color(0, 0, 0, 1), 1.0)
	await t.finished
	SaveManager.continue_game()


func _on_quit_pressed() -> void:
	if busy:
		return
	busy = true
	GameSettings.save_settings()

	var t := create_tween()
	t.tween_property(fade_rect, "color", Color(0, 0, 0, 1), 0.6)
	await t.finished

	get_tree().quit()
