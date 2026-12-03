class_name WorldDetail
extends VBoxContainer
## A world's shared cover and figures beside the routes a rider can open.

signal back_requested
signal route_opened(course: Dictionary)
signal delete_requested(path: String)

var _title: Label = Label.new()
var _overview: ReflowGrid = ReflowGrid.new()
var _confirm_delete: ConfirmationDialog = ConfirmationDialog.new()
var _selected_route: Button
var _selected_path: String = ""
var _path: String = ""


func _init() -> void:
	add_theme_constant_override("separation", 16)
	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	var back: Button = Button.new()
	back.icon = UiIcons.texture("back")
	back.tooltip_text = tr("Back")
	back.pressed.connect(func() -> void: back_requested.emit())
	header.add_child(back)
	_title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_title.add_theme_font_size_override("font_size", 26)
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	header.add_child(CourseCard.type_badge(tr("World")))
	var delete: Button = Button.new()
	delete.icon = UiIcons.texture("bin")
	delete.tooltip_text = tr("Delete world")
	UiTheme.danger_button(delete)
	delete.pressed.connect(_confirm_delete.popup_centered)
	header.add_child(delete)
	add_child(header)
	_overview.expand_room = 55
	_overview.add_theme_constant_override("h_separation", 16)
	_overview.add_theme_constant_override("v_separation", 16)
	var scroll: ScrollContainer = UiTheme.scrolling(_overview)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	add_child(scroll)
	_confirm_delete.title = tr("Delete world?")
	_confirm_delete.ok_button_text = tr("Delete")
	UiTheme.danger_button(_confirm_delete.get_ok_button())
	_confirm_delete.confirmed.connect(func() -> void: delete_requested.emit(_path))
	add_child(_confirm_delete)


func open(card: Dictionary, cover: PackedByteArray, imperial: bool) -> void:
	if _path != card["path"]:
		_selected_path = ""
	_path = card["path"]
	_title.text = card["name"]
	_title.tooltip_text = _title.text
	for child: Node in _overview.get_children():
		_overview.remove_child(child)
		child.queue_free()
	_selected_route = null
	var summary: CourseCard = CourseCard.new(card, imperial, false)
	summary.set_map(cover)
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_overview.add_child(summary)
	var routes: Array = card["routes"]
	_overview.add_child(_route_list(routes, imperial))
	var world: Dictionary = card["world"]
	var names: PackedStringArray = world["routes"]
	_confirm_delete.dialog_text = (
		tr("Deleting it deletes the world %s with all its routes: %s. Your rides on them are kept.")
		% [_title.text, ", ".join(names)]
	)


func selected_path() -> String:
	return _selected_path if not _selected_path.is_empty() else _path


func focus_route() -> void:
	if is_instance_valid(_selected_route) and is_visible_in_tree():
		_selected_route.grab_focus()


func _route_list(routes: Array, imperial: bool) -> PanelContainer:
	var panel: PanelContainer = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.panel())
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var content: VBoxContainer = VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	panel.add_child(content)
	var title: Label = Label.new()
	title.text = tr("Routes")
	title.add_theme_font_size_override("font_size", 18)
	content.add_child(title)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 8)
	content.add_child(grid)
	_add_cell(grid, tr("Route"), true)
	_add_cell(grid, tr("Distance"), true)
	_add_cell(grid, tr("Ascent"), true)
	_add_cell(grid, tr("Est. time"), true)
	for course: Dictionary in routes:
		var button: Button = Button.new()
		button.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		button.text = course["route_name"]
		button.tooltip_text = button.text
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 44
		if course.get("in_progress", false):
			button.icon = UiIcons.texture("pause", 16)
			button.tooltip_text += " · " + tr("In progress")
		button.pressed.connect(_open_route.bind(course, button))
		grid.add_child(button)
		if _selected_route == null or course["path"] == _selected_path:
			_selected_route = button
		var length_m: float = course["length_m"]
		var gain_m: float = course["elevation_gain_m"]
		_add_cell(grid, CourseCard.distance(length_m, imperial))
		_add_cell(grid, CourseCard.ascent(gain_m, imperial))
		var estimate: String = "—"
		if course.get("estimated_s") != null:
			var seconds: float = course["estimated_s"]
			estimate = CourseCard.estimate(seconds)
		_add_cell(grid, estimate)
	return panel


func _open_route(course: Dictionary, button: Button) -> void:
	_selected_route = button
	_selected_path = course["path"]
	route_opened.emit(course)


static func _add_cell(grid: GridContainer, text: String, heading: bool = false) -> void:
	var label: Label = Label.new()
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.text = text
	if grid.get_child_count() % grid.columns != 0:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if heading:
		label.add_theme_color_override("font_color", UiTheme.MUTED)
		label.add_theme_font_size_override("font_size", 13)
	grid.add_child(label)
