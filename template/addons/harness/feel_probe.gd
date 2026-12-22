extends Node
## Plays a scripted input over a scene, records what the player would see and measures it:
## control response, acceleration, jump arc, animation state, frozen poses, foot sliding, camera jitter.
## The probes (FP-n) are written in .spec/init/game-feel.md; format in docs/FEEL-PROBES.md.
## Started by `scripts/gd.sh feel`, one process per probe:
##   godot --fixed-fps 60 res://addons/harness/feel_probe.tscn -- --spec=<md> --id=FP-1 --out=<dir> [--frames=12]
## Writes <id>.tsv (check, value, limit, PASS|FAIL), <id>.csv (samples), <id>.png (film strip) and
## <id>.zoom.png (the subject up close). Headless runs skip the images.

const FPS := 60.0
const FEET := "(?i)(foot|ankle)"
const NOT_POSE: Array[String] = ["Camera2D", "Camera3D", "SpringArm3D", "CollisionShape2D", "CollisionShape3D",
	"CollisionPolygon2D", "RayCast2D", "RayCast3D", "ShapeCast2D", "ShapeCast3D", "Area2D", "Area3D", "Timer",
	"AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]

var _opt := {"spec": ".spec/init/game-feel.md", "id": "", "out": ".phases/feel", "frames": "12"}
var _sink := HarnessErrorSink.new()
var _probe := {}
var _pending: Array = []
var _mouse: Array = []
var _driver: Object = null
var _running := false
var _k := -1
var _last := 0

# one entry per frame
var _t := PackedFloat32Array()
var _pos: Array[Vector3] = []
var _screen: Array[Vector2] = []
var _visible := PackedByteArray()
var _anim: Array[String] = []
var _frozen := PackedByteArray()
var _bone_delta := PackedFloat32Array()
var _cam: Array[Vector3] = []
var _occluded := PackedByteArray()
var _feet: Array[Array] = []
var _props := {}
var _missing := 0

var _prev_pose := PackedFloat32Array()
var _prev_bones: Array[Quaternion] = []
var _still_frames := 0
var _is_3d := false
var _shots: Array[Dictionary] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1 << 30  # samples after every _process, cameras included
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		_opt[kv[0]] = kv[1] if kv.size() > 1 else "1"
	OS.add_logger(_sink)
	HarnessPainter.attach(self)
	_main.call_deferred()


func _main() -> void:
	var error := _load_probe()
	if error != "":
		_finish([["probe", "", error, false]])
		return
	seed(int(_probe.get("seed", 1)))
	if DisplayServer.get_name() == "headless":
		get_tree().root.size = Vector2i(ProjectSettings.get_setting("display/window/size/viewport_width"),
			ProjectSettings.get_setting("display/window/size/viewport_height"))
	var packed: PackedScene = load(_probe.scene)
	if packed == null:
		_finish([["scene", _probe.scene, "does not load: " + "; ".join(_sink.take()), false]])
		return
	var scene := packed.instantiate()
	get_tree().root.add_child(scene)
	get_tree().current_scene = scene
	for i in roundi(float(_probe.get("warmup", 0.5)) * FPS):
		await get_tree().physics_frame
	if _probe.has("driver"):
		_driver = load(_probe.driver).new()
	for e: Dictionary in _probe.get("input", []):
		_queue(e)
	_pending.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.t < b.t)
	_last = roundi(float(_probe.get("seconds", 3.0)) * FPS)
	get_tree().physics_frame.connect(_on_tick)
	_running = true
	while _k < _last:
		await get_tree().process_frame
	_running = false
	get_tree().physics_frame.disconnect(_on_tick)
	HarnessInput.release_all()
	_write_samples()
	if DisplayServer.get_name() != "headless":
		await _write_strips()
	_finish(_evaluate())


