extends SceneTree
## R332: the rendering method ORQWA picks for a GPU and a system, and that a headless run
## never starts another ORQWA.
## Run: godot --headless --path app -s res://tests/renderer_smoke.gd

var _failed: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var integrated: RenderingDevice.DeviceType = RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU
	var discrete: RenderingDevice.DeviceType = RenderingDevice.DEVICE_TYPE_DISCRETE_GPU
	_check(
		RenderingMethod.wanted("auto", integrated, "Windows") == "mobile",
		"Auto is Mobile on an integrated GPU on Windows"
	)
	_check(
		RenderingMethod.wanted("auto", integrated, "Linux") == "mobile",
		"Auto is Mobile on an integrated GPU on Linux"
	)
	_check(
		RenderingMethod.wanted("auto", discrete, "Windows") == "forward_plus",
		"Auto is Forward+ on a graphics card"
	)
	_check(
		RenderingMethod.wanted("auto", integrated, "macOS") == "forward_plus",
		"Auto is Forward+ on a Mac, whose GPU is integrated too"
	)
	_check(
		RenderingMethod.wanted("auto", integrated, "Android") == "mobile",
		"Auto is Mobile on Android"
	)
	_check(
		RenderingMethod.wanted("mobile", discrete, "Windows") == "mobile",
		"the rider's choice of Mobile wins over the GPU"
	)
	_check(
		RenderingMethod.wanted("forward_plus", integrated, "Windows") == "forward_plus",
		"the rider's choice of Standard wins over the GPU"
	)
	_check(not RenderingMethod.relaunch_if_needed("mobile"), "a headless run starts no other ORQWA")
	var arguments: PackedStringArray = RenderingMethod.arguments_for("mobile")
	_check(
		arguments.count("--rendering-method") == 1 and arguments[-1] == "mobile",
		"the started copy gets the method once, last: " + ", ".join(arguments)
	)
	if not _failed:
		print("RENDERER SMOKE TEST PASSED")
	quit(1 if _failed else 0)


func _check(condition: bool, message: String) -> void:
	if condition:
		print("  ok: " + message)
	else:
		_failed = true
		push_error("  FAILED: " + message)
