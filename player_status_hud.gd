
extends CanvasLayer

var player_level: int = 1

var current_hp: float = 100.0
var max_hp: float = 100.0
var current_mana: float = 100.0
var max_mana: float = 100.0
var current_shield: float = 100.0
var max_shield: float = 100.0

# The HUD is an autoload, so it is gated here: it only shows in real gameplay scenes
# (never in the main menu, cinematics or the awakening ritual).
const GAMEPLAY_SCENES := ["res://scenes/forest.tscn", "res://scenes/village.tscn"]
var manual_hidden := false # set by hide_hud()/show_hud() (dialogue boxes etc.)


func _process(_delta: float) -> void:
	var scene := get_tree().current_scene
	# The awakening hall counts as gameplay once the prince walks around it freely (free_roam).
	var playing: bool = scene != null and (scene.scene_file_path in GAMEPLAY_SCENES or scene.get("free_roam") == true)
	# Forest combat has its own live status panel at the upper left. Suppress
	# this legacy lower-left panel there, even when inventory/shop UI restores it.
	var forest_combat_hud_active := scene != null and scene.scene_file_path == "res://scenes/forest.tscn"
	visible = playing and not manual_hidden and not forest_combat_hud_active

var level_label: Label
var hp_bar: ProgressBar
var mana_bar: ProgressBar
var shield_bar: ProgressBar
var hp_value: Label
var mana_value: Label
var shield_value: Label

const FONT = preload("res://assets/Fonts/Cinzel-VariableFont_wght.ttf")

# GOLD THEME
const STEEL := Color("#49351F")
const DARK_STEEL := Color("#21180F")
const SILVER := Color("#C69A50")
const BRIGHT_SILVER := Color("#F2D38A")
const MUTED_SILVER := Color("#92703C")

const GOLD := Color("#D6A84B")
const DARK_GOLD := Color("#76501F")
const GOLD_BACKGROUND := Color("#302313")
const LIGHT_GOLD := Color("#F2D38A")

# Keep original resource bar colors
const HP_COLOR := Color("#A93636")
const MP_COLOR := Color("#426D9D")
const SHIELD_COLOR := Color("#AAB7BC")


func _ready() -> void:
	layer = 25
	visible = false
	add_to_group("player_status_hud")
	# Keep this autoload as the shared source of player stats, but do not create
	# the legacy lower-left status panel. The forest has its own combat HUD.
	update_hud()


func _build_hud() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Outer gold-themed frame
	var outer := PanelContainer.new()
	outer.custom_minimum_size = Vector2(390, 112)
	outer.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	outer.position = Vector2(20, -132)
	outer.add_theme_stylebox_override(
		"panel", _make_style(DARK_STEEL, GOLD, 7, 2)
	)
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(outer)

	var main_column := VBoxContainer.new()
	main_column.add_theme_constant_override("separation", 3)
	main_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_child(main_column)

	# Decorative header
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 5)
	main_column.add_child(header)

	var ornament := Label.new()
	ornament.text = "◆"
	ornament.add_theme_font_size_override("font_size", 9)
	ornament.add_theme_color_override("font_color", GOLD)
	header.add_child(ornament)

	var header_text := Label.new()
	header_text.text = "HEAVY KNIGHT"
	header_text.add_theme_font_override("font", FONT)
	header_text.add_theme_font_size_override("font_size", 9)
	header_text.add_theme_color_override("font_color", LIGHT_GOLD)
	header_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(header_text)

	var header_right := Label.new()
	header_right.text = "◆ STATUS ◆"
	header_right.add_theme_font_override("font", FONT)
	header_right.add_theme_font_size_override("font_size", 8)
	header_right.add_theme_color_override("font_color", GOLD)
	header.add_child(header_right)

	var separator := ColorRect.new()
	separator.color = DARK_GOLD
	separator.custom_minimum_size = Vector2(0, 1)
	main_column.add_child(separator)

	var main_layout := HBoxContainer.new()
	main_layout.add_theme_constant_override("separation", 8)
	main_column.add_child(main_layout)

	# Gold level badge
	var level_outer := PanelContainer.new()
	level_outer.custom_minimum_size = Vector2(72, 72)
	level_outer.add_theme_stylebox_override(
		"panel", _make_style(DARK_GOLD, GOLD, 50, 2)
	)
	main_layout.add_child(level_outer)

	var level_inner := PanelContainer.new()
	level_inner.add_theme_stylebox_override(
		"panel", _make_style(GOLD_BACKGROUND, DARK_GOLD, 50, 1)
	)
	level_outer.add_child(level_inner)

	var level_center := CenterContainer.new()
	level_inner.add_child(level_center)

	var level_column := VBoxContainer.new()
	level_column.alignment = BoxContainer.ALIGNMENT_CENTER
	level_column.add_theme_constant_override("separation", 0)
	level_center.add_child(level_column)

	var emblem := Label.new()
	emblem.text = "⚔"
	emblem.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	emblem.add_theme_font_size_override("font_size", 14)
	emblem.add_theme_color_override("font_color", LIGHT_GOLD)
	level_column.add_child(emblem)

	var level_title := Label.new()
	level_title.text = "LVL."
	level_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	level_title.add_theme_font_override("font", FONT)
	level_title.add_theme_font_size_override("font_size", 8)
	level_title.add_theme_color_override("font_color", GOLD)
	level_column.add_child(level_title)

	level_label = Label.new()
	level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	level_label.add_theme_font_override("font", FONT)
	level_label.add_theme_font_size_override("font_size", 21)
	level_label.add_theme_color_override("font_color", LIGHT_GOLD)
	level_column.add_child(level_label)

	# Gold-themed HP, MP, and Shield panel
	var status_panel := PanelContainer.new()
	status_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_panel.custom_minimum_size = Vector2(270, 76)
	status_panel.add_theme_stylebox_override(
		"panel", _make_style(STEEL, GOLD, 4, 1)
	)
	main_layout.add_child(status_panel)

	var status_rows := VBoxContainer.new()
	status_rows.add_theme_constant_override("separation", 4)
	status_panel.add_child(status_rows)

	hp_bar = _create_status_row(status_rows, "HP", HP_COLOR)
	hp_value = _last_value_label

	mana_bar = _create_status_row(status_rows, "MP", MP_COLOR)
	mana_value = _last_value_label

	shield_bar = _create_status_row(status_rows, "SH", SHIELD_COLOR)
	shield_value = _last_value_label


