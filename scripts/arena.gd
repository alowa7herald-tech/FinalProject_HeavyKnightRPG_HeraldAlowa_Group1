extends Node2D
## Royal Arena (post-game): endless waves of Royal Knights in the castle hall.
## Every 5th wave adds a Captain. Best wave is kept in TutorialState checkpoint "arena".

const BACKDROP_TEX: Texture2D = preload("res://assets/castle/castle_hall.jpg")
const ROYAL_KNIGHT_SCENE: PackedScene = preload("res://scenes/royal_knight.tscn")
const MUSIC := "res://assets/audio/music/forest_ambience.ogg"
const ROOM_W := 1280.0
const ROOM_H := 852.5
const SPAWN_SOUTH := Vector2(640.0, 720.0)
const EXIT_DOOR_POS := Vector2(640.0, 792.0)
const SPAWNS: Array[Vector2] = [
	Vector2(200, 300), Vector2(1080, 300), Vector2(640, 280),
	Vector2(200, 500), Vector2(1080, 500), Vector2(640, 480),
]

var _world: Node2D
var _player: CharacterBody2D
var _ui: SystemInterface
var _alive: Array[RoyalKnight] = []
var _wave := 0


func _ready() -> void:
	var bg := Sprite2D.new()
	bg.texture = BACKDROP_TEX
	bg.centered = false
	bg.scale = Vector2(1.25, 1.25)
	bg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	bg.z_index = -10
	add_child(bg)
	_world = Node2D.new()
	_world.name = "World"
	_world.y_sort_enabled = true
	add_child(_world)
	FieldArea.add_tint(self, Color(1.0, 0.9, 0.9), "ArenaTint")
	_build_walls()

	_player = FieldArea.build_player(_world, SPAWN_SOUTH, Rect2(0.0, 0.0, ROOM_W, ROOM_H))
	var combat := FieldArea.build_combat(_player, SPAWN_SOUTH)
	_ui = FieldArea.build_interface(self, _player, combat, "Royal Arena", Callable(self, "_map_points"))
	_build_exit()
	Ruche.spawn_if_joined(_world, _player)
	GameSettings.play_music(MUSIC, 2.0)
	_ui.toast("ROYAL ARENA", "Endless waves. Best wave: %d. Falling restarts the run; the south door leaves safely." % TutorialState.get_checkpoint("arena"), 6.0)
	await get_tree().create_timer(3.0).timeout
	_next_wave()


func _build_walls() -> void:
	var body := StaticBody2D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	for r in [Rect2(0, 0, ROOM_W, 218), Rect2(0, ROOM_H - 64, ROOM_W, 64), Rect2(0, 0, 108, ROOM_H), Rect2(ROOM_W - 108, 0, 108, ROOM_H)]:
		var cs := CollisionShape2D.new()
		var box := RectangleShape2D.new()
		box.size = r.size
		cs.shape = box
		cs.position = r.position + r.size * 0.5
		body.add_child(cs)


func _build_exit() -> void:
	var door := Area2D.new()
	door.set_script(preload("res://scripts/village_gate.gd"))
	door.set("target_scene", "res://scenes/village.tscn")
	door.set("destination", "Brackenfall Village")
	door.set("needs_tutorial", false)
	_world.add_child(door)
	door.position = EXIT_DOOR_POS


func _next_wave() -> void:
	if not is_inside_tree():
		return
	_wave += 1
	var count := mini(2 + _wave / 2, 8)
	for i in count:
		_spawn_knight(false, SPAWNS[i % SPAWNS.size()])
	if _wave % 5 == 0:
		_spawn_knight(true, Vector2(640.0, 300.0))
	_ui.set_objective("Arena Wave %d" % _wave, _target_pos)
	_ui.toast("WAVE %d" % _wave, "%d enemies incoming." % _alive.size(), 3.0)


func _target_pos() -> Vector2:
	for k in _alive:
		if is_instance_valid(k):
			return k.global_position
	return EXIT_DOOR_POS


func _spawn_knight(captain: bool, at: Vector2) -> void:
	var k := ROYAL_KNIGHT_SCENE.instantiate() as RoyalKnight
	k.is_captain = captain
	k.mob_name = "Arena Captain" if captain else "Arena Knight"
	k.max_hp = (90 + 15 * _wave) * (2 if captain else 1)
	k.damage = (40 + 4 * _wave) * (2 if captain else 1)
	k.exp_reward = 55 + 5 * _wave
	k.gold_reward = 18 + 3 * _wave
	k.aggro_range = 900.0
	k.home_pos = at
	k.position = at
	k.died.connect(_on_knight_died)
	_world.add_child(k)
	_alive.append(k)


func _on_knight_died(mob: Node) -> void:
	_alive.erase(mob)
	if not _alive.is_empty():
		_ui.update_objective("Arena Wave %d (%d left)" % [_wave, _alive.size()])
		return
	SaveManager.add_gold(25 * _wave)   # wave-clear bonus
	if _wave > TutorialState.get_checkpoint("arena"):
		TutorialState.set_checkpoint("arena", _wave)
	SaveManager.save_game()
	_ui.toast("WAVE %d CLEARED" % _wave, "+%d gold. Next wave in 5 seconds." % (25 * _wave), 4.0)
	await get_tree().create_timer(5.0).timeout
	_next_wave()


func _map_points() -> Array:
	return [[EXIT_DOOR_POS, Color(0.5, 0.9, 0.55)]]
