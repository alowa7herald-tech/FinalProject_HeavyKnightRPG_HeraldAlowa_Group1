extends Node2D
## A dungeon chest: walk up and press Interact to open it once.

@export var gold_reward: int = 100

@onready var chest_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var chest_collision: CollisionShape2D = $StaticBody2D/CollisionShape2D
@onready var interaction_area: Area2D = $Area2D

var player_in_range := false
var is_opening := false
var is_open := false
var _prompt: InteractPrompt


func _ready() -> void:
	chest_sprite.stop()
	chest_sprite.animation = "open"
	chest_sprite.frame = 0

	chest_collision.disabled = false

	interaction_area.body_entered.connect(_on_body_entered)
	interaction_area.body_exited.connect(_on_body_exited)

	chest_sprite.animation_finished.connect(_on_animation_finished)

	# The chest art is at local (240, 70); float the hint above the lid.
	_prompt = InteractPrompt.new()
	_prompt.position = Vector2(240.0, 28.0)
	add_child(_prompt)


func _process(_delta: float) -> void:
	if _prompt != null:
		_prompt.show_for(player_in_range and not is_open and not is_opening, "Open Chest")
	if player_in_range and not is_open and not is_opening:
		if Input.is_action_just_pressed("interact") and not InteractPrompt.ui_blocks_interaction(get_tree()):
			open_chest()


func open_chest() -> void:
	if is_open or is_opening:
		return
	is_opening = true
	SystemInterface.play_sfx(self, "chest_open")
	chest_sprite.play("open")


func _on_animation_finished() -> void:
	if chest_sprite.animation == "open":
		is_opening = false
		is_open = true
		chest_collision.set_deferred("disabled", true)
		give_reward()


func give_reward() -> void:
	if gold_reward <= 0:
		return
	SaveManager.add_gold(gold_reward)
	SystemInterface.play_sfx(self, "pickup", -1.0, 0.85)


func _on_body_entered(body: Node2D) -> void:
	if body.name == "Player":
		player_in_range = true


func _on_body_exited(body: Node2D) -> void:
	if body.name == "Player":
		player_in_range = false
