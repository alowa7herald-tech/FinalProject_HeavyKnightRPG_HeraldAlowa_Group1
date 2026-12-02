
extends Node2D

const FANTASY_FONT: Font = preload("res://assets/Fonts/Cinzel-VariableFont_wght.ttf")

const SWORD_TEXTURE: Texture2D = preload("res://assets/characters/sword_pixelart_x10.png")
const SHIELD_TEXTURE: Texture2D = preload("res://assets/characters/shield_pixelart_x12.png")
const ARMOR_TEXTURE: Texture2D = preload("res://assets/characters/armor_gray_x10.png")

@onready var interaction_area: Area2D = $InteractionArea

var player_nearby := false
var shop_open := false
var _prompt: InteractPrompt
var _sign: Label
var _sign_ready := false

var gold := 0

var shop_items: Array[Dictionary] = [
	{
		"name": "Heavy Knight Sword",
		"description": "A heavy blade that unlocks Heavy Swing (J / Left Click) and increases Attack.",
		"price": 150,
		"type": "WEAPON",
		"texture": SWORD_TEXTURE
	},
	{
		"name": "Heavy Knight Shield",
		"description": "An iron shield that unlocks Guard (Shift / Right Click), adds +45 Max HP, and boosts Defense.",
		"price": 200,
		"type": "DEFENSE",
		"texture": SHIELD_TEXTURE
	},
	{
		"name": "Iron Armor",
		"description": "Rugged armor that protects the wearer from harm.",
		"price": 250,
		"type": "ARMOR",
		"texture": ARMOR_TEXTURE
	},
	{
		"name": "Health Potion",
		"id": "health_potion",
		"description": "Restores 45 HP when consumed (Press H or use from Inventory).",
		"price": 35,
		"type": "CONSUMABLE",
		"stackable": true,
		"texture": null
	}
]

var shop_layer: CanvasLayer
var shop_panel: PanelContainer
var overlay: ColorRect
var gold_label: Label
var message_label: Label
var active_tween: Tween
var _cards_box: VBoxContainer
var _section_title: Label
var _sell_mode: bool = false

const SELL_PRICES := {
	"slime_gel": 10,
	"frog_leg": 15,
	"iron_scrap": 18,
	"grave_dust": 20,
	"tin_gear": 22,
	"ghoul_fang": 28,
	"playbox_die": 35,
	"dream_shard": 40,
	"health_potion": 15,
}


func _ready() -> void:
	interaction_area.body_entered.connect(_on_body_entered)
	interaction_area.body_exited.connect(_on_body_exited)

	# The stall art sits at local (362, 191). Both the name plate and the hint
	# float over the awning; both are counter-scaled so the 0.6 stall in the
	# village and the 1.0 stall in the forest read identically.
	_sign = Label.new()
	_sign.name = "ArmorySign"
	_sign.text = "THE ARMORY"
	_sign.add_theme_font_override("font", FANTASY_FONT)
	_sign.add_theme_font_size_override("font_size", 15)
	_sign.add_theme_color_override("font_color", Color(0.97, 0.93, 0.85))
	_sign.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.04, 0.95))
	_sign.add_theme_constant_override("outline_size", 5)
	_sign.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sign.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sign.z_index = 50   # always in front of the stall art and wandering villagers
	_sign.size = Vector2(220.0, 46.0)
	_sign.pivot_offset = _sign.size * 0.5
	_sign.position = Vector2(362.0, 52.0) - _sign.size * 0.5
	add_child(_sign)
	_refresh_sign()   # no-op until the interact action exists (scene load order)

	_prompt = InteractPrompt.new()
	_prompt.position = Vector2(362.0, 108.0)
	add_child(_prompt)

	for it in shop_items:
		if str(it.get("id", "")) == "health_potion" and it.get("texture") == null:
			it["texture"] = _make_potion_texture()

	# Load gold first: building the UI syncs it into the HUD, and the field default (500) would overwrite the save.
	gold = SaveManager.get_gold()
	_create_shop_ui()


func _refresh_sign() -> void:
	if _sign_ready:
		return
	var key := SystemInterface.key_label(&"interact")
	if key == "?":
		return   # KnightCombat has not registered the bindings yet
	_sign.text = "THE ARMORY\n%s  BROWSE" % key
	_sign_ready = true


func _process(_delta: float) -> void:
	if _sign != null:
		var parent_scale := maxf(0.05, get_global_scale().x)
		_sign.scale = Vector2.ONE / parent_scale
		_refresh_sign()
	if _prompt != null:
		_prompt.show_for(player_nearby and not shop_open, "Browse the Armory")
	if player_nearby and Input.is_action_just_pressed("interact"):
		if shop_open:
			close_shop()
		elif not InteractPrompt.ui_blocks_interaction(get_tree()):
			open_shop()


