extends Node
## Measures frames in any installed build (docs/development.md#measuring-frame-rate): with
## ORQWA_MEASURE=1 set, FrameMeasurer joins the main scene once the engine has it up, so a
## released ORQWA on any platform gives the same numbers as the dev container's tools, with
## its own Rust extension and GPU. Without it this autoload does nothing.
##
## Firebase Test Lab cannot set an Android app's environment: there a game-loop test
## (scripts/perf/testlab.sh) passes a scenario number instead, and SCENARIOS gives its settings.

const ANDROID: StringName = &"OrqwaAndroid"
## Each Test Lab scenario measures the sample course a new profile holds at TEST_LAB_PLACES, one
## preset per run, the first part by part.
const SCENARIOS: Dictionary[int, Dictionary] = {
	1: {"QUALITY": "low", "TAKE": "floor,interface,kinds,effects"},
	2: {"QUALITY": "medium"},
	3: {"QUALITY": "high"},
	4: {"QUALITY": "ultra"},
}
## As docs/benchmarks/tablet-frame-rate.md measured the Galaxy Tab S7.
const TEST_LAB_PLACES: String = "2000 9000 16000"


func _ready() -> void:
	if OS.get_environment("ORQWA_MEASURE") != "1" and not _test_loop():
		return
	# Autoloads come before the main scene: let the frame finish adding it first.
	get_tree().root.add_child.call_deferred(FrameMeasurer.new())


## Sets the measurer's settings for the scenario Firebase Test Lab started ORQWA with; false
## when it was opened any other way.
func _test_loop() -> bool:
	if not Engine.has_singleton(ANDROID):
		return false
	var android: Object = Engine.get_singleton(ANDROID)
	var scenario: int = android.call("testLoopScenario")
	if not SCENARIOS.has(scenario):
		return false
	var folder: String = android.call("testLoopFolder")
	if folder.is_empty():
		# Fail at once: the test would otherwise wait out its timeout, billed, for nothing.
		push_error("Test Lab scenario %d: no folder to write frames.csv to" % scenario)
		get_tree().quit(1)
		return false
	OS.set_environment("TIMED", "1")
	OS.set_environment("PLACES", TEST_LAB_PLACES)
	OS.set_environment("OUT_DIR", folder)
	OS.set_environment("LABEL", "scenario-%d" % scenario)
	var settings: Dictionary = SCENARIOS[scenario]
	for name: String in settings:
		OS.set_environment(name, str(settings[name]))
	return true
