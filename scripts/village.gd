extends Node2D
## Brackenfall: a standalone playable village scene for HeavyKnightRPG.
## The layout is made of editable nodes in village.tscn.
const FONT: Font = preload("res://assets/Fonts/Cinzel-VariableFont_wght.ttf")
const GOLD := Color("#e6c37c")
const CREAM := Color("#f7edd8")
const DARK := Color("#211a15")

@onready var player: CharacterBody2D = $World/Player
@onready var gold_hud: CanvasLayer = $GoldHUD
var quest_state: int = 0 # 0 available, 1 accepted, 2 complete; session only.
## The E-rank promotion raid follows the delivery contract:
##   0 locked, 1 offered, 2 accepted (road open), 3 cemetery cleared, 4 promoted.
## Raid progress lives in TutorialState so leaving for Hollowmere and coming
## back resumes at the right stage; the delivery contract stays session-only.
var raid_state: int = 0
var cemetery_gate: Area2D
var talking_npc: Node2D
var selected: Node2D = null
var ui: SystemInterface   # same objective tracker, minimap and guide arrow as the forest
var combat: KnightCombat
const EXIT_POS := Vector2(-110.0, 1125.0)
const CEMETERY_GATE_POS := Vector2(1150.0, 300.0)
const CEMETERY_SCENE := "res://scenes/cemetery.tscn"
const PLAYBOX_GATE_POS := Vector2(-1150.0, 300.0)
const ARENA_GATE_POS := Vector2(1150.0, 620.0)   # move in the editor if it overlaps a building
const PLAYBOX_SCENE := "res://new_dungeon.tscn"
const PURPLE_PORTAL_TEX := "res://assets/portals/purple_portal.png"
const BLACK_PORTAL_TEX := "res://assets/portals/black_portal.png"
const GREEN_PORTAL_TEX := "res://assets/portals/green_portal.png"
const SHOP_POS := Vector2(-200.0, 430.0)
const SHOP_SCALE := 0.6   # 1.0 = current size
const RUCHE_POS := Vector2(270.0, 520.0)
const PLAYBOX_FLAG := "playbox_cleared"
const PLAYBOX_PORTAL_CLOSED := "playbox_portal_closed"
const RUCHE_FLAG := "ruche_joined"
const CLEARED_FLAG := "cemetery_cleared"
const CEMETERY_PORTAL_CLOSED := "cemetery_portal_closed"
const RAID_CHECKPOINT := "raid"
var playbox_gate: Area2D
var arena_gate: Area2D
var cemetery_sign: Label
var playbox_sign: Label
var arena_sign: Label
var _returned_cemetery := false
var _returned_playbox := false
var shop: Node2D
var ruche_waiting: Ruche
var daylight: CanvasModulate
var _was_night := false
var _lamp_lights: Array[PointLight2D] = []
var prompt: Label
var dialogue_panel: PanelContainer
var dialogue_title: Label
var dialogue_body: Label
var primary_button: Button
var dialogue_kind: String = ""
var _objective_seq := 0

func _ready() -> void:
	SaveManager.apply_player_state(player)
	# Use the same foot-sized collider as the project's forest scene.
	var foot_node: CollisionShape2D = player.get_node("CollisionShape2D")
	var feet := RectangleShape2D.new()
	feet.size = Vector2(28, 16)
	foot_node.shape = feet
	foot_node.scale = Vector2.ONE
	foot_node.position = Vector2(0, 25)
	_restore_progress()
	$World/Player/VillageCamera.make_current()
	_build_interface()
	_build_forest_hud()
	_build_forest_exit()
	_build_cemetery_gate()
	_build_playbox_gate()
	_build_arena_gate()
	_handle_portal_disappear()
	_build_shop()
	_build_daylight()
	_build_ruche()
	_update_quest()
	if TutorialState.is_done("story_complete"):
		ui.set_guide(true)   # post-game: the tracker points at the Royal Arena
	elif quest_state == 0 and raid_state == 0:
		ui.toggle_guide()   # arrow on from the start: the way to the guild is never a guess
	ui.set_map_points(_map_points)
	_welcome()
	GameSettings.play_music("res://assets/audio/music/forest_ambience.ogg", 2.0)


