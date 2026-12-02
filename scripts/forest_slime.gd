class_name ForestSlime
extends CharacterBody2D
## Animated 4-directional Forest Slime using the uploaded slime_idle / attack /
## hurt / death 64x64 sprite sheets. Roams around the forest after the dungeon
## is cleared and integrates with KnightCombat & SystemInterface.

signal died(mob: Node)

const TEX_IDLE: Texture2D = preload("res://assets/forest/mobs/slime_idle.png")
const TEX_ATTACK: Texture2D = preload("res://assets/forest/mobs/slime_attack.png")
const TEX_HURT: Texture2D = preload("res://assets/forest/mobs/slime_hurt.png")
const TEX_DEATH: Texture2D = preload("res://assets/forest/mobs/slime_death.png")
const CELL := 64

const ADAPT_AFTER := 3
const ADAPT_RESIST := 0.3
const RESIST_LABEL := "Hardens against repeated skills after 3 hits"

enum State { IDLE, ROAM, CHASE, WINDUP, ATTACK, HURT, DEAD }

@export var mob_name: String = "Forest Slime"
@export var classification: String = "Slime Monster"
@export var mob_level: int = 4
@export var threat: String = "Medium"

@export var max_hp: int = 70
@export var damage: int = 50
@export var defense: int = 1
@export var move_speed: float = 68.0
@export var roam_speed: float = 36.0
@export var patrol_radius: float = 135.0
@export var aggro_range: float = 230.0
@export var attack_range: float = 52.0
@export var windup_time: float = 0.45
@export var attack_cooldown: float = 1.4
@export var exp_reward: int = 35
@export var gold_reward: int = 12
@export var body_scale: float = 1.0

@export var drops: Array = [
	{"item": "slime_gel", "chance": 0.90, "min": 1, "max": 2},
	{"item": "health_potion", "chance": 0.30, "min": 1, "max": 1},
]

var hp: int = 0
var home_pos: Vector2 = Vector2.ZERO
var last_loot: Dictionary = {}

var _state: State = State.ROAM
var _state_t: float = 0.0
var _cd: float = 0.0
var _stun_t: float = 0.0
var _knock: Vector2 = Vector2.ZERO
var _facing: String = "down"
var _roam_target: Vector2 = Vector2.ZERO
var _roam_pause: float = 0.0
var _attack_dealt: bool = false
var _aggro_forced: bool = false
var _t: float = 0.0

var _combat: Node = null
var _spr: AnimatedSprite2D = null
var _skills_seen: Dictionary = {}


func _ready() -> void:
	hp = max_hp
	if home_pos == Vector2.ZERO:
		home_pos = global_position
	_roam_target = _pick_roam_point()
	_t = randf() * 5.0
	add_to_group("mobs")
	collision_layer = 3
	collision_mask = 1
	_ensure_nodes()
	_play_dir_anim("idle")
	queue_redraw()


func _ensure_nodes() -> void:
	var col := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if col == null:
		col = CollisionShape2D.new()
		col.name = "CollisionShape2D"
		var rect := RectangleShape2D.new()
		rect.size = Vector2(26.0 * body_scale, 16.0 * body_scale)
		col.shape = rect
		add_child(col)

	_spr = get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if _spr == null:
		_spr = AnimatedSprite2D.new()
		_spr.name = "AnimatedSprite2D"
		add_child(_spr)

	_spr.sprite_frames = _build_frames()
	_spr.scale = Vector2(1.45 * body_scale, 1.45 * body_scale)
	_spr.position = Vector2(0.0, -8.0 * body_scale)
	_spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if not _spr.animation_finished.is_connected(_on_anim_finished):
		_spr.animation_finished.connect(_on_anim_finished)


func _build_frames() -> SpriteFrames:
	var sf := SpriteFrames.new()
	if sf.has_animation(&"default"):
		sf.remove_animation(&"default")
	var dirs := ["down", "up", "left", "right"]
	for row_idx in dirs.size():
		var d: String = dirs[row_idx]
		_add_row(sf, "idle_" + d, TEX_IDLE, row_idx, 6, 8.0, true)
		_add_row(sf, "attack_" + d, TEX_ATTACK, row_idx, 10, 14.0, false)
		_add_row(sf, "hurt_" + d, TEX_HURT, row_idx, 5, 12.0, false)
		_add_row(sf, "death_" + d, TEX_DEATH, row_idx, 10, 12.0, false)
	return sf


