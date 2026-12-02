class_name Mob
extends CharacterBody2D
## A forest monster (default: a slime). Everything is drawn in code, so the
## scene (scenes/mob.tscn) only holds this script. Select the Mob node in the
## editor and change the exported values to make a new kind of monster.
##
## Behaviour: wander -> notice the prince -> chase -> telegraph ("!" and a red
## glow) -> strike. The telegraph is the tutorial's lesson: you can Guard it,
## dodge it, or interrupt it with Shield Bash.
##
## The node origin is the monster's middle and its feet are FOOT pixels below,
## exactly like the prince and the forest props (so y-sorting works).

signal died(mob: Mob)

const FOOT := 34.0
const CEMETERY_MOB_SHEET: Texture2D = preload("res://assets/cemetery/cemetery_mobs.png")
const MOB_FRAME_SIZE := 256

enum State { IDLE, CHASE, WINDUP, RECOVER }

@export var mob_name: String = "Forest Slime"
@export var max_hp: int = 40
@export var damage: int = 8
@export var move_speed: float = 52.0
@export var aggro_range: float = 220.0
@export var attack_range: float = 40.0
## Seconds between the "!" and the actual hit.
@export var windup_time: float = 0.6
@export var attack_cooldown: float = 1.4
@export var exp_reward: int = 20
## Flat damage reduction applied to every hit (0 = none, so old mobs are unchanged).
@export var defense: int = 0
## Shown by the System's enemy inspection (see inspect_info()).
@export var mob_level: int = 1
@export var classification: String = "Slime Monster"
@export var threat: String = "Low"
## "slime" (default dome), "frog" (Raana), "ghoul" (Hollowmere Cemetery) or
## "knight" (the Playbox's tin knights).
@export var kind: String = "slime"
## Optional voice family (e.g. "ghoulhead"). Empty keeps the kind's default
## sounds; a scene sets this to give one special mob its own throat.
@export var sfx_set: String = ""
@export var body_color: Color = Color(0.45, 0.85, 0.4)
@export_range(0.5, 3.0, 0.05) var body_scale: float = 1.0
## Each entry: {"item": "slime_gel", "chance": 1.0, "min": 1, "max": 2}
## Item ids are listed in loot_drop.gd (ITEMS).
@export var drops: Array = [
	{"item": "slime_gel", "chance": 1.0, "min": 1, "max": 2},
	{"item": "health_potion", "chance": 0.25, "min": 1, "max": 1},
	{"item": "iron_scrap", "chance": 0.12, "min": 1, "max": 1},
]

var hp: int = 0
var _state: State = State.IDLE
var _state_t := 0.0
var _stun := 0.0
var _knock := Vector2.ZERO
var _cd := 0.0
var _wander_dir := Vector2.ZERO
var _wander_t := 0.0
var _t := 0.0
var _flash := 0.0
var _dead := false
var _combat = null   # the KnightCombat node (found through its group)
## Set by the forest tutorial to freeze the monster (inspection windows, ambush).
var ai_paused := false
## Items dropped on death (id -> count). Read by listeners of "died".
var last_loot: Dictionary = {}
var _hop := 0.0
var _spr: AnimatedSprite2D   # Animated sprite for slime and cemetery mobs; null = code-drawn fallback
var _cemetery_sprite_ready := false
var _hurt_t := 0.0
var _leaping := false
## Adaptation: how often the knight has used each skill against this monster.
## After ADAPT_AFTER uses of the same skill it braces and takes less from it, so
## mashing one button stops being the answer (the anime's living world rule).
const ADAPT_AFTER := 3
const ADAPT_RESIST := 0.3
var _skills_seen: Dictionary = {}


## Level scaling: mobs grow with the knight so over-levelling never turns a zone
## into one-hit kills. A mob starts scaling when the knight passes (mob_level - 3)
## and stops at SCALE_CAP steps, so out-levelling a zone still helps, slowly.
## Per step: +20% HP, +14% damage, +1 defense every 2 steps, +10% EXP.
## Tutorial mobs (meta "kind") are never scaled. Called once, lazily, so mobs
## whose stats are set after spawning (cemetery ghouls) are scaled correctly.
const SCALE_CAP := 8
const SCALE_HP := 0.20
const SCALE_DMG := 0.14
const SCALE_EXP := 0.10


