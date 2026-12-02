
extends Control

signal panel_opened
signal panel_closed

const FONT: Font = preload("res://assets/Fonts/Cinzel-VariableFont_wght.ttf")

const GOLD := Color(0.18, 0.78, 1.0)
const LIGHT_GOLD := Color(0.75, 0.94, 1.0)
const DARK := Color(0.015, 0.045, 0.085, 0.96)

var item_list: VBoxContainer
var detail_name: Label
var detail_description: Label
var item_texture: TextureRect
var equip_button: Button
var message_label: Label

var weapon_label: Label
var shield_label: Label
var armor_label: Label

var selected_item: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

	add_to_group("player_inventory_ui")
	_create_inventory_ui()

	if not InventoryManager.inventory_changed.is_connected(_refresh_inventory):
		InventoryManager.inventory_changed.connect(_refresh_inventory)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("inventory"):
		toggle_inventory()
		get_viewport().set_input_as_handled()


func toggle_inventory() -> void:
	if visible:
		close_inventory()
	else:
		open_inventory()


func open_inventory() -> void:
	if not visible:
		panel_opened.emit()
	visible = true
	_refresh_inventory()
	_set_status_hud_visible(false)


func close_inventory() -> void:
	if visible:
		panel_closed.emit()
	visible = false
	_set_status_hud_visible(true)


func _set_status_hud_visible(show_hud: bool) -> void:
	var hud = get_tree().get_first_node_in_group("player_status_hud")

	if hud:
		if show_hud:
			hud.show_hud()
		else:
			hud.hide_hud()