func _sync_gold_hud() -> void:
	var hud := get_tree().get_first_node_in_group("gold_hud")

	if hud != null and hud.has_method("set_gold"):
		hud.set_gold(gold)


func _set_hud_visible(show_hud: bool) -> void:
	var hud := get_tree().get_first_node_in_group("player_status_hud")

	if hud != null:
		if show_hud:
			if hud.has_method("show_hud"):
				hud.show_hud()
		else:
			if hud.has_method("hide_hud"):
				hud.hide_hud()

	# The combat HUD (top-left, skill bar) sits above the overlay otherwise.
	for combat in get_tree().get_nodes_in_group("knight_combat"):
		var layer := combat.get("_hud") as CanvasLayer
		if layer != null:
			layer.visible = show_hud


func _on_body_entered(body: Node2D) -> void:
	if body.name == "Player":
		player_nearby = true


func _on_body_exited(body: Node2D) -> void:
	if body.name == "Player":
		player_nearby = false

		if shop_open:
			close_shop()


func _create_shop_ui() -> void:
	shop_layer = CanvasLayer.new()
	# Full-screen shop panel: same tier as the inventory, above the HUD overlays.
	shop_layer.layer = 45
	add_child(shop_layer)

	var screen := Control.new()
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_theme_font_override("font", FANTASY_FONT)
	shop_layer.add_child(screen)

	overlay = ColorRect.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.color = Color(0.015, 0.012, 0.015, 0.88)
	overlay.visible = false
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(overlay)

	shop_panel = PanelContainer.new()
	shop_panel.set_anchors_preset(Control.PRESET_CENTER)
	shop_panel.offset_left = -370
	shop_panel.offset_top = -315
	shop_panel.offset_right = 370
	shop_panel.offset_bottom = 315
	shop_panel.visible = false
	shop_panel.pivot_offset = Vector2(370, 315)
	screen.add_child(shop_panel)

	var main_style := StyleBoxFlat.new()
	main_style.bg_color = Color(0.075, 0.068, 0.063)
	main_style.border_color = Color(0.57, 0.43, 0.25)
	main_style.set_border_width_all(3)
	main_style.set_corner_radius_all(3)
	main_style.content_margin_left = 25
	main_style.content_margin_right = 25
	main_style.content_margin_top = 20
	main_style.content_margin_bottom = 20
	shop_panel.add_theme_stylebox_override("panel", main_style)

	var main_box := VBoxContainer.new()
	main_box.add_theme_constant_override("separation", 10)
	shop_panel.add_child(main_box)

	# Header.
	var header := HBoxContainer.new()
	main_box.add_child(header)

	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_box)

	var title := Label.new()
	title.text = "THE ARMORY"
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", Color(0.83, 0.68, 0.43))
	title_box.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "WEAPONS  /  ARMOR  /  RELICS"
	subtitle.add_theme_font_size_override("font_size", 10)
	subtitle.add_theme_color_override("font_color", Color(0.57, 0.53, 0.46))
	title_box.add_child(subtitle)

	var close_button := Button.new()
	close_button.text = "X"
	close_button.custom_minimum_size = Vector2(42, 38)
	_style_button(close_button)
	close_button.pressed.connect(close_shop)
	header.add_child(close_button)

	_add_divider(main_box)

	# Merchant greeting.
	var greeting := Label.new()
	greeting.text = '"Choose your equipment wisely, knight."'
	greeting.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	greeting.add_theme_font_size_override("font_size", 13)
	greeting.add_theme_color_override("font_color", Color(0.78, 0.72, 0.60))
	main_box.add_child(greeting)

	# Gold display.
	var gold_box := PanelContainer.new()
	var gold_style := StyleBoxFlat.new()
	gold_style.bg_color = Color(0.13, 0.105, 0.065)
	gold_style.border_color = Color(0.48, 0.36, 0.20)
	gold_style.set_border_width_all(1)
	gold_style.set_corner_radius_all(2)
	gold_style.content_margin_left = 12
	gold_style.content_margin_right = 12
	gold_style.content_margin_top = 6
	gold_style.content_margin_bottom = 6
	gold_box.add_theme_stylebox_override("panel", gold_style)
	main_box.add_child(gold_box)

	gold_label = Label.new()
	gold_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gold_label.add_theme_font_size_override("font_size", 17)
	gold_label.add_theme_color_override("font_color", Color(0.92, 0.73, 0.35))
	gold_box.add_child(gold_label)

	_add_divider(main_box)

	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 8)
	main_box.add_child(tab_row)

	var buy_tab := Button.new()
	buy_tab.text = "BUY GEAR & POTIONS"
	buy_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buy_tab.custom_minimum_size = Vector2(0, 34)
	_style_button(buy_tab)
	buy_tab.pressed.connect(_switch_tab.bind(false))
	tab_row.add_child(buy_tab)

	var sell_tab := Button.new()
	sell_tab.text = "SELL MOB DROPS"
	sell_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sell_tab.custom_minimum_size = Vector2(0, 34)
	_style_button(sell_tab)
	sell_tab.pressed.connect(_switch_tab.bind(true))
	tab_row.add_child(sell_tab)

	_section_title = Label.new()
	_section_title.text = "AVAILABLE GOODS"
	_section_title.add_theme_font_size_override("font_size", 15)
	_section_title.add_theme_color_override("font_color", Color(0.83, 0.68, 0.43))
	main_box.add_child(_section_title)

	# Equipment / Sell cards inside scroll container.
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 340)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_box.add_child(scroll)

	_cards_box = VBoxContainer.new()
	_cards_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards_box.add_theme_constant_override("separation", 8)
	scroll.add_child(_cards_box)

	_rebuild_shop_cards()

	_add_divider(main_box)

	message_label = Label.new()
	message_label.text = "May your journey be a prosperous one."
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_label.add_theme_font_size_override("font_size", 11)
	message_label.add_theme_color_override("font_color", Color(0.78, 0.68, 0.48))
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	main_box.add_child(message_label)

	_update_gold_display()