static func apply_level_scale(m: Node, combat: Node) -> void:
	if m.has_meta("level_scaled") or m.has_meta("kind"):
		return
	m.set_meta("level_scaled", true)
	var steps := clampi(int(combat.get("level")) - maxi(1, int(m.get("mob_level")) - 3), 0, SCALE_CAP)
	if steps == 0:
		return
	var hp_mult := 1.0 + SCALE_HP * steps
	m.set("max_hp", int(round(int(m.get("max_hp")) * hp_mult)))
	m.set("hp", int(round(int(m.get("hp")) * hp_mult)))
	m.set("damage", int(round(int(m.get("damage")) * (1.0 + SCALE_DMG * steps))))
	m.set("defense", int(m.get("defense")) + steps / 2)
	m.set("exp_reward", int(round(int(m.get("exp_reward")) * (1.0 + SCALE_EXP * steps))))
	m.set("mob_level", int(m.get("mob_level")) + steps)


func _ready() -> void:
	hp = max_hp
	_t = randf() * 10.0
	add_to_group("mobs")
	collision_layer = 3     # layers 1 + 2: solid, like the prince
	collision_mask = 1      # blocked by the prince, ponds and props
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING

	if get_node_or_null("CollisionShape2D") == null:
		var shape_node := CollisionShape2D.new()
		shape_node.name = "CollisionShape2D"
		var box := RectangleShape2D.new()
		box.size = Vector2(24.0, 14.0) * body_scale
		shape_node.shape = box
		shape_node.position = Vector2(0.0, FOOT - 9.0)
		add_child(shape_node)
	if kind == "ghoul" or kind == "demon":
		_create_cemetery_sprite()


func _physics_process(delta: float) -> void:
	if _dead:
		return
	_t += delta
	_cd = maxf(0.0, _cd - delta)
	_flash = maxf(0.0, _flash - delta * 5.0)
	_hurt_t = maxf(0.0, _hurt_t - delta)

	if _combat == null or not is_instance_valid(_combat):
		_combat = get_tree().get_first_node_in_group("knight_combat")
	if _combat != null:
		Mob.apply_level_scale(self, _combat)

	var want := Vector2.ZERO
	if not _leaping:
		_hop = maxf(0.0, _hop - delta * 3.5)
	if _stun > 0.0:
		_stun -= delta
	elif not ai_paused:
		want = _think(delta)

	velocity = want + _knock
	_knock = _knock.move_toward(Vector2.ZERO, 700.0 * delta)
	move_and_slide()
	_update_sprite()
	queue_redraw()


func _think(delta: float) -> Vector2:
	var has_target := false
	var to := Vector2.ZERO
	if _combat != null and _combat.is_alive():
		var target := _combat.get_parent() as Node2D
		if target != null:
			to = target.global_position - global_position
			has_target = true
	var dist := to.length()

	match _state:
		State.IDLE:
			if has_target and dist < aggro_range:
				_state = State.CHASE
				return Vector2.ZERO
			_wander_t -= delta
			if _wander_t <= 0.0:
				_wander_t = randf_range(1.2, 3.0)
				if randf() < 0.6:
					_wander_dir = Vector2.from_angle(randf() * TAU)
				else:
					_wander_dir = Vector2.ZERO
			return _wander_dir * move_speed * 0.35
		State.CHASE:
			if not has_target or dist > aggro_range * 1.8:
				_state = State.IDLE
				return Vector2.ZERO
			if dist <= attack_range and _cd <= 0.0:
				_state = State.WINDUP
				_state_t = 0.0
				return Vector2.ZERO
			if dist > attack_range * 0.8:
				return to.normalized() * move_speed
			return Vector2.ZERO
		State.WINDUP:
			_state_t += delta
			if _state_t >= windup_time:
				# Walk out of range during the telegraph and the strike misses.
				if has_target and dist <= attack_range + 14.0:
					_hop = 1.0
					# Each kind swings with its own weight: hollow tin, dry ghoul, heavy demon.
					var attack_key := "enemy_attack"
					var voice := 1.0
					match kind:
						"knight": voice = 1.14   # hollow metal
						"ghoul":
							voice = 0.94
							attack_key = "ghoul_attack"   # dry rasp, not a generic swing
						"demon": voice = 0.82
					SystemInterface.play_sfx(self, voice_key("attack", attack_key), 0.0, randf_range(0.92, 1.06) * voice)
					_combat.receive_hit(damage, global_position, self)
				_cd = attack_cooldown
				_state = State.RECOVER
				_state_t = 0.35
			return Vector2.ZERO
		State.RECOVER:
			_state_t -= delta
			if _state_t <= 0.0:
				_state = State.CHASE
			return Vector2.ZERO
	return Vector2.ZERO


