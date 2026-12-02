class_name KnightCombat
extends Node2D
## The Heavy Knight's combat kit, stats, inventory and HUD.
## forest.gd adds this as a child of the player, so the castle is unaffected.
##
## CONTROLS (registered in code; if you add the same actions in
## Project > Project Settings > Input Map, yours are used instead):
##   J / Left click   Heavy Swing   slow, wide arc, hits everything in front
##   F                Shield Bash   dash + stun, interrupts enemy attacks
##                                  (was K; K now opens the Skill Tree)
##   G                Ground Slam   big area hit (unlocks at level 2)
##   Shift / Right    Guard         hold: take 75% less damage, move slower.
##                                  Guard just before a hit = PERFECT GUARD
##   H                Drink a Health Potion
##
## PASSIVE - RAMPART: when an enemy hit is completely cancelled by Defense
## (raw damage <= Defense) the knight takes 0 and the attacker takes damage
## equal to Defense. No button. See receive_hit() / _rampart().
##
##   R                Risk          spend 22% max HP to convert missing health
##                                  into damage. Unlocks at level 3.
##
## GAMEPAD: left stick moves; X attacks; B bashes; Y slams; RB guards;
## LB risks; D-pad down drinks a potion; A interacts. Registered in code only
## if the action has no joypad event yet, so custom bindings always win.
##
## Tweak the numbers in the constants below to rebalance.

signal hit_landed(mob: Node, skill: String)
signal skill_used(skill: String)
signal guarded(perfect: bool)
signal item_picked(item_id: String)
signal leveled_up(new_level: int)
signal exp_gained(amount: int)
## info: {raw, defense, reflected, attacker, lethal}
signal rampart_triggered(info: Dictionary)

const SWING_CD := 0.65
const SWING_REACH := 92.0
const SWING_HALF_ANGLE := 75.0   # degrees
const BASH_CD := 4.0
const SLAM_CD := 8.0
const SLAM_RADIUS := 125.0
const SLAM_UNLOCK_LEVEL := 2
const POTION_HEAL := 45
const PERFECT_WINDOW := 0.22     # seconds after pressing Guard
const GUARD_REDUCTION := 0.75
const GUARD_SPEED := 0.45
const HIT_INVULN := 0.5
const LEVEL_HP_GAIN := 25
const LEVEL_DAMAGE_GAIN := 4
const RISK_CD := 12.0
const RISK_UNLOCK_LEVEL := 3
const RISK_HP_COST := 0.22   # fraction of max HP paid up front
const RISK_DURATION := 8.0
const RISK_MAX_BONUS := 1.5  # +150% at (almost) empty
## Armour is a weapon in its own right: every point of gear defence adds damage.
const GEAR_TO_DAMAGE := 0.25
## Armour can blunt a hit but never below this share of its raw damage (tutorial mobs excluded).
const DEFENSE_FLOOR := 0.30
const RESTART_SCENES := [
	"res://scenes/cemetery.tscn",
	"res://new_dungeon.tscn",
	"res://scenes/dungeon.tscn",
	"res://scenes/castle_hall.tscn",
	"res://scenes/throne_room.tscn",
	"res://scenes/arena.tscn",
]

var level := 1
var exp_points := 0
var max_hp := 150
var hp := 150
var base_damage := 16
var inventory: Dictionary = {}
## Where the prince wakes up again after being defeated.
var respawn_position := Vector2(0.0, 40.0)
## Rampart passive on/off (the forest tutorial leaves it on).
var rampart_enabled := true
## True while a System window or cutscene owns the keyboard.
var input_locked := false
## True while only defence is allowed (the first Raana lesson).
var offense_locked := false

var _player: CharacterBody2D
var _slowmo_active := false
var _hud_sync := Vector3i(-1, -1, -1)
var _alive := true
var _facing := Vector2.DOWN
var _cd := {"swing": 0.0, "bash": 0.0, "slam": 0.0, "risk": 0.0, "rampart": 0.0}
var _lock := 0.0
var _risk_t := 0.0
var _risk_bonus := 0.0
var _death_gold_lost := 0
var _slow_t := 0.0
var _slow_mult := 1.0
var _invuln := 0.0
var _since_hit := 99.0
var _regen_acc := 0.0
var _save_acc := 0.0
var _guarding := false
var _guard_age := 0.0
var _dash_t := 0.0
var _dash_dir := Vector2.DOWN
var _shake_t := 0.0
var _shake_dur := 0.1
var _shake_amp := 0.0

# HUD
var _hud: CanvasLayer
var _lvl_label: Label
var _hp_bar: ProgressBar
var _hp_label: Label
var _exp_bar: ProgressBar
var _exp_label: Label
var _inv_label: Label
var hud_panel: PanelContainer   # top-left status panel; the objective tracker sits below it
var _banner_label: Label
var _banner_tween: Tween
var _slots: Dictionary = {}

const SLOT_SIZE := Vector2(108.0, 74.0)
const SKILL_ICONS := {
	"swing": preload("res://assets/ui/skills/heavy_swing.png"),
	"bash": preload("res://assets/ui/skills/shield_bash.png"),
	"slam": preload("res://assets/ui/skills/ground_slam.png"),
	"risk": preload("res://assets/ui/skills/risk.png"),
	"guard": preload("res://assets/ui/skills/guard.png"),
}