func _add_row(sf: SpriteFrames, anim_name: String, tex: Texture2D, row: int, cols: int, fps: float, loop: bool) -> void:
	var sn := StringName(anim_name)
	sf.add_animation(sn)
	sf.set_animation_speed(sn, fps)
	sf.set_animation_loop(sn, loop)
	for c in cols:
		var atlas := AtlasTexture.new()
		atlas.atlas = tex
		atlas.region = Rect2(c * CELL, row * CELL, CELL, CELL)
		sf.add_frame(sn, atlas)


func _update_facing(dir: Vector2) -> void:
	if dir.length_squared() < 0.01:
		return
	if absf(dir.x) > absf(dir.y):
		_facing = "right" if dir.x > 0.0 else "left"
	else:
		_facing = "down" if dir.y > 0.0 else "up"


func _play_dir_anim(prefix: String) -> void:
	if _spr == null:
		return
	var sn := StringName(prefix + "_" + _facing)
	if _spr.animation != sn:
		_spr.play(sn)


func _on_anim_finished() -> void:
	if _state == State.ATTACK or _state == State.HURT:
		if _state != State.DEAD:
			_state = State.CHASE
			_play_dir_anim("idle")


func _physics_process(delta: float) -> void:
	_t += delta
	if _cd > 0.0:
		_cd = maxf(0.0, _cd - delta)

	if _combat == null or not is_instance_valid(_combat):
		_combat = get_tree().get_first_node_in_group("knight_combat")
	if _combat != null:
		Mob.apply_level_scale(self, _combat)

	if _state == State.DEAD:
		velocity = Vector2.ZERO
		queue_redraw()
		return

	if _stun_t > 0.0:
		_stun_t = maxf(0.0, _stun_t - delta)
		velocity = _knock
		_knock = _knock.move_toward(Vector2.ZERO, 800.0 * delta)
		move_and_slide()
		_play_dir_anim("hurt")
		queue_redraw()
		return

	if _knock.length_squared() > 4.0:
		velocity = _knock
		_knock = _knock.move_toward(Vector2.ZERO, 850.0 * delta)
		move_and_slide()
		queue_redraw()
		return

	var player: Node2D = null
	if _combat != null and is_instance_valid(_combat):
		var alive_val: Variant = _combat.call("is_alive")
		if bool(alive_val):
			player = _combat.get_parent() as Node2D

	var dist := INF
	var to_player := Vector2.ZERO
	if player != null:
		to_player = player.global_position - global_position
		dist = to_player.length()

	match _state:
		State.IDLE:
			velocity = Vector2.ZERO
			_play_dir_anim("idle")
			if player != null and (dist <= aggro_range or _aggro_forced):
				_state = State.CHASE
			else:
				_roam_pause -= delta
				if _roam_pause <= 0.0:
					_roam_target = _pick_roam_point()
					_state = State.ROAM

		State.ROAM:
			if player != null and (dist <= aggro_range or _aggro_forced):
				_state = State.CHASE
			else:
				var to_wp := _roam_target - global_position
				if to_wp.length() < 14.0:
					velocity = Vector2.ZERO
					_state = State.IDLE
					_roam_pause = randf_range(0.9, 2.0)
				else:
					var dir := to_wp.normalized()
					_update_facing(dir)
					velocity = dir * roam_speed
					move_and_slide()
					_play_dir_anim("idle")

		State.CHASE:
			if player == null or dist > aggro_range * 1.6 or global_position.distance_to(home_pos) > patrol_radius + aggro_range * 1.4:
				_aggro_forced = false
				_state = State.ROAM
				_roam_target = _pick_roam_point()
				queue_redraw()
				return
			_update_facing(to_player)
			if dist <= attack_range and _cd <= 0.0:
				velocity = Vector2.ZERO
				_state = State.WINDUP
				_state_t = windup_time
				_attack_dealt = false
			elif dist <= attack_range * 0.85:
				velocity = Vector2.ZERO
			else:
				velocity = to_player.normalized() * move_speed
				move_and_slide()
			_play_dir_anim("idle")

		State.WINDUP:
			velocity = Vector2.ZERO
			_state_t -= delta
			if _state_t <= 0.0:
				_state = State.ATTACK
				_state_t = 0.0
				_attack_dealt = false
				_play_dir_anim("attack")

		State.ATTACK:
			_state_t += delta
			velocity = Vector2.ZERO
			if not _attack_dealt and _state_t >= 0.28:
				_attack_dealt = true
				_deliver_hit()
			if _state_t >= 0.68:
				_cd = attack_cooldown
				_state = State.CHASE

		State.HURT:
			velocity = _knock
			_knock = _knock.move_toward(Vector2.ZERO, 850.0 * delta)
			move_and_slide()
			_state_t -= delta
			if _state_t <= 0.0:
				_state = State.CHASE

	queue_redraw()


