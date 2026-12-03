class_name RideChart
extends Control
## A recorded ride over time: elevation as a muted area, power, heart rate and cadence as lines,
## each scaled to its own range and each one the rider can hide (R73). Live during a workout,
## heart rate can instead keep a fixed range with the target to hold drawn across it (R56).

const PADDING: float = 6.0
const ELEVATION: Color = Color(1, 1, 1, 0.08)
const CADENCE_MIN_RANGE: float = 120.0

## Heart rate drawn from `x` to `y` bpm instead of its own range; zero for its own.
var heart_rate_range: Vector2 = Vector2.ZERO:
	set(value):
		heart_rate_range = value
		queue_redraw()
## A heart rate to hold, drawn as a dashed line; 0 for none.
var heart_rate_target: float = 0.0:
	set(value):
		heart_rate_target = value
		queue_redraw()
## Power drawn from `x` to `y` watts instead of from zero to above its highest value; zero for
## that. A structured workout's steps drawn behind share it.
var power_range: Vector2 = Vector2.ZERO:
	set(value):
		power_range = value
		queue_redraw()
## The time axis spans at least this many seconds, so a live chart does not stretch its start.
var min_duration: float = 1.0

var _elevation: PackedVector2Array = PackedVector2Array()
var _power: PackedVector2Array = PackedVector2Array()
var _heart_rate: PackedVector2Array = PackedVector2Array()
var _cadence: PackedVector2Array = PackedVector2Array()
## The series the rider hid, by name: `elevation`, `power`, `heart_rate` or `cadence`.
var _hidden: Dictionary[String, bool] = {}
var _duration: float = 1.0


## Series of `(elapsed s, value)` points, as `OrqwaApp.ride_detail()` returns them.
func set_series(
	elevation: PackedVector2Array,
	power: PackedVector2Array,
	heart_rate: PackedVector2Array,
	cadence: PackedVector2Array = PackedVector2Array()
) -> void:
	_elevation = elevation
	_power = power
	_heart_rate = heart_rate
	_cadence = cadence
	_duration = maxf(min_duration, 1.0)
	for series: PackedVector2Array in [elevation, power, heart_rate, cadence]:
		if not series.is_empty():
			_duration = maxf(_duration, series[series.size() - 1].x)
	queue_redraw()


## Shows or hides the series `name` (`elevation`, `power`, `heart_rate`, `cadence`); the
## others keep their own scales.
func set_shown(name: String, shown: bool) -> void:
	if shown:
		_hidden.erase(name)
	else:
		_hidden[name] = true
	queue_redraw()


func is_shown(name: String) -> bool:
	return not _hidden.has(name)


## A legend key in the series' colour that hides its line from this chart and shows it again;
## a hidden one is dimmed (R73).
func legend_key(series: String, key_name: String, key_color: Color) -> Button:
	var key: Button = Button.new()
	key.toggle_mode = true
	key.button_pressed = is_shown(series)
	# Without a button's padding, so the keys line up with the chart as labels would.
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		key.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	key.focus_mode = Control.FOCUS_NONE
	key.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	# As `UiTheme.caption()`: translated before upper-casing.
	key.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	key.text = tr(key_name).to_upper()
	key.tooltip_text = tr("Show or hide in the chart")
	key.add_theme_font_size_override("font_size", 11)
	_color_key(key, key_color)
	key.toggled.connect(
		func(shown: bool) -> void:
			set_shown(series, shown)
			_color_key(key, key_color)
	)
	return key


func _color_key(key: Button, key_color: Color) -> void:
	var color: Color = key_color if key.button_pressed else Color(UiTheme.MUTED, 0.4)
	for state: String in [
		"font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"
	]:
		key.add_theme_color_override(state, color)


func _draw() -> void:
	if _elevation.size() >= 2 and is_shown("elevation"):
		var area: PackedVector2Array = _scaled(_elevation, _range(_elevation, 30.0, false))
		var bottom: float = size.y
		for i: int in range(area.size() - 1):
			var a: Vector2 = area[i]
			var b: Vector2 = area[i + 1]
			draw_primitive(
				PackedVector2Array([a, b, Vector2(b.x, bottom), Vector2(a.x, bottom)]),
				PackedColorArray([ELEVATION, ELEVATION, ELEVATION, ELEVATION]),
				PackedVector2Array()
			)
	var heart_range: Vector2 = heart_rate_range
	if heart_range == Vector2.ZERO and _heart_rate.size() >= 2:
		heart_range = _range(_heart_rate, 20.0, false)
	var heart_rate_shown: bool = is_shown("heart_rate")
	if heart_rate_target > 0.0 and heart_range != Vector2.ZERO and heart_rate_shown:
		var y: float = _y(heart_rate_target, heart_range)
		var color: Color = UiTheme.HEART_RATE_COLOR
		color.a = 0.55
		draw_dashed_line(Vector2(0.0, y), Vector2(size.x, y), color, 1.0, 6.0)
	if _cadence.size() >= 2 and is_shown("cadence"):
		# At least 0–120 rpm, so a steady cadence does not sit on the power line.
		var rpm_range: Vector2 = _range(_cadence, CADENCE_MIN_RANGE, true)
		draw_polyline(_scaled(_cadence, rpm_range), UiTheme.CADENCE_COLOR, 1.5, true)
	if _heart_rate.size() >= 2 and heart_rate_shown:
		draw_polyline(_scaled(_heart_rate, heart_range), UiTheme.HEART_RATE_COLOR, 1.5, true)
	if _power.size() >= 2 and is_shown("power"):
		var watts_range: Vector2 = (
			power_range if power_range != Vector2.ZERO else _range(_power, 50.0, true)
		)
		draw_polyline(_scaled(_power, watts_range), UiTheme.POWER_COLOR, 2.0, true)


## The value range of a series, at least `min_range` so flat data stays flat. Power and cadence
## read best from zero, with headroom above the highest value.
func _range(series: PackedVector2Array, min_range: float, from_zero: bool) -> Vector2:
	var low: float = series[0].y
	var high: float = series[0].y
	for point: Vector2 in series:
		low = minf(low, point.y)
		high = maxf(high, point.y)
	if from_zero:
		low = 0.0
		high *= 1.2
	return Vector2(low, maxf(high, low + min_range))


## Screen points for a series drawn over `value_range`.
func _scaled(series: PackedVector2Array, value_range: Vector2) -> PackedVector2Array:
	var points: PackedVector2Array = PackedVector2Array()
	for point: Vector2 in series:
		points.append(Vector2(point.x / _duration * size.x, _y(point.y, value_range)))
	return points


func _y(value: float, value_range: Vector2) -> float:
	var height: float = size.y - 2.0 * PADDING
	var share: float = (value - value_range.x) / maxf(value_range.y - value_range.x, 1e-6)
	return PADDING + height * (1.0 - clampf(share, 0.0, 1.0))
