@tool
extends Node2D
## WHISPERING WOODS
## Procedural open-world forest with streaming chunks.
## The first visit runs the story tutorial (forest_tutorial_manager.gd); once
## it is done the woods are free exploration with optional slime training.

const PLAYER_SCENE: PackedScene = preload("res://scenes/player.tscn")

## Heavy Knight class defense (player.gd base_defense is 0 for everyone else).
## Equipment adds on top. Raana's hit (6) is fully cancelled by this, which is
## what lets Rampart fire in the tutorial. Tune here.
const HEAVY_KNIGHT_BASE_DEFENSE := 12

var _combat: KnightCombat
var _system_ui: SystemInterface
var _tutorial: ForestTutorialManager
var _daylight: CanvasModulate = null
var _was_night: bool = false
var _night_lights: Array[PointLight2D] = []
var _castle_gate: Area2D = null
var _castle_knights_total := 3
var _castle_knights_dead := 0
var _castle_warned := false

const CASTLE_POS := Vector2(0.0, -1350.0)
const CASTLE_CLEAR_RADIUS := 420.0
const CASTLE_TEX: Texture2D = preload("res://assets/castle/forest_castle.png")
const ROYAL_KNIGHT_SCENE: PackedScene = preload("res://scenes/royal_knight.tscn")
const FOREST_SLIME_SCENE: PackedScene = preload("res://scenes/forest_slime.tscn")
const FOREST_WOLF_SCENE: PackedScene = preload("res://scenes/forest_wolf.tscn")
const FOREST_GOBLIN_SCENE: PackedScene = preload("res://goblin.tscn")
const FOREST_ORC_WARRIOR_SCENE: PackedScene = preload("res://orc_warrior.tscn")
const FOREST_ORC_WARCHIEF_SCENE: PackedScene = preload("res://orc_warchief.tscn")

const FOREST_DIR := "res://assets/forest/"
const FOREST_MUSIC := "res://assets/audio/music/forest_ambience.ogg"
const FOREST_BGM := "res://assets/audio/music/forest_theme.mp3"

# -------------------------------------------------------------------------
# WORLD SETTINGS
# -------------------------------------------------------------------------

const WORLD_SEED := 20261108
const CELL := 64
const CHUNK_CELLS := 16
const CHUNK_PX := CELL * CHUNK_CELLS

const LOAD_RADIUS := 1
const UNLOAD_RADIUS := 2

const SPAWN := Vector2.ZERO
const VILLAGE_GATE_X := 2400.0   # on the main road, far east of the camp
const PLAZA_RADIUS := 170.0
const CLEARING_RADIUS := 420.0

const FOOT := 34.0

# -------------------------------------------------------------------------
# TERRAIN TYPES
# -------------------------------------------------------------------------

const T_GRASS := 0
const T_DIRT := 1
const T_WATER := 2

# -------------------------------------------------------------------------
# TERRAIN SETTINGS
# -------------------------------------------------------------------------

const PATH_WIDTH := 0.105

# Smaller values create more water.
const WATER_LEVEL := 0.06
const POND_SPACING := 1900.0

const TREE_GRID := 6
const LANDMARK_CHANCE := 0.22
const MAIN_ROAD_WIDTH := 60.0

const SHADE_LIGHT := 1.06
const SHADE_DARK := 0.88

# -------------------------------------------------------------------------
# TREES
# -------------------------------------------------------------------------

const TREES := [
	{"tex": "tree_big_0", "scale": 0.90, "col": Vector2(39, 23), "w": 5},
	{"tex": "tree_big_1", "scale": 0.90, "col": Vector2(39, 23), "w": 5},
	{"tex": "tree_big_2", "scale": 0.81, "col": Vector2(42, 23), "w": 4},
	{"tex": "tree_mid_0", "scale": 0.96, "col": Vector2(31, 21), "w": 3},
	{"tex": "pine", "scale": 0.87, "col": Vector2(29, 21), "w": 4},
	{"tex": "bush_tree_0", "scale": 0.90, "col": Vector2(31, 21), "w": 2},
	{"tex": "bush_tree_1", "scale": 0.90, "col": Vector2(31, 21), "w": 2},
	{"tex": "bush_tree_2", "scale": 0.87, "col": Vector2(31, 21), "w": 2},
	{"tex": "dead_tree", "scale": 0.78, "col": Vector2(23, 18), "w": 1},
]

# -------------------------------------------------------------------------
# ROCKS
# -------------------------------------------------------------------------

const ROCKS := [
	{"tex": "rock_big", "scale": 0.78, "col": Vector2(99, 39), "w": 2},
	{"tex": "rock_1", "scale": 0.72, "col": Vector2(73, 29), "w": 3},
	{"tex": "rock_2", "scale": 0.72, "col": Vector2(44, 26), "w": 3},
	{"tex": "rock_3", "scale": 0.72, "col": Vector2(39, 23), "w": 3},
	{"tex": "rock_4", "scale": 0.72, "col": Vector2(34, 18), "w": 3},
]

# -------------------------------------------------------------------------
# DECORATIONS
# -------------------------------------------------------------------------

const DECOR := [
	{"tex": "flowers_0", "scale": 0.72, "w": 3},
	{"tex": "flowers_1", "scale": 0.72, "w": 3},
	{"tex": "flowers_2", "scale": 0.72, "w": 3},
	{"tex": "flowers_3", "scale": 0.66, "w": 3},
	{"tex": "flowers_4", "scale": 0.72, "w": 3},
	{"tex": "flowers_5", "scale": 0.72, "w": 3},
	{"tex": "tuft_0", "scale": 0.60, "w": 4},
	{"tex": "tuft_1", "scale": 0.60, "w": 4},
	{"tex": "tuft_2", "scale": 0.60, "w": 4},
	{"tex": "tuft_3", "scale": 0.60, "w": 3},
	{"tex": "tuft_4", "scale": 0.60, "w": 4},
	{"tex": "tuft_5", "scale": 0.60, "w": 4},
	{"tex": "tuft_6", "scale": 0.60, "w": 4},
	{"tex": "grass_a", "scale": 0.66, "w": 3},
	{"tex": "mushroom", "scale": 0.60, "w": 1},
	{"tex": "bush_small", "scale": 0.72, "w": 2},
]

const GROUND_FILES := {
	T_GRASS: ["grass_0"],
	T_DIRT: ["dirt_0", "dirt_1", "dirt_2"],
	T_WATER: ["water_0", "water_1"],
}

# -------------------------------------------------------------------------
# EDITOR PREVIEW
# -------------------------------------------------------------------------

@export var refresh_preview: bool = false:
	set(value):
		refresh_preview = false
		if value and Engine.is_editor_hint() and is_inside_tree():
			_build_editor_preview()

## Size tuning for generated props (Inspector). 1.0 = unchanged.
@export_range(0.1, 2.0, 0.01) var prop_scale: float = 1.0
## Extra multiplier per texture name, e.g. {"tree_big_0": 0.7, "rock_big": 0.5}.
@export var prop_scale_by_tex: Dictionary = {}

# -------------------------------------------------------------------------
# VARIABLES
# -------------------------------------------------------------------------

var player: CharacterBody2D
var camera: Camera2D

var _erase_zones: Array[Vector3] = []

var _ground_root: Node2D
var _props_root: Node2D

# Noise generators.
var _water_noise := FastNoiseLite.new()
var _water_detail_noise := FastNoiseLite.new()