func _create_inventory_ui() -> void:
	var background := ColorRect.new()
	background.color = Color(0, 0, 0, 0.78)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(background)

	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.offset_left = -400
	panel.offset_top = -250
	panel.offset_right = 400
	panel.offset_bottom = 250

	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = DARK
	panel_style.border_color = GOLD
	panel_style.set_border_width_all(3)
	panel_style.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", panel_style)
	add_child(panel)

	var main_box := VBoxContainer.new()
	main_box.add_theme_constant_override("separation", 12)
	panel.add_child(main_box)

	var header := HBoxContainer.new()
	main_box.add_child(header)

	var title := Label.new()
	title.text = "PLAYER INVENTORY"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_override("font", FONT)
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", LIGHT_GOLD)
	header.add_child(title)

	var close_button := Button.new()
	close_button.text = "X"
	close_button.pressed.connect(close_inventory)
	header.add_child(close_button)

	main_box.add_child(HSeparator.new())

	var content := HBoxContainer.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 20)
	main_box.add_child(content)

	# OWNED ITEMS

	var left_panel := VBoxContainer.new()
	left_panel.custom_minimum_size.x = 330
	left_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(left_panel)

	var inventory_title := Label.new()
	inventory_title.text = "OWNED ITEMS"
	inventory_title.add_theme_font_override("font", FONT)
	inventory_title.add_theme_color_override("font_color", GOLD)
	left_panel.add_child(inventory_title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_panel.add_child(scroll)

	item_list = VBoxContainer.new()
	item_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item_list.add_theme_constant_override("separation", 8)
	scroll.add_child(item_list)

	# EQUIPMENT AND ITEM DETAILS

	var right_panel := VBoxContainer.new()
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.add_theme_constant_override("separation", 8)
	content.add_child(right_panel)

	var equipment_title := Label.new()
	equipment_title.text = "EQUIPMENT"
	equipment_title.add_theme_font_override("font", FONT)
	equipment_title.add_theme_color_override("font_color", GOLD)
	right_panel.add_child(equipment_title)

	weapon_label = _make_equipment_label("Weapon")
	right_panel.add_child(weapon_label)

	shield_label = _make_equipment_label("Shield")
	right_panel.add_child(shield_label)

	armor_label = _make_equipment_label("Armor")
	right_panel.add_child(armor_label)

	right_panel.add_child(HSeparator.new())

	var details_title := Label.new()
	details_title.text = "ITEM DETAILS"
	details_title.add_theme_font_override("font", FONT)
	details_title.add_theme_color_override("font_color", GOLD)
	right_panel.add_child(details_title)

	item_texture = TextureRect.new()
	item_texture.custom_minimum_size = Vector2(100, 85)
	item_texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	item_texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	right_panel.add_child(item_texture)

	detail_name = Label.new()
	detail_name.add_theme_font_override("font", FONT)
	detail_name.add_theme_color_override("font_color", LIGHT_GOLD)
	right_panel.add_child(detail_name)

	detail_description = Label.new()
	detail_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_description.custom_minimum_size.y = 35
	right_panel.add_child(detail_description)

	# EQUIP / UNEQUIP BUTTON

	equip_button = Button.new()
	equip_button.text = "EQUIP ITEM"
	equip_button.custom_minimum_size = Vector2(180, 45)
	equip_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	equip_button.add_theme_font_override("font", FONT)
	equip_button.add_theme_color_override("font_color", LIGHT_GOLD)

	var button_style := StyleBoxFlat.new()
	button_style.bg_color = Color(0.06, 0.16, 0.28, 0.95)
	button_style.border_color = GOLD
	button_style.set_border_width_all(2)
	button_style.set_corner_radius_all(5)

	equip_button.add_theme_stylebox_override("normal", button_style)

	var hover_style := StyleBoxFlat.new()
	hover_style.bg_color = Color(0.10, 0.28, 0.46, 0.98)
	hover_style.border_color = LIGHT_GOLD
	hover_style.set_border_width_all(2)
	hover_style.set_corner_radius_all(5)

	equip_button.add_theme_stylebox_override("hover", hover_style)

	equip_button.visible = false
	equip_button.pressed.connect(_on_equipment_button_pressed)
	right_panel.add_child(equip_button)

	message_label = Label.new()
	message_label.add_theme_color_override("font_color", LIGHT_GOLD)
	main_box.add_child(message_label)

	var footer := Label.new()
	footer.text = "Press Q or X to close"
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main_box.add_child(footer)


func _make_equipment_label(slot_name: String) -> Label:
	var label := Label.new()
	label.text = slot_name + ": Empty"
	label.add_theme_color_override("font_color", LIGHT_GOLD)
	return label


func _refresh_inventory() -> void:
	if not is_instance_valid(item_list):
		return

	for child in item_list.get_children():
		item_list.remove_child(child)
		child.queue_free()

	selected_item.clear()
	equip_button.visible = false
	detail_name.text = ""
	detail_description.text = ""
	item_texture.texture = null

	var items: Array[Dictionary] = InventoryManager.get_items()

	if items.is_empty():
		var empty_label := Label.new()
		empty_label.text = "Your inventory is empty."
		item_list.add_child(empty_label)
	else:
		for item in items:
			_create_item_entry(item)

	_update_equipment_display()


func _create_item_entry(item: Dictionary) -> void:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 65
	item_list.add_child(row)

	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(55, 55)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var texture := item.get("texture") as Texture2D

	if texture:
		icon.texture = texture

	row.add_child(icon)

	var item_button := Button.new()
	var item_title := str(item.get("name", "Unknown Item"))
	var cnt := int(item.get("count", 1))
	if cnt > 1 or bool(item.get("stackable", false)):
		item_title += "  x%d" % cnt
	item_button.text = item_title
	item_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item_button.custom_minimum_size.y = 55

	var row_norm := StyleBoxFlat.new()
	row_norm.bg_color = Color(0.04, 0.09, 0.16, 0.92)
	row_norm.border_color = Color(0.22, 0.48, 0.68)
	row_norm.set_border_width_all(1)
	row_norm.set_corner_radius_all(4)
	var row_hov := row_norm.duplicate() as StyleBoxFlat
	row_hov.bg_color = Color(0.08, 0.19, 0.32, 0.96)
	row_hov.border_color = GOLD
	item_button.add_theme_stylebox_override("normal", row_norm)
	item_button.add_theme_stylebox_override("hover", row_hov)
	item_button.add_theme_color_override("font_color", LIGHT_GOLD)

	if InventoryManager.is_equipped(str(item.get("name", ""))):
		item_button.text += "  [EQUIPPED]"

	item_button.pressed.connect(_select_item.bind(item))
	row.add_child(item_button)


func _select_item(item: Dictionary) -> void:
	selected_item = item.duplicate(true)

	var item_name := str(item.get("name", "Unknown Item"))
	var cnt := int(item.get("count", 1))
	detail_name.text = item_name + ("  (x%d)" % cnt if cnt > 1 else "")
	detail_description.text = str(
		item.get("description", "Item owned by the Heavy Knight.")
	)

	item_texture.texture = item.get("texture") as Texture2D

	var item_type := str(item.get("type", "")).strip_edges().to_upper()
	var equippable := item_type in ["WEAPON", "DEFENSE", "ARMOR"]
	var consumable := item_type == "CONSUMABLE" and str(item.get("id", "")) == "health_potion"
	var equipped := InventoryManager.is_equipped(item_name)

	equip_button.visible = true
	equip_button.disabled = not (equippable or consumable)

	if consumable:
		equip_button.text = "USE POTION"
	elif equipped:
		equip_button.text = "UNEQUIP ITEM"
	else:
		equip_button.text = "EQUIP ITEM"

	message_label.text = "Selected: " + item_name


func _on_equipment_button_pressed() -> void:
	if selected_item.is_empty():
		message_label.text = "Please select an item first."
		return

	var item_to_process := selected_item.duplicate(true)
	var item_name := str(item_to_process.get("name", ""))
	var item_type := str(item_to_process.get("type", "")).strip_edges().to_upper()

	if item_type == "CONSUMABLE" and str(item_to_process.get("id", "")) == "health_potion":
		var combat := get_tree().get_first_node_in_group("knight_combat")
		if combat != null and combat.has_method("_use_potion"):
			combat.call("_use_potion")
			_refresh_inventory()
		return

	if InventoryManager.is_equipped(item_name):
		_unequip_selected_item(item_to_process, item_type)
	else:
		_equip_selected_item(item_to_process)


func _equip_selected_item(item: Dictionary) -> void:
	var item_name := str(item.get("name", ""))

	var success: bool = InventoryManager.equip_item(item)

	if not success:
		message_label.text = "Unable to equip this item."
		return

	_refresh_inventory()
	_select_item(item)

	message_label.text = "Successfully equipped: " + item_name

	print("Equipped item: ", item_name)


func _unequip_selected_item(item: Dictionary, item_type: String) -> void:
	var item_name := str(item.get("name", ""))

	var success: bool = InventoryManager.unequip_item(item_type)

	if not success:
		message_label.text = "Unable to unequip this item."
		return

	_refresh_inventory()
	_select_item(item)

	message_label.text = "Successfully unequipped: " + item_name

	print("Unequipped item: ", item_name)


func _update_equipment_display() -> void:
	if not is_instance_valid(weapon_label):
		return

	weapon_label.text = "Weapon: " + str(
		InventoryManager.equipped_weapon.get("name", "Empty")
	)

	shield_label.text = "Shield: " + str(
		InventoryManager.equipped_shield.get("name", "Empty")
	)

	armor_label.text = "Armor: " + str(
		InventoryManager.equipped_armor.get("name", "Empty")
	)