func _load_probe() -> String:
	var text := FileAccess.get_file_as_string(_opt.spec)
	if text == "":
		return "spec not found: %s" % _opt.spec
	var at := RegEx.create_from_string("(?m)^### %s: .*$" % _opt.id).search(text)
	if at == null:
		return "probe %s is not declared in %s" % [_opt.id, _opt.spec]
	var body := text.substr(at.get_end())
	var next := RegEx.create_from_string("(?m)^#{2,3} ").search(body)
	if next != null:
		body = body.left(next.get_start())
	var block := RegEx.create_from_string("(?s)```json\\s*(.*?)```").search(body)
	if block == null:
		return "probe %s has no ```json block" % _opt.id
	var json := JSON.new()
	if json.parse(block.get_string(1)) != OK:
		return "probe %s: invalid JSON at line %d: %s" % [_opt.id, json.get_error_line(), json.get_error_message()]
	if not json.data is Dictionary or not json.data.has("scene"):
		return "probe %s needs a \"scene\"" % _opt.id
	_probe = json.data
	return ""


func _queue(e: Dictionary) -> void:
	var t := float(e.get("t", 0.0))
	if e.has("tap"):
		_pending.append({"t": t, "press": e.tap})
		_pending.append({"t": t + float(e.get("for", 0.05)), "release": e.tap})
	elif e.has("hold"):
		_pending.append({"t": t, "press": e.hold, "strength": e.get("strength", 1.0)})
		_pending.append({"t": t + float(e.get("for", 1.0)), "release": e.hold})
	elif e.has("mouse"):
		var n := maxi(1, roundi(float(e.get("for", 1.0 / FPS)) * FPS))
		var step := Vector2(e.mouse[0], e.mouse[1]) / n
		for i in n:
			_pending.append({"t": t + i / FPS, "motion": step})
	else:
		_pending.append(e)


## Start of a physics tick. See HarnessInput for what the game sees, and when.
func _on_tick() -> void:
	_k += 1
	var now := _k / FPS + 0.0001
	while not _pending.is_empty() and float(_pending[0].t) <= now:
		var e: Dictionary = _pending.pop_front()
		if e.has("press"):
			HarnessInput.action(e.press, true, float(e.get("strength", 1.0)))
		elif e.has("release"):
			HarnessInput.action(e.release, false)
		elif e.has("motion"):
			HarnessInput.mouse_move(e.motion)
	if _driver != null and _driver.has_method("tick"):
		_driver.tick(get_tree(), _k / FPS)


# ---------------------------------------------------------------- sampling

func _process(_delta: float) -> void:
	if not _running or _k < 0 or _t.size() > _k:
		return
	while _t.size() <= _k:
		_sample()


func _sample() -> void:
	_t.append(_t.size() / FPS)
	_sample_properties()
	var s := _find(_probe.get("subject", ""))
	if s == null:
		_missing += 1
		_pos.append(_pos[-1] if not _pos.is_empty() else Vector3.ZERO)
		_screen.append(_screen[-1] if not _screen.is_empty() else Vector2(0.5, 0.5))
		_visible.append(0)
		_anim.append("")
		_frozen.append(0)
		_bone_delta.append(0.0)
		_feet.append([])
		_cam.append(_camera_position())
		_occluded.append(0)
		_capture(Vector2(0.5, 0.5))
		return
	_is_3d = s is Node3D
	var p := Vector3.ZERO
	if s is Node3D:
		p = s.global_position
	elif s is Node2D or s is Control:
		p = Vector3(s.global_position.x, -s.global_position.y, 0.0)  # y up, as in 3D
	_pos.append(p)
	var screen := _screen_position(s)
	_screen.append(screen)
	_visible.append(1 if screen.x > 0.0 and screen.x < 1.0 and screen.y > 0.0 and screen.y < 1.0 and not _behind(s) else 0)
	_cam.append(_camera_position())
	_occluded.append(1 if _is_occluded(s) else 0)
	_anim.append(_anim_state(s))
	_sample_pose(s)
	_capture(screen)