func _ready() -> void:
	_player = get_parent() as CharacterBody2D
	add_to_group("knight_combat")
	_player.add_to_group("player")
	SaveManager.apply_combat_state(self)
	if not InventoryManager.inventory_changed.is_connected(_on_equipment_changed):
		InventoryManager.inventory_changed.connect(_on_equipment_changed)
	_register_inputs()
	_build_hud()
	_refresh_hud()


func has_sword() -> bool:
	return not InventoryManager.equipped_weapon.is_empty()


func has_shield() -> bool:
	return not InventoryManager.equipped_shield.is_empty()


func _on_equipment_changed() -> void:
	_refresh_hud()


func is_alive() -> bool:
	return _alive


func set_input_locked(value: bool) -> void:
	input_locked = value
	if value:
		_guarding = false
		queue_redraw()


## Defense and attack come from player.gd (equipment included), the single
## source of truth for those two numbers.
func defense() -> int:
	return int(_player.get("defense"))


func attack_power() -> int:
	var bonus := int(_player.get("attack")) - int(_player.get("base_attack"))
	# Weight is power: the plate that slows the knight also swings the blade.
	var gear_defense := maxi(0, defense() - int(_player.get("base_defense")))
	return base_damage + maxi(0, bonus) + int(round(float(gear_defense) * GEAR_TO_DAMAGE))


## Current Risk damage bonus (0.0 when the buff is down).
func risk_bonus() -> float:
	return _risk_bonus if _risk_t > 0.0 else 0.0


func _exit_tree() -> void:
	if _slowmo_active:
		Engine.time_scale = 1.0


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func _register_inputs() -> void:
	_bind(&"attack", [KEY_J], [MOUSE_BUTTON_LEFT])
	_bind(&"skill_bash", [KEY_F], [])
	_bind(&"skill_slam", [KEY_G], [])
	_bind(&"skill_risk", [KEY_R], [])
	_bind(&"guard", [KEY_SHIFT], [MOUSE_BUTTON_RIGHT])
	_bind(&"use_potion", [KEY_H], [])
	# Gamepad: the same actions, no rebinding UI needed.
	_bind_pad(&"attack", 2)          # X
	_bind_pad(&"skill_bash", 1)      # B
	_bind_pad(&"skill_slam", 3)      # Y
	_bind_pad(&"skill_risk", 9)      # left shoulder
	_bind_pad(&"guard", 10)          # right shoulder
	_bind_pad(&"use_potion", 13)     # d-pad down
	_bind_pad(&"interact", 0)        # A
	_bind_axis(&"move_left", JOY_AXIS_LEFT_X, -1.0)
	_bind_axis(&"move_right", JOY_AXIS_LEFT_X, 1.0)
	_bind_axis(&"move_up", JOY_AXIS_LEFT_Y, -1.0)
	_bind_axis(&"move_down", JOY_AXIS_LEFT_Y, 1.0)


func _bind_pad(action: StringName, button: int) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadButton and (e as InputEventJoypadButton).button_index == button:
			return
	var pad := InputEventJoypadButton.new()
	pad.button_index = button as JoyButton
	InputMap.action_add_event(action, pad)


func _bind_axis(action: StringName, axis: int, value: float) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadMotion:
				var m := e as InputEventJoypadMotion
				if m.axis == axis and is_equal_approx(m.axis_value, value):
					return
	var motion := InputEventJoypadMotion.new()
	motion.axis = axis as JoyAxis
	motion.axis_value = value
	InputMap.action_add_event(action, motion)