var _path_noise_a := FastNoiseLite.new()
var _path_noise_b := FastNoiseLite.new()

var _density_noise := FastNoiseLite.new()
var _edge_noise := FastNoiseLite.new()

var _textures: Dictionary = {}

var _grass_shades: Array = []
var _dirt_tiles: Array = []
var _water_tiles: Array = []

var _chunks: Dictionary = {}
var _load_queue: Array[Vector2i] = []

var _last_center := Vector2i(1 << 30, 1 << 30)

var _hud_layer: CanvasLayer
var _title_box: VBoxContainer
var _hint_label: Label


# =========================================================================
# READY
# =========================================================================

func _ready() -> void:
	if Engine.is_editor_hint():
		_build_editor_preview()
		return

	_setup_noise()
	_prepare_ground_tiles()
	_create_roots()
	_collect_erase_zones()
	_adopt_handmade_props()

	_setup_atmosphere()
	_spawn_player()
	_build_camp()
	_build_village_gate()
	_build_castle()
	_spawn_post_dungeon_mobs()
	_setup_hud()

	_setup_combat_and_tutorial()
	# The combat HUD already presents the live status at the upper left. Hide
	# the legacy lower-left status panel in the forest to avoid duplicate HUDs.
	for status_hud in get_tree().get_nodes_in_group("player_status_hud"):
		status_hud.call("hide_hud")

	_refresh_streaming(_chunk_of(player.global_position))

	while not _load_queue.is_empty():
		var first: Vector2i = _load_queue.pop_front()
		if not _chunks.has(first):
			_load_chunk(first)

	_setup_forest_audio()

	await _fade_in_from_cinematic()

	_show_area_title()

	# Start the story tutorial after the title has had its moment. A completed
	# tutorial (saved) goes straight to free exploration; no restarts on reload.
	await get_tree().create_timer(2.5).timeout
	if is_instance_valid(_tutorial):
		_tutorial.start()


# =========================================================================
# COMBAT + TUTORIAL
# =========================================================================

func _setup_combat_and_tutorial() -> void:
	player.set("base_defense", HEAVY_KNIGHT_BASE_DEFENSE)
	player.call("recalculate_stats")

	_combat = KnightCombat.new()
	_combat.name = "KnightCombat"
	player.add_child(_combat)
	_combat.respawn_position = player.position

	_system_ui = SystemInterface.new()
	_system_ui.name = "SystemInterface"
	add_child(_system_ui)
	_system_ui.setup(player, _combat)
	_system_ui.set_map_points(_map_points)
	_system_ui.optional_training_requested.connect(_offer_optional_training)

	if TutorialState.is_done(ForestTutorialManager.ID):
		_free_exploration()
		return

	_tutorial = ForestTutorialManager.new()
	_tutorial.name = "ForestTutorialManager"
	add_child(_tutorial)
	_tutorial.setup(self, player, _combat, _system_ui, SPAWN)
	_tutorial.finished.connect(_free_exploration, CONNECT_ONE_SHOT)


## After the tutorial: System hotkeys on, and the optional slime training
## (combat_tutorial.gd) teaches Swing, Guard, Bash, Slam and potions.
func _free_exploration() -> void:
	_system_ui.hotkeys_enabled = true
	if TutorialState.is_done("village_visited"):
		_point_to_castle()   # chapter two: the road now runs north
	else:
		_point_to_village()


## Until the player has visited Brackenfall once: objective + guide arrow to the gate.
func _point_to_village() -> void:
	if TutorialState.is_done("village_visited"):
		return
	var gate := _village_gate_pos()
	_system_ui.set_objective("Follow the road east to Brackenfall Village", func() -> Vector2: return gate)
	_system_ui.set_guide(true)
	while true:
		await get_tree().create_timer(0.5).timeout
		if not is_inside_tree() or not is_instance_valid(player):
			return
		if player.global_position.distance_to(gate) < 260.0:
			_system_ui.set_objective("")
			return


## Once Brackenfall has been seen, the tracker and the arrow point north at the
## castle so the final boss is never an unexplained walk into the trees.
func _point_to_castle() -> void:
	if TutorialState.is_done("castle_king_defeated"):
		return   # the throne is settled; never point at a King who is already gone
	var gate_pos := func() -> Vector2: return CASTLE_POS + Vector2(0.0, 178.0)
	if TutorialState.is_done("forest_castle_unlocked"):
		_system_ui.set_objective("Enter the Royal Castle - the King awaits", gate_pos)
	else:
		_system_ui.set_objective(
			"Reach the Royal Castle north of the woods and defeat its 3 Knights (%d/%d)" % [_castle_knights_dead, _castle_knights_total],
			gate_pos
		)
	_system_ui.set_guide(true)


func _offer_optional_training() -> void:
	if get_node_or_null("CombatTutorial") != null:
		return
	if TutorialState.is_done("combat_lessons"):
		_system_ui.toast("TRAINING ARCHIVE", "Combat training is already complete. Press T to review this notice.", 5.0)
		return
	var choice := await _system_ui.ask("OPTIONAL COMBAT TRAINING",
		"A training simulation is available at the forest clearing. It covers Heavy Swing, Guard, Perfect Guard, Shield Bash, Ground Slam, and Health Potion use. You may decline and return at any time with T.",
		["Begin training", "Not now"])
	if choice != 0 or not is_inside_tree() or not is_instance_valid(_combat):
		return
	var lessons := CombatTutorial.new()
	lessons.name = "CombatTutorial"
	add_child(lessons)
	lessons.setup(_combat, _props_root, SPAWN)


# =========================================================================
# ROOT NODES
# =========================================================================

func _create_roots() -> void:
	for old in ["Ground", "World"]:
		var node := get_node_or_null(old)
		if node != null:
			remove_child(node)
			node.queue_free()

	_chunks.clear()
	_load_queue.clear()
	_textures.clear()

	_ground_root = Node2D.new()
	_ground_root.name = "Ground"
	add_child(_ground_root)

	_props_root = Node2D.new()
	_props_root.name = "World"
	_props_root.y_sort_enabled = true
	add_child(_props_root)


func _build_editor_preview() -> void:
	_setup_noise()

	_grass_shades.clear()
	_dirt_tiles.clear()
	_water_tiles.clear()

	_prepare_ground_tiles()
	_create_roots()
	_collect_erase_zones()
	_build_camp()

	_last_center = Vector2i.ZERO

	for dy in range(-LOAD_RADIUS, LOAD_RADIUS + 1):
		for dx in range(-LOAD_RADIUS, LOAD_RADIUS + 1):
			_load_chunk(Vector2i(dx, dy))


# =========================================================================
# HANDMADE OBJECTS AND ERASE ZONES
# =========================================================================

func _collect_erase_zones() -> void:
	_erase_zones.clear()
	_erase_zones.append(Vector3(CASTLE_POS.x, CASTLE_POS.y + 40.0, CASTLE_CLEAR_RADIUS))

	# Accept both names so existing scene node capitalization is preserved.
	var holder := get_node_or_null("EraseZones")

	if holder == null:
		holder = get_node_or_null("erasezone")

	if holder == null:
		return

	for child in holder.get_children():
		if child is Node2D:
			var r: Variant = child.get("radius")

			if r != null:
				var c := child as Node2D

				_erase_zones.append(
					Vector3(
						c.global_position.x,
						c.global_position.y,
						float(r)
					)
				)


