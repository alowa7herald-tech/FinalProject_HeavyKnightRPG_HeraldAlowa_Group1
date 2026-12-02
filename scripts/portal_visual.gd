class_name PortalVisual
extends RefCounted
## Builds animated 24-frame swirling portal visuals and plays a collapse
## disappear animation when a cleared dungeon/cemetery portal closes.

const FRAME_W := 48
const FRAME_H := 56
const FRAME_COUNT := 24


static func attach(
	gate: Node2D,
	sheet_path: String,
	glow_color: Color,
	portal_scale: float = 2.4,
	frame_size: Vector2i = Vector2i(FRAME_W, FRAME_H),
	unshaded_sprite: bool = true,
	solid_size: Vector2 = Vector2(52.0, 22.0),
	solid_offset: Vector2 = Vector2(0.0, -4.0),
	glow_scale_mult: float = 1.0,
	sprite_offset_y: float = -34.0,
	cols: int = FRAME_COUNT,
	show_shadow: bool = true
) -> AnimatedSprite2D:
	var tex: Texture2D = load(sheet_path)
	var sf := SpriteFrames.new()
	sf.add_animation(&"swirl")
	sf.set_animation_speed(&"swirl", 18.0)
	sf.set_animation_loop(&"swirl", true)
	for i in FRAME_COUNT:
		var col_idx := i % cols
		var row_idx := i / cols
		var at := AtlasTexture.new()
		at.atlas = tex
		at.region = Rect2(col_idx * frame_size.x, row_idx * frame_size.y, frame_size.x, frame_size.y)
		sf.add_frame(&"swirl", at)

	var add_mat := CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	add_mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED

	var grad := Gradient.new()
	grad.colors = PackedColorArray([
		Color(glow_color.r, glow_color.g, glow_color.b, 0.72),
		Color(glow_color.r, glow_color.g, glow_color.b, 0.22),
		Color(glow_color.r, glow_color.g, glow_color.b, 0.0),
	])
	grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	var gtex := GradientTexture2D.new()
	gtex.gradient = grad
	gtex.fill = GradientTexture2D.FILL_RADIAL
	gtex.fill_from = Vector2(0.5, 0.5)
	gtex.fill_to = Vector2(0.5, 0.0)
	gtex.width = 64
	gtex.height = 64

	# Soft ground shadow so upright portals sit firmly on the terrain
	if show_shadow:
		var shadow := Sprite2D.new()
		shadow.name = "PortalShadow"
		var sgrad := Gradient.new()
		sgrad.colors = PackedColorArray([Color(0, 0, 0, 0.42), Color(0, 0, 0, 0.0)])
		sgrad.offsets = PackedFloat32Array([0.0, 1.0])
		var stex := GradientTexture2D.new()
		stex.gradient = sgrad
		stex.fill = GradientTexture2D.FILL_RADIAL
		stex.fill_from = Vector2(0.5, 0.5)
		stex.fill_to = Vector2(0.5, 0.0)
		stex.width = 64
		stex.height = 32
		shadow.texture = stex
		var sw := solid_size.x if solid_size.x > 0.0 else 72.0
		var sh := solid_size.y if solid_size.y > 0.0 else 28.0
		shadow.scale = Vector2(maxf(1.2, sw / 36.0), maxf(0.65, sh / 22.0))
		shadow.position = solid_offset + Vector2(0.0, 4.0)
		shadow.z_index = 0
		gate.add_child(shadow)

	var glow := Sprite2D.new()
	glow.name = "PortalGlow"
	glow.texture = gtex
	glow.material = add_mat
	glow.scale = Vector2(2.2, 2.8) * (portal_scale / 2.4) * glow_scale_mult
	glow.position = Vector2(0.0, sprite_offset_y)
	glow.z_index = 1
	gate.add_child(glow)

	var spr := AnimatedSprite2D.new()
	spr.name = "PortalSprite"
	spr.sprite_frames = sf
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if unshaded_sprite:
		var unshaded := CanvasItemMaterial.new()
		unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		spr.material = unshaded
	spr.scale = Vector2.ONE * portal_scale
	spr.position = Vector2(0.0, sprite_offset_y)
	spr.z_index = 2
	gate.add_child(spr)
	spr.play(&"swirl")

	# Solid collision footprint so the player cannot walk through the portal
	if solid_size != Vector2.ZERO:
		var body := StaticBody2D.new()
		body.name = "PortalSolid"
		body.collision_layer = 1
		body.collision_mask = 0
		var col := CollisionShape2D.new()
		col.name = "CollisionShape2D"
		var rect := RectangleShape2D.new()
		rect.size = solid_size
		col.shape = rect
		col.position = solid_offset
		body.add_child(col)
		gate.add_child(body)

	return spr


static func play_disappear(gate: Area2D, label: Control, glow_color: Color) -> void:
	if not is_instance_valid(gate):
		return
	if gate.has_method("set_enabled"):
		gate.call("set_enabled", false)
	gate.set_deferred("monitoring", false)
	var solid_col := gate.get_node_or_null("PortalSolid/CollisionShape2D") as CollisionShape2D
	if solid_col != null:
		solid_col.set_deferred("disabled", true)
	var prompt_node := gate.get("_prompt") as CanvasItem
	if prompt_node != null:
		prompt_node.visible = false

	var spr := gate.get_node_or_null("PortalSprite") as AnimatedSprite2D
	var glow := gate.get_node_or_null("PortalGlow") as Sprite2D
	var shadow := gate.get_node_or_null("PortalShadow") as Sprite2D

	SystemInterface.play_sfx(gate, "raana_appear")

	# Expanding collapse ring
	var ring := KnightCombat.ArcFx.new()
	ring.angle = 0.0
	ring.half = PI
	ring.reach = 95.0
	ring.color = glow_color
	ring.position = Vector2(0.0, -34.0)
	gate.add_child(ring)
	var rt := ring.create_tween()
	rt.tween_property(ring, "p", 1.0, 0.7)
	rt.tween_callback(ring.queue_free)

	var t := gate.create_tween()
	if spr != null:
		spr.speed_scale = 3.2
		var base_scale := spr.scale
		t.tween_property(spr, "scale", base_scale * 1.18, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		t.tween_property(spr, "scale", Vector2(0.0, base_scale.y * 1.45), 0.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		t.parallel().tween_property(spr, "modulate:a", 0.0, 0.45)
	if glow != null:
		t.parallel().tween_property(glow, "scale", glow.scale * 1.5, 0.2)
		t.parallel().tween_property(glow, "modulate:a", 0.0, 0.55).set_delay(0.12)
	if shadow != null:
		t.parallel().tween_property(shadow, "modulate:a", 0.0, 0.45)
	if is_instance_valid(label):
		t.parallel().tween_property(label, "modulate:a", 0.0, 0.45)
		t.tween_callback(label.queue_free)
	t.tween_callback(gate.queue_free)
