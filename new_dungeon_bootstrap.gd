extends Node2D
## Bootstrap for new_dungeon.tscn.
## Wires up KnightCombat (HP + skills + HUD), SystemInterface, SkillTree,
## GoldHUD, Inventory UI, animated torches, the ritual summon circle, and
## the Abyssal Death Knight boss when all dungeon enemies are defeated.

const SKILL_TREE_SCRIPT: Script = preload("res://scenes/skill_tree.gd")
const GOLD_HUD_SCRIPT: Script = preload("res://scenes/gold_hud.gd")
const INVENTORY_SCENE: PackedScene = preload("res://player_inventory.tscn")
const BOSS_SCENE: PackedScene = preload("res://dungeon_boss.tscn")
## The dungeon's own cavern bed — never the forest ambience.
const DUNGEON_MUSIC := "res://assets/audio/music/dungeon_ambience.wav"
const TORCH_SHEET: Texture2D = preload("res://assets/dungeon/torch_sheet.png")

## Torch sconce positions in map_no_doors_chest.png (576 x 1024)
const TORCH_SPOTS: Array[Vector2] = [
	Vector2( 74,  45), Vector2(141,  46), Vector2(372,  45),
	Vector2(500,  45), Vector2(268,  96), Vector2(343, 178),
	Vector2(528, 178), Vector2( 47, 279), Vector2(422, 330),
	Vector2(153, 358), Vector2(216, 356), Vector2(348, 358),
	Vector2( 47, 407), Vector2(154, 409), Vector2(394, 481),
	Vector2(236, 629), Vector2(340, 628), Vector2(528, 676),
	Vector2(422, 702), Vector2( 47, 720), Vector2(266, 756),
	Vector2(141, 860), Vector2( 47, 886), Vector2(203, 899),
	Vector2(345, 899), Vector2(449, 899),
]

const SUMMON_CIRCLE_POS := Vector2(280.0, -310.0)
const BOSS_SPAWN_POS := Vector2(280.0, -235.0)
const RETURN_PORTAL_POS := Vector2(490.0, 650.0)
const PURPLE_PORTAL_TEX := "res://assets/portals/purple_portal.png"

var _player: CharacterBody2D
var _combat: KnightCombat
var _ui: SystemInterface
var _goblins_total: int = 0
var _goblins_left: int = 0
var _torch_glows: Array[Dictionary] = []
var _summon_circle: MagicCircle
var _boss: Node2D
var _boss_summoned: bool = false
var _return_portal: Area2D