func _bind(action: StringName, keys: Array, buttons: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	if not InputMap.action_get_events(action).is_empty():
		return
	for k in keys:
		var key_event := InputEventKey.new()
		key_event.physical_keycode = k
		InputMap.action_add_event(action, key_event)
	for b in buttons:
		var mouse_event := InputEventMouseButton.new()
		mouse_event.button_index = b
		InputMap.action_add_event(action, mouse_event)


func _unhandled_input(event: InputEvent) -> void:
	if not _alive or input_locked:
		return
	if event.is_action_pressed(&"attack"):
		if event is InputEventMouseButton:
			var aim := get_global_mouse_position() - _player.global_position
			if aim.length() > 8.0:
				_facing = aim.normalized()
		_try_swing()
	elif event.is_action_pressed(&"skill_bash"):
		_try_bash()
	elif event.is_action_pressed(&"skill_slam"):
		_try_slam()
	elif event.is_action_pressed(&"skill_risk"):
		_try_risk()


func _busy() -> bool:
	return _lock > 0.0 or _dash_t > 0.0 or offense_locked


# ---------------------------------------------------------------------------
# Per-frame
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not _alive:
		return

	for key in _cd.keys():
		_cd[key] = maxf(0.0, float(_cd[key]) - delta)
	_lock = maxf(0.0, _lock - delta)
	_slow_t = maxf(0.0, _slow_t - delta)
	_invuln = maxf(0.0, _invuln - delta)
	_since_hit += delta
	if _risk_t > 0.0:
		_risk_t = maxf(0.0, _risk_t - delta)
		if _risk_t == 0.0:
			_risk_bonus = 0.0
		queue_redraw()

	var dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if dir != Vector2.ZERO:
		_facing = dir.normalized()

	var was_guarding := _guarding
	if Input.is_action_just_pressed(&"guard") and not input_locked and not has_shield():
		Mob.float_text(_world(), _player.global_position + Vector2(0.0, -48.0),
			"Equip Shield (Q) to Guard!", Color(1.0, 0.72, 0.35), 18)
	_guarding = has_shield() and Input.is_action_pressed(&"guard") and _lock <= 0.0 and _dash_t <= 0.0 and not input_locked
	if _guarding and not was_guarding:
		_guard_age = 0.0
	if _guarding:
		_guard_age += delta
	if Input.is_action_just_pressed(&"use_potion") and not input_locked:
		_use_potion()

	# A heavy knight is slow, and slower still while swinging or guarding.
	var mult := 1.0
	if _guarding:
		mult = GUARD_SPEED
	if _slow_t > 0.0:
		mult = minf(mult, _slow_mult)
	if "speed_mult" in _player:
		_player.set("speed_mult", mult)

	if _dash_t > 0.0:
		_player.velocity = _dash_dir * 520.0
		_player.move_and_slide()
		_dash_t -= delta
		if _dash_t <= 0.0:
			_bash_impact()

	# Slow health regeneration when nothing has hit us for a while.
	if _since_hit > 5.0 and hp < max_hp:
		_regen_acc += delta * 4.0
		if _regen_acc >= 1.0:
			var whole := int(_regen_acc)
			_regen_acc -= float(whole)
			hp = mini(max_hp, hp + whole)

	if _guarding or was_guarding:
		queue_redraw()


func _process(delta: float) -> void:
	_save_acc += delta
	if _save_acc >= 8.0:
		_save_acc = 0.0
		SaveManager.save_game()
	var cam := get_viewport().get_camera_2d()
	if cam != null:
		if _shake_t > 0.0:
			_shake_t -= delta
			var k := maxf(_shake_t, 0.0) / _shake_dur
			cam.offset = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _shake_amp * k
		elif cam.offset != Vector2.ZERO:
			cam.offset = Vector2.ZERO
	_refresh_hud()


func _draw() -> void:
	if _risk_t > 0.0:
		# Risk: a red ring that tightens as the buff runs out.
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012)
		var radius := 30.0 + pulse * 3.0
		draw_arc(Vector2(0.0, 20.0), radius, 0.0, TAU, 28, Color(1.0, 0.35, 0.3, 0.55), 3.0)
		draw_arc(Vector2(0.0, 20.0), radius + 4.0, 0.0, TAU, 28,
			Color(1.0, 0.6, 0.25, 0.3 + 0.2 * pulse), 2.0)
	if _guarding:
		var a := _facing.angle()
		var col := Color(0.7, 0.85, 1.0, 0.95)
		if _guard_age <= PERFECT_WINDOW:
			col = Color(1.0, 0.95, 0.4, 1.0)
		draw_arc(Vector2(0.0, 6.0), 34.0, a - 1.0, a + 1.0, 20, col, 6.0)


func _slow(mult: float, seconds: float) -> void:
	_slow_mult = mult
	_slow_t = seconds


func _shake(amp: float, dur: float) -> void:
	_shake_amp = amp
	_shake_dur = dur
	_shake_t = dur


func _world() -> Node:
	return _player.get_parent()


# ---------------------------------------------------------------------------
# Skills
# ---------------------------------------------------------------------------

func _roll(mult: float) -> int:
	var risk := 1.0 + risk_bonus()
	return maxi(1, int(round(float(attack_power()) * mult * risk * randf_range(0.9, 1.1))))


func _mobs_in_cone(dir: Vector2, reach: float, half_angle: float) -> Array:
	var out: Array = []
	var origin := _player.global_position
	for n in get_tree().get_nodes_in_group("mobs"):
		var m := n as Node2D
		if m == null or not m.has_method("take_damage"):
			continue
		var r := float(m.call("hit_radius")) if m.has_method("hit_radius") else 14.0
		var to := m.global_position - origin
		var d := to.length()
		if d > reach + r:
			continue
		if d > 30.0 and absf(dir.angle_to(to)) > half_angle:
			continue
		out.append(m)
	return out


func _hit(m: Node2D, dmg: int, knock: float, stun_time: float, skill: String) -> void:
	# Knowledge pays: recorded species take a growing bonus (see codex.gd).
	var enemy_name: String = str(m.get("mob_name")) if m.get("mob_name") != null else str(m.name)
	dmg = maxi(1, int(round(float(dmg) * Codex.damage_multiplier(enemy_name))))
	# Adaptation: a monster that has seen the same skill three times braces for it.
	var resist := float(m.call("skill_resistance", skill)) if m.has_method("skill_resistance") else 0.0
	if resist > 0.0:
		dmg = maxi(1, int(round(float(dmg) * (1.0 - resist))))
	var interrupted := bool(m.call("is_winding_up")) if m.has_method("is_winding_up") else false
	if m.has_method("register_skill"):
		m.call("register_skill", skill)
	m.call("take_damage", dmg, _player.global_position, knock, stun_time)
	GameSettings.play_sfx("res://assets/audio/sfx/sword_hit_enemy.wav", 4.0)
	if skill == "bash" and interrupted:
		Mob.float_text(_world(), m.global_position + Vector2(0.0, -34.0), "INTERRUPTED!", Color(0.6, 0.9, 1.0), 18)
	hit_landed.emit(m, skill)


