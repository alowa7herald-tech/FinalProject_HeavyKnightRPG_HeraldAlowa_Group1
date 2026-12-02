@tool
class_name ForestProp
extends Node2D
## A hand-placed forest prop. Add it under the Handmade/handmade node.
## The node's position is its ground/feet anchor for correct Y-sorting.

const FOOT := 34.0

@export var texture: Texture2D:
	set(value):
		texture = value
		_rebuild()

@export_range(0.1, 3.0, 0.01) var sprite_scale: float = 0.6:
	set(value):
		sprite_scale = value
		_rebuild()

@export var flip_h: bool = false:
	set(value):
		flip_h = value
		_rebuild()

## Size of the solid box at the base. Vector2.ZERO means walk-through.
@export var collider_size: Vector2 = Vector2.ZERO:
	set(value):
		collider_size = value
		_rebuild()

var _lift := 0.0
var _parts: Array[Node] = []


func _ready() -> void:
	# Match the procedural props' Y-sort anchor at runtime.
	if not Engine.is_editor_hint():
		position.y -= FOOT
		_lift = FOOT

	_rebuild()


func _rebuild() -> void:
	if not is_inside_tree():
		return

	for part in _parts:
		if is_instance_valid(part):
			remove_child(part)
			part.queue_free()
	_parts.clear()

	if texture == null:
		return

	var w := texture.get_width() * sprite_scale
	var h := texture.get_height() * sprite_scale

	var sprite := Sprite2D.new()
	sprite.name = "PropSprite"
	sprite.texture = texture
	sprite.centered = false
	sprite.scale = Vector2(
		-sprite_scale if flip_h else sprite_scale,
		sprite_scale
	)
	sprite.position = Vector2(
		w * 0.5 if flip_h else -w * 0.5,
		_lift - h
	)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(sprite)
	_parts.append(sprite)

	if collider_size != Vector2.ZERO:
		var body := StaticBody2D.new()
		body.name = "PropCollision"

		var shape_node := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = collider_size
		shape_node.shape = rect
		shape_node.position = Vector2(
			0,
			_lift - collider_size.y * 0.5
		)
		body.add_child(shape_node)
		add_child(body)
		_parts.append(body)
