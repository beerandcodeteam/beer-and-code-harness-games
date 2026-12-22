extends Node
## Turns the raw AI deliverables into what the game uses, from ArtSource/build.json (written by hfart.py):
##   sprites: one sheet per clip            -> SpriteFrames (.tres) for AnimatedSprite2D
##   models:  rigged GLB + one GLB per clip -> scene (.tscn) with an AnimationPlayer holding every clip by name
## Started by `scripts/gd.sh assets [--preview]`. --preview (needs a display) renders ArtSource/<id>/preview.png
## (turntable) and clips.png (six moments of every clip), which is what the art reviewer looks at.

const Sheet := preload("res://addons/harness/feel_probe.gd")

var _opt := {"build": "", "preview": "", "root": "", "only": ""}
var _sink := HarnessErrorSink.new()
var _bad := 0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		_opt[kv[0]] = kv[1] if kv.size() > 1 else "1"
	OS.add_logger(_sink)
	HarnessPainter.attach(self)
	_main.call_deferred()


func _main() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(_opt.build))
	if not data is Dictionary:
		_problem("build.json is not valid JSON")
	else:
		var only: PackedStringArray = _opt.only.split(",", false)
		for s: Dictionary in data.get("sprites", []):
			if _opt.preview != "":
				if only.is_empty() or only.has(s.id):
					await _preview_sprites(s)
			else:
				_build_sprites(s)
		for m: Dictionary in data.get("models", []):
			if _opt.preview != "":
				if only.is_empty() or only.has(m.id):
					await _preview_model(m)
			elif not m.get("clips", {}).is_empty():
				_build_model(m)
	for e in _sink.take():
		_problem(e)
	OS.remove_logger(_sink)
	get_tree().quit(1 if _bad > 0 else 0)


func _problem(text: String) -> void:
	_bad += 1
	print("[assets] FAIL ", text)


# ---------------------------------------------------------------- 2D

func _build_sprites(s: Dictionary) -> void:
	var frames := SpriteFrames.new()
	frames.remove_animation(&"default")
	var told: Array[String] = []
	for clip: String in s.clips:
		var c: Dictionary = s.clips[clip]
		var sheet: Texture2D = load(c.sheet)
		if sheet == null:
			_problem("%s: sheet missing: %s" % [s.id, c.sheet])
			continue
		var cell := Vector2(sheet.get_width() / float(c.cols), sheet.get_height() / float(c.rows))
		frames.add_animation(clip)
		frames.set_animation_speed(clip, float(c.fps))
		frames.set_animation_loop_mode(clip, SpriteFrames.LOOP_LINEAR if c.loop else SpriteFrames.LOOP_NONE)
		for i in int(c.frames):
			var a := AtlasTexture.new()
			a.atlas = sheet
			a.region = Rect2(Vector2(i % int(c.cols), i / int(c.cols)) * cell, cell)
			a.filter_clip = true
			frames.add_frame(clip, a)
		told.append("%s(%d@%d%s)" % [clip, c.frames, c.fps, " loop" if c.loop else ""])
	var err := ResourceSaver.save(frames, s.target)
	if err != OK:
		_problem("%s: cannot save %s (%d)" % [s.id, s.target, err])
	else:
		print("[assets] %s %s: %s" % [s.id, s.target, " ".join(told)])


func _preview_sprites(s: Dictionary) -> void:
	var frames: SpriteFrames = load(s.target)
	if frames == null:
		_problem("%s: %s not built" % [s.id, s.target])
		return
	var cells: Array[Dictionary] = []
	for clip in frames.get_animation_names():
		var n := frames.get_frame_count(clip)
		for k in 6:
			var i := mini(n - 1, k * n / 6)
			var a: AtlasTexture = frames.get_frame_texture(clip, i)
			var img := a.atlas.get_image()
			if img.is_compressed():
				img.decompress()
			var part := img.get_region(Rect2i(a.region))
			part.convert(Image.FORMAT_RGBA8)
			var back := Image.create(part.get_width(), part.get_height(), false, Image.FORMAT_RGBA8)
			back.fill(Color(0.35, 0.4, 0.45))
			back.blend_rect(part, Rect2i(Vector2i.ZERO, part.get_size()), Vector2i.ZERO)
			back.resize(200, roundi(200.0 * back.get_height() / back.get_width()))
			cells.append({"image": back, "text": "%s %d/%d" % [clip, i + 1, n]})
	await Sheet.sheet(self, cells, 6, "%s/ArtSource/%s/clips.png" % [_opt.root, s.id])
	print("[assets] %s preview: ArtSource/%s/clips.png" % [s.id, s.id])


