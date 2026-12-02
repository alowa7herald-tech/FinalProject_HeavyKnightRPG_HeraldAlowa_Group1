
extends CharacterBody2D

signal died(mob: Node)

# -------------------------------------------------
# GOBLIN SCOUT - SETTINGS
# -------------------------------------------------

@export var mob_name: String = "Goblin Scout"
@export var classification: String = "Goblin"
@export var mob_level: int = 3
@export var threat: String = "Medium"
## Voice family: "goblin", "orc" or "warchief". Picks the attack/hurt/death
## sounds from SystemInterface.SFX (see tools/generate_mob_sfx.js).
@export var sfx_set: String = "goblin"

@export var max_health: int = 50
@export var move_speed: float = 75.0
@export var attack_damage: int = 15
@export var defense: int = 1

@export var detection_range: float = 180.0
@export var attack_range: float = 65.0
@export var attack_cooldown: float = 1.5
@export var patrol_radius: float = 0.0

@export var exp_reward: int = 30

## Drop table: each entry {item_id, chance 0-1, min, max}
@export var drops: Array = [
	{"item": "slime_gel",    "chance": 0.80, "min": 1, "max": 2},
	{"item": "health_potion","chance": 0.35, "min": 1, "max": 1},
	{"item": "iron_scrap",   "chance": 0.20, "min": 1, "max": 1},
]

# -------------------------------------------------
# NODES
# -------------------------------------------------

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var detection_area: Area2D = $DetectionArea
@onready var attack_area: Area2D = $AttackArea

# -------------------------------------------------
# ENEMY STATE
# -------------------------------------------------

var current_health: int
var hp: int = 50
var max_hp: int = 50

var player: CharacterBody2D = null

var facing: String = "down"

var is_attacking: bool = false
var is_hurt: bool = false
var is_dead: bool = false

var _attack_cd: float = 0.0
var _stun_t: float = 0.0
var _knock: Vector2 = Vector2.ZERO
var _flash: float = 0.0
var _t: float = 0.0
var _home_pos: Vector2 = Vector2.ZERO
var _roam_target: Vector2 = Vector2.ZERO
var _roam_pause: float = 0.0
var _skills_seen: Dictionary = {}

const ADAPT_AFTER := 3
const ADAPT_RESIST := 0.3
const RESIST_LABEL := "Braces after 3 uses of the same skill"


# -------------------------------------------------
# READY
# -------------------------------------------------

func _ready() -> void:
	max_hp = max_health
	current_health = max_health
	hp = current_health
	_home_pos = global_position
	_roam_target = global_position

	# Put goblin in "mobs" group so KnightCombat swing can hit it
	add_to_group("mobs")

	sprite.animation_finished.connect(_on_animation_finished)

	detection_area.body_entered.connect(_on_player_detected)
	detection_area.body_exited.connect(_on_player_lost)

	play_animation("idle_down")
	call_deferred("_check_initial_detection")
	queue_redraw()


func _check_initial_detection() -> void:
	if not is_instance_valid(detection_area):
		return
	for body in detection_area.get_overlapping_bodies():
		if _is_player_body(body):
			player = body as CharacterBody2D
			return


# -------------------------------------------------
# MAIN AI
# -------------------------------------------------

func _physics_process(delta: float) -> void:
	_t += delta
	_attack_cd = maxf(0.0, _attack_cd - delta)
	_flash = maxf(0.0, _flash - delta * 5.0)

	if is_dead:
		velocity = Vector2.ZERO
		return

	_knock = _knock.move_toward(Vector2.ZERO, 700.0 * delta)

	if _stun_t > 0.0:
		_stun_t = maxf(0.0, _stun_t - delta)
		velocity = _knock
		move_and_slide()
		_update_visuals()
		return

	if is_hurt or is_attacking:
		velocity = _knock
		move_and_slide()
		_update_visuals()
		return

	# Fallback detection if body entered before group assignment or overlaps
	if not is_instance_valid(player):
		player = null
		for body in detection_area.get_overlapping_bodies():
			if _is_player_body(body):
				player = body as CharacterBody2D
				break
		if player == null:
			var p := get_tree().get_first_node_in_group("player") as CharacterBody2D
			if p != null and global_position.distance_to(p.global_position) <= detection_range:
				player = p

	# NO PLAYER DETECTED
	if not is_instance_valid(player):
		player = null
		if patrol_radius > 8.0:
			var to_wp := _roam_target - global_position
			if to_wp.length() < 16.0:
				_roam_pause -= delta
				velocity = _knock
				play_animation("idle_" + facing)
				if _roam_pause <= 0.0:
					var a := randf() * TAU
					var r := randf_range(24.0, patrol_radius)
					_roam_target = _home_pos + Vector2(cos(a) * r, sin(a) * r * 0.75)
					_roam_pause = randf_range(0.8, 2.0)
			else:
				var rdir := to_wp.normalized()
				update_facing(rdir)
				velocity = rdir * (move_speed * 0.55) + _knock
				play_animation("walk_" + facing)
		else:
			velocity = _knock
			play_animation("idle_" + facing)
		move_and_slide()
		_update_visuals()
		return

	# Do not attack a defeated player
	var combat = get_tree().get_first_node_in_group("knight_combat")
	if combat != null and combat.has_method("is_alive") and not combat.is_alive():
		velocity = _knock
		play_animation("idle_" + facing)
		move_and_slide()
		_update_visuals()
		return

	# PLAYER DISTANCE
	var distance: float = global_position.distance_to(player.global_position)
	var leash := maxf(detection_range * 1.45, 220.0)
	if distance > leash or (patrol_radius > 8.0 and global_position.distance_to(_home_pos) > patrol_radius + leash):
		player = null
		velocity = _knock
		play_animation("idle_" + facing)
		move_and_slide()
		_update_visuals()
		return
	var direction: Vector2 = global_position.direction_to(player.global_position)

	update_facing(direction)

	var in_attack_range := distance <= attack_range or (is_instance_valid(attack_area) and attack_area.overlaps_body(player))

	# -------------------------------------------------
	# CHASE
	# -------------------------------------------------

	if not in_attack_range:
		velocity = direction * move_speed + _knock
		play_animation("walk_" + facing)
		move_and_slide()
		_update_visuals()
		return

	# -------------------------------------------------
	# ATTACK
	# -------------------------------------------------

	velocity = _knock
	move_and_slide()

	if _attack_cd <= 0.0:
		start_attack()
	else:
		play_animation("idle_" + facing)
	_update_visuals()