func _ready() -> void:
	if Engine.is_editor_hint():
		return

	# Find the Player node placed in the scene
	_player = get_node_or_null("Player") as CharacterBody2D
	if _player == null:
		push_error("new_dungeon: Player node not found!")
		return

	# Add to "player" group so goblins' DetectionArea can find it
	if not _player.is_in_group("player"):
		_player.add_to_group("player")

	# Apply saved stats (equipment, level, etc.) and Heavy Knight base defense
	SaveManager.apply_player_state(_player)
	_player.set("base_defense", FieldArea.HEAVY_KNIGHT_DEFENSE)
	_player.call("recalculate_stats")

	# Fix up the foot collider to match FieldArea standard
	var foot := _player.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if foot != null:
		var feet := RectangleShape2D.new()
		feet.size = Vector2(28, 16)
		foot.shape = feet
		foot.scale = Vector2.ONE
		foot.position = Vector2(0, 25)

	# KnightCombat — gives the player HP, EXP, HUD, and attack skills (J/B/L/R/Shift/H)
	_combat = KnightCombat.new()
	_combat.name = "KnightCombat"
	_combat.respawn_position = _player.global_position
	_player.add_child(_combat)

	# SystemInterface — objective tracker, minimap, guide arrow, Tab status, I inspect, C codex
	_ui = SystemInterface.new()
	_ui.name = "SystemInterface"
	_ui.location_name = "The Dungeon"
	add_child(_ui)
	_ui.setup(_player, _combat)
	_ui.hotkeys_enabled = true
	Ruche.spawn_if_joined(self, _player)

	# Add GoldHUD, Inventory UI (Q), and SkillTree (K) if not already present
	_ensure_ui_overlays()

	# Hide the legacy lower-left PlayerStatusHUD (KnightCombat has the combat HUD + skill bar)
	get_tree().call_group("player_status_hud", "hide_hud")

	# Camera: attach to player so it follows
	_fix_camera()

	# Dark dungeon tint
	var tint := CanvasModulate.new()
	tint.name = "DungeonTint"
	tint.color = Color(0.65, 0.72, 0.85)
	add_child(tint)

	# Cavern ambience: dripping water, stone wind and a sub-bass drone.
	GameSettings.play_music(DUNGEON_MUSIC, 2.5)

	# Animated torches, summon circle, and return portal to Brackenfall
	_build_torches()
	_build_summon_circle()
	_build_return_portal()

	# Track dungeon goblins/orcs for objective progress
	_setup_goblin_objective()

	# Welcome toast (keys read from the InputMap, so it can never advertise a
	# binding the combat script does not use).
	_ui.toast("THE DUNGEON",
		"The goblins and orcs stir in the dark. Clear them all to awaken the ritual circle.\n\nJ = Heavy Swing   %s = Shield Bash   %s = Ground Slam   R = Risk\nShift = Guard   H = Potion   K = Skill Tree   Q = Inventory\n\nChests and doors open with %s." % [
			SystemInterface.key_label(&"skill_bash"),
			SystemInterface.key_label(&"skill_slam"),
			SystemInterface.key_label(&"interact")],
		12.0, Color(0.7, 0.55, 0.9))


func _exit_tree() -> void:
	if is_instance_valid(PlayerStatusHUD):
		PlayerStatusHUD.show_hud()


func _process(_delta: float) -> void:
	var sec := Time.get_ticks_msec() * 0.001
	for item: Dictionary in _torch_glows:
		var glow := item["glow"] as Sprite2D
		if not is_instance_valid(glow):
			continue
		var ph := float(item["phase"])
		var f := 0.5 + 0.5 * sin(sec * 7.5 + ph) + 0.25 * sin(sec * 13.0 + ph * 1.7)
		glow.scale = Vector2.ONE * (1.75 + 0.25 * f)
		glow.modulate.a = 0.38 + 0.2 * f


func _build_torches() -> void:
	var holder := Node2D.new()
	holder.name = "AnimatedTorches"
	holder.z_index = 4
	add_child(holder)

	var map_node := get_node_or_null("Ground/DungeonMap") as Sprite2D
	var map_pos := map_node.position if map_node != null else Vector2(288.0, -65.0)
	var map_scale := map_node.scale if map_node != null else Vector2(2.425347, 1.5778806)
	var half_tex := Vector2(288.0, 512.0)
	if map_node != null and map_node.texture != null:
		half_tex = map_node.texture.get_size() * 0.5

	var frames := _make_torch_frames()
	var glow_tex := _make_glow_texture()
	var add_mat := CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	add_mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED

	_torch_glows.clear()
	for i in TORCH_SPOTS.size():
		var src_pos: Vector2 = TORCH_SPOTS[i]
		var world_pos := map_pos + (src_pos - half_tex) * map_scale

		var node := Node2D.new()
		node.name = "Torch_%d" % i
		node.position = world_pos
		holder.add_child(node)

		var glow := Sprite2D.new()
		glow.texture = glow_tex
		glow.material = add_mat
		glow.scale = Vector2.ONE * 1.85
		glow.modulate = Color(0.28, 0.82, 1.0, 0.48)
		node.add_child(glow)

		var flame := AnimatedSprite2D.new()
		flame.sprite_frames = frames
		flame.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		flame.material = unshaded
		flame.scale = Vector2(2.2, 1.65)
		flame.position = Vector2(0.0, -6.0)
		flame.play(&"burn")
		flame.frame = i % 8
		flame.speed_scale = 0.85 + float((i * 37) % 10) * 0.03
		node.add_child(flame)

		_torch_glows.append({"glow": glow, "phase": float(i) * 0.85})


