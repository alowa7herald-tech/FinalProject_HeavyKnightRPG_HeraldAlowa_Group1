class_name RoyalKnight
extends CharacterBody2D
## Royal Knight guard using the 7x7 royal_knight_sheet.png spritesheet.
## Supports roaming patrol around a home point, aggro chasing, telegraphed
## spear lunges, full KnightCombat/SystemInterface integration, and Captain
## promotion inside the Castle Guard Hall.

signal died(mob: Node)

const SHEET_TEX: Texture2D = preload("res://assets/castle/royal_knight_sheet.png")
const FRAME_SIZE := Vector2i(148, 104)
const COLS := 7
const ROW_ANIMS := [
	{"name": "idle", "row": 0, "fps": 6.0, "loop": true},
	{"name": "walk", "row": 1, "fps": 8.0, "loop": true},
	{"name": "run", "row": 2, "fps": 11.0, "loop": true},
	{"name": "jump", "row": 3, "fps": 10.0, "loop": false},
	{"name": "attack", "row": 4, "fps": 13.0, "loop": false},
	{"name": "hurt", "row": 5, "fps": 12.0, "loop": false},
	{"name": "die", "row": 6, "fps": 10.0, "loop": false},
]

const ADAPT_AFTER := 3
const ADAPT_RESIST := 0.3
const RESIST_LABEL := "Shields against repeated skills after 3 hits"

enum State { IDLE, ROAM, CHASE, WINDUP, ATTACK, RECOVER, HURT, DEAD }

@export var mob_name: String = "Royal Knight"
@export var classification: String = "Crown Guard"
@export var mob_level: int = 6
@export var threat: String = "High"

@export var max_hp: int = 110
@export var damage: int = 16
@export var defense: int = 3
@export var move_speed: float = 92.0
@export var roam_speed: float = 48.0
@export var patrol_radius: float = 135.0
@export var aggro_range: float = 280.0
@export var attack_range: float = 68.0
@export var windup_time: float = 0.48
@export var attack_cooldown: float = 1.3
@export var exp_reward: int = 55
@export var gold_reward: int = 18
@export_range(0.6, 2.0, 0.05) var body_scale: float = 1.0
@export var is_captain: bool = false

@export var drops: Array = [
	{"item": "health_potion", "chance": 0.45, "min": 1, "max": 1},
	{"item": "iron_scrap", "chance": 0.65, "min": 1, "max": 2},
]

var hp: int = 0
var ai_paused: bool = false
var home_pos: Vector2 = Vector2.ZERO
var last_loot: Dictionary = {}

var _state: State = State.ROAM
var _state_t: float = 0.0
var _cd: float = 0.0
var _stun_t: float = 0.0
var _flash: float = 0.0
var _knock: Vector2 = Vector2.ZERO
var _facing_left: bool = false
var _roam_target: Vector2 = Vector2.ZERO
var _roam_pause: float = 0.0
var _attack_dealt: bool = false
var _aggro_forced: bool = false
var _t: float = 0.0

var _combat: Node = null
var _spr: AnimatedSprite2D = null
var _skills_seen: Dictionary = {}


func _ready() -> void:
	if is_captain:
		if mob_name == "Royal Knight":
			mob_name = "Royal Knight Captain"
		max_hp = maxi(max_hp, 175)
		damage = maxi(damage, 22)
		defense = maxi(defense, 5)
		mob_level = maxi(mob_level, 8)
		threat = "Very High"
		exp_reward = maxi(exp_reward, 95)
		gold_reward = maxi(gold_reward, 35)
		body_scale = maxf(body_scale, 1.18)

	hp = max_hp
	if home_pos == Vector2.ZERO:
		home_pos = global_position
	_roam_target = _pick_roam_point()
	_t = randf() * 6.0

	add_to_group("mobs")
	collision_layer = 3
	collision_mask = 1

	_ensure_body_and_sprite()
	_play_anim(&"walk")
	queue_redraw()


