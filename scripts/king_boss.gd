class_name KingBoss
extends CharacterBody2D
## King Aldric — Final Boss of the Royal Castle Throne Room.
## Starts in royal scepter attire during the throne room cutscene, plays a
## multi-frame transformation animation into battle form, and wields both
## standard skills and unblockable / undodgeable sovereign skills.

signal died(boss: Node)
signal transformation_finished

const BOSS_SHEET: Texture2D = preload("res://assets/castle/king_boss_sheet.png")
const FRAME_SIZE := Vector2i(176, 188)

const ADAPT_AFTER := 4
const ADAPT_RESIST := 0.25
const RESIST_LABEL := "Sovereign resolve dulls repeated skills after 4 hits"

enum State {
	WAIT_CUTSCENE,
	TRANSFORMING,
	IDLE,
	CHASE,
	WINDUP_CLEAVE,
	WINDUP_CHARGE,
	CHARGING,
	WINDUP_UNBLOCKABLE,
	WINDUP_ULTIMATE,
	RECOVER,
	DEAD,
}

@export var mob_name: String = "King Aldric"
@export var classification: String = "Sovereign Boss"
@export var mob_level: int = 12
@export var threat: String = "Extreme"
@export var max_hp: int = 420
@export var defense: int = 6
@export var cleave_damage: int = 24
@export var charge_damage: int = 28
@export var unblockable_damage: int = 32
@export var ultimate_damage: int = 44
@export var move_speed: float = 98.0
@export var exp_reward: int = 400
@export var gold_reward: int = 250

var hp: int = 0
var ai_active: bool = false
var last_loot: Dictionary = {}

var _state: State = State.WAIT_CUTSCENE
var _state_t: float = 0.0
var _cd: float = 0.0
var _unblockable_cd: float = 3.5
var _ultimate_cd: float = 8.5
var _stun_t: float = 0.0
var _knock: Vector2 = Vector2.ZERO
var _facing_left: bool = false
var _charge_dir: Vector2 = Vector2.DOWN
var _judgment_pos: Vector2 = Vector2.ZERO
var _transform_ring: float = 0.0
var _ult_flash: float = 0.0
var _t: float = 0.0
var _used_first_ult: bool = false
var _skills_seen: Dictionary = {}

var _combat: Node = null
var _spr: AnimatedSprite2D = null
var _hud_layer: CanvasLayer = null
var _hp_fill: ColorRect = null
var _hp_label: Label = null
var _skill_banner: Label = null


func _ready() -> void:
	hp = max_hp
	add_to_group("mobs")
	collision_layer = 3
	collision_mask = 1

	_ensure_nodes()
	_play_anim(&"royal_idle")
	queue_redraw()


func _ensure_nodes() -> void:
	var col := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if col == null:
		col = CollisionShape2D.new()
		col.name = "CollisionShape2D"
		var rect := RectangleShape2D.new()
		rect.size = Vector2(44.0, 24.0)
		col.shape = rect
		add_child(col)

	_spr = get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if _spr == null:
		_spr = AnimatedSprite2D.new()
		_spr.name = "AnimatedSprite2D"
		add_child(_spr)

	_spr.sprite_frames = _build_frames()
	_spr.scale = Vector2(0.76, 0.76)
	_spr.position = Vector2(0.0, -56.0)
	_spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _build_frames() -> SpriteFrames:
	var sf := SpriteFrames.new()
	if sf.has_animation(&"default"):
		sf.remove_animation(&"default")

	# Row 0 Col 0: Royal standing form
	_add_seq(sf, &"royal_idle", [Vector2i(0, 0)], 2.0, true)
	# Row 0 Cols 0..3: Transforming from royal robes + scepter into battle sword stance
	_add_seq(sf, &"transform", [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0)], 2.6, false)
	# Row 0 Col 3: Battle ready stance
	_add_seq(sf, &"battle_idle", [Vector2i(3, 0)], 2.0, true)
	# Row 1 Cols 0..3: Battle walk stride
	_add_seq(sf, &"battle_walk", [Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1)], 8.0, true)
	# Attack windup uses drawn blade frame, strike lunges
	_add_seq(sf, &"battle_attack", [Vector2i(2, 0), Vector2i(3, 0)], 7.0, false)
	return sf


