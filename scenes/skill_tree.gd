
extends CanvasLayer

signal panel_opened
signal panel_closed

const FONT: Font = preload("res://assets/Fonts/Cinzel-VariableFont_wght.ttf")

const GOLD := Color(0.18, 0.78, 1.0)
const LIGHT_GOLD := Color(0.75, 0.94, 1.0)
const DARK_STEEL := Color(0.015, 0.045, 0.085, 0.96)
const PANEL_COLOR := Color(0.04, 0.09, 0.16, 0.92)
const MUTED := Color(0.28, 0.50, 0.68)

const SKILLS := [
	{
		"id": &"rampart_reflection",
		"name": "Rampart",
		"kind": "PASSIVE",
		"key": "Automatic",
		"level": 1,
		"description": "Automatically activates when Defense alone reduces an incoming attack to zero. You take no damage and reflect damage equal to your Defense through the attacker's damage handler. Cooldown: 60 seconds."
	},
	{
		"id": &"heavy_swing",
		"name": "Heavy Swing",
		"kind": "ACTIVE",
		"key": "J / Left Click",
		"level": 1,
		"description": "A slow, wide melee swing that hits enemies in front of you."
	},
	{
		"id": &"guard",
		"name": "Guard",
		"kind": "ACTIVE",
		"key": "Shift / Right Click",
		"level": 1,
		"description": "Hold to reduce remaining damage by 75%. A correctly timed Guard within 0.22 seconds of activation completely prevents the hit and stuns the attacker."
	},
	{
		"id": &"shield_bash",
		"name": "Shield Bash",
		"kind": "ACTIVE",
		"key": "F",
		"level": 1,
		"description": "Dash forward, dealing damage and stunning enemies hit. Interrupts an enemy wind-up. Cooldown: 4 seconds."
	},
	{
		"id": &"ground_slam",
		"name": "Ground Slam",
		"kind": "ACTIVE",
		"key": "G",
		"level": 2,
		"description": "After a short wind-up, deal heavy area damage and stun nearby enemies. Cooldown: 8 seconds. Unlocks at Level 2."
	}
]

var root: Control
var level_label: Label
var skills_container: VBoxContainer

var detail_name: Label
var detail_key: Label
var detail_description: Label
var detail_level: Label
var detail_status: Label

var skill_rows: Array[Dictionary] = []
var selected_skill: Dictionary = {}

var player_level: int = 1
var is_open: bool = false


func _ready() -> void:
	add_to_group("skill_tree_ui")
	# Panel tier: above every HUD overlay, below the System modal (layer 60).
	layer = 46
	_build_interface()
	_refresh_skills()

	_select_skill(SKILLS[0])


func _input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return

	if not event.pressed or event.echo:
		return

	match event.keycode:
		KEY_K:
			_toggle_skill_tree()
			get_viewport().set_input_as_handled()

		KEY_ESCAPE:
			if is_open:
				_close_skill_tree()
				get_viewport().set_input_as_handled()



func _process(_delta: float) -> void:
	if is_open:
		_refresh_skills()


func _toggle_skill_tree() -> void:
	is_open = not is_open
	root.visible = is_open
	if is_open:
		panel_opened.emit()
	else:
		panel_closed.emit()

	if is_open:
		_refresh_skills()


## Public: used by the forest tutorial.
func open_panel() -> void:
	if not is_open:
		_toggle_skill_tree()


func _close_skill_tree() -> void:
	var was_open := is_open
	is_open = false
	root.visible = false
	if was_open:
		panel_closed.emit()


func _get_player_level() -> int:
	var combat := get_tree().get_first_node_in_group("knight_combat")
	if combat != null:
		return int(combat.get("level"))
	var hud: Node = get_parent().get_node_or_null("PlayerStatusHUD")

	if hud == null:
		hud = get_tree().get_first_node_in_group("player_status_hud")

	if hud != null:
		return int(hud.get("player_level"))

	return 1


func _build_interface() -> void:
	root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.visible = false
	add_child(root)

	var background := ColorRect.new()
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.color = Color(0, 0, 0, 0.78)
	root.add_child(background)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(950, 580)
	panel.add_theme_stylebox_override(
		"panel",
		_make_style(DARK_STEEL, GOLD, 8, 3)
	)
	center.add_child(panel)

	var main_column := VBoxContainer.new()
	main_column.add_theme_constant_override("separation", 12)
	panel.add_child(main_column)

	# Header
	var header := HBoxContainer.new()
	main_column.add_child(header)

	var title := Label.new()
	title.text = "SKILL TREE"
	title.add_theme_font_override("font", FONT)
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", LIGHT_GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var close_button := Button.new()
	close_button.text = "X"
	close_button.custom_minimum_size = Vector2(45, 38)
	close_button.pressed.connect(_close_skill_tree)
	header.add_child(close_button)

	# Player level
	level_label = Label.new()
	level_label.add_theme_font_override("font", FONT)
	level_label.add_theme_font_size_override("font_size", 17)
	level_label.add_theme_color_override("font_color", GOLD)
	main_column.add_child(level_label)

	var separator := ColorRect.new()
	separator.custom_minimum_size = Vector2(0, 2)
	separator.color = GOLD
	main_column.add_child(separator)

	# Skill list and details
	var content := HBoxContainer.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 14)
	main_column.add_child(content)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(490, 0)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(scroll)

	skills_container = VBoxContainer.new()
	skills_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skills_container.add_theme_constant_override("separation", 8)
	scroll.add_child(skills_container)

	for skill in SKILLS:
		_create_skill_row(skill)

	_build_detail_panel(content)