func _make_torch_frames() -> SpriteFrames:
	var sf := SpriteFrames.new()
	sf.add_animation(&"burn")
	sf.set_animation_speed(&"burn", 10.0)
	sf.set_animation_loop(&"burn", true)
	for i in 8:
		var at := AtlasTexture.new()
		at.atlas = TORCH_SHEET
		at.region = Rect2(i * 24, 0, 24, 32)
		sf.add_frame(&"burn", at)
	return sf


func _make_glow_texture() -> GradientTexture2D:
	var grad := Gradient.new()
	grad.colors = PackedColorArray([
		Color(0.5, 0.95, 1.0, 0.65),
		Color(0.1, 0.5, 1.0, 0.2),
		Color(0.0, 0.15, 0.6, 0.0),
	])
	grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 64
	tex.height = 64
	return tex


func _build_summon_circle() -> void:
	_summon_circle = MagicCircle.new()
	_summon_circle.name = "BossSummonCircle"
	_summon_circle.position = SUMMON_CIRCLE_POS
	_summon_circle.radius = 125.0
	_summon_circle.tint = Color(0.22, 0.78, 1.0)
	_summon_circle.intensity = 0.3
	_summon_circle.spin_speed = 0.45
	_summon_circle.scale = Vector2(1.0, 0.62)
	_summon_circle.modulate.a = 0.45
	_summon_circle.z_index = 1
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	_summon_circle.material = mat
	add_child(_summon_circle)


func _ensure_ui_overlays() -> void:
	if get_tree().get_first_node_in_group("gold_hud") == null:
		var gold_hud := CanvasLayer.new()
		gold_hud.name = "GoldHUD"
		gold_hud.set_script(GOLD_HUD_SCRIPT)
		add_child(gold_hud)

	if get_tree().get_first_node_in_group("player_inventory_ui") == null:
		var inv := INVENTORY_SCENE.instantiate()
		add_child(inv)

	if get_tree().get_first_node_in_group("skill_tree_ui") == null:
		var skill_tree := CanvasLayer.new()
		skill_tree.name = "SkillTree"
		skill_tree.set_script(SKILL_TREE_SCRIPT)
		add_child(skill_tree)


func _setup_goblin_objective() -> void:
	var mobs := get_tree().get_nodes_in_group("mobs")
	_goblins_total = mobs.size()
	_goblins_left = _goblins_total
	for m in mobs:
		if m.has_signal("died") and not m.died.is_connected(_on_goblin_died):
			m.died.connect(_on_goblin_died)
	if _goblins_left > 0:
		_ui.set_objective("Defeat the dungeon enemies (0/%d)" % _goblins_total, _nearest_goblin_pos)


func _on_goblin_died(_mob: Node) -> void:
	_goblins_left = maxi(0, _goblins_left - 1)
	if _goblins_left > 0:
		_ui.update_objective("Defeat the dungeon enemies (%d/%d)" % [
			_goblins_total - _goblins_left, _goblins_total])
	elif not _boss_summoned:
		_summon_boss()


