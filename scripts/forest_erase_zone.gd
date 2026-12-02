@tool
class_name ForestEraseZone
extends Node2D
## Put these under the "EraseZones" node in forest.tscn. Generated trees,
## rocks, flowers and camps whose spot falls inside the circle are not made.
## Ground (paths, ponds) is not affected. Drag the node to move it, change
## Radius to resize it. Tick "Refresh Preview" on the Forest node to see it.

@export var radius: float = 160.0:
	set(value):
		radius = value
		queue_redraw()


func _draw() -> void:
	if Engine.is_editor_hint():
		draw_circle(Vector2.ZERO, radius, Color(1.0, 0.25, 0.2, 0.18))
		draw_arc(Vector2.ZERO, radius, 0.0, TAU, 64, Color(1.0, 0.3, 0.2, 0.9), 3.0)