# ---------------------------------------------------------------------------
# Taking damage
# ---------------------------------------------------------------------------

## Returns the damage actually dealt (after defense).
func take_damage(amount: int, from_pos: Vector2, knockback: float, stun_time: float) -> int:
	if _dead:
		return 0
	if defense > 0:
		amount = maxi(1, amount - defense)
	hp -= amount
	_flash = 1.0
	_hurt_t = 0.3
	var away := (global_position - from_pos).normalized()
	if away == Vector2.ZERO:
		away = Vector2.DOWN
	_knock = away * knockback
	SystemInterface.play_sfx(self, voice_key("hurt", "ghoul_hurt" if kind == "ghoul" else "mob_hurt"), -6.0, randf_range(0.9, 1.1))
	Mob.float_text(get_parent(), global_position + Vector2(0.0, -8.0), str(amount), Color(1.0, 0.9, 0.4))

	if stun_time > 0.0:
		stun(stun_time)
	elif _state == State.IDLE:
		_state = State.CHASE

	if hp <= 0:
		_die()
	return amount


## A jump to `dest` (used by the ambush). Awaitable.
func leap_to(dest: Vector2, seconds: float) -> void:
	var start := global_position
	_leaping = true
	var t := create_tween()
	t.tween_method(func(p: float) -> void:
		global_position = start.lerp(dest, p)
		_hop = 1.0 - p, 0.0, 1.0, seconds)
	await t.finished
	_hop = 0.0
	_leaping = false


## Everything the enemy inspection window shows. Read straight from the real
## properties, so the window can never disagree with the fight.
func inspect_info() -> Dictionary:
	return {
		"name": mob_name, "classification": classification, "level": mob_level,
		"threat": threat, "hp": hp, "max_hp": max_hp, "attack": damage,
		"defense": defense, "exp_reward": exp_reward, "windup": windup_time,
		"adaptation": RESIST_LABEL,
	}


## Remembers a skill used against this monster; announces the first time it
## braces for that pattern.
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


const RESIST_LABEL := "Braces after 3 uses of the same skill"


## sfx_set + "_" + action when that voice exists, else the kind's fallback.
func voice_key(action: String, fallback: String) -> String:
	if sfx_set.is_empty():
		return fallback
	var key := sfx_set + "_" + action
	return key if SystemInterface.SFX.has(key) else fallback


## Freezes the monster and cancels whatever attack it was winding up.
func stun(seconds: float) -> void:
	if _dead:
		return
	_stun = maxf(_stun, seconds)
	_state = State.RECOVER
	_state_t = 0.15
	_cd = maxf(_cd, 0.4)


func is_winding_up() -> bool:
	return _state == State.WINDUP and not _dead


func hit_radius() -> float:
	return 14.0 * body_scale


