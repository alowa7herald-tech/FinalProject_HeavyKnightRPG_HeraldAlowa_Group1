extends Node2D
## Castle Guard Hall — uses the pixel-art castle_hall.jpg backdrop and plays
## the castle_entry.ogv cutscene when stepping through the throne-room door.
## Five Royal Knights (4 guards + 1 Royal Captain) guard the hall; defeating all
## of them unseals the north double doors to the King's Throne Room.

const BACKDROP_TEX: Texture2D = preload("res://assets/castle/castle_hall.jpg")
const ROYAL_KNIGHT_SCENE: PackedScene = preload("res://scenes/royal_knight.tscn")
const MUSIC_HALL := "res://assets/audio/music/forest_ambience.ogg"

const BACKDROP_SCALE := 1.25
const ROOM_W := 1024.0 * BACKDROP_SCALE   # 1280.0
const ROOM_H := 682.0 * BACKDROP_SCALE    # 852.5

const SPAWN_SOUTH := Vector2(640.0, 720.0)
const THRONE_DOOR_POS := Vector2(640.0, 224.0)
const EXIT_DOOR_POS := Vector2(640.0, 792.0)

var _world: Node2D
var _player: CharacterBody2D
var _combat: KnightCombat
var _ui: SystemInterface
var _throne_door: Area2D
var _guards: Array[RoyalKnight] = []
var _guards_total := 5
var _guards_dead := 0
var _t := 0.0


func _ready() -> void:
	var bg := Sprite2D.new()
	bg.name = "CastleHallBackdrop"
	bg.texture = BACKDROP_TEX
	bg.centered = false
	bg.scale = Vector2(BACKDROP_SCALE, BACKDROP_SCALE)
	bg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	bg.z_index = -10
	add_child(bg)

	_world = Node2D.new()
	_world.name = "World"
	_world.y_sort_enabled = true
	add_child(_world)

	FieldArea.add_tint(self, Color(0.95, 0.94, 0.98), "HallTint")
	_build_walls_and_pillars()

	_player = FieldArea.build_player(_world, SPAWN_SOUTH, Rect2(0.0, 0.0, ROOM_W, ROOM_H))
	_combat = FieldArea.build_combat(_player, SPAWN_SOUTH)
	_ui = FieldArea.build_interface(self, _player, _combat, "Royal Castle — Guard Hall", Callable(self, "_map_points"))

	_build_doors()
	_spawn_guards()
	Ruche.spawn_if_joined(_world, _player)

	GameSettings.play_music(MUSIC_HALL, 2.0)
	_fade_in()
	if not TutorialState.is_done("castle_guards_cleared"):
		_ui.set_objective("Defeat the Castle Guards (0/%d)" % _guards_total, func() -> Vector2: return THRONE_DOOR_POS)
		_ui.toast(
			"CASTLE GUARD HALL",
			"Five Royal Knights block the way to the Throne Room. Defeat them all to break the royal seal!",
			4.5
		)


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _build_walls_and_pillars() -> void:
	var bodies := StaticBody2D.new()
	bodies.name = "HallBounds"
	bodies.collision_layer = 1
	bodies.collision_mask = 0
	add_child(bodies)

	var rects := [
		Rect2(0.0, 0.0, ROOM_W, 218.0),          # north wall + stained-glass windows
		Rect2(0.0, ROOM_H - 64.0, ROOM_W, 64.0), # south wall
		Rect2(0.0, 0.0, 108.0, ROOM_H),          # west wall
		Rect2(ROOM_W - 108.0, 0.0, 108.0, ROOM_H), # east wall
		# 4 stone pillars flanking the crimson carpet
		Rect2(342.0, 298.0, 66.0, 62.0),
		Rect2(872.0, 298.0, 66.0, 62.0),
		Rect2(342.0, 554.0, 66.0, 62.0),
		Rect2(872.0, 554.0, 66.0, 62.0),
	]
	for rdef in rects:
		var r: Rect2 = rdef
		var cs := CollisionShape2D.new()
		var box := RectangleShape2D.new()
		box.size = r.size
		cs.shape = box
		cs.position = r.position + r.size * 0.5
		bodies.add_child(cs)