func _add_seq(sf: SpriteFrames, anim_name: StringName, coords: Array, fps: float, loop: bool) -> void:
	sf.add_animation(anim_name)
	sf.set_animation_speed(anim_name, fps)
	sf.set_animation_loop(anim_name, loop)
	for c in coords:
		var v: Vector2i = c
		var atlas := AtlasTexture.new()
		atlas.atlas = BOSS_SHEET
		atlas.region = Rect2(v.x * FRAME_SIZE.x, v.y * FRAME_SIZE.y, FRAME_SIZE.x, FRAME_SIZE.y)
		sf.add_frame(anim_name, atlas)


func _play_anim(anim_name: StringName) -> void:
	if _spr == null or _spr.sprite_frames == null:
		return
	if _spr.animation != anim_name:
		_spr.play(anim_name)
	_spr.flip_h = _facing_left


## Plays the multi-stage transformation from royal attire + scepter to sword battle form.
func play_transform_sequence() -> void:
	_state = State.TRANSFORMING
	ai_active = false
	_transform_ring = 0.05

	var tw := create_tween()
	tw.tween_property(self, "_transform_ring", 1.0, 1.55)

	_spr.play(&"transform")
	_spr.frame = 0
	await get_tree().create_timer(0.45).timeout
	if not is_inside_tree():
		return
	_spr.frame = 1
	GameSettings.play_sfx("res://assets/audio/sfx/awakening_charge.ogg", 0.0)
	Mob.float_text(get_parent(), global_position + Vector2(0.0, -110.0), "SHEDDING ROYAL ROBES...", Color(1.0, 0.85, 0.3), 18)
	await get_tree().create_timer(0.45).timeout
	if not is_inside_tree():
		return
	_spr.frame = 2
	await get_tree().create_timer(0.42).timeout
	if not is_inside_tree():
		return
	_spr.frame = 3

	_spr.modulate = Color(2.1, 1.7, 0.9)
	var flash_tw := create_tween()
	flash_tw.tween_property(_spr, "modulate", Color.WHITE, 0.45)
	GameSettings.play_sfx("res://assets/audio/sfx/awakening_reveal.wav", 0.0)
	Mob.float_text(get_parent(), global_position + Vector2(0.0, -125.0), "KING ALDRIC — BATTLE FORM!", Color(1.0, 0.35, 0.25), 24)
	_transform_ring = 0.0
	await get_tree().create_timer(0.55).timeout
	if not is_inside_tree():
		return

	_create_boss_hud()
	_play_anim(&"battle_idle")
	_state = State.CHASE
	_cd = 1.0
	ai_active = true
	transformation_finished.emit()


func _create_boss_hud() -> void:
	if _hud_layer != null:
		return
	_hud_layer = CanvasLayer.new()
	_hud_layer.layer = 18
	add_child(_hud_layer)

	var panel := Panel.new()
	panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	panel.position = Vector2(-240.0, 16.0)
	panel.custom_minimum_size = Vector2(480.0, 56.0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.05, 0.08, 0.86)
	sb.border_color = Color(0.92, 0.72, 0.22, 0.95)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", sb)
	_hud_layer.add_child(panel)

	var title := Label.new()
	title.text = "KING ALDRIC  —  SOVEREIGN OF THE CROWN"
	title.position = Vector2(14.0, 5.0)
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.45))
	panel.add_child(title)

	_hp_label = Label.new()
	_hp_label.position = Vector2(360.0, 5.0)
	_hp_label.size = Vector2(106.0, 20.0)
	_hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hp_label.add_theme_font_size_override("font_size", 13)
	_hp_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.82))
	panel.add_child(_hp_label)

	var bg := ColorRect.new()
	bg.color = Color(0.18, 0.06, 0.08, 0.95)
	bg.position = Vector2(14.0, 30.0)
	bg.size = Vector2(452.0, 16.0)
	panel.add_child(bg)

	_hp_fill = ColorRect.new()
	_hp_fill.color = Color(0.86, 0.16, 0.20, 1.0)
	_hp_fill.position = Vector2(14.0, 30.0)
	_hp_fill.size = Vector2(452.0, 16.0)
	panel.add_child(_hp_fill)

	_skill_banner = Label.new()
	_skill_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_skill_banner.position = Vector2(-240.0, 76.0)
	_skill_banner.size = Vector2(480.0, 28.0)
	_skill_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_skill_banner.add_theme_font_size_override("font_size", 15)
	_skill_banner.add_theme_color_override("font_color", Color(1.0, 0.35, 0.55))
	_skill_banner.add_theme_color_override("font_outline_color", Color.BLACK)
	_skill_banner.add_theme_constant_override("outline_size", 5)
	_skill_banner.text = ""
	_hud_layer.add_child(_skill_banner)

	_sync_boss_hud()