func _die() -> void:
	_dead = true
	remove_from_group("mobs")
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 0)

	var holder := get_parent()
	# Ruche's luck: everything that dies near her drops a little more often.
	var luck := 0.0
	var ruche := get_tree().get_first_node_in_group("ruche")
	if ruche != null:
		luck = float(ruche.get("luck"))
	for entry in drops:
		var d: Dictionary = entry
		if randf() <= minf(1.0, float(d.get("chance", 1.0)) + luck):
			var count := randi_range(int(d.get("min", 1)), int(d.get("max", 1)))
			for i in count:
				LootDrop.spawn(holder, global_position, str(d.get("item", "slime_gel")))
			var id := str(d.get("item", "slime_gel"))
			last_loot[id] = int(last_loot.get(id, 0)) + count

	# Each species dies in its own voice; "slime" is the code-drawn fallback.
	var death_key := "slime_death"
	var death_pitch := randf_range(0.95, 1.05)
	match kind:
		"ghoul":
			death_key = "ghoul_death"
		"demon":
			death_key = "monster_defeat"
			death_pitch = 0.82
		"knight":
			death_key = "knight_death"
			death_pitch = randf_range(0.98, 1.08)
	SystemInterface.play_sfx(self, voice_key("death", death_key), 0.0, death_pitch)

	died.emit(self)

	var t := create_tween()
	if _spr != null:
		_spr.play(&"dead")
		t.tween_interval(0.45)   # let the death animation play before fading
	t.tween_property(self, "modulate:a", 0.0, 0.35)
	t.tween_callback(queue_free)


# ---------------------------------------------------------------------------
# Drawing
# ---------------------------------------------------------------------------

func _draw() -> void:
	var s := body_scale
	var squash := sin(_t * 5.0) * 0.06
	var windup_p := 0.0
	if _state == State.WINDUP:
		windup_p = clampf(_state_t / maxf(windup_time, 0.01), 0.0, 1.0)
		squash = 0.28 * windup_p   # crouch, then spring
	var rx := 16.0 * s * (1.0 + squash)
	var ry := 13.0 * s * (1.0 - squash)
	var base_y := FOOT - 4.0

	var col := body_color
	if windup_p > 0.0:
		col = col.lerp(Color(1.0, 0.25, 0.2), windup_p * 0.8)
	if _flash > 0.0:
		col = col.lerp(Color.WHITE, _flash)

	# Shadow.
	var shadow := PackedVector2Array()
	for i in 16:
		var a := TAU * float(i) / 16.0
		shadow.append(Vector2(cos(a) * rx * 1.05, base_y + sin(a) * 4.0 * s))
	draw_colored_polygon(shadow, Color(0, 0, 0, 0.28))

	if _spr == null:
		if kind == "frog":
			_draw_frog(col, rx, ry, base_y, windup_p)
		elif kind == "ghoul":
			_draw_ghoul(col, rx, ry, base_y, windup_p)
		elif kind == "knight":
			_draw_tin_knight(col, s, base_y, windup_p)
		else:
			_draw_slime_body(col, rx, ry, base_y)

	var top_y := base_y - ry - 6.0
	if kind == "ghoul" or kind == "demon" or kind == "knight":
		top_y = base_y - 44.0 * s

	# Telegraph.
	if _state == State.WINDUP:
		draw_string(ThemeDB.fallback_font, Vector2(-7.0, top_y - 2.0), "!",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color(1.0, 0.25, 0.2))

	# Stun stars.
	if _stun > 0.0:
		for i in 3:
			var a3 := _t * 6.0 + TAU * float(i) / 3.0
			draw_circle(Vector2(cos(a3) * 12.0 * s, top_y - 4.0 + sin(a3) * 3.0), 2.6, Color(1.0, 0.9, 0.3))

	# Health bar once it has been hurt.
	if hp < max_hp and hp > 0:
		var w := 44.0 * s
		var bar_y := top_y - 12.0
		draw_rect(Rect2(-w * 0.5 - 1.0, bar_y - 1.0, w + 2.0, 7.0), Color(0, 0, 0, 0.75))
		draw_rect(Rect2(-w * 0.5, bar_y, w * float(hp) / float(max_hp), 5.0), Color(0.85, 0.2, 0.2))


