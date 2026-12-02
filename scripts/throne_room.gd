extends Node2D
## King's Throne Room — features a 5-beat royal entrance cutscene inspired by
## the pixel-art storyboard (crimson carpet approach with lined Royal Sentinels,
## facing King Aldric on his throne), followed by his multi-frame Battle Form
## transformation animation and boss battle.

const BACKDROP_TEX: Texture2D = preload("res://assets/castle/throne_room.jpg")
const ROYAL_KNIGHT_SCENE: PackedScene = preload("res://scenes/royal_knight.tscn")
const KING_BOSS_SCENE := preload("res://scripts/king_boss.gd")

const BACKDROP_SCALE := 1.25
const ROOM_W := 1024.0 * BACKDROP_SCALE   # 1280.0
const ROOM_H := 682.0 * BACKDROP_SCALE    # 852.5

const SPAWN_SOUTH := Vector2(640.0, 735.0)
const PLAYER_CUTSCENE_STOP := Vector2(640.0, 490.0)
const KING_THRONE_POS := Vector2(640.0, 255.0)
const KING_ARENA_POS := Vector2(640.0, 315.0)
const EXIT_DOOR_POS := Vector2(640.0, 785.0)
const MUSIC_BOSS := "res://assets/audio/music/forest_ambience.ogg"
const MENU_SCENE := "res://scenes/main_menu.tscn"
const ENDING_LINES: Array[String] = [
	"King Aldric falls, the crown rolling from his grasp across the cold stone.",
	"The throne room falls silent. The tyrant who cast out his own son is gone.",
	"The castle guards lower their blades. No one stands in the Heavy Knight's way.",
	"Cast out as unworthy, the prince returns as the kingdom's true guardian.",
]

var _world: Node2D
var _player: CharacterBody2D
var _combat: KnightCombat
var _ui: SystemInterface
var _king: KingBoss
var _exit_door: Area2D
var _sentinels: Array[RoyalKnight] = []
var _skip_requested := false


func _ready() -> void:
	# Draw the throne room backdrop cleanly underneath Y-sorted actors
	var bg := Sprite2D.new()
	bg.name = "ThroneRoomBackdrop"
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

	FieldArea.add_tint(self, Color(0.95, 0.93, 0.96), "ThroneTint")
	_build_walls_and_pillars()

	_player = FieldArea.build_player(_world, SPAWN_SOUTH, Rect2(0.0, 0.0, ROOM_W, ROOM_H))
	_combat = FieldArea.build_combat(_player, SPAWN_SOUTH)
	_ui = FieldArea.build_interface(self, _player, _combat, "Royal Castle — King's Throne Room", Callable(self, "_map_points"))

	_build_exit_door()
	Ruche.spawn_if_joined(_world, _player)

	if TutorialState.is_done("castle_king_defeated"):
		_exit_door.call("set_enabled", true)
		_ui.set_objective("Return to Castle Hall", func() -> Vector2: return EXIT_DOOR_POS)
		_fade_in()
		if not TutorialState.is_done("story_complete"):
			_run_ending()   # quit mid-ending last time: play it again
		return

	_spawn_king_and_sentinels()
	GameSettings.play_music(MUSIC_BOSS, 2.0)
	_fade_in()
	call_deferred("_run_cutscene_then_battle")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_accept") or (event is InputEventKey and event.pressed and event.keycode == KEY_SPACE):
		_skip_requested = true


func _build_walls_and_pillars() -> void:
	var bodies := StaticBody2D.new()
	bodies.name = "ThroneBounds"
	bodies.collision_layer = 1
	bodies.collision_mask = 0
	add_child(bodies)

	var rects := [
		Rect2(0.0, 0.0, ROOM_W, 232.0),         # north dais wall & throne backing
		Rect2(0.0, ROOM_H - 48.0, ROOM_W, 48.0),# south boundary
		Rect2(0.0, 0.0, 108.0, ROOM_H),         # west wall
		Rect2(ROOM_W - 108.0, 0.0, 108.0, ROOM_H), # east wall
		# 4 stone pillars flanking the nave
		Rect2(342.0, 285.0, 66.0, 62.0),
		Rect2(872.0, 285.0, 66.0, 62.0),
		Rect2(342.0, 505.0, 66.0, 62.0),
		Rect2(872.0, 505.0, 66.0, 62.0),
	]
	for rdef in rects:
		var r: Rect2 = rdef
		var cs := CollisionShape2D.new()
		var box := RectangleShape2D.new()
		box.size = r.size
		cs.shape = box
		cs.position = r.position + r.size * 0.5
		bodies.add_child(cs)


