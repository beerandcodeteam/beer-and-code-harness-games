class_name GameTest
extends Node
## Base class of every automated test. One file per subject, named test_<subject>.gd:
##   tests/unit/  pure rules, no scene, no frames          (milliseconds)
##   tests/sim/   scenes and physics, simulated frames      (faster than real time)
##   tests/e2e/   a bot plays a whole flow through input    (milestones only)
##
## Each `func test_*()` runs in a fresh instance. Tests may `await`. Time is simulated with
## --fixed-fps, so `await seconds(5)` takes milliseconds. NEVER wait on wall clock
## (OS.delay_msec, Time.get_ticks_msec, threads): it does not advance with the simulation.
## Any script error during a test fails it. Use expect_error() when the error is the point.

## Simulated seconds a single test may take before it is failed as stuck.
var max_sim_seconds := 120.0

var _failures: Array[String] = []
var _expected_errors: Array[String] = []
var _checks := 0


func before_each() -> void:
	pass


func after_each() -> void:
	pass


# ---------------------------------------------------------------- assertions

func check(condition: bool, message := "expected true") -> bool:
	_checks += 1
	if not condition:
		fail(message)
	return condition


func check_eq(got: Variant, want: Variant, message := "") -> bool:
	var same: bool = typeof(got) == typeof(want) or (_is_num(got) and _is_num(want))
	return check(same and got == want, "%sgot %s, want %s" % [_pre(message), var_to_str(got), var_to_str(want)])


func check_ne(got: Variant, other: Variant, message := "") -> bool:
	return check(typeof(got) != typeof(other) or got != other, "%sgot %s, want anything else" % [_pre(message), var_to_str(got)])


func check_near(got: float, want: float, tolerance := 0.01, message := "") -> bool:
	return check(absf(got - want) <= tolerance, "%sgot %f, want %f +- %f" % [_pre(message), got, want, tolerance])


func check_between(got: float, low: float, high: float, message := "") -> bool:
	return check(got >= low and got <= high, "%sgot %f, want %f..%f" % [_pre(message), got, low, high])


func fail(message: String) -> void:
	var where := ""
	for f in get_stack():
		if not String(f.source).begins_with("res://addons/harness/"):
			where = " (%s:%d)" % [f.source, f.line]
			break
	_failures.append(message + where)


## The next errors containing `fragment` are part of the test and do not fail it.
func expect_error(fragment: String) -> void:
	_expected_errors.append(fragment)


# ---------------------------------------------------------------- world

## Instantiates a scene (path or PackedScene) under this test. Freed when the test ends.
func add_scene(scene: Variant) -> Node:
	var packed: PackedScene = load(scene) if scene is String else scene
	if packed == null:
		fail("scene not found: %s" % scene)
		return null
	var node := packed.instantiate()
	add_child(node)
	return node


## Opens a scene as the current scene of the tree, as the running game would.
func open_scene(path: String) -> Node:
	var packed: PackedScene = load(path)
	if packed == null:
		fail("scene not found: %s" % path)
		return null
	var tree := get_tree()
	if tree.current_scene != null:
		tree.current_scene.queue_free()
	var node := packed.instantiate()
	tree.root.add_child(node)
	tree.current_scene = node
	await frames(2)
	return node


# ---------------------------------------------------------------- simulated time

func frames(count := 1) -> void:
	for i in count:
		await get_tree().physics_frame


func seconds(duration: float) -> void:
	await frames(maxi(1, roundi(duration * Engine.physics_ticks_per_second)))


## Waits until condition.call() is true. False when max_seconds of simulated time pass first.
func until(condition: Callable, max_seconds := 5.0) -> bool:
	for i in roundi(max_seconds * Engine.physics_ticks_per_second):
		if condition.call():
			return true
		await get_tree().physics_frame
	return condition.call()


# ---------------------------------------------------------------- input

func press(action: StringName, strength := 1.0) -> void:
	HarnessInput.action(action, true, strength)


func release(action: StringName) -> void:
	HarnessInput.action(action, false)


func tap(action: StringName, hold_frames := 2) -> void:
	await get_tree().physics_frame
	press(action)
	await frames(hold_frames)
	release(action)


func hold(action: StringName, duration: float) -> void:
	await get_tree().physics_frame
	press(action)
	await seconds(duration)
	release(action)


## Clicks the centre of a Control through the viewport, as the mouse would.
func click(control: Control) -> void:
	var at := control.get_global_rect().get_center()
	await get_tree().physics_frame
	HarnessInput.mouse_move(Vector2.ZERO, at)
	HarnessInput.mouse_button(at, true)
	await frames(2)
	HarnessInput.mouse_button(at, false)
	await frames(1)


static func _is_num(v: Variant) -> bool:
	return v is int or v is float


static func _pre(message: String) -> String:
	return "" if message == "" else message + ": "
