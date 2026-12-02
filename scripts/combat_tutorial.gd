class_name CombatTutorial
extends Node
## The forest training ground: spawns slimes around the clearing (they respawn)
## and walks the player through the Heavy Knight's skills in a side panel.
## Each step finishes when you actually do the thing. Press Tab to skip a step.
##
## To edit the lessons, change STEPS below. "flag" is the event that completes
## the step (the events are set in the _on_* functions further down).

const MOB_SCENE: PackedScene = preload("res://scenes/mob.tscn")
const MOB_FOOT := 34.0
const RESPAWN_TIME := 25.0
const MAX_MOBS := 7
const DIALOGUE_FRAME = preload("res://scripts/dialogue_frame.gd")

const STEPS := [
	{
		"flag": "near",
		"title": "Find a slime",
		"text": "Slimes wander the clearing. Walk toward one with WASD.\nYou are a Heavy Knight: slow, but built to take hits.",
	},
	{
		"flag": "swing_hit",
		"title": "Heavy Swing",
		"text": "Press J (or Left Click) to swing your weapon.\nIt is slow, but the wide arc hits everything in front of you.",
	},
	{
		"flag": "guard",
		"title": "Guard",
		"text": "A slime shows a red \"!\" just before it strikes.\nHold Shift (or Right Click) to Guard and take 75% less damage.\nGuard right as the hit lands for a PERFECT GUARD: no damage, and the slime is stunned.",
	},
	{
		"flag": "bash_hit",
		"title": "Shield Bash",
		"text": "Press {bash} to dash forward with your shield.\nIt stuns enemies and cancels an attack they are winding up. Try it on a slime showing \"!\".",
	},
	{
		"flag": "loot",
		"title": "Loot",
		"text": "Defeated slimes drop items. Walk over them to pick them up.\nPress H to drink a Health Potion when you are hurt.",
	},
	{
		"flag": "level2",
		"title": "Gain EXP",
		"text": "Every kill gives EXP. Reach Level 2 to unlock a new skill.\nBig blue slimes give much more EXP, but hit harder.",
	},
	{
		"flag": "slam_hit",
		"title": "Ground Slam",
		"text": "Press {slam} for Ground Slam: after a short wind-up it smashes everything around you and stuns it.\nPerfect when you are surrounded.",
	},
]

const FINISH_TEXT := "Swing to deal damage.\nGuard (and perfect guard) to survive.\nBash to stop dangerous attacks.\nSlam when surrounded.\n\nSlimes keep coming back, so grind some EXP, then explore the woods."

var _type_tween: Tween
var _combat: KnightCombat
var _world: Node2D
var _origin := Vector2.ZERO
var _flags: Dictionary = {}
var _step := 0
var _advancing := false
var _finished := false
var _started := false

var _layer: CanvasLayer
var _panel: PanelContainer
var _title: Label
var _body: Label
var _hint: Label
var _signature: Label


func setup(combat: KnightCombat, world: Node2D, origin: Vector2) -> void:
	_combat = combat
	_world = world
	_origin = origin

	combat.hit_landed.connect(_on_hit)
	combat.guarded.connect(_on_guarded)
	combat.item_picked.connect(_on_item)
	combat.leveled_up.connect(_on_level)

	_build_ui()
	_spawn_initial_mobs()
	# Let the "Whispering Woods" title play first.
	get_tree().create_timer(4.5).timeout.connect(_begin)


func _begin() -> void:
	_started = true
	_show_step()
	var t := create_tween()
	t.tween_property(_panel, "modulate:a", 1.0, 0.6)


# ---------------------------------------------------------------------------
# Mobs
# ---------------------------------------------------------------------------

func _spawn_initial_mobs() -> void:
	var kinds := ["slime", "slime", "slime", "slime", "big"]
	for i in kinds.size():
		var angle := TAU * float(i) / float(kinds.size()) + 0.5
		var dist := 280.0 + float(i % 2) * 70.0
		_spawn_mob(kinds[i], _origin + Vector2.from_angle(angle) * dist)


func _spawn_mob(kind: String, feet_pos: Vector2) -> void:
	if not is_inside_tree() or get_tree().get_nodes_in_group("mobs").size() >= MAX_MOBS:
		return
	var mob := MOB_SCENE.instantiate() as Mob
	if kind == "big":
		mob.mob_name = "Mossy Slime"
		mob.max_hp = 90
		mob.damage = 12
		mob.move_speed = 42.0
		mob.attack_range = 54.0
		mob.windup_time = 0.75
		mob.exp_reward = 45
		mob.body_scale = 1.5
		mob.body_color = Color(0.35, 0.55, 0.9)
		mob.drops = [
			{"item": "slime_gel", "chance": 1.0, "min": 2, "max": 3},
			{"item": "health_potion", "chance": 0.6, "min": 1, "max": 1},
			{"item": "iron_scrap", "chance": 0.5, "min": 1, "max": 2},
		]
	# Training slimes must out-hit the knight's Defense, otherwise Rampart would
	# cancel every strike and Guard / Perfect Guard could never be practised.
	# Their effective damage (damage - Defense) stays what it was designed to be.
	mob.damage += _combat.defense()
	mob.set_meta("kind", kind)
	_world.add_child(mob)
	mob.global_position = feet_pos - Vector2(0.0, MOB_FOOT)
	mob.died.connect(_combat.on_mob_died)
	mob.died.connect(_on_mob_died)


func _on_mob_died(mob: Mob) -> void:
	var kind := str(mob.get_meta("kind", "slime"))
	var angle := randf() * TAU
	var pos := _origin + Vector2.from_angle(angle) * randf_range(280.0, 380.0)
	get_tree().create_timer(RESPAWN_TIME).timeout.connect(_spawn_mob.bind(kind, pos))