func _try_swing() -> void:
	if not has_sword():
		Mob.float_text(_world(), _player.global_position + Vector2(0.0, -48.0),
			"Equip Sword (Q) to Attack!", Color(1.0, 0.72, 0.35), 18)
		return
	if _busy() or float(_cd["swing"]) > 0.0:
		return
	_cd["swing"] = SWING_CD
	_lock = 0.3
	_slow(0.3, 0.3)
	skill_used.emit("swing")
	if _player.has_method("play_attack"):
		_player.play_attack(_facing)
		_player.attack_strike.connect(func() -> void: _swing_impact(_player.attack_dir()), CONNECT_ONE_SHOT)


func _swing_impact(dir: Vector2) -> void:
	if not _alive:
		return
	var half := deg_to_rad(SWING_HALF_ANGLE)
	_spawn_fx(dir, SWING_REACH, half, Color(1.0, 0.9, 0.6), 0.25)
	var hits := _mobs_in_cone(dir, SWING_REACH, half)
	for m in hits:
		_hit(m, _roll(1.0), 170.0, 0.0, "swing")
	_shake(3.0 if not hits.is_empty() else 1.0, 0.12)


func _try_bash() -> void:
	if _busy() or float(_cd["bash"]) > 0.0:
		return
	_cd["bash"] = BASH_CD
	_dash_dir = _facing
	_dash_t = 0.16
	_invuln = maxf(_invuln, 0.2)
	skill_used.emit("bash")


func _bash_impact() -> void:
	var half := deg_to_rad(55.0)
	_spawn_fx(_dash_dir, 80.0, half, Color(0.6, 0.85, 1.0), 0.25)
	for m in _mobs_in_cone(_dash_dir, 80.0, half):
		_hit(m, _roll(0.8), 420.0, 1.8, "bash")
	_shake(5.0, 0.18)


func _try_slam() -> void:
	if level < SLAM_UNLOCK_LEVEL:
		Mob.float_text(_world(), _player.global_position + Vector2(0.0, -40.0),
			"Ground Slam unlocks at Level %d" % SLAM_UNLOCK_LEVEL, Color(1.0, 0.8, 0.5), 18)
		return
	if _busy() or float(_cd["slam"]) > 0.0:
		return
	_cd["slam"] = SLAM_CD
	_lock = 0.9
	_slow(0.0, 0.5)
	skill_used.emit("slam")
	_spawn_fx(Vector2.RIGHT, SLAM_RADIUS, PI, Color(1.0, 0.6, 0.2), 0.45)   # warning ring
	get_tree().create_timer(0.45).timeout.connect(_slam_impact)


func _slam_impact() -> void:
	if not _alive:
		return
	_spawn_fx(Vector2.RIGHT, SLAM_RADIUS, PI, Color(1.0, 0.45, 0.15), 0.35)
	for m in _mobs_in_cone(Vector2.RIGHT, SLAM_RADIUS, PI):
		_hit(m, _roll(2.2), 320.0, 0.8, "slam")
	GameSettings.play_sfx("res://assets/audio/sfx/heavy_impact.wav", 2.0)
	_shake(9.0, 0.3)


## RISK: pay health for power. The closer to death, the harder the next hits
## land - the Heavy Knight's version of the anime's deliberate rule-breaking.
func _try_risk() -> void:
	var at := _player.global_position + Vector2(0.0, -40.0)
	if level < RISK_UNLOCK_LEVEL:
		Mob.float_text(_world(), at, "Risk unlocks at Level %d" % RISK_UNLOCK_LEVEL, Color(1.0, 0.8, 0.5), 18)
		return
	if not _alive or input_locked or hp <= 1:
		return
	if _risk_t > 0.0:
		Mob.float_text(_world(), at, "Risk is already burning", Color(1.0, 0.7, 0.5), 16)
		return
	if float(_cd["risk"]) > 0.0:
		return
	_cd["risk"] = RISK_CD
	var cost := mini(maxi(1, int(round(float(max_hp) * RISK_HP_COST))), hp - 1)
	hp -= cost
	_risk_t = RISK_DURATION
	_risk_bonus = clampf((1.0 - float(hp) / float(max_hp)) * 2.0, 0.15, RISK_MAX_BONUS)
	_since_hit = 0.0
	hit_landed.emit(_player, "risk")
	skill_used.emit("risk")
	Mob.float_text(_world(), at, "RISK  -%d HP   +%d%% DAMAGE" % [cost, int(round(_risk_bonus * 100.0))],
		Color(1.0, 0.5, 0.3), 20)
	_spawn_fx(Vector2.RIGHT, 62.0, PI, Color(1.0, 0.35, 0.25), 0.5)
	_shake(5.0, 0.2)
	queue_redraw()


func _use_potion() -> void:
	var have := int(inventory.get("health_potion", 0))
	var at := _player.global_position + Vector2(0.0, -40.0)
	if have <= 0:
		Mob.float_text(_world(), at, "No potions", Color(0.8, 0.8, 0.8), 18)
		return
	if hp >= max_hp:
		Mob.float_text(_world(), at, "HP is full", Color(0.8, 0.8, 0.8), 18)
		return
	inventory["health_potion"] = have - 1
	hp = mini(max_hp, hp + POTION_HEAL)
	Mob.float_text(_world(), at, "+%d HP" % POTION_HEAL, Color(0.4, 1.0, 0.5), 22)


# ---------------------------------------------------------------------------
# Getting hit, EXP, items
# ---------------------------------------------------------------------------

