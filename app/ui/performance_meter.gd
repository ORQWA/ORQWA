class_name PerformanceMeter
extends PanelContainer
## The frame rate and memory in use, over a ride on a computer that shows them (R323): recent
## frame times as a graph, the frames per second, the memory ORQWA holds and the graphics card's.
## It measures only while it is seen.

## Frame times in the graph: about two seconds at 60 fps.
const FRAMES: int = 120
## A frame this long reaches the graph's top: 20 fps.
const GRAPH_S: float = 0.05
## A frame counts as slow beyond its target by this much, as for the ride's hint (R43).
const SLACK: float = 1.15
## The numbers change slower than the graph, to stay readable.
const RATE_EVERY_US: int = 250_000
const MEMORY_EVERY_US: int = 500_000
## From the screen's right and bottom: above the ride's map credits.
const MARGIN: Vector2 = Vector2(24.0, 32.0)
## Room kept free above it: the ride's right column ends there.
const GAP: float = 8.0

var _graph: Control = Control.new()
var _rate: Label = Label.new()
var _memory: Label = Label.new()
## Seconds between frames, oldest first.
var _frames: PackedFloat32Array = PackedFloat32Array()
var _last_us: int = 0
var _rate_at_us: int = 0
var _memory_at_us: int = 0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# At the bottom right, as wide and tall as it needs.
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	var box: StyleBoxFlat = UiTheme.panel()
	box.content_margin_left = 10
	box.content_margin_right = 10
	box.content_margin_top = 6
	box.content_margin_bottom = 6
	add_theme_stylebox_override("panel", box)
	var rows: VBoxContainer = VBoxContainer.new()
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_theme_constant_override("separation", 2)
	add_child(rows)
	var top: HBoxContainer = HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", 8)
	rows.add_child(top)
	_graph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_graph.custom_minimum_size = Vector2(FRAMES, 22)
	_graph.draw.connect(_draw_graph)
	top.add_child(_graph)
	# Wide enough for "144 fps", so the graph does not shift as the number changes.
	_rate.custom_minimum_size = Vector2(64, 0)
	_rate.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_rate.add_theme_font_size_override("font_size", 14)
	top.add_child(_rate)
	_memory.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_memory.add_theme_font_size_override("font_size", 12)
	_memory.add_theme_color_override("font_color", UiTheme.MUTED)
	rows.add_child(_memory)


func _ready() -> void:
	_measure(is_visible_in_tree())


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_node_ready():
		_measure(is_visible_in_tree())


func _process(_delta: float) -> void:
	# The clock, not the delta: simulated rides speed their time up, frames stay as long.
	var now: int = Time.get_ticks_usec()
	if _last_us > 0:
		add_frame((now - _last_us) / 1_000_000.0)
	_last_us = now
	if now >= _rate_at_us:
		_rate_at_us = now + RATE_EVERY_US
		_show_rate()
	if now >= _memory_at_us:
		_memory_at_us = now + MEMORY_EVERY_US
		_show_memory()


## The meter `screen` shows while `on`, `meter` the one it had: made the first time, freed once
## turned off, so that nothing is left to measure.
static func shown(screen: Control, meter: PerformanceMeter, on: bool) -> PerformanceMeter:
	if not on:
		if meter != null:
			meter.queue_free()
		return null
	if meter == null:
		meter = PerformanceMeter.new()
		screen.add_child(meter)
		meter.offset_left = -MARGIN.x
		meter.offset_right = -MARGIN.x
		meter.offset_top = -MARGIN.y
		meter.offset_bottom = -MARGIN.y
	return meter


## How far above its screen's bottom `meter` reaches, with room to spare; 0 without one.
static func reach(meter: PerformanceMeter) -> float:
	return 0.0 if meter == null else MARGIN.y + meter.get_combined_minimum_size().y + GAP


## Takes a frame `seconds` long into the graph.
func add_frame(seconds: float) -> void:
	_frames.append(seconds)
	if _frames.size() > FRAMES:
		_frames.remove_at(0)
	_graph.queue_redraw()


## Frames per second over the last second; 0 before any frame.
func rate() -> float:
	var total: float = 0.0
	var count: int = 0
	for i: int in range(_frames.size() - 1, -1, -1):
		total += _frames[i]
		count += 1
		if total >= 1.0:
			break
	return count / total if total > 0.0 else 0.0


## How long a frame may take: the 60 fps every preset aims for (R43), or the lower limit the
## rider set (R90).
static func target_s() -> float:
	var limit: float = 60.0 if Engine.max_fps <= 0 else minf(Engine.max_fps, 60.0)
	return 1.0 / limit


## A frame's colour in the graph: on time, slow, or as long as two or more.
static func colour(seconds: float) -> Color:
	var target: float = target_s()
	if seconds > target * 2.0:
		return UiTheme.DANGER
	if seconds > target * SLACK:
		return UiTheme.WARNING
	return UiTheme.SUCCESS


## Measures while seen, and not at all while hidden; shown again, it starts afresh, so the time
## it was hidden does not show as one long frame.
func _measure(on: bool) -> void:
	set_process(on)
	_frames.clear()
	_last_us = 0
	_rate_at_us = 0
	_memory_at_us = 0
	_rate.text = tr("%s fps") % "—"
	_graph.queue_redraw()


func _show_rate() -> void:
	var fps: float = rate()
	_rate.text = tr("%s fps") % (str(roundi(fps)) if fps > 0.0 else "—")


func _show_memory() -> void:
	var parts: PackedStringArray = PackedStringArray()
	var held: int = OrqwaCore.app_memory()
	if held > 0:
		parts.append(tr("RAM %s") % UiTheme.bytes(held))
	# Textures and meshes on the graphics card; none without a real renderer.
	var video: int = RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_VIDEO_MEM_USED
	)
	if video > 0:
		parts.append(tr("GPU %s") % UiTheme.bytes(video))
	# Its line stays, empty or not: the ride keeps the right column clear of the meter's height.
	_memory.text = " · ".join(parts)


func _draw_graph() -> void:
	var area: Vector2 = _graph.size
	var width: float = area.x / FRAMES
	# The newest frame on the right, as time runs.
	var x: float = area.x - _frames.size() * width
	for seconds: float in _frames:
		var height: float = area.y * minf(seconds / GRAPH_S, 1.0)
		_graph.draw_rect(Rect2(x, area.y - height, width, height), colour(seconds))
		x += width
	var line: float = area.y * (1.0 - minf(target_s() / GRAPH_S, 1.0))
	_graph.draw_line(Vector2(0.0, line), Vector2(area.x, line), Color(UiTheme.TEXT, 0.35))