func _is_erased(p: Vector2) -> bool:
	for z in _erase_zones:
		if p.distance_to(Vector2(z.x, z.y)) < z.z:
			return true

	return false


func _adopt_handmade_props() -> void:
	# Accept both the original capitalized name and the lowercase name
	# currently used in the user's WhisperingWoods scene.
	var holder := get_node_or_null("Handmade")

	if holder == null:
		holder = get_node_or_null("handmade")

	if holder == null:
		push_warning("WhisperingWoods: Handmade/handmade node was not found.")
		return

	for child in holder.get_children():
		if child is Node2D:
			child.reparent(_props_root, true)


# =========================================================================
# PROCESS
# =========================================================================

func _process(delta: float) -> void:
	if Engine.is_editor_hint() or player == null:
		return

	WorldClock.advance(delta)
	_update_daylight()

	_check_castle_approach()

	var center := _chunk_of(player.global_position)

	if center != _last_center:
		_refresh_streaming(center)

	if not _load_queue.is_empty():
		var next: Vector2i = _load_queue.pop_front()

		if not _chunks.has(next):
			_load_chunk(next)


# =========================================================================
# NOISE SETUP
# =========================================================================

func _setup_noise() -> void:

	# Main pond shapes.
	# Lower frequency creates larger connected water areas.

	_water_noise.seed = WORLD_SEED
	_water_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_water_noise.frequency = 0.0015
	_water_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_water_noise.fractal_octaves = 3
	_water_noise.fractal_gain = 0.5
	_water_noise.fractal_lacunarity = 2.0

	# Small noise variations around pond edges.
	# This prevents ponds from looking like perfect circles.

	_water_detail_noise.seed = WORLD_SEED + 505
	_water_detail_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_water_detail_noise.frequency = 0.006
	_water_detail_noise.fractal_type = FastNoiseLite.FRACTAL_NONE

	# Dirt roads.

	_path_noise_a.seed = WORLD_SEED + 101
	_path_noise_a.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_path_noise_a.frequency = 0.00085
	_path_noise_a.fractal_type = FastNoiseLite.FRACTAL_NONE

	_path_noise_b.seed = WORLD_SEED + 202
	_path_noise_b.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_path_noise_b.frequency = 0.00068
	_path_noise_b.fractal_type = FastNoiseLite.FRACTAL_NONE

	# Forest density.

	_density_noise.seed = WORLD_SEED + 303
	_density_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_density_noise.frequency = 0.0016
	_density_noise.fractal_octaves = 2

	# Spawn clearing edge.

	_edge_noise.seed = WORLD_SEED + 404
	_edge_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_edge_noise.frequency = 0.01


# =========================================================================
# TEXTURE LOADING
# =========================================================================

func _tex(tex_name: String) -> Texture2D:
	if _textures.has(tex_name):
		return _textures[tex_name]

	var path := FOREST_DIR + tex_name + ".png"
	var tex := load(path) as Texture2D

	if tex == null:
		push_error("Forest texture missing: " + path)

	_textures[tex_name] = tex

	return tex


func _tile_image(tex_name: String, fallback: Color) -> Image:
	var tex := _tex(tex_name)
	var img: Image

	if tex != null:
		img = tex.get_image()

		if img.is_compressed():
			img.decompress()

		img.convert(Image.FORMAT_RGBA8)
		img.resize(CELL, CELL, Image.INTERPOLATE_NEAREST)

	else:
		img = Image.create(
			CELL,
			CELL,
			false,
			Image.FORMAT_RGBA8
		)

		img.fill(fallback)

	return img


func _flip_variants(base: Image) -> Array:
	var out: Array = [base]

	var fx := base.duplicate() as Image
	fx.flip_x()
	out.append(fx)

	var fy := base.duplicate() as Image
	fy.flip_y()
	out.append(fy)

	var fxy := fx.duplicate() as Image
	fxy.flip_y()
	out.append(fxy)

	return out


func _shaded(src: Image, factor: float) -> Image:
	var img := src.duplicate() as Image

	for y in range(img.get_height()):
		for x in range(img.get_width()):
			var c := img.get_pixel(x, y)

			img.set_pixel(
				x,
				y,
				Color(
					c.r * factor,
					c.g * factor,
					c.b * factor,
					c.a
				)
			)

	return img


func _prepare_ground_tiles() -> void:
	var grass_base := _tile_image(
		"grass_0",
		Color(0.35, 0.65, 0.2)
	)

	var normal := _flip_variants(grass_base)

	var light: Array = []
	var dark: Array = []

	for img in normal:
		light.append(_shaded(img, SHADE_LIGHT))
		dark.append(_shaded(img, SHADE_DARK))

	_grass_shades = [light, normal, dark]

	for tile_name in GROUND_FILES[T_DIRT]:
		_dirt_tiles.append_array(
			_flip_variants(
				_tile_image(
					tile_name,
					Color(0.7, 0.5, 0.3)
				)
			)
		)

	for tile_name in GROUND_FILES[T_WATER]:
		_water_tiles.append_array(
			_flip_variants(
				_tile_image(
					tile_name,
					Color(0.1, 0.4, 0.8)
				)
			)
		)


# =========================================================================
# ATMOSPHERE
# =========================================================================

func _setup_atmosphere() -> void:
	_daylight = CanvasModulate.new()
	_daylight.name = "Daylight"
	_daylight.color = Color(0.92, 0.96, 1.0) * WorldClock.tint()
	add_child(_daylight)
	_was_night = WorldClock.is_night()


func _setup_forest_audio() -> void:
	GameSettings.stop_music(0.5)
	_spawn_loop_music("ForestWindPlayer", FOREST_MUSIC, linear_to_db(0.15), 2.5)
	_spawn_loop_music("ForestBGMPlayer", FOREST_BGM, linear_to_db(0.30), 2.5)


func _spawn_loop_music(node_name: String, path: String, target_db: float, fade_in: float) -> void:
	if not ResourceLoader.exists(path):
		push_warning("Forest audio not found: " + path)
		return
	var stream := load(path) as AudioStream
	if stream == null:
		return
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	var p := AudioStreamPlayer.new()
	p.name = node_name
	p.stream = stream
	p.bus = GameSettings.BUS_MUSIC
	p.volume_db = -45.0
	add_child(p)
	p.play()
	var tw := create_tween()
	tw.tween_property(p, "volume_db", target_db, fade_in)


func _update_daylight() -> void:
	if _daylight != null:
		_daylight.color = Color(0.92, 0.96, 1.0) * WorldClock.tint()
	var night := WorldClock.is_night()
	var target_energy := 1.05 if night else (0.55 if WorldClock.is_dusk() else 0.0)
	for pl in _night_lights:
		if is_instance_valid(pl):
			pl.energy = target_energy
	if night != _was_night:
		_was_night = night
		if _system_ui != null and is_instance_valid(_system_ui):
			if night:
				_system_ui.toast("NIGHTFALL  //  %s" % WorldClock.clock_text(),
					"Darkness settles over Whispering Woods. Lanterns flicker along the road.", 5.0)
			else:
				_system_ui.toast("DAWN  //  %s" % WorldClock.clock_text(),
					"Morning light returns to Whispering Woods.", 5.0)