## Damage resolution order: validate the hit; reject duplicate hits during
## invulnerability; check defense-only Rampart; then Perfect Guard; then
## normal Guard reduction; apply remaining damage and defeat if needed.
func receive_hit(amount: int, _from_pos: Vector2, attacker: Node = null) -> void:
	if not _alive or amount <= 0 or _invuln > 0.0:
		return
	var def := defense()
	# Rampart is defense-only: holding Guard cannot convert an ordinary block
	# into a reflection. Perfect Guard is evaluated immediately after this test.
	if rampart_enabled and not _guarding and def > 0 and amount <= def and float(_cd["rampart"]) <= 0.0:
		_cd["rampart"] = 60.0
		_rampart(amount, def, attacker)
		return
	var floor_dmg := 1 if (attacker != null and attacker.has_meta("kind")) else maxi(1, ceili(float(amount) * DEFENSE_FLOOR))
	var dmg := maxi(floor_dmg, amount - def)
	var at := _player.global_position + Vector2(0.0, -40.0)
	if _guarding:
		if _guard_age <= PERFECT_WINDOW:
			Mob.float_text(_world(), at, "PERFECT GUARD!", Color(1.0, 0.95, 0.4), 24)
			SystemInterface.play_sfx(self, "shield_impact")
			if attacker != null and attacker.has_method("stun"):
				attacker.call("stun", 1.4)
			_invuln = 0.4
			_shake(4.0, 0.15)
			guarded.emit(true)
			return
		dmg = maxi(1, int(round(float(dmg) * (1.0 - GUARD_REDUCTION))))
		SystemInterface.play_sfx(self, "shield_impact")
		Mob.float_text(_world(), at + Vector2(0.0, -16.0), "BLOCKED", Color(0.7, 0.85, 1.0), 18)
		guarded.emit(false)

	hp = maxi(0, hp - dmg)
	SaveManager.save_game()
	_since_hit = 0.0
	_invuln = HIT_INVULN
	Mob.float_text(_world(), at, "-%d" % dmg, Color(1.0, 0.35, 0.3), 24)
	_player.modulate = Color(1.7, 0.5, 0.5)
	_player.create_tween().tween_property(_player, "modulate", Color.WHITE, 0.3)
	_shake(5.0, 0.2)
	GameSettings.play_sfx("res://assets/audio/sfx/player_hurt.wav", 2.0)
	if hp <= 0:
		_defeated()


## Unblockable and/or undodgeable damage path used by boss signature skills.
## Always pierces Guard, Perfect Guard, and Rampart; bypasses i-frames too
## when ignore_invuln is true.
func receive_unblockable_hit(
	amount: int,
	_from_pos: Vector2,
	_attacker: Node = null,
	label_text: String = "UNBLOCKABLE!",
	ignore_invuln: bool = true
) -> void:
	if not _alive or amount <= 0:
		return
	if not ignore_invuln and _invuln > 0.0:
		return
	var dmg := maxi(1, amount - int(floor(float(defense()) * 0.35)))
	var at := _player.global_position + Vector2(0.0, -40.0)
	if _guarding:
		Mob.float_text(_world(), at + Vector2(0.0, -42.0), "GUARD BROKEN!", Color(1.0, 0.4, 0.25), 18)
	Mob.float_text(_world(), at + Vector2(0.0, -20.0), label_text, Color(1.0, 0.2, 0.55), 19)
	hp = maxi(0, hp - dmg)
	SaveManager.save_game()
	_since_hit = 0.0
	_invuln = HIT_INVULN
	Mob.float_text(_world(), at, "-%d" % dmg, Color(1.0, 0.2, 0.2), 26)
	_player.modulate = Color(1.9, 0.35, 0.45)
	_player.create_tween().tween_property(_player, "modulate", Color.WHITE, 0.35)
	_shake(7.0, 0.25)
	GameSettings.play_sfx("res://assets/audio/sfx/player_hurt.wav", 2.0)
	if hp <= 0:
		_defeated()


func _rampart(raw: int, def: int, attacker: Node) -> void:
	_invuln = maxf(_invuln, HIT_INVULN)   # also stops a second activation
	_since_hit = 0.0
	var at := _player.global_position + Vector2(0.0, -40.0)
	var reflected := 0
	var lethal := false
	if attacker != null and is_instance_valid(attacker) and attacker.has_method("take_damage"):
		# Goes through the attacker's own damage function; take_damage cannot
		# call receive_hit, so reflection can never loop.
		var ref_val: Variant = attacker.call("take_damage", def, _player.global_position, 160.0, 0.0)
		reflected = int(ref_val) if ref_val != null else def
		lethal = int(attacker.get("hp")) <= 0
		var ap := attacker as Node2D
		if ap != null:
			Mob.float_text(_world(), ap.global_position + Vector2(0.0, -40.0),
				"REFLECTED %d" % reflected, Color(1.0, 0.85, 0.3), 22)
	# Visuals: golden barrier, zero damage, brief slow motion, camera shake.
	_spawn_fx(Vector2.RIGHT, 58.0, PI, Color(1.0, 0.82, 0.25), 0.55)
	_spawn_fx(Vector2.RIGHT, 84.0, PI, Color(0.5, 0.75, 1.0), 0.4)
	Mob.float_text(_world(), at, "RAMPART  0", Color(1.0, 0.9, 0.4), 26)
	_shake(6.0, 0.25)
	_slowmo(0.25, 0.35)
	SystemInterface.play_sfx(self, "rampart")
	rampart_triggered.emit({"raw": raw, "defense": def, "reflected": reflected,
		"attacker": attacker, "lethal": lethal})


