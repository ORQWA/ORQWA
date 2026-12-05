extends Node
## Measures frames in any installed build (docs/development.md#measuring-frame-rate): with
## ORQWA_MEASURE=1 set, FrameMeasurer joins the main scene once the engine has it up, so a
## released ORQWA on any platform gives the same numbers as the dev container's tools, with
## its own Rust extension and GPU. Without it this autoload does nothing.


func _ready() -> void:
	if OS.get_environment("ORQWA_MEASURE") != "1":
		return
	# Autoloads come before the main scene: let the frame finish adding it first.
	get_tree().root.add_child.call_deferred(FrameMeasurer.new())
