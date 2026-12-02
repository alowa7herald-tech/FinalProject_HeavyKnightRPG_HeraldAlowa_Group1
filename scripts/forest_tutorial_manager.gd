class_name ForestTutorialManager
extends Node
## The first-visit tutorial of the Whispering Woods. Event driven: every stage
## is a coroutine that awaits a real signal (rune touched, window closed,
## Rampart fired, Raana died, item picked up).
##
## Stages (saved as checkpoints in TutorialState, so a reload resumes at the
## last finished one; the Raana fight itself is never resumed mid-way):
##   MOVE    walk to the rune, press E (movement + interaction)
##   SYSTEM  status window -> skill tree -> inventory/equipment
##   AMBUSH  bush rustles, Raana leaps out, inspection, combat explained,
##           Raana strikes, Rampart reflects, Raana dies
##   REWARDS EXP, loot pickup, EXP/level explanation, completion
##
## forest.gd only creates this node, gives it references and calls start().

signal finished

enum Stage { MOVE, SYSTEM, AMBUSH, REWARDS }

const ID := "forest"
const MOB_SCENE: PackedScene = preload("res://scenes/mob.tscn")
const BEACON_OFFSET := Vector2(230.0, 10.0)   # from the forest spawn
const AMBUSH_OFFSET := Vector2(500.0, 20.0)   # on the dirt path, east of the rune
const AMBUSH_TRIGGER_RADIUS := 170.0

var _forest: Node2D
var _player: CharacterBody2D
var _combat: KnightCombat
var _ui: SystemInterface
var _origin := Vector2.ZERO
var _world: Node2D

var _running := false
var _beacon: Beacon
var _bush: Bush
var _raana: Mob
var _rampart_info: Dictionary = {}
var _exp_got := 0
var _loot_expected := 0
var _loot_got: Dictionary = {}

signal _beacon_used
signal _zone_entered
signal _raana_down
signal _loot_collected


func setup(forest: Node2D, player: CharacterBody2D, combat: KnightCombat,
		ui: SystemInterface, origin: Vector2) -> void:
	_forest = forest
	_player = player
	_combat = combat
	_ui = ui
	_origin = origin
	_world = player.get_parent() as Node2D


func start() -> void:
	if _running or TutorialState.is_done(ID):
		return
	_running = true
	_combat.offense_locked = true   # lesson 1 is defence; swings unlock after Raana
	_run()


func _alive() -> bool:
	return is_inside_tree() and is_instance_valid(_player) and is_instance_valid(_combat)


func _run() -> void:
	var stage := TutorialState.get_checkpoint(ID)
	if stage <= Stage.MOVE:
		await _stage_move()
		if not _alive():
			return
		TutorialState.set_checkpoint(ID, Stage.SYSTEM)
	if stage <= Stage.SYSTEM:
		await _stage_system()
		if not _alive():
			return
		TutorialState.set_checkpoint(ID, Stage.AMBUSH)
	if stage <= Stage.AMBUSH:
		await _stage_ambush()
		if not _alive():
			return
		TutorialState.set_checkpoint(ID, Stage.REWARDS)
	await _stage_rewards()
	if not _alive():
		return
	_finish()


# ---------------------------------------------------------------------------
# STAGE 1 - movement and interaction
# ---------------------------------------------------------------------------

func _stage_move() -> void:
	_ui.toast("[SYSTEM]",
		"Welcome, Player.\n\nScanning environment...\nLocation discovered: Whispering Woods.\n\nExplore your surroundings.\nMove: %s    Interact: %s"
		% [_move_keys(), _keys(&"interact")], 10.0)
	_beacon = Beacon.new()
	_beacon.setup(_player, _keys(&"interact"))
	_world.add_child(_beacon)
	_beacon.global_position = _origin + BEACON_OFFSET
	_beacon.used.connect(func() -> void: _beacon_used.emit(), CONNECT_ONE_SHOT)
	_set_objective("Walk to the glowing rune and press %s" % _keys(&"interact"), _pos_of.bind(_beacon))
	await _beacon_used
	_set_objective("")


# ---------------------------------------------------------------------------
# STAGE 2 - the System: status, skills, inventory
# ---------------------------------------------------------------------------

