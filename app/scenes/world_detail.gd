class_name WorldDetail
extends VBoxContainer
## A world's shared cover and figures beside the routes a rider can open. Pointing at a route
## (or moving the focus onto it) shows its elevation profile under the list and its own picture
## in place of the cover (R318), before the rider opens it. A paid world's licence key is entered,
## changed and removed here, for all its routes; a world without one is marked World locked
## (R323, R326).

signal back_requested
signal route_opened(course: Dictionary)
signal delete_requested(path: String)
## The world's licence key was entered, changed or removed: the gallery is out of date.
signal key_changed

var _title: Label = Label.new()
var _badge_slot: HBoxContainer = HBoxContainer.new()
var _licence: LicenceKeyBox = LicenceKeyBox.new()
## Asks for the key right after the world was imported.
var _key_dialog: AcceptDialog = AcceptDialog.new()
var _dialog_box: LicenceKeyBox = LicenceKeyBox.new(true)
var _overview: ReflowGrid = ReflowGrid.new()
var _confirm_delete: ConfirmationDialog = ConfirmationDialog.new()
var _selected_route: Button
var _selected_path: String = ""
var _path: String = ""
var _orqwa: OrqwaApp
var _summary: CourseCard
var _cover_png: PackedByteArray = PackedByteArray()
var _cover: Texture2D
var _cover_track: PackedVector2Array = PackedVector2Array()
## Each route's picture by its path, decoded the first time the rider points at it.
var _pictures: Dictionary = {}
var _profile_name: Label
var _profile: ElevationProfile
## The focus [method focus_route] gives: it shows the route's profile but keeps the cover.
var _focusing: bool = false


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
	header.add_child(_badge_slot)
	var delete: Button = Button.new()
	delete.icon = UiIcons.texture("bin")
	delete.tooltip_text = tr("Delete world")
	UiTheme.danger_button(delete)
	delete.pressed.connect(_confirm_delete.popup_centered)
	header.add_child(delete)
	add_child(header)
	var licence: PanelContainer = PanelContainer.new()
	licence.add_theme_stylebox_override("panel", UiTheme.panel())
	licence.add_child(_licence)
	_licence.visibility_changed.connect(func() -> void: licence.visible = _licence.visible)
	_licence.key_changed.connect(_on_key_changed)
	add_child(licence)
	_key_dialog.title = tr("World locked")
	_key_dialog.ok_button_text = tr("Later")
	_key_dialog.add_child(_dialog_box)
	_dialog_box.key_changed.connect(_on_key_changed)
	add_child(_key_dialog)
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


func bind(orqwa: OrqwaApp) -> void:
	_orqwa = orqwa
	_licence.bind(orqwa)
	_dialog_box.bind(orqwa)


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
	_cover_png = cover
	_cover = PathCard.map_texture(cover)
	_cover_track = card.get("track", PackedVector2Array())
	_pictures.clear()
	_summary = CourseCard.new(card, imperial, false)
	_summary.show_route(_cover, _cover_track)
	_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_overview.add_child(_summary)
	var routes: Array = card["routes"]
	_overview.add_child(_route_list(routes, imperial))
	_rest()
	var world: Dictionary = card["world"]
	_show_key(world)
	var names: PackedStringArray = world["routes"]
	_confirm_delete.dialog_text = (
		tr("Deleting it deletes the world %s with all its routes: %s. Your rides on them are kept.")
		% [_title.text, ", ".join(names)]
	)


## Asks for the world's licence key, as after importing it, if it is locked on this computer.
func ask_for_key() -> void:
	if not _licence.locked():
		return
	_dialog_box.show_world(_path, _world_now())
	_key_dialog.popup_centered()
	_dialog_box.focus_field()


func _show_key(world: Dictionary) -> void:
	for child: Node in _badge_slot.get_children():
		_badge_slot.remove_child(child)
		child.queue_free()
	var locked: bool = world.get("locked", false)
	_badge_slot.add_child(CourseCard.type_badge(tr("World locked") if locked else tr("World")))
	_licence.show_world(_path, world)


## The world as the library has it now, its key entered, changed or removed since it opened.
func _world_now() -> Dictionary:
	for course: Dictionary in _orqwa.courses():
		if course["path"] == _path:
			return course.get("world", {})
	return {}


func _on_key_changed() -> void:
	var world: Dictionary = _world_now()
	_show_key(world)
	if not world.get("locked", false):
		_key_dialog.hide()
	key_changed.emit()


func selected_path() -> String:
	return _selected_path if not _selected_path.is_empty() else _path


func focus_route() -> void:
	if is_instance_valid(_selected_route) and is_visible_in_tree():
		_focusing = true
		_selected_route.grab_focus()
		_focusing = false


func _route_list(routes: Array, imperial: bool) -> PanelContainer:
	var panel: PanelContainer = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.panel())
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	panel.mouse_exited.connect(_rest)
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
		button.set_meta("course", course)
		button.mouse_entered.connect(_preview.bind(course, true))
		button.focus_entered.connect(func() -> void: _preview(course, not _focusing))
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
	# One place for the profile, below the list rather than below each row, so the rows stay
	# where they are while the pointer moves over them.
	_profile_name = Label.new()
	_profile_name.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_profile_name.add_theme_color_override("font_color", UiTheme.MUTED)
	_profile_name.add_theme_font_size_override("font_size", 13)
	_profile_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	content.add_child(_profile_name)
	_profile = ElevationProfile.new()
	_profile.custom_minimum_size = Vector2(0, 120)
	if _orqwa != null:
		_profile.gradient_colours = _orqwa.profile().get("gradient_colours", false)
	content.add_child(_profile)
	return panel


## Shows `course`'s elevation profile, and with `on_map` its picture in place of the cover.
func _preview(course: Dictionary, on_map: bool) -> void:
	var profile: PackedVector2Array = course.get("profile", PackedVector2Array())
	_profile.set_profile(profile)
	_profile_name.text = course["route_name"]
	if on_map:
		var path: String = course["path"]
		var track: PackedVector2Array = course.get("track", PackedVector2Array())
		_summary.show_route(_picture(path), track)


## With the pointer off the routes: the cover, and the profile of the route with the focus (the
## one last opened, or the first).
func _rest() -> void:
	if not is_instance_valid(_summary):
		return
	_summary.show_route(_cover, _cover_track)
	var route: Button = _selected_route
	var focused: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if focused is Button and focused.has_meta("course") and is_ancestor_of(focused):
		route = focused as Button
	if is_instance_valid(route):
		var course: Dictionary = route.get_meta("course")
		_preview(course, false)


## The route's own picture where the world has one for it that can be read, else the cover.
func _picture(path: String) -> Texture2D:
	if not _pictures.has(path):
		var png: PackedByteArray = _orqwa.course_preview(path) if _orqwa != null else _cover_png
		var texture: Texture2D = null if png == _cover_png else PathCard.map_texture(png)
		_pictures[path] = texture if texture != null else _cover
	return _pictures[path]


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