func _slowmo(time_scale: float, real_seconds: float) -> void:
	if _slowmo_active:
		return
	_slowmo_active = true
	Engine.time_scale = time_scale
	# timer args: process_always, process_in_physics, ignore_time_scale
	await get_tree().create_timer(real_seconds, true, false, true).timeout
	Engine.time_scale = 1.0
	_slowmo_active = false


func _defeated() -> void:
	_alive = false
	_dash_t = 0.0
	_guarding = false
	_risk_t = 0.0
	_risk_bonus = 0.0
	queue_redraw()
	_player.set_physics_process(false)
	# Death costs a tenth of the purse: the raid has stakes now.
	_death_gold_lost = SaveManager.take_gold(int(round(float(SaveManager.get_gold()) * 0.1)))
	if _is_restart_area():
		_show_defeat_hud()
		return
	_banner("DEFEATED", Color(1.0, 0.35, 0.3), 2.0)
	get_tree().create_timer(2.0).timeout.connect(_respawn)


func _is_restart_area() -> bool:
	var scene := get_tree().current_scene
	if scene == null:
		return false
	return scene.scene_file_path in RESTART_SCENES


func _show_defeat_hud() -> void:
	input_locked = true
	var layer := CanvasLayer.new()
	layer.name = "DefeatHUD"
	layer.layer = 80
	add_child(layer)

	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.06, 0.01, 0.02, 0.0)
	layer.add_child(bg)
	var tw := create_tween()
	tw.tween_property(bg, "color:a", 0.80, 0.35)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -230.0
	panel.offset_top = -115.0
	panel.offset_right = 230.0
	panel.offset_bottom = 115.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.015, 0.045, 0.085, 0.96)
	sb.border_color = Color(0.92, 0.25, 0.30, 0.95)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 24.0
	sb.content_margin_right = 24.0
	sb.content_margin_top = 20.0
	sb.content_margin_bottom = 20.0
	panel.add_theme_stylebox_override("panel", sb)
	layer.add_child(panel)

	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)

	var title := Label.new()
	title.text = "YOU DIED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 36)
	title.add_theme_color_override("font_color", Color(1.0, 0.32, 0.32))
	box.add_child(title)

	var info := Label.new()
	var msg := "You fell in battle. Restarting area..."
	if _death_gold_lost > 0:
		msg += "\n-%d gold lost." % _death_gold_lost
	info.text = msg
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.add_theme_font_size_override("font_size", 16)
	info.add_theme_color_override("font_color", Color(0.88, 0.92, 0.96))
	box.add_child(info)

	var btn := Button.new()
	btn.text = "RESTART AREA"
	btn.custom_minimum_size = Vector2(180.0, 40.0)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var btn_sb := StyleBoxFlat.new()
	btn_sb.bg_color = Color(0.10, 0.22, 0.36, 0.95)
	btn_sb.border_color = Color(0.18, 0.78, 1.0, 0.95)
	btn_sb.set_border_width_all(2)
	btn_sb.set_corner_radius_all(5)
	btn.add_theme_stylebox_override("normal", btn_sb)
	btn.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	btn.pressed.connect(_restart_area)
	box.add_child(btn)

	get_tree().create_timer(2.2).timeout.connect(_restart_area)


func _restart_area() -> void:
	if not is_inside_tree() or _alive:
		return
	hp = max_hp
	_cd["rampart"] = 0.0
	_death_gold_lost = 0
	_alive = true
	input_locked = false
	SaveManager.save_game()
	get_tree().reload_current_scene()


func _respawn() -> void:
	if not is_inside_tree():
		return
	_player.global_position = respawn_position
	hp = max_hp
	_invuln = 1.5
	_since_hit = 99.0
	_cd["rampart"] = 0.0
	_alive = true
	SaveManager.save_game()
	_player.set_physics_process(true)
	var text := "The road spares you this time."
	if _death_gold_lost > 0:
		text += "\n-%d gold lost in the dark." % _death_gold_lost
	_death_gold_lost = 0
	_banner(text, Color(0.85, 0.96, 0.8), 2.5)


## Connected to every monster's "died" signal by every area script.
func on_mob_died(mob: Node) -> void:
	Codex.add_kill(str(mob.get("mob_name")))
	gain_exp(int(mob.get("exp_reward")))


func exp_needed() -> int:
	return 50 + (level - 1) * 40


func gain_exp(amount: int) -> void:
	exp_points += amount
	exp_gained.emit(amount)
	Mob.float_text(_world(), _player.global_position + Vector2(0.0, -62.0),
		"+%d EXP" % amount, Color(0.55, 0.75, 1.0), 20)
	while exp_points >= exp_needed():
		exp_points -= exp_needed()
		_level_up()
	SaveManager.save_game()


func _level_up() -> void:
	level += 1
	max_hp += LEVEL_HP_GAIN
	base_damage += LEVEL_DAMAGE_GAIN
	hp = max_hp
	var text := "LEVEL UP!   Lv %d\n+%d max HP   +%d damage" % [level, LEVEL_HP_GAIN, LEVEL_DAMAGE_GAIN]
	if level == SLAM_UNLOCK_LEVEL:
		text += "\nGround Slam unlocked - press %s" % SystemInterface.key_label(&"skill_slam")
	_banner(text, Color(1.0, 0.85, 0.35), 3.0)
	_shake(4.0, 0.2)
	leveled_up.emit(level)
	SaveManager.save_game()


