extends CharacterBody2D

# -------------------------------------------------
# PLAYER BASE STATS
# -------------------------------------------------

@export var move_speed: float = 180.0
@export var base_attack: int = 10
@export var base_defense: int = 0
signal attack_strike
## Frame of the attack animation where the blade sweeps through (the painted arc starts at 7).
@export var attack_strike_frame := 8
var attack: int = 10
var defense: int = 0
var current_move_speed: float = 180.0
## Temporary multiplier set by KnightCombat (guarding, swinging). 1.0 = none.
var speed_mult: float = 1.0

# Equipment bonuses
const SWORD_ATTACK_BONUS := 10
const SHIELD_DEFENSE_BONUS := 15
const ARMOR_DEFENSE_BONUS := 20

const SHIELD_SPEED_PENALTY := 25.0
const ARMOR_SPEED_PENALTY := 35.0

# Shield capacity bonuses
const SHIELD_SH_BONUS := 15.0
const ARMOR_SH_BONUS := 20.0

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D

# The attack sheet draws the knight smaller in a bigger cell; this ratio and
# offset match his size and feet to the walk sheets. Player size itself is the
# AnimatedSprite2D node's Scale in the Inspector.
## Size/feet fix for sheets that draw the knight smaller in a bigger cell.
## {animation: [scale_ratio, offset]}. Animations not listed use [1.0, Vector2.ZERO].
## Per-animation size ratio and feet offset. The ratio multiplies the node's Scale,
## so the node Scale stays the overall player size. Missing = 1.0 / no offset.
@export var anim_scale: Dictionary[String, float] = {
	"attack": 1.00,
	"walk_southeast": 1.0,
	"walk_northeast": 1.0,
}
@export var anim_offset: Dictionary[String, Vector2] = {
}
var attacking := false
var base_scale: Vector2


func _ready() -> void:
	SaveManager.apply_player_state(self)
	if not InventoryManager.inventory_changed.is_connected(_on_inventory_changed):
		InventoryManager.inventory_changed.connect(_on_inventory_changed)

	# Frames and FPS are set by hand on $AnimatedSprite2D (Inspector > Sprite Frames).
	base_scale = sprite.scale
	assert(sprite.sprite_frames != null, "Player: assign SpriteFrames on AnimatedSprite2D")
	sprite.sprite_frames.set_animation_loop("attack", false)  # animation_finished only fires when not looping
	sprite.animation_finished.connect(func(): attacking = false)
	play_animation("idle_down")
	recalculate_stats()
	sprite.frame_changed.connect(func() -> void:
		if attacking and sprite.animation == "attack" and sprite.frame == attack_strike_frame - 4:  # clip peaks 0.2s in = 4 frames @20fps
			GameSettings.play_sfx("res://assets/audio/sfx/sword_swing_heavy.wav", 6.0)
		if attacking and sprite.animation == "attack" and sprite.frame == attack_strike_frame:
			attack_strike.emit())


# -------------------------------------------------
# MOVEMENT
# -------------------------------------------------

const STEP_INTERVAL := 0.42  # heavy knight = slow cadence
var _step_t := 0.0
var _step_i := 0


## "grass" / "dirt" / "" (silent: water, or a scene with no ground info).
## Forest asks its own terrain generator; the village is grass.
func _surface() -> String:
	var scene := get_tree().current_scene
	if scene == null:
		return ""
	if scene.has_method("_terrain_at"):
		var t: int = scene.call("_terrain_at", global_position)
		return "grass" if t == scene.T_GRASS else ("dirt" if t == scene.T_DIRT else "")
	# Areas that draw their own ground: grass in the village, packed earth in the
	# cemetery, the Playbox, the arena and the castle halls.
	var path := scene.scene_file_path
	if "village" in path:
		return "grass"
	if "cemetery" in path or "dungeon" in path or "arena" in path or "castle" in path or "throne" in path:
		return "dirt"
	return ""