func _add_night_light(parent: Node2D, at: Vector2, scale_radius: float = 2.6, energy_scale: float = 1.0) -> void:
	var grad := GradientTexture2D.new()
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.82, 0.48, 1.0))
	g.set_color(1, Color(1.0, 0.6, 0.25, 0.0))
	grad.gradient = g
	grad.fill = GradientTexture2D.FILL_RADIAL
	grad.fill_from = Vector2(0.5, 0.5)
	grad.fill_to = Vector2(1.0, 0.5)
	grad.width = 128
	grad.height = 128

	var light := PointLight2D.new()
	light.texture = grad
	light.position = at
	light.texture_scale = scale_radius
	light.color = Color(1.0, 0.85, 0.55) * energy_scale
	light.energy = 1.05 if WorldClock.is_night() else 0.0
	parent.add_child(light)
	_night_lights.append(light)


# =========================================================================
# PLAYER
# =========================================================================

func _spawn_player() -> void:
	player = PLAYER_SCENE.instantiate() as CharacterBody2D

	player.name = "Player"
	player.position = SPAWN + Vector2(0, 40)
	if GameSettings.returning_from_castle:
		GameSettings.returning_from_castle = false
		player.position = CASTLE_POS + Vector2(0.0, 265.0)
	elif GameSettings.returning_from_village:
		GameSettings.returning_from_village = false
		player.position = _village_gate_pos() + Vector2(-200.0, 0.0)   # just west of the gate

	_props_root.add_child(player)
	Ruche.spawn_if_joined(_props_root, player)

	# Use a smaller collider around the feet.

	var shape_node := player.get_node_or_null(
		"CollisionShape2D"
	) as CollisionShape2D

	if shape_node != null:
		var feet := RectangleShape2D.new()

		feet.size = Vector2(28, 16)

		shape_node.scale = Vector2.ONE
		shape_node.position = Vector2(0, FOOT - 9.0)
		shape_node.shape = feet

	camera = Camera2D.new()

	camera.name = "ForestCamera"
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 7.0

	player.add_child(camera)

	camera.make_current()
	camera.reset_smoothing()

	_add_night_light(player, Vector2(0.0, -10.0), 3.4, 0.85)
	_add_pollen(camera)


# =========================================================================
# POLLEN PARTICLES
# =========================================================================

func _add_pollen(parent: Node2D) -> void:
	var glow := GradientTexture2D.new()

	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 1))
	gradient.set_color(1, Color(1, 1, 1, 0))

	glow.gradient = gradient
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(0.5, 0.5)
	glow.fill_to = Vector2(1.0, 0.5)
	glow.width = 64
	glow.height = 64

	var fade := Gradient.new()

	fade.set_color(0, Color(1, 1, 1, 0))
	fade.add_point(0.3, Color(1, 1, 1, 1))
	fade.set_color(
		fade.get_point_count() - 1,
		Color(1, 1, 1, 0)
	)

	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD

	var motes := CPUParticles2D.new()

	motes.name = "Pollen"
	motes.texture = glow
	motes.material = additive
	motes.z_index = 50

	motes.amount = 36
	motes.lifetime = 7.0
	motes.preprocess = 7.0
	motes.local_coords = false

	motes.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	motes.emission_rect_extents = Vector2(700, 400)

	motes.direction = Vector2(0.3, -1.0)
	motes.spread = 60.0
	motes.gravity = Vector2.ZERO

	motes.initial_velocity_min = 4.0
	motes.initial_velocity_max = 16.0

	motes.scale_amount_min = 0.1
	motes.scale_amount_max = 0.22

	motes.color = Color(1.0, 0.95, 0.6, 0.8)
	motes.color_ramp = fade

	parent.add_child(motes)


# =========================================================================
# TERRAIN GENERATION
# =========================================================================

func _path_strength(p: Vector2) -> float:
	return minf(
		absf(_path_noise_a.get_noise_2d(p.x, p.y)),
		absf(_path_noise_b.get_noise_2d(p.x, p.y))
	)


func _main_road_distance(p: Vector2) -> float:
	if p.x < 0.0:
		return INF

	return absf(
		p.y - sin(p.x * 0.0018) * 180.0
	)


func _water_strength(p: Vector2) -> float:
	# Ponds are placed on a large world grid so they form recognizable
	# bodies of water instead of scattered noise patches. Each pond gets
	# a stable random position and size, so streamed chunks always agree.

	var grid_x := floori(p.x / POND_SPACING)
	var grid_y := floori(p.y / POND_SPACING)
	var best_strength := -1.0

	for gy in range(grid_y - 1, grid_y + 2):
		for gx in range(grid_x - 1, grid_x + 2):
			var rng := RandomNumberGenerator.new()
			rng.seed = absi(hash(Vector3i(gx, gy, WORLD_SEED + 707)))

			var center := Vector2(
				(gx + 0.5) * POND_SPACING + rng.randf_range(-260.0, 260.0),
				(gy + 0.5) * POND_SPACING + rng.randf_range(-260.0, 260.0)
			)
			var radius_x := rng.randf_range(170.0, 290.0)
			var radius_y := rng.randf_range(115.0, 220.0)

			var oval := Vector2(
				(p.x - center.x) / radius_x,
				(p.y - center.y) / radius_y
			).length()

			var edge_noise := _water_detail_noise.get_noise_2d(p.x, p.y)
			var strength := 1.0 - oval + edge_noise * 0.075
			best_strength = maxf(best_strength, strength)

	return best_strength


func _terrain_at(p: Vector2) -> int:
	var spawn_dist := p.distance_to(SPAWN)

	# Starting dirt plaza.

	var plaza := (
		PLAZA_RADIUS
		+ _edge_noise.get_noise_2d(p.x, p.y) * 50.0
	)

	if spawn_dist < plaza:
		return T_DIRT

	# Dirt path leading straight north from spawn to the castle gate.
	if absf(p.x - CASTLE_POS.x) < 42.0 and p.y >= CASTLE_POS.y + 150.0 and p.y <= SPAWN.y:
		return T_DIRT
	if p.distance_to(CASTLE_POS + Vector2(0.0, 40.0)) < CASTLE_CLEAR_RADIUS:
		return T_GRASS

	# Main road.

	var main_road := _main_road_distance(p)

	if main_road < MAIN_ROAD_WIDTH:
		return T_DIRT

	# Secondary winding roads.

	var road := _path_strength(p)

	if road < PATH_WIDTH:
		return T_DIRT

	# Ponds.
	# Water is kept away from the starting area and roads.

	if spawn_dist > CLEARING_RADIUS:
		if (
			road > PATH_WIDTH * 1.7
			and main_road > MAIN_ROAD_WIDTH * 2.0
		):
			if _water_strength(p) > WATER_LEVEL:
				return T_WATER

	return T_GRASS


func _cell_center(cell: Vector2i) -> Vector2:
	return Vector2(
		(cell.x + 0.5) * CELL,
		(cell.y + 0.5) * CELL
	)


func _density_at(p: Vector2) -> float:
	return clampf(
		_density_noise.get_noise_2d(p.x, p.y) * 0.5 + 0.55,
		0.0,
		1.0
	)


func _chunk_of(p: Vector2) -> Vector2i:
	return Vector2i(
		floori(p.x / CHUNK_PX),
		floori(p.y / CHUNK_PX)
	)


func _chunk_seed(coord: Vector2i) -> int:
	return hash(
		Vector3i(
			coord.x,
			coord.y,
			WORLD_SEED
		)
	)


# =========================================================================
# CHUNK STREAMING
# =========================================================================

