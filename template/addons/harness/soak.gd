extends Node
## Monkey test: opens the main scene and presses random actions for simulated minutes. Finds script
## errors, leaks and dead ends no written test looks for. Started by `scripts/gd.sh soak`:
##   godot --headless --fixed-fps 60 res://addons/harness/soak.tscn -- --out=<dir> --seed=1 --seconds=120
## Writes soak-<seed>.tsv (check, value, limit, PASS|FAIL) and, with a display, soak-<seed>.png.

var _opt := {"out": ".phases/soak", "seed": "1", "seconds": "120", "scene": ""}
var _sink := HarnessErrorSink.new()
var _rng := RandomNumberGenerator.new()
var _actions: Array[StringName] = []
var _until := {}
var _scenes := {}
var _shots: Array[Dictionary] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		_opt[kv[0]] = kv[1] if kv.size() > 1 else "1"
	OS.add_logger(_sink)
	_main.call_deferred()


func _main() -> void:
	_rng.seed = int(_opt.seed)
	seed(int(_opt.seed))
	for a in InputMap.get_actions():
		if not String(a).begins_with("ui_") or a == &"ui_accept":
			_actions.append(a)
	var path: String = _opt.scene if _opt.scene != "" else ProjectSettings.get_setting("application/run/main_scene", "")
	var packed: PackedScene = load(path) if path != "" else null
	if packed == null:
		_finish([["main_scene", path, "must load", false]])
		return
	var scene := packed.instantiate()
	get_tree().root.add_child(scene)
	get_tree().current_scene = scene
	var total := int(float(_opt.seconds) * 60.0)
	var errors: Array[String] = []
	var nodes_early := 0
	var slowest := 0.0
	var windowed := DisplayServer.get_name() != "headless"
	var every := maxi(1, total / 8)
	var painter := HarnessPainter.attach(self)
	for k in total:
		# draw only the half second before each picture
		painter.enabled = windowed and posmod(total / 16 - k, every) <= 30
		await get_tree().physics_frame
		var started := Time.get_ticks_usec()
		_play(k)
		await get_tree().process_frame
		if k > 120:
			slowest = maxf(slowest, (Time.get_ticks_usec() - started) / 1000.0)
		if get_tree().current_scene != null:
			_scenes[get_tree().current_scene.scene_file_path] = true
		errors.append_array(_sink.take())
		if errors.size() > 20:
			break
		if k == total / 4:
			nodes_early = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		if windowed and k % every == total / 16:
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			img.resize(426, roundi(426.0 * img.get_height() / img.get_width()))
			_shots.append({"image": img, "text": "t=%.0fs" % (k / 60.0)})
	painter.enabled = windowed
	HarnessInput.release_all()
	var nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	if windowed:
		await preload("res://addons/harness/feel_probe.gd").sheet(self, _shots, 4, "%s/soak-%s.png" % [_opt.out, _opt.seed])
	_finish([
		["errors", str(errors.size()), "max 0" + ("" if errors.is_empty() else ": " + errors[0]), errors.is_empty()],
		["node_growth", "%d -> %d" % [nodes_early, nodes], "max 3x + 200", nodes <= nodes_early * 3 + 200],
		["orphan_nodes", str(orphans), "max 100", orphans <= 100],
		["slowest_frame_ms", "%.1f" % slowest, "information", true],
		["scenes_visited", " ".join(_scenes.keys()), "information", true],
	])


func _play(k: int) -> void:
	for a: StringName in _until.keys():
		if k >= _until[a]:
			HarnessInput.action(a, false)
			_until.erase(a)
	if _rng.randf() < 0.12 and not _actions.is_empty():
		var a := _actions[_rng.randi() % _actions.size()]
		if not _until.has(a):
			HarnessInput.action(a, true)
			_until[a] = k + _rng.randi_range(2, 60)
	if _rng.randf() < 0.05:
		HarnessInput.mouse_move(Vector2(_rng.randf_range(-80, 80), _rng.randf_range(-40, 40)))


func _finish(rows: Array) -> void:
	var red := false
	var f := FileAccess.open("%s/soak-%s.tsv" % [_opt.out, _opt.seed], FileAccess.WRITE)
	for r: Array in rows:
		red = red or not r[3]
		f.store_line("%s\t%s\t%s\t%s" % [r[0], r[1], String(r[2]).replace("\t", " ").replace("\n", " "), "PASS" if r[3] else "FAIL"])
	f.close()
	OS.remove_logger(_sink)
	get_tree().quit(1 if red else 0)