func _stage_system() -> void:
	var c := await _ui.ask("[SYSTEM NOTIFICATION]",
		"Player detected.\n\nInitializing character interface...\nYour status information is now accessible.\n\nWould you like to review your character information?",
		["Review status", "Later (Tab)"])
	if not _alive():
		return
	if c == 0:
		await _ui.show_status()
		if not _alive():
			return

	c = await _ui.ask("[SYSTEM NOTIFICATION]",
		"Registering abilities...\nThe Skill Interface is now available.\nYou can inspect your abilities and discover new techniques through the Skill Tree.\n\nLocked skills show the level they require. For now skills unlock by level; there are no skill points to spend yet. Nothing will be spent or unlocked for you.",
		["Open Skill Tree (K)", "Later"])
	if not _alive():
		return
	if c == 0:
		await _open_panel("skill_tree_ui", "open_panel")
		if not _alive():
			return

	var gear := _equipment_preview()
	c = await _ui.ask("[SYSTEM NOTIFICATION]",
		"Syncing inventory...\nYour inventory is accessible.\nItems collected during your journey will be stored here.\nYou can inspect, equip, and use available items.\n\nWeapons raise Attack. Shields and armor raise Defense. Consumables, like potions, restore HP (%s).\n\n%s"
		% [_keys(&"use_potion"), gear], ["Open Inventory (%s)" % _keys(&"inventory"), "Later"])
	if not _alive():
		return
	if c == 0:
		await _open_panel("player_inventory_ui", "open_inventory")
		if not _alive():
			return
		# Equipment may have changed: show the real recalculated values.
		_ui.toast("[SYSTEM]", "Attack: %d    Defense: %d" % [_combat.attack_power(), _combat.defense()], 5.0)


## Words only: the equipment preview never grants or changes anything.
func _equipment_preview() -> String:
	var k: Dictionary = _player.get_script().get_script_constant_map()
	var line := "Preview: a sword adds +%d Attack, a shield +%d Defense, armor +%d Defense (heavier gear slows you)." % [
		int(k.get("SWORD_ATTACK_BONUS", 0)), int(k.get("SHIELD_DEFENSE_BONUS", 0)),
		int(k.get("ARMOR_DEFENSE_BONUS", 0))]
	if InventoryManager.get_items().is_empty():
		return "You carry no equipment yet.\n" + line
	return line


func _open_panel(group: String, open_method: String) -> void:
	var panel := get_tree().get_first_node_in_group(group)
	if panel == null:
		return   # panel not in this scene: skip quietly instead of hanging
	_ui.hold()
	panel.call(open_method)
	await panel.panel_closed
	_ui.release()


# ---------------------------------------------------------------------------
# STAGE 3 - Raana, the heart of the tutorial
# ---------------------------------------------------------------------------

func _stage_ambush() -> void:
	_bush = Bush.new()
	_world.add_child(_bush)
	_bush.global_position = _origin + AMBUSH_OFFSET
	var zone := _make_zone(_bush.global_position, AMBUSH_TRIGGER_RADIUS)
	zone.body_entered.connect(func(b: Node) -> void:
		if b == _player:   # props share the layer; only the knight counts
			_zone_entered.emit())
	_set_objective("Follow the path east", _pos_of.bind(_bush))
	await _zone_entered
	zone.set_deferred("monitoring", false)   # fire once
	zone.queue_free()
	_set_objective("")
	if not _alive():
		return

	# --- the ambush -------------------------------------------------------
	_ui.hold()   # player cannot move or attack during the cutscene
	SystemInterface.play_sfx(self, "bush")
	await _bush.rustle(1.0)
	_raana = _spawn_raana(_bush.global_position)
	_raana.ai_paused = true
	SystemInterface.play_sfx(self, "raana_appear")
	var away := (_player.global_position - _bush.global_position).normalized()
	await _raana.leap_to(_player.global_position - away * 120.0 - Vector2(0.0, Mob.FOOT), 0.55)
	if not _alive():
		return

	# --- identification (AI stays frozen until the window is closed) ------
	await _ui.inspect_enemy(_raana)
	if not _alive():
		return
	await _ui.ask("[SYSTEM NOTIFICATION]",
		"Enemies can be inspected at any time: stand near one and press %s.\n\nAttack: %s (Heavy Swing).  Guard: hold %s.\nHit points: an enemy is defeated when its HP reaches 0.\nDamage: an attack deals its Attack minus your Defense.\n\nYour Defense is %d. Raana's Attack is %d.\n\nDon't swing. Stand your ground and let Raana strike first."
		% [_keys(&"inspect_enemy"), _keys(&"attack"), _keys(&"guard"),
			_combat.defense(), _raana.damage], ["Ready"], Color(1.0, 0.55, 0.4))
	if not _alive() or not is_instance_valid(_raana):
		return

	# --- Raana attacks for real; Rampart does the rest ---------------------
	_combat.exp_gained.connect(func(n: int) -> void: _exp_got += n)
	_combat.rampart_triggered.connect(_on_rampart, CONNECT_ONE_SHOT)
	_raana.died.connect(_combat.on_mob_died)   # EXP through the normal path
	_raana.died.connect(_on_raana_died, CONNECT_ONE_SHOT)
	_raana.ai_paused = false
	_ui.release()
	_set_objective("Let Raana attack you", _pos_of.bind(_raana))
	get_tree().create_timer(14.0).timeout.connect(_wait_hint)
	await _raana_down
	_set_objective("")