func _sync_boss_hud() -> void:
	if _hp_fill == null or _hp_label == null:
		return
	var ratio := clampf(float(hp) / maxf(float(max_hp), 1.0), 0.0, 1.0)
	_hp_fill.size.x = 452.0 * ratio
	_hp_label.text = "%d / %d" % [hp, max_hp]


func _set_callout(text: String, col: Color = Color(1.0, 0.35, 0.55)) -> void:
	if _skill_banner == null:
		return
	_skill_banner.text = text
	_skill_banner.add_theme_color_override("font_color", col)


func _physics_process(delta: float) -> void:
	_t += delta
	if _ult_flash > 0.0:
		_ult_flash = maxf(0.0, _ult_flash - delta * 2.5)

	if _combat == null or not is_instance_valid(_combat):
		_combat = get_tree().get_first_node_in_group("knight_combat")

	if _state == State.DEAD or _state == State.WAIT_CUTSCENE or _state == State.TRANSFORMING or not ai_active:
		velocity = Vector2.ZERO
		queue_redraw()
		return

	if _cd > 0.0:
		_cd = maxf(0.0, _cd - delta)
	if _unblockable_cd > 0.0:
		_unblockable_cd = maxf(0.0, _unblockable_cd - delta)
	if _ultimate_cd > 0.0:
		_ultimate_cd = maxf(0.0, _ultimate_cd - delta)

	if _stun_t > 0.0:
		_stun_t = maxf(0.0, _stun_t - delta)
		velocity = _knock
		_knock = _knock.move_toward(Vector2.ZERO, 900.0 * delta)
		move_and_slide()
		_play_anim(&"battle_idle")
		queue_redraw()
		return

	if _knock.length_squared() > 9.0:
		_knock = _knock.move_toward(Vector2.ZERO, 950.0 * delta)

	var player: Node2D = null
	if _combat != null and is_instance_valid(_combat):
		var alive_val: Variant = _combat.call("is_alive")
		if bool(alive_val):
			player = _combat.get_parent() as Node2D

	if player == null:
		velocity = Vector2.ZERO
		_play_anim(&"battle_idle")
		_set_callout("")
		queue_redraw()
		return

	var to_player := player.global_position - global_position
	var dist := to_player.length()
	var enraged := hp <= int(max_hp * 0.5)
	var speed_mult := 1.22 if enraged else 1.0

	match _state:
		State.IDLE, State.CHASE:
			if absf(to_player.x) > 6.0:
				_facing_left = to_player.x < 0.0

			# Priority 1: Ultimate (cannot be blocked or dodged)
			if _ultimate_cd <= 0.0 and (not _used_first_ult or hp <= int(max_hp * 0.8)):
				_start_ultimate(player)
			# Priority 2: Unblockable Skill (Royal Judgment)
			elif _unblockable_cd <= 0.0 and dist <= 340.0:
				_start_unblockable(player)
			# Priority 3: Sovereign Charge if mid-range
			elif _cd <= 0.0 and dist > 135.0 and dist <= 360.0 and randf() < 0.45:
				_start_charge(to_player)
			# Priority 4: Royal Cleave at melee range
			elif _cd <= 0.0 and dist <= 92.0:
				_start_cleave()
			elif dist > 72.0:
				velocity = to_player.normalized() * (move_speed * speed_mult) + _knock * 0.35
				move_and_slide()
				_play_anim(&"battle_walk")
			else:
				velocity = _knock * 0.35
				move_and_slide()
				_play_anim(&"battle_idle")

		State.WINDUP_CLEAVE:
			velocity = Vector2.ZERO
			_state_t -= delta
			if _state_t <= 0.0:
				_execute_cleave(player)

		State.WINDUP_CHARGE:
			velocity = Vector2.ZERO
			_state_t -= delta
			if _state_t <= 0.0:
				_state = State.CHARGING
				_state_t = 0.34
				_play_anim(&"battle_attack")
				GameSettings.play_sfx("res://assets/audio/sfx/sword_swing_heavy.wav", 0.0)

		State.CHARGING:
			velocity = _charge_dir * 420.0
			move_and_slide()
			_state_t -= delta
			if dist <= 78.0:
				_combat.call("receive_hit", charge_damage, global_position, self)
				_finish_skill(1.15)
			elif _state_t <= 0.0:
				_finish_skill(1.0)

		State.WINDUP_UNBLOCKABLE:
			velocity = Vector2.ZERO
			# Gently tracks target up until the final lock
			if _state_t > 0.32:
				_judgment_pos = player.global_position
			_state_t -= delta
			if _state_t <= 0.0:
				_execute_unblockable(player)

		State.WINDUP_ULTIMATE:
			velocity = Vector2.ZERO
			_state_t -= delta
			if _state_t <= 0.0:
				_execute_ultimate(player)

		State.RECOVER:
			velocity = Vector2.ZERO
			_play_anim(&"battle_idle")
			_state_t -= delta
			if _state_t <= 0.0:
				_set_callout("")
				_state = State.CHASE

	queue_redraw()


