extends Node3D
## Third-person room. `good` = false: feet skate and a wall hides the player from the camera.

@export var good := true


func _ready() -> void:
	_box(Vector3(60, 1, 60), Vector3(0, -0.5, 0), Color.DARK_SLATE_GRAY)
	if not good:
		_box(Vector3(60, 4, 0.2), Vector3(0, 2, 2.0), Color.INDIAN_RED)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color.LIGHT_STEEL_BLUE
	add_child(env)
	var p := Player3D.new()
	p.name = "Player"
	p.good = good
	add_child(p)
	var cam := Camera3D.new()
	cam.name = "SideCam"
	cam.position = Vector3(8, 2, 0)
	cam.rotation_degrees = Vector3(0, 90, 0)
	add_child(cam)
	p.camera.make_current()


func _box(size: Vector3, at: Vector3, color: Color) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	mesh.mesh.size = size
	mesh.material_override = StandardMaterial3D.new()
	mesh.material_override.albedo_color = color
	body.add_child(shape)
	body.add_child(mesh)
	body.position = at
	add_child(body)