func _update_visuals() -> void:
	if is_instance_valid(sprite):
		var tint := Color.WHITE
		if is_attacking:
			tint = Color.WHITE.lerp(Color(1.0, 0.5, 0.45), 0.45)
		if _flash > 0.0:
			tint = tint.lerp(Color(2.0, 2.0, 2.0), _flash)
		sprite.modulate = tint
	queue_redraw()


func _draw() -> void:
	if is_dead:
		return

	# Telegraph "!" during attack windup
	if is_attacking:
		draw_string(ThemeDB.fallback_font, Vector2(-6.0, -52.0), "!",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color(1.0, 0.25, 0.2))

	# Stun stars
	if _stun_t > 0.0:
		for i in 3:
			var a := _t * 6.0 + TAU * float(i) / 3.0
			draw_circle(Vector2(cos(a) * 14.0, -48.0 + sin(a) * 3.0), 2.6, Color(1.0, 0.9, 0.3))

	# Health bar above goblin
	if max_health > 0 and current_health > 0:
		var w := 46.0
		var bar_y := -42.0
		draw_rect(Rect2(-w * 0.5 - 1.0, bar_y - 1.0, w + 2.0, 7.0), Color(0, 0, 0, 0.8))
		draw_rect(Rect2(-w * 0.5, bar_y, w * clampf(float(current_health) / float(max_health), 0.0, 1.0), 5.0), Color(0.85, 0.2, 0.2))


# -------------------------------------------------
# DIRECTION
# -------------------------------------------------

func update_facing(direction: Vector2) -> void:
	if absf(direction.x) > absf(direction.y):
		if direction.x > 0.0:
			facing = "right"
		else:
			facing = "left"
	else:
		if direction.y > 0.0:
			facing = "down"
		else:
			facing = "up"


# -------------------------------------------------
# ANIMATION
# -------------------------------------------------

func play_animation(animation_name: String, force_restart: bool = false) -> void:
	if sprite.sprite_frames == null:
		return

	if not sprite.sprite_frames.has_animation(animation_name):
		push_warning("Goblin animation missing: " + animation_name)
		return

	if force_restart or sprite.animation != animation_name or not sprite.is_playing():
		sprite.play(animation_name)
		if force_restart:
			sprite.frame = 0


# -------------------------------------------------
# ATTACK
# -------------------------------------------------

func start_attack() -> void:
	if is_attacking or _attack_cd > 0.0 or is_dead or _stun_t > 0.0:
		return

	is_attacking = true
	velocity = Vector2.ZERO

	play_animation("attack_" + facing, true)
	SystemInterface.play_sfx(self, sfx_set + "_attack", 0.0, randf_range(0.95, 1.08))


func _on_animation_finished() -> void:
	if is_dead:
		queue_free()
		return

	if is_attacking:
		is_attacking = false
		_attack_cd = attack_cooldown

		# Apply damage only if player is still close.
		if is_instance_valid(player):
			var distance: float = global_position.distance_to(player.global_position)
			var in_hit_range := distance <= attack_range + 18.0 or (is_instance_valid(attack_area) and attack_area.overlaps_body(player))
			if in_hit_range:
				var combat = get_tree().get_first_node_in_group("knight_combat")
				if combat != null and combat.has_method("receive_hit"):
					combat.receive_hit(attack_damage, global_position, self)
				elif player.has_method("take_damage"):
					player.take_damage(attack_damage)

	if is_hurt:
		is_hurt = false