func _add_divider(parent: VBoxContainer) -> void:
	var line := HSeparator.new()
	line.add_theme_color_override("separator", Color(0.42, 0.32, 0.21))
	parent.add_child(line)


func _create_item_card(parent: VBoxContainer, item: Dictionary) -> void:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(0, 90)

	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.105, 0.095, 0.09)
	card_style.border_color = Color(0.34, 0.29, 0.22)
	card_style.set_border_width_all(1)
	card_style.set_corner_radius_all(2)
	card_style.content_margin_left = 12
	card_style.content_margin_right = 12
	card_style.content_margin_top = 8
	card_style.content_margin_bottom = 8
	card.add_theme_stylebox_override("panel", card_style)

	parent.add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	# Item image slot.
	var slot := PanelContainer.new()
	slot.custom_minimum_size = Vector2(65, 65)

	var slot_style := StyleBoxFlat.new()
	slot_style.bg_color = Color(0.16, 0.13, 0.10)
	slot_style.border_color = Color(0.56, 0.42, 0.24)
	slot_style.set_border_width_all(1)
	slot_style.set_corner_radius_all(2)
	slot.add_theme_stylebox_override("panel", slot_style)
	row.add_child(slot)

	var item_image := TextureRect.new()
	item_image.texture = item["texture"]
	item_image.custom_minimum_size = Vector2(65, 65)
	item_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	item_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	item_image.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item_image.size_flags_vertical = Control.SIZE_EXPAND_FILL
	slot.add_child(item_image)

	# Item information.
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	row.add_child(info)

	var item_type := Label.new()
	item_type.text = str(item["type"])
	item_type.add_theme_font_size_override("font_size", 9)
	item_type.add_theme_color_override("font_color", Color(0.62, 0.49, 0.30))
	info.add_child(item_type)

	var item_name := Label.new()
	item_name.text = str(item["name"])
	item_name.add_theme_font_size_override("font_size", 14)
	item_name.add_theme_color_override("font_color", Color(0.89, 0.82, 0.69))
	info.add_child(item_name)

	var description := Label.new()
	description.text = str(item["description"])
	description.add_theme_font_size_override("font_size", 10)
	description.add_theme_color_override("font_color", Color(0.64, 0.61, 0.56))
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(description)

	# Purchase button.
	var buy_button := Button.new()
	buy_button.text = "BUY\n%d G" % int(item["price"])
	buy_button.custom_minimum_size = Vector2(105, 58)
	_style_button(buy_button)
	buy_button.pressed.connect(_buy_item.bind(item))
	row.add_child(buy_button)


func _style_button(button: Button) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.19, 0.15, 0.105)
	normal.border_color = Color(0.56, 0.42, 0.24)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(2)
	normal.content_margin_left = 8
	normal.content_margin_right = 8
	normal.content_margin_top = 5
	normal.content_margin_bottom = 5

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.32, 0.25, 0.15)
	hover.border_color = Color(0.91, 0.70, 0.37)

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.12, 0.095, 0.065)

	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_color_override("font_color", Color(0.85, 0.74, 0.55))
	button.add_theme_color_override("font_hover_color", Color(1.0, 0.89, 0.66))
	button.add_theme_font_size_override("font_size", 12)


