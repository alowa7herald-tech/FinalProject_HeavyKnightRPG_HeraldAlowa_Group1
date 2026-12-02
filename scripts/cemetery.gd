@tool
extends Node2D
## HOLLOWMERE CEMETERY — the guild's E-rank promotion raid.
##
## The next chapter after Brackenfall's delivery contract, taken from the anime's
## first guild quest: the dead have risen around the old cemetery on the east
## road, and a Ghoul Head is raising them. Elymas clears the ghouls, destroys
## the Head, and returns to Guildmaster Roderic to be promoted.
##
## The scene is built in code (ground, headstones, crypt and walls are drawn by
## _draw, the fight uses the same KnightCombat, SystemInterface and Mob scripts
## as the rest of the game), so scenes/cemetery.tscn only holds this script.

const MOB_SCENE: PackedScene = preload("res://scenes/mob.tscn")
const GRASS: Texture2D = preload("res://assets/forest/grass_0.png")
const DIRT: Texture2D = preload("res://assets/forest/dirt_0.png")
const DEAD_TREE: Texture2D = preload("res://assets/forest/dead_tree.png")
const ROCK: Texture2D = preload("res://assets/forest/rock_1.png")
## Hollowmere has its own night graveyard bed and raid theme — not the forest's
## day ambience, and not the rain cinematic borrowed from the awakening scene.
const MUSIC := "res://assets/audio/music/cemetery_ambience.wav"
const MUSIC_BOSS := "res://assets/audio/music/cemetery_boss.wav"

## Shared with village.gd, which reads it back for the promotion.
const CLEARED_FLAG := "cemetery_cleared"
const RAID_CHECKPOINT := "raid"

const CELL := 64
const COLS := 22
const ROWS := 15
const MAP := Vector2(COLS * CELL, ROWS * CELL)
const SPAWN := Vector2(MAP.x * 0.5, MAP.y - 200.0)
const EXIT_POS := Vector2(MAP.x * 0.5, MAP.y - 45.0)
const CRYPT_POS := Vector2(MAP.x * 0.5, 120.0)
const BOSS_FEET := Vector2(MAP.x * 0.5, 265.0)

const GHOUL_FEET := [
	Vector2(MAP.x * 0.5 - 285.0, 565.0),
	Vector2(MAP.x * 0.5 + 285.0, 565.0),
	Vector2(MAP.x * 0.5 - 95.0, 440.0),
]

var player: CharacterBody2D
var combat: KnightCombat
var ui: SystemInterface

var _ghouls_left := 0
var _boss: Mob
var _done := false


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	_build_player()
	_build_walls()
	_scatter_trees()
	_build_prop_collisions()
	_build_interface()
	_build_exit()
	queue_redraw()

	var already_cleared := TutorialState.is_done(CLEARED_FLAG)
	if already_cleared:
		ui.toast("HOLLOWMERE CEMETERY",
			"The graves are quiet. The guild's promotion raid is already recorded on your name.",
			7.0)
		_set_objective("Return to Brackenfall and report to Guildmaster Roderic", _exit_pos)
	else:
		_spawn_ghouls()
		ui.toast("HOLLOWMERE CEMETERY",
			"RAID QUEST  //  PROMOTION EXAM\n\nThe dead walk between the graves and a Ghoul Head leads them. Clear the ghouls, then destroy the Head.\n\nWatch the red \"!\" before a strike: guard it, block it, or step out of range.",
			11.0, Color(0.85, 0.55, 0.45))
		_set_objective("Put the ghouls to rest (0/%d)" % GHOUL_FEET.size(), _nearest_ghoul)
	GameSettings.play_music(MUSIC, 2.0)


func _exit_tree() -> void:
	if is_instance_valid(PlayerStatusHUD):
		PlayerStatusHUD.show_hud()


# ---------------------------------------------------------------------------
# Player, camera, interface
# ---------------------------------------------------------------------------

