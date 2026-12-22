class_name HarnessInput
extends RefCounted
## Synthetic input. Goes through Input.parse_input_event, so both polling (Input.is_action_pressed)
## and callbacks (_input, _unhandled_input, UI focus) see it, exactly like a real device.
## Call it from the start of a physics tick (after `await get_tree().physics_frame`). In that same tick
## the game sees is_action_pressed, _input and _unhandled_input; is_action_just_pressed reaches
## _physics_process one tick later (Godot 4.7), so a test waits two ticks after a press.


static func action(name: StringName, pressed: bool, strength := 1.0) -> void:
	if not InputMap.has_action(name):
		push_error("harness input: action '%s' is not in the InputMap" % name)
		return
	var e := InputEventAction.new()
	e.action = name
	e.pressed = pressed
	e.strength = strength if pressed else 0.0
	_send(e)


static func key(keycode: Key, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = keycode
	e.physical_keycode = keycode
	e.pressed = pressed
	_send(e)


static func mouse_move(relative: Vector2, position := Vector2.ZERO) -> void:
	var e := InputEventMouseMotion.new()
	e.relative = relative
	e.screen_relative = relative
	e.position = position
	e.global_position = position
	_send(e)


static func mouse_button(position: Vector2, pressed: bool, button := MOUSE_BUTTON_LEFT) -> void:
	var e := InputEventMouseButton.new()
	e.position = position
	e.global_position = position
	e.button_index = button
	e.pressed = pressed
	_send(e)


static func release_all() -> void:
	for a in InputMap.get_actions():
		if Input.is_action_pressed(a):
			action(a, false)


static func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
