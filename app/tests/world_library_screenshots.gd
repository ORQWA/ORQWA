class_name WorldLibraryScreenshots
extends RefCounted
## World-library controls and previews, using imported worlds without preparing scenery.


static func capture(main: Control, out: String) -> void:
	var tree: SceneTree = main.get_tree()
	var app: OrqwaApp = main.get_node("Orqwa")
	var start: StartPage = main.get_node("StartPage")
	var courses: CoursesTab = start.get("_courses")
	var imported: Array[String] = []
	app.course_added.connect(func(path: String) -> void: imported.append(path))
	var files: PackedStringArray = OS.get_environment("SCREENSHOT_WORLD_FILES").split(":", false)
	if files.is_empty():
		files.append(ProjectSettings.globalize_path("res://../core/fixtures/worlds/test-loop.oqx"))
	for file: String in files:
		var count: int = imported.size()
		app.import_course(file)
		while imported.size() == count:
			await tree.process_frame
	for locale: String in ["en", "de"]:
		TranslationServer.set_locale(locale)
		start._show_gallery()
		courses.clear_filters()
		var chips: GridContainer = courses.get("_chips")
		for chip: Node in chips.find_children("*", "Button", true, false):
			if (chip as Button).text == "World":
				(chip as Button).button_pressed = true
		var kinds: PackedStringArray = courses.query()["kinds"]
		assert(kinds == PackedStringArray(["world"]))
		await tree.create_timer(0.4).timeout
		_save(main, out, "world-courses-" + locale)
		var filters: Button = courses.get("_filters")
		filters.pressed.emit()
		await tree.create_timer(0.3).timeout
		_save(main, out, "world-filters-" + locale)
		var panel: PopupPanel = courses.get("_filter_panel")
		panel.hide()
		var card: Dictionary = courses.world_card(imported[0])
		assert(not card.is_empty())
		courses._open_card(card)
		await tree.create_timer(0.4).timeout
		_save(main, out, "world-routes-" + locale)
		var world: WorldDetail = start.get("_world_detail")
		# The pointer on the last route, which is not the one the page rests on in a world of
		# several.
		var routes: Array[Node] = world.find_children("*", "Button", true, false).filter(
			func(button: Node) -> bool: return button.has_meta("course")
		)
		var pointed: Button = routes[routes.size() - 1]
		pointed.mouse_entered.emit()
		await tree.create_timer(0.3).timeout
		_save(main, out, "world-route-hover-" + locale)
		var route: Button = world.get("_selected_route")
		route.pressed.emit()
		var detail: CourseDetail = start.get("_detail")
		while not app.has_route() or app.loaded_course() != detail.get("_path"):
			await tree.process_frame
		await tree.create_timer(0.4).timeout
		_save(main, out, "world-detail-" + locale)
	TranslationServer.set_locale("en")


static func _save(main: Control, out: String, name: String) -> void:
	main.get_viewport().get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("saved ", name)