func _build_player() -> void:
	player = FieldArea.build_player(self, SPAWN, Rect2(Vector2.ZERO, MAP))


func _build_interface() -> void:
	SaveManager.apply_player_state(player)
	combat = FieldArea.build_combat(player, SPAWN)
	ui = FieldArea.build_interface(self, player, combat, "Hollowmere Cemetery", Callable(_map_points))
	FieldArea.add_tint(self, Color(0.72, 0.79, 0.92), "NightTint")
	Ruche.spawn_if_joined(self, player)



func _map_points() -> Array:
	return [
		[EXIT_POS, SystemInterface.BLUE],
		[CRYPT_POS, Color(0.8, 0.75, 0.62)],
	]


# ---------------------------------------------------------------------------
# The raid
# ---------------------------------------------------------------------------

func _spawn_ghouls() -> void:
	_ghouls_left = GHOUL_FEET.size()
	for i in GHOUL_FEET.size():
		var feet: Vector2 = GHOUL_FEET[i]
		var ghoul := _make_mob(feet)
		ghoul.mob_name = "Ghoul"
		ghoul.classification = "Undead"
		ghoul.mob_level = 5
		ghoul.threat = "Medium"
		ghoul.max_hp = 70
		ghoul.damage = 50
		ghoul.defense = 2
		ghoul.exp_reward = 60
		ghoul.move_speed = 62.0
		ghoul.aggro_range = 330.0
		ghoul.body_scale = 1.0
		ghoul.body_color = Color(0.55, 0.62, 0.52)
		ghoul.hp = ghoul.max_hp
		ghoul.drops = [
			{"item": "grave_dust", "chance": 0.9, "min": 1, "max": 2},
			{"item": "ghoul_fang", "chance": 0.45, "min": 1, "max": 1},
			{"item": "health_potion", "chance": 0.35, "min": 1, "max": 1},
		]
		ghoul.died.connect(_on_ghoul_died)
		ghoul.died.connect(combat.on_mob_died)

	_boss = _make_mob(BOSS_FEET, "demon")
	_boss.mob_name = "Ghoul Head"
	_boss.classification = "Undead  //  Raid Boss"
	_boss.mob_level = 9
	_boss.threat = "High"
	_boss.max_hp = 220
	_boss.damage = 70
	_boss.defense = 4
	_boss.exp_reward = 260
	_boss.move_speed = 48.0
	_boss.attack_range = 54.0
	_boss.windup_time = 0.9
	_boss.aggro_range = 420.0
	_boss.body_scale = 1.75
	_boss.body_color = Color(0.42, 0.5, 0.45)
	_boss.sfx_set = "ghoulhead"   # the raid boss does not use ghoul voices
	_boss.hp = _boss.max_hp
	_boss.drops = [
		{"item": "ghoul_fang", "chance": 1.0, "min": 2, "max": 3},
		{"item": "grave_dust", "chance": 1.0, "min": 2, "max": 4},
		{"item": "health_potion", "chance": 1.0, "min": 1, "max": 2},
	]
	_boss.ai_paused = true   # it sleeps until its ghouls are gone
	_boss.died.connect(_on_boss_died)
	_boss.died.connect(combat.on_mob_died)


func _make_mob(feet: Vector2, mob_kind: String = "ghoul") -> Mob:
	var mob := MOB_SCENE.instantiate() as Mob
	mob.kind = mob_kind
	add_child(mob)
	mob.global_position = feet - Vector2(0.0, Mob.FOOT)
	return mob