func _ensure_body_and_sprite() -> void:
	var col := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if col == null:
		col = CollisionShape2D.new()
		col.name = "CollisionShape2D"
		var rect := RectangleShape2D.new()
		rect.size = Vector2(28.0 * body_scale, 16.0 * body_scale)
		col.shape = rect
		add_child(col)

	_spr = get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if _spr == null:
		_spr = AnimatedSprite2D.new()
		_spr.name = "AnimatedSprite2D"
		add_child(_spr)

	_spr.sprite_frames = _build_sprite_frames()
	var s := 0.88 * body_scale
	_spr.scale = Vector2(s, s)
	_spr.position = Vector2(0.0, -34.0 * body_scale)
	if is_captain:
		_spr.modulate = Color(1.12, 1.03, 0.82)
	if not _spr.animation_finished.is_connected(_on_anim_finished):
		_spr.animation_finished.connect(_on_anim_finished)


func _build_sprite_frames() -> SpriteFrames:
	var sf := SpriteFrames.new()
	if sf.has_animation(&"default"):
		sf.remove_animation(&"default")
	for entry in ROW_ANIMS:
		var anim_name := StringName(str(entry["name"]))
		var row: int = int(entry["row"])
		sf.add_animation(anim_name)
		sf.set_animation_speed(anim_name, float(entry["fps"]))
		sf.set_animation_loop(anim_name, bool(entry["loop"]))
		for col_idx in COLS:
			var atlas := AtlasTexture.new()
			atlas.atlas = SHEET_TEX
			atlas.region = Rect2(
				col_idx * FRAME_SIZE.x,
				row * FRAME_SIZE.y,
				FRAME_SIZE.x,
				FRAME_SIZE.y
			)
			sf.add_frame(anim_name, atlas)
	return sf


func _play_anim(anim_name: StringName) -> void:
	if _spr == null or _spr.sprite_frames == null:
		return
	if _spr.animation != anim_name:
		_spr.play(anim_name)
	_spr.flip_h = _facing_left


func _on_anim_finished() -> void:
	if _state == State.ATTACK:
		_state = State.RECOVER
		_state_t = 0.25
		_play_anim(&"idle")
	elif _state == State.HURT:
		if _state != State.DEAD:
			_state = State.CHASE
			_play_anim(&"run")


func _physics_process(delta: float) -> void:
	_t += delta
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 6.0)
	if _cd > 0.0:
		_cd = maxf(0.0, _cd - delta)

	if _combat == null or not is_instance_valid(_combat):
		_combat = get_tree().get_first_node_in_group("knight_combat")

	if _state == State.DEAD:
		velocity = Vector2.ZERO
		queue_redraw()
		return

	if ai_paused:
		velocity = Vector2.ZERO
		_play_anim(&"idle")
		queue_redraw()
		return

	if _stun_t > 0.0:
		_stun_t = maxf(0.0, _stun_t - delta)
		velocity = _knock
		_knock = _knock.move_toward(Vector2.ZERO, 900.0 * delta)
		move_and_slide()
		_play_anim(&"hurt")
		queue_redraw()
		return

	if _knock.length_squared() > 4.0:
		velocity = _knock
		_knock = _knock.move_toward(Vector2.ZERO, 950.0 * delta)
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
			_play_anim(&"idle")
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
				if to_wp.length() < 16.0:
					velocity = Vector2.ZERO
					_state = State.IDLE
					_roam_pause = randf_range(1.0, 2.2)
				else:
					var dir := to_wp.normalized()
					_facing_left = dir.x < -0.08 if absf(dir.x) > 0.08 else _facing_left
					velocity = dir * roam_speed
					move_and_slide()
					_play_anim(&"walk")

		State.CHASE:
			if player == null or dist > aggro_range * 1.65 or global_position.distance_to(home_pos) > patrol_radius + aggro_range * 1.45:
				_aggro_forced = false
				_state = State.ROAM
				_roam_target = _pick_roam_point()
				queue_redraw()
				return
			if absf(to_player.x) > 4.0:
				_facing_left = to_player.x < 0.0
			if dist <= attack_range and _cd <= 0.0:
				velocity = Vector2.ZERO
				_state = State.WINDUP
				_state_t = windup_time
				_attack_dealt = false
				_play_anim(&"idle")
			elif dist <= attack_range * 0.85:
				velocity = Vector2.ZERO
				_play_anim(&"idle")
			else:
				velocity = to_player.normalized() * move_speed
				move_and_slide()
				_play_anim(&"run")

		State.WINDUP:
			velocity = Vector2.ZERO
			if player != null and absf(to_player.x) > 4.0:
				_facing_left = to_player.x < 0.0
			_play_anim(&"idle")
			_state_t -= delta
			if _state_t <= 0.0:
				_state = State.ATTACK
				_state_t = 0.0
				_attack_dealt = false
				_play_anim(&"attack")

		State.ATTACK:
			_state_t += delta
			var lunge := Vector2(-1.0 if _facing_left else 1.0, 0.0)
			if player != null and to_player.length() > 4.0:
				lunge = to_player.normalized()
			velocity = lunge * (move_speed * 0.9 if _state_t < 0.16 else 0.0)
			move_and_slide()
			if not _attack_dealt and _state_t >= 0.18:
				_attack_dealt = true
				_deliver_strike()
			if _state_t >= 0.52:
				_cd = attack_cooldown
				_state = State.RECOVER
				_state_t = 0.22

		State.RECOVER:
			velocity = Vector2.ZERO
			_play_anim(&"idle")
			_state_t -= delta
			if _state_t <= 0.0:
				_state = State.CHASE

		State.HURT:
			velocity = _knock
			_knock = _knock.move_toward(Vector2.ZERO, 950.0 * delta)
			move_and_slide()
			_state_t -= delta
			if _state_t <= 0.0:
				_state = State.CHASE

	queue_redraw()


