class_name InteractPrompt
extends Node2D
## A small screen-space "[E] Open Chest" hint anchored above a world object.
##
## The label lives in its own CanvasLayer, so a scaled parent (the armory stall
## is imported at 0.6) never shrinks the text, and a camera never drags it off
## the object it belongs to.
##
## Usage:
##     var prompt := InteractPrompt.new()
##     add_child(prompt)
##     prompt.position = Vector2(240, 30)     # local point above the object
##     prompt.show_for(true, "Open Chest")
##
## Call show_for(false) when the object is used, locked or out of range.

const FONT: Font = preload("res://assets/Fonts/Cinzel-VariableFont_wght.ttf")
const GOLD := Color("#F2D38A")

## Distance in screen pixels between the anchor point and the text.
var offset := Vector2(0.0, -6.0)
## Action whose real key is printed in the prompt.
var action: StringName = &"interact"

var _layer: CanvasLayer
var _label: Label
var _shown := false


func _ready() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 39   # below the System windows (60), above the HUD
	add_child(_layer)

	_label = Label.new()
	_label.add_theme_font_override("font", FONT)
	_label.add_theme_font_size_override("font_size", 17)
	_label.add_theme_color_override("font_color", GOLD)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 6)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.visible = false
	_layer.add_child(_label)


func _process(_delta: float) -> void:
	if not _shown or not is_inside_tree():
		return
	var anchor := get_global_transform_with_canvas().origin + offset
	_label.position = anchor - Vector2(_label.size.x * 0.5, _label.size.y)


## Shows/hides the hint. `text` is the verb phrase without the key, e.g.
## "Open Chest"; the key is added from the live InputMap.
func show_for(visible_now: bool, text := "") -> void:
	if _label == null:
		return
	_shown = visible_now
	_label.visible = visible_now
	if visible_now:
		_label.text = "%s  %s" % [key_text(), text]
		_label.reset_size()


func key_text() -> String:
	return "[%s]" % SystemInterface.key_label(action)


## True while a System window, the inventory/skill tree, or a dialogue owns the
## keyboard. Interactable props must not answer E during those.
static func ui_blocks_interaction(tree: SceneTree) -> bool:
	for node in tree.get_nodes_in_group("system_interface"):
		if node.has_method("is_busy") and bool(node.call("is_busy")):
			return true
	var combat := tree.get_first_node_in_group("knight_combat")
	if combat == null:
		return false
	var locked: Variant = combat.get("input_locked")
	return locked != null and bool(locked)