## Coming back from Hollowmere puts the knight on the old east road, and the
## raid stage is read back from TutorialState.
func _restore_progress() -> void:
	if TutorialState.is_done(CLEARED_FLAG):
		raid_state = 3 if TutorialState.get_checkpoint(RAID_CHECKPOINT) < 4 else 4
	else:
		raid_state = clampi(TutorialState.get_checkpoint(RAID_CHECKPOINT), 0, 2)
	if raid_state > 0:
		quest_state = 2   # a raid contract only exists once the delivery is done
	if GameSettings.returning_from_cemetery:
		_returned_cemetery = true
		GameSettings.returning_from_cemetery = false
		player.position = CEMETERY_GATE_POS + Vector2(-70.0, 120.0)
	if GameSettings.returning_from_playbox:
		_returned_playbox = true
		GameSettings.returning_from_playbox = false
		player.position = PLAYBOX_GATE_POS + Vector2(70.0, 120.0)


func _welcome() -> void:
	var guide := SystemInterface.key_label(&"objective_guide")
	if TutorialState.is_done("story_complete"):
		ui.toast("BRACKENFALL", "The Royal Arena stands on the east road: endless waves, best wave %d. Follow the guide arrow (%s) east." % [TutorialState.get_checkpoint("arena"), guide], 8.0)
	elif raid_state == 3:
		ui.toast("BRACKENFALL", "Guildmaster Roderic is waiting for your raid report at the Adventurers' Guild.", 8.0)
	elif raid_state == 2:
		ui.toast("BRACKENFALL", "The raid is accepted: follow the guide arrow (%s) east along the old road to Hollowmere Cemetery." % guide, 8.0)
	elif raid_state >= 4:
		ui.toast("BRACKENFALL", "Rank E is recorded. The city of Rondalm keeps a larger guild hall, and larger contracts.", 8.0)
	else:
		ui.toast("BRACKENFALL", "Follow the main road north to the Adventurers' Guild. The south gate leads back to Whispering Woods.", 8.0)

## Same HUD stack as every other field area (FieldArea), plus the village rule
## that swinging at villagers is not allowed.
func _build_forest_hud() -> void:
	combat = FieldArea.build_combat(player, player.position)
	combat.offense_locked = true   # peaceful village: no swinging at the villagers
	ui = FieldArea.build_interface(self, player, combat, "Brackenfall")

func _set_hud(on: bool) -> void:
	var layer: CanvasLayer = combat.get("_hud") as CanvasLayer
	if layer != null:
		layer.visible = on

func _map_points() -> Array:
	var pts: Array = [[EXIT_POS, SystemInterface.BLUE], [SHOP_POS, SystemInterface.GOLD]]
	if is_instance_valid(cemetery_gate):
		pts.append([CEMETERY_GATE_POS, Color(0.35, 0.35, 0.5)])
	if is_instance_valid(playbox_gate):
		pts.append([PLAYBOX_GATE_POS, Color(0.65, 0.35, 1.0)])
	if is_instance_valid(arena_gate):
		pts.append([ARENA_GATE_POS, Color(0.95, 0.35, 0.35)])
	for b in get_tree().get_nodes_in_group("village_building"):
		pts.append([(b as Node2D).global_position + Vector2(0.0, -20.0), Color(0.95, 0.9, 0.75)])
	return pts

func _exit_pos() -> Vector2:
	return EXIT_POS

func _objective_pos() -> Vector2:
	if quest_state == 1:
		return $World/Watchman.global_position
	if raid_state == 2:
		return CEMETERY_GATE_POS
	return $World/GuildHall.global_position + Vector2(0.0, 30.0)

## Post-game: repeatable portal to the Royal Arena (opens after the ending).
func _build_arena_gate() -> void:
	# Always built, so new players can see where the arena is; sealed until the
	# crown falls, which keeps its endless waves post-game.
	var unlocked := TutorialState.is_done("story_complete")
	arena_gate = Area2D.new()
	arena_gate.name = "ArenaPortal"
	arena_gate.set_script(preload("res://scripts/village_gate.gd"))
	arena_gate.target_scene = "res://scenes/arena.tscn"
	arena_gate.destination = "Royal Arena"
	arena_gate.needs_tutorial = false
	arena_gate.locked_text = "Royal Arena - sealed until the Crown falls"
	$World.add_child(arena_gate)
	arena_gate.position = ARENA_GATE_POS
	arena_gate.set_enabled(unlocked)
	PortalVisual.attach(arena_gate, GREEN_PORTAL_TEX, Color(0.9, 0.3, 0.3), 2.6)

	arena_sign = Label.new()
	arena_sign.name = "ArenaSign"
	arena_sign.text = "ROYAL ARENA\nEAST ROAD"
	arena_sign.add_theme_font_override("font", FONT)
	arena_sign.add_theme_font_size_override("font_size", 15)
	arena_sign.add_theme_color_override("font_color", CREAM)
	arena_sign.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.04, 0.95))
	arena_sign.add_theme_constant_override("outline_size", 5)
	arena_sign.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	arena_sign.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arena_sign.position = ARENA_GATE_POS + Vector2(-105.0, -145.0)
	arena_sign.size = Vector2(210.0, 44.0)
	add_child(arena_sign)


