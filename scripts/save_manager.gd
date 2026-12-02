extends Node
## Single-slot campaign save (version 2). One file now carries everything that
## belongs to a run: player progress, inventory, gold, story flags, the enemy
## codex, the world clock and the current scene. Settings stay in GameSettings.
##
## Version 1 saves (the old format, story in user://tutorial.cfg) still load:
## _migrate() upgrades them in memory and the next save writes version 2.
## Writes go to a temp file and are renamed into place, so a crash mid-write
## cannot leave a half-written save behind.

const SAVE_PATH := "user://savegame.json"
const SAVE_VERSION := 2
const DEFAULT_GOLD := 500
## Scenes where the knight's own position is worth restoring. Authored/cinematic
## scenes keep their spawn points.
const POSITION_SCENES := [
	"res://scenes/world.tscn",
	"res://scenes/forest.tscn",
	"res://scenes/village.tscn",
	"res://scenes/cemetery.tscn",
	"res://scenes/dungeon.tscn",
]

var data: Dictionary = {}


func _ready() -> void:
	load_game()
	get_tree().scene_changed.connect(_on_scene_changed)


func has_save() -> bool:
	return not data.is_empty()


func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		data = {}
		return false
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		return false
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		push_warning("Save file is not valid JSON; this run starts without it.")
		data = {}
		return false
	data = _migrate(parsed)
	if data.is_empty():
		return false
	TutorialState.import_state(data.get("story", {}))
	WorldClock.restore(data.get("clock", {}))
	return true


## Accepts the current version and the one before it. Anything newer or older
## is refused instead of being half-read.
func _migrate(parsed: Dictionary) -> Dictionary:
	var version := int(parsed.get("version", 1))
	if version > SAVE_VERSION or version < 1:
		push_warning("Save file version %d cannot be read by this build (reads 1-%d)." % [version, SAVE_VERSION])
		return {}
	if version < SAVE_VERSION:
		parsed["migrated_from"] = version
		parsed["version"] = SAVE_VERSION
	if not parsed.get("story") is Dictionary:
		parsed["story"] = {}
	if not parsed.get("codex") is Dictionary:
		parsed["codex"] = {}
	if not parsed.get("clock") is Dictionary:
		parsed["clock"] = {}
	return parsed


func start_new_game() -> void:
	# Story flags belong to the campaign being started: replay the forest intro.
	TutorialState.reset()
	WorldClock.reset()
	data = {
		"version": SAVE_VERSION,
		"scene": "res://scenes/awakening.tscn",
		"gold": DEFAULT_GOLD,
		"items": [], "weapon": {}, "shield": {}, "armor": {},
		"level": 1, "exp": 0, "max_hp": 150, "hp": 150, "damage": 16,
		"inventory": {}, "position": {"x": 0.0, "y": 0.0},
		"story": {}, "codex": {}, "clock": {},
	}
	save_game()


func continue_game() -> void:
	if not has_save():
		return
	var scene := str(data.get("scene", "res://scenes/awakening.tscn"))
	if not ResourceLoader.exists(scene):
		scene = "res://scenes/awakening.tscn"
	get_tree().change_scene_to_file(scene)


func save_game() -> void:
	if data.is_empty():
		start_new_game()
		return
	var scene := get_tree().current_scene
	if scene != null and scene.scene_file_path != "res://scenes/main_menu.tscn":
		data["scene"] = scene.scene_file_path
		var player := get_tree().get_first_node_in_group("player")
		if player == null:
			player = scene.get_node_or_null("World/Player")
		if player is Node2D:
			var pos: Vector2 = (player as Node2D).global_position
			data["position"] = {"x": pos.x, "y": pos.y}
		var combat := get_tree().get_first_node_in_group("knight_combat")
		if combat != null:
			data["level"] = int(combat.get("level"))
			data["exp"] = int(combat.get("exp_points"))
			data["max_hp"] = int(combat.get("max_hp"))
			data["hp"] = int(combat.get("hp"))
			data["damage"] = int(combat.get("base_damage"))
			data["inventory"] = combat.get("inventory").duplicate(true)
		if not data.has("gold"):
			data["gold"] = DEFAULT_GOLD
		data["items"] = _pack_items(InventoryManager.items)
		data["weapon"] = _pack_item(InventoryManager.equipped_weapon)
		data["shield"] = _pack_item(InventoryManager.equipped_shield)
		data["armor"] = _pack_item(InventoryManager.equipped_armor)
	# One source of truth: the campaign file carries the story, codex and clock.
	data["story"] = TutorialState.export_state()
	data["clock"] = WorldClock.snapshot()
	if not data.get("codex") is Dictionary:
		data["codex"] = {}
	_write()