func _find(path: String) -> Node:
	if path == "":
		return null
	if path.begins_with("group:"):
		return get_tree().get_first_node_in_group(path.trim_prefix("group:"))
	if path.begins_with("/root"):
		return get_node_or_null(path)
	var scene := get_tree().current_scene
	return scene.get_node_or_null(path) if scene != null else null


func _visual(s: Node) -> Node:
	var v := s.get_node_or_null(String(_probe.get("visual", "Visual")))
	return v if v != null else s


func _screen_position(s: Node) -> Vector2:
	var size := get_viewport().get_visible_rect().size
	if s is Node3D:
		var c := get_viewport().get_camera_3d()
		if c == null:
			return Vector2(-1, -1)
		return c.unproject_position(s.global_position + Vector3.UP * float(_probe.get("center_height", 0.9))) / size
	if s is CanvasItem:
		return (s.get_canvas_transform() * s.get_global_transform().origin) / size
	return Vector2(0.5, 0.5)


func _behind(s: Node) -> bool:
	var c := get_viewport().get_camera_3d()
	return s is Node3D and (c == null or c.is_position_behind(s.global_position))


func _camera_position() -> Vector3:
	var c3 := get_viewport().get_camera_3d()
	if c3 != null:
		return c3.global_position
	var c2 := get_viewport().get_camera_2d()
	if c2 != null:
		var p := c2.get_screen_center_position()
		return Vector3(p.x, -p.y, 0.0)
	return Vector3.ZERO


func _is_occluded(s: Node) -> bool:
	var c := get_viewport().get_camera_3d()
	if not s is Node3D or c == null:
		return false
	var q := PhysicsRayQueryParameters3D.create(c.global_position,
		s.global_position + Vector3.UP * float(_probe.get("center_height", 0.9)))
	if s is CollisionObject3D:
		q.exclude = [s.get_rid()]
	return not s.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Name of what is playing: state machine node, AnimationPlayer clip or AnimatedSprite2D animation.
## A subject animated by code may expose `anim_state: String`.
func _anim_state(s: Node) -> String:
	if "anim_state" in s:
		return String(s.anim_state)
	for n in s.find_children("*", "AnimationTree", true, false):
		if n.active:
			var playback: Variant = n.get("parameters/playback")
			if playback is AnimationNodeStateMachinePlayback:
				return String(playback.get_current_node())
	for n in s.find_children("*", "AnimatedSprite2D", true, false):
		if n.visible:
			return String(n.animation)
	for n in s.find_children("*", "AnimationPlayer", true, false):
		if n.current_animation != "":
			return String(n.current_animation).get_file()
	return ""


func _sample_pose(s: Node) -> void:
	var pose := PackedFloat32Array()
	var bones: Array[Quaternion] = []
	var feet: Array = []
	_pose_of(_visual(s), _visual(s) != s, pose, bones, feet)
	var delta := 0.0
	if pose.size() == _prev_pose.size():
		for i in pose.size():
			delta = maxf(delta, absf(pose[i] - _prev_pose[i]))
	else:
		delta = 1.0
	_still_frames = _still_frames + 1 if delta < 0.0005 else 0
	# a 12 fps sprite holds each drawing for 5 frames: only a quarter of a second without change is frozen
	_frozen.append(1 if _still_frames >= 15 else 0)
	var turn := 0.0
	if bones.size() == _prev_bones.size():
		for i in bones.size():
			turn = maxf(turn, rad_to_deg(_prev_bones[i].angle_to(bones[i])))
	_bone_delta.append(turn)
	_feet.append(feet)
	_prev_pose = pose
	_prev_bones = bones


