class_name ForestWolf
extends CharacterBody2D
## Roaming Shadow Wolf using the packed 7x5 wolf_sheet.png spritesheet.
## Patrols Whispering Woods after the dungeon is cleared and lunges at the knight.

signal died(mob: Node)

const WOLF_SHEET: Texture2D = preload("res://assets/forest/mobs/wolf_sheet.png")
const CELL := Vector2i(128, 92)
const ROW_ANIMS := [
	{"name": "idle",   "row": 0, "cols": 6, "fps": 7.0,  "loop": true},
	{"name": "walk",   "row": 1, "cols": 6, "fps": 9.0,  "loop": true},
	{"name": "run",    "row": 2, "cols": 5, "fps": 12.0, "loop": true},
	{"name": "attack", "row": 3, "cols": 4, "fps": 12.0, "loop": false},
	{"name": "die",    "row": 4, "cols": 7, "fps": 10.0, "loop": false},
]

const ADAPT_AFTER := 3
const ADAPT_RESIST := 0.3
const RESIST_LABEL := "Adapts to repeated skills after 3 hits"

enum State { IDLE, ROAM, CHASE, WINDUP, ATTACK, RECOVER, DEAD }

@export var mob_name: String = "Shadow Wolf"
@export var classification: String = "Forest Beast"
@export var mob_level: int = 5
@export var threat: String = "High"

@export var max_hp: int = 95
@export var damage: int = 56
@export var defense: int = 2
@export var move_speed: float = 128.0
@export var roam_speed: float = 58.0
@export var patrol_radius: float = 175.0
@export var aggro_range: float = 290.0
@export var attack_range: float = 64.0
@export var windup_time: float = 0.42
@export var attack_cooldown: float = 1.25
@export var exp_reward: int = 50
@export var gold_reward: int = 18
@export var body_scale: float = 1.0

@export var drops: Array = [
	{"item": "iron_scrap", "chance": 0.55, "min": 1, "max": 2},
	{"item": "health_potion", "chance": 0.35, "min": 1, "max": 1},
]

var hp: int = 0
var home_pos: Vector2 = Vector2.ZERO
var last_loot: Dictionary = {}

var _state: State = State.ROAM
var _state_t: float = 0.0
var _cd: float = 0.0
var _stun_t: float = 0.0
var _knock: Vector2 = Vector2.ZERO
var _facing_left: bool = false
var _roam_target: Vector2 = Vector2.ZERO
var _roam_pause: float = 0.0
var _attack_dealt: bool = false
var _aggro_forced: bool = false

var _combat: Node = null
var _spr: AnimatedSprite2D = null
var _skills_seen: Dictionary = {}


func _ready() -> void:
	hp = max_hp
	if home_pos == Vector2.ZERO:
		home_pos = global_position
	_roam_target = _pick_roam_point()
	add_to_group("mobs")
	collision_layer = 3
	collision_mask = 1
	_ensure_nodes()
	_play_anim(&"walk")
	queue_redraw()


func _ensure_nodes() -> void:
	var col := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if col == null:
		col = CollisionShape2D.new()
		col.name = "CollisionShape2D"
		var rect := RectangleShape2D.new()
		rect.size = Vector2(36.0 * body_scale, 18.0 * body_scale)
		col.shape = rect
		add_child(col)

	_spr = get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if _spr == null:
		_spr = AnimatedSprite2D.new()
		_spr.name = "AnimatedSprite2D"
		add_child(_spr)

	_spr.sprite_frames = _build_frames()
	_spr.scale = Vector2(0.85 * body_scale, 0.85 * body_scale)
	_spr.position = Vector2(0.0, -24.0 * body_scale)
	_spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if not _spr.animation_finished.is_connected(_on_anim_finished):
		_spr.animation_finished.connect(_on_anim_finished)


func _build_frames() -> SpriteFrames:
	var sf := SpriteFrames.new()
	if sf.has_animation(&"default"):
		sf.remove_animation(&"default")
	for entry in ROW_ANIMS:
		var anim_name := StringName(str(entry["name"]))
		var row: int = int(entry["row"])
		var cols: int = int(entry["cols"])
		sf.add_animation(anim_name)
		sf.set_animation_speed(anim_name, float(entry["fps"]))
		sf.set_animation_loop(anim_name, bool(entry["loop"]))
		for c in cols:
			var atlas := AtlasTexture.new()
			atlas.atlas = WOLF_SHEET
			atlas.region = Rect2(c * CELL.x, row * CELL.y, CELL.x, CELL.y)
			sf.add_frame(anim_name, atlas)
	return sf