func open_shop() -> void:
	shop_open = true
	GameSettings.play_ui(GameSettings.UI_CONFIRM)

	_set_hud_visible(false)

	# Gold can change while the stall is closed (guild rewards, loot).
	gold = SaveManager.get_gold()
	_update_gold_display()
	_rebuild_shop_cards()
	message_label.text = "May your journey be a prosperous one."

	overlay.visible = true
	shop_panel.visible = true

	overlay.modulate.a = 0.0
	shop_panel.modulate.a = 0.0
	shop_panel.scale = Vector2(0.90, 0.90)

	if active_tween and active_tween.is_running():
		active_tween.kill()

	active_tween = create_tween().set_parallel(true)
	active_tween.set_trans(Tween.TRANS_CUBIC)
	active_tween.set_ease(Tween.EASE_OUT)

	active_tween.tween_property(overlay, "modulate:a", 1.0, 0.25)
	active_tween.tween_property(shop_panel, "modulate:a", 1.0, 0.25)
	active_tween.tween_property(shop_panel, "scale", Vector2.ONE, 0.30)


func close_shop() -> void:
	if not shop_open:
		return

	shop_open = false
	GameSettings.play_ui(GameSettings.UI_HOVER)

	if active_tween and active_tween.is_running():
		active_tween.kill()

	active_tween = create_tween().set_parallel(true)
	active_tween.set_trans(Tween.TRANS_CUBIC)
	active_tween.set_ease(Tween.EASE_IN)

	active_tween.tween_property(overlay, "modulate:a", 0.0, 0.18)
	active_tween.tween_property(shop_panel, "modulate:a", 0.0, 0.18)
	active_tween.tween_property(shop_panel, "scale", Vector2(0.94, 0.94), 0.18)

	active_tween.finished.connect(_finish_close)


func _finish_close() -> void:
	overlay.visible = false
	shop_panel.visible = false
	shop_panel.scale = Vector2.ONE

	_set_hud_visible(true)


func _update_gold_display() -> void:
	if gold_label:
		gold_label.text = "YOUR GOLD: %d G" % gold

	_sync_gold_hud()


func _make_potion_texture() -> ImageTexture:
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in range(4, 9):
		for x in range(13, 19):
			img.set_pixel(x, y, Color(0.75, 0.58, 0.36))
	for y in range(9, 13):
		for x in range(12, 20):
			img.set_pixel(x, y, Color(0.82, 0.90, 0.96))
	for y in range(13, 28):
		for x in range(7, 25):
			var dx := float(x - 15.5)
			var dy := float(y - 20.0)
			if dx * dx + dy * dy <= 76.0:
				var c := Color(0.92, 0.18, 0.28)
				if dx < -2.0 and dy < -1.0:
					c = Color(1.0, 0.55, 0.62)
				img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


func _buy_item(item: Dictionary) -> void:
	var item_name := str(item["name"])
	var item_price := int(item["price"])
	var stackable := bool(item.get("stackable", false))

	if not stackable and InventoryManager.has_item(item_name):
		message_label.text = "You already possess this item."
		GameSettings.play_ui(GameSettings.UI_HOVER)
		return

	if gold < item_price:
		message_label.text = "You lack the required gold."
		GameSettings.play_ui(GameSettings.UI_HOVER)
		return

	if not InventoryManager.add_item(item):
		message_label.text = "Unable to add this item to your inventory."
		GameSettings.play_ui(GameSettings.UI_HOVER)
		return

	var item_type := str(item.get("type", "")).to_upper()
	if item_type in ["WEAPON", "DEFENSE", "ARMOR"]:
		InventoryManager.equip_item(item)
	elif str(item.get("id", "")) == "health_potion":
		var combat := get_tree().get_first_node_in_group("knight_combat")
		if combat != null and combat.has_method("add_item"):
			combat.call("add_item", "health_potion", 1)

	SaveManager.take_gold(item_price)
	gold = SaveManager.get_gold()

	_update_gold_display()

	if item_type in ["WEAPON", "DEFENSE", "ARMOR"]:
		message_label.text = "Purchased & equipped: %s!" % item_name
	else:
		message_label.text = "Purchased: %s (Press H or open Inventory with Q)" % item_name
	GameSettings.play_ui(GameSettings.UI_CONFIRM)


func _switch_tab(sell_mode: bool) -> void:
	_sell_mode = sell_mode
	_rebuild_shop_cards()