func _wait_hint() -> void:
	if _alive() and is_instance_valid(_raana) and _rampart_info.is_empty():
		_ui.toast("[SYSTEM]", "Stand still near Raana and let it attack. Your Defense will do the work.", 6.0)


func _on_rampart(info: Dictionary) -> void:
	_rampart_info = info
	# Real-time wait (the game is in slow motion), then show the actual numbers.
	await get_tree().create_timer(0.7, true, false, true).timeout
	if not _alive():
		return
	_ui.toast("[SKILL ACTIVATED]",
		"RAMPART  //  PASSIVE DEFENSE\n\nIncoming damage: %d\nDefense: %d\nDamage received: 0\nReflected damage: %d"
		% [int(info.get("raw", 0)), int(info.get("defense", 0)), int(info.get("reflected", 0))], 8.0, Color(1.0, 0.82, 0.3))
	SystemInterface.play_sfx(self, "reflect")


func _on_raana_died(mob: Mob) -> void:
	SystemInterface.play_sfx(self, "monster_defeat")
	_combat.offense_locked = false
	for id in mob.last_loot.keys():
		_loot_expected += int(mob.last_loot[id])
	_combat.item_picked.connect(_on_item_picked)
	_raana_down.emit()


func _spawn_raana(feet: Vector2) -> Mob:
	var m := MOB_SCENE.instantiate() as Mob
	m.kind = "frog"
	m.mob_name = "Raana"
	m.classification = "Frog Monster"
	m.mob_level = 1
	m.threat = "Low"
	m.max_hp = 12
	m.damage = 6
	m.defense = 0
	m.exp_reward = 20
	m.move_speed = 70.0
	m.attack_range = 44.0
	m.windup_time = 0.7
	m.aggro_range = 420.0
	m.body_scale = 1.15
	m.body_color = Color(0.36, 0.7, 0.3)
	m.drops = [
		{"item": "frog_leg", "chance": 1.0, "min": 1, "max": 1},
		{"item": "health_potion", "chance": 1.0, "min": 1, "max": 1},
	]
	_world.add_child(m)
	m.global_position = feet - Vector2(0.0, Mob.FOOT)
	return m


# ---------------------------------------------------------------------------
# STAGE 4 - rewards, loot, EXP, completion
# ---------------------------------------------------------------------------