## The old east road: black portal to Hollowmere Cemetery.
func _build_cemetery_gate() -> void:
	if TutorialState.is_done(CEMETERY_PORTAL_CLOSED) and not _returned_cemetery:
		return
	cemetery_gate = Area2D.new()
	cemetery_gate.name = "CemeteryPortal"
	cemetery_gate.set_script(preload("res://scripts/village_gate.gd"))
	cemetery_gate.target_scene = CEMETERY_SCENE
	cemetery_gate.destination = "Hollowmere Cemetery"
	cemetery_gate.needs_tutorial = false
	cemetery_gate.locked_text = "Hollowmere Cemetery - cleared"
	$World.add_child(cemetery_gate)
	cemetery_gate.position = CEMETERY_GATE_POS
	PortalVisual.attach(cemetery_gate, BLACK_PORTAL_TEX, Color(0.45, 0.45, 0.62), 2.6)
	cemetery_gate.set_enabled(not TutorialState.is_done(CLEARED_FLAG))

	cemetery_sign = Label.new()
	cemetery_sign.name = "CemeterySign"
	cemetery_sign.text = "HOLLOWMERE CEMETERY\nBLACK PORTAL"
	cemetery_sign.add_theme_font_override("font", FONT)
	cemetery_sign.add_theme_font_size_override("font_size", 15)
	cemetery_sign.add_theme_color_override("font_color", CREAM)
	cemetery_sign.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.04, 0.95))
	cemetery_sign.add_theme_constant_override("outline_size", 5)
	cemetery_sign.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cemetery_sign.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cemetery_sign.position = CEMETERY_GATE_POS + Vector2(-105.0, -145.0)
	cemetery_sign.size = Vector2(210.0, 44.0)
	add_child(cemetery_sign)


## The west road rift: purple portal to the Dungeon (res://new_dungeon.tscn).
func _build_playbox_gate() -> void:
	if TutorialState.is_done(PLAYBOX_PORTAL_CLOSED) and not _returned_playbox:
		return
	playbox_gate = Area2D.new()
	playbox_gate.name = "DungeonPortal"
	playbox_gate.set_script(preload("res://scripts/village_gate.gd"))
	playbox_gate.target_scene = PLAYBOX_SCENE
	playbox_gate.destination = "The Dungeon"
	playbox_gate.needs_tutorial = false
	playbox_gate.locked_text = "The Dungeon - cleared"
	$World.add_child(playbox_gate)
	playbox_gate.position = PLAYBOX_GATE_POS
	PortalVisual.attach(playbox_gate, PURPLE_PORTAL_TEX, Color(0.65, 0.25, 1.0), 2.6)
	playbox_gate.set_enabled(not TutorialState.is_done(PLAYBOX_FLAG))

	playbox_sign = Label.new()
	playbox_sign.name = "PlayboxSign"
	playbox_sign.text = "THE DUNGEON\nPURPLE PORTAL"
	playbox_sign.add_theme_font_override("font", FONT)
	playbox_sign.add_theme_font_size_override("font_size", 15)
	playbox_sign.add_theme_color_override("font_color", CREAM)
	playbox_sign.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.04, 0.95))
	playbox_sign.add_theme_constant_override("outline_size", 5)
	playbox_sign.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	playbox_sign.mouse_filter = Control.MOUSE_FILTER_IGNORE
	playbox_sign.position = PLAYBOX_GATE_POS + Vector2(-105.0, -145.0)
	playbox_sign.size = Vector2(210.0, 44.0)
	add_child(playbox_sign)