func _pose_of(n: Node, own_transform: bool, pose: PackedFloat32Array, bones: Array[Quaternion], feet: Array) -> void:
	if NOT_POSE.any(func(c: String) -> bool: return n.is_class(c)):
		return
	if own_transform:
		if n is Node3D:
			var b: Basis = n.transform.basis
			pose.append_array([b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z,
				n.position.x, n.position.y, n.position.z])
		elif n is Node2D:
			pose.append_array([n.rotation, n.scale.x, n.scale.y, n.skew, n.position.x * 0.02, n.position.y * 0.02])
	if n is AnimatedSprite2D:
		pose.append_array([float(hash(n.animation) % 9973), float(n.frame)])
	elif n is Sprite2D:
		pose.append_array([float(n.frame), n.region_rect.position.x, n.region_rect.position.y,
			float(n.texture.get_rid().get_id() % 9973) if n.texture != null else 0.0])
	elif n is Polygon2D or n is Line2D:
		for p: Vector2 in (n.polygon if n is Polygon2D else n.points):
			pose.append_array([p.x * 0.02, p.y * 0.02])
	elif n is Skeleton3D:
		var foot := RegEx.create_from_string(FEET)
		for b in n.get_bone_count():
			var q: Quaternion = n.get_bone_pose_rotation(b)
			bones.append(q)
			pose.append_array([q.x, q.y, q.z, q.w])
			if foot.search(n.get_bone_name(b)) != null:
				feet.append(n.global_transform * n.get_bone_global_pose(b).origin)
	for c in n.get_children():
		_pose_of(c, true, pose, bones, feet)


func _sample_properties() -> void:
	for i in _probe.get("checks", []).size():
		var c: Dictionary = _probe.checks[i]
		if c.metric != "property":
			continue
		var n := _find(c.get("node", _probe.get("subject", "")))
		if not _props.has(i):
			_props[i] = []
		_props[i].append(n.get_indexed(NodePath(c.property)) if n != null else null)


# ---------------------------------------------------------------- film strips

func _capture(screen: Vector2) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var i := _t.size() - 1
	var n := maxi(1, int(_opt.frames))
	var wanted := false
	if _probe.has("shots"):
		wanted = _probe.shots.any(func(t: float) -> bool: return roundi(t * FPS) == i)
	else:
		wanted = i % maxi(1, _last / n) == 0 and _shots.size() < n
	if not wanted:
		return
	var shot := {"i": i, "screen": screen, "image": null}
	_shots.append(shot)
	RenderingServer.frame_post_draw.connect(func() -> void:
		shot.image = get_viewport().get_texture().get_image(), CONNECT_ONE_SHOT)


func _write_strips() -> void:
	await RenderingServer.frame_post_draw
	var full: Array[Dictionary] = []
	var zoom: Array[Dictionary] = []
	for s in _shots:
		if s.image == null:
			continue
		var img: Image = s.image
		var text := "t=%.2f  v=%.1f  %s" % [_t[s.i], _speed(s.i), _anim[s.i]]
		var a := img.duplicate() as Image
		a.resize(426, roundi(426.0 * img.get_height() / img.get_width()), Image.INTERPOLATE_BILINEAR)
		full.append({"image": a, "text": text})
		var side := roundi(img.get_height() * float(_probe.get("zoom", 0.4)))
		var at := Vector2i(s.screen * Vector2(img.get_size())) - Vector2i(side, side) / 2
		at = at.clamp(Vector2i.ZERO, img.get_size() - Vector2i(side, side))
		var z := img.get_region(Rect2i(at, Vector2i(side, side)))
		z.resize(280, 280, Image.INTERPOLATE_BILINEAR)
		zoom.append({"image": z, "text": text})
	await sheet(self, full, 4, "%s/%s.png" % [_opt.out, _opt.id])
	if _probe.get("subject", "") != "":
		await sheet(self, zoom, 6, "%s/%s.zoom.png" % [_opt.out, _opt.id])


## Contact sheet of {image, text} cells. Needs a display.
static func sheet(host: Node, cells: Array[Dictionary], columns: int, path: String) -> void:
	if cells.is_empty():
		return
	var cell: Vector2i = cells[0].image.get_size()
	var rows := ceili(cells.size() / float(columns))
	var vp := SubViewport.new()
	vp.size = Vector2i(cell.x * columns, (cell.y + 20) * rows)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	host.add_child(vp)
	for i in cells.size():
		var at := Vector2(i % columns * cell.x, i / columns * (cell.y + 20))
		var r := TextureRect.new()
		r.texture = ImageTexture.create_from_image(cells[i].image)
		r.position = at + Vector2(0, 20)
		vp.add_child(r)
		var l := Label.new()
		l.text = cells[i].text
		l.position = at + Vector2(4, 0)
		l.add_theme_font_size_override("font_size", 13)
		vp.add_child(l)
	for i in 3:
		await RenderingServer.frame_post_draw
	vp.get_texture().get_image().save_png(path)
	vp.queue_free()