func _start_cleave() -> void:
	_state = State.WINDUP_CLEAVE
	_state_t = 0.52
	_play_anim(&"battle_attack")
	_set_callout("Royal Cleave", Color(1.0, 0.8, 0.35))


func _execute_cleave(player: Node2D) -> void:
	GameSettings.play_sfx("res://assets/audio/sfx/sword_swing_heavy.wav", 0.0)
	if global_position.distance_to(player.global_position) <= 108.0:
		_combat.call("receive_hit", cleave_damage, global_position, self)
	_finish_skill(1.15)


func _start_charge(to_player: Vector2) -> void:
	_charge_dir = to_player.normalized() if to_player.length() > 1.0 else Vector2.DOWN
	if absf(_charge_dir.x) > 0.1:
		_facing_left = _charge_dir.x < 0.0
	_state = State.WINDUP_CHARGE
	_state_t = 0.62
	_play_anim(&"battle_idle")
	_set_callout("Sovereign Charge!", Color(1.0, 0.68, 0.25))


func _start_unblockable(player: Node2D) -> void:
	_state = State.WINDUP_UNBLOCKABLE
	_state_t = 0.95
	_judgment_pos = player.global_position
	_play_anim(&"battle_attack")
	_set_callout("ROYAL JUDGMENT — CANNOT BE BLOCKED OR DODGED!", Color(1.0, 0.28, 0.55))
	Mob.float_text(get_parent(), global_position + Vector2(0.0, -110.0), "ROYAL JUDGMENT!", Color(1.0, 0.3, 0.6), 22)


func _execute_unblockable(player: Node2D) -> void:
	GameSettings.play_sfx("res://assets/audio/sfx/heavy_impact.wav", 0.0)
	var d := _judgment_pos.distance_to(player.global_position)
	if d <= 185.0:
		_combat.call("receive_unblockable_hit", unblockable_damage, _judgment_pos, self, "UNBLOCKABLE!", true)
	_unblockable_cd = 6.2
	_finish_skill(1.25)