func _refresh_streaming(center: Vector2i) -> void:
	_last_center = center

	var wanted: Array[Vector2i] = []

	for dy in range(-LOAD_RADIUS, LOAD_RADIUS + 1):
		for dx in range(-LOAD_RADIUS, LOAD_RADIUS + 1):
			var c := center + Vector2i(dx, dy)

			if not _chunks.has(c):
				wanted.append(c)

	wanted.sort_custom(
		func(a: Vector2i, b: Vector2i) -> bool:
			return (
				(a - center).length_squared()
				<
				(b - center).length_squared()
			)
	)

	_load_queue = wanted

	# Remove chunks that are too far away.

	var to_free: Array[Vector2i] = []

	for key in _chunks.keys():
		var c: Vector2i = key

		if maxi(
			absi(c.x - center.x),
			absi(c.y - center.y)
		) > UNLOAD_RADIUS:
			to_free.append(c)

	for c in to_free:
		_unload_chunk(c)


func _unload_chunk(coord: Vector2i) -> void:
	if not _chunks.has(coord):
		return

	var chunk: Dictionary = _chunks[coord]

	var ground: Node = chunk["ground"]
	var body: Node = chunk["body"]

	if is_instance_valid(ground):
		ground.queue_free()

	if is_instance_valid(body):
		body.queue_free()

	for node in chunk["props"]:
		if is_instance_valid(node):
			(node as Node).queue_free()

	_chunks.erase(coord)


# =========================================================================
# CHUNK GENERATION
# =========================================================================

func _load_chunk(coord: Vector2i) -> void:
	var origin := Vector2(
		coord.x * CHUNK_PX,
		coord.y * CHUNK_PX
	)

	var rng := RandomNumberGenerator.new()
	rng.seed = _chunk_seed(coord)

	# Generate terrain plus a one-tile border.

	var side := CHUNK_CELLS + 2

	var grid: Array[int] = []
	grid.resize(side * side)

	var base_cell := Vector2i(
		coord.x * CHUNK_CELLS,
		coord.y * CHUNK_CELLS
	)

	for j in range(side):
		for i in range(side):
			var cell := base_cell + Vector2i(i - 1, j - 1)

			grid[j * side + i] = _terrain_at(
				_cell_center(cell)
			)

	# ---------------------------------------------------------
	# GROUND IMAGE
	# ---------------------------------------------------------

	var img := Image.create(
		CHUNK_PX,
		CHUNK_PX,
		false,
		Image.FORMAT_RGBA8
	)

	for j in range(CHUNK_CELLS):
		for i in range(CHUNK_CELLS):
			var cell := base_cell + Vector2i(i, j)

			var kind: int = grid[
				(j + 1) * side + (i + 1)
			]

			var tile := _pick_tile(kind, cell)

			img.blit_rect(
				tile,
				Rect2i(0, 0, CELL, CELL),
				Vector2i(i * CELL, j * CELL)
			)

			if kind == T_WATER:
				_paint_bank(img, grid, side, i, j)

	var ground := Sprite2D.new()

	ground.name = "Ground_%d_%d" % [coord.x, coord.y]
	ground.centered = false
	ground.position = origin
	ground.texture = ImageTexture.create_from_image(img)
	ground.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	_ground_root.add_child(ground)

	# ---------------------------------------------------------
	# WATER COLLISION
	# ---------------------------------------------------------

	# Each horizontal water run gets one collision rectangle.
	# Adjacent water tiles therefore form a continuous blocked area.

	var body := StaticBody2D.new()

	body.name = "Water_%d_%d" % [coord.x, coord.y]
	body.position = origin

	_ground_root.add_child(body)

	for j in range(CHUNK_CELLS):
		var run_start := -1

		for i in range(CHUNK_CELLS + 1):
			var is_water := (
				i < CHUNK_CELLS
				and grid[
					(j + 1) * side + (i + 1)
				] == T_WATER
			)

			if is_water and run_start == -1:
				run_start = i

			elif not is_water and run_start != -1:
				var rect := RectangleShape2D.new()

				rect.size = Vector2(
					(i - run_start) * CELL,
					CELL
				)

				var shape := CollisionShape2D.new()
				shape.shape = rect

				shape.position = Vector2(
					(run_start + i) * CELL * 0.5,
					j * CELL + CELL * 0.5
				)

				body.add_child(shape)

				run_start = -1

	# ---------------------------------------------------------
	# FOREST OBJECTS
	# ---------------------------------------------------------

	var props: Array = []

	_scatter_trees(origin, rng, props)
	_scatter_rocks_and_decor(origin, rng, props)

	if rng.randf() < LANDMARK_CHANCE:
		_place_landmark(origin, rng, props)

	_chunks[coord] = {
		"ground": ground,
		"body": body,
		"props": props
	}


# =========================================================================
# TILE SELECTION
# =========================================================================

func _pick_tile(kind: int, cell: Vector2i) -> Image:
	var h := absi(
		hash(
			Vector3i(
				cell.x,
				cell.y,
				WORLD_SEED
			)
		)
	)

	match kind:
		T_DIRT:
			return _dirt_tiles[h % _dirt_tiles.size()]

		T_WATER:
			return _water_tiles[h % _water_tiles.size()]

		_:
			var density := _density_at(_cell_center(cell))

			var shade := 1

			if density > 0.66:
				shade = 2
			elif density < 0.36:
				shade = 0

			var variants: Array = _grass_shades[shade]

			return variants[h % variants.size()]


# =========================================================================
# POND SHORELINES
# =========================================================================

func _paint_bank(
	img: Image,
	grid: Array[int],
	side: int,
	i: int,
	j: int
) -> void:
	# Mud and foam are painted only where water touches land.
	# Different edge thicknesses make the shoreline less uniform.

	var x := i * CELL
	var y := j * CELL

	var mud := Color(0.27, 0.22, 0.14)
	var foam := Color(0.62, 0.88, 0.95)

	# Up, down, left, right neighbours.

	var up_land := grid[j * side + (i + 1)] != T_WATER
	var down_land := grid[(j + 2) * side + (i + 1)] != T_WATER
	var left_land := grid[(j + 1) * side + i] != T_WATER
	var right_land := grid[(j + 1) * side + (i + 2)] != T_WATER

	# Top shore.

	if up_land:
		img.fill_rect(
			Rect2i(x, y, CELL, 4),
			mud
		)
		img.fill_rect(
			Rect2i(x, y + 4, CELL, 3),
			foam
		)

	# Bottom shore.

	if down_land:
		img.fill_rect(
			Rect2i(x, y + CELL - 4, CELL, 4),
			mud
		)
		img.fill_rect(
			Rect2i(x, y + CELL - 7, CELL, 3),
			foam
		)

	# Left shore.

	if left_land:
		img.fill_rect(
			Rect2i(x, y, 4, CELL),
			mud
		)
		img.fill_rect(
			Rect2i(x + 4, y, 3, CELL),
			foam
		)

	# Right shore.

	if right_land:
		img.fill_rect(
			Rect2i(x + CELL - 4, y, 4, CELL),
			mud
		)
		img.fill_rect(
			Rect2i(x + CELL - 7, y, 3, CELL),
			foam
		)

	# Corner adjustments.
	# These soften the meeting points between adjacent shore edges.

	if up_land and left_land:
		img.fill_rect(
			Rect2i(x, y, 8, 8),
			mud
		)

	if up_land and right_land:
		img.fill_rect(
			Rect2i(x + CELL - 8, y, 8, 8),
			mud
		)

	if down_land and left_land:
		img.fill_rect(
			Rect2i(x, y + CELL - 8, 8, 8),
			mud
		)

	if down_land and right_land:
		img.fill_rect(
			Rect2i(x + CELL - 8, y + CELL - 8, 8, 8),
			mud
		)