func _build_exit_door() -> void:
	_exit_door = Area2D.new()
	_exit_door.set_script(preload("res://scripts/village_gate.gd"))
	_exit_door.name = "HallReturnDoor"
	_exit_door.set("target_scene", "res://scenes/castle_hall.tscn")
	_exit_door.set("destination", "Castle Guard Hall")
	_exit_door.set("needs_tutorial", false)
	_exit_door.set("enabled", false)
	_exit_door.set("locked_text", "Throne Doors Locked - Defeat King Aldric!")
	_world.add_child(_exit_door)
	_exit_door.position = EXIT_DOOR_POS


func _spawn_king_and_sentinels() -> void:
	_king = KingBoss.new()
	_king.name = "KingAldric"
	_king.position = KING_THRONE_POS
	_king.died.connect(_on_king_died)
	_world.add_child(_king)

	# Ceremonial Royal Knights lining the crimson carpet for the cutscene
	for s_pos in [Vector2(505.0, 625.0), Vector2(775.0, 625.0), Vector2(505.0, 445.0), Vector2(775.0, 445.0)]:
		var guard := ROYAL_KNIGHT_SCENE.instantiate() as RoyalKnight
		guard.ai_paused = true
		guard.remove_from_group("mobs")
		guard.position = s_pos
		guard.home_pos = s_pos
		_world.add_child(guard)
		guard.call_deferred("set", "_facing_left", s_pos.x > 640.0)
		_sentinels.append(guard)


func _run_cutscene_then_battle() -> void:
	if not is_instance_valid(_player) or not is_instance_valid(_king):
		return

	_player.set_physics_process(false)
	_combat.set_process(false)
	_combat.set_physics_process(false)
	_ui.hotkeys_enabled = false

	var layer := CanvasLayer.new()
	layer.layer = 35
	add_child(layer)

	var top_bar := ColorRect.new()
	top_bar.color = Color(0.02, 0.02, 0.04, 0.96)
	top_bar.anchor_right = 1.0
	top_bar.offset_top = -68.0
	top_bar.offset_right = 0.0
	top_bar.offset_bottom = 0.0
	top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(top_bar)

	var bot_bar := ColorRect.new()
	bot_bar.color = Color(0.02, 0.02, 0.04, 0.96)
	bot_bar.anchor_top = 1.0
	bot_bar.anchor_right = 1.0
	bot_bar.anchor_bottom = 1.0
	bot_bar.offset_top = 0.0
	bot_bar.offset_bottom = 110.0
	bot_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(bot_bar)

	var sub_lbl := Label.new()
	sub_lbl.position = Vector2(60.0, 14.0)
	sub_lbl.size = Vector2(1160.0, 72.0)
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_lbl.add_theme_font_size_override("font_size", 20)
	sub_lbl.add_theme_color_override("font_color", Color(0.96, 0.90, 0.72))
	sub_lbl.text = "You push open the gilded Throne Room doors..."
	bot_bar.add_child(sub_lbl)

	var bar_tw := create_tween().set_parallel(true)
	bar_tw.tween_property(top_bar, "offset_top", 0.0, 0.45)
	bar_tw.tween_property(top_bar, "offset_bottom", 68.0, 0.45)
	bar_tw.tween_property(bot_bar, "offset_top", -104.0, 0.45)
	bar_tw.tween_property(bot_bar, "offset_bottom", 0.0, 0.45)

	# Beat 1: Player strides forward up the crimson carpet flanked by Royal Knights
	var walk_tw := create_tween()
	walk_tw.tween_property(_player, "position", PLAYER_CUTSCENE_STOP, 1.55)
	await _wait_or_skip(1.6)
	if not is_inside_tree():
		return
	if _skip_requested:
		_player.position = PLAYER_CUTSCENE_STOP

	# Beat 2: Focus rises to the King on his throne
	var cam := _player.get_node_or_null("FieldCamera") as Camera2D
	if cam != null:
		var pan_tw := create_tween()
		pan_tw.tween_property(cam, "offset", Vector2(0.0, -140.0), 0.7)
	sub_lbl.text = "KING ALDRIC:  \"So, one Heavy Knight survived my castle guard. You dare stand before the Crown?\""
	await _wait_or_skip(2.1)
	if not is_inside_tree():
		return

	# Beat 3: The King descends from the throne dais & dismisses guards
	var step_tw := create_tween()
	step_tw.tween_property(_king, "position", KING_ARENA_POS, 0.75)
	sub_lbl.text = "KING ALDRIC:  \"No shield can turn my decree. Witness the Sovereign's Battle Form!\""
	for g in _sentinels:
		if is_instance_valid(g):
			var fade := g.create_tween()
			fade.tween_property(g, "modulate:a", 0.0, 0.5)
			fade.tween_callback(g.queue_free)
	_sentinels.clear()
	await _wait_or_skip(1.4)
	if not is_inside_tree():
		return

	# Beat 4: Multi-frame King transformation animation
	_king.position = KING_ARENA_POS
	sub_lbl.text = "KING ALDRIC casts off his royal mantle and draws his sovereign blade!"
	await _king.play_transform_sequence()
	if not is_inside_tree():
		return

	# Beat 5: Return camera smoothly & launch battle
	if cam != null:
		var back_tw := create_tween()
		back_tw.tween_property(cam, "offset", Vector2.ZERO, 0.45)
	var out_tw := create_tween().set_parallel(true)
	out_tw.tween_property(top_bar, "offset_top", -68.0, 0.4)
	out_tw.tween_property(top_bar, "offset_bottom", 0.0, 0.4)
	out_tw.tween_property(bot_bar, "offset_top", 0.0, 0.4)
	out_tw.tween_property(bot_bar, "offset_bottom", 110.0, 0.4)
	await out_tw.finished
	if is_instance_valid(layer):
		layer.queue_free()

	_player.set_physics_process(true)
	_combat.set_process(true)
	_combat.set_physics_process(true)
	_ui.hotkeys_enabled = true
	_ui.set_objective("Defeat King Aldric", func() -> Vector2:
		return _king.global_position if is_instance_valid(_king) else EXIT_DOOR_POS
	)
	_ui.toast(
		"SOVEREIGN DUEL",
		"Beware! King Aldric's Royal Judgment and Ultimate Absolute Dominion CANNOT be blocked or dodged!",
		5.5
	)