func _on_ghoul_died(_mob: Mob) -> void:
	_ghouls_left = maxi(0, _ghouls_left - 1)
	SystemInterface.play_sfx(self, "monster_defeat")
	if _ghouls_left > 0:
		ui.update_objective("Put the ghouls to rest (%d/%d)" % [
			GHOUL_FEET.size() - _ghouls_left, GHOUL_FEET.size()])
		return
	_set_objective("Destroy the Ghoul Head", _boss_pos)
	if is_instance_valid(_boss):
		_boss.ai_paused = false
		GameSettings.play_music(MUSIC_BOSS, 2.0)
		ui.toast("RAID QUEST",
			"Ghoul Head awakened.\n\nA Level %d undead rises behind the graves. Its blows hit hard: guard, then answer with Heavy Swing." % _boss.mob_level,
			8.0, Color(1.0, 0.55, 0.4))


func _on_boss_died(_mob: Mob) -> void:
	if _done:
		return
	_done = true
	GameSettings.play_music(MUSIC, 3.0)
	SystemInterface.play_sfx(self, "monster_defeat")
	TutorialState.mark_done(CLEARED_FLAG)
	TutorialState.set_checkpoint(RAID_CHECKPOINT, 3)
	_set_objective("Return to Brackenfall and report to Guildmaster Roderic", _exit_pos)
	ui.toast("RAID QUEST COMPLETE",
		"Ghoul Head destroyed.\n\nHollowmere Cemetery is quiet again. Guildmaster Roderic has your E-rank promotion waiting in Brackenfall.",
		10.0, Color(0.55, 0.9, 0.55))


# ---------------------------------------------------------------------------
# World: ground, graves, walls, exit
# ---------------------------------------------------------------------------

func _draw() -> void:
	# Moonlit grass, then the old processional path.
	draw_texture_rect(GRASS, Rect2(Vector2.ZERO, MAP), true, Color(0.55, 0.6, 0.55))
	var path := PackedVector2Array([
		Vector2(MAP.x * 0.5, MAP.y),
		Vector2(MAP.x * 0.5 - 12.0, MAP.y - 260.0),
		Vector2(MAP.x * 0.5 + 6.0, 380.0),
		Vector2(MAP.x * 0.5, 190.0),
	])
	draw_polyline(path, Color(0.23, 0.2, 0.19), 104.0)
	draw_polyline(path, Color(0.33, 0.3, 0.26), 92.0)
	draw_texture_rect(DIRT, Rect2(Vector2.ZERO, MAP), true, Color(0.4, 0.38, 0.34, 0.12))

	_draw_graves()
	_draw_crypt()
	_draw_wall()


func _draw_graves() -> void:
	# A small, fixed set of graves keeps the combat lanes open.
	var grave_points := [
		Vector2(190.0, 390.0), Vector2(500.0, 390.0),
		Vector2(MAP.x - 190.0, 390.0), Vector2(190.0, 590.0),
		Vector2(MAP.x - 190.0, 590.0), Vector2(500.0, 740.0),
	]
	for i in grave_points.size():
		var tilt := -0.05 if i % 2 == 0 else 0.05
		_headstone(grave_points[i], tilt, i % 3 == 0)


