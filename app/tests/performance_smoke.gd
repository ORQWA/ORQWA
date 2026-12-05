extends SceneTree
## Headless checks of the frame rate and memory over a ride (R323): only on a computer that shows
## them, above the credits and clear of the right column, measuring only while seen; while off,
## nothing exists to measure.
## Run: godot --headless --path app -s res://tests/performance_smoke.gd

const MAIN_SCENE: String = "res://scenes/main.tscn"
const OPTIONS: Dictionary = {"workout": {"kind": "zone", "zone": 3}, "on_course": false}

var _failed: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	TranslationServer.set_locale("en")
	var main: Control = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	(main.get_node("StartPage") as Control).hide()
	var orqwa: OrqwaApp = main.get_node("Orqwa")
	var ride: RideScreen = main.get_node("RideScreen")
	var shown: bool = orqwa.shows_performance()
	orqwa.set_shows_performance(false)
	ride.begin(OPTIONS)
	ride.show()
	await process_frame
	_check(_meters(ride).is_empty(), "off, no meter exists")

	orqwa.set_shows_performance(true)
	ride.begin(OPTIONS)
	for i: int in range(3):
		await process_frame
	var meters: Array[Node] = _meters(ride)
	_check(meters.size() == 1, "on, one meter: %d" % meters.size())
	if meters.size() == 1:
		await _shown(ride, meters[0] as PerformanceMeter)

	orqwa.set_shows_performance(false)
	ride.begin(OPTIONS)
	for i: int in range(2):
		await process_frame
	_check(_meters(ride).is_empty(), "turned off, the next ride has none")
	var column: Control = ride.get_node("RightColumnScroll")
	_check(is_equal_approx(column.offset_bottom, -48.0), "and the column has its room back")
	orqwa.set_shows_performance(shown)
	main.free()
	if not _failed:
		print("PERFORMANCE SMOKE TEST PASSED")
	quit(1 if _failed else 0)


func _shown(ride: RideScreen, meter: PerformanceMeter) -> void:
	_check(meter.is_visible_in_tree() and meter.is_processing(), "it measures while seen")
	var bounds: Rect2 = meter.get_global_rect()
	var credits: Rect2 = (ride.get_node("Attribution") as Control).get_global_rect()
	var column: Rect2 = (ride.get_node("RightColumnScroll") as Control).get_global_rect()
	_check(
		bounds.end.y <= credits.position.y and is_equal_approx(bounds.end.x, credits.end.x),
		"at the right, above the credits: %s, %s" % [bounds, credits]
	)
	_check(column.end.y <= bounds.position.y, "below the right column: %s, %s" % [column, bounds])
	var memory: Label = meter.get("_memory")
	_check(memory.text.begins_with("RAM "), "the memory ORQWA holds: %s" % memory.text)

	for i: int in range(PerformanceMeter.FRAMES):
		meter.add_frame(1.0 / 60.0)
	_check(roundi(meter.rate()) == 60, "60 frames a second: %s fps" % meter.rate())
	_check(
		(
			PerformanceMeter.colour(1.0 / 60.0) == UiTheme.SUCCESS
			and PerformanceMeter.colour(0.025) == UiTheme.WARNING
			and PerformanceMeter.colour(0.05) == UiTheme.DANGER
		),
		"slow frames stand out"
	)

	ride.set_overlay(true)
	_check(not meter.is_visible_in_tree() and not meter.is_processing(), "the overlay pauses it")
	ride.set_overlay(false)
	_check(meter.is_visible_in_tree() and meter.is_processing(), "and back with the screen")
	ride.hide()
	_check(not meter.is_processing(), "paused with the ride screen")
	ride.show()
	await process_frame


func _meters(ride: RideScreen) -> Array[Node]:
	return ride.find_children("*", "PerformanceMeter", false, false)


func _check(condition: bool, what: String) -> void:
	if not condition:
		push_error("PERFORMANCE SMOKE TEST FAILED: " + what)
		_failed = true
