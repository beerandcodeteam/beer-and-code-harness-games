class_name Player2D
extends CharacterBody2D

const SPEED := 220.0
const JUMP := 420.0
const GRAVITY := 1200.0

var good := true
var anim_state := "idle"
var _phase := 0.0
var _visual := Node2D.new()
var _leg := ColorRect.new()
var _camera := Camera2D.new()


func _ready() -> void:
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	shape.shape.size = Vector2(24, 48)
	add_child(shape)
	_visual.name = "Visual"
	add_child(_visual)
	var body := ColorRect.new()
	body.size = Vector2(24, 34)
	body.position = Vector2(-12, -24)
	body.color = Color.ORANGE
	_visual.add_child(body)
	var hip := Node2D.new()
	hip.position = Vector2(0, 10)
	_visual.add_child(hip)
	_leg.size = Vector2(8, 14)
	_leg.color = Color.RED
	hip.add_child(_leg)
	_camera.position_smoothing_enabled = good
	_camera.position_smoothing_speed = 8.0
	add_child(_camera)


func _physics_process(delta: float) -> void:
	var want := Input.get_axis("move_left", "move_right") * SPEED
	velocity.x = move_toward(velocity.x, want, (2400.0 if good else 160.0) * delta)
	velocity.y += GRAVITY * delta
	if is_on_floor() and Input.is_action_just_pressed("jump"):
		velocity.y = -JUMP
	move_and_slide()
	if not is_on_floor():
		anim_state = "jump"
	else:
		anim_state = "run" if absf(velocity.x) > 10.0 else "idle"


func _process(delta: float) -> void:
	if not good:
		_camera.offset.x = 4.0 if Engine.get_process_frames() % 2 == 0 else -4.0
		return
	_phase += delta * (12.0 if anim_state == "run" else 3.0)
	_visual.get_child(1).rotation = sin(_phase) * (0.8 if anim_state == "run" else 0.05)
	_visual.scale.y = 1.0 + sin(_phase) * 0.04