func _stage_rewards() -> void:
	await get_tree().create_timer(3.0).timeout   # let the Rampart notice be read
	if not _alive():
		return
	if _loot_picked_total() < _loot_expected:
		_ui.toast("[SYSTEM NOTIFICATION]",
			"Monster defeated: Raana.\n\nDefeated monsters drop items. Walk over them to collect them.", 0.0)
		_set_objective(_loot_objective(), _nearest_loot)
		get_tree().create_timer(30.0).timeout.connect(func() -> void: _loot_collected.emit())
		await _loot_collected
		_set_objective("")
		if not _alive():
			return
	var items := PackedStringArray()
	for id in _loot_got.keys():
		items.append("%s x%d" % [LootDrop.display_name(str(id)), int(_loot_got[id])])
	_ui.toast("[SYSTEM NOTIFICATION]",
		"Monster defeated: Raana.\nCompiling combat results...\n\nEXP acquired: %d\nItems acquired: %s"
		% [_exp_got, ", ".join(items) if not items.is_empty() else "none"], 7.0)
	await get_tree().create_timer(8.0).timeout
	if not _alive():
		return
	await _ui.ask("[SYSTEM NOTIFICATION]",
		"EXP: %d / %d for Level %d. Every kill adds EXP.\nEach level adds +%d max HP and +%d damage, and Level %d unlocks Ground Slam.\nSkill points are not part of this build yet: skills unlock by level.\n\nCollected items are listed under your HP bar. Equipment lives in the inventory (%s). Press %s to drink a Health Potion when hurt."
		% [_combat.exp_points, _combat.exp_needed(), _combat.level + 1,
			KnightCombat.LEVEL_HP_GAIN, KnightCombat.LEVEL_DAMAGE_GAIN,
			KnightCombat.SLAM_UNLOCK_LEVEL, _keys(&"inventory"), _keys(&"use_potion")])


func _pos_of(n: Node2D) -> Vector2:
	return n.global_position if is_instance_valid(n) else Vector2.INF


func _nearest_loot() -> Vector2:
	var best := Vector2.INF
	for n in get_tree().get_nodes_in_group(&"loot_drop"):
		var p := (n as Node2D).global_position
		if best == Vector2.INF or p.distance_to(_player.global_position) < best.distance_to(_player.global_position):
			best = p
	return best


func _loot_objective() -> String:
	return "Collect the dropped items (%d/%d)" % [_loot_picked_total(), _loot_expected]


func _loot_picked_total() -> int:
	var n := 0
	for id in _loot_got.keys():
		n += int(_loot_got[id])
	return n


func _on_item_picked(id: String) -> void:
	_loot_got[id] = int(_loot_got.get(id, 0)) + 1
	SystemInterface.play_sfx(self, "pickup")
	_ui.update_objective(_loot_objective())
	if _loot_picked_total() >= _loot_expected:
		_loot_collected.emit()


func _finish() -> void:
	TutorialState.mark_done(ID)
	if _combat.item_picked.is_connected(_on_item_picked):
		_combat.item_picked.disconnect(_on_item_picked)
	_combat.offense_locked = false
	_ui.hotkeys_enabled = true
	_ui.toast("[SYSTEM NOTIFICATION]",
		"Tutorial completed.\n\nFinalizing character systems...\nYour character systems have been initialized. You are free to explore the Whispering Woods.\n\nReview recent System messages: Y. Optional combat training: T.\n\nMay your journey continue, Player.", 9.0)
	finished.emit()


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _make_zone(pos: Vector2, radius: float) -> Area2D:
	var area := Area2D.new()
	area.collision_layer = 0
	area.collision_mask = 1
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = radius
	shape.shape = circle
	area.add_child(shape)
	_world.add_child(area)
	area.global_position = pos
	return area


func _set_objective(text: String, target := Callable()) -> void:
	_ui.set_objective(text, target)   # "" = completed (tracker is top-left, see system_interface.gd)


## Key names come from the real Input Map, never typed in.
func _keys(action: StringName) -> String:
	if not InputMap.has_action(action):
		return "?"
	var out := PackedStringArray()
	for e in InputMap.action_get_events(action):
		if e is InputEventKey:
			out.append((e as InputEventKey).as_text_physical_keycode())
		elif e is InputEventMouseButton:
			var b := (e as InputEventMouseButton).button_index
			out.append("Left Click" if b == MOUSE_BUTTON_LEFT else "Right Click" if b == MOUSE_BUTTON_RIGHT else "Mouse %d" % b)
	return " / ".join(out)


func _move_keys() -> String:
	var parts := PackedStringArray()
	for a in [&"move_up", &"move_left", &"move_down", &"move_right"]:
		parts.append(_keys(a))
	return " ".join(parts)


# ---------------------------------------------------------------------------
# Little world objects (drawn in code, like the monsters and loot)
# ---------------------------------------------------------------------------