func _pick_roam_point() -> Vector2:
	var a := randf() * TAU
	var r := randf_range(26.0, patrol_radius)
	return home_pos + Vector2(cos(a) * r, sin(a) * r * 0.75)


func _deliver_hit() -> void:
	if _combat == null or not is_instance_valid(_combat):
		return
	var alive_val: Variant = _combat.call("is_alive")
	if not bool(alive_val):
		return
	var player := _combat.get_parent() as Node2D
	if player != null and global_position.distance_to(player.global_position) <= attack_range + 22.0:
		SystemInterface.play_sfx(self, "enemy_attack", -2.0, randf_range(1.06, 1.2))
		_combat.call("receive_hit", damage, global_position, self)


func stun(seconds: float) -> void:
	if _state == State.DEAD:
		return
	_stun_t = maxf(_stun_t, seconds)
	_state = State.CHASE
	_cd = maxf(_cd, 0.4)


func is_winding_up() -> bool:
	return _state == State.WINDUP


func hit_radius() -> float:
	return 16.0 * body_scale


func register_skill(skill: String) -> float:
	var n: int = int(_skills_seen.get(skill, 0)) + 1
	_skills_seen[skill] = n
	return 1.0 - ADAPT_RESIST if n > ADAPT_AFTER else 1.0


func skill_resistance(skill: String) -> float:
	return ADAPT_RESIST if int(_skills_seen.get(skill, 0)) > ADAPT_AFTER else 0.0


func take_damage(amount: int, from_pos: Vector2, knockback: float = 140.0, stun_time: float = 0.0) -> void:
	if _state == State.DEAD or amount <= 0:
		return
	_aggro_forced = true
	var dmg := maxi(1, amount - defense)
	hp = maxi(0, hp - dmg)
	var dir := (global_position - from_pos).normalized()
	_knock = dir * knockback
	SystemInterface.play_sfx(self, "mob_hurt", -6.0, randf_range(1.05, 1.2))
	Mob.float_text(get_parent(), global_position + Vector2(0.0, -34.0), "-%d" % dmg, Color(1.0, 0.9, 0.35), 21)
	if stun_time > 0.0:
		stun(stun_time)
	elif _state != State.WINDUP and _state != State.ATTACK:
		_state = State.HURT
		_state_t = 0.25
		_play_dir_anim("hurt")

	if _spr != null:
		_spr.modulate = Color(2.0, 0.8, 0.8)
		var tw := create_tween()
		tw.tween_property(_spr, "modulate", Color.WHITE, 0.16)

	if hp <= 0:
		_die()


func _die() -> void:
	_state = State.DEAD
	remove_from_group("mobs")
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 0)
	_play_dir_anim("death")
	GameSettings.play_sfx("res://assets/audio/sfx/slime_death.mp3", 0.0)

	if _combat != null and is_instance_valid(_combat) and _combat.has_method("add_exp"):
		_combat.call("add_exp", exp_reward)
	SaveManager.add_gold(gold_reward)

	var holder := get_parent()
	for entry in drops:
		var d: Dictionary = entry
		if randf() <= float(d.get("chance", 0.5)):
			var cnt := randi_range(int(d.get("min", 1)), int(d.get("max", 1)))
			for i in cnt:
				LootDrop.spawn(holder, global_position, str(d.get("item", "slime_gel")))
			var item_id := str(d.get("item", "slime_gel"))
			last_loot[item_id] = int(last_loot.get(item_id, 0)) + cnt

	died.emit(self)
	var tw := create_tween()
	tw.tween_interval(0.75)
	tw.tween_property(self, "modulate:a", 0.0, 0.35)
	tw.tween_callback(queue_free)


func inspect_info() -> Dictionary:
	return {
		"name": mob_name,
		"classification": classification,
		"level": mob_level,
		"threat": threat,
		"hp": hp,
		"max_hp": max_hp,
		"attack": damage,
		"defense": defense,
		"speed": int(move_speed),
		"exp": exp_reward,
		"gold": gold_reward,
		"notes": "Wild forest slime woken after the dungeon seal broke.",
		"resistance": RESIST_LABEL,
	}


func _draw() -> void:
	if _state == State.DEAD:
		return
	if _state == State.WINDUP:
		draw_string(ThemeDB.fallback_font, Vector2(-6.0, -40.0), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color(1.0, 0.28, 0.2))
	if hp < max_hp:
		var bw := 40.0
		draw_rect(Rect2(-bw * 0.5, -34.0, bw, 5.0), Color(0.15, 0.08, 0.08, 0.9))
		draw_rect(Rect2(-bw * 0.5, -34.0, bw * clampf(float(hp) / float(max_hp), 0.0, 1.0), 5.0), Color(0.42, 0.9, 0.45))