func _play_anim(anim_name: StringName) -> void:
	if _spr == null:
		return
	if _spr.animation != anim_name:
		_spr.play(anim_name)
	_spr.flip_h = _facing_left


func _on_anim_finished() -> void:
	if _state == State.ATTACK:
		_state = State.RECOVER
		_state_t = 0.2
		_play_anim(&"idle")


func _physics_process(delta: float) -> void:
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
		_knock = _knock.move_toward(Vector2.ZERO, 900.0 * delta)
		move_and_slide()
		_play_anim(&"idle")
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
					_roam_pause = randf_range(0.8, 1.8)
				else:
					var dir := to_wp.normalized()
					if absf(dir.x) > 0.08:
						_facing_left = dir.x < 0.0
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
			velocity = lunge * (move_speed * 1.35 if _state_t < 0.2 else 0.0)
			move_and_slide()
			if not _attack_dealt and _state_t >= 0.16:
				_attack_dealt = true
				_deliver_bite()
			if _state_t >= 0.45:
				_cd = attack_cooldown
				_state = State.RECOVER
				_state_t = 0.22

		State.RECOVER:
			velocity = Vector2.ZERO
			_play_anim(&"idle")
			_state_t -= delta
			if _state_t <= 0.0:
				_state = State.CHASE

	queue_redraw()


func _pick_roam_point() -> Vector2:
	var a := randf() * TAU
	var r := randf_range(30.0, patrol_radius)
	return home_pos + Vector2(cos(a) * r, sin(a) * r * 0.72)


func _deliver_bite() -> void:
	if _combat == null or not is_instance_valid(_combat):
		return
	var alive_val: Variant = _combat.call("is_alive")
	if not bool(alive_val):
		return
	var player := _combat.get_parent() as Node2D
	if player != null and global_position.distance_to(player.global_position) <= attack_range + 24.0:
		SystemInterface.play_sfx(self, "enemy_attack", -1.0, randf_range(1.12, 1.24))
		_combat.call("receive_hit", damage, global_position, self)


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
	return 20.0 * body_scale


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
	var dir := (global_position - from_pos).normalized()
	_knock = dir * knockback
	SystemInterface.play_sfx(self, "wolf_hurt", -3.0, randf_range(0.95, 1.08))
	Mob.float_text(get_parent(), global_position + Vector2(0.0, -48.0), "-%d" % dmg, Color(1.0, 0.9, 0.35), 21)
	if stun_time > 0.0:
		stun(stun_time)

	if _spr != null:
		_spr.modulate = Color(2.0, 0.75, 0.75)
		var tw := create_tween()
		tw.tween_property(_spr, "modulate", Color.WHITE, 0.18)

	if hp <= 0:
		_die()


func _die() -> void:
	_state = State.DEAD
	remove_from_group("mobs")
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 0)
	_play_anim(&"die")
	SystemInterface.play_sfx(self, "monster_defeat", -1.0, randf_range(1.1, 1.2))

	if _combat != null and is_instance_valid(_combat) and _combat.has_method("add_exp"):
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
	tw.tween_property(self, "modulate:a", 0.0, 0.4)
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
		"notes": "Fierce shadow wolf stalking Whispering Woods.",
		"resistance": RESIST_LABEL,
	}


func _draw() -> void:
	if _state == State.DEAD:
		return
	if _state == State.WINDUP:
		draw_string(ThemeDB.fallback_font, Vector2(-6.0, -56.0), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Color(1.0, 0.28, 0.2))
	if hp < max_hp:
		var bw := 48.0
		draw_rect(Rect2(-bw * 0.5, -48.0, bw, 5.0), Color(0.15, 0.08, 0.08, 0.9))
		draw_rect(Rect2(-bw * 0.5, -48.0, bw * clampf(float(hp) / float(max_hp), 0.0, 1.0), 5.0), Color(0.86, 0.24, 0.24))
