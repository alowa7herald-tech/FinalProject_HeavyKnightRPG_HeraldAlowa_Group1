class_name Minimap
extends Control
## Circular map: a live top-down render of the world around the player (second
## camera on the same World2D), player marker at the centre, objective marker
## on the rim, location name and coordinates underneath. M enlarges it.

const SMALL := 170.0
const LARGE := 340.0
const VIEW_SMALL := 900.0    # world px across the circle
const VIEW_LARGE := 1700.0   # loaded chunks cover >= 2000 px around the player
const CAPTION_H := 46.0
const TILE_PX := 64.0
const SHADER := "shader_type canvas_item;
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float d = distance(UV, vec2(0.5));
	COLOR = vec4(mix(vec3(0.02, 0.05, 0.09), c.rgb, c.a), 1.0 - smoothstep(0.495, 0.5, d));
}"

var player: Node2D
var target: Callable
## Optional: returns an Array of [world Vector2, Color] landmarks drawn as small dots on the map.
var points := Callable()
var location := "Whispering Woods"
var large := false

var _cam: Camera2D
var _over: Control
var _face := Vector2.DOWN
var _t := 0.0


func setup(p: Node2D, world: Viewport) -> void:
	player = p
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vp := SubViewport.new()
	vp.size = Vector2i(int(LARGE), int(LARGE))
	vp.world_2d = world.world_2d
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	_cam = Camera2D.new()
	vp.add_child(_cam)
	var tex := TextureRect.new()
	tex.texture = vp.get_texture()
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_SCALE
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = SHADER
	tex.material = ShaderMaterial.new()
	(tex.material as ShaderMaterial).shader = sh
	add_child(tex)
	_over = Control.new()
	_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_over.draw.connect(_draw_overlay)
	add_child(_over)
	for n: Control in [tex, _over]:
		n.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		n.size = Vector2(SMALL, SMALL)
	_apply_size()


func toggle_large() -> void:
	large = not large
	_apply_size()


func _apply_size() -> void:
	var s := LARGE if large else SMALL
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE)
	offset_left = -20.0 - s   # sits under the gold counter
	offset_right = -20.0
	offset_top = 84.0
	offset_bottom = 84.0 + s + CAPTION_H
	for n in get_children():
		if n is Control:
			(n as Control).size = Vector2(s, s + (CAPTION_H if n == _over else 0.0))
	_cam.zoom = Vector2.ONE * LARGE / (VIEW_LARGE if large else VIEW_SMALL)


func _process(delta: float) -> void:
	if not is_instance_valid(player):
		return
	_t += delta
	_cam.global_position = player.global_position
	if player.get("velocity") is Vector2 and (player.get("velocity") as Vector2).length() > 10.0:
		_face = (player.get("velocity") as Vector2).normalized()
	_over.queue_redraw()


func _draw_overlay() -> void:
	var s := LARGE if large else SMALL
	var c := Vector2(s, s) * 0.5
	var r := s * 0.5
	_over.draw_arc(c, r + 3.0, 0.0, TAU, 72, Color(SystemInterface.BLUE, 0.25), 6.0, true)
	_over.draw_arc(c, r - 1.0, 0.0, TAU, 72, SystemInterface.BLUE, 2.0, true)
	_over.draw_string(SystemInterface.FONT, Vector2(c.x - 4.0, 16.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, SystemInterface.MUTED)

	if target.is_valid():   # objective: diamond at its spot, or on the rim if off-map
		var tgt: Vector2 = target.call()
		if tgt != Vector2.INF:
			var m := (tgt - player.global_position) * (s / (VIEW_LARGE if large else VIEW_SMALL))
			if m.length() > r - 10.0:
				m = m.normalized() * (r - 10.0)
			var p := c + m
			_over.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -7), p + Vector2(6, 0), p + Vector2(0, 7), p + Vector2(-6, 0)]), SystemInterface.GOLD)

	if points.is_valid():   # landmarks (buildings, exits) that fit on the map
		for poi: Array in points.call():
			var q := c + ((poi[0] as Vector2) - player.global_position) * (s / (VIEW_LARGE if large else VIEW_SMALL))
			if q.distance_to(c) < r - 8.0:
				_over.draw_circle(q, 4.5, Color(0.05, 0.08, 0.12))
				_over.draw_circle(q, 3.0, poi[1])

	# Player: pulsing ring + facing arrow, always at the centre.
	var pulse := fposmod(_t, 1.4) / 1.4
	_over.draw_arc(c, 8.0 + 12.0 * pulse, 0.0, TAU, 32, Color(1, 1, 1, 0.8 * (1.0 - pulse)), 2.0, true)
	var d := _face
	var o := d.orthogonal()
	var tri := PackedVector2Array([c + d * 11.0, c - d * 7.0 + o * 7.0, c - d * 3.0, c - d * 7.0 - o * 7.0])
	_over.draw_colored_polygon(tri, Color(1.0, 0.35, 0.3))
	_over.draw_polyline(tri + PackedVector2Array([tri[0]]), Color.WHITE, 1.5, true)

	var name_w := SystemInterface.FONT.get_string_size(location.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 13).x
	_over.draw_string(SystemInterface.FONT, Vector2(c.x - name_w * 0.5, s + 18.0), location.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 13, SystemInterface.LIGHT_GOLD)
	var pos := player.global_position / TILE_PX
	var coords := "X %d   Y %d   [M] %s" % [int(pos.x), int(pos.y), "Shrink" if large else "Enlarge"]
	var cw := SystemInterface.FONT.get_string_size(coords, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 11).x
	_over.draw_string(SystemInterface.FONT, Vector2(c.x - cw * 0.5, s + 36.0), coords, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 11, SystemInterface.MUTED)
