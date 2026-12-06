extends SceneTree
## Runs FrameMeasurer (app/tools/frame_measurer.gd) as a main loop: under software rendering in
## the dev container (scripts/perf/software.sh, `-s res://tools/measure_frames.gd`) and as the
## main loop of a resource pack for a copy of a native app (scripts/perf/pack.sh, mac.sh). An
## installed build needs neither: ORQWA_MEASURE=1 adds the measurer at start-up
## (tools/measuring.gd). The settings are FrameMeasurer's, from the environment.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# As a pack's main loop the engine has loaded the main scene already; with -s it has not.
	if root.get_node_or_null("Main") == null:
		root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())
		await process_frame
	root.add_child(FrameMeasurer.new())