func _pick_roam_point() -> Vector2:
	if patrol_radius <= 8.0:
		return home_pos
	var a := randf() * TAU
	var r := randf_range(28.0, patrol_radius)
	return home_pos + Vector2(cos(a) * r, sin(a) * r * 0.72)


func _deliver_strike() -> void:
	if _combat == null or not is_instance_valid(_combat):
		return
	var alive_val: Variant = _combat.call("is_alive")
	if not bool(alive_val):
		return
	var player := _combat.get_parent() as Node2D
	if player == null:
		return
	if global_position.distance_to(player.global_position) <= attack_range + 22.0:
		_combat.call("receive_hit", damage, global_position, self)
		GameSettings.play_sfx("res://assets/audio/sfx/sword_swing_heavy.wav", 0.0)
		SystemInterface.play_sfx(self, "enemy_attack", -4.0, randf_range(0.9, 1.0))


func stun(seconds: float) -> void:
	if _state == State.DEAD:
		return
	_stun_t = maxf(_stun_t, seconds)
	_state = State.RECOVER
	_state_t = 0.2
	_cd = maxf(_cd, 0.45)


func is_winding_up() -> bool:
	return _state == State.WINDUP


func hit_radius() -> float:
	return 18.0 * body_scale


func register_skill(skill: String) -> float:
	var n: int = int(_skills_seen.get(skill, 0)) + 1
	_skills_seen[skill] = n
	return 1.0 - ADAPT_RESIST if n > ADAPT_AFTER else 1.0


func skill_resistance(skill: String) -> float:
	return ADAPT_RESIST if int(_skills_seen.get(skill, 0)) > ADAPT_AFTER else 0.0


func take_damage(amount: int, from_pos: Vector2, knockback: float = 130.0, stun_time: float = 0.0) -> void:
	if _state == State.DEAD or amount <= 0:
		return
	_aggro_forced = true
	var dmg := maxi(1, amount - defense)
	hp = maxi(0, hp - dmg)
	_flash = 1.0
	var dir := (global_position - from_pos).normalized()
	if dir == Vector2.ZERO:
		dir = Vector2.RIGHT
	_knock = dir * knockback * (0.75 if is_captain else 1.0)
	SystemInterface.play_sfx(self, "mob_hurt", -5.0, randf_range(0.82, 0.92))
	Mob.float_text(get_parent(), global_position + Vector2(0.0, -56.0 * body_scale),
		"-%d" % dmg, Color(1.0, 0.9, 0.35), 22)
	if stun_time > 0.0:
		stun(stun_time)
	elif _state != State.WINDUP and _state != State.ATTACK:
		_state = State.HURT
		_state_t = 0.22
		_play_anim(&"hurt")

	if _spr != null:
		_spr.modulate = Color(2.0, 0.75, 0.75)
		var base_mod := Color(1.12, 1.03, 0.82) if is_captain else Color.WHITE
		var tw := create_tween()
		tw.tween_property(_spr, "modulate", base_mod, 0.18)

	if hp <= 0:
		_die()