var _last_value_label: Label


func _create_status_row(
	parent: VBoxContainer,
	title: String,
	bar_color: Color
) -> ProgressBar:

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	parent.add_child(row)

	var name_label := Label.new()
	name_label.text = title
	name_label.custom_minimum_size = Vector2(29, 0)
	name_label.add_theme_font_override("font", FONT)
	name_label.add_theme_font_size_override("font_size", 9)
	name_label.add_theme_color_override("font_color", LIGHT_GOLD)
	row.add_child(name_label)

	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(100, 11)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.show_percentage = false

	bar.add_theme_stylebox_override(
		"background",
		_make_style(DARK_STEEL, DARK_GOLD, 3, 1)
	)
	bar.add_theme_stylebox_override(
		"fill",
		_make_style(bar_color, bar_color.lightened(0.25), 3, 1)
	)
	row.add_child(bar)

	var value := Label.new()
	value.text = "100 / 100"
	value.custom_minimum_size = Vector2(55, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.add_theme_font_override("font", FONT)
	value.add_theme_font_size_override("font_size", 8)
	value.add_theme_color_override("font_color", LIGHT_GOLD)
	row.add_child(value)

	_last_value_label = value
	return bar


func _make_style(
	background_color: Color,
	border_color: Color,
	radius: int,
	border_width: int
) -> StyleBoxFlat:

	var style := StyleBoxFlat.new()
	style.bg_color = background_color
	style.border_color = border_color
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.shadow_color = Color(0, 0, 0, 0.5)
	style.shadow_size = 3
	style.content_margin_left = 7
	style.content_margin_right = 7
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	return style


func update_hud() -> void:
	if not is_instance_valid(level_label):
		return

	level_label.text = str(player_level)

	hp_bar.max_value = max_hp
	hp_bar.value = current_hp
	hp_value.text = "%d / %d" % [roundi(current_hp), roundi(max_hp)]

	mana_bar.max_value = max_mana
	mana_bar.value = current_mana
	mana_value.text = "%d / %d" % [roundi(current_mana), roundi(max_mana)]

	shield_bar.max_value = max_shield
	shield_bar.value = current_shield
	shield_value.text = "%d / %d" % [roundi(current_shield), roundi(max_shield)]


func hide_hud() -> void:
	manual_hidden = true


func show_hud() -> void:
	manual_hidden = false


func set_player_level(value: int) -> void:
	player_level = maxi(1, value)
	update_hud()


func set_hp(current: float, maximum: float) -> void:
	max_hp = maxf(1.0, maximum)
	current_hp = clampf(current, 0.0, max_hp)
	update_hud()


func set_mana(current: float, maximum: float) -> void:
	max_mana = maxf(1.0, maximum)
	current_mana = clampf(current, 0.0, max_mana)
	update_hud()


func set_shield(current: float, maximum: float) -> void:
	max_shield = maxf(1.0, maximum)
	current_shield = clampf(current, 0.0, max_shield)
	update_hud()