func _headstone(pos: Vector2, tilt: float, cross: bool) -> void:
	var stone := Color(0.44, 0.46, 0.48)
	var edge := Color(0.24, 0.25, 0.27)
	draw_set_transform(pos, tilt, Vector2.ONE)
	draw_rect(Rect2(-13.0, -6.0, 26.0, 7.0), Color(0, 0, 0, 0.3))   # base shadow
	draw_rect(Rect2(-10.0, -30.0, 20.0, 26.0), stone)
	draw_rect(Rect2(-10.0, -30.0, 20.0, 26.0), edge, false, 1.5)
	draw_circle(Vector2(0.0, -30.0), 10.0, stone)
	draw_arc(Vector2(0.0, -30.0), 10.0, PI, TAU, 12, edge, 1.5)
	if cross:
		draw_line(Vector2(0.0, -36.0), Vector2(0.0, -16.0), edge, 2.0)
		draw_line(Vector2(-5.0, -30.0), Vector2(5.0, -30.0), edge, 2.0)
	else:
		draw_line(Vector2(-5.0, -22.0), Vector2(5.0, -22.0), edge, 1.2)
		draw_line(Vector2(-5.0, -18.0), Vector2(3.0, -18.0), edge, 1.2)
	# a thin moss line on the weathered side
	draw_line(Vector2(-9.0, -8.0), Vector2(-7.0, -26.0), Color(0.3, 0.42, 0.28, 0.7), 1.4)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_crypt() -> void:
	var stone := Color(0.36, 0.37, 0.4)
	var edge := Color(0.19, 0.2, 0.22)
	var c := CRYPT_POS
	draw_rect(Rect2(c.x - 150.0, c.y - 40.0, 300.0, 24.0), Color(0, 0, 0, 0.28))
	draw_rect(Rect2(c.x - 120.0, c.y - 150.0, 240.0, 150.0), stone)
	draw_rect(Rect2(c.x - 120.0, c.y - 150.0, 240.0, 150.0), edge, false, 3.0)
	# roof
	var roof := PackedVector2Array([
		c + Vector2(-140.0, -150.0), c + Vector2(0.0, -212.0),
		c + Vector2(140.0, -150.0), c + Vector2(120.0, -150.0),
		c + Vector2(0.0, -196.0), c + Vector2(-120.0, -150.0),
	])
	draw_colored_polygon(roof, Color(0.29, 0.3, 0.33))
	draw_polyline(PackedVector2Array([
		c + Vector2(-140.0, -150.0), c + Vector2(0.0, -212.0), c + Vector2(140.0, -150.0),
	]), edge, 3.0)
	# door
	draw_rect(Rect2(c.x - 34.0, c.y - 96.0, 68.0, 96.0), Color(0.08, 0.07, 0.08))
	draw_rect(Rect2(c.x - 34.0, c.y - 96.0, 68.0, 96.0), edge, false, 2.0)
	draw_arc(Vector2(c.x, c.y - 96.0), 34.0, PI, TAU, 18, edge, 2.0)
	# columns
	for sx in [-1.0, 1.0]:
		draw_rect(Rect2(c.x + sx * 96.0 - 9.0, c.y - 146.0, 18.0, 146.0), Color(0.42, 0.43, 0.46))
		draw_rect(Rect2(c.x + sx * 96.0 - 9.0, c.y - 146.0, 18.0, 146.0), edge, false, 1.5)
	# the name over the door
	draw_string(ThemeDB.fallback_font, c + Vector2(-96.0, -108.0), "HOLLOWMERE",
		HORIZONTAL_ALIGNMENT_CENTER, 192.0, 17, Color(0.78, 0.76, 0.66))


func _draw_wall() -> void:
	var band := Color(0.2, 0.2, 0.22)
	draw_rect(Rect2(0.0, 0.0, MAP.x, 26.0), band)
	draw_rect(Rect2(0.0, MAP.y - 26.0, MAP.x, 26.0), band)
	draw_rect(Rect2(0.0, 0.0, 26.0, MAP.y), band)
	draw_rect(Rect2(MAP.x - 26.0, 0.0, 26.0, MAP.y), band)


func _build_walls() -> void:
	var body := StaticBody2D.new()
	body.name = "Walls"
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	var rects := [
		[Vector2(MAP.x * 0.5, 13.0), Vector2(MAP.x, 26.0)],
		[Vector2(MAP.x * 0.5, MAP.y - 13.0), Vector2(MAP.x, 26.0)],
		[Vector2(13.0, MAP.y * 0.5), Vector2(26.0, MAP.y)],
		[Vector2(MAP.x - 13.0, MAP.y * 0.5), Vector2(26.0, MAP.y)],
		[Vector2(CRYPT_POS.x, CRYPT_POS.y - 60.0), Vector2(240.0, 120.0)],   # the crypt
	]
	for entry in rects:
		var pos: Vector2 = entry[0]
		var size: Vector2 = entry[1]
		var shape := CollisionShape2D.new()
		var box := RectangleShape2D.new()
		box.size = size
		shape.shape = box
		shape.position = pos
		body.add_child(shape)