# ---------------------------------------------------------------------------
# Events -> flags
# ---------------------------------------------------------------------------

func _on_hit(_mob: Node, skill: String) -> void:
	_flags[skill + "_hit"] = true


func _on_guarded(_perfect: bool) -> void:
	_flags["guard"] = true


func _on_item(_id: String) -> void:
	_flags["loot"] = true


func _on_level(new_level: int) -> void:
	if new_level >= 2:
		_flags["level2"] = true


func _process(_delta: float) -> void:
	if not _started or _finished or _combat == null:
		return
	_fit_panel()   # follows the HUD if its item list grows

	if not _flags.has("near"):
		var player := _combat.get_parent() as Node2D
		for n in get_tree().get_nodes_in_group("mobs"):
			var m := n as Node2D
			if m != null and m.global_position.distance_to(player.global_position) < 230.0:
				_flags["near"] = true
				break

	if not _advancing and _step < STEPS.size():
		var step: Dictionary = STEPS[_step]
		if _flags.has(step["flag"]):
			_complete_step()


func _unhandled_input(event: InputEvent) -> void:
	if not _started or _finished or _advancing:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_TAB:
		if _step < STEPS.size():
			var step: Dictionary = STEPS[_step]
			_flags[step["flag"]] = true
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# Panel
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	_layer = CanvasLayer.new()
	# Above the HUD overlays (combat HUD 21, status 25, gold 30, System HUD 35)
	# so nothing covers the training panel; below the full-screen panels (45+).
	_layer.layer = 36
	add_child(_layer)

	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.modulate.a = 0.0
	DIALOGUE_FRAME.apply_panel(_panel)
	_layer.add_child(_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	_panel.add_child(box)

	_title = _label(20, Color(1.0, 0.88, 0.45))
	DIALOGUE_FRAME.style_label(_title, 18, DIALOGUE_FRAME.ACCENT)
	box.add_child(_title)
	_body = _label(16, Color(0.95, 0.95, 0.9))
	DIALOGUE_FRAME.style_label(_body, 15)
	box.add_child(_body)
	_hint = _label(13, Color(0.7, 0.75, 0.8))
	DIALOGUE_FRAME.style_label(_hint, 12, Color(0.65, 0.82, 0.9))
	_hint.text = "Tab - skip this step"
	box.add_child(_hint)
	_signature = _label(10, Color(0.45, 0.72, 1.0, 0.8))
	DIALOGUE_FRAME.style_label(_signature, 9, Color(0.45, 0.82, 1.0, 0.85))
	_signature.text = "ELYSIUM SYSTEM  //  COMBAT SIMULATION"
	_signature.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_signature)

	_fit_panel()


func _label(size: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", SystemInterface.FONT)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Lesson text uses {bash}/{slam}/{interact} tokens so the displayed key always
## comes from the live InputMap instead of a hand-written letter.
func _step_text(raw: String) -> String:
	return raw.format({
		"bash": SystemInterface.key_label(&"skill_bash"),
		"slam": SystemInterface.key_label(&"skill_slam"),
		"interact": SystemInterface.key_label(&"interact"),
	})


func _show_step() -> void:
	var step: Dictionary = STEPS[_step]
	_title.text = "TRAINING %d/%d  -  %s" % [_step + 1, STEPS.size(), step["title"]]
	_title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.45))
	_body.text = _step_text(str(step["text"]))
	DIALOGUE_FRAME.fit_label_to_text(_title, _title.text, 18, minf(420.0, get_viewport().get_visible_rect().size.x * 0.36))
	DIALOGUE_FRAME.fit_label_to_text(_body, _body.text, 15, minf(420.0, get_viewport().get_visible_rect().size.x * 0.36))
	_hint.show()
	_fit_panel()
	_type_body()


func _type_body() -> void:
	if _type_tween != null:
		_type_tween.kill()
	_type_tween = DIALOGUE_FRAME.type_text(_body)


## Top-left, directly under the combat HUD (the gold counter and map own the right side).
func _fit_panel() -> void:
	if _combat == null or _combat.hud_panel == null:
		DIALOGUE_FRAME.fit_top_right_panel(_panel)
		return
	var h := _combat.hud_panel
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT, Control.PRESET_MODE_MINSIZE)
	_panel.position = h.position + Vector2(0.0, h.size.y + 10.0)


func _complete_step() -> void:
	_advancing = true
	_title.text += "   DONE"
	_title.add_theme_color_override("font_color", Color(0.5, 1.0, 0.55))
	DIALOGUE_FRAME.fit_label_to_text(_title, _title.text, 18, minf(420.0, get_viewport().get_visible_rect().size.x * 0.36))
	_hint.hide()
	_fit_panel()
	get_tree().create_timer(1.4).timeout.connect(_next_step)


func _next_step() -> void:
	_advancing = false
	_step += 1
	if _step >= STEPS.size():
		_finish()
	else:
		_show_step()


func _finish() -> void:
	_finished = true
	TutorialState.mark_done("combat_lessons")
	_title.text = "TRAINING COMPLETE"
	_title.add_theme_color_override("font_color", Color(0.5, 1.0, 0.55))
	_body.text = FINISH_TEXT
	DIALOGUE_FRAME.fit_label_to_text(_title, _title.text, 18, minf(420.0, get_viewport().get_visible_rect().size.x * 0.36))
	DIALOGUE_FRAME.fit_label_to_text(_body, _body.text, 15, minf(420.0, get_viewport().get_visible_rect().size.x * 0.36))
	_hint.hide()
	_fit_panel()
	_type_body()
	var t := create_tween()
	t.tween_interval(14.0)
	t.tween_property(_panel, "modulate:a", 0.0, 1.5)
