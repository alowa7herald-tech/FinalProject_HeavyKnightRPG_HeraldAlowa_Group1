extends Node
## Headless smoke test for HeavyKnightRPG. Runs as a scene so the project's
## autoloads (SaveManager, GameSettings, ...) exist, exactly as in the game.
##
##   godot --headless --path . tools/smoke.tscn
##
## Loads the real scenes (village, cemetery, Playbox), drives the systems added
## in this pass (codex, Risk, adaptation, save migration) and exits non-zero on
## any failure. It is deliberately small: it is the guard that would have caught
## the empty-Tween error on Godot 4.7.2 before a player did.

var _failed: Array[String] = []
var _passed := 0


func _ready() -> void:
	_run.call_deferred()


func _frame() -> void:
	await get_tree().process_frame


func _check(ok: bool, message: String) -> void:
	if ok:
		_passed += 1
		print("  ok    ", message)
	else:
		_failed.append(message)
		print("  FAIL  ", message)


func _enter(path: String) -> Node:
	var packed := load(path) as PackedScene
	if packed == null:
		_check(false, "load " + path)
		return null
	var node := packed.instantiate()
	get_tree().root.add_child(node)
	get_tree().current_scene = node
	await _frame()
	await _frame()
	return node


func _leave(node: Node) -> void:
	if node != null and is_instance_valid(node):
		node.queue_free()
	await _frame()


func _read_file(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path)


func _restore_file(path: String, content: String) -> void:
	if content.is_empty():
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(content)
	file.close()


