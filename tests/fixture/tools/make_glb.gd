extends SceneTree
## Writes a rigged GLB with animations, with the defects AI library clips have: the root bone carries a
## 1.2 scale and "walk" drifts 2 m forward. Used by tests/fake-higgsfield.py.
##   godot --headless --path <fixture> -s res://tools/make_glb.gd -- <out.glb> <clip> [<clip> ...]


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var root := Node3D.new()
	root.name = "Armature"
	var skeleton := Skeleton3D.new()
	skeleton.name = "Skeleton3D"
	root.add_child(skeleton)
	skeleton.owner = root
	for b in ["Hips", "LeftFoot", "RightFoot"]:
		skeleton.add_bone(b)
	skeleton.set_bone_parent(1, 0)
	skeleton.set_bone_parent(2, 0)
	skeleton.set_bone_rest(0, Transform3D(Basis(), Vector3(0, 1, 0)))
	skeleton.set_bone_rest(1, Transform3D(Basis(), Vector3(-0.15, -0.9, 0)))
	skeleton.set_bone_rest(2, Transform3D(Basis(), Vector3(0.15, -0.9, 0)))
	skeleton.reset_bone_poses()
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for part in [[0, Vector3(0, 1.2, 0), Vector3(0.6, 1.0, 0.4)], [1, Vector3(-0.15, 0.1, 0), Vector3(0.2, 0.2, 0.4)], [2, Vector3(0.15, 0.1, 0), Vector3(0.2, 0.2, 0.4)]]:
		var box := BoxMesh.new()
		box.size = part[2]
		var a := box.get_mesh_arrays()
		for i in a[Mesh.ARRAY_INDEX]:
			tool.set_bones(PackedInt32Array([part[0], 0, 0, 0]))
			tool.set_weights(PackedFloat32Array([1, 0, 0, 0]))
			tool.set_normal(a[Mesh.ARRAY_NORMAL][i])
			tool.add_vertex(a[Mesh.ARRAY_VERTEX][i] + part[1])
	var mesh := MeshInstance3D.new()
	mesh.name = "Body"
	mesh.mesh = tool.commit()
	var red := StandardMaterial3D.new()
	red.albedo_color = Color.INDIAN_RED
	mesh.mesh.surface_set_material(0, red)
	skeleton.add_child(mesh)
	mesh.owner = root
	mesh.skeleton = ^".."
	mesh.skin = skeleton.create_skin_from_rest_transforms()
	if args.size() > 1:
		var library := AnimationLibrary.new()
		for i in range(1, args.size()):
			library.add_animation(args[i], _clip(args[i].containsn("walk")))
		var player := AnimationPlayer.new()
		player.name = "AnimationPlayer"
		root.add_child(player)
		player.owner = root
		player.add_animation_library(&"", library)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	doc.append_from_scene(root, state)
	quit(doc.write_to_filesystem(state, args[0]))


func _clip(drifts: bool) -> Animation:
	var anim := Animation.new()
	anim.length = 1.0
	var hips := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(hips, ^"Skeleton3D:Hips")
	var size := anim.add_track(Animation.TYPE_SCALE_3D)
	anim.track_set_path(size, ^"Skeleton3D:Hips")
	for k in 5:
		anim.position_track_insert_key(hips, k * 0.25, Vector3(0, 1.2, k * 0.5 if drifts else 0.0))
		anim.scale_track_insert_key(size, k * 0.25, Vector3.ONE * 1.2)
	for side in 2:
		var foot := anim.add_track(Animation.TYPE_POSITION_3D)
		anim.track_set_path(foot, NodePath("Skeleton3D:" + ["LeftFoot", "RightFoot"][side]))
		for k in 5:
			anim.position_track_insert_key(foot, k * 0.25, Vector3(-0.15 + 0.3 * side, -0.9, 0.3 * cos((k * 0.5 + side) * PI)))
	return anim
