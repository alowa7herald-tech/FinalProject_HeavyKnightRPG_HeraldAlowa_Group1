
extends CanvasLayer

# -------------------------------------------------
# PLAYER STATUS
# -------------------------------------------------

var player_level: int = 1

var current_hp: float = 100.0
var max_hp: float = 100.0

var current_mana: float = 100.0
var max_mana: float = 100.0

var current_shield: float = 100.0
var max_shield: float = 100.0

const BASE_SHIELD: float = 100.0

# -------------------------------------------------
# COMBAT STATS
# -------------------------------------------------

var player_attack: int = 10
var player_defense: int = 0

# -------------------------------------------------
# MENU VISIBILITY
# -------------------------------------------------

var open_menus: Dictionary = {}


func set_menu_open(menu_name: String, is_open: bool) -> void:
	var menu_key := menu_name.strip_edges().to_lower()

	if menu_key.is_empty():
		return

	if is_open:
		open_menus[menu_key] = true
	else:
		open_menus.erase(menu_key)

	visible = open_menus.is_empty()

	print("Open menus: ", open_menus.keys())
	print("Player HUD visible: ", visible)


# -------------------------------------------------
# UI REFERENCES
# -------------------------------------------------

var level_label: Label

var hp_bar: ProgressBar
var mana_bar: ProgressBar
var shield_bar: ProgressBar

var hp_value: Label
var mana_value: Label
var shield_value: Label

var attack_label: Label
var defense_label: Label

var _last_value_label: Label

const GOLD := Color("#c6a45c")
const DARK := Color("#171714")
const PANEL := Color("#25231e")


func _ready() -> void:
	layer = 25
	visible = true
	_build_hud()
	update_hud()


# -------------------------------------------------
# BUILD HUD
# -------------------------------------------------

func _build_hud() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var layout := HBoxContainer.new()
	layout.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	layout.position = Vector2(28, -125)
	layout.add_theme_constant_override("separation", 12)
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(layout)

	var level_panel := PanelContainer.new()
	level_panel.custom_minimum_size = Vector2(100, 100)
	level_panel.add_theme_stylebox_override(
		"panel",
		_make_panel_style(DARK, GOLD, 50)
	)
	layout.add_child(level_panel)

	var level_center := CenterContainer.new()
	level_panel.add_child(level_center)

	level_label = Label.new()
	level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	level_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	level_label.add_theme_font_size_override("font_size", 30)
	level_label.add_theme_color_override("font_color", GOLD)
	level_center.add_child(level_label)

	var status_panel := PanelContainer.new()
	status_panel.custom_minimum_size = Vector2(300, 125)
	status_panel.add_theme_stylebox_override(
		"panel",
		_make_panel_style(PANEL, GOLD, 10)
	)
	layout.add_child(status_panel)

	var status_rows := VBoxContainer.new()
	status_rows.add_theme_constant_override("separation", 7)
	status_panel.add_child(status_rows)

	hp_bar = _create_status_row(status_rows, "HP", Color("#bd4545"))
	hp_value = _last_value_label

	mana_bar = _create_status_row(status_rows, "MP", Color("#477fc0"))
	mana_value = _last_value_label

	shield_bar = _create_status_row(status_rows, "SH", Color("#b4aa91"))
	shield_value = _last_value_label

	var combat_row := HBoxContainer.new()
	combat_row.add_theme_constant_override("separation", 25)
	status_rows.add_child(combat_row)

	attack_label = Label.new()
	attack_label.add_theme_font_size_override("font_size", 13)
	attack_label.add_theme_color_override("font_color", GOLD)
	combat_row.add_child(attack_label)

	defense_label = Label.new()
	defense_label.add_theme_font_size_override("font_size", 13)
	defense_label.add_theme_color_override("font_color", GOLD)
	combat_row.add_child(defense_label)


# -------------------------------------------------
# CREATE STATUS ROW
# -------------------------------------------------