func _handle_portal_disappear() -> void:
	var close_cemetery := TutorialState.is_done(CLEARED_FLAG) and (_returned_cemetery or not TutorialState.is_done(CEMETERY_PORTAL_CLOSED))
	var close_dungeon := TutorialState.is_done(PLAYBOX_FLAG) and (_returned_playbox or not TutorialState.is_done(PLAYBOX_PORTAL_CLOSED))
	if not close_cemetery and not close_dungeon:
		return
	await get_tree().create_timer(0.55).timeout
	if not is_inside_tree():
		return
	if close_cemetery and is_instance_valid(cemetery_gate):
		TutorialState.mark_done(CEMETERY_PORTAL_CLOSED)
		PortalVisual.play_disappear(cemetery_gate, cemetery_sign, Color(0.55, 0.55, 0.72))
		cemetery_gate = null
		cemetery_sign = null
		ui.toast("PORTAL CLOSED", "Hollowmere Cemetery is cleared. The black portal collapses into shadow.", 6.0, Color(0.65, 0.68, 0.82))
	if close_dungeon and is_instance_valid(playbox_gate):
		TutorialState.mark_done(PLAYBOX_PORTAL_CLOSED)
		PortalVisual.play_disappear(playbox_gate, playbox_sign, Color(0.65, 0.25, 1.0))
		playbox_gate = null
		playbox_sign = null
		ui.toast("PORTAL CLOSED", "The Dungeon is cleared. The purple portal vanishes into the void!", 6.0, Color(0.75, 0.45, 1.0))


## The armory stall from the forest, brought into the village so Rank E gold has
## somewhere to go. Its interaction area is baked at an offset, hence the shift.
func _build_shop() -> void:
	shop = preload("res://scenes/equipment_shop.tscn").instantiate() as Node2D
	shop.name = "ArmoryStall"
	$World.add_child(shop)
	shop.scale = Vector2.ONE * SHOP_SCALE
	shop.position = SHOP_POS - Vector2(363.0, 200.0) * SHOP_SCALE
	# The stall carries its own name plate and [E] prompt (see equipment_shop.gd).


## Day/night: twelfth of the world clock. Village NPCs go quiet indoors at night.
func _build_daylight() -> void:
	daylight = FieldArea.add_tint(self, WorldClock.tint(), "Daylight")
	_was_night = WorldClock.is_night()
	_villagers_night(_was_night)
	# Lantern props (Sprite2D using lantern.png) get a glow that follows the clock.
	for prop in $World.get_children():
		var spr := prop.get_node_or_null("Sprite2D") as Sprite2D
		if spr != null and spr.texture != null and spr.texture.resource_path.ends_with("lantern.png"):
			_lamp_lights.append(_add_lamp_light(prop as Node2D, Vector2(0, -70)))


## Warm glow for a lantern prop; energy is driven by _apply_daylight (0 by day).
func _add_lamp_light(parent: Node2D, at: Vector2) -> PointLight2D:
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
	light.texture_scale = 2.6
	light.color = Color(1.0, 0.85, 0.55)
	light.energy = 0.0
	parent.add_child(light)
	return light


func _apply_daylight() -> void:
	if daylight == null:
		return
	daylight.color = WorldClock.tint()
	var energy := 1.05 if WorldClock.is_night() else (0.55 if WorldClock.is_dusk() else 0.0)
	for l in _lamp_lights:
		l.energy = energy
	var night := WorldClock.is_night()
	if night == _was_night:
		return
	_was_night = night
	_villagers_night(night)
	if ui == null:
		return
	if night:
		ui.toast("NIGHTFALL  //  %s" % WorldClock.clock_text(),
			"Lanterns are lit and the village has gone indoors. The old road is never quieter than it is now.",
			6.0, Color(0.62, 0.72, 1.0))
	else:
		ui.toast("DAWN  //  %s" % WorldClock.clock_text(),
			"Brackenfall wakes. Smoke from the Lantern Inn, and the guild counter opens.",
			5.0, Color(1.0, 0.86, 0.62))


func _villagers_night(night: bool) -> void:
	for npc in get_tree().get_nodes_in_group("village_npc"):
		if npc.has_method("set_night"):
			npc.call("set_night", night)


## Ruche waits by the well until the promotion, then falls in beside the knight.
func _build_ruche() -> void:
	if TutorialState.is_done(RUCHE_FLAG):
		Ruche.spawn_if_joined($World, player)
		return
	ruche_waiting = Ruche.create()
	ruche_waiting.name = "Ruche"
	ruche_waiting.waiting = true
	$World.add_child(ruche_waiting)
	ruche_waiting.global_position = RUCHE_POS


