extends CharacterBody2D
## Abyssal Death Knight — Dungeon Boss summoned at the ritual circle
## once all dungeon goblins and orcs are defeated.

signal died(boss: Node)

const BOSS_SHEET: Texture2D = preload("res://enemies/boss/death_knight_sheet.png")
const CELL_W := 176
const CELL_H := 176
const SPRITE_SCALE := 0.62

enum Skill { NONE, SOUL_CLEAVE, ABYSSAL_CHARGE, FLAME_NOVA }
enum Phase { IDLE, CHASE, WINDUP, EXECUTE, RECOVER, SUMMONING }

@export var mob_name: String = "Abyssal Death Knight"
@export var classification: String = "Undead Knight  //  Dungeon Boss"
@export var mob_level: int = 10
@export var threat: String = "Extreme"

@export var max_health: int = 320
@export var move_speed: float = 82.0
@export var attack_damage: int = 26
@export var defense: int = 6
@export var aggro_range: float = 480.0
@export var exp_reward: int = 300

@export var drops: Array = [
	{"item": "iron_scrap", "chance": 1.0, "min": 3, "max": 5},
	{"item": "health_potion", "chance": 1.0, "min": 2, "max": 3},
	{"item": "dream_shard", "chance": 1.0, "min": 2, "max": 3},
]

const CLEAVE_RANGE := 94.0
const CLEAVE_RADIUS := 102.0
const CLEAVE_HALF_ANGLE := deg_to_rad(75.0)
const CLEAVE_CD := 1.6

const CHARGE_MIN_RANGE := 105.0
const CHARGE_MAX_RANGE := 290.0
const CHARGE_SPEED := 460.0
const CHARGE_DURATION := 0.40
const CHARGE_CD := 5.5

const NOVA_RANGE := 160.0
const NOVA_RADIUS := 145.0
const NOVA_CD := 8.0

const ADAPT_AFTER := 3
const ADAPT_RESIST := 0.3
const RESIST_LABEL := "Braces after 3 uses of the same skill"

var current_health: int = 320
var hp: int = 320
var max_hp: int = 320

var is_dead: bool = false
var facing: String = "down"

var _sprite: AnimatedSprite2D
var _phase: Phase = Phase.IDLE
var _skill: Skill = Skill.NONE
var _phase_t: float = 0.0
var _phase_dur: float = 0.0
var _skill_dir: Vector2 = Vector2.DOWN
var _charge_hit_done: bool = false
var _afterimage_acc: float = 0.0

var _cd := {
	"cleave": 0.4,
	"charge": 2.5,
	"nova": 4.5,
}
var _stun_t: float = 0.0
var _knock: Vector2 = Vector2.ZERO
var _flash: float = 0.0
var _t: float = 0.0
var _skills_seen: Dictionary = {}

# Top-center boss HP bar
var _boss_hud: CanvasLayer
var _boss_bar: ProgressBar
var _boss_hp_label: Label


func _ready() -> void:
	max_hp = max_health
	current_health = max_health
	hp = current_health

	add_to_group("mobs")
	add_to_group("dungeon_boss")
	collision_layer = 3
	collision_mask = 1
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING

	if get_node_or_null("CollisionShape2D") == null:
		var col := CollisionShape2D.new()
		col.name = "CollisionShape2D"
		var cap := CapsuleShape2D.new()
		cap.radius = 18.0
		cap.height = 42.0
		col.shape = cap
		col.position = Vector2(0.0, 12.0)
		add_child(col)

	_build_sprite()
	_build_boss_hud()
	_play_anim("idle")
	queue_redraw()