func _create_skill_row(skill: Dictionary) -> void:
	var row := Button.new()
	row.custom_minimum_size = Vector2(0, 85)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.add_theme_stylebox_override(
		"normal",
		_make_style(PANEL_COLOR, MUTED, 5, 1)
	)
	row.add_theme_stylebox_override(
		"hover",
		_make_style(Color(0.08, 0.19, 0.32, 0.96), GOLD, 5, 2)
	)
	row.add_theme_stylebox_override(
		"pressed",
		_make_style(Color(0.12, 0.28, 0.45, 0.98), LIGHT_GOLD, 5, 2)
	)

	skills_container.add_child(row)
	row.pressed.connect(_select_skill.bind(skill))

	var layout := HBoxContainer.new()
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_theme_constant_override("separation", 10)
	row.add_child(layout)

	var info := VBoxContainer.new()
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.add_child(info)

	var name_label := Label.new()
	name_label.text = skill["name"]
	name_label.add_theme_font_override("font", FONT)
	name_label.add_theme_font_size_override("font_size", 15)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(name_label)

	var requirement := Label.new()
	requirement.text = "%s | LEVEL %d" % [skill["kind"], skill["level"]]
	requirement.add_theme_font_size_override("font_size", 12)
	requirement.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(requirement)

	var key_label := Label.new()
	key_label.text = "[" + skill["key"] + "]"
	key_label.custom_minimum_size = Vector2(50, 0)
	key_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	key_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	key_label.add_theme_font_override("font", FONT)
	key_label.add_theme_font_size_override("font_size", 18)
	key_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(key_label)

	skill_rows.append({
		"skill": skill,
		"button": row,
		"name": name_label,
		"requirement": requirement,
		"key": key_label
	})


func _build_detail_panel(parent: Control) -> void:
	var details := PanelContainer.new()
	details.custom_minimum_size = Vector2(300, 0)
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details.add_theme_stylebox_override(
		"panel",
		_make_style(PANEL_COLOR, GOLD, 5, 2)
	)
	parent.add_child(details)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	details.add_child(column)

	var heading := Label.new()
	heading.text = "SKILL DETAILS"
	heading.add_theme_font_override("font", FONT)
	heading.add_theme_font_size_override("font_size", 20)
	heading.add_theme_color_override("font_color", GOLD)
	column.add_child(heading)

	detail_name = Label.new()
	detail_name.add_theme_font_override("font", FONT)
	detail_name.add_theme_font_size_override("font_size", 18)
	detail_name.add_theme_color_override("font_color", LIGHT_GOLD)
	detail_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(detail_name)

	detail_key = Label.new()
	detail_key.add_theme_font_override("font", FONT)
	detail_key.add_theme_color_override("font_color", GOLD)
	column.add_child(detail_key)

	var line := ColorRect.new()
	line.custom_minimum_size = Vector2(0, 2)
	line.color = GOLD
	column.add_child(line)

	detail_description = Label.new()
	detail_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_description.add_theme_color_override(
		"font_color", Color(0.84, 0.92, 0.98)
	)
	detail_description.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(detail_description)

	detail_level = Label.new()
	detail_level.add_theme_font_override("font", FONT)
	detail_level.add_theme_color_override("font_color", GOLD)
	column.add_child(detail_level)

	detail_status = Label.new()
	detail_status.add_theme_font_override("font", FONT)
	detail_status.add_theme_font_size_override("font_size", 17)
	column.add_child(detail_status)


func _select_skill(skill: Dictionary) -> void:
	selected_skill = skill
	_refresh_details()


func _refresh_details() -> void:
	if selected_skill.is_empty():
		return

	player_level = _get_player_level()

	detail_name.text = selected_skill["name"]
	detail_key.text = "Assigned Key: " + selected_skill["key"]
	detail_description.text = selected_skill["description"]
	detail_level.text = "Required Level: %d" % selected_skill["level"]

	if player_level >= int(selected_skill["level"]):
		detail_status.text = "STATUS: UNLOCKED"
		detail_status.add_theme_color_override(
			"font_color", LIGHT_GOLD
		)
	else:
		detail_status.text = "STATUS: LOCKED"
		detail_status.add_theme_color_override(
			"font_color", MUTED
		)


func _refresh_skills() -> void:
	player_level = _get_player_level()

	if not is_instance_valid(level_label):
		return

	level_label.text = "PLAYER LEVEL: %d" % player_level

	for entry in skill_rows:
		var skill: Dictionary = entry["skill"]
		var unlocked: bool = player_level >= int(skill["level"])

		if unlocked:
			entry["requirement"].text = "%s | UNLOCKED" % skill["kind"]
			entry["requirement"].add_theme_color_override(
				"font_color", LIGHT_GOLD
			)
			entry["name"].add_theme_color_override(
				"font_color", LIGHT_GOLD
			)
			entry["key"].add_theme_color_override(
				"font_color", GOLD
			)
		else:
			entry["requirement"].text = "%s | LOCKED - LEVEL %d" % [skill["kind"], skill["level"]]
			entry["requirement"].add_theme_color_override(
				"font_color", MUTED
			)
			entry["name"].add_theme_color_override(
				"font_color", MUTED
			)
			entry["key"].add_theme_color_override(
				"font_color", MUTED
			)

	_refresh_details()


func _make_style(
	background: Color,
	border: Color,
	radius: int,
	border_width: int
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	return style