func _playbox_pos() -> Vector2:
	return PLAYBOX_GATE_POS


func summon_cemetery_portal() -> void:
	TutorialState.clear_flag(CLEARED_FLAG)
	TutorialState.clear_flag(CEMETERY_PORTAL_CLOSED)
	_returned_cemetery = false
	if not is_instance_valid(cemetery_gate):
		_build_cemetery_gate()
	if is_instance_valid(cemetery_gate):
		cemetery_gate.set_enabled(true)
	if is_instance_valid(ui):
		ui.toast("PORTAL SUMMONED", "Hollowmere Cemetery portal & monsters restored!", 4.0)


func summon_dungeon_portal() -> void:
	TutorialState.clear_flag(PLAYBOX_FLAG)
	TutorialState.clear_flag(PLAYBOX_PORTAL_CLOSED)
	_returned_playbox = false
	if not is_instance_valid(playbox_gate):
		_build_playbox_gate()
	if is_instance_valid(playbox_gate):
		playbox_gate.set_enabled(true)
	if is_instance_valid(ui):
		ui.toast("PORTAL SUMMONED", "Dungeon portal & monsters restored!", 4.0)


## South exit, west of the Watchman so their prompts never overlap: green portal back to the forest road.
func _build_forest_exit() -> void:
	var gate := Area2D.new()
	gate.name = "ForestPortal"
	gate.set_script(preload("res://scripts/village_gate.gd"))
	gate.target_scene = "res://scenes/forest.tscn"
	gate.destination = "Whispering Woods"
	gate.needs_tutorial = false
	gate.entering.connect(func() -> void: GameSettings.returning_from_village = true)
	$World.add_child(gate)
	gate.position = EXIT_POS
	PortalVisual.attach(
		gate,
		GREEN_PORTAL_TEX,
		Color(0.25, 1.0, 0.42),
		0.85,
		Vector2i(172, 144),
		true,
		Vector2.ZERO,
		Vector2.ZERO,
		0.85,
		-26.0,
		6,
		false
	)


func _exit_tree() -> void:
	# Don't leave the shared status HUD hidden if the scene changes mid-dialogue.
	if is_instance_valid(PlayerStatusHUD):
		PlayerStatusHUD.show_hud()

func _process(delta: float) -> void:
	WorldClock.advance(delta)
	_apply_daylight()
	if dialogue_panel == null:
		return
	for npc in get_tree().get_nodes_in_group("village_npc"):
		var tag: CanvasItem = npc.get_node_or_null("NameTag") as CanvasItem
		if tag != null:
			tag.visible = false
	if dialogue_panel.visible:
		prompt.visible = false
		return
	selected = _closest_interaction()
	prompt.visible = selected != null
	if selected != null:
		if selected.is_in_group("ruche_waiting"):
			prompt.text = "[E]  Talk to Ruche"
		elif selected.is_in_group("village_npc"):
			var tag: CanvasItem = selected.get_node("NameTag") as CanvasItem
			tag.visible = true
			prompt.text = "[E]  Talk to " + str(selected.get("display_name"))
		elif bool(selected.get("is_guild")):
			prompt.text = "[E]  Read the guild notice"
		else:
			prompt.text = "[E]  Inspect " + str(selected.get("display_name"))

func _closest_interaction() -> Node2D:
	var closest: Node2D = null
	var closest_distance: float = 105.0
	var player_feet: Vector2 = player.global_position + Vector2(0, 25)
	var candidates: Array = get_tree().get_nodes_in_group("village_npc")
	candidates.append_array(get_tree().get_nodes_in_group("village_building"))
	candidates.append_array(get_tree().get_nodes_in_group("ruche_waiting"))
	for item in candidates:
		var target: Node2D = item as Node2D
		var anchor: Vector2 = target.global_position
		if target.is_in_group("village_building"):
			anchor += Vector2(0, 30)
		var distance: float = player_feet.distance_to(anchor)
		if distance < closest_distance:
			closest_distance = distance
			closest = target
	return closest

func _unhandled_input(event: InputEvent) -> void:
	if dialogue_panel == null:
		return
	if dialogue_panel.visible:
		if event.is_action_pressed("ui_cancel"):
			_close_dialogue()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("interact"):
			_primary_action()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("interact") and selected != null:
		_interact(selected)
		get_viewport().set_input_as_handled()