func _die() -> void:
	_state = State.DEAD
	remove_from_group("mobs")
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 0)
	_play_anim(&"die")
	SystemInterface.play_sfx(self, "knight_death", 0.0, randf_range(0.95, 1.05))

	if _combat != null and is_instance_valid(_combat):
		if _combat.has_method("add_exp"):
			_combat.call("add_exp", exp_reward)
	SaveManager.add_gold(gold_reward)
	var holder := get_parent()
	for entry in drops:
		var d: Dictionary = entry
		if randf() <= float(d.get("chance", 0.5)):
			var cnt := randi_range(int(d.get("min", 1)), int(d.get("max", 1)))
			for i in cnt:
				LootDrop.spawn(holder, global_position, str(d.get("item", "iron_scrap")))
			var item_id := str(d.get("item", "iron_scrap"))
			last_loot[item_id] = int(last_loot.get(item_id, 0)) + cnt

	died.emit(self)

	var tw := create_tween()
	tw.tween_interval(0.75)
	tw.tween_property(self, "modulate:a", 0.0, 0.45)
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
		"notes": "Disciplined spearman in heavy steel armor." + (" Commands the Castle Guard." if is_captain else ""),
		"resistance": RESIST_LABEL,
	}


func _draw() -> void:
	if _state == State.DEAD:
		return
	var s := body_scale
	# Ground shadow
	var shadow := PackedVector2Array()
	for i in 16:
		var a := TAU * float(i) / 16.0
		shadow.append(Vector2(cos(a) * 20.0 * s, sin(a) * 6.0 * s + 2.0))
	draw_colored_polygon(shadow, Color(0.0, 0.0, 0.0, 0.34))

	if is_captain:
		draw_circle(Vector2(0.0, 0.0), 22.0 * s, Color(0.95, 0.78, 0.25, 0.14))

	var top_y := -74.0 * s
	# Telegraph ring + "!"
	if _state == State.WINDUP:
		var p := clampf(1.0 - _state_t / maxf(windup_time, 0.01), 0.0, 1.0)
		draw_arc(Vector2.ZERO, attack_range * (0.45 + 0.55 * p), 0.0, TAU, 28, Color(1.0, 0.28, 0.2, 0.65), 2.5)
		draw_string(ThemeDB.fallback_font, Vector2(-6.0, top_y - 14.0), "!",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Color(1.0, 0.28, 0.2))

	if _stun_t > 0.0:
		for i in 3:
			var a := _t * 6.0 + float(i) * (TAU / 3.0)
			draw_circle(Vector2(cos(a) * 14.0, top_y - 8.0 + sin(a) * 4.0), 3.0, Color(1.0, 0.92, 0.3))

	# Overhead name + HP bar
	var bw := 54.0 * s
	var bh := 6.0
	var bx := -bw * 0.5
	var by := top_y
	if is_captain or hp < max_hp:
		draw_rect(Rect2(bx - 1.0, by - 1.0, bw + 2.0, bh + 2.0), Color(0.06, 0.06, 0.09, 0.9))
		draw_rect(Rect2(bx, by, bw, bh), Color(0.22, 0.08, 0.08, 0.9))
		var fill := clampf(float(hp) / maxf(float(max_hp), 1.0), 0.0, 1.0)
		var bar_col := Color(0.95, 0.74, 0.22) if is_captain else Color(0.86, 0.22, 0.22)
		draw_rect(Rect2(bx, by, bw * fill, bh), bar_col)
		if is_captain:
			draw_string(ThemeDB.fallback_font, Vector2(-60.0, by - 6.0), mob_name,
				HORIZONTAL_ALIGNMENT_CENTER, 120, 11, Color(1.0, 0.88, 0.45))