func _start_ultimate(player: Node2D) -> void:
	_used_first_ult = true
	_state = State.WINDUP_ULTIMATE
	_state_t = 1.4
	_judgment_pos = player.global_position
	_play_anim(&"transform")
	_spr.frame = 2
	_set_callout("ULTIMATE: ABSOLUTE DOMINION — UNBLOCKABLE & UNDODGEABLE!", Color(1.0, 0.18, 0.32))
	Mob.float_text(get_parent(), global_position + Vector2(0.0, -120.0), "ABSOLUTE DOMINION!!", Color(1.0, 0.2, 0.35), 24)
	GameSettings.play_sfx("res://assets/audio/sfx/awakening_warning.wav", 0.0)


func _execute_ultimate(_player: Node2D) -> void:
	_ult_flash = 1.0
	GameSettings.play_sfx("res://assets/audio/sfx/heavy_impact.wav", 0.0)
	_combat.call("receive_unblockable_hit", ultimate_damage, global_position, self, "UNDODGEABLE ULTIMATE!", true)
	_ultimate_cd = 11.5
	_cd = maxf(_cd, 1.8)
	_state = State.RECOVER
	_state_t = 0.75
	_play_anim(&"battle_idle")


func _finish_skill(recover_t: float) -> void:
	_cd = recover_t
	_state = State.RECOVER
	_state_t = 0.42
	_play_anim(&"battle_idle")


func stun(seconds: float) -> void:
	if _state == State.DEAD or _state == State.WAIT_CUTSCENE or _state == State.TRANSFORMING:
		return
	# Ultimate cannot be interrupted or dodged once started.
	if _state == State.WINDUP_ULTIMATE:
		Mob.float_text(get_parent(), global_position + Vector2(0.0, -100.0), "UNSTOPPABLE!", Color(1.0, 0.35, 0.4), 18)
		return
	_stun_t = maxf(_stun_t, seconds * 0.55)
	_state = State.RECOVER
	_state_t = 0.3
	_cd = maxf(_cd, 0.5)


func is_winding_up() -> bool:
	return _state == State.WINDUP_CLEAVE or _state == State.WINDUP_CHARGE or _state == State.WINDUP_UNBLOCKABLE


func hit_radius() -> float:
	return 26.0


func register_skill(skill: String) -> float:
	var n: int = int(_skills_seen.get(skill, 0)) + 1
	_skills_seen[skill] = n
	return 1.0 - ADAPT_RESIST if n > ADAPT_AFTER else 1.0


func skill_resistance(skill: String) -> float:
	return ADAPT_RESIST if int(_skills_seen.get(skill, 0)) > ADAPT_AFTER else 0.0


func take_damage(amount: int, from_pos: Vector2, knockback: float = 130.0, stun_time: float = 0.0) -> void:
	if _state == State.DEAD or _state == State.WAIT_CUTSCENE or _state == State.TRANSFORMING or amount <= 0:
		return
	var dmg := maxi(1, amount - defense)
	hp = maxi(0, hp - dmg)
	_sync_boss_hud()
	var dir := (global_position - from_pos).normalized()
	_knock = dir * knockback * 0.35
	Mob.float_text(get_parent(), global_position + Vector2(0.0, -96.0), "-%d" % dmg, Color(1.0, 0.9, 0.35), 24)
	if stun_time > 0.0:
		stun(stun_time)

	_spr.modulate = Color(2.0, 0.7, 0.7)
	var tw := create_tween()
	tw.tween_property(_spr, "modulate", Color.WHITE, 0.18)

	if hp <= 0:
		_die()


func _die() -> void:
	_state = State.DEAD
	ai_active = false
	remove_from_group("mobs")
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 0)
	_set_callout("")
	if _hud_layer != null:
		_hud_layer.queue_free()
		_hud_layer = null

	if _combat != null and is_instance_valid(_combat) and _combat.has_method("add_exp"):
		_combat.call("add_exp", exp_reward)
	SaveManager.add_gold(gold_reward)

	var holder := get_parent()
	for i in 3:
		LootDrop.spawn(holder, global_position, "health_potion")
	for i in 3:
		LootDrop.spawn(holder, global_position, "iron_scrap")
	last_loot = {"health_potion": 3, "iron_scrap": 3}

	died.emit(self)

	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 1.0)
	tw.tween_callback(queue_free)