func _interact(target: Node2D) -> void:
	if target.is_in_group("ruche_waiting"):
		_ruche_dialogue()
		return
	_talk_to(target)
	if target.is_in_group("village_building"):
		if bool(target.get("is_guild")):
			_guild_dialogue()
		else:
			_open_dialogue(str(target.get("display_name")), str(target.get("description")), "close")
		return
	if str(target.get("quest_role")) == "guildmaster":
		_guild_dialogue()
	elif str(target.get("quest_role")) == "watchman" and quest_state == 1:
		quest_state = 2
		gold_hud.call("add_gold", 75)
		_update_quest()
		_open_dialogue("NIGHT WATCHMAN", "The guild seal! I'll take the next watch. Thank you, knight. The guild has paid you 75 gold.\n\nGuildmaster Roderic posted a promotion notice while you were on the road.", "close")
	else:
		_open_dialogue(str(target.get("display_name")).to_upper(), _npc_line(target), "close")


## Villagers are spritesheets now: face the knight and use the talking frames.
func _talk_to(target: Node2D) -> void:
	if not target.is_in_group("village_npc"):
		return
	talking_npc = target
	target.call("start_talking")


func _guild_dialogue() -> void:
	if quest_state == 0:
		_open_dialogue("ADVENTURERS' GUILD", "A QUIET DELIVERY\n\nCarry the guild seal to the Night Watchman at the south gate. Reward: 75 gold.", "guild_offer")
	elif quest_state == 1:
		_open_dialogue("ADVENTURERS' GUILD", "The Night Watchman is waiting by the south gate. Deliver the seal and the guild will pay you 75 gold.", "close")
	elif raid_state == 0:
		_open_dialogue("ADVENTURERS' GUILD",
			"E-RANK PROMOTION  //  RAID QUEST\n\nThe old cemetery on the east road has gone quiet in the wrong way. Ghouls walk between the graves and a Ghoul Head has risen to lead them.\n\nClear the cemetery and the guild registers you as E-rank. Reward: 300 gold, and a rank with weight behind it.\n\nYou are a Heavy Knight who knows the rules. You can do this alone.",
			"raid_offer")
	elif raid_state == 2:
		_open_dialogue("ADVENTURERS' GUILD", "The cemetery lies on the old east road, past the storehouse. Press %s for the guide arrow. Come back with the Ghoul Head destroyed." % SystemInterface.key_label(&"objective_guide"), "close")
	elif raid_state == 3:
		_open_dialogue("RANK PROMOTION",
			"Guildmaster Roderic turns the Ghoul Head's fang over in his hand, then stamps your guild card.\n\n\"E-rank. No examiner has cleared Hollowmere alone before.\"\n\nPromotion recorded. Reward: 300 gold.\n\nFrom here the road runs on to Rondalm, the city of adventurers.",
			"promotion")
	else:
		_open_dialogue("ADVENTURERS' GUILD", "E-rank, and nobody at this counter argues with it now. Brackenfall is glad to have you, knight.", "close")


## The village's opinion of a Heavy Knight changes once Rank E is recorded.
## Keyed by display name; unknown villagers keep their authored line plus a
## short rank-aware addendum.
const RANK_E_LINES := {
	"Errand Boy": "E-rank already? The guild clerk said your class was a dead end. He says that about everything he can't lift.",
	"Midwife": "Hollowmere, alone. My grandmother wouldn't walk that road at noon, let alone through the ghouls. Sit down before you fall down.",
	"Tavern Cook": "A hero's portion tonight, and no argument. Rank E or not, you still look like you haven't eaten since the exile.",
	"Potter": "I'll trade you a good jug for the story. Everyone wants the story, and nobody wants to walk to the cemetery to get it.",
	"Weaver": "I wove a sash for the last knight who took a guild raid. Yours will be blue, I think. It suits shields.",
	"Ferryman": "The city boat runs to Rondalm twice a month. With that crest on your chest, the fare might even be honest.",
	"Tinker": "That shield has taken real hits. Bring it by and I'll show you how to make the rim bite back.",
	"Old Man": "I remember when a Heavy Knight was worth three of anything else. Funny how the guild forgets, and then remembers.",
}

func _npc_line(target: Node2D) -> String:
	var base := str(target.get("dialogue"))
	if raid_state < 4:
		return base
	var who := str(target.get("display_name"))
	if RANK_E_LINES.has(who):
		return str(RANK_E_LINES[who])
	return base + "  (They have heard about Hollowmere.)"