## A glowing rune. Walk up and press Interact.
class Beacon extends Node2D:
	signal used

	var _player: Node2D
	var _key := "E"
	var _near := false
	var _t := 0.0
	var _done := false

	func setup(player: Node2D, key_text: String) -> void:
		_player = player
		_key = key_text

	func _ready() -> void:
		var area := Area2D.new()
		area.collision_layer = 0
		area.collision_mask = 1
		var shape := CollisionShape2D.new()
		var circle := CircleShape2D.new()
		circle.radius = 70.0
		shape.shape = circle
		area.add_child(shape)
		add_child(area)
		area.body_entered.connect(func(b: Node) -> void:
			if b == _player:
				_near = true)
		area.body_exited.connect(func(b: Node) -> void:
			if b == _player:
				_near = false)

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _unhandled_input(event: InputEvent) -> void:
		if _near and not _done and event.is_action_pressed(&"interact"):
			_done = true
			get_viewport().set_input_as_handled()
			used.emit()
			var tw := create_tween()
			tw.tween_property(self, "modulate:a", 0.0, 0.8)
			tw.tween_callback(queue_free)

	func _draw() -> void:
		var pulse := 0.5 + 0.5 * sin(_t * 3.0)
		var blue := Color(0.45, 0.72, 1.0)
		var gold := Color(0.84, 0.66, 0.29)
		draw_circle(Vector2(0.0, 28.0), 26.0, Color(0, 0, 0, 0.25))
		draw_circle(Vector2(0.0, 16.0), 30.0 + pulse * 6.0, Color(blue.r, blue.g, blue.b, 0.12 + pulse * 0.1))
		draw_arc(Vector2(0.0, 16.0), 22.0, 0.0, TAU, 40, gold, 2.5)
		draw_arc(Vector2(0.0, 16.0), 14.0, _t, _t + TAU * 0.75, 24, blue, 2.0)
		draw_line(Vector2(0.0, 6.0), Vector2(0.0, 26.0), gold, 2.5)
		draw_line(Vector2(-8.0, 16.0), Vector2(8.0, 16.0), gold, 2.5)
		if _near and not _done:
			var prompt := "[%s] Touch the rune" % _key
			var prompt_width := ThemeDB.fallback_font.get_string_size(prompt, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 16).x + 20.0
			draw_string(ThemeDB.fallback_font, Vector2(-prompt_width * 0.5, -30.0), prompt,
				HORIZONTAL_ALIGNMENT_CENTER, prompt_width, 16, Color(1.0, 0.95, 0.7))


## The bush Raana hides in. rustle() shakes it and shows leaves.
class Bush extends Node2D:
	var _sway := 0.0
	var _leaves := 0.0

	func rustle(seconds: float) -> void:
		var tw := create_tween()
		tw.tween_method(func(p: float) -> void:
			_sway = sin(p * 38.0) * (1.0 - p) * 7.0
			_leaves = sin(p * PI)
			queue_redraw(), 0.0, 1.0, seconds)
		await tw.finished
		_sway = 0.0
		_leaves = 0.0
		queue_redraw()

	func _ready() -> void:
		queue_redraw()

	func _draw() -> void:
		var base := Vector2(0.0, 20.0)
		draw_circle(base + Vector2(0.0, 8.0), 34.0, Color(0, 0, 0, 0.22))
		var greens := [Color(0.16, 0.40, 0.18), Color(0.22, 0.52, 0.24), Color(0.30, 0.62, 0.30)]
		var blobs := [Vector2(-22.0, 0.0), Vector2(22.0, 2.0), Vector2(0.0, -10.0), Vector2(-8.0, 8.0), Vector2(12.0, 8.0)]
		for i in blobs.size():
			var b: Vector2 = blobs[i]
			draw_circle(base + b + Vector2(_sway * (0.6 + 0.2 * float(i % 3)), 0.0), 19.0, greens[i % 3])
		for i in 6:
			var a := float(i) * 1.1 + 0.4
			var p := base + Vector2(cos(a) * 30.0, -14.0 - _leaves * (14.0 + 9.0 * float(i % 3)) + sin(a) * 6.0)
			draw_circle(p, 3.0, Color(0.42, 0.75, 0.35, _leaves))
