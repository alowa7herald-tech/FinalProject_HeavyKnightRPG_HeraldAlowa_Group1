extends Node2D
## A dungeon door. Walk up and press Interact to open it.
##
## The door stays open while the knight is standing in the doorway and closes
## behind them. It can always be opened again: a door that only worked once
## could seal a player out of the room behind it.

@onready var door_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var door_collision: CollisionShape2D = $StaticBody2D/CollisionShape2D
@onready var interaction_area: Area2D = $Area2D

var player_in_range := false
var is_opening := false
var is_closing := false
var is_open := false
var _prompt: InteractPrompt
var _close_seq := 0


func _ready() -> void:
	door_sprite.play("open")
	door_sprite.stop()
	door_sprite.frame = 0

	door_collision.disabled = false

	interaction_area.body_entered.connect(_on_body_entered)
	interaction_area.body_exited.connect(_on_body_exited)

	door_sprite.animation_finished.connect(_on_animation_finished)

	# The door art is at local (110, 55); the hint sits above the lintel.
	_prompt = InteractPrompt.new()
	_prompt.position = Vector2(110.0, -24.0)
	add_child(_prompt)


func _process(_delta: float) -> void:
	if _prompt != null:
		_prompt.show_for(player_in_range and not is_open and not is_opening and not is_closing, "Open Door")
	if player_in_range and not is_open and not is_opening and not is_closing:
		if Input.is_action_just_pressed("interact") and not InteractPrompt.ui_blocks_interaction(get_tree()):
			open_door()


func open_door() -> void:
	if is_open or is_opening or is_closing:
		return
	is_opening = true
	SystemInterface.play_sfx(self, "door_open")
	door_sprite.play("open")


func close_door() -> void:
	if not is_open or is_closing:
		return
	is_closing = true
	SystemInterface.play_sfx(self, "door_open", -7.0, 0.82)
	door_sprite.play("close")


func _on_animation_finished() -> void:
	if door_sprite.animation == "open":
		is_opening = false
		is_open = true
		door_collision.set_deferred("disabled", true)
		_wait_then_close()
	elif door_sprite.animation == "close":
		is_closing = false
		is_open = false
		door_collision.set_deferred("disabled", false)


## Closes only after the knight has stepped out of the doorway, so the door can
## never re-enable its collision on top of the player.
func _wait_then_close() -> void:
	_close_seq += 1
	var seq := _close_seq
	await get_tree().create_timer(0.5).timeout
	while is_inside_tree() and player_in_range:
		await get_tree().create_timer(0.2).timeout
	if seq != _close_seq or not is_inside_tree() or not is_open:
		return
	close_door()


func _on_body_entered(body: Node2D) -> void:
	if body.name == "Player":
		player_in_range = true


func _on_body_exited(body: Node2D) -> void:
	if body.name == "Player":
		player_in_range = false