func _ruche_dialogue() -> void:
	if not TutorialState.is_done(RUCHE_FLAG):
		if raid_state < 4:
			_open_dialogue("RUCHE",
				"You're the Heavy Knight everyone is polite about behind his back.\n\nI'm Ruche. I read the dice, and the dice say your class isn't defective, it's just expensive. Come find me once the guild stops treating you like cargo.",
				"close")
		else:
			_open_dialogue("RUCHE",
				"E-rank! I heard. Nobody clears Hollowmere alone, and you did it in a class they exiled you for.\n\nTake me with you. I throw dice, I find things, and I'm the only person in Brackenfall who thinks 'defective' is a compliment.\n\nI'll follow you into the Playbox.",
				"ruche_join")
		return
	_open_dialogue("RUCHE", "The dice are warm today. Whatever is down that rift, it hasn't met us yet.", "close")


func _join_ruche() -> void:
	TutorialState.mark_done(RUCHE_FLAG)
	if is_instance_valid(ruche_waiting):
		ruche_waiting.queue_free()
		ruche_waiting = null
	Ruche.spawn_if_joined($World, player)
	SaveManager.save_game()
	ui.toast("PARTY", "Ruche joined.\n\nShe follows you, throws a die at whatever gets close (1-6, harder on a 6), and raises the drop rate of everything that dies nearby.",
		9.0, Color(0.85, 0.8, 0.55))


func _primary_action() -> void:
	if dialogue_kind == "ruche_join":
		_join_ruche()
		dialogue_kind = "close"
		dialogue_title.text = "RUCHE JOINED"
		dialogue_body.text = "She falls in beside you, already shaking the dice.\n\nThe west road's Playbox rift is open."
		primary_button.text = "[E]  CLOSE"
		GameSettings.play_ui(GameSettings.UI_CONFIRM)
		return
	if dialogue_kind == "guild_offer":
		quest_state = 1
		_update_quest()
		dialogue_kind = "close"
		dialogue_title.text = "CONTRACT ACCEPTED"
		dialogue_body.text = "Deliver the guild seal to the Night Watchman at the south gate."
		primary_button.text = "[E]  CLOSE"
		GameSettings.play_ui(GameSettings.UI_CONFIRM)
	elif dialogue_kind == "raid_offer":
		raid_state = 2
		TutorialState.set_checkpoint(RAID_CHECKPOINT, 2)
		if is_instance_valid(cemetery_gate):
			cemetery_gate.set_enabled(true)
		_update_quest()
		dialogue_kind = "close"
		dialogue_title.text = "RAID ACCEPTED"
		dialogue_body.text = "Leave Brackenfall by the old east road. The guide arrow (%s) points the way to Hollowmere Cemetery." % SystemInterface.key_label(&"objective_guide")
		primary_button.text = "[E]  CLOSE"
		GameSettings.play_ui(GameSettings.UI_CONFIRM)
	elif dialogue_kind == "promotion":
		raid_state = 4
		TutorialState.set_checkpoint(RAID_CHECKPOINT, 4)
		TutorialState.mark_done("guild_rank_e")
		gold_hud.call("add_gold", 300)
		# Rank E opens the west rift in this same session, not only on reload.
		if is_instance_valid(playbox_gate):
			playbox_gate.set_enabled(true)
		_update_quest()
		dialogue_kind = "close"
		dialogue_title.text = "RANK E"
		dialogue_body.text = "Promotion recorded with the adventurers' guild. 300 gold received.\n\nThe roads out of Brackenfall are open to you now."
		primary_button.text = "[E]  CLOSE"
		GameSettings.play_ui(GameSettings.UI_CONFIRM)
	else:
		_close_dialogue()

func _open_dialogue(title: String, body: String, kind: String) -> void:
	dialogue_kind = kind
	if is_instance_valid(combat):
		combat.set_input_locked(true)   # no swinging or Risk while a villager talks
	dialogue_title.text = title
	dialogue_body.text = body
	if kind == "guild_offer":
		primary_button.text = "[E]  ACCEPT CONTRACT"
	elif kind == "raid_offer":
		primary_button.text = "[E]  ACCEPT THE RAID"
	elif kind == "promotion":
		primary_button.text = "[E]  CLAIM RANK E"
	elif kind == "ruche_join":
		primary_button.text = "[E]  TAKE RUCHE ALONG"
	else:
		primary_button.text = "[E]  CLOSE"
	dialogue_panel.visible = true
	prompt.visible = false
	player.velocity = Vector2.ZERO
	player.set_physics_process(false)
	var sprite: AnimatedSprite2D = player.get_node("AnimatedSprite2D")
	sprite.play("idle_down")
	_set_hud(false)
	gold_hud.visible = false
	GameSettings.play_ui(GameSettings.UI_CONFIRM)