func _create_status_row(
	parent: VBoxContainer,
	title: String,
	bar_color: Color
) -> ProgressBar:

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 7)
	parent.add_child(row)

	var name_label := Label.new()
	name_label.text = title
	name_label.custom_minimum_size = Vector2(28, 0)
	name_label.add_theme_font_size_override("font_size", 13)
	name_label.add_theme_color_override("font_color", GOLD)
	row.add_child(name_label)

	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(135, 15)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.show_percentage = false

	bar.add_theme_stylebox_override(
		"background",
		_make_panel_style(DARK, Color("#514a3c"), 3)
	)

	bar.add_theme_stylebox_override(
		"fill",
		_make_panel_style(bar_color, bar_color, 3)
	)

	row.add_child(bar)

	var value := Label.new()
	value.text = "100 / 100"
	value.custom_minimum_size = Vector2(65, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.add_theme_font_size_override("font_size", 11)
	value.add_theme_color_override("font_color", Color("#e6dfce"))
	row.add_child(value)

	_last_value_label = value

	return bar


# -------------------------------------------------
# PANEL STYLE
# -------------------------------------------------

func _make_panel_style(
	background_color: Color,
	border_color: Color,
	corner_radius: int
) -> StyleBoxFlat:

	var style := StyleBoxFlat.new()
	style.bg_color = background_color
	style.border_color = border_color

	style.set_border_width_all(2)
	style.set_corner_radius_all(corner_radius)

	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 7
	style.content_margin_bottom = 7

	return style


# -------------------------------------------------
# UPDATE DISPLAY
# -------------------------------------------------

func update_hud() -> void:
	if not is_instance_valid(level_label):
		return

	level_label.text = str(player_level)

	hp_bar.max_value = max_hp
	hp_bar.value = current_hp
	hp_value.text = "%d / %d" % [
		roundi(current_hp),
		roundi(max_hp)
	]

	mana_bar.max_value = max_mana
	mana_bar.value = current_mana
	mana_value.text = "%d / %d" % [
		roundi(current_mana),
		roundi(max_mana)
	]

	shield_bar.max_value = max_shield
	shield_bar.value = current_shield
	shield_value.text = "%d / %d" % [
		roundi(current_shield),
		roundi(max_shield)
	]

	attack_label.text = "ATK: %d" % player_attack
	defense_label.text = "DEF: %d" % player_defense


# -------------------------------------------------
# UPDATE COMBAT STATS
# -------------------------------------------------

func set_combat_stats(
	attack_value: int,
	defense_value: int
) -> void:

	player_attack = attack_value
	player_defense = defense_value
	update_hud()


# -------------------------------------------------
# SHIELD EQUIPMENT BONUS
# -------------------------------------------------

func set_shield_equipment_bonus(bonus: float) -> void:
	var new_max_shield := BASE_SHIELD + bonus
	var increase := new_max_shield - max_shield

	if increase > 0.0:
		current_shield += increase

	max_shield = new_max_shield
	current_shield = clampf(current_shield, 0.0, max_shield)

	update_hud()


# -------------------------------------------------
# PLAYER LEVEL
# -------------------------------------------------

func set_player_level(value: int) -> void:
	player_level = maxi(1, value)
	update_hud()


# -------------------------------------------------
# PLAYER HP
# -------------------------------------------------

func set_hp(current: float, maximum: float) -> void:
	max_hp = maxf(1.0, maximum)
	current_hp = clampf(current, 0.0, max_hp)
	update_hud()


# -------------------------------------------------
# PLAYER MANA
# -------------------------------------------------

func set_mana(current: float, maximum: float) -> void:
	max_mana = maxf(1.0, maximum)
	current_mana = clampf(current, 0.0, max_mana)
	update_hud()


# -------------------------------------------------
# PLAYER SHIELD
# -------------------------------------------------

func set_shield(current: float, maximum: float) -> void:
	max_shield = maxf(1.0, maximum)
	current_shield = clampf(current, 0.0, max_shield)
	update_hud()