# ---------------------------------------------------------------- 3D

func _build_model(m: Dictionary) -> void:
	var packed: PackedScene = load(m.model)
	if packed == null:
		_problem("%s: model missing: %s" % [m.id, m.model])
		return
	var model := packed.instantiate()
	model.name = "Model"
	var skeleton := _first(model, "Skeleton3D") as Skeleton3D
	if skeleton == null:
		_problem("%s: %s has no skeleton — generate it again with rigging" % [m.id, m.model])
		model.free()
		return
	var library := AnimationLibrary.new()
	var told: Array[String] = []
	for clip: String in m.clips:
		var c: Dictionary = m.clips[clip]
		var anim := _take_clip(m, clip, c, str(model.get_path_to(skeleton)), skeleton)
		if anim != null:
			library.add_animation(clip, anim)
			told.append("%s(%.1fs%s)" % [clip, anim.length, " loop" if c.loop else ""])
	var lib_path := String(m.target).get_basename() + "_anims.res"
	ResourceSaver.save(library, lib_path)
	library.take_over_path(lib_path)
	var root := Node3D.new()
	root.name = String(m.target).get_file().get_basename().to_pascal_case()
	root.add_child(model)
	model.owner = root
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	root.add_child(player)
	player.owner = root
	player.root_node = ^"../Model"
	player.playback_default_blend_time = 0.15
	player.add_animation_library(&"", library)
	if library.has_animation(&"idle"):
		player.autoplay = "idle"
	var scene := PackedScene.new()
	scene.pack(root)
	var err := ResourceSaver.save(scene, m.target)
	if err != OK:
		_problem("%s: cannot save %s (%d)" % [m.id, m.target, err])
	else:
		print("[assets] %s %s: %d bones, %.2f m tall, %s" % [m.id, m.target, skeleton.get_bone_count(), _bounds(model).size.y, " ".join(told)])
	root.free()


func _take_clip(m: Dictionary, clip: String, c: Dictionary, skeleton_path: String, skeleton: Skeleton3D) -> Animation:
	var packed: PackedScene = load(c.file)
	var source := packed.instantiate() if packed != null else null
	var player := _first(source, "AnimationPlayer") as AnimationPlayer if source != null else null
	if player == null or player.get_animation_list().is_empty():
		_problem("%s: clip %s has no animation in %s" % [m.id, clip, c.file])
		if source != null:
			source.free()
		return null
	var names := player.get_animation_list()
	var pick := names[0]
	if c.has("anim") and String(c.anim) != "":
		if not names.has(c.anim):
			_problem("%s: clip %s: '%s' is not in %s (%s)" % [m.id, clip, c.anim, c.file, ", ".join(names)])
		else:
			pick = c.anim
	else:  # the longest one: exporters add one-frame T-pose clips
		for n in names:
			if player.get_animation(n).length > player.get_animation(pick).length:
				pick = n
	var anim: Animation = player.get_animation(pick).duplicate(true)
	source.free()
	var lost := 0
	for t in range(anim.get_track_count() - 1, -1, -1):
		var bone := anim.track_get_path(t).get_concatenated_subnames()
		if bone == "" or skeleton.find_bone(bone) < 0:
			lost += 1
			anim.remove_track(t)
		else:
			anim.track_set_path(t, NodePath(skeleton_path + ":" + bone))
	if anim.get_track_count() == 0:
		_problem("%s: clip %s animates another skeleton (no bone in common)" % [m.id, clip])
		return null
	anim.loop_mode = Animation.LOOP_LINEAR if c.loop else Animation.LOOP_NONE
	_fix_root(anim, skeleton, bool(c.loop))
	return anim


