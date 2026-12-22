class_name Player3D
extends CharacterBody3D

const SPEED := 4.0

var good := true
var anim_state := "idle"
var camera := Camera3D.new()
var _skeleton := Skeleton3D.new()
var _phase := 0.0


func _ready() -> void:
	var shape := CollisionShape3D.new()
	shape.shape = CapsuleShape3D.new()
	shape.position.y = 1.0
	add_child(shape)
	var visual := Node3D.new()
	visual.name = "Visual"
	add_child(visual)
	visual.add_child(_skeleton)
	for b in ["Hips", "LeftFoot", "RightFoot"]:
		_skeleton.add_bone(b)
	_skeleton.set_bone_parent(1, 0)
	_skeleton.set_bone_parent(2, 0)
	for b in 3:
		var attach := BoneAttachment3D.new()
		attach.bone_name = _skeleton.get_bone_name(b)
		_skeleton.add_child(attach)
		var mesh := MeshInstance3D.new()
		mesh.mesh = BoxMesh.new()
		mesh.mesh.size = Vector3(0.5, 0.9, 0.35) if b == 0 else Vector3(0.18, 0.12, 0.3)
		attach.add_child(mesh)
	_pose(0.0)
	camera.top_level = true
	add_child(camera)
	camera.global_position = Vector3(0, 2.5, 5)


func _physics_process(delta: float) -> void:
	var stick := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var want := Vector3(stick.x, 0, stick.y) * SPEED
	velocity.x = move_toward(velocity.x, want.x, 30.0 * delta)
	velocity.z = move_toward(velocity.z, want.z, 30.0 * delta)
	velocity.y -= 20.0 * delta
	move_and_slide()
	anim_state = "run" if Vector2(velocity.x, velocity.z).length() > 0.2 else "idle"


func _process(delta: float) -> void:
	var speed := Vector2(velocity.x, velocity.z).length()
	# one full cycle covers 4 x 0.3 m: the planted foot goes back exactly as fast as the body goes forward
	_phase = fposmod(_phase + delta * (speed / 1.2 if good else 0.4), 1.0)
	_pose(_phase if speed > 0.2 or not good else 0.0)
	camera.global_position = camera.global_position.lerp(global_position + Vector3(0, 2.5, 5), 1.0 - exp(-10.0 * delta))
	camera.rotation_degrees.x = -15.0


func _pose(phase: float) -> void:
	_skeleton.set_bone_pose_position(0, Vector3(0, 1.0 + 0.03 * sin(phase * TAU * 2.0), 0))
	for side in 2:
		var p := fposmod(phase + side * 0.5, 1.0)
		var z := 0.0
		var y := 0.0
		if p < 0.5:  # stance: slides back under the body (running towards -z)
			z = lerpf(-0.3, 0.3, p * 2.0)
		else:
			z = lerpf(0.3, -0.3, p * 2.0 - 1.0)
			y = 0.25 * sin((p - 0.5) * TAU)
		_skeleton.set_bone_pose_position(1 + side, Vector3(-0.15 + side * 0.3, y - 0.94 - 0.03 * sin(phase * TAU * 2.0), z))