## Slime sprite: built on the first frame (kind/body_color/body_scale are set by
## then). Colour picks the sheet: blue / red / green (default).
func _create_cemetery_sprite() -> void:
	if _cemetery_sprite_ready or _dead:
		return
	_cemetery_sprite_ready = true

	var row := 1 if kind == "ghoul" else 3
	var frames := SpriteFrames.new()
	frames.add_animation("idle")
	frames.set_animation_speed("idle", 1.0)
	frames.set_animation_loop("idle", true)
	_add_sheet_frame(frames, "idle", row, 1)

	frames.add_animation("walk")
	frames.set_animation_speed("walk", 5.0)
	frames.set_animation_loop("walk", true)
	_add_sheet_frame(frames, "walk", row, 0)
	_add_sheet_frame(frames, "walk", row, 1)

	frames.add_animation("attack")
	frames.set_animation_speed("attack", 3.0)
	frames.set_animation_loop("attack", false)
	_add_sheet_frame(frames, "attack", row, 2)
	_add_sheet_frame(frames, "attack", row, 3)

	frames.add_animation("dead")
	frames.set_animation_speed("dead", 1.0)
	frames.set_animation_loop("dead", false)
	_add_sheet_frame(frames, "dead", row, 3)

	_spr = AnimatedSprite2D.new()
	_spr.name = "MobSprite"
	_spr.sprite_frames = frames
	_spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_spr.centered = true
	_spr.scale = Vector2.ONE * 0.35 * body_scale
	_spr.position = Vector2(0.0, FOOT - MOB_FRAME_SIZE * 0.5 * _spr.scale.y)
	_spr.z_index = 1
	add_child(_spr)
	_spr.play("idle")


func _add_sheet_frame(frames: SpriteFrames, animation_name: String, row: int, column: int) -> void:
	var atlas := AtlasTexture.new()
	atlas.atlas = CEMETERY_MOB_SHEET
	atlas.region = Rect2(column * MOB_FRAME_SIZE, row * MOB_FRAME_SIZE,
		MOB_FRAME_SIZE, MOB_FRAME_SIZE)
	frames.add_frame(animation_name, atlas)


func _update_sprite() -> void:
	if _dead:
		return

	if kind == "ghoul" or kind == "demon":
		if _spr == null:
			_create_cemetery_sprite()
		if _spr == null:
			return
		_spr.scale = Vector2.ONE * 0.35 * body_scale
		_spr.position = Vector2(0.0, FOOT - MOB_FRAME_SIZE * 0.5 * _spr.scale.y)
		var mob_anim := "idle"
		if _state == State.WINDUP:
			mob_anim = "attack"
		elif velocity.length() > 5.0:
			mob_anim = "walk"
		if _spr.animation != StringName(mob_anim):
			_spr.play(mob_anim)
		if mob_anim == "attack":
			_spr.speed_scale = 2.0 / maxf(windup_time, 0.15)
		else:
			_spr.speed_scale = 1.0
		if _combat != null and is_instance_valid(_combat):
			var target := _combat.get_parent() as Node2D
			if target != null:
				_spr.flip_h = target.global_position.x < global_position.x
		_spr.modulate = Color.WHITE.lerp(Color(1.0, 0.45, 0.4), 0.7 if _state == State.WINDUP else 0.0)
		if _flash > 0.0:
			_spr.modulate = _spr.modulate.lerp(Color.WHITE, _flash)
		return

	# Existing slime sprite behaviour is unchanged.
	if kind != "slime":
		return
	if _spr == null:
		var c := body_color
		var v := "g"
		if c.b > c.r and c.b > c.g:
			v = "b"
		elif c.r > c.g and c.r > c.b:
			v = "r"
		_spr = AnimatedSprite2D.new()
		_spr.sprite_frames = load("res://assets/characters/slime/slime_%s.tres" % v)
		_spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_spr.scale = Vector2.ONE * 0.75 * body_scale
		_spr.position.y = FOOT - 2.0 - 64.0 * _spr.scale.y
		add_child(_spr)
	var anim := &"idle"
	var speed := 1.0
	if _state == State.WINDUP:
		anim = &"attack"
		speed = 4.0 / (8.0 * maxf(windup_time, 0.1))
	elif _hurt_t > 0.0:
		anim = &"hurt"
	elif velocity.length() > 5.0 and _state == State.CHASE:
		anim = &"walk"
	if _spr.animation != anim:
		_spr.play(anim)
	_spr.speed_scale = speed
	if _combat != null and is_instance_valid(_combat):
		var target := _combat.get_parent() as Node2D
		if target != null:
			_spr.flip_h = target.global_position.x < global_position.x
	var m := Color.WHITE
	if _state == State.WINDUP:
		m = Color.WHITE.lerp(Color(1.0, 0.4, 0.35), 0.8)
	_spr.modulate = m.lerp(Color(2.0, 2.0, 2.0), _flash)


