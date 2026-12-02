@tool
extends Node2D
## A Brackenfall villager.
##
## The village only shipped front-facing cutouts, so tools/make_npc_sheets.py
## turns each of them into an animation sheet (assets/village/npcs/sheets/):
##
##   row 0-3   walk_down / walk_left / walk_right / walk_up   (4 frames)
##   row 4-7   idle_down / idle_left / idle_right / idle_up   (2 frames)
##   row 8-9   talk_down / talk_up                            (3 frames)
##
## This script finds that sheet from the still Sprite2D's texture, replaces the
## still with an AnimatedSprite2D and drives it from the patrol. If a sheet is
## missing the village keeps using the still sprite, so nothing breaks.
##
## Inspector: display_name, quest_role, dialogue, patrol_distance, phase.
## village.gd opens and closes conversations with start_talking()/stop_talking().

const FRAME_COLUMNS := 4
const FRAME_ROWS := 10
## Padding baked into every cell by tools/make_npc_sheets.py.
const SHEET_PAD := 4

const WALK_SPEED := 26.0
const TURN_PAUSE := 0.9

const ANIMATIONS := [
	{"name": "walk_down", "row": 0, "frames": 4, "fps": 8.0},
	{"name": "walk_left", "row": 1, "frames": 4, "fps": 8.0},
	{"name": "walk_right", "row": 2, "frames": 4, "fps": 8.0},
	{"name": "walk_up", "row": 3, "frames": 4, "fps": 8.0},
	{"name": "idle_down", "row": 4, "frames": 2, "fps": 2.5},
	{"name": "idle_left", "row": 5, "frames": 2, "fps": 2.5},
	{"name": "idle_right", "row": 6, "frames": 2, "fps": 2.5},
	{"name": "idle_up", "row": 7, "frames": 2, "fps": 2.5},
	{"name": "talk_down", "row": 8, "frames": 3, "fps": 5.0},
	{"name": "talk_up", "row": 9, "frames": 3, "fps": 5.0},
]

@export var display_name: String = "Villager"
@export_enum("none", "guildmaster", "watchman") var quest_role: String = "none"
@export_multiline var dialogue: String = "A peaceful day in Brackenfall."
@export var patrol_distance: float = 0.0
@export var phase: float = 0.0

var home: Vector2
var talking: bool = false
var _night := false

var _still: Sprite2D
var _anim: AnimatedSprite2D
var _dir: float = 1.0
var _pause: float = 0.0

## Built once per sheet and shared by every villager using it.
static var _sheet_cache: Dictionary = {}


func _ready() -> void:
	home = position
	_pause = fmod(maxf(phase, 0.0), TURN_PAUSE * 2.0)
	_name_tag()
	if Engine.is_editor_hint():
		return
	_setup_sprite()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if talking:
		return
	if _night:
		_play("idle_down")
		return
	if patrol_distance <= 1.0:
		_play("idle_down")
		return
	if _pause > 0.0:
		_pause -= delta
		_play("idle_right" if _dir > 0.0 else "idle_left")
		return
	position.x += _dir * WALK_SPEED * delta
	if position.x > home.x + patrol_distance:
		position.x = home.x + patrol_distance
		_dir = -1.0
		_pause = TURN_PAUSE
	elif position.x < home.x - patrol_distance:
		position.x = home.x - patrol_distance
		_dir = 1.0
		_pause = TURN_PAUSE
	_play("walk_right" if _dir > 0.0 else "walk_left")


## Dusk closes the village: villagers dim and stop patrolling (indoors).
func set_night(value: bool) -> void:
	if _night == value:
		return
	_night = value
	modulate.a = 0.4 if value else 1.0
	if value:
		talking = false
		_play("idle_down")


## Called by village.gd when a conversation starts: face the knight and talk.
func start_talking() -> void:
	talking = true
	_pause = 0.0
	_play("talk_down")


func stop_talking() -> void:
	talking = false
	_play("idle_down" if patrol_distance <= 1.0 else ("idle_right" if _dir > 0.0 else "idle_left"))


func _play(anim: String) -> void:
	if _anim == null:
		return
	if _anim.animation == anim and _anim.is_playing():
		return
	_anim.play(anim)


func _name_tag() -> void:
	var tag := get_node_or_null("NameTag") as Label
	if tag != null:
		tag.text = display_name


# ---------------------------------------------------------------------------
# Spritesheet
# ---------------------------------------------------------------------------

func _setup_sprite() -> void:
	_still = get_node_or_null("Sprite2D") as Sprite2D
	if _still == null:
		return
	var path := _sheet_path(_still)
	if path.is_empty():
		return
	var frames := sheet_frames(path)
	if frames == null:
		return   # no sheet yet (project not imported): keep the still image

	_anim = AnimatedSprite2D.new()
	_anim.name = "AnimatedSprite2D"
	_anim.sprite_frames = frames
	_anim.centered = false
	_anim.scale = _still.scale
	_anim.texture_filter = _still.texture_filter
	# Cells carry SHEET_PAD transparent pixels around the figure; shift the
	# node so the figure lands exactly where the still was drawn.
	_anim.position = _still.position - Vector2(SHEET_PAD, SHEET_PAD) * _still.scale
	_anim.z_index = _still.z_index
	add_child(_anim)
	_still.visible = false
	_play("idle_down" if patrol_distance <= 1.0 else "idle_right")


func _sheet_path(still: Sprite2D) -> String:
	if still.texture == null:
		return ""
	var src := still.texture.resource_path
	if not src.begins_with("res://") or not src.ends_with(".png"):
		return ""
	return src.get_base_dir() + "/sheets/" + src.get_file().get_basename() + "_sheet.png"


static func sheet_frames(path: String) -> SpriteFrames:
	if _sheet_cache.has(path):
		return _sheet_cache[path]
	var tex := _load_texture(path)
	if tex == null:
		return null
	var frames := _build_frames(tex)
	_sheet_cache[path] = frames
	return frames


static func _build_frames(tex: Texture2D) -> SpriteFrames:
	var frame_w := float(tex.get_width()) / float(FRAME_COLUMNS)
	var frame_h := float(tex.get_height()) / float(FRAME_ROWS)
	var frames := SpriteFrames.new()
	if frames.has_animation("default"):
		frames.remove_animation("default")
	for def in ANIMATIONS:
		var anim := str(def["name"])
		var row := int(def["row"])
		var count := int(def["frames"])
		frames.add_animation(anim)
		frames.set_animation_loop(anim, true)
		frames.set_animation_speed(anim, float(def["fps"]))
		for column in count:
			var frame := AtlasTexture.new()
			frame.atlas = tex
			frame.region = Rect2(column * frame_w, row * frame_h, frame_w, frame_h)
			frames.add_frame(anim, frame)
	return frames


static func _load_texture(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		var res := load(path) as Texture2D
		if res != null:
			return res
	# A freshly added PNG that Godot has not imported yet still loads here.
	var img := Image.new()
	if img.load(path) == OK and img.get_width() > 0:
		return ImageTexture.create_from_image(img)
	return null
