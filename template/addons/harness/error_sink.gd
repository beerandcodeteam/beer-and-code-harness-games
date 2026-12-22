class_name HarnessErrorSink
extends Logger
## Collects script, shader and engine errors. Godot keeps running after a script error, so without
## this a broken game would look green.

var _errors: Array[String] = []
var _mutex := Mutex.new()


func _log_error(function: String, file: String, line: int, code: String, rationale: String,
		_editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
	if error_type == ERROR_TYPE_WARNING:
		return
	var text := rationale if rationale != "" else code
	var where := "%s:%d in %s" % [file, line, function]
	for bt in script_backtraces:
		if bt.get_frame_count() > 0:
			where = "%s:%d in %s" % [bt.get_frame_file(0), bt.get_frame_line(0), bt.get_frame_function(0)]
			break
	_mutex.lock()
	_errors.append("%s (%s)" % [text, where])
	_mutex.unlock()


func _log_message(_message: String, _error: bool) -> void:
	pass


## Returns what was collected since the last call and clears it.
func take() -> Array[String]:
	_mutex.lock()
	var out := _errors.duplicate()
	_errors.clear()
	_mutex.unlock()
	return out