func add_item(id: String, count: int = 1) -> void:
	inventory[id] = int(inventory.get(id, 0)) + count
	item_picked.emit(id)
	SaveManager.save_game()


# ---------------------------------------------------------------------------
# Visual effects
# ---------------------------------------------------------------------------

class ArcFx extends Node2D:
	var angle := 0.0
	var half := 1.0
	var reach := 80.0
	var color := Color.WHITE
	var p := 0.0:
		set(value):
			p = value
			queue_redraw()

	func _draw() -> void:
		var fade := 1.0 - p
		var r := reach * (0.55 + 0.45 * minf(1.0, p * 3.0))
		if half >= PI - 0.01:
			draw_circle(Vector2.ZERO, r, Color(color.r, color.g, color.b, fade * 0.18))
			draw_arc(Vector2.ZERO, r, 0.0, TAU, 48, Color(color.r, color.g, color.b, fade), 6.0)
			return
		var pts := PackedVector2Array([Vector2.ZERO])
		for i in 17:
			var a := angle - half + (half * 2.0) * float(i) / 16.0
			pts.append(Vector2.from_angle(a) * r)
		draw_colored_polygon(pts, Color(color.r, color.g, color.b, fade * 0.35))
		draw_arc(Vector2.ZERO, r, angle - half, angle + half, 20, Color(color.r, color.g, color.b, fade), 5.0)


func _spawn_fx(dir: Vector2, reach: float, half: float, color: Color, duration: float) -> void:
	var fx := ArcFx.new()
	fx.angle = dir.angle()
	fx.half = half
	fx.reach = reach
	fx.color = color
	add_child(fx)
	var t := fx.create_tween()
	t.tween_property(fx, "p", 1.0, duration)
	t.tween_callback(fx.queue_free)


# ---------------------------------------------------------------------------
# HUD
# ---------------------------------------------------------------------------

func _box(bg: Color, border: Color, border_w: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	return sb


func _make_label(size: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 5)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _make_bar(fill: Color, size: Vector2) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size = size
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.1, 0.1, 0.13, 0.9)
	bg.set_corner_radius_all(4)
	var fg := StyleBoxFlat.new()
	fg.bg_color = fill
	fg.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fg)
	return bar


func _build_slot(key: String, title: String, icon_tex: Texture2D = null) -> Dictionary:
	var root := Control.new()
	root.custom_minimum_size = SLOT_SIZE
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bg := Panel.new()
	bg.add_theme_stylebox_override("panel", _box(Color(0.06, 0.06, 0.1, 0.85), Color(0.8, 0.65, 0.3, 0.9), 2))
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	if icon_tex != null:
		var icon := TextureRect.new()
		icon.texture = icon_tex
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.position = Vector2((SLOT_SIZE.x - 32.0) * 0.5, 4.0)
		icon.size = Vector2(32.0, 32.0)
		root.add_child(icon)

	var cover := ColorRect.new()
	cover.color = Color(0.0, 0.0, 0.0, 0.65)
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover.size = Vector2(SLOT_SIZE.x, 0.0)
	root.add_child(cover)

	var label := _make_label(12 if icon_tex != null else 14, Color(1, 1, 1))
	if icon_tex != null:
		label.text = "[%s]\n%s" % [key, title]
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		root.add_child(label)
		label.position = Vector2(2.0, 36.0)
		label.size = Vector2(SLOT_SIZE.x - 4.0, 36.0)
	else:
		label.text = "[%s]\n%s" % [key, title]
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		root.add_child(label)
		label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	return {"root": root, "cover": cover, "label": label, "key": key, "title": title}


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.layer = 21
	add_child(_hud)

	# Top-left status panel.
	var panel := PanelContainer.new()
	panel.position = Vector2(20.0, 20.0)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _box(Color(0.05, 0.05, 0.08, 0.72), Color(0.18, 0.78, 1.0, 0.9), 2))   # System cyan
	_hud.add_child(panel)
	hud_panel = panel
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)

	_lvl_label = _make_label(18, Color(1.0, 0.9, 0.6))
	box.add_child(_lvl_label)

	_hp_bar = _make_bar(Color(0.78, 0.2, 0.22), Vector2(260.0, 20.0))
	box.add_child(_hp_bar)
	_hp_label = _make_label(14, Color.WHITE)
	_hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hp_bar.add_child(_hp_label)
	_hp_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_exp_bar = _make_bar(Color(0.35, 0.58, 1.0), Vector2(260.0, 14.0))
	box.add_child(_exp_bar)
	_exp_label = _make_label(11, Color.WHITE)
	_exp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_exp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_exp_bar.add_child(_exp_label)
	_exp_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_inv_label = _make_label(14, Color(0.9, 0.95, 0.9))
	_inv_label.custom_minimum_size = Vector2(260.0, 0.0)
	_inv_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_inv_label)

	# Bottom-centre skill bar.
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slots["swing"] = _build_slot("J", "Heavy Swing", SKILL_ICONS["swing"])
	_slots["bash"] = _build_slot("F", "Shield Bash", SKILL_ICONS["bash"])
	_slots["slam"] = _build_slot("G", "Ground Slam", SKILL_ICONS["slam"])
	_slots["risk"] = _build_slot("R", "Risk", SKILL_ICONS["risk"])
	_slots["guard"] = _build_slot("Shift", "Guard", SKILL_ICONS["guard"])
	_slots["potion"] = _build_slot("H", "Potion")
	for id in ["swing", "bash", "slam", "risk", "guard", "potion"]:
		bar.add_child(_slots[id]["root"])
	_hud.add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE)
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bar.offset_top = -16.0 - SLOT_SIZE.y
	bar.offset_bottom = -16.0

	# Centre banner (level up, defeat).
	_banner_label = _make_label(32, Color.WHITE)
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.add_theme_constant_override("outline_size", 10)
	_banner_label.modulate.a = 0.0
	_hud.add_child(_banner_label)
	_banner_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE)
	_banner_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner_label.offset_top = 150.0