func _run() -> void:
	await _frame()

	# The village tests drive the story from zero, so back up the real progress
	# files and put them back before exiting.
	var save_backup := _read_file(SaveManager.SAVE_PATH)
	var story_backup := _read_file(TutorialState.PATH)
	TutorialState.reset()

	print("== project scenes ==")
	for path in ["res://scenes/main_menu.tscn", "res://scenes/village.tscn",
			"res://scenes/cemetery.tscn", "res://scenes/dungeon.tscn",
			"res://scenes/forest.tscn", "res://scenes/mob.tscn", "res://scenes/player.tscn"]:
		_check(ResourceLoader.exists(path), path + " exists")

	print("== village: rank, gate, party ==")
	var village := await _enter("res://scenes/village.tscn")
	if village != null:
		_check(village.get_node_or_null("World/Player/KnightCombat") != null, "village builds KnightCombat")
		_check(village.get_node_or_null("SystemInterface") != null, "village builds SystemInterface")
		_check(village.get_node_or_null("World/ArmoryStall") != null, "village has the armory stall")
		_check(village.get_node_or_null("Daylight") != null, "village has the day/night tint")
		var gate: Node = village.get_node_or_null("World/PlayboxGate")
		_check(gate != null, "village has the Playbox gate")
		if gate != null:
			_check(gate.get("enabled") == false, "Playbox gate is locked before Rank E")
			_check(gate.call("is_open") == false, "a locked Playbox gate cannot be entered")

		# Claiming Rank E must open the west rift in the same session.
		var gold_before := SaveManager.get_gold()
		village.set("raid_state", 3)
		village.set("dialogue_kind", "promotion")
		village.call("_primary_action")
		await _frame()
		_check(int(village.get("raid_state")) == 4, "claiming Rank E records the promotion")
		_check(SaveManager.get_gold() == gold_before + 300, "promotion pays 300 gold")
		if gate != null:
			_check(gate.get("enabled") == true, "Rank E unlocks the Playbox gate")
			_check(gate.call("is_open") == true, "the unlocked Playbox gate is enterable")

		var npc := get_tree().get_first_node_in_group("village_npc")
		if npc != null:
			var line: String = str(village.call("_npc_line", npc))
			_check(not line.is_empty(), "rank-aware NPC dialogue resolves")

		# Ruche joins from the village once Rank E is recorded.
		var waiting := get_tree().get_first_node_in_group("ruche_waiting")
		_check(waiting != null, "Ruche waits by the well before joining")
		if waiting != null:
			village.call("_ruche_dialogue")
			_check(str(village.get("dialogue_kind")) == "ruche_join", "Rank E opens Ruche's invitation")
			village.call("_primary_action")
			await _frame()
			_check(TutorialState.is_done("ruche_joined"), "accepting Ruche sets the story flag")
			_check(get_tree().get_first_node_in_group("ruche") != null, "Ruche spawns as a follower")
			_check(not is_instance_valid(waiting), "the waiting Ruche is removed")
			village.call("_close_dialogue")
	await _leave(village)

	print("== cemetery ==")
	var cemetery := await _enter("res://scenes/cemetery.tscn")
	if cemetery != null:
		_check(cemetery.get_node_or_null("Player/KnightCombat") != null, "cemetery builds KnightCombat")
		_check(cemetery.get_node_or_null("SystemInterface") != null, "cemetery builds SystemInterface")
	await _leave(cemetery)

	print("== dungeon scene ==")
	var dungeon := await _enter("res://scenes/dungeon.tscn")
	if dungeon != null:
		_check(dungeon.get_node_or_null("Walls") != null, "dungeon has Walls StaticBody2D")
		_check(dungeon.get_node_or_null("Torches") != null, "dungeon builds torch holder")
		_check(dungeon.get_node_or_null("Doors") != null, "dungeon builds door holder")
		_check(dungeon.get_node_or_null("Chest") != null, "dungeon builds chest sprite")
	await _leave(dungeon)

	print("== codex ==")
	SaveManager.data["codex"] = {}
	var info := {"name": "Smoke Test Mob", "classification": "Test", "level": 3,
		"threat": "Low", "defense": 5, "windup": 0.9}
	_check(Codex.record(info), "codex records a new species")
	_check(not Codex.record(info), "a second inspection is not a new entry")
	Codex.add_kill("Smoke Test Mob")
	_check(is_equal_approx(Codex.damage_multiplier("Smoke Test Mob"), 1.04),
		"one recorded kill adds +4% damage")
	_check(not Codex.tactics(info).is_empty(), "codex derives tactical notes from the numbers")
	SaveManager.data.erase("codex")

	print("== risk + adaptation ==")
	var probe := (load("res://scenes/player.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(probe)
	await _frame()
	var combat := KnightCombat.new()
	probe.add_child(combat)
	await _frame()
	combat.level = 3
	combat.max_hp = 200
	combat.hp = 200
	var hp_before := combat.hp
	combat._try_risk()
	_check(combat.hp < hp_before, "Risk pays HP up front")
	_check(combat.risk_bonus() > 0.2, "Risk converts missing HP into damage")
	await _leave(probe)

	var mob := (load("res://scenes/mob.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(mob)
	await _frame()
	for i in 3:
		mob.register_skill("swing")
	_check(is_equal_approx(mob.skill_resistance("swing"), 0.3), "repeated skills trigger adaptation")
	_check(is_equal_approx(mob.skill_resistance("bash"), 0.0), "a fresh skill is not resisted")
	await _leave(mob)

	print("== save migration ==")
	var save_path := SaveManager.SAVE_PATH
	var backup := ""
	if FileAccess.file_exists(save_path):
		backup = FileAccess.get_file_as_string(save_path)
	var v1 := {"version": 1, "scene": "res://scenes/village.tscn", "gold": 777,
		"level": 4, "exp": 10, "max_hp": 200, "hp": 150, "damage": 20,
		"inventory": {}, "items": [], "weapon": {}, "shield": {}, "armor": {},
		"position": {"x": 0.0, "y": 0.0}}
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(v1))
	file.close()
	_check(SaveManager.load_game(), "a version 1 save still loads")
	_check(int(SaveManager.data.get("version", 0)) == SaveManager.SAVE_VERSION,
		"version 1 is upgraded to the current version")
	_check(SaveManager.get_gold() == 777, "migration keeps gold")
	_check(SaveManager.data.get("story") is Dictionary, "save carries the story block")
	# Restore whatever the developer had before the test.
	if backup.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	else:
		var restore := FileAccess.open(save_path, FileAccess.WRITE)
		restore.store_string(backup)
		restore.close()

	_restore_file(SaveManager.SAVE_PATH, save_backup)
	_restore_file(TutorialState.PATH, story_backup)
	SaveManager.load_game()

	print("")
	print("%d passed, %d failed" % [_passed, _failed.size()])
	for message in _failed:
		print("  FAILED: ", message)
	get_tree().quit(0 if _failed.is_empty() else 1)