## AI library clips bake two defects into the root bone: a scale other than 1 (the character grows when the
## clip plays) and, in locomotion loops, forward drift (the body slides ahead and snaps back at the wrap).
func _fix_root(anim: Animation, skeleton: Skeleton3D, loop: bool) -> void:
	var root := skeleton.get_bone_name(0)
	for b in skeleton.get_bone_count():
		if RegEx.create_from_string("(?i)hips|pelvis").search(skeleton.get_bone_name(b)) != null:
			root = skeleton.get_bone_name(b)
			break
	var factor := 1.0
	for t in range(anim.get_track_count() - 1, -1, -1):
		if anim.track_get_path(t).get_concatenated_subnames() == root and anim.track_get_type(t) == Animation.TYPE_SCALE_3D:
			factor = (anim.track_get_key_value(t, 0) as Vector3).y
			anim.remove_track(t)
	for t in anim.get_track_count():
		if anim.track_get_path(t).get_concatenated_subnames() != root or anim.track_get_type(t) != Animation.TYPE_POSITION_3D:
			continue
		var n := anim.track_get_key_count(t)
		var first: Vector3 = anim.track_get_key_value(t, 0)
		var last: Vector3 = anim.track_get_key_value(t, n - 1)
		for k in n:
			var v: Vector3 = anim.track_get_key_value(t, k)
			if loop:
				var drift := (last - first) * (anim.track_get_key_time(t, k) / maxf(anim.length, 0.001))
				v -= drift
			anim.track_set_key_value(t, k, v / factor)


func _preview_model(m: Dictionary) -> void:
	var path: String = m.target if not m.get("clips", {}).is_empty() else m.model
	var packed: PackedScene = load(path)
	if packed == null:
		_problem("%s: %s does not load" % [m.id, path])
		return
	var stage := Node3D.new()
	get_tree().root.add_child(stage)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.35, 0.4, 0.45)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = 0.6
	stage.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -30, 0)
	stage.add_child(sun)
	var node := packed.instantiate() as Node3D
	stage.add_child(node)
	var box := _bounds(node)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = box.size.length() * 1.05
	stage.add_child(camera)
	camera.make_current()
	var turn: Array[Dictionary] = []
	for yaw: float in [0.0, 45.0, 90.0, 180.0]:
		_aim(camera, box, yaw)
		turn.append(await _photo("yaw %d" % yaw))
	await Sheet.sheet(self, turn, 4, "%s/ArtSource/%s/preview.png" % [_opt.root, m.id])
	var player := node.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if player != null and not m.get("clips", {}).is_empty():
		var cells: Array[Dictionary] = []
		_aim(camera, box, 60.0)
		for clip in player.get_animation_list():
			for k in 6:
				player.play(clip, 0.0)
				player.seek(player.get_animation(clip).length * k / 6.0, true)
				player.pause()
				cells.append(await _photo("%s %d/6" % [clip, k + 1]))
		await Sheet.sheet(self, cells, 6, "%s/ArtSource/%s/clips.png" % [_opt.root, m.id])
	stage.queue_free()
	await get_tree().process_frame
	print("[assets] %s preview: ArtSource/%s/" % [m.id, m.id])


func _aim(camera: Camera3D, box: AABB, yaw: float) -> void:
	var center := box.get_center()
	var away := Vector3(0, 0.15, 1).rotated(Vector3.UP, deg_to_rad(yaw)).normalized() * box.size.length() * 3.0
	camera.far = box.size.length() * 8.0
	camera.look_at_from_position(center + away, center)


func _photo(text: String) -> Dictionary:
	for i in 2:
		await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var side := mini(img.get_width(), img.get_height())
	img = img.get_region(Rect2i((img.get_size() - Vector2i(side, side)) / 2, Vector2i(side, side)))
	img.resize(280, 280)
	return {"image": img, "text": text}


static func _first(node: Node, type: String) -> Node:
	if node.is_class(type):
		return node
	var found := node.find_children("*", type, true, false)
	return found[0] if not found.is_empty() else null


static func _bounds(node: Node) -> AABB:
	var box := AABB()
	var first := true
	for v: VisualInstance3D in node.find_children("*", "VisualInstance3D", true, false):
		if v is Light3D:
			continue
		var t := Transform3D.IDENTITY
		var n: Node = v
		while n != null and n != node.get_parent():
			if n is Node3D:
				t = n.transform * t
			n = n.get_parent()
		var b := t * v.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box