func _build_sprite() -> void:
	_sprite = get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if _sprite == null:
		_sprite = AnimatedSprite2D.new()
		_sprite.name = "AnimatedSprite2D"
		add_child(_sprite)

	var sf := SpriteFrames.new()
	var rows := {
		"idle": [0, 6.0, true],
		"walk_down": [1, 7.5, true],
		"walk_left": [2, 7.5, true],
		"walk_right": [3, 7.5, true],
		"walk_up": [4, 7.5, true],
		"attack": [5, 8.5, false],
	}
	for anim_name in rows.keys():
		var cfg: Array = rows[anim_name]
		var row: int = int(cfg[0])
		var spd: float = float(cfg[1])
		var loop_flag: bool = bool(cfg[2])
		sf.add_animation(anim_name)
		sf.set_animation_speed(anim_name, spd)
		sf.set_animation_loop(anim_name, loop_flag)
		for col_idx in 4:
			var at := AtlasTexture.new()
			at.atlas = BOSS_SHEET
			at.region = Rect2(col_idx * CELL_W, row * CELL_H, CELL_W, CELL_H)
			sf.add_frame(anim_name, at)

	_sprite.sprite_frames = sf
	_sprite.scale = Vector2.ONE * SPRITE_SCALE
	_sprite.position = Vector2(0.0, -20.0)
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	if not _sprite.animation_finished.is_connected(_on_anim_finished):
		_sprite.animation_finished.connect(_on_anim_finished)


func _build_boss_hud() -> void:
	_boss_hud = CanvasLayer.new()
	_boss_hud.layer = 22
	add_child(_boss_hud)

	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.05, 0.1, 0.85)
	sb.border_color = Color(0.2, 0.78, 1.0, 0.95)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_hud.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)

	var title := Label.new()
	title.text = "BOSS  //  ABYSSAL DEATH KNIGHT  (Lv %d)" % mob_level
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", Color(0.55, 0.9, 1.0))
	title.add_theme_color_override("font_outline_color", Color.BLACK)
	title.add_theme_constant_override("outline_size", 5)
	box.add_child(title)

	_boss_bar = ProgressBar.new()
	_boss_bar.custom_minimum_size = Vector2(360.0, 16.0)
	_boss_bar.show_percentage = false
	_boss_bar.max_value = max_health
	_boss_bar.value = current_health
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.08, 0.08, 0.12, 0.95)
	bg.set_corner_radius_all(4)
	var fg := StyleBoxFlat.new()
	fg.bg_color = Color(0.18, 0.65, 0.98)
	fg.set_corner_radius_all(4)
	_boss_bar.add_theme_stylebox_override("background", bg)
	_boss_bar.add_theme_stylebox_override("fill", fg)
	box.add_child(_boss_bar)

	_boss_hp_label = Label.new()
	_boss_hp_label.text = "%d / %d" % [current_health, max_health]
	_boss_hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_hp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_boss_hp_label.add_theme_font_size_override("font_size", 11)
	_boss_hp_label.add_theme_color_override("font_color", Color.WHITE)
	_boss_hp_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_boss_hp_label.add_theme_constant_override("outline_size", 4)
	_boss_bar.add_child(_boss_hp_label)
	_boss_hp_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.offset_top = 18.0


func _refresh_boss_hud() -> void:
	if is_instance_valid(_boss_bar):
		_boss_bar.max_value = max_health
		_boss_bar.value = current_health
	if is_instance_valid(_boss_hp_label):
		_boss_hp_label.text = "%d / %d" % [current_health, max_health]