func _rebuild_shop_cards() -> void:
	if not is_instance_valid(_cards_box):
		return
	for child in _cards_box.get_children():
		_cards_box.remove_child(child)
		child.queue_free()

	if not _sell_mode:
		_section_title.text = "AVAILABLE GOODS"
		for item in shop_items:
			_create_item_card(_cards_box, item)
		return

	_section_title.text = "FARMED DROPS TO SELL"
	var drop_counts := _gather_sellable_drops()
	if drop_counts.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "No monster drops to sell yet. Defeat mobs to collect loot!"
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.add_theme_font_size_override("font_size", 13)
		empty_lbl.add_theme_color_override("font_color", Color(0.68, 0.64, 0.56))
		_cards_box.add_child(empty_lbl)
		return

	for id_key in drop_counts.keys():
		var item_id: String = str(id_key)
		var qty: int = int(drop_counts[item_id])
		if qty > 0:
			_create_sell_card(_cards_box, item_id, qty)


func _gather_sellable_drops() -> Dictionary:
	var out: Dictionary = {}
	var combat := get_tree().get_first_node_in_group("knight_combat")
	if combat != null:
		var inv: Dictionary = combat.get("inventory")
		for k in inv.keys():
			var n := int(inv[k])
			if n > 0:
				out[str(k)] = n
	for item in InventoryManager.items:
		var id := str(item.get("id", ""))
		if not id.is_empty() and SELL_PRICES.has(id):
			var n := int(item.get("count", 1))
			out[id] = maxi(int(out.get(id, 0)), n)
	return out


func _create_sell_card(parent: VBoxContainer, item_id: String, qty: int) -> void:
	var unit_price := int(SELL_PRICES.get(item_id, 12))
	var item_title := LootDrop.display_name(item_id)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(0, 72)
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.105, 0.095, 0.09)
	card_style.border_color = Color(0.34, 0.29, 0.22)
	card_style.set_border_width_all(1)
	card_style.set_corner_radius_all(2)
	card_style.content_margin_left = 12
	card_style.content_margin_right = 12
	card_style.content_margin_top = 8
	card_style.content_margin_bottom = 8
	card.add_theme_stylebox_override("panel", card_style)
	parent.add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)

	var name_lbl := Label.new()
	name_lbl.text = "%s   (x%d)" % [item_title, qty]
	name_lbl.add_theme_font_size_override("font_size", 14)
	name_lbl.add_theme_color_override("font_color", Color(0.89, 0.82, 0.69))
	info.add_child(name_lbl)

	var price_lbl := Label.new()
	price_lbl.text = "Sell Value: %d G each  |  All: %d G" % [unit_price, unit_price * qty]
	price_lbl.add_theme_font_size_override("font_size", 11)
	price_lbl.add_theme_color_override("font_color", Color(0.92, 0.75, 0.38))
	info.add_child(price_lbl)

	var sell_one := Button.new()
	sell_one.text = "SELL 1\n+%d G" % unit_price
	sell_one.custom_minimum_size = Vector2(92, 48)
	_style_button(sell_one)
	sell_one.pressed.connect(_sell_drop.bind(item_id, 1))
	row.add_child(sell_one)

	var sell_all := Button.new()
	sell_all.text = "SELL ALL\n+%d G" % (unit_price * qty)
	sell_all.custom_minimum_size = Vector2(102, 48)
	_style_button(sell_all)
	sell_all.pressed.connect(_sell_drop.bind(item_id, qty))
	row.add_child(sell_all)


func _sell_drop(item_id: String, amount: int) -> void:
	var drop_counts := _gather_sellable_drops()
	var owned := int(drop_counts.get(item_id, 0))
	var sell_qty := mini(owned, maxi(0, amount))
	if sell_qty <= 0:
		return

	var combat := get_tree().get_first_node_in_group("knight_combat")
	if combat != null:
		var inv: Dictionary = combat.get("inventory")
		var cur := int(inv.get(item_id, 0))
		if cur > 0:
			var next := cur - sell_qty
			if next <= 0:
				inv.erase(item_id)
			else:
				inv[item_id] = next
		if combat.has_method("_refresh_hud"):
			combat.call("_refresh_hud")

	var disp := LootDrop.display_name(item_id)
	for i in sell_qty:
		InventoryManager.remove_one(disp)

	var earned := sell_qty * int(SELL_PRICES.get(item_id, 12))
	gold = SaveManager.add_gold(earned)
	_update_gold_display()
	_rebuild_shop_cards()
	message_label.text = "Sold %dx %s for +%d G!" % [sell_qty, disp, earned]
	GameSettings.play_ui(GameSettings.UI_CONFIRM)