func _wait_or_skip(seconds: float) -> void:
	var elapsed := 0.0
	while elapsed < seconds:
		if _skip_requested:
			_skip_requested = false
			return
		await get_tree().process_frame
		if not is_inside_tree():
			return
		elapsed += get_process_delta_time()


func _on_king_died(_boss: Node) -> void:
	TutorialState.mark_done("castle_king_defeated")
	GameSettings.play_sfx("res://assets/audio/sfx/awakening_reveal.wav", 0.0)
	_run_ending()


## Story ending: the crown falls, narration, THE END + credits, then main menu.
func _run_ending() -> void:
	_player.set_physics_process(false)
	_combat.set_process(false)
	_combat.set_physics_process(false)
	_ui.hotkeys_enabled = false
	GameSettings.stop_music(2.5)
	await _wait_or_skip(2.5)   # let the king's body fade and the loot settle
	if not is_inside_tree():
		return

	var layer := CanvasLayer.new()
	layer.layer = 120
	add_child(layer)
	var black := ColorRect.new()
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	black.color = Color(0, 0, 0, 0)
	black.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(black)
	var lbl := Label.new()
	lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lbl.offset_left = 120.0
	lbl.offset_right = -120.0
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_font_size_override("font_size", 28)
	lbl.add_theme_color_override("font_color", Color(0.96, 0.90, 0.72))
	lbl.modulate.a = 0.0
	layer.add_child(lbl)

	var fade := create_tween()
	fade.tween_property(black, "color:a", 1.0, 1.5)
	await fade.finished
	_skip_requested = false

	for line in ENDING_LINES:
		lbl.text = line
		await _fade_label(lbl, 1.0, 0.8)
		await _wait_or_skip(4.5)
		await _fade_label(lbl, 0.0, 0.6)
		if not is_inside_tree():
			return

	var names := "\n".join(preload("res://scripts/main_menu.gd").CREDITS_NAMES)
	lbl.add_theme_font_size_override("font_size", 34)
	lbl.text = "THE END\n\n%s\n\nThank you for playing Heavy Knight." % names
	await _fade_label(lbl, 1.0, 1.2)

	# Flag + save only once the player has actually seen the ending.
	TutorialState.mark_done("story_complete")
	SaveManager.save_game()
	await _wait_or_skip(8.0)
	if is_inside_tree():
		get_tree().change_scene_to_file(MENU_SCENE)


func _fade_label(lbl: Label, alpha: float, secs: float) -> void:
	var tw := create_tween()
	tw.tween_property(lbl, "modulate:a", alpha, secs)
	await tw.finished


func _map_points() -> Array:
	return [
		[KING_THRONE_POS, Color(1.0, 0.78, 0.2)],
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