# ---------------------------------------------------------------- metrics

func _index(t: float) -> int:
	return clampi(roundi(t * FPS), 0, _t.size() - 1)


## Velocity in units per second over the plane the game is played on.
func _velocity(i: int) -> Vector3:
	if i <= 0:
		return Vector3.ZERO
	var v := (_pos[i] - _pos[i - 1]) * FPS
	match String(_probe.get("plane", "xz" if _is_3d else "xy")):
		"x": return Vector3(v.x, 0, 0)
		"xz": return Vector3(v.x, 0, v.z)
		"xy": return Vector3(v.x, v.y, 0)
	return v


func _speed(i: int) -> float:
	return _velocity(i).length()


func _speeds(a: int, b: int) -> Array:
	return range(a, b + 1).map(_speed)


static func _share(values: Array) -> float:
	return values.count(true) / float(maxi(1, values.size()))


func _measure(c: Dictionary, index: int) -> Variant:
	var a := _index(float(c.get("from", 0.0)))
	var b := _index(float(c.get("to", _t[-1])))
	var span := range(a, b + 1)
	match String(c.metric):
		"max_speed":
			return _speeds(a, b).max()
		"mean_speed":
			return _speeds(a, b).reduce(func(x: float, y: float) -> float: return x + y) / span.size()
		"distance":
			return _speeds(a, b).reduce(func(x: float, y: float) -> float: return x + y) / FPS
		"move_x":
			return _pos[b].x - _pos[a].x
		"move_y":
			return _pos[b].y - _pos[a].y
		"move_z":
			return _pos[b].z - _pos[a].z
		"response_ms":
			# baseline is the tick before the input: sample `a` may already hold the reaction
			var before := (_pos[a - 1] - _pos[a - 2]) * FPS if a > 1 else Vector3.ZERO
			var top := 0.0
			for i: int in span:
				top = maxf(top, ((_pos[i] - _pos[maxi(i - 1, 0)]) * FPS - before).length())
			for i: int in span:
				if i > 0 and top > 0.0 and ((_pos[i] - _pos[i - 1]) * FPS - before).length() > maxf(top * 0.02, 0.001):
					return (i - a + 1) * 1000.0 / FPS
			return INF
		"time_to_speed":
			for i: int in span:
				if _speed(i) >= float(c.target) * 0.95:
					return (i - a + 1) / FPS
			return INF
		"stop_time":
			var limit := maxf(_speeds(maxi(a - 5, 0), a).max() * 0.05, 0.001)
			for i: int in span:
				if _speeds(i, b).max() <= limit:
					return (i - a + 1) / FPS
			return INF
		"jump_height":
			return span.map(func(i: int) -> float: return _pos[i].y - _pos[maxi(a - 1, 0)].y).max()
		"air_time":
			var base := _pos[maxi(a - 1, 0)].y
			var peak: float = span.map(func(i: int) -> float: return _pos[i].y - base).max()
			return span.filter(func(i: int) -> bool: return _pos[i].y - base > peak * 0.02).size() / FPS
		"anim_share":
			var names: Array = c.any
			return _share(span.map(func(i: int) -> bool:
				return names.any(func(n: String) -> bool: return _anim[i].to_lower().contains(n.to_lower()))))
		"anim_response_ms":
			for i: int in span:
				if _anim[i] != _anim[maxi(a - 1, 0)]:
					return (i - a + 1) * 1000.0 / FPS
			return INF
		"anim_changes":
			return span.filter(func(i: int) -> bool: return i > a and _anim[i] != _anim[i - 1]).size()
		"pose_frozen":
			return _share(span.map(func(i: int) -> bool: return _frozen[i] == 1))
		"pose_frozen_moving":
			return _frozen_moving(span)
		"anim_pop_deg":
			return span.map(func(i: int) -> float: return _bone_delta[i]).max()
		"foot_slide":
			return _foot_slide(a, b)
		"subject_visible":
			return _share(span.map(func(i: int) -> bool: return _visible[i] == 1))
		"screen_x":
			return span.map(func(i: int) -> float: return _screen[i].x).reduce(func(x: float, y: float) -> float: return x + y) / span.size()
		"screen_y":
			return span.map(func(i: int) -> float: return _screen[i].y).reduce(func(x: float, y: float) -> float: return x + y) / span.size()
		"camera_jitter":
			return _jitter(a, b)
		"camera_max_step":
			return range(maxi(a, 1), b + 1).map(func(i: int) -> float: return _cam[i].distance_to(_cam[i - 1])).max()
		"camera_occluded":
			return _share(span.map(func(i: int) -> bool: return _occluded[i] == 1))
		"camera_settle":
			for i: int in span:
				if range(i, b + 1).all(func(j: int) -> bool: return _screen[j].distance_to(_screen[b]) < 0.01):
					return (i - a) / FPS
			return INF
		"property":
			return _property(c, index, a, b)
	return null