# =========================================================================
# PROP PLACEMENT
# =========================================================================

func _is_open_grass(p: Vector2, margin: float) -> bool:
	return (
		_terrain_at(p) == T_GRASS
		and _terrain_at(p + Vector2(margin, 0)) == T_GRASS
		and _terrain_at(p + Vector2(-margin, 0)) == T_GRASS
		and _terrain_at(p + Vector2(0, margin * 0.5)) == T_GRASS
	)


func _weighted_pick(
	list: Array,
	rng: RandomNumberGenerator
) -> Dictionary:
	var total := 0

	for entry in list:
		var e: Dictionary = entry
		total += int(e["w"])

	var roll := rng.randi_range(1, total)

	for entry in list:
		var e: Dictionary = entry

		roll -= int(e["w"])

		if roll <= 0:
			return e

	return list[0]


# =========================================================================
# TREE GENERATION
# =========================================================================

func _scatter_trees(
	origin: Vector2,
	rng: RandomNumberGenerator,
	props: Array
) -> void:
	var spot := float(CHUNK_PX) / TREE_GRID
	var margin := 36.0

	for gy in range(TREE_GRID):
		for gx in range(TREE_GRID):
			var pos := origin + Vector2(
				gx * spot + rng.randf_range(margin, spot - margin),
				gy * spot + rng.randf_range(margin, spot - margin)
			)

			var density := _density_at(pos)

			var chance := clampf(
				remap(density, 0.2, 0.75, 0.12, 0.95),
				0.0,
				1.0
			)

			var roll := rng.randf()
			var def := _weighted_pick(TREES, rng)
			var flip := rng.randf() < 0.5

			if roll > chance:
				continue

			if pos.distance_to(SPAWN) < CLEARING_RADIUS:
				continue

			if _is_erased(pos):
				continue

			if not _is_open_grass(pos, 26.0):
				continue

			props.append(
				_add_prop(def, pos, flip)
			)


# =========================================================================
# ROCK AND DECORATION GENERATION
# =========================================================================

func _scatter_rocks_and_decor(
	origin: Vector2,
	rng: RandomNumberGenerator,
	props: Array
) -> void:
	for j in range(CHUNK_CELLS):
		for i in range(CHUNK_CELLS):
			var pos := origin + Vector2(
				i * CELL + rng.randf_range(10.0, CELL - 10.0),
				j * CELL + rng.randf_range(24.0, CELL - 4.0)
			)

			var roll := rng.randf()
			var flip := rng.randf() < 0.5

			var rock_def := _weighted_pick(ROCKS, rng)
			var decor_def := _weighted_pick(DECOR, rng)

			if roll < 0.012:
				if (
					_is_open_grass(pos, 30.0)
					and pos.distance_to(SPAWN) > 260.0
					and not _is_erased(pos)
				):
					props.append(
						_add_prop(rock_def, pos, flip)
					)

			elif roll < 0.085:
				if (
					_terrain_at(pos) == T_GRASS
					and not _is_erased(pos)
				):
					props.append(
						_add_prop(decor_def, pos, flip)
					)


# =========================================================================
# RANDOM ABANDONED CAMPS
# =========================================================================

func _place_landmark(
	origin: Vector2,
	rng: RandomNumberGenerator,
	props: Array
) -> void:
	var pos := origin + Vector2(
		rng.randf_range(220.0, CHUNK_PX - 220.0),
		rng.randf_range(220.0, CHUNK_PX - 220.0)
	)

	if pos.distance_to(SPAWN) < CLEARING_RADIUS:
		return

	if _is_erased(pos):
		return

	for offset in [
		Vector2.ZERO,
		Vector2(70, 0),
		Vector2(-70, 0),
		Vector2(0, 50),
		Vector2(0, -50)
	]:
		if _terrain_at(pos + offset) != T_GRASS:
			return

	var kit := [
		{"tex": "lantern", "scale": 0.94, "col": Vector2(22, 14), "at": Vector2(-50, -20)},
		{"tex": "crate_big", "scale": 0.77, "col": Vector2(62, 31), "at": Vector2(10, 0)},
		{"tex": "crate_small", "scale": 0.70, "col": Vector2(48, 25), "at": Vector2(54, 18)},
		{"tex": "barrel", "scale": 0.54, "col": Vector2(39, 22), "at": Vector2(-24, 34)},
		{"tex": "log", "scale": 0.98, "col": Vector2(112, 25), "at": Vector2(-30, -70)},
		{"tex": "fence_a", "scale": 0.84, "col": Vector2(106, 14), "at": Vector2(60, -56)},
	]

	var count := rng.randi_range(3, 5)

	var order := kit.duplicate()
	order.shuffle()

	for k in range(count):
		var piece: Dictionary = order[k]
		var at: Vector2 = piece["at"]

		props.append(
			_add_prop(
				piece,
				pos + at,
				rng.randf() < 0.5
			)
		)


# =========================================================================
# STARTING CAMP
# =========================================================================

func _build_camp() -> void:
	var camp := [
		{"tex": "lantern", "scale": 0.98, "col": Vector2(22, 14), "at": Vector2(-150, -40)},
		{"tex": "sign", "scale": 0.98, "col": Vector2(20, 14), "at": Vector2(150, -30)},
		{"tex": "crate_big", "scale": 0.84, "col": Vector2(67, 34), "at": Vector2(-120, 60)},
		{"tex": "crate_small", "scale": 0.77, "col": Vector2(50, 28), "at": Vector2(-70, 80)},
		{"tex": "barrel", "scale": 0.91, "col": Vector2(42, 22), "at": Vector2(-170, 80)},
		{"tex": "log", "scale": 1.05, "col": Vector2(120, 28), "at": Vector2(130, 70)},
		{"tex": "mushroom", "scale": 0.77, "at": Vector2(190, 90)},
		{"tex": "flowers_3", "scale": 0.91, "at": Vector2(250, -70)},
		{"tex": "flowers_1", "scale": 0.91, "at": Vector2(-240, -60)},
	]

	for piece in camp:
		var def: Dictionary = piece
		var at: Vector2 = def["at"]

		var prop := _add_prop(
			def,
			SPAWN + at,
			false
		)
		if str(def["tex"]) == "sign":
			_sign_label(prop, "ROYAL CASTLE ^^  NORTH")
	_add_night_light(_props_root, SPAWN + Vector2(-150.0, -78.0), 2.5)


func _map_points() -> Array:
	return [
		[CASTLE_POS + Vector2(0.0, 178.0), Color(1.0, 0.85, 0.3)],   # castle south gate
		[_village_gate_pos(), Color(0.5, 0.9, 0.55)],               # east gate to Brackenfall
		[SPAWN, Color(0.35, 0.75, 1.0)],                            # starting camp
	]