func _scatter_trees() -> void:
	var spots := [
		Vector2(120.0, 180.0), Vector2(MAP.x - 120.0, 190.0),
		Vector2(95.0, 700.0),
	]
	for i in spots.size():
		var tree := Sprite2D.new()
		tree.texture = DEAD_TREE
		tree.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tree.centered = false
		tree.scale = Vector2(0.95, 0.95)
		tree.modulate = Color(0.75, 0.78, 0.8)
		add_child(tree)
		tree.position = spots[i] - Vector2(tree.texture.get_width() * 0.475, tree.texture.get_height() * 0.95)

	for i in 2:
		var rock := Sprite2D.new()
		rock.texture = ROCK
		rock.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		rock.centered = false
		rock.scale = Vector2(0.7, 0.7)
		rock.modulate = Color(0.8, 0.82, 0.85)
		add_child(rock)
		rock.position = Vector2(220.0 + i * 330.0, MAP.y - 150.0) - Vector2(rock.texture.get_width() * 0.35, rock.texture.get_height() * 0.7)


func _build_prop_collisions() -> void:
	# These collision boxes sit at the trunk/base of each visible prop.
	# The player can walk around tall artwork but cannot pass through its base.
	var tree_spots := [
		Vector2(120.0, 180.0), Vector2(MAP.x - 120.0, 190.0),
		Vector2(95.0, 700.0),
	]
	for i in tree_spots.size():
		_add_static_collision("TreeBlock_%d" % i, tree_spots[i] + Vector2(0.0, -5.0), Vector2(30.0, 24.0))
	for i in 2:
		var rock_pos := Vector2(220.0 + i * 330.0, MAP.y - 150.0)
		_add_static_collision("RockBlock_%d" % i, rock_pos + Vector2(0.0, -4.0), Vector2(42.0, 22.0))

	# Solid footprints for the drawn gravestones. Kept sparse to leave clear lanes.
	var grave_points := [
		Vector2(190.0, 390.0), Vector2(500.0, 390.0),
		Vector2(MAP.x - 190.0, 390.0), Vector2(190.0, 590.0),
		Vector2(MAP.x - 190.0, 590.0), Vector2(500.0, 740.0),
	]
	for i in grave_points.size():
		_add_static_collision("GraveBlock_%d" % i, grave_points[i] + Vector2(0.0, -7.0), Vector2(30.0, 22.0))


func _add_static_collision(collision_name: String, world_position: Vector2, size: Vector2) -> void:
	var body := StaticBody2D.new()
	body.name = collision_name
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = world_position
	var shape_node := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = size
	shape_node.shape = shape
	body.add_child(shape_node)
	add_child(body)


func _build_exit() -> void:
	var gate := Area2D.new()
	gate.set_script(preload("res://scripts/village_gate.gd"))
	gate.target_scene = "res://scenes/village.tscn"
	gate.destination = "Brackenfall Village"
	gate.needs_tutorial = false
	gate.entering.connect(func() -> void: GameSettings.returning_from_cemetery = true)
	add_child(gate)
	gate.position = EXIT_POS


# ---------------------------------------------------------------------------
# Objectives
# ---------------------------------------------------------------------------

func _set_objective(text: String, target := Callable()) -> void:
	ui.set_objective(text, target)


func _exit_pos() -> Vector2:
	return EXIT_POS


func _boss_pos() -> Vector2:
	return _boss.global_position if is_instance_valid(_boss) else BOSS_FEET


func _nearest_ghoul() -> Vector2:
	var best := Vector2.INF
	for node in get_tree().get_nodes_in_group("mobs"):
		var mob := node as Node2D
		if mob == null:
			continue
		var p := mob.global_position
		if best == Vector2.INF or p.distance_to(player.global_position) < best.distance_to(player.global_position):
			best = p
	return best if best != Vector2.INF else BOSS_FEET