## Share of the time the subject moves while nothing in its visual changes: the "sliding statue".
func _frozen_moving(span: Array) -> float:
	var top: float = span.map(func(i: int) -> float: return (_pos[i] - _pos[maxi(i - 1, 0)]).length()).max()
	var moving := span.filter(func(i: int) -> bool:
		return i > 0 and (_pos[i] - _pos[i - 1]).length() > maxf(top * 0.1, 0.0001))
	if moving.size() < span.size() * 0.1:
		return 0.0
	return _share(moving.map(func(i: int) -> bool: return _frozen[i] == 1))


## Median speed of the planted foot relative to the body: 0 = the foot grips the floor, 1 = it skates.
func _foot_slide(a: int, b: int) -> Variant:
	var count: int = _feet[a].size()
	var ratios: Array[float] = []
	for f in count:
		var low := INF
		var high := -INF
		for i in range(a, b + 1):
			if _feet[i].size() == count:
				low = minf(low, _feet[i][f].y - _pos[i].y)
				high = maxf(high, _feet[i][f].y - _pos[i].y)
		for i in range(maxi(a, 1), b + 1):
			if _feet[i].size() != count or _feet[i - 1].size() != count or _speed(i) < 0.1:
				continue
			if _feet[i][f].y - _pos[i].y <= low + (high - low) * 0.2:
				var d: Vector3 = _feet[i][f] - _feet[i - 1][f]
				ratios.append(Vector2(d.x, d.z).length() * FPS / _speed(i))
	if ratios.is_empty():
		return null
	ratios.sort()
	return ratios[ratios.size() / 2]


## Share of frames where the subject flips direction on screen: shaking the player would notice.
func _jitter(a: int, b: int) -> float:
	var flips := 0
	for i in range(a + 2, b + 1):
		var d := _screen[i] - _screen[i - 1]
		var e := _screen[i - 1] - _screen[i - 2]
		if (d.x * e.x < 0 and minf(absf(d.x), absf(e.x)) > 0.0006) or (d.y * e.y < 0 and minf(absf(d.y), absf(e.y)) > 0.0006):
			flips += 1
	return flips / float(maxi(1, b - a - 1))