func _write() -> void:
	var tmp_path := SAVE_PATH + ".tmp"
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		push_warning("Could not write save file (error %d)." % FileAccess.get_open_error())
		return
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	var tmp_abs := ProjectSettings.globalize_path(tmp_path)
	var final_abs := ProjectSettings.globalize_path(SAVE_PATH)
	var err := DirAccess.rename_absolute(tmp_abs, final_abs)
	if err != OK:
		# Windows refuses to rename over an existing file; remove then retry.
		DirAccess.remove_absolute(final_abs)
		DirAccess.rename_absolute(tmp_abs, final_abs)


func apply_player_state(player: Node2D) -> void:
	if data.is_empty():
		return
	var position_data: Dictionary = data.get("position", {})
	var current_scene := get_tree().current_scene
	var current_scene_path := current_scene.scene_file_path if current_scene != null else ""
	var saved_scene_path := str(data.get("scene", ""))
	# Only restore a position when continuing the same explorable scene. New
	# games initialize at (0, 0), and cinematic scenes have authored spawn points.
	var can_restore_position := current_scene_path == saved_scene_path \
		and current_scene_path in POSITION_SCENES
	if can_restore_position and position_data.has("x") and position_data.has("y"):
		var saved_position := Vector2(float(position_data.x), float(position_data.y))
		if saved_position != Vector2.ZERO:
			player.global_position = saved_position
	InventoryManager.items.clear()
	for item in data.get("items", []):
		if item is Dictionary:
			InventoryManager.items.append(_unpack_item(item))
	InventoryManager.equipped_weapon = _unpack_item(data.get("weapon", {}))
	InventoryManager.equipped_shield = _unpack_item(data.get("shield", {}))
	InventoryManager.equipped_armor = _unpack_item(data.get("armor", {}))
	InventoryManager.inventory_changed.emit()
	var current_gold := get_gold()
	for hud in get_tree().get_nodes_in_group("gold_hud"):
		if hud.has_method("set_display"):
			hud.call("set_display", current_gold)
		elif hud.has_method("set_gold"):
			hud.call("set_gold", current_gold)


func apply_combat_state(combat: Node) -> void:
	if data.is_empty():
		return
	combat.level = int(data.get("level", 1))
	combat.exp_points = int(data.get("exp", 0))
	combat.max_hp = int(data.get("max_hp", 150))
	combat.hp = clampi(int(data.get("hp", combat.max_hp)), 1, combat.max_hp)
	combat.base_damage = int(data.get("damage", 16))
	combat.inventory = data.get("inventory", {}).duplicate(true)
	combat.call_deferred("_refresh_hud")


# ---------------------------------------------------------------------------
# Gold: the campaign value is authoritative; the HUD is only a display.
# ---------------------------------------------------------------------------

func get_gold() -> int:
	return int(data.get("gold", DEFAULT_GOLD))


func add_gold(amount: int) -> int:
	if data.is_empty():
		start_new_game()
	var total := maxi(0, get_gold() + amount)
	data["gold"] = total
	for hud in get_tree().get_nodes_in_group("gold_hud"):
		if hud.has_method("set_display"):
			hud.call("set_display", total)
		elif hud.has_method("set_gold"):
			hud.call("set_gold", total)
	save_game()
	return total


## Returns the amount actually taken.
func take_gold(amount: int) -> int:
	var taken := mini(get_gold(), maxi(0, amount))
	if taken > 0:
		add_gold(-taken)
	return taken


func _pack_items(items: Array) -> Array:
	var packed: Array = []
	for item in items:
		if item is Dictionary:
			packed.append(_pack_item(item))
	return packed


func _pack_item(item: Dictionary) -> Dictionary:
	var packed := item.duplicate(true)
	var texture: Variant = packed.get("texture")
	if texture is Resource:
		packed["texture"] = texture.resource_path
	return packed


func _unpack_item(item: Dictionary) -> Dictionary:
	var unpacked := item.duplicate(true)
	var texture_path := str(unpacked.get("texture", ""))
	if texture_path.begins_with("res://") and ResourceLoader.exists(texture_path):
		unpacked["texture"] = load(texture_path)
	return unpacked


func _on_scene_changed(_scene: Node = null) -> void:
	if get_tree().current_scene != null and get_tree().current_scene.scene_file_path != "res://scenes/main_menu.tscn":
		save_game()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game()
