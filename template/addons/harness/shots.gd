extends Node
## Screenshots of scenes, with mechanical sanity checks. Started by `scripts/gd.sh shots`:
##   godot --fixed-fps 60 res://addons/harness/shots.tscn -- --list=<tsv> --out=<dir>
## List: id <TAB> scene <TAB> camera <TAB> seconds
##   camera: name of a Camera2D/Camera3D in the scene, or "main" for the one the player sees.
## Writes <id>.png and report.tsv (id, OK|FAIL, mean, deviation, problem).

const MIN_MEAN := 0.03       # dark frame: fine if something stands out in it (a lantern in a cave)...
const MIN_DARK_DEV := 0.03   # ...black if nothing does: no light, or the camera is inside geometry
const MIN_DEV := 0.015       # flat frame: the camera sees nothing

var _opt := {"list": "", "out": ".phases/shots"}
var _sink := HarnessErrorSink.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		_opt[kv[0]] = kv[1] if kv.size() > 1 else "1"
	OS.add_logger(_sink)
	get_tree().current_scene = null
	HarnessPainter.attach(self)
	_main.call_deferred()


func _main() -> void:
	var red := false
	var out := FileAccess.open(_opt.out + "/report.tsv", FileAccess.WRITE)
	for line in FileAccess.get_file_as_string(_opt.list).split("\n", false):
		var f := line.split("\t")
		_sink.take()
		var r: Array = await _shoot(f[0], f[1], f[2] if f.size() > 2 and f[2] != "" else "main", float(f[3]) if f.size() > 3 and f[3] != "" else 0.5)
		var errors := _sink.take()
		if not errors.is_empty():
			r[2] = (r[2] + "; " if r[2] != "" else "") + "error: " + errors[0]
		red = red or r[2] != ""
		out.store_line("%s\t%s\t%.3f\t%.3f\t%s" % [f[0], "OK" if r[2] == "" else "FAIL", r[0], r[1], String(r[2]).replace("\t", " ").replace("\n", " ")])
	out.close()
	OS.remove_logger(_sink)
	get_tree().quit(1 if red else 0)


func _shoot(id: String, path: String, camera: String, seconds: float) -> Array:
	var packed: PackedScene = load(path) if ResourceLoader.exists(path) else null
	if packed == null:
		return [0.0, 0.0, "scene does not load: " + path]
	seed(1)
	var scene := packed.instantiate()
	get_tree().root.add_child(scene)
	get_tree().current_scene = scene
	await get_tree().process_frame
	if camera != "main":
		var c := scene.find_child(camera, true, false)
		if c == null or not (c is Camera2D or c is Camera3D):
			await _drop()
			return [0.0, 0.0, "camera '%s' is not in %s" % [camera, path]]
		if c is Camera2D:
			c.enabled = true
			c.reset_smoothing()
		c.make_current()
	for i in maxi(3, roundi(seconds * 60.0)):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [_opt.out, id])
	await _drop()
	return _judge(img)


## The scene may have changed itself (menus): drop whatever is current now.
func _drop() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	if get_tree().current_scene != null:
		get_tree().current_scene.queue_free()
	await get_tree().process_frame


static func _judge(img: Image) -> Array:
	var small := img.duplicate() as Image
	small.resize(64, 36, Image.INTERPOLATE_BILINEAR)
	small.convert(Image.FORMAT_RGB8)
	var sum := 0.0
	var squares := 0.0
	for y in 36:
		for x in 64:
			var l := small.get_pixel(x, y).get_luminance()
			sum += l
			squares += l * l
	var mean := sum / (64 * 36)
	var dev := sqrt(maxf(0.0, squares / (64 * 36) - mean * mean))
	var problem := ""
	if mean < MIN_MEAN and dev < MIN_DARK_DEV:
		problem = "black frame (mean %.3f): no light, or the camera is inside something" % mean
	elif dev < MIN_DEV:
		problem = "flat frame (deviation %.3f): the camera sees nothing" % dev
	return [mean, dev, problem]
