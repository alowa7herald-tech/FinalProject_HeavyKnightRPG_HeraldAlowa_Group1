extends CanvasLayer
## Global Cheat Panel (press F1 or ~ to toggle in any scene).
## Allows teleporting to Village / Forest / Castle / Throne Room, summoning
## the Cemetery and Dungeon portals (resetting their mobs), restarting the
## Castle (outside knights + hall guards + King Aldric), and skipping tutorials.

const FONT: Font = preload("res://assets/Fonts/Cinzel-VariableFont_wght.ttf")
const BLUE := Color(0.18, 0.78, 1.0)
const LIGHT_BLUE := Color(0.75, 0.94, 1.0)
const GLASS := Color(0.015, 0.045, 0.085, 0.96)
const BTN_BG := Color(0.05, 0.13, 0.24, 0.95)
const BTN_HOV := Color(0.10, 0.24, 0.40, 0.98)

var _root: Control
var _panel: PanelContainer
var _status_label: Label
var _time_label: Label
var _pause_btn: Button
var _speed_btn: Button
var _is_open: bool = false


func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()


func _process(_delta: float) -> void:
	if _is_open and is_instance_valid(_time_label):
		var paused_tag := "  [PAUSED]" if WorldClock.paused else ""
		_time_label.text = "TIME OF DAY:  %s  (%s)%s" % [WorldClock.clock_text(), WorldClock.phase_name(), paused_tag]


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.echo:
		return
	if ke.keycode == KEY_F1 or ke.keycode == KEY_QUOTELEFT:
		toggle_panel()
		get_viewport().set_input_as_handled()
	elif ke.keycode == KEY_ESCAPE and _is_open:
		close_panel()
		get_viewport().set_input_as_handled()


func toggle_panel() -> void:
	if _is_open:
		close_panel()
	else:
		open_panel()


func open_panel() -> void:
	var scene := get_tree().current_scene
	if scene != null and scene.scene_file_path == "res://scenes/main_menu.tscn":
		return
	_is_open = true
	_root.visible = true
	_status_label.text = "Ready  (F1 / ~ to close)"


