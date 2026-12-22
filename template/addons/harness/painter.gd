class_name HarnessPainter
extends Node
## Draws every frame without presenting it to the window. A desktop compositor holds windows nobody
## looks at (screen locked, monitor off) at 1 to 30 fps, and presenting would make every gate wait for
## it. Images are read from the viewport, so nothing is lost. RenderingServer.frame_post_draw still fires.

var enabled := true


static func attach(host: Node) -> HarnessPainter:
	var p := HarnessPainter.new()
	p.process_mode = Node.PROCESS_MODE_ALWAYS
	p.process_priority = (1 << 30) + 1  # after every _process, the probe's included
	if DisplayServer.get_name() == "headless":
		p.enabled = false
	else:
		RenderingServer.render_loop_enabled = false
	host.add_child(p)
	return p


func _process(_delta: float) -> void:
	if enabled:
		_paint.call_deferred()  # after the transforms and redraws this frame queued


func _paint() -> void:
	RenderingServer.force_draw(false, 1.0 / 60.0)