func _footsteps(delta: float, direction: Vector2) -> void:
	var surface := _surface()
	if direction == Vector2.ZERO or attacking or surface.is_empty():
		_step_t = 0.0  # first step lands immediately on the next move
		return
	_step_t -= delta
	if _step_t <= 0.0:
		_step_t = STEP_INTERVAL / maxf(speed_mult, 0.1)
		_step_i = (_step_i + randi_range(1, 3)) % 4  # never the same variant twice in a row
		GameSettings.play_sfx("res://assets/audio/sfx/step_%s_%d.wav" % [surface, _step_i + 1], 6.0)


func _physics_process(_delta: float) -> void:
	var direction := Input.get_vector(
		"move_left",
		"move_right",
		"move_up",
		"move_down"
	)

	velocity = direction * current_move_speed * speed_mult
	move_and_slide()
	_footsteps(_delta, direction)

	update_animation(direction)


# -------------------------------------------------
# INVENTORY CHANGES
# -------------------------------------------------

func _on_inventory_changed() -> void:
	recalculate_stats()


# -------------------------------------------------
# PLAYER STAT CALCULATIONS
# -------------------------------------------------

func recalculate_stats() -> void:
	var has_sword := not InventoryManager.equipped_weapon.is_empty()
	var has_shield := not InventoryManager.equipped_shield.is_empty()
	var has_armor := not InventoryManager.equipped_armor.is_empty()

	attack = base_attack
	defense = base_defense
	current_move_speed = move_speed

	if has_sword:
		attack += SWORD_ATTACK_BONUS

	if has_shield:
		defense += SHIELD_DEFENSE_BONUS
		current_move_speed -= SHIELD_SPEED_PENALTY

	if has_armor:
		defense += ARMOR_DEFENSE_BONUS
		current_move_speed -= ARMOR_SPEED_PENALTY

	current_move_speed = maxf(60.0, current_move_speed)

	# -------------------------------------------------
	# SHIELD CAPACITY FROM EQUIPMENT
	# -------------------------------------------------

	var shield_bonus: float = 0.0

	if has_shield:
		shield_bonus += SHIELD_SH_BONUS

	if has_armor:
		shield_bonus += ARMOR_SH_BONUS

	var new_max_shield: float = 100.0 + shield_bonus

	# Preserve current SH and add only newly gained capacity.
	var current_sh: float = PlayerStatusHUD.current_shield
	var old_max_sh: float = PlayerStatusHUD.max_shield

	var increase: float = new_max_shield - old_max_sh

	if increase > 0.0:
		current_sh += increase

	# Use the existing HUD function.
	PlayerStatusHUD.set_shield(
		current_sh,
		new_max_shield
	)

	print("------ PLAYER STATS ------")
	print("Attack: ", attack)
	print("Defense: ", defense)
	print("Movement Speed: ", current_move_speed)
	print("Maximum Shield: ", new_max_shield)
	print("--------------------------")


# -------------------------------------------------
# SPRITE FRAMES + ANIMATION
# -------------------------------------------------

func update_animation(direction: Vector2) -> void:
	if attacking:
		return

	if direction == Vector2.ZERO:
		sprite.flip_h = false
		play_animation("idle_down")
	elif absf(direction.x) > 0.30 and absf(direction.y) > 0.30:
		# Diagonals: only right-facing sheets exist; left is mirrored.
		sprite.flip_h = direction.x < 0
		play_animation("walk_southeast" if direction.y > 0 else "walk_northeast")
	elif abs(direction.x) > abs(direction.y):
		sprite.flip_h = direction.x < 0
		play_animation("walk_right")
	else:
		sprite.flip_h = false
		play_animation("walk_down" if direction.y > 0 else "walk_up")


## Called by KnightCombat on Heavy Swing. Side sheet only, so up/down swings
## keep the last horizontal facing.
func play_attack(facing: Vector2) -> void:
	attacking = true
	if facing.x != 0.0:
		sprite.flip_h = facing.x < 0
	play_animation("attack")
	sprite.frame = 0


func play_animation(animation_name: String) -> void:
		sprite.scale = base_scale * anim_scale.get(animation_name, 1.0)
		sprite.offset = anim_offset.get(animation_name, Vector2.ZERO)
		if sprite.animation != animation_name or not sprite.is_playing():
			sprite.play(animation_name)

## Direction the attack animation faces (the sheet only shows left or right).
func attack_dir() -> Vector2:
	return Vector2.LEFT if sprite.flip_h else Vector2.RIGHT