func _banner(text: String, color: Color, seconds: float) -> void:
	if _banner_label == null:
		return
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_label.text = text
	_banner_label.add_theme_color_override("font_color", color)
	_banner_label.modulate.a = 0.0
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner_label, "modulate:a", 1.0, 0.25)
	_banner_tween.tween_interval(seconds)
	_banner_tween.tween_property(_banner_label, "modulate:a", 0.0, 0.8)


## Risk slot: locked, cooling down, or showing the live buff and its bonus.
func _refresh_risk_slot() -> void:
	var slot: Dictionary = _slots["risk"]
	var cover: ColorRect = slot["cover"]
	var label: Label = slot["label"]
	if level < RISK_UNLOCK_LEVEL:
		cover.size = Vector2(SLOT_SIZE.x, SLOT_SIZE.y)
		label.text = "[R]\nRisk Lv%d" % RISK_UNLOCK_LEVEL
	elif _risk_t > 0.0:
		cover.size = Vector2(SLOT_SIZE.x, SLOT_SIZE.y * clampf(_risk_t / RISK_DURATION, 0.0, 1.0))
		label.text = "[R]\n+%d%%" % int(round(_risk_bonus * 100.0))
	else:
		cover.size = Vector2(SLOT_SIZE.x, SLOT_SIZE.y * clampf(float(_cd["risk"]) / RISK_CD, 0.0, 1.0))
		label.text = "[R]\nRisk"


func _set_cooldown(slot_id: String, total: float, locked: bool) -> void:
	var slot: Dictionary = _slots[slot_id]
	var cover: ColorRect = slot["cover"]
	var label: Label = slot["label"]
	var remaining := 0.0
	if _cd.has(slot_id):
		remaining = float(_cd[slot_id])
	var frac := 0.0
	if locked:
		frac = 1.0
		label.text = "[%s]\nLocked Lv%d" % [slot["key"], SLAM_UNLOCK_LEVEL]
	else:
		frac = clampf(remaining / total, 0.0, 1.0)
		label.text = "[%s]\n%s" % [slot["key"], slot["title"]]
	cover.size = Vector2(SLOT_SIZE.x, SLOT_SIZE.y * frac)


## Keeps the existing PlayerStatusHUD (and the Skill Tree's level check) in step.
func _sync_status_hud() -> void:
	var key := Vector3i(hp, max_hp, level)
	if key == _hud_sync:
		return
	_hud_sync = key
	for h in get_tree().get_nodes_in_group("player_status_hud"):
		h.call("set_hp", float(hp), float(max_hp))
		h.call("set_player_level", level)


func _refresh_hud() -> void:
	if _hud == null:
		return
	_sync_status_hud()
	_lvl_label.text = "Heavy Knight   Lv %d" % level
	_hp_bar.max_value = max_hp
	_hp_bar.value = hp
	_hp_label.text = "%d / %d" % [hp, max_hp]
	_exp_bar.max_value = exp_needed()
	_exp_bar.value = exp_points
	_exp_label.text = "EXP %d / %d" % [exp_points, exp_needed()]

	var parts: PackedStringArray = []
	for id in inventory.keys():
		var n := int(inventory[id])
		if n > 0:
			parts.append("%s x%d" % [LootDrop.display_name(str(id)), n])
	_inv_label.text = "Items: " + (", ".join(parts) if not parts.is_empty() else "none yet")

	var swing_slot: Dictionary = _slots["swing"]
	if not has_sword():
		(swing_slot["cover"] as ColorRect).size = SLOT_SIZE
		(swing_slot["label"] as Label).text = "[J]\nEquip Sword"
	else:
		_set_cooldown("swing", SWING_CD, false)
	_set_cooldown("bash", BASH_CD, false)
	_set_cooldown("slam", SLAM_CD, level < SLAM_UNLOCK_LEVEL)
	_refresh_risk_slot()

	var guard_slot: Dictionary = _slots["guard"]
	var guard_cover: ColorRect = guard_slot["cover"]
	var guard_label: Label = guard_slot["label"]
	if not has_shield():
		guard_cover.size = SLOT_SIZE
		guard_label.text = "[Shift]\nEquip Shield"
	else:
		guard_cover.size = Vector2(SLOT_SIZE.x, 0.0)
		guard_label.text = "[Shift]\nGuard"
	var potion_slot: Dictionary = _slots["potion"]
	var potion_label: Label = potion_slot["label"]
	potion_label.text = "[H]\nPotion x%d" % int(inventory.get("health_potion", 0))
	var potion_cover: ColorRect = potion_slot["cover"]
	potion_cover.size = Vector2(SLOT_SIZE.x, SLOT_SIZE.y if int(inventory.get("health_potion", 0)) <= 0 else 0.0)