func _draw_slime_body(col: Color, rx: float, ry: float, base_y: float) -> void:
	var s := body_scale
	# Body: a dome with a flat bottom.
	var pts := PackedVector2Array()
	for i in 21:
		var a2 := PI + PI * float(i) / 20.0
		pts.append(Vector2(cos(a2) * rx, base_y + sin(a2) * ry))
	draw_colored_polygon(pts, col)
	var outline := pts.duplicate()
	outline.append(pts[0])
	draw_polyline(outline, col.darkened(0.45), 2.0)
	draw_circle(Vector2(-rx * 0.4, base_y - ry * 0.65), 3.0 * s, Color(1, 1, 1, 0.45))

	# Eyes look at the prince.
	var look := Vector2.ZERO
	if _combat != null and is_instance_valid(_combat) and _combat.is_alive():
		var target := _combat.get_parent() as Node2D
		if target != null:
			look = (target.global_position - global_position).normalized() * 1.5
	var eye_y := base_y - ry * 0.45
	for sx in [-1.0, 1.0]:
		var ex: float = float(sx) * rx * 0.33
		draw_circle(Vector2(ex, eye_y), 3.6 * s, Color.WHITE)
		draw_circle(Vector2(ex, eye_y) + look, 1.8 * s, Color(0.05, 0.05, 0.1))

## Raana: a squat green frog. Same code-drawn style as the slimes.
func _draw_frog(col: Color, rx: float, ry: float, base_y: float, windup_p: float) -> void:
	var s := body_scale
	var lift := -sin(_hop * PI) * 16.0 * s
	var o := Vector2(0.0, lift)
	var dark := col.darkened(0.4)
	# Hind legs, folded.
	for sx in [-1.0, 1.0]:
		var leg := PackedVector2Array([
			o + Vector2(float(sx) * rx * 0.55, base_y - 3.0), o + Vector2(float(sx) * rx * 1.25, base_y - 1.0),
			o + Vector2(float(sx) * rx * 1.05, base_y + 3.0), o + Vector2(float(sx) * rx * 0.35, base_y + 1.0)])
		draw_colored_polygon(leg, dark)
	# Body (wider than tall) and pale belly.
	var pts := PackedVector2Array()
	for i in 21:
		var a := PI + PI * float(i) / 20.0
		pts.append(o + Vector2(cos(a) * rx, base_y - 2.0 + sin(a) * ry * 0.9))
	draw_colored_polygon(pts, col)
	var line := pts.duplicate()
	line.append(pts[0])
	draw_polyline(line, dark, 2.0)
	draw_circle(o + Vector2(0.0, base_y - ry * 0.2), rx * 0.5, col.lightened(0.35))
	# Mouth line.
	draw_line(o + Vector2(-rx * 0.5, base_y - ry * 0.55), o + Vector2(rx * 0.5, base_y - ry * 0.55), dark, 2.0)
	# Bulging eyes on top, looking at the knight.
	var look := Vector2.ZERO
	if _combat != null and is_instance_valid(_combat) and _combat.is_alive():
		var target := _combat.get_parent() as Node2D
		if target != null:
			look = (target.global_position - global_position).normalized() * 1.6
	for sx in [-1.0, 1.0]:
		var e := o + Vector2(float(sx) * rx * 0.5, base_y - ry * 1.05)
		draw_circle(e, 5.4 * s, col)
		draw_circle(e, 3.8 * s, Color(1.0, 0.95, 0.5))
		draw_circle(e + look, 1.9 * s, Color(0.05, 0.05, 0.1))
	if windup_p > 0.0:
		draw_circle(o + Vector2(0.0, base_y - ry * 0.2), rx * 0.5 * (1.0 + windup_p * 0.3), Color(1.0, 0.3, 0.2, 0.25))