func play_summon_intro() -> void:
	_phase = Phase.SUMMONING
	_phase_t = 0.0
	_phase_dur = 0.85
	# The thing that rises out of the ritual circle is not an orc.
	SystemInterface.play_sfx(self, "abyssal_roar", 0.0, 1.0)
	modulate = Color(0.4, 0.9, 1.0, 0.0)
	scale = Vector2(0.55, 0.55)
	var t := create_tween()
	t.tween_property(self, "modulate", Color.WHITE, 0.65)
	t.parallel().tween_property(self, "scale", Vector2.ONE, 0.65).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _physics_process(delta: float) -> void:
	_t += delta
	_flash = maxf(0.0, _flash - delta * 5.0)
	for k in _cd.keys():
		_cd[k] = maxf(0.0, float(_cd[k]) - delta)

	if is_dead:
		velocity = Vector2.ZERO
		return

	_knock = _knock.move_toward(Vector2.ZERO, 700.0 * delta)

	if _phase == Phase.SUMMONING:
		_phase_t += delta
		if _phase_t >= _phase_dur:
			_phase = Phase.CHASE
		_update_visuals()
		return

	if _stun_t > 0.0:
		_stun_t = maxf(0.0, _stun_t - delta)
		velocity = _knock
		move_and_slide()
		_play_anim("idle")
		_update_visuals()
		return

	var player := _find_player()
	var combat := get_tree().get_first_node_in_group("knight_combat")
	var player_alive: bool = player != null and (combat == null or not combat.has_method("is_alive") or bool(combat.call("is_alive")))

	if not player_alive:
		_phase = Phase.IDLE
		_skill = Skill.NONE
		velocity = _knock
		move_and_slide()
		_play_anim("idle")
		_update_visuals()
		return

	var to := player.global_position - global_position
	var dist := to.length()
	var dir := to.normalized() if dist > 0.001 else Vector2.DOWN

	match _phase:
		Phase.IDLE:
			velocity = _knock
			_play_anim("idle")
			if dist <= aggro_range:
				_phase = Phase.CHASE
		Phase.CHASE:
			if dist > aggro_range * 1.6:
				_phase = Phase.IDLE
				velocity = _knock
			else:
				_update_facing(dir)
				if _try_pick_skill(dist, dir):
					velocity = Vector2.ZERO
				elif dist > CLEAVE_RANGE * 0.78:
					velocity = dir * move_speed + _knock
					_play_anim("walk_" + facing)
				else:
					velocity = _knock
					_play_anim("idle")
			move_and_slide()
		Phase.WINDUP:
			_phase_t += delta
			velocity = _knock
			move_and_slide()
			if _phase_t >= _phase_dur:
				_begin_skill_execute(player)
		Phase.EXECUTE:
			_phase_t += delta
			if _skill == Skill.ABYSSAL_CHARGE:
				velocity = _skill_dir * CHARGE_SPEED
				move_and_slide()
				_spawn_afterimage(delta)
				if not _charge_hit_done and global_position.distance_to(player.global_position) <= 58.0:
					_charge_hit_done = true
					_hit_player(player, int(round(attack_damage * 0.85)))
			else:
				velocity = _knock
				move_and_slide()
			if _phase_t >= _phase_dur:
				_finish_skill_execute()
		Phase.RECOVER:
			_phase_t += delta
			velocity = _knock
			move_and_slide()
			_play_anim("idle")
			if _phase_t >= _phase_dur:
				_phase = Phase.CHASE

	_update_visuals()


func _find_player() -> CharacterBody2D:
	var p := get_tree().get_first_node_in_group("player") as CharacterBody2D
	if p != null and is_instance_valid(p):
		return p
	return null


func _try_pick_skill(dist: float, dir: Vector2) -> bool:
	# Skill 3: Blue Flame Nova when close and off cooldown
	if float(_cd["nova"]) <= 0.0 and dist <= NOVA_RANGE:
		_start_windup(Skill.FLAME_NOVA, 0.95, dir)
		return true
	# Skill 2: Abyssal Charge when player is at medium range
	if float(_cd["charge"]) <= 0.0 and dist >= CHARGE_MIN_RANGE and dist <= CHARGE_MAX_RANGE:
		_start_windup(Skill.ABYSSAL_CHARGE, 0.65, dir)
		return true
	# Skill 1: Soul Cleave in melee
	if float(_cd["cleave"]) <= 0.0 and dist <= CLEAVE_RANGE:
		_start_windup(Skill.SOUL_CLEAVE, 0.55, dir)
		return true
	return false


