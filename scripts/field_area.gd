class_name FieldArea
extends RefCounted
## Shared scaffolding for playable field scenes.
##
## village.gd, cemetery.gd and dungeon.gd each used to hand-build the same
## player + foot collider + camera + KnightCombat + SystemInterface stack. Two
## areas have already drifted (the village locks offence, the cemetery sets its
## own base defence); this is the one place those steps live so the next area
## cannot drift again.
##
## New areas should look like:
##     player = FieldArea.build_player(self, SPAWN, Rect2(0, 0, W, H))
##     combat = FieldArea.build_combat(player, SPAWN)
##     ui = FieldArea.build_interface(self, player, combat, "Area Name")

const PLAYER_SCENE: PackedScene = preload("res://scenes/player.tscn")
## Heavy Knight class defence, the number the forest tutorial also uses.
const HEAVY_KNIGHT_DEFENSE := 12
const FOOT_SIZE := Vector2(28, 16)


static func build_player(host: Node2D, spawn: Vector2, camera_limits := Rect2()) -> CharacterBody2D:
	var player := PLAYER_SCENE.instantiate() as CharacterBody2D
	player.name = "Player"
	player.position = spawn
	host.add_child(player)

	var foot_node := player.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if foot_node != null:
		var feet := RectangleShape2D.new()
		feet.size = FOOT_SIZE
		foot_node.shape = feet
		foot_node.scale = Vector2.ONE
		foot_node.position = Vector2(0, 25)

	var camera := Camera2D.new()
	camera.name = "FieldCamera"
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 7.0
	if camera_limits.size != Vector2.ZERO:
		camera.limit_left = int(camera_limits.position.x)
		camera.limit_top = int(camera_limits.position.y)
		camera.limit_right = int(camera_limits.end.x)
		camera.limit_bottom = int(camera_limits.end.y)
	player.add_child(camera)
	camera.make_current()
	camera.reset_smoothing()
	return player


static func build_combat(player: CharacterBody2D, respawn: Vector2) -> KnightCombat:
	player.set("base_defense", HEAVY_KNIGHT_DEFENSE)
	player.call("recalculate_stats")
	var combat := KnightCombat.new()
	combat.name = "KnightCombat"
	player.add_child(combat)
	combat.respawn_position = respawn
	return combat


static func build_interface(host: Node, player: CharacterBody2D, combat: KnightCombat,
		location: String, map_points := Callable()) -> SystemInterface:
	var ui := SystemInterface.new()
	ui.name = "SystemInterface"
	ui.location_name = location
	host.add_child(ui)
	ui.setup(player, combat)
	ui.hotkeys_enabled = true
	if map_points.is_valid():
		ui.set_map_points(map_points)
	host.get_tree().call_group("player_status_hud", "hide_hud")
	return ui


## Convenience for the "night air" tint both later areas use.
static func add_tint(host: Node, color: Color, tint_name := "WorldTint") -> CanvasModulate:
	var tint := CanvasModulate.new()
	tint.name = tint_name
	tint.color = color
	host.add_child(tint)
	return tint


## Warm lamp glow for a lantern prop. Caller sets .energy from WorldClock (0 by day).
static func add_lamp_light(parent: Node2D, at: Vector2, radius := 2.6) -> PointLight2D:
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.82, 0.48, 1.0))
	g.set_color(1, Color(1.0, 0.6, 0.25, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 128
	tex.height = 128
	var light := PointLight2D.new()
	light.texture = tex
	light.position = at
	light.texture_scale = radius
	light.color = Color(1.0, 0.85, 0.55)
	light.energy = 0.0
	parent.add_child(light)
	return light