## A Playbox tin knight: a walking suit of cheap plate with a sword arm that
## lifts overhead during the wind-up. Deliberately stiff and hollow-looking.
func _draw_tin_knight(col: Color, s: float, base_y: float, windup_p: float) -> void:
	var dark := col.darkened(0.5)
	var shine := col.lightened(0.25)
	var hip_y := base_y - 14.0 * s
	var shoulder_y := base_y - 30.0 * s
	# Legs, straight and jointed.
	for sx in [-1.0, 1.0]:
		draw_rect(Rect2(float(sx) * 3.0 * s - 2.6 * s, hip_y, 5.2 * s, base_y - hip_y - 1.0), dark)
		draw_rect(Rect2(float(sx) * 3.0 * s - 3.6 * s, base_y - 5.0 * s, 7.2 * s, 4.0 * s), dark.lightened(0.1))
	# Torso plate and belt.
	draw_rect(Rect2(-9.0 * s, shoulder_y, 18.0 * s, hip_y - shoulder_y + 2.0 * s), col)
	draw_rect(Rect2(-9.0 * s, shoulder_y, 18.0 * s, hip_y - shoulder_y + 2.0 * s), dark, false, 1.4)
	draw_line(Vector2(-9.0 * s, hip_y - 3.0 * s), Vector2(9.0 * s, hip_y - 3.0 * s), dark, 1.6)
	draw_line(Vector2(-8.0 * s, shoulder_y + 6.0 * s), Vector2(0.0, shoulder_y + 10.0 * s), shine, 1.2)
	# Shoulder pauldrons.
	for sx in [-1.0, 1.0]:
		draw_circle(Vector2(float(sx) * 9.0 * s, shoulder_y + 1.0 * s), 4.2 * s, shine)
		draw_arc(Vector2(float(sx) * 9.0 * s, shoulder_y + 1.0 * s), 4.2 * s, 0.0, TAU, 14, dark, 1.2)
	# Sword arm: the blade lifts with the wind-up.
	var hand := Vector2(11.0 * s, shoulder_y + 12.0 * s)
	var tip := Vector2(16.0 * s, shoulder_y - 10.0 * s)
	if windup_p > 0.0:
		tip = tip.lerp(Vector2(4.0 * s, shoulder_y - 26.0 * s), windup_p)
	draw_line(hand, tip, shine, 2.2 * s)
	draw_line(hand, hand + Vector2(4.0 * s, 6.0 * s), dark, 3.0 * s)
	# Helmet: bucket with a single slit.
	var head := Vector2(0.0, shoulder_y - 7.0 * s)
	draw_rect(Rect2(head.x - 6.0 * s, head.y - 7.0 * s, 12.0 * s, 13.0 * s), col.lightened(0.08))
	draw_rect(Rect2(head.x - 6.0 * s, head.y - 7.0 * s, 12.0 * s, 13.0 * s), dark, false, 1.4)
	draw_rect(Rect2(head.x - 4.6 * s, head.y - 2.0 * s, 9.2 * s, 2.2 * s), Color(0.95, 0.45, 0.2))
	draw_line(head + Vector2(0.0, -7.0 * s), head + Vector2(0.0, -12.0 * s), Color(0.8, 0.25, 0.2), 2.0)
	if windup_p > 0.0:
		draw_circle(head, (10.0 + 3.0 * windup_p) * s, Color(1.0, 0.3, 0.2, 0.16))