# -------------------------------------------------
# KNIGHT COMBAT / SYSTEM INTERFACE HELPERS
# -------------------------------------------------

func hit_radius() -> float:
	return 18.0


func is_winding_up() -> bool:
	return is_attacking and not is_dead


func stun(seconds: float) -> void:
	if is_dead:
		return
	_stun_t = maxf(_stun_t, seconds)
	if is_attacking:
		is_attacking = false
		_attack_cd = maxf(_attack_cd, 0.5)
	play_animation("idle_" + facing)


func register_skill(skill: String) -> void:
	if skill.is_empty() or skill == "risk" or skill == "swing_heavy":
		return
	var count := int(_skills_seen.get(skill, 0)) + 1
	_skills_seen[skill] = count
	if count == ADAPT_AFTER:
		Mob.float_text(get_parent(), global_position + Vector2(0.0, -58.0),
			"ADAPTED TO %s" % skill.to_upper(), Color(0.7, 0.82, 0.95), 15)


func skill_resistance(skill: String) -> float:
	return ADAPT_RESIST if int(_skills_seen.get(skill, 0)) >= ADAPT_AFTER else 0.0


func inspect_info() -> Dictionary:
	return {
		"name": mob_name,
		"classification": classification,
		"level": mob_level,
		"threat": threat,
		"hp": current_health,
		"max_hp": max_health,
		"attack": attack_damage,
		"defense": defense,
		"exp_reward": exp_reward,
		"windup": 0.8,
		"adaptation": RESIST_LABEL,
	}


# -------------------------------------------------
# RECEIVE DAMAGE  (called by KnightCombat swing / skills)
# -------------------------------------------------

func receive_hit(amount: int, from_pos: Vector2 = Vector2.ZERO, _attacker: Node = null) -> void:
	take_damage(amount, from_pos)


func take_damage(amount: int, from_pos: Vector2 = Vector2.ZERO, knockback: float = 0.0, stun_time: float = 0.0) -> int:
	if is_dead:
		return 0

	if defense > 0:
		amount = maxi(1, amount - defense)

	current_health = maxi(0, current_health - amount)
	hp = current_health
	_flash = 1.0

	if knockback > 0.0:
		var away := (global_position - from_pos).normalized()
		if away == Vector2.ZERO:
			away = Vector2.DOWN
		_knock = away * knockback

	# Flash floating damage number
	SystemInterface.play_sfx(self, sfx_set + "_hurt", -6.0, randf_range(0.85, 1.0))
	Mob.float_text(get_parent(), global_position - Vector2(0, 34), "-%d" % amount, Color(1, 0.85, 0.35))

	if current_health <= 0:
		die()
		return amount

	if stun_time > 0.0:
		stun(stun_time)

	if is_attacking:
		is_attacking = false
		_attack_cd = maxf(_attack_cd, 0.4)

	is_hurt = true
	velocity = _knock
	play_animation("hurt_" + facing, true)
	queue_redraw()
	return amount


# -------------------------------------------------
# DEATH + LOOT DROPS
# -------------------------------------------------

func die() -> void:
	if is_dead:
		return

	is_dead = true
	is_attacking = false
	is_hurt = false

	remove_from_group("mobs")
	velocity = Vector2.ZERO

	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 0)

	play_animation("death_" + facing, true)
	SystemInterface.play_sfx(self, sfx_set + "_death", 0.0, randf_range(0.92, 1.04))

	died.emit(self)

	# Grant EXP to KnightCombat if present
	var combat = get_tree().get_first_node_in_group("knight_combat")
	if combat != null:
		if combat.has_method("on_mob_died"):
			combat.on_mob_died(self)
		elif combat.has_method("gain_exp"):
			combat.gain_exp(exp_reward)

	# Spawn loot drops
	_spawn_drops()
	queue_redraw()


func _spawn_drops() -> void:
	for entry in drops:
		var chance: float = float(entry.get("chance", 0.0))
		if randf() > chance:
			continue
		var item_id: String = str(entry.get("item", "slime_gel"))
		var count_min: int = int(entry.get("min", 1))
		var count_max: int = int(entry.get("max", 1))
		var count: int = randi_range(count_min, count_max)
		for _i in count:
			LootDrop.spawn(get_parent(), global_position, item_id)


# -------------------------------------------------
# PLAYER DETECTION
# -------------------------------------------------

func _is_player_body(body: Node) -> bool:
	return body is CharacterBody2D and (body.is_in_group("player") or body.name == "Player")


func _on_player_detected(body: Node2D) -> void:
	if _is_player_body(body):
		player = body as CharacterBody2D


func _on_player_lost(body: Node2D) -> void:
	if body == player:
		player = null
