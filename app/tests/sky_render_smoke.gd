extends SceneTree
## R336: the sky meets the haze at the horizon without a dark line or an edge, at every time of
## day and in every weather, looking away from the sun and towards it.

## Each view is a narrow strip, level, with the horizon across its middle.
const SIZE: Vector2i = Vector2i(48, 512)
const FOV: float = 30.0
## The band checked, as tangents of the elevation: from 3.4° above the horizon (the line of #760
## reached 2° up) to 1° below it, where the haze of the far land lies.
const ABOVE: float = 0.06
const BELOW: float = -0.0175
## How much darker than both ends of the band a row may be, in display luminance (0 to 1): the
## line of #760 was 0.02 to 0.03 darker than both.
const DIP: float = 0.01
## How much of the change across the band one row may hold: where the sky met the haze in an
## edge, one row held most of it; the soft gradient spreads it over some twenty rows. A change
## under the floor does not show.
const EDGE_SHARE: float = 0.25
const EDGE_FLOOR: float = 0.015
## Frames for the sky's light to settle after the conditions change: the radiance map the haze
## below the horizon reads is drawn over several frames on low and medium.
const FRAMES: int = 24

var _failed: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var views: Array[SubViewport] = []
	var cameras: Array[Camera3D] = []
	for _view: int in range(2):
		var view: SubViewport = SubViewport.new()
		view.size = SIZE
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(view)
		var camera: Camera3D = Camera3D.new()
		camera.fov = FOV
		# High above the empty world: nothing but sky and the haze below the horizon in view.
		camera.position = Vector3(0.0, 2000.0, 0.0)
		view.add_child(camera)
		views.append(view)
		cameras.append(camera)
	var world: RideWorld = (
		(load("res://scenes/world.tscn") as PackedScene).instantiate() as RideWorld
	)
	# Only its sky is drawn: a world bound to no app has no course to stream or follow.
	world.process_mode = Node.PROCESS_MODE_DISABLED
	views[0].add_child(world)
	for camera: Camera3D in cameras:
		camera.make_current()
	for time: String in RideWorld.TIMES:
		var azimuth: float = RideWorld.TIMES[time]["azimuth"]
		# The sun's light travels along this heading: the first camera looks away from the sun.
		var heading: float = deg_to_rad(180.0 - azimuth)
		cameras[0].rotation = Vector3(0.0, heading, 0.0)
		cameras[1].rotation = Vector3(0.0, heading + PI, 0.0)
		for weather: String in RideWorld.WEATHERS:
			world.apply_conditions(time, weather)
			for _frame: int in range(FRAMES):
				await process_frame
			await RenderingServer.frame_post_draw
			_check_horizon(views[0].get_texture().get_image(), "%s %s away" % [time, weather])
			_check_horizon(views[1].get_texture().get_image(), "%s %s towards" % [time, weather])
	world.queue_free()
	await process_frame
	if not _failed:
		print("SKY RENDER SMOKE TEST PASSED")
	quit(1 if _failed else 0)


func _check_horizon(image: Image, view: String) -> void:
	var top: int = _row(ABOVE)
	var rows: PackedFloat32Array = PackedFloat32Array()
	var lightest: float = 0.0
	var darkest: float = 1.0
	for row: int in range(top, _row(BELOW) + 1):
		var luminance: float = _luminance(image, row)
		rows.append(luminance)
		lightest = maxf(lightest, luminance)
		darkest = minf(darkest, luminance)
	var lowest: float = minf(rows[0], rows[-1]) - DIP
	var edge: float = maxf(EDGE_FLOOR, EDGE_SHARE * (lightest - darkest))
	for index: int in range(rows.size()):
		if rows[index] < lowest:
			_fail("no dark line above the horizon: %s, row %d" % [view, top + index])
			return
		if index > 0 and absf(rows[index] - rows[index - 1]) > edge:
			_fail("the sky meets the haze without an edge: %s, row %d" % [view, top + index])
			return


## The image row that looks along `slope` (the tangent of the elevation).
func _row(slope: float) -> int:
	var half: float = SIZE.y / 2.0
	return roundi((1.0 - slope / tan(deg_to_rad(FOV / 2.0))) * half - 0.5)


## Mean luminance of one row, as displayed.
func _luminance(image: Image, row: int) -> float:
	var total: float = 0.0
	for column: int in range(image.get_width()):
		var colour: Color = image.get_pixel(column, row)
		total += 0.2126 * colour.r + 0.7152 * colour.g + 0.0722 * colour.b
	return total / image.get_width()


func _fail(what: String) -> void:
	_failed = true
	push_error("FAILED: " + what)