## One-time landmark toast the first time the castle comes into view.
func _check_castle_approach() -> void:
	if _castle_warned or _system_ui == null or not is_instance_valid(player):
		return
	if player.global_position.distance_to(CASTLE_POS) > 720.0:
		return
	_castle_warned = true
	if TutorialState.is_done("castle_king_defeated"):
		_system_ui.toast("ROYAL CASTLE", "The keep stands open and quiet. The throne is empty.", 4.5)
	elif TutorialState.is_done("forest_castle_unlocked"):
		_system_ui.toast("ROYAL CASTLE", "The gate stands open. Step into the archway and press E to enter.", 5.0)
	else:
		_system_ui.toast("ROYAL CASTLE", "Three Royal Knights guard the south gate. Defeat all three to break the seal.", 5.0)


func _village_gate_pos() -> Vector2:
	return Vector2(VILLAGE_GATE_X, sin(VILLAGE_GATE_X * 0.0018) * 180.0)


func _sign_label(sign_node: Node2D, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", Color(1.0, 0.93, 0.72))
	l.add_theme_color_override("font_outline_color", Color(0.1, 0.06, 0.03))
	l.add_theme_constant_override("outline_size", 6)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.position = Vector2(-110.0, -150.0)
	l.size = Vector2(220.0, 24.0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sign_node.add_child(l)


func _build_village_gate() -> void:
	var at := _village_gate_pos()
	_erase_zones.append(Vector3(at.x, at.y, 190.0))   # keep trees off the gate
	var gate_sign := _add_prop({"tex": "sign", "scale": 0.98, "col": Vector2(14, 10)}, at + Vector2(-180.0, 22.0), false)
	_sign_label(gate_sign, "TO VILLAGE")
	for dx in [-115.0, 115.0]:   # lit gateposts framing the stone portal
		_add_prop({"tex": "lantern", "scale": 0.98, "col": Vector2(22, 14)}, at + Vector2(dx, 14.0), dx > 0.0)   # lamp turned toward the road
	# Road signs beside the main road all the way from the camp, so the way east is never a guess.
	for sx in [650.0, 1300.0, 1950.0]:
		var sp := Vector2(sx, sin(sx * 0.0018) * 180.0 - 95.0)
		_erase_zones.append(Vector3(sp.x, sp.y, 90.0))
		_sign_label(_add_prop({"tex": "sign", "scale": 0.98, "col": Vector2(14, 10)}, sp, false), "BRACKENFALL  >>")
	var gate := Area2D.new()
	gate.set_script(preload("res://scripts/village_gate.gd"))
	gate.name = "VillageGate"
	gate.entering.connect(func() -> void: TutorialState.mark_done("village_visited"))
	_props_root.add_child(gate)
	gate.position = at
	PortalVisual.attach(
		gate,
		"res://assets/portals/green_portal.png",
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


func _build_castle() -> void:
	var castle := Node2D.new()
	castle.name = "ForestCastle"
	castle.position = CASTLE_POS
	_props_root.add_child(castle)

	var spr := Sprite2D.new()
	spr.name = "CastleSprite"
	spr.texture = CASTLE_TEX
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.scale = Vector2(2.1, 2.1)
	castle.add_child(spr)

	# Solid castle perimeter + towers while keeping the south gate archway walkable up to the bars.
	var walls := StaticBody2D.new()
	walls.name = "CastleWalls"
	walls.collision_layer = 1
	walls.collision_mask = 0
	castle.add_child(walls)
	var wall_rects := [
		Rect2(-210, -225, 420, 290),   # upper keep & north wall
		Rect2(-210, 65, 145, 130),     # southwest bastion
		Rect2(65, 65, 145, 130),       # southeast bastion
	]
	for rect_def in wall_rects:
		var r: Rect2 = rect_def
		var cs := CollisionShape2D.new()
		var box := RectangleShape2D.new()
		box.size = r.size
		cs.shape = box
		cs.position = r.position + r.size * 0.5
		walls.add_child(cs)

	var post_sign := _add_prop(
		{"tex": "sign", "scale": 0.98, "col": Vector2(14, 10)},
		CASTLE_POS + Vector2(-150.0, 232.0),
		false
	)
	_sign_label(post_sign, "ROYAL CASTLE")

	# Signposts along the long north trail, so the way to the castle never depends
	# on remembering which way the camp faced.
	for sy in [-320.0, -700.0, -1080.0]:
		var sp := Vector2(CASTLE_POS.x + 96.0, sy)
		_erase_zones.append(Vector3(sp.x, sp.y, 90.0))
		_sign_label(
			_add_prop({"tex": "sign", "scale": 0.98, "col": Vector2(14, 10)}, sp, false),
			"ROYAL CASTLE ^^"
		)

	var unlocked := TutorialState.is_done("forest_castle_unlocked")
	_castle_gate = Area2D.new()
	_castle_gate.set_script(preload("res://scripts/village_gate.gd"))
	_castle_gate.name = "CastleGate"
	_castle_gate.set("target_scene", "res://scenes/castle_hall.tscn")
	_castle_gate.set("destination", "Castle Keep")
	_castle_gate.set("needs_tutorial", false)
	_castle_gate.set("enabled", unlocked)
	_castle_gate.set("locked_text", "Castle Sealed - Defeat the 3 Knights (0/3)")
	_props_root.add_child(_castle_gate)
	_castle_gate.position = CASTLE_POS + Vector2(0.0, 178.0)

	if unlocked:
		return

	_castle_knights_dead = 0
	var guard_offsets := [
		Vector2(-275.0, 175.0),
		Vector2(275.0, 175.0),
		Vector2(0.0, 285.0),
	]
	for idx in guard_offsets.size():
		var knight := ROYAL_KNIGHT_SCENE.instantiate() as RoyalKnight
		knight.name = "ForestRoyalKnight_%d" % (idx + 1)
		knight.mob_name = "Castle Scout Knight" if idx == 2 else "Royal Knight"
		knight.max_hp = 95
		knight.damage = 50
		knight.patrol_radius = 105.0
		knight.aggro_range = 240.0
		knight.home_pos = CASTLE_POS + guard_offsets[idx]
		knight.position = knight.home_pos
		knight.died.connect(_on_castle_scout_died)
		_props_root.add_child(knight)


func _on_castle_scout_died(_mob: Node) -> void:
	_castle_knights_dead += 1
	if _castle_knights_dead < _castle_knights_total:
		if _castle_gate != null and is_instance_valid(_castle_gate):
			_castle_gate.call(
				"set_locked_text",
				"Castle Sealed - Defeat the 3 Knights (%d/%d)" % [_castle_knights_dead, _castle_knights_total]
			)
		if _system_ui != null and is_instance_valid(_system_ui):
			_system_ui.update_objective(
				"Reach the Royal Castle north of the woods and defeat its 3 Knights (%d/%d)" % [_castle_knights_dead, _castle_knights_total]
			)
			_system_ui.toast(
				"CASTLE PATROL",
				"Royal Knight defeated (%d/%d). Clear the remaining guards to open the castle!" % [_castle_knights_dead, _castle_knights_total],
				3.5
			)
		return

	TutorialState.mark_done("forest_castle_unlocked")
	if _castle_gate != null and is_instance_valid(_castle_gate):
		_castle_gate.call("set_enabled", true)
	if _system_ui != null and is_instance_valid(_system_ui):
		_system_ui.set_objective("Enter the Royal Castle - the King awaits", func() -> Vector2: return CASTLE_POS + Vector2(0.0, 178.0))
	if _system_ui != null and is_instance_valid(_system_ui):
		_system_ui.toast(
			"CASTLE GATE UNLOCKED",
			"All 3 roaming Knights defeated! Approach the castle archway and press E to enter.",
			5.5
		)
	GameSettings.play_sfx("res://assets/audio/sfx/awakening_reveal.wav", 0.0)


func _spawn_post_dungeon_mobs() -> void:
	if not TutorialState.is_done("playbox_cleared"):
		return

	var slime_spots := [
		Vector2(420.0, 240.0),
		Vector2(-460.0, 190.0),
		Vector2(860.0, -210.0),
		Vector2(-380.0, -490.0),
	]
	for i in slime_spots.size():
		var slime := FOREST_SLIME_SCENE.instantiate() as ForestSlime
		slime.name = "ForestSlime_%d" % (i + 1)
		slime.home_pos = slime_spots[i]
		slime.position = slime_spots[i]
		slime.patrol_radius = 135.0
		_props_root.add_child(slime)

	var wolf_spots := [
		Vector2(-540.0, -220.0),
		Vector2(560.0, -340.0),
		Vector2(1180.0, 260.0),
		Vector2(-280.0, -820.0),
	]
	for i in wolf_spots.size():
		var wolf := FOREST_WOLF_SCENE.instantiate() as ForestWolf
		wolf.name = "ShadowWolf_%d" % (i + 1)
		wolf.home_pos = wolf_spots[i]
		wolf.position = wolf_spots[i]
		wolf.patrol_radius = 180.0
		_props_root.add_child(wolf)

	var goblin_spots := [
		Vector2(720.0, 180.0),
		Vector2(1380.0, -190.0),
		Vector2(-640.0, 320.0),
		Vector2(460.0, -760.0),
	]
	for i in goblin_spots.size():
		var gob := FOREST_GOBLIN_SCENE.instantiate() as CharacterBody2D
		gob.name = "ForestGoblin_%d" % (i + 1)
		gob.position = goblin_spots[i]
		gob.set("patrol_radius", 150.0)
		_props_root.add_child(gob)

	var orc_spots := [
		Vector2(1060.0, -90.0),
		Vector2(1680.0, 240.0),
		Vector2(-520.0, -640.0),
	]
	for i in orc_spots.size():
		var orc := FOREST_ORC_WARRIOR_SCENE.instantiate() as CharacterBody2D
		orc.name = "ForestOrcWarrior_%d" % (i + 1)
		orc.position = orc_spots[i]
		orc.set("patrol_radius", 140.0)
		_props_root.add_child(orc)

	var chief := FOREST_ORC_WARCHIEF_SCENE.instantiate() as CharacterBody2D
	chief.name = "ForestOrcWarchief"
	chief.position = Vector2(1540.0, -260.0)
	chief.set("patrol_radius", 110.0)
	_props_root.add_child(chief)


# =========================================================================
# CREATE PROP
# =========================================================================

func _add_prop(
	def: Dictionary,
	base: Vector2,
	flip: bool
) -> Node2D:
	var tex := _tex(str(def["tex"]))
	var mult := prop_scale * float(prop_scale_by_tex.get(str(def["tex"]), 1.0))

	var root := Node2D.new()

	root.position = base - Vector2(0, FOOT)

	_props_root.add_child(root)

	if tex == null:
		return root

	var s: float = float(def["scale"]) * mult

	var sprite := Sprite2D.new()

	sprite.texture = tex
	sprite.centered = false

	sprite.scale = Vector2(
		-s if flip else s,
		s
	)

	var w := tex.get_width() * s
	var h := tex.get_height() * s

	sprite.position = Vector2(
		w * 0.5 if flip else -w * 0.5,
		FOOT - h
	)

	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	root.add_child(sprite)

	var col: Vector2 = def.get(
		"col",
		Vector2.ZERO
	) * mult

	if col != Vector2.ZERO:
		var body := StaticBody2D.new()

		var shape_node := CollisionShape2D.new()
		var rect := RectangleShape2D.new()

		rect.size = col

		shape_node.shape = rect

		shape_node.position = Vector2(
			0,
			FOOT - col.y * 0.5
		)

		body.add_child(shape_node)
		root.add_child(body)

	return root


# =========================================================================
# HUD
# =========================================================================

func _setup_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.layer = 20

	add_child(_hud_layer)

	_title_box = VBoxContainer.new()
	_title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_hud_layer.add_child(_title_box)

	var title := Label.new()

	title.text = "WHISPERING WOODS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	title.add_theme_font_size_override(
		"font_size",
		52
	)

	title.add_theme_color_override(
		"font_color",
		Color(0.85, 0.96, 0.8)
	)

	title.add_theme_color_override(
		"font_outline_color",
		Color.BLACK
	)

	title.add_theme_constant_override(
		"outline_size",
		10
	)

	_title_box.add_child(title)

	var sub := Label.new()

	sub.text = "The rain has passed. The road ahead is yours."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	sub.add_theme_font_size_override(
		"font_size",
		20
	)

	sub.add_theme_color_override(
		"font_color",
		Color(0.92, 0.92, 0.85)
	)

	sub.add_theme_color_override(
		"font_outline_color",
		Color.BLACK
	)

	sub.add_theme_constant_override(
		"outline_size",
		6
	)

	_title_box.add_child(sub)

	_title_box.set_anchors_and_offsets_preset(
		Control.PRESET_CENTER_TOP,
		Control.PRESET_MODE_MINSIZE
	)

	_title_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_title_box.offset_top = 70
	_title_box.modulate.a = 0.0

	_hint_label = Label.new()

	_hint_label.text = "WASD - Explore"

	_hint_label.add_theme_font_size_override(
		"font_size",
		18
	)

	_hint_label.add_theme_color_override(
		"font_color",
		Color(1, 1, 1, 0.9)
	)

	_hint_label.add_theme_color_override(
		"font_outline_color",
		Color.BLACK
	)

	_hint_label.add_theme_constant_override(
		"outline_size",
		6
	)

	_hint_label.set_anchors_and_offsets_preset(
		Control.PRESET_BOTTOM_LEFT,
		Control.PRESET_MODE_MINSIZE
	)

	_hint_label.offset_left = 24
	_hint_label.offset_bottom = -20
	_hint_label.modulate.a = 0.0

	_hud_layer.add_child(_hint_label)


# =========================================================================
# AREA TITLE ANIMATION
# =========================================================================

func _show_area_title() -> void:
	var t := create_tween()

	t.tween_property(
		_title_box,
		"modulate:a",
		1.0,
		1.2
	)

	t.parallel().tween_property(
		_hint_label,
		"modulate:a",
		1.0,
		1.2
	)

	t.tween_interval(3.2)

	t.tween_property(
		_title_box,
		"modulate:a",
		0.0,
		1.6
	)

	t.tween_interval(2.5)

	t.tween_property(
		_hint_label,
		"modulate:a",
		0.0,
		1.5
	)


# =========================================================================
# CINEMATIC FADE
# =========================================================================

func _fade_in_from_cinematic() -> void:
	var layer := get_tree().root.get_node_or_null(
		"KingFadeLayer"
	)

	if layer == null:
		return

	var rect := layer.get_node_or_null(
		"KingFadeRect"
	) as ColorRect

	if rect != null:
		rect.color = Color(0, 0, 0, 1)

		var t := create_tween()

		t.tween_property(
			rect,
			"color",
			Color(0, 0, 0, 0),
			2.0
		)

		await t.finished

	layer.queue_free()
