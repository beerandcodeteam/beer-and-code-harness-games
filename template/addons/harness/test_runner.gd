extends Node
## Runs the project's tests in one process. Started by `scripts/gd.sh test`, which adds sharding,
## --fixed-fps (simulated time) and an isolated user:// per shard.
##   godot --headless --fixed-fps 60 res://addons/harness/test_runner.tscn -- --report=<file> [options]
## Options: --tiers=unit,sim,e2e  --filter=<regex on file::method>  --shard=i/n  --lint
## Report: one TSV line per test: PASS|FAIL <ms> <file::method> <message>

const WALL_LIMIT_MS := 120_000

var _opt := {"tiers": "unit,sim", "filter": "", "shard": "0/1", "report": "", "lint": ""}
var _sink := HarnessErrorSink.new()
var _lines: Array[String] = []
var _failed := 0
var _passed := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		_opt[kv[0]] = kv[1] if kv.size() > 1 else "1"
	OS.add_logger(_sink)
	# out of the way: tests may open and change the current scene
	get_tree().current_scene = null
	_run.call_deferred()


func _run() -> void:
	if _opt.lint != "":
		_lint("res://")
	var shard: PackedStringArray = _opt.shard.split("/")
	var files := _test_files()
	var filter := RegEx.create_from_string(_opt.filter) if _opt.filter != "" else null
	for i in files.size():
		if i % int(shard[1]) == int(shard[0]):
			await _run_file(files[i], filter)
	if _opt.report != "":
		var f := FileAccess.open(_opt.report, FileAccess.WRITE)
		f.store_string("".join(_lines.map(func(l: String) -> String: return l + "\n")))
		f.close()
	OS.remove_logger(_sink)
	get_tree().quit(1 if _failed > 0 else 0)


func _test_files() -> Array[String]:
	var out: Array[String] = []
	for tier: String in _opt.tiers.split(",", false):
		_walk("res://tests/" + tier, func(p: String) -> void:
			if p.get_file().begins_with("test_") and p.ends_with(".gd"):
				out.append(p))
	out.sort()
	return out


func _run_file(path: String, filter: RegEx) -> void:
	_sink.take()
	var script: GDScript = load(path)
	if script == null or not script.can_instantiate():
		_record(path, 0, ["does not compile: " + "; ".join(_sink.take())])
		return
	var found := 0
	for m in script.get_script_method_list():
		var name: String = m.name
		if not name.begins_with("test_"):
			continue
		found += 1
		var id := "%s::%s" % [path.trim_prefix("res://"), name]
		if filter == null or filter.search(id) != null:
			await _run_test(script, name, id)
	if found == 0:
		_record(path, 0, ["no test_* method in this file"])


func _run_test(script: GDScript, method: String, id: String) -> void:
	seed(hash(id))
	_sink.take()
	var before := get_tree().root.get_children()
	var obj: Object = script.new()
	if not obj is GameTest:
		_record(id, 0, ["the test must extend GameTest"])
		if not obj is RefCounted:
			obj.free()
		return
	var t: GameTest = obj
	add_child(t)
	var state := {"done": false}
	var start := Time.get_ticks_msec()
	var first_frame := Engine.get_physics_frames()
	_drive(t, method, state)
	var stuck := ""
	while not state.done:
		await get_tree().process_frame
		if Engine.get_physics_frames() - first_frame > t.max_sim_seconds * Engine.physics_ticks_per_second:
			stuck = "stuck: %d simulated seconds without finishing" % roundi(t.max_sim_seconds)
		elif Time.get_ticks_msec() - start > WALL_LIMIT_MS:
			stuck = "stuck: %d s of wall clock" % (WALL_LIMIT_MS / 1000)
		if stuck != "":
			break
	var ms := Time.get_ticks_msec() - start
	var problems: Array[String] = t._failures.duplicate()
	if stuck != "":
		problems.append(stuck)
	elif t._checks == 0 and problems.is_empty():
		problems.append("the test asserted nothing")
	for e in _sink.take():
		if not t._expected_errors.any(func(x: String) -> bool: return e.contains(x)):
			problems.append("error: " + e)
	_record(id, ms, problems)
	await _clean(t, before)


func _drive(t: GameTest, method: String, state: Dictionary) -> void:
	await t.before_each()
	await t.call(method)
	await t.after_each()
	state.done = true


## Leaves the tree as it was: a test never leaks nodes, pause, time scale or held input into the next.
func _clean(t: GameTest, before: Array[Node]) -> void:
	HarnessInput.release_all()
	get_tree().paused = false
	Engine.time_scale = 1.0
	t.queue_free()
	for n in get_tree().root.get_children():
		if not before.has(n):
			n.queue_free()
	# an autoload with state implements harness_reset()
	for n in get_tree().root.get_children():
		if n != self and n.has_method("harness_reset"):
			n.call("harness_reset")
	await get_tree().process_frame
	_sink.take()


func _record(id: String, ms: int, problems: Array) -> void:
	if problems.is_empty():
		_passed += 1
		_lines.append("PASS\t%d\t%s\t" % [ms, id])
	else:
		_failed += 1
		var text := " | ".join(problems).replace("\t", " ").replace("\n", " ")
		_lines.append("FAIL\t%d\t%s\t%s" % [ms, id, text.left(1500)])


## Loads every script, scene and resource: a parse error or a missing dependency anywhere is red,
## even where no test reaches.
func _lint(root: String) -> void:
	var bad := 0
	var count := [0]
	var problems: Array[String] = []
	_sink.take()
	_walk(root, func(p: String) -> void:
		if not p.get_extension() in ["gd", "tscn", "tres", "gdshader"]:
			return
		count[0] += 1
		var r := ResourceLoader.load(p)
		var errs := _sink.take()
		if r == null or not errs.is_empty():
			problems.append("%s: %s" % [p, "; ".join(errs) if not errs.is_empty() else "does not load"]))
	for p in problems:
		bad += 1
		_record("lint::" + p.get_slice(": ", 0), 0, [p])
	if bad == 0:
		_record("lint::%d files" % count[0], 0, [])


func _walk(dir: String, visit: Callable) -> void:
	var d := DirAccess.open(dir)
	if d == null or FileAccess.file_exists(dir.path_join(".gdignore")):
		return
	for f in d.get_files():
		visit.call(dir.path_join(f))
	for s in d.get_directories():
		if not s.begins_with("."):
			_walk(dir.path_join(s), visit)