func _start_windup(skill: Skill, duration: float, dir: Vector2) -> void:
	_phase = Phase.WINDUP
	_skill = skill
	_phase_t = 0.0
	_phase_dur = duration
	_skill_dir = dir
	_charge_hit_done = false
	_update_facing(dir)
	# One heavy telegraph for every boss skill, so the wind-up is always audible.
	SystemInterface.play_sfx(self, "abyssal_attack", 0.0, 0.92)
	if skill == Skill.SOUL_CLEAVE or skill == Skill.FLAME_NOVA:
		_sprite.play("attack")
		_sprite.frame = 1
		_sprite.pause()
	else:
		_play_anim("walk_" + facing)


func _begin_skill_execute(player: CharacterBody2D) -> void:
	_phase = Phase.EXECUTE
	_phase_t = 0.0

	match _skill:
		Skill.SOUL_CLEAVE:
			_cd["cleave"] = CLEAVE_CD
			_phase_dur = 0.35
			_sprite.play("attack")
			_sprite.frame = 2
			_spawn_arc_fx(_skill_dir, CLEAVE_RADIUS, CLEAVE_HALF_ANGLE, Color(0.25, 0.85, 1.0), 0.30)
			if is_instance_valid(player):
				var to := player.global_position - global_position
				if to.length() <= CLEAVE_RADIUS + 14.0 and (to.length() <= 32.0 or absf(_skill_dir.angle_to(to)) <= CLEAVE_HALF_ANGLE + 0.15):
					_hit_player(player, attack_damage)
		Skill.ABYSSAL_CHARGE:
			_cd["charge"] = CHARGE_CD
			_phase_dur = CHARGE_DURATION
			_afterimage_acc = 0.0
			_play_anim("walk_" + facing)
		Skill.FLAME_NOVA:
			_cd["nova"] = NOVA_CD
			_phase_dur = 0.45
			_sprite.play("attack")
			_sprite.frame = 2
			_spawn_arc_fx(Vector2.RIGHT, NOVA_RADIUS, PI, Color(0.2, 0.8, 1.0), 0.45)
			GameSettings.play_sfx("res://assets/audio/sfx/heavy_impact.wav", 2.0)
			if is_instance_valid(player) and global_position.distance_to(player.global_position) <= NOVA_RADIUS + 12.0:
				_hit_player(player, int(round(attack_damage * 1.15)))


func _finish_skill_execute() -> void:
	if _skill == Skill.ABYSSAL_CHARGE:
		_sprite.play("attack")
		_sprite.frame = 2
	_skill = Skill.NONE
	_phase = Phase.RECOVER
	_phase_t = 0.0
	_phase_dur = 0.35


func _on_anim_finished() -> void:
	if is_dead:
		queue_free()


func _hit_player(player: CharacterBody2D, dmg: int) -> void:
	var combat := get_tree().get_first_node_in_group("knight_combat")
	if combat != null and combat.has_method("receive_hit"):
		combat.receive_hit(dmg, global_position, self)
	elif player.has_method("take_damage"):
		player.take_damage(dmg)


func _spawn_afterimage(delta: float) -> void:
	_afterimage_acc += delta
	if _afterimage_acc < 0.055:
		return
	_afterimage_acc = 0.0
	var ghost := Sprite2D.new()
	ghost.texture = _sprite.sprite_frames.get_frame_texture(_sprite.animation, _sprite.frame)
	ghost.scale = _sprite.scale
	ghost.global_position = _sprite.global_position
	ghost.modulate = Color(0.25, 0.8, 1.0, 0.55)
	get_parent().add_child(ghost)
	var t := ghost.create_tween()
	t.tween_property(ghost, "modulate:a", 0.0, 0.28)
	t.tween_callback(ghost.queue_free)