## when: end (default) | any | all | never. Compares with eq, min, max.
func _property(c: Dictionary, index: int, a: int, b: int) -> bool:
	var ok: Callable = func(v: Variant) -> bool:
		if v == null:
			return c.has("eq") and c.eq == null
		if c.has("eq"):
			if (v is int or v is float) and (c.eq is int or c.eq is float):
				return is_equal_approx(float(v), float(c.eq))
			return v == c.eq or str(v) == str(c.eq)
		return (not c.has("min") or float(v) >= float(c.min)) and (not c.has("max") or float(v) <= float(c.max))
	var values: Array = _props[index].slice(a, b + 1)
	match String(c.get("when", "end")):
		"any": return values.any(ok)
		"all": return values.all(ok)
		"never": return not values.any(ok)
	return ok.call(values[-1])


func _evaluate() -> Array:
	var rows: Array = []
	var errors := _sink.take()
	rows.append(["errors", str(errors.size()), "max 0" + ("" if errors.is_empty() else ": " + errors[0]), errors.is_empty()])
	if _probe.get("subject", "") != "":
		rows.append(["subject_found", "%d missing frames" % _missing, "max 0", _missing == 0])
	if _missing == 0:
		_add_floors()
	for i in _probe.get("checks", []).size():
		var c: Dictionary = _probe.checks[i]
		var v: Variant = _measure(c, i)
		var name := String(c.metric)
		if c.has("name"):
			name = "%s [%s]" % [c.name, c.metric]
		if v == null:
			rows.append([name, "-", "not measurable (unknown metric, or no feet/bones/camera)", false])
		elif v is bool:
			var want := []
			for k in ["eq", "min", "max", "when"]:
				if c.has(k):
					want.append("%s %s" % [k, c[k]])
			rows.append([name, "%s=%s" % [c.property, str(_props[i][-1])], ", ".join(want), v])
		else:
			var ok: bool = (not c.has("min") or v >= float(c.min)) and (not c.has("max") or v <= float(c.max))
			var limit := []
			for k in ["min", "max"]:
				if c.has(k):
					limit.append("%s %s" % [k, c[k]])
			rows.append([name, String.num(v, 3), ", ".join(limit), ok])
	return rows


## Quality floors every probe with a subject gets for free. "floors": {"pose_frozen_moving": false} turns
## one off, with the reason in the probe's prose; a number changes the limit.
func _add_floors() -> void:
	if _probe.get("subject", "") == "":
		return
	var floors: Variant = _probe.get("floors", {})
	if floors is bool:
		return
	var declared: Array = _probe.get("checks", []).map(func(c: Dictionary) -> String: return c.metric)
	var defaults := {"subject_visible": ["min", 0.9], "camera_jitter": ["max", 0.08], "pose_frozen_moving": ["max", 0.35]}
	if not _probe.has("checks"):
		_probe.checks = []
	for m: String in defaults:
		if declared.has(m) or (floors.get(m) is bool and floors[m] == false):
			continue
		_probe.checks.append({"metric": m, "name": "floor", defaults[m][0]: floors.get(m, defaults[m][1])})


func _write_samples() -> void:
	var f := FileAccess.open("%s/%s.csv" % [_opt.out, _opt.id], FileAccess.WRITE)
	f.store_line("t,x,y,z,speed,screen_x,screen_y,visible,anim,frozen,bone_deg,cam_x,cam_y,cam_z,occluded")
	for i in _t.size():
		f.store_line("%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%d,%s,%d,%.2f,%.4f,%.4f,%.4f,%d" % [_t[i], _pos[i].x, _pos[i].y,
			_pos[i].z, _speed(i), _screen[i].x, _screen[i].y, _visible[i], _anim[i], _frozen[i], _bone_delta[i],
			_cam[i].x, _cam[i].y, _cam[i].z, _occluded[i]])


func _finish(rows: Array) -> void:
	var red := false
	var f := FileAccess.open("%s/%s.tsv" % [_opt.out, _opt.id], FileAccess.WRITE)
	for r: Array in rows:
		red = red or not r[3]
		f.store_line("%s\t%s\t%s\t%s" % [r[0], r[1], String(r[2]).replace("\t", " ").replace("\n", " "), "PASS" if r[3] else "FAIL"])
	f.close()
	OS.remove_logger(_sink)
	get_tree().quit(1 if red else 0)
