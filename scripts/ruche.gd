class_name Ruche
extends Node2D
## Ruche, the luck-obsessed alchemist who talks her way onto the knight's road.
##
## She follows the knight, throws a six-sided die at the nearest monster, and
## quietly raises the drop rate of everything that dies nearby. Joining her is
## a story flag (TutorialState "ruche_joined"), so she appears in every field scene
## through Ruche.spawn_if_joined().
##
## Looks come from scenes/ruche.tscn (AnimatedSprite2D "Sprite"): scale, fps and
## frames are edited in the editor, not here.

signal dice_rolled(roll: int, mob: Node2D)

const SCENE := "res://scenes/ruche.tscn"
const DICE_CD := 2.8
const DICE_RANGE := 300.0
const FOLLOW_OFFSET := Vector2(-52.0, 24.0)

## Extra drop chance for anything killed while she is with the party.
var luck := 0.12

## True while she is still standing in Brackenfall waiting to be recruited:
## she idles and talks, but does not follow or fight.
var waiting := false

var _combat: KnightCombat
var _player: Node2D
var _player_sprite: AnimatedSprite2D

var _cd := 1.6
var _t := 0.0
var _roll := 0
var _roll_t := 0.0

## 1.0 = facing right, -1.0 = facing left.
var _face := 1.0

@onready var _sprite: AnimatedSprite2D = $Sprite


func _ready() -> void:
	# Waiting in the village is a different role from travelling with the party:
	# only the travelling Ruche counts for drop luck.
	add_to_group("ruche_waiting" if waiting else "ruche")

	_t = randf() * 4.0
	_sprite.play(&"idle")


## Builds her from the scene (load, not preload: the scene uses this script).
static func create() -> Ruche:
	return (load(SCENE) as PackedScene).instantiate() as Ruche


## Adds her to a field scene only when the story flag is set.
static func spawn_if_joined(host: Node, player: Node2D) -> Ruche:
	if not TutorialState.is_done("ruche_joined"):
		return null

	var ruche := Ruche.create()
	ruche.name = "Ruche"
	host.add_child(ruche)

	if player != null:
		ruche.global_position = player.global_position + FOLLOW_OFFSET

	return ruche


func _process(delta: float) -> void:
	_t += delta
	_roll_t = maxf(0.0, _roll_t - delta)

	if waiting:
		return

	# Find the knight's combat controller.
	if _combat == null or not is_instance_valid(_combat):
		_combat = get_tree().get_first_node_in_group("knight_combat") as KnightCombat

	if _combat == null or not is_instance_valid(_combat):
		return

	_player = _combat.get_parent() as Node2D

	if _player == null:
		return

	# ---------------------------------------------------------
	# PLAYER SPRITE / FACING DIRECTION
	# ---------------------------------------------------------

	if _player_sprite == null or not is_instance_valid(_player_sprite):
		_player_sprite = _player.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D

	if _player_sprite != null:
		# Only copy facing during horizontal or diagonal walking.
		# Vertical walking and idle preserve Ruche's last facing.
		if _player_sprite.animation in [
			&"walk_right",
			&"walk_southeast",
			&"walk_northeast"
		]:
			_face = 1.0 if _player_sprite.flip_h else -1.0

	# ---------------------------------------------------------
	# FOLLOW THE KNIGHT
	# ---------------------------------------------------------

	var target := _player.global_position + FOLLOW_OFFSET + Vector2(
		0.0,
		-sin(_t * 2.2) * 2.0
	)

	var before := global_position

	global_position = global_position.lerp(
		target,
		clampf(delta * 3.0, 0.0, 1.0)
	)

	# Ruche follows the knight's facing direction.
	# Her artwork faces right by default.
	_sprite.flip_h = _face < 0.0

	# ---------------------------------------------------------
	# WALK / IDLE ANIMATION
	# ---------------------------------------------------------

	var anim := &"walk" if before.distance_to(global_position) / delta > 15.0 else &"idle"

	if _sprite.animation != anim:
		_sprite.play(anim)

	# ---------------------------------------------------------
	# COMBAT / DICE THROWING
	# ---------------------------------------------------------

	_cd = maxf(0.0, _cd - delta)

	if _cd <= 0.0 and _combat.is_alive() and _combat.is_processing():
		var mob := _nearest_mob()

		if mob != null:
			_dice(mob)
		else:
			_cd = 0.5

	queue_redraw()


func _nearest_mob() -> Node2D:
	var best: Node2D = null
	var best_d := DICE_RANGE

	for node in get_tree().get_nodes_in_group("mobs"):
		var mob := node as Node2D
		if mob == null or not mob.has_method("take_damage"):
			continue
		var mob_hp: Variant = mob.get("hp")
		if mob_hp != null and int(mob_hp) <= 0:
			continue
		if mob.has_method("is_dead") and bool(mob.get("is_dead")):
			continue

		var d := mob.global_position.distance_to(global_position)

		if d < best_d:
			best_d = d
			best = mob

	return best


func _dice(mob: Node2D) -> void:
	_cd = DICE_CD
	_roll = randi_range(1, 6)
	_roll_t = 0.9

	# A die that rolls high hits harder, and a 6 also mends a little HP.
	var dmg := 4 + _roll * 6

	var dealt_val: Variant = mob.call(
		"take_damage",
		dmg,
		global_position,
		110.0,
		0.2
	)
	var dealt: int = int(dealt_val) if dealt_val != null else dmg

	Mob.float_text(
		get_parent(),
		global_position + Vector2(0.0, _head_y() - 32.0),
		"DICE %d   -%d" % [_roll, dealt],
		Color(0.95, 0.86, 0.55),
		18
	)

	if _roll == 6 and _combat != null and is_instance_valid(_combat) and _combat.hp < _combat.max_hp:
		_combat.hp = mini(_combat.max_hp, _combat.hp + 12)
		Mob.float_text(
			get_parent(),
			_player.global_position + Vector2(0.0, -56.0),
			"LUCKY 6! +12 HP",
			Color(0.45, 0.95, 0.55),
			18
		)

	dice_rolled.emit(_roll, mob)


# ---------------------------------------------------------------------------
# ROLL NUMBER POPPING UP OVER HER HEAD
# ---------------------------------------------------------------------------

## Local y of the top of her head; follows whatever scale you set on "Sprite".
func _head_y() -> float:
	var tex := _sprite.sprite_frames.get_frame_texture(
		_sprite.animation,
		0
	)

	return _sprite.position.y - tex.get_height() * _sprite.scale.y


func _draw() -> void:
	if _roll_t > 0.0:
		var lift := (0.9 - _roll_t) * 26.0

		draw_string(
			ThemeDB.fallback_font,
			Vector2(-4.0, _head_y() - 8.0 - lift),
			str(_roll),
			HORIZONTAL_ALIGNMENT_CENTER,
			8.0,
			22,
			Color(1.0, 0.92, 0.6)
		)
