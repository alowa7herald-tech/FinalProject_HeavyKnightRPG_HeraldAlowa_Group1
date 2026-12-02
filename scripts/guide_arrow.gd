class_name GuideArrow
extends Control
## Arrow that orbits the player and points at the objective, with a distance readout.
## `target` returns a world position (Vector2.INF = no target).

const ARRIVED_PX := 90.0
const TILE_PX := 64.0

var player: Node2D
var target: Callable
var _t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _process(delta: float) -> void:
	_t += delta
	if visible:
		queue_redraw()


func _draw() -> void:
	if not is_instance_valid(player) or not target.is_valid():
		return
	var tgt: Vector2 = target.call()
	var to := tgt - player.global_position
	if tgt == Vector2.INF or to.length() < ARRIVED_PX:
		return
	var dir := to.normalized()
	var c := get_viewport().get_canvas_transform() * player.global_position + Vector2(0.0, -24.0)
	var r := 84.0 + 5.0 * sin(_t * 5.0)
	var base := c + dir * r
	var side := dir.orthogonal() * 12.0
	var pts := PackedVector2Array([base + dir * 20.0, base + side, base - dir * 4.0, base - side])
	draw_colored_polygon(pts, SystemInterface.GOLD)
	draw_polyline(pts + PackedVector2Array([pts[0]]), SystemInterface.BLUE, 2.0, true)
	var label := "%d m" % int(to.length() / TILE_PX)
	var w := SystemInterface.FONT.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 14).x
	draw_string(SystemInterface.FONT, c + dir * (r + 38.0) + Vector2(-w * 0.5, 5.0), label,
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, 14, SystemInterface.LIGHT_GOLD)