func _spawn_arc_fx(dir: Vector2, reach: float, half: float, color: Color, duration: float) -> void:
	var fx := KnightCombat.ArcFx.new()
	fx.angle = dir.angle()
	fx.half = half
	fx.reach = reach
	fx.color = color
	add_child(fx)
	var t := fx.create_tween()
	t.tween_property(fx, "p", 1.0, duration)
	t.tween_callback(fx.queue_free)


func _update_facing(dir: Vector2) -> void:
	if absf(dir.x) > absf(dir.y):
		facing = "right" if dir.x > 0.0 else "left"
	else:
		facing = "down" if dir.y > 0.0 else "up"


func _play_anim(anim_name: String) -> void:
	if _sprite == null or _sprite.sprite_frames == null:
		return
	if not _sprite.sprite_frames.has_animation(anim_name):
		return
	if _sprite.animation != StringName(anim_name) or not _sprite.is_playing():
		_sprite.play(anim_name)


func _update_visuals() -> void:
	if is_instance_valid(_sprite):
		var tint := Color.WHITE
		if _phase == Phase.WINDUP:
			var pulse := 0.5 + 0.5 * sin(_t * 20.0)
			tint = Color.WHITE.lerp(Color(0.5, 0.9, 1.0), 0.35 + 0.25 * pulse)
		if _flash > 0.0:
			tint = tint.lerp(Color(2.0, 2.0, 2.0), _flash)
		_sprite.modulate = tint
	queue_redraw()


func _draw() -> void:
	if is_dead:
		return

	# Ground shadow
	var shadow := PackedVector2Array()
	for i in 18:
		var a := TAU * float(i) / 18.0
		shadow.append(Vector2(cos(a) * 26.0, 30.0 + sin(a) * 8.0))
	draw_colored_polygon(shadow, Color(0.0, 0.0, 0.0, 0.4))

	# Telegraph ground indicators during windup
	if _phase == Phase.WINDUP:
		var prog := clampf(_phase_t / maxf(_phase_dur, 0.01), 0.0, 1.0)
		match _skill:
			Skill.SOUL_CLEAVE:
				var a0 := _skill_dir.angle() - CLEAVE_HALF_ANGLE
				var a1 := _skill_dir.angle() + CLEAVE_HALF_ANGLE
				var pts := PackedVector2Array([Vector2.ZERO])
				for i in 17:
					var a := a0 + (a1 - a0) * float(i) / 16.0
					pts.append(Vector2.from_angle(a) * CLEAVE_RADIUS)
				draw_colored_polygon(pts, Color(0.2, 0.78, 1.0, 0.14 + 0.2 * prog))
				draw_arc(Vector2.ZERO, CLEAVE_RADIUS, a0, a1, 20, Color(1.0, 0.35, 0.35, 0.85), 3.0)
			Skill.ABYSSAL_CHARGE:
				var end_pt := _skill_dir * (CHARGE_SPEED * CHARGE_DURATION)
				draw_line(Vector2.ZERO, end_pt, Color(0.2, 0.8, 1.0, 0.35 + 0.3 * prog), 36.0)
				draw_line(Vector2.ZERO, end_pt, Color(1.0, 0.3, 0.3, 0.9), 3.0)
			Skill.FLAME_NOVA:
				draw_circle(Vector2.ZERO, NOVA_RADIUS * prog, Color(0.18, 0.75, 1.0, 0.18))
				draw_arc(Vector2.ZERO, NOVA_RADIUS, 0.0, TAU, 48, Color(1.0, 0.3, 0.3, 0.85), 3.5)

		draw_string(ThemeDB.fallback_font, Vector2(-8.0, -78.0), "!",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color(0.35, 0.9, 1.0))

	# Stun stars
	if _stun_t > 0.0:
		for i in 3:
			var a := _t * 6.0 + TAU * float(i) / 3.0
			draw_circle(Vector2(cos(a) * 18.0, -72.0 + sin(a) * 4.0), 3.2, Color(1.0, 0.9, 0.3))

	# Overhead boss health bar
	if max_health > 0 and current_health > 0:
		var w := 68.0
		var bar_y := -66.0
		draw_rect(Rect2(-w * 0.5 - 1.0, bar_y - 1.0, w + 2.0, 8.0), Color(0, 0, 0, 0.85))
		draw_rect(Rect2(-w * 0.5, bar_y, w * clampf(float(current_health) / float(max_health), 0.0, 1.0), 6.0), Color(0.2, 0.72, 1.0))