func close_panel() -> void:
	_is_open = false
	_root.visible = false


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.visible = false
	add_child(_root)

	var dimmer := ColorRect.new()
	dimmer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dimmer.color = Color(0.0, 0.02, 0.05, 0.62)
	_root.add_child(dimmer)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(460.0, 0.0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = GLASS
	sb.border_color = BLUE
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 22.0
	sb.content_margin_right = 22.0
	sb.content_margin_top = 18.0
	sb.content_margin_bottom = 18.0
	_panel.add_theme_stylebox_override("panel", sb)
	center.add_child(_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_panel.add_child(box)

	var header := HBoxContainer.new()
	box.add_child(header)

	var title := Label.new()
	title.text = "CHEAT PANEL"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_override("font", FONT)
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", LIGHT_BLUE)
	header.add_child(title)

	var close_btn := _make_btn("X", Vector2(38.0, 32.0))
	close_btn.pressed.connect(close_panel)
	header.add_child(close_btn)

	box.add_child(_section_label("TELEPORT"))
	var tp_grid := GridContainer.new()
	tp_grid.columns = 2
	tp_grid.add_theme_constant_override("h_separation", 8)
	tp_grid.add_theme_constant_override("v_separation", 8)
	box.add_child(tp_grid)

	_add_action_btn(tp_grid, "Teleport: Village", _teleport_to.bind("res://scenes/village.tscn"))
	_add_action_btn(tp_grid, "Teleport: Forest", _teleport_to.bind("res://scenes/forest.tscn"))
	_add_action_btn(tp_grid, "Teleport: Castle Hall", _teleport_to.bind("res://scenes/castle_hall.tscn"))
	_add_action_btn(tp_grid, "Teleport: Throne Room", _teleport_to.bind("res://scenes/throne_room.tscn"))

	box.add_child(_section_label("PORTALS & BOSSES"))
	var portal_grid := GridContainer.new()
	portal_grid.columns = 2
	portal_grid.add_theme_constant_override("h_separation", 8)
	portal_grid.add_theme_constant_override("v_separation", 8)
	box.add_child(portal_grid)

	_add_action_btn(portal_grid, "Summon Cemetery Portal", _summon_cemetery_portal)
	_add_action_btn(portal_grid, "Summon Dungeon Portal", _summon_dungeon_portal)
	_add_action_btn(portal_grid, "Restart Castle (Mobs & King)", _restart_castle)
	_add_action_btn(portal_grid, "Skip Tutorial", _skip_tutorial)

	_time_label = _section_label("TIME OF DAY:  08:00  (Day)")
	box.add_child(_time_label)

	var time_grid := GridContainer.new()
	time_grid.columns = 3
	time_grid.add_theme_constant_override("h_separation", 8)
	time_grid.add_theme_constant_override("v_separation", 8)
	box.add_child(time_grid)

	_add_action_btn(time_grid, "Day (12:00)", _set_time.bind(12.0))
	_add_action_btn(time_grid, "Dusk (19:15)", _set_time.bind(19.25))
	_add_action_btn(time_grid, "Night (22:00)", _set_time.bind(22.0))
	_add_action_btn(time_grid, "+1 Hour", _advance_hour)
	_speed_btn = _make_btn("Speed: 1x", Vector2(130.0, 38.0))
	_speed_btn.pressed.connect(_cycle_speed)
	time_grid.add_child(_speed_btn)
	_pause_btn = _make_btn("Pause Time", Vector2(130.0, 38.0))
	_pause_btn.pressed.connect(_toggle_pause_time)
	time_grid.add_child(_pause_btn)

	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 13)
	_status_label.add_theme_color_override("font_color", BLUE)
	_status_label.text = "Press F1 or ~ to toggle"
	box.add_child(_status_label)


func _section_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_override("font", FONT)
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", BLUE)
	return lbl


func _make_btn(text: String, min_size := Vector2(190.0, 40.0)) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = min_size
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_font_size_override("font_size", 14)
	btn.add_theme_color_override("font_color", LIGHT_BLUE)
	var norm := StyleBoxFlat.new()
	norm.bg_color = BTN_BG
	norm.border_color = BLUE
	norm.set_border_width_all(1)
	norm.set_corner_radius_all(5)
	var hov := norm.duplicate() as StyleBoxFlat
	hov.bg_color = BTN_HOV
	hov.border_color = LIGHT_BLUE
	btn.add_theme_stylebox_override("normal", norm)
	btn.add_theme_stylebox_override("hover", hov)
	return btn


func _add_action_btn(parent: Control, text: String, cb: Callable) -> void:
	var btn := _make_btn(text)
	btn.pressed.connect(cb)
	parent.add_child(btn)


func _clear_return_flags() -> void:
	GameSettings.returning_to_hall = false
	GameSettings.returning_from_village = false
	GameSettings.returning_from_cemetery = false
	GameSettings.returning_from_playbox = false
	GameSettings.returning_from_castle = false


func _teleport_to(scene_path: String) -> void:
	_clear_return_flags()
	close_panel()
	SaveManager.save_game()
	get_tree().change_scene_to_file(scene_path)


func _summon_cemetery_portal() -> void:
	TutorialState.clear_flag("cemetery_cleared")
	TutorialState.clear_flag("cemetery_portal_closed")
	SaveManager.save_game()

	var scene := get_tree().current_scene
	if scene != null and scene.has_method("summon_cemetery_portal"):
		scene.call("summon_cemetery_portal")
		_status_label.text = "Cemetery Portal & mobs restored!"
	else:
		_status_label.text = "Cemetery Portal restored in Village!"


func _summon_dungeon_portal() -> void:
	TutorialState.clear_flag("playbox_cleared")
	TutorialState.clear_flag("playbox_portal_closed")
	SaveManager.save_game()

	var scene := get_tree().current_scene
	if scene != null and scene.has_method("summon_dungeon_portal"):
		scene.call("summon_dungeon_portal")
		_status_label.text = "Dungeon Portal & mobs restored!"
	else:
		_status_label.text = "Dungeon Portal restored in Village!"


func _restart_castle() -> void:
	TutorialState.clear_flag("forest_castle_unlocked")
	TutorialState.clear_flag("castle_guards_cleared")
	TutorialState.clear_flag("castle_king_defeated")
	TutorialState.clear_flag("story_complete")
	TutorialState.clear_flag("throne_door_cutscene_played")
	SaveManager.save_game()

	var scene := get_tree().current_scene
	if scene != null and scene.scene_file_path in [
		"res://scenes/castle_hall.tscn",
		"res://scenes/throne_room.tscn",
		"res://scenes/forest.tscn",
	]:
		close_panel()
		get_tree().reload_current_scene()
	else:
		_status_label.text = "Castle knights & King Aldric respawned!"


func _skip_tutorial() -> void:
	TutorialState.mark_done(ForestTutorialManager.ID)
	TutorialState.mark_done("combat_lessons")
	TutorialState.mark_done("village_visited")

	var combat := get_tree().get_first_node_in_group("knight_combat")
	if combat != null:
		combat.set("input_locked", false)
		combat.set("offense_locked", false)

	var scene := get_tree().current_scene
	if scene != null:
		var tut := scene.get_node_or_null("ForestTutorialManager")
		if tut != null:
			tut.queue_free()
		var sys_ui := scene.get_node_or_null("SystemInterface")
		if sys_ui != null:
			sys_ui.set("hotkeys_enabled", true)
			if sys_ui.has_method("release"):
				sys_ui.call("release")
			if sys_ui.has_method("set_objective"):
				sys_ui.call("set_objective", "")
			if sys_ui.has_method("toast"):
				sys_ui.call("toast", "TUTORIAL SKIPPED", "All controls and hotkeys unlocked!", 3.5)

	SaveManager.save_game()
	_status_label.text = "Tutorial skipped!"


func _set_time(hour_val: float) -> void:
	WorldClock.set_hour(hour_val)
	_sync_world_time()
	_status_label.text = "Time set to %s (%s)" % [WorldClock.clock_text(), WorldClock.phase_name()]


func _advance_hour() -> void:
	WorldClock.minutes = fposmod(WorldClock.minutes + 60.0, 1440.0)
	_sync_world_time()
	_status_label.text = "Time advanced to %s (%s)" % [WorldClock.clock_text(), WorldClock.phase_name()]


func _cycle_speed() -> void:
	if WorldClock.speed_mult < 5.0:
		WorldClock.speed_mult = 10.0
	elif WorldClock.speed_mult < 20.0:
		WorldClock.speed_mult = 30.0
	else:
		WorldClock.speed_mult = 1.0
	_speed_btn.text = "Speed: %dx" % int(WorldClock.speed_mult)
	_status_label.text = "Clock speed: %dx" % int(WorldClock.speed_mult)


func _toggle_pause_time() -> void:
	WorldClock.paused = not WorldClock.paused
	_pause_btn.text = "Resume Time" if WorldClock.paused else "Pause Time"
	_status_label.text = "World clock paused" if WorldClock.paused else "World clock resumed"


func _sync_world_time() -> void:
	var scene := get_tree().current_scene
	if scene != null and scene.has_method("_update_daylight"):
		scene.call("_update_daylight")
	SaveManager.save_game()
