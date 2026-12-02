
extends CanvasLayer

var gold_amount: int = 500

var gold_label: Label


func _ready() -> void:
	add_to_group("gold_hud")
	layer = 30
	_create_gold_ui()
	gold_amount = int(SaveManager.data.get("gold", SaveManager.DEFAULT_GOLD))
	_update_gold_display()


func _create_gold_ui() -> void:
	var container := PanelContainer.new()
	container.name = "GoldContainer"

	container.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	container.position = Vector2(-150, 18)
	container.size = Vector2(130, 42)
	container.custom_minimum_size = Vector2(130, 42)
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var background := StyleBoxFlat.new()
	background.bg_color = Color("#292016")
	background.border_color = Color("#B88A42")
	background.set_border_width_all(2)
	background.set_corner_radius_all(21)
	background.content_margin_left = 9
	background.content_margin_right = 12
	background.content_margin_top = 4
	background.content_margin_bottom = 4

	container.add_theme_stylebox_override("panel", background)
	add_child(container)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 9)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.add_child(row)

	# Gold coin icon
	var coin := PanelContainer.new()
	coin.custom_minimum_size = Vector2(27, 27)
	coin.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var coin_style := StyleBoxFlat.new()
	coin_style.bg_color = Color("#E8B943")
	coin_style.border_color = Color("#FFE39A")
	coin_style.set_border_width_all(2)
	coin_style.set_corner_radius_all(20)
	coin.add_theme_stylebox_override("panel", coin_style)
	row.add_child(coin)

	var coin_label := Label.new()
	coin_label.text = "G"
	coin_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	coin_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	coin_label.add_theme_color_override("font_color", Color("#513713"))
	coin_label.add_theme_font_size_override("font_size", 16)
	coin.add_child(coin_label)

	# Gold amount
	gold_label = Label.new()
	gold_label.text = "500"
	gold_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	gold_label.add_theme_color_override("font_color", Color("#FFE09A"))
	gold_label.add_theme_font_size_override("font_size", 19)
	gold_label.add_theme_constant_override("outline_size", 1)
	gold_label.add_theme_color_override("font_outline_color", Color("#382716"))
	row.add_child(gold_label)


func _update_gold_display() -> void:
	if gold_label:
		gold_label.text = str(gold_amount)


func set_display(amount: int) -> void:
	gold_amount = max(0, amount)
	_update_gold_display()


func set_gold(amount: int) -> void:
	set_display(amount)
	SaveManager.data["gold"] = gold_amount
	SaveManager.save_game()


func add_gold(amount: int) -> void:
	SaveManager.add_gold(amount)


func remove_gold(amount: int) -> bool:
	if amount < 0 or SaveManager.get_gold() < amount:
		return false

	SaveManager.take_gold(amount)
	return true