## A grave-woken ghoul: hunched torso, long reaching arms, hollow burning eyes.
## Used by Hollowmere Cemetery (scripts/cemetery.gd).
func _draw_ghoul(col: Color, _rx: float, _ry: float, base_y: float, windup_p: float) -> void:
	var s := body_scale
	var o := Vector2(0.0, -sin(_hop * PI) * 5.0 * s)
	var dark := col.darkened(0.45)
	var skin := col.lightened(0.18)
	var hip_y := base_y - 15.0 * s
	var shoulder_y := base_y - 29.0 * s

	# Legs, thin and bent.
	for sx in [-1.0, 1.0]:
		var leg := PackedVector2Array([
			o + Vector2(float(sx) * 6.5 * s, hip_y),
			o + Vector2(float(sx) * 10.0 * s, hip_y),
			o + Vector2(float(sx) * 8.5 * s, base_y),
			o + Vector2(float(sx) * 4.5 * s, base_y)])
		draw_colored_polygon(leg, dark)

	# Torso and ribs.
	var body := PackedVector2Array([
		o + Vector2(-8.5 * s, shoulder_y),
		o + Vector2(8.5 * s, shoulder_y),
		o + Vector2(7.0 * s, hip_y + 2.0 * s),
		o + Vector2(-7.0 * s, hip_y + 2.0 * s)])
	draw_colored_polygon(body, col)
	draw_polyline(PackedVector2Array([body[0], body[1], body[2], body[3], body[0]]), dark, 1.5)
	for i in 3:
		var y := shoulder_y + (4.0 + float(i) * 4.0) * s
		draw_line(o + Vector2(-5.5 * s, y), o + Vector2(5.5 * s, y), dark, 1.2)

	# Arms reach forward; the windup lifts them overhead.
	for sx in [-1.0, 1.0]:
		var shoulder := o + Vector2(float(sx) * 7.5 * s, shoulder_y + 2.0 * s)
		var elbow := o + Vector2(float(sx) * 12.0 * s, shoulder_y + 11.0 * s)
		var hand := o + Vector2(float(sx) * 10.0 * s, shoulder_y + 20.0 * s)
		if windup_p > 0.0:
			elbow = elbow.lerp(o + Vector2(float(sx) * 13.0 * s, shoulder_y - 6.0 * s), windup_p)
			hand = hand.lerp(o + Vector2(float(sx) * 7.0 * s, shoulder_y - 12.0 * s), windup_p)
		draw_line(shoulder, elbow, skin, 3.2 * s)
		draw_line(elbow, hand, skin, 2.6 * s)
		for c in 3:
			draw_line(hand, hand + Vector2(float(sx) * (1.5 + float(c)) * s, (2.0 - float(c) * 2.0) * s), dark, 1.1)

	# Skull with hollow burning eyes.
	var head := o + Vector2(0.0, shoulder_y - 6.0 * s)
	draw_circle(head, 6.4 * s, skin)
	draw_arc(head, 6.4 * s, 0.0, TAU, 20, dark, 1.3)
	draw_circle(head + Vector2(-2.3 * s, -0.5 * s), 1.5 * s, Color(0.95, 0.35, 0.22))
	draw_circle(head + Vector2(2.3 * s, -0.5 * s), 1.5 * s, Color(0.95, 0.35, 0.22))
	draw_line(head + Vector2(-3.0 * s, 3.6 * s), head + Vector2(3.0 * s, 3.6 * s), dark, 1.3)
	if windup_p > 0.0:
		draw_circle(head, (9.0 + 3.0 * windup_p) * s, Color(1.0, 0.3, 0.2, 0.18))


# ---------------------------------------------------------------------------
# Shared helper: floating combat text (used by the monsters, the prince and
# loot). Add it under the y-sorted world node.
# ---------------------------------------------------------------------------

static func float_text(parent: Node, pos: Vector2, text: String, color: Color, size: int = 20) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)
	label.z_index = 200
	label.z_as_relative = false
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.custom_minimum_size = Vector2(160.0, 0.0)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(label)
	label.global_position = pos - Vector2(80.0, 14.0)
	var t := label.create_tween()
	t.tween_property(label, "global_position:y", label.global_position.y - 46.0, 0.8)
	t.parallel().tween_property(label, "modulate:a", 0.0, 0.5).set_delay(0.4)
	t.tween_callback(label.queue_free)
