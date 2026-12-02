class_name MagicCircle
extends Node2D
## A procedurally drawn, spinning ritual circle.
## Draw it with an additive CanvasItemMaterial and squash its Y scale
## (about 0.42) to make it look like it lies on the floor.

@export var radius: float = 200.0
@export var tint: Color = Color(0.55, 0.45, 1.0):
	set(value):
		tint = value
		queue_redraw()
@export_range(0.0, 2.0) var intensity: float = 1.0:
	set(value):
		intensity = value
		queue_redraw()
@export var spin_speed: float = 0.6

var _angle: float = 0.0


func _process(delta: float) -> void:
	# Do no work while the circle is invisible.
	if modulate.a <= 0.01:
		return

	_angle += delta * spin_speed * maxf(intensity, 0.2)
	queue_redraw()


func _draw() -> void:
	var main_color := Color(tint.r, tint.g, tint.b, clampf(0.35 + intensity * 0.4, 0.0, 1.0))
	var bright_color := Color(
		minf(tint.r + 0.4, 1.0),
		minf(tint.g + 0.4, 1.0),
		minf(tint.b + 0.4, 1.0),
		clampf(0.5 + intensity * 0.3, 0.0, 1.0)
	)
	var line_width := 2.0 + intensity * 2.0

	# Concentric rings.
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 128, main_color, line_width, true)
	draw_arc(Vector2.ZERO, radius * 0.93, 0.0, TAU, 128, main_color, 1.5, true)
	draw_arc(Vector2.ZERO, radius * 0.62, 0.0, TAU, 96, main_color, line_width, true)
	draw_arc(Vector2.ZERO, radius * 0.30, 0.0, TAU, 64, bright_color, 1.5, true)

	# Hexagram made of two triangles that spin in opposite directions.
	_draw_triangle(radius * 0.88, _angle * 0.5, main_color, 2.0)
	_draw_triangle(radius * 0.88, -_angle * 0.5 + PI / 3.0, main_color, 2.0)

	# Rune glyphs around the outer ring, spinning the other way.
	var rune_count := 24
	for i in range(rune_count):
		var ang := -_angle * 0.7 + float(i) * TAU / float(rune_count)
		var dir := Vector2.from_angle(ang)
		var perp := dir.orthogonal()
		var inner := dir * radius * 0.945
		var outer := dir * radius * 0.99
		var mid := dir * radius * 0.967

		draw_line(inner, outer, main_color, 2.0, true)
		if i % 3 == 0:
			draw_line(mid - perp * 6.0, mid + perp * 6.0, main_color, 2.0, true)
		if i % 2 == 0:
			draw_line(outer, outer + perp * 5.0, main_color, 1.5, true)
		if i % 4 == 1:
			draw_circle(mid, 2.5, bright_color)

	# Orbiting dots between the middle rings.
	for i in range(12):
		var ang := _angle + float(i) * TAU / 12.0
		draw_circle(Vector2.from_angle(ang) * radius * 0.76, 3.0, bright_color)

	# Glowing core.
	draw_circle(Vector2.ZERO, radius * 0.1, Color(bright_color.r, bright_color.g, bright_color.b, 0.35 * intensity))


func _draw_triangle(r: float, start_angle: float, color: Color, width: float) -> void:
	var points := PackedVector2Array()
	for k in range(4):
		points.append(Vector2.from_angle(start_angle + float(k) * TAU / 3.0) * r)
	draw_polyline(points, color, width, true)
