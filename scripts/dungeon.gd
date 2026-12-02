@tool
extends Node2D
## DUNGEON SCENE
## Displays the dungeon map with animated torches, static doors, animated chest,
## orc mob sprites, player spawn, and a Camera2D that follows the player.
## Collisions are set up manually in the editor via the Walls StaticBody2D node.

const DUNGEON_SPRITES: Texture2D = preload("res://assets/dungeon/dungeon_sprites.png")
const DUNGEON_MAP:     Texture2D = preload("res://assets/dungeon/dungeon_map.png")
const DOOR_SHEET:      Texture2D = preload("res://assets/dungeon/door_sheet.png")
const CHEST_SHEET:     Texture2D = preload("res://assets/dungeon/chest_sheet.png")

## Source map is 576 x 1024 px, displayed at 3× pixel-art scale.
const MAP_SCALE  := 3.0
const SRC_SIZE   := Vector2(576.0, 1024.0)
const MAP        := SRC_SIZE * MAP_SCALE

## Player spawn (source pixels)
const SPAWN_SRC := Vector2(390.0, 936.0)

## ── Torch sconce positions (source pixels) ───────────────────────────────
const TORCH_SPOTS: Array = [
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

## ── Door positions (source pixels) ─── static sprites, no animation ──
const DOOR_SPOTS: Array = [
	Vector2(102, 223),   # top-left room door
	Vector2(250, 465),   # ritual room entrance
	Vector2( 91, 789),   # bottom-left room door
]

## ── Chest position (source pixels) ───────────────────────────────────────
const CHEST_POS_SRC := Vector2(435, 640)

## ── Orc mob spawn positions (source pixels) ──────────────────────────────
const MOB_SPOTS: Array = [
	Vector2( 98, 895),
	Vector2(285, 518),
	Vector2(470, 385),
	Vector2( 98, 340),
]

## Orc1 sprite-sheet paths
const ORC_IDLE   := "res://assets/dungeon/mobs/orc1_idle_with_shadow.png"
const ORC_WALK   := "res://assets/dungeon/mobs/orc1_walk_with_shadow.png"
const ORC_ATTACK := "res://assets/dungeon/mobs/orc1_attack_with_shadow.png"
const ORC_HURT   := "res://assets/dungeon/mobs/orc1_hurt_with_shadow.png"
const ORC_DEATH  := "res://assets/dungeon/mobs/orc1_death_with_shadow.png"

const ORC_FW := 64
const ORC_FH := 256
const ORC_FRAME_COUNTS := {
	"idle": 4, "walk": 6, "attack": 8, "hurt": 6, "death": 8,
}

# ──────────────────────────────────────────────────────────────────────────
# State
# ──────────────────────────────────────────────────────────────────────────
var _torch_glows:  Array[Dictionary] = []
var _chest_sprite: AnimatedSprite2D
var _chest_opened  := false
var _player: Node2D


func _ready() -> void:
	_build_background()
	_build_torches()
	_build_doors()
	_build_chest()
	_build_mobs()
	if not Engine.is_editor_hint():
		_build_player()


# ── Background ────────────────────────────────────────────────────────────
func _build_background() -> void:
	var bg := ColorRect.new()
	bg.name  = "VoidBackdrop"
	bg.color = Color(0.02, 0.025, 0.045)
	bg.position = Vector2(-200.0, -200.0)
	bg.size     = MAP + Vector2(400.0, 400.0)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.z_index = -20
	add_child(bg)

	var map := Sprite2D.new()
	map.name           = "DungeonMap"
	map.texture        = DUNGEON_MAP
	map.centered       = false
	map.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	map.scale          = Vector2.ONE * MAP_SCALE
	map.z_index        = -10
	add_child(map)


# ── Torches ───────────────────────────────────────────────────────────────
func _build_torches() -> void:
	var holder := Node2D.new()
	holder.name    = "Torches"
	holder.z_index = 5
	add_child(holder)

	var frames   := _make_torch_frames()
	var glow_tex := _make_glow_texture()
	var add_mat  := CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED

	_torch_glows.clear()
	for i in TORCH_SPOTS.size():
		var src_pos: Vector2 = TORCH_SPOTS[i]
		var world   := (src_pos + Vector2(0, -2)) * MAP_SCALE
		var node := Node2D.new()
		node.name     = "Torch_%d" % i
		node.position = world
		holder.add_child(node)

		var glow := Sprite2D.new()
		glow.texture  = glow_tex
		glow.material = add_mat
		glow.scale    = Vector2.ONE * 2.2
		glow.modulate = Color(0.3, 0.82, 1.0, 0.5)
		glow.z_index  = 4
		node.add_child(glow)

		var flame := AnimatedSprite2D.new()
		flame.sprite_frames  = frames
		flame.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		flame.material       = unshaded
		flame.scale          = Vector2.ONE * MAP_SCALE
		flame.z_index        = 5
		flame.play(&"burn")
		flame.frame       = i % 4
		flame.speed_scale = 0.85 + float((i * 37) % 10) * 0.03
		node.add_child(flame)

		_torch_glows.append({"glow": glow, "phase": float(i) * 0.85})


func _make_torch_frames() -> SpriteFrames:
	var sf := SpriteFrames.new()
	sf.add_animation(&"burn")
	sf.set_animation_speed(&"burn", 8.0)
	sf.set_animation_loop(&"burn", true)
	for x in [196, 228, 260, 292]:
		var at := AtlasTexture.new()
		at.atlas  = DUNGEON_SPRITES
		at.region = Rect2(x, 96, 24, 32)
		sf.add_frame(&"burn", at)
	return sf


func _make_glow_texture() -> GradientTexture2D:
	var grad := Gradient.new()
	grad.colors  = PackedColorArray([Color(0.5, 0.95, 1.0, 0.7), Color(0.1, 0.5, 1.0, 0.2), Color(0, 0.15, 0.6, 0)])
	grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	var tex := GradientTexture2D.new()
	tex.gradient  = grad
	tex.fill      = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to   = Vector2(0.5, 0.0)
	tex.width     = 64
	tex.height    = 64
	return tex


# ── Doors (static — no animation) ─────────────────────────────────────────
func _build_doors() -> void:
	var holder := Node2D.new()
	holder.name    = "Doors"
	holder.z_index = -5
	add_child(holder)

	for i in DOOR_SPOTS.size():
		var world: Vector2 = (DOOR_SPOTS[i] as Vector2) * MAP_SCALE
		var door  := Node2D.new()
		door.name     = "Door_%d" % i
		door.position = world
		holder.add_child(door)

		var spr := Sprite2D.new()
		spr.name           = "Sprite"
		spr.texture        = DOOR_SHEET
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.region_enabled = true
		spr.region_rect    = Rect2(0, 0, 84, 60)
		spr.centered       = false
		spr.scale          = Vector2.ONE * MAP_SCALE
		door.add_child(spr)


# ── Chest ─────────────────────────────────────────────────────────────────
func _build_chest() -> void:
	_chest_sprite = AnimatedSprite2D.new()
	_chest_sprite.name          = "Chest"
	_chest_sprite.sprite_frames = _make_chest_frames()
	_chest_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_chest_sprite.position      = CHEST_POS_SRC * MAP_SCALE
	_chest_sprite.scale         = Vector2.ONE * MAP_SCALE
	_chest_sprite.z_index       = 2
	_chest_sprite.animation     = &"closed"
	_chest_sprite.frame         = 0
	_chest_sprite.stop()
	add_child(_chest_sprite)

	var area  := Area2D.new()
	area.name = "ChestArea"
	area.collision_layer = 0
	area.collision_mask  = 1
	var cs    := CollisionShape2D.new()
	var cr    := CircleShape2D.new()
	cr.radius = 48.0
	cs.shape  = cr
	area.add_child(cs)
	area.position = CHEST_POS_SRC * MAP_SCALE
	add_child(area)
	area.body_entered.connect(_on_chest_body_entered)


func _on_chest_body_entered(_body: Node2D) -> void:
	if _chest_opened:
		return
	_chest_opened = true
	_chest_sprite.play(&"open")


func _make_chest_frames() -> SpriteFrames:
	var sf := SpriteFrames.new()
	sf.add_animation(&"closed")
	sf.set_animation_speed(&"closed", 1.0)
	sf.set_animation_loop(&"closed", false)
	var c0 := AtlasTexture.new()
	c0.atlas  = CHEST_SHEET
	c0.region = Rect2(0, 0, 44, 48)
	sf.add_frame(&"closed", c0)

	sf.add_animation(&"open")
	sf.set_animation_speed(&"open", 10.0)
	sf.set_animation_loop(&"open", false)
	for i in 6:
		var at := AtlasTexture.new()
		at.atlas  = CHEST_SHEET
		at.region = Rect2(i * 44, 0, 44, 48)
		sf.add_frame(&"open", at)
	return sf


# ── Orc mobs (visual only) ────────────────────────────────────────────────
func _build_mobs() -> void:
	var holder := Node2D.new()
	holder.name    = "Mobs"
	holder.z_index = 3
	add_child(holder)

	var orc_frames := _make_orc_frames()
	for i in MOB_SPOTS.size():
		var src_pos: Vector2 = MOB_SPOTS[i]
		var mob := AnimatedSprite2D.new()
		mob.name           = "Orc_%d" % i
		mob.sprite_frames  = orc_frames
		mob.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mob.position       = src_pos * MAP_SCALE
		mob.scale          = Vector2.ONE
		mob.offset         = Vector2(0, -ORC_FH * 0.5)
		mob.z_index        = 3
		mob.play(&"idle")
		mob.speed_scale    = 0.9 + float(i % 4) * 0.05
		holder.add_child(mob)


func _make_orc_frames() -> SpriteFrames:
	var sf := SpriteFrames.new()
	var sheet_paths := {"idle": ORC_IDLE, "walk": ORC_WALK, "attack": ORC_ATTACK, "hurt": ORC_HURT, "death": ORC_DEATH}
	var anim_speeds := {"idle": 8.0, "walk": 10.0, "attack": 12.0, "hurt": 10.0, "death": 8.0}
	var anim_loops  := {"idle": true, "walk": true, "attack": false, "hurt": false, "death": false}
	for anim_name in sheet_paths.keys():
		var path: String = sheet_paths[anim_name]
		if not ResourceLoader.exists(path):
			continue
		var tex: Texture2D = load(path)
		if tex == null:
			continue
		var fc: int = ORC_FRAME_COUNTS[anim_name]
		var anim_key := StringName(anim_name)
		sf.add_animation(anim_key)
		sf.set_animation_speed(anim_key, anim_speeds[anim_name])
		sf.set_animation_loop(anim_key, anim_loops[anim_name])
		for f in fc:
			var at := AtlasTexture.new()
			at.atlas  = tex
			at.region = Rect2(f * ORC_FW, 0, ORC_FW, ORC_FH)
			sf.add_frame(anim_key, at)
	if not sf.has_animation(&"idle"):
		sf.add_animation(&"idle")
		sf.set_animation_speed(&"idle", 8.0)
		sf.set_animation_loop(&"idle", true)
	return sf


# ── Player + Camera ───────────────────────────────────────────────────────
func _build_player() -> void:
	_player = FieldArea.build_player(self, SPAWN_SRC * MAP_SCALE,
		Rect2(Vector2.ZERO, MAP))
	var combat := FieldArea.build_combat(_player as CharacterBody2D, SPAWN_SRC * MAP_SCALE)
	FieldArea.build_interface(self, _player as CharacterBody2D, combat, "The Dungeon")
	FieldArea.add_tint(self, Color(0.65, 0.72, 0.85), "DungeonTint")


# ── Per-frame glow flicker ────────────────────────────────────────────────
func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var sec := Time.get_ticks_msec() * 0.001
	for item: Dictionary in _torch_glows:
		var glow: Sprite2D = item["glow"]
		if not is_instance_valid(glow):
			continue
		var ph: float = item["phase"]
		var f  := 0.5 + 0.5 * sin(sec * 7.5 + ph) + 0.25 * sin(sec * 13.0 + ph * 1.7)
		glow.scale     = Vector2.ONE * (1.9 + 0.25 * f)
		glow.modulate.a = 0.4 + 0.2 * f