func inspect_info() -> Dictionary:
	return {
		"name": mob_name,
		"classification": classification,
		"level": mob_level,
		"threat": threat,
		"hp": hp,
		"max_hp": max_hp,
		"attack": cleave_damage,
		"defense": defense,
		"speed": int(move_speed),
		"exp": exp_reward,
		"gold": gold_reward,
		"notes": "Royal Judgment and Ultimate Absolute Dominion cannot be blocked or dodged.",
		"resistance": RESIST_LABEL,
	}


func _draw() -> void:
	if _state == State.DEAD:
		return
	# Shadow
	var shadow := PackedVector2Array()
	for i in 18:
		var a := TAU * float(i) / 18.0
		shadow.append(Vector2(cos(a) * 32.0, sin(a) * 10.0 + 4.0))
	draw_colored_polygon(shadow, Color(0.0, 0.0, 0.0, 0.38))

	# Transform aura rings
	if _state == State.TRANSFORMING and _transform_ring > 0.0:
		var r := 35.0 + _transform_ring * 145.0
		var a := 1.0 - _transform_ring * 0.65
		draw_arc(Vector2(0.0, -34.0), r, 0.0, TAU, 36, Color(1.0, 0.82, 0.25, a), 4.0)
		draw_circle(Vector2(0.0, -34.0), r * 0.45, Color(0.95, 0.25, 0.2, a * 0.25))

	# Cleave telegraph
	if _state == State.WINDUP_CLEAVE:
		var p := clampf(1.0 - _state_t / 0.52, 0.0, 1.0)
		draw_arc(Vector2.ZERO, 96.0, 0.0, TAU, 32, Color(1.0, 0.35, 0.25, 0.35 + p * 0.4), 3.0)
		draw_string(ThemeDB.fallback_font, Vector2(-6.0, -118.0), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color(1.0, 0.3, 0.2))

	# Charge path indicator
	if _state == State.WINDUP_CHARGE:
		var p := clampf(1.0 - _state_t / 0.62, 0.0, 1.0)
		draw_line(Vector2.ZERO, _charge_dir * 260.0, Color(1.0, 0.65, 0.2, 0.45 + p * 0.45), 14.0)

	# Unblockable skill rune sigil at target
	if _state == State.WINDUP_UNBLOCKABLE:
		var local_target := to_local(_judgment_pos)
		var p := clampf(1.0 - _state_t / 0.95, 0.0, 1.0)
		draw_circle(local_target, 165.0 * p, Color(1.0, 0.16, 0.48, 0.20))
		draw_arc(local_target, 165.0, 0.0, TAU, 36, Color(1.0, 0.28, 0.6, 0.85), 3.0)
		draw_arc(Vector2(0.0, -36.0), 46.0 + 18.0 * p, 0.0, TAU, 28, Color(1.0, 0.28, 0.6, 0.8), 3.0)

	# Ultimate Absolute Dominion full-arena sovereign glyph + beams
	if _state == State.WINDUP_ULTIMATE:
		var p := clampf(1.0 - _state_t / 1.4, 0.0, 1.0)
		var pulse := 0.5 + 0.5 * sin(_t * 14.0)
		draw_circle(Vector2.ZERO, 88.0 + 480.0 * p, Color(0.95, 0.15, 0.25, 0.12 + 0.10 * pulse))
		draw_arc(Vector2.ZERO, 88.0 + 480.0 * p, 0.0, TAU, 48, Color(1.0, 0.82, 0.22, 0.85), 4.0)
		var local_target := to_local(_judgment_pos)
		draw_circle(local_target, 76.0, Color(1.0, 0.18, 0.35, 0.28))
		draw_arc(local_target, 76.0, 0.0, TAU, 32, Color(1.0, 0.88, 0.3, 0.95), 3.5)

	if _ult_flash > 0.0:
		draw_circle(Vector2.ZERO, 520.0 * (1.2 - _ult_flash), Color(1.0, 0.45, 0.25, _ult_flash * 0.42))