func _build_doors() -> void:
	var unlocked := TutorialState.is_done("castle_guards_cleared")

	_throne_door = Area2D.new()
	_throne_door.set_script(preload("res://scripts/village_gate.gd"))
	_throne_door.name = "ThroneRoomDoor"
	_throne_door.set("target_scene", "res://scenes/throne_room.tscn")
	_throne_door.set("destination", "King's Throne Room")
	_throne_door.set("needs_tutorial", false)
	_throne_door.set("enabled", unlocked)
	_throne_door.set("locked_text", "Throne Doors Sealed - Defeat the Castle Guards (0/%d)" % _guards_total)
	_throne_door.set("cutscene_video_path", "res://assets/castle/castle_entry.ogv")
	_throne_door.set("cutscene_once_flag", "throne_door_cutscene_played")
	_world.add_child(_throne_door)
	_throne_door.position = THRONE_DOOR_POS

	var exit_door := Area2D.new()
	exit_door.set_script(preload("res://scripts/village_gate.gd"))
	exit_door.name = "ForestExitDoor"
	exit_door.set("target_scene", "res://scenes/forest.tscn")
	exit_door.set("destination", "Whispering Woods")
	exit_door.set("needs_tutorial", false)
	exit_door.set("enabled", true)
	exit_door.entering.connect(func() -> void:
		GameSettings.returning_from_castle = true
	)
	_world.add_child(exit_door)
	exit_door.position = EXIT_DOOR_POS


func _spawn_guards() -> void:
	if TutorialState.is_done("castle_guards_cleared"):
		_ui.set_objective("Enter the King's Throne Room", func() -> Vector2: return THRONE_DOOR_POS)
		return

	var specs := [
		{"pos": Vector2(510.0, 605.0), "captain": false, "name": "Castle Vanguard"},
		{"pos": Vector2(770.0, 605.0), "captain": false, "name": "Castle Vanguard"},
		{"pos": Vector2(490.0, 405.0), "captain": false, "name": "Royal Sentinel"},
		{"pos": Vector2(790.0, 405.0), "captain": false, "name": "Royal Sentinel"},
		{"pos": Vector2(640.0, 295.0), "captain": true,  "name": "Captain of the Guard"},
	]
	_guards_total = specs.size()
	_guards_dead = 0

	for spec in specs:
		var k := ROYAL_KNIGHT_SCENE.instantiate() as RoyalKnight
		k.is_captain = bool(spec["captain"])
		k.mob_name = str(spec["name"])
		k.max_hp = 185 if k.is_captain else 115
		k.damage = 70 if k.is_captain else 50
		k.patrol_radius = 60.0
		k.aggro_range = 340.0
		k.home_pos = spec["pos"]
		k.position = spec["pos"]
		k.died.connect(_on_guard_died)
		_world.add_child(k)
		_guards.append(k)


func _on_guard_died(_mob: Node) -> void:
	_guards_dead += 1
	if _guards_dead < _guards_total:
		_throne_door.call(
			"set_locked_text",
			"Throne Doors Sealed - Defeat the Castle Guards (%d/%d)" % [_guards_dead, _guards_total]
		)
		_ui.update_objective("Defeat the Castle Guards (%d/%d)" % [_guards_dead, _guards_total])
		return

	TutorialState.mark_done("castle_guards_cleared")
	_throne_door.call("set_enabled", true)
	_ui.set_objective("Enter the King's Throne Room", func() -> Vector2: return THRONE_DOOR_POS)
	_ui.toast(
		"THRONE DOORS UNSEALED",
		"All Castle Guards defeated! Step before the north grand doors and press E to confront the King.",
		5.5
	)
	GameSettings.play_sfx("res://assets/audio/sfx/awakening_reveal.wav", 0.0)


func _map_points() -> Array:
	return [
		[THRONE_DOOR_POS, Color(1.0, 0.85, 0.3)],
		[EXIT_DOOR_POS, Color(0.5, 0.9, 0.55)],
	]


func _fade_in() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	var black := ColorRect.new()
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	black.color = Color(0, 0, 0, 1)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(black)
	var tw := create_tween()
	tw.tween_property(black, "color:a", 0.0, 0.55)
	tw.tween_callback(layer.queue_free)


func _draw() -> void:
	var seal_open := TutorialState.is_done("castle_guards_cleared") or _guards_dead >= _guards_total
	var pulse := 0.5 + 0.35 * sin(_t * 4.0)
	if not seal_open:
		draw_circle(Vector2(640.0, 186.0), 15.0, Color(0.95, 0.25, 0.25, pulse * 0.4))
		draw_arc(Vector2(640.0, 186.0), 17.0, 0.0, TAU, 24, Color(1.0, 0.38, 0.3, pulse), 2.5)
	else:
		draw_circle(Vector2(640.0, 206.0), 26.0, Color(1.0, 0.85, 0.35, pulse * 0.35))