func _summon_boss() -> void:
	if _boss_summoned:
		return
	_boss_summoned = true

	SystemInterface.play_sfx(self, "raana_appear")
	_ui.set_objective("Defeat the Abyssal Death Knight", _boss_pos)
	_ui.toast("SUMMONING CIRCLE AWAKENS",
		"All dungeon guardians have fallen!\n\nThe ritual circle erupts with abyssal blue flame — the Abyssal Death Knight rises!",
		8.0, Color(0.25, 0.85, 1.0))

	if is_instance_valid(_summon_circle):
		var ct := create_tween()
		ct.tween_property(_summon_circle, "modulate:a", 1.0, 0.6)
		ct.parallel().tween_property(_summon_circle, "intensity", 1.85, 0.6)
		ct.parallel().tween_property(_summon_circle, "spin_speed", 2.4, 0.6)

	await get_tree().create_timer(1.1).timeout
	if not is_inside_tree():
		return

	var enemies_parent := get_node_or_null("Enemies")
	var parent_node: Node = enemies_parent if enemies_parent != null else self
	_boss = BOSS_SCENE.instantiate() as Node2D
	_boss.name = "AbyssalDeathKnight"
	_boss.position = BOSS_SPAWN_POS
	parent_node.add_child(_boss)
	if _boss.has_method("play_summon_intro"):
		_boss.call("play_summon_intro")
	if _boss.has_signal("died"):
		_boss.connect("died", _on_boss_died)
	GameSettings.play_sfx("res://assets/audio/sfx/heavy_impact.wav", 2.0)

	if is_instance_valid(_summon_circle):
		var calm := create_tween()
		calm.tween_property(_summon_circle, "intensity", 0.85, 1.2)
		calm.parallel().tween_property(_summon_circle, "spin_speed", 0.9, 1.2)


func _build_return_portal() -> void:
	_return_portal = Area2D.new()
	_return_portal.name = "VillageReturnPortal"
	_return_portal.set_script(preload("res://scripts/village_gate.gd"))
	_return_portal.target_scene = "res://scenes/village.tscn"
	_return_portal.destination = "Brackenfall Village"
	_return_portal.needs_tutorial = false
	_return_portal.entering.connect(func() -> void: GameSettings.returning_from_playbox = true)
	add_child(_return_portal)
	_return_portal.position = RETURN_PORTAL_POS
	PortalVisual.attach(_return_portal, PURPLE_PORTAL_TEX, Color(0.65, 0.25, 1.0), 2.1)


func _on_boss_died(_dead_boss: Node) -> void:
	TutorialState.mark_done("playbox_cleared")
	SaveManager.save_game()

	if is_instance_valid(_summon_circle):
		var fade := create_tween()
		fade.tween_property(_summon_circle, "intensity", 0.15, 1.0)
		fade.parallel().tween_property(_summon_circle, "modulate:a", 0.25, 1.0)
		fade.parallel().tween_property(_summon_circle, "spin_speed", 0.25, 1.0)

	_ui.set_objective("Return through the purple portal to Brackenfall", _return_portal_pos)
	_ui.toast("BOSS DEFEATED",
		"The Abyssal Death Knight has been vanquished! Claim the chests and return through the purple portal.",
		9.0, Color(0.55, 0.9, 0.55))


func _return_portal_pos() -> Vector2:
	return _return_portal.global_position if is_instance_valid(_return_portal) else RETURN_PORTAL_POS


func _boss_pos() -> Vector2:
	return _boss.global_position if is_instance_valid(_boss) else SUMMON_CIRCLE_POS


func _nearest_goblin_pos() -> Vector2:
	var best := Vector2.INF
	for node in get_tree().get_nodes_in_group("mobs"):
		var mob := node as Node2D
		if mob == null:
			continue
		var p := mob.global_position
		if best == Vector2.INF or p.distance_to(_player.global_position) < best.distance_to(_player.global_position):
			best = p
	return best


func _fix_camera() -> void:
	var cam := get_node_or_null("DungeonCamera") as Camera2D
	if cam == null:
		cam = Camera2D.new()
		cam.name = "DungeonCamera"
		cam.position_smoothing_enabled = true
		cam.position_smoothing_speed = 7.0
		_player.add_child(cam)
		cam.make_current()
	else:
		cam.global_position = _player.global_position
		cam.make_current()