func _close_dialogue() -> void:
	dialogue_panel.visible = false
	if is_instance_valid(combat):
		combat.set_input_locked(false)
	player.set_physics_process(true)
	_set_hud(true)
	gold_hud.visible = true
	if is_instance_valid(talking_npc):
		talking_npc.call("stop_talking")
	talking_npc = null


func _update_quest() -> void:
	_objective_seq += 1
	var seq := _objective_seq
	if quest_state == 0:
		ui.set_objective("Visit the Adventurers' Guild", _objective_pos)
	elif quest_state == 1:
		ui.set_objective("Deliver the seal to the Night Watchman at the south gate", _objective_pos)
	elif raid_state == 0:
		ui.set_objective("Report to the Adventurers' Guild for your next contract", _objective_pos)
	elif raid_state == 2:
		ui.set_objective("Take the old east road to Hollowmere Cemetery", _objective_pos)
	elif raid_state == 3:
		ui.set_objective("Report to Guildmaster Roderic at the Adventurers' Guild", _objective_pos)
	else:
		# The promotion is the chapter's last beat. When the village loads with the
		# story already finished there is nothing on the tracker to complete, so the
		# closing objective is set straight away.
		if ui.objective_world_pos() != Vector2.INF:
			ui.set_objective("")   # tracker shows OBJECTIVE COMPLETE, then fades
			await get_tree().create_timer(2.5).timeout
			if seq != _objective_seq or not is_inside_tree():
				return
		if TutorialState.is_done("story_complete") and is_instance_valid(arena_gate):
			ui.set_objective("Challenge the Royal Arena on the east road", func() -> Vector2: return ARENA_GATE_POS)
		elif TutorialState.is_done(PLAYBOX_FLAG):
			ui.set_objective("Rondalm is the next road. Explore Brackenfall until then", _exit_pos)
		else:
			ui.set_objective("Cross the Playbox rift on the west road", _playbox_pos)

func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.09, 0.07, 0.95)
	style.border_color = Color("#b68a48")
	style.set_border_width_all(2)
	style.set_corner_radius_all(7)
	style.content_margin_left = 18
	style.content_margin_right = 18
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	return style

func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_constant_override("outline_size", 3)
	label.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.04, 0.95))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _build_interface() -> void:
	var layer := CanvasLayer.new()
	layer.name = "VillageInterface"
	layer.layer = 40
	add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	var title := _label("BRACKENFALL", 23, GOLD)
	title.add_theme_font_override("font", FONT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.set_anchors_preset(Control.PRESET_CENTER_TOP)
	title.offset_left = -220
	title.offset_right = 220
	title.offset_top = 20
	title.offset_bottom = 58
	root.add_child(title)

	prompt = _label("", 19, CREAM)
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	prompt.offset_left = -300
	prompt.offset_right = 300
	prompt.offset_top = -160
	prompt.offset_bottom = -127
	prompt.visible = false
	root.add_child(prompt)

	dialogue_panel = PanelContainer.new()
	dialogue_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	dialogue_panel.offset_left = -430
	dialogue_panel.offset_right = 430
	dialogue_panel.offset_top = -235
	dialogue_panel.offset_bottom = -25
	dialogue_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	dialogue_panel.custom_minimum_size = Vector2(860.0, 210.0)
	dialogue_panel.add_theme_stylebox_override("panel", _panel_style())
	dialogue_panel.visible = false
	root.add_child(dialogue_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	dialogue_panel.add_child(box)
	dialogue_title = _label("", 21, GOLD)
	dialogue_title.add_theme_font_override("font", FONT)
	box.add_child(dialogue_title)
	dialogue_body = _label("", 18, CREAM)
	dialogue_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialogue_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(dialogue_body)
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 12)
	box.add_child(actions)
	primary_button = Button.new()
	primary_button.text = "[E]  CLOSE"
	primary_button.pressed.connect(_primary_action)
	actions.add_child(primary_button)
	var close_button := Button.new()
	close_button.text = "ESC  BACK"
	close_button.pressed.connect(_close_dialogue)
	actions.add_child(close_button)