# ---------------------------------------------------------------------------
# KnightCombat / SystemInterface hooks
# ---------------------------------------------------------------------------

func hit_radius() -> float:
	return 24.0


func is_winding_up() -> bool:
	return _phase == Phase.WINDUP and not is_dead


func stun(seconds: float) -> void:
	if is_dead:
		return
	_stun_t = maxf(_stun_t, seconds)
	if _phase == Phase.WINDUP or _phase == Phase.EXECUTE:
		_phase = Phase.RECOVER
		_phase_t = 0.0
		_phase_dur = 0.35
		_skill = Skill.NONE
	_play_anim("idle")


func register_skill(skill: String) -> void:
	if skill.is_empty() or skill == "risk" or skill == "swing_heavy":
		return
	var count := int(_skills_seen.get(skill, 0)) + 1
	_skills_seen[skill] = count
	if count == ADAPT_AFTER:
		Mob.float_text(get_parent(), global_position + Vector2(0.0, -78.0),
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
		"windup": 0.65,
		"adaptation": RESIST_LABEL,
	}


func receive_hit(amount: int, from_pos: Vector2 = Vector2.ZERO, _attacker: Node = null) -> void:
	take_damage(amount, from_pos)


func take_damage(amount: int, from_pos: Vector2 = Vector2.ZERO, knockback: float = 0.0, stun_time: float = 0.0) -> int:
	if is_dead or _phase == Phase.SUMMONING:
		return 0

	if defense > 0:
		amount = maxi(1, amount - defense)

	current_health = maxi(0, current_health - amount)
	hp = current_health
	_flash = 1.0
	_refresh_boss_hud()

	if knockback > 0.0:
		var away := (global_position - from_pos).normalized()
		if away == Vector2.ZERO:
			away = Vector2.DOWN
		_knock = away * knockback * 0.45  # heavy boss resists knockback

	SystemInterface.play_sfx(self, "abyssal_hurt", -2.0, 0.9)
	Mob.float_text(get_parent(), global_position - Vector2(0, 56), "-%d" % amount, Color(0.45, 0.92, 1.0))

	if current_health <= 0:
		_die()
		return amount

	if stun_time > 0.0:
		stun(stun_time)

	queue_redraw()
	return amount


func _die() -> void:
	if is_dead:
		return
	is_dead = true
	remove_from_group("mobs")
	velocity = Vector2.ZERO
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 0)
	SystemInterface.play_sfx(self, "abyssal_death", 2.0, 1.0)

	died.emit(self)

	var combat := get_tree().get_first_node_in_group("knight_combat")
	if combat != null:
		if combat.has_method("on_mob_died"):
			combat.on_mob_died(self)
		elif combat.has_method("gain_exp"):
			combat.gain_exp(exp_reward)

	for entry in drops:
		var chance: float = float(entry.get("chance", 0.0))
		if randf() > chance:
			continue
		var item_id: String = str(entry.get("item", "iron_scrap"))
		var count: int = randi_range(int(entry.get("min", 1)), int(entry.get("max", 1)))
		for _i in count:
			LootDrop.spawn(get_parent(), global_position, item_id)

	if is_instance_valid(_boss_hud):
		_boss_hud.queue_free()

	var t := create_tween()
	t.tween_property(self, "modulate", Color(0.3, 0.85, 1.0, 0.0), 0.7)
	t.tween_callback(queue_free)
