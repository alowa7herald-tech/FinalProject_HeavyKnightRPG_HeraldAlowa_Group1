class_name LootDrop
extends Node2D
## An item lying on the ground. Walk near it and it flies to the prince.
## To add a new item: add an entry to ITEMS, then list its id in a monster's
## "drops" (see mob.gd). Potions are the only usable item for now (H key).

const FOOT := 34.0

const ITEMS := {
	"slime_gel": {"name": "Slime Gel", "color": Color(0.5, 0.95, 0.55), "shape": "drop"},
	"iron_scrap": {"name": "Iron Scrap", "color": Color(0.75, 0.8, 0.9), "shape": "square"},
	"health_potion": {"name": "Health Potion", "color": Color(0.95, 0.3, 0.4), "shape": "flask"},
	"frog_leg": {"name": "Frog Leg", "color": Color(0.55, 0.85, 0.35), "shape": "drop"},
	"ghoul_fang": {"name": "Ghoul Fang", "color": Color(0.88, 0.84, 0.72), "shape": "square"},
	"grave_dust": {"name": "Grave Dust", "color": Color(0.62, 0.64, 0.72), "shape": "drop"},
	"tin_gear": {"name": "Tin Gear", "color": Color(0.7, 0.74, 0.8), "shape": "square"},
	"dream_shard": {"name": "Dream Shard", "color": Color(0.72, 0.58, 1.0), "shape": "drop"},
	"playbox_die": {"name": "Playbox Die", "color": Color(0.95, 0.88, 0.7), "shape": "square"},
}

var item_id: String = "slime_gel"

var _vel := Vector2.ZERO
var _age := 0.0
var _t := 0.0
var _taken := false
var _combat = null


static func spawn(parent: Node, pos: Vector2, id: String) -> LootDrop:
	var drop := LootDrop.new()
	drop.item_id = id
	parent.add_child(drop)
	drop.global_position = pos
	drop._vel = Vector2.from_angle(randf() * TAU) * randf_range(60.0, 130.0)
	return drop


static func display_name(id: String) -> String:
	var def: Dictionary = ITEMS.get(id, {})
	return str(def.get("name", id))


func _ready() -> void:
	add_to_group(&"loot_drop")   # objective guide finds the nearest drop
	_t = randf() * 6.0


func _process(delta: float) -> void:
	if _taken:
		return
	_age += delta
	_t += delta

	if _vel.length() > 4.0:
		global_position += _vel * delta
		_vel = _vel.move_toward(Vector2.ZERO, 300.0 * delta)

	if _combat == null or not is_instance_valid(_combat):
		_combat = get_tree().get_first_node_in_group("knight_combat")
	if _combat != null and _age > 0.5 and _combat.is_alive():
		var target := _combat.get_parent() as Node2D
		if target != null:
			var to := target.global_position - global_position
			var d := to.length()
			if d < 20.0:
				_pickup()
				return
			if d < 90.0:
				global_position += to.normalized() * minf(280.0 * delta, d)

	if _age > 60.0:
		modulate.a = 0.4 + 0.6 * absf(sin(_age * 8.0))
	if _age > 75.0:
		queue_free()
	queue_redraw()


func _pickup() -> void:
	_taken = true
	SystemInterface.play_sfx(self, "pickup", -2.0, randf_range(0.98, 1.05))
	_combat.add_item(item_id, 1)
	InventoryManager.add_loot_item(item_id, 1)
	var def: Dictionary = ITEMS.get(item_id, {})
	Mob.float_text(get_parent(), global_position + Vector2(0.0, -6.0),
		"+ " + display_name(item_id), def.get("color", Color.WHITE), 18)
	queue_free()


func _draw() -> void:
	var def: Dictionary = ITEMS.get(item_id, {})
	var col: Color = def.get("color", Color.WHITE)
	var shape := str(def.get("shape", "drop"))
	var ground_y := FOOT - 6.0
	var bob := sin(_t * 4.0) * 3.0
	var c := Vector2(0.0, ground_y - 8.0 + bob)

	# Shadow + glow so it is easy to spot in the grass.
	draw_circle(Vector2(0.0, ground_y), 6.0, Color(0, 0, 0, 0.25))
	draw_circle(c, 13.0 + sin(_t * 3.0) * 2.0, Color(col.r, col.g, col.b, 0.22))

	match shape:
		"square":
			draw_set_transform(c, _t * 1.5, Vector2.ONE)
			draw_rect(Rect2(-5.0, -5.0, 10.0, 10.0), col)
			draw_rect(Rect2(-5.0, -5.0, 10.0, 10.0), col.darkened(0.5), false, 1.5)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		"flask":
			draw_rect(Rect2(c.x - 2.5, c.y - 9.0, 5.0, 6.0), Color(0.85, 0.9, 0.95))
			draw_circle(c + Vector2(0.0, 1.0), 6.5, col)
			draw_circle(c + Vector2(-2.0, -1.0), 1.8, Color(1, 1, 1, 0.6))
		_:
			draw_circle(c, 6.0, col)
			draw_circle(c + Vector2(-2.0, -2.0), 1.8, Color(1, 1, 1, 0.65))
