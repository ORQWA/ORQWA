extends SceneTree
## R304 hardware check, not for CI: the app rides a climbing course on a real Cycplus R200,
## shifts a virtual gear and pauses, so the trainer's control writes can be read from the log.
## Run in the dev container with the trainer awake and `ORQWA_LOG=debug`, which turns on the
## core's debug lines (`scripts/build-gdext.sh debug` builds the extension first):
##   ORQWA_LOG=debug godot --headless --path app -s res://tests/r200_app_check.gd

const TIMEOUT_MS: int = 90000

var _orqwa: OrqwaApp
var _failed: bool = false
var _found: Array = []


func _initialize() -> void:
	_orqwa = OrqwaApp.new()
	root.add_child(_orqwa)
	_orqwa.devices_found.connect(func(devices: Array) -> void: _found = devices)
	_run.call_deferred()


func _run() -> void:
	var gpx: String = OS.get_user_data_dir().path_join("r200-climb.gpx")
	_write_route(gpx)
	# Lambdas capture locals by value, so these boxes are what the callbacks fill. They are
	# connected first: importing and preparing the course can emit before `load_route` returns.
	var route: Array = []
	var saved: Array = []
	var world: Array = []
	_orqwa.route_loaded.connect(
		func(loaded: Dictionary) -> void: route.append(loaded), CONNECT_ONE_SHOT
	)
	_orqwa.course_added.connect(func(path: String) -> void: saved.append(path), CONNECT_ONE_SHOT)
	_orqwa.world_ready.connect(
		func(ready: Dictionary) -> void: world.append(ready), CONNECT_ONE_SHOT
	)
	_orqwa.load_route(gpx, true)
	await _wait_until(func() -> bool: return not route.is_empty(), "route loaded")
	await _wait_until(func() -> bool: return not saved.is_empty(), "course saved")
	await _wait_until(func() -> bool: return not world.is_empty(), "world ready")

	_orqwa.scan(8.0)
	await _wait_until(func() -> bool: return _trainer_index() >= 0, "R200 scanned")
	_check(_orqwa.connect_trainer(_trainer_index()), "connect requested")
	await _wait_until(_connected, "trainer connected")

	print("STEP start ride")
	_check(_orqwa.start_ride(50.0, false, {"kind": "none"}), "ride started")
	await create_timer(10.0).timeout
	print("on the climb, gear ", _orqwa.ride_state().get("gear"))
	print("STEP shift up twice")
	_orqwa.shift(1)
	_orqwa.shift(1)
	await create_timer(6.0).timeout
	print("after two shifts, gear ", _orqwa.ride_state().get("gear"))
	print("STEP pause")
	_orqwa.set_paused(true)
	_check(_orqwa.is_paused(), "paused")
	await create_timer(6.0).timeout
	print("STEP resume")
	_orqwa.set_paused(false)
	_check(not _orqwa.is_paused(), "resumed")
	await create_timer(4.0).timeout
	_orqwa.finish_ride()
	await create_timer(2.0).timeout
	print("R200 APP CHECK ", "FAILED" if _failed else "passed")
	quit(1 if _failed else 0)


func _trainer_index() -> int:
	for device: Dictionary in _found:
		var kind: String = device.get("kind", "")
		var name: String = device.get("name", "")
		if kind == "trainer" and name.begins_with("R200 "):
			return device["index"]
	return -1


func _connected() -> bool:
	for device: Dictionary in _orqwa.devices():
		if device.get("kind", "") == "trainer":
			return device.get("connected", false)
	return false


func _wait_until(condition: Callable, what: String) -> void:
	var until: int = Time.get_ticks_msec() + TIMEOUT_MS
	while not condition.call() and Time.get_ticks_msec() < until:
		await process_frame
	var satisfied: bool = condition.call()
	_check(satisfied, what)


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok: ", what)
	else:
		_failed = true
		push_error("R200 APP CHECK FAILED: " + what)


func _write_route(path: String) -> void:
	# 800 m gaining 100 m: a 12.5 % climb, sent as 6.25 % at the default 50 % difficulty.
	var xml: String = "<gpx><trk><name>R200 climb</name><trkseg>"
	for i: int in range(41):
		var lat: float = 46.0 + i * 20.0 / 111195.0
		var ele: float = 500.0 + i * 2.5
		xml += '<trkpt lat="%f" lon="7"><ele>%f</ele></trkpt>' % [lat, ele]
	xml += "</trkseg></trk></gpx>"
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(xml)
	file.close()
