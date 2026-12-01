class_name RidePauseScreenshots
extends RefCounted
## The pause and quit controls over a workout, and Ride settings on a course.


static func capture(main: Control, out: String, check: Callable) -> void:
	var tree: SceneTree = main.get_tree()
	var viewport: Viewport = main.get_viewport()
	var locale: String = OS.get_environment("SCREENSHOT_LOCALE")
	TranslationServer.set_locale("en" if locale.is_empty() else locale)
	Input.warp_mouse(Vector2(10, 10))
	var orqwa: OrqwaApp = main.get_node("Orqwa")
	var start: StartPage = main.get_node("StartPage")
	var ride: RideScreen = main.get_node("RideScreen")
	var workout: Dictionary = {"kind": "power", "power_w": 180.0}
	check.call(orqwa.connect_fake_trainer(180.0, 90.0), "fake trainer")
	check.call(orqwa.start_workout(workout, false, false), "workout started")
	start.ride_started.emit({"workout": workout})
	await tree.create_timer(5.0).timeout
	check.call(orqwa.has_unsaved_recording(), "workout recorded")
	ride._bar.pause_requested.emit()
	await tree.create_timer(0.4).timeout
	check.call(ride._pause_dialog.visible, "pause menu")
	viewport.get_texture().get_image().save_png(out.path_join("ride-paused.png"))
	ride._pause_dialog.hide()
	await tree.create_timer(0.3).timeout
	viewport.get_texture().get_image().save_png(out.path_join("ride-paused-banner.png"))
	main.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	await tree.create_timer(0.4).timeout
	var dialog: AcceptDialog = main.get("_quit_dialog")
	check.call(dialog != null and dialog.visible, "quit confirmation")
	if dialog == null:
		return
	viewport.get_texture().get_image().save_png(out.path_join("quit-ride.png"))
	dialog.get_ok_button().pressed.emit()
	ride._bar.pause_requested.emit()
	ride._bar._settings.pressed.emit()
	var settings: RideSettingsDialog = ride._settings_dialog
	await tree.create_timer(0.4).timeout
	check.call(settings.visible and not orqwa.is_paused(), "ride settings open during a workout")
	viewport.get_texture().get_image().save_png(out.path_join("ride-settings.png"))
	settings._tabs.current_tab = settings._hud_page.get_index()
	await tree.create_timer(0.4).timeout
	viewport.get_texture().get_image().save_jpg(out.path_join("hud-editor.jpg"), 0.9)
	print("saved pause, quit confirmation and ride settings")


static func capture_course_settings(ride: RideScreen, out: String) -> void:
	var tree: SceneTree = ride.get_tree()
	var viewport: Viewport = ride.get_viewport()
	var settings: RideSettingsDialog = ride._settings_dialog
	ride._bar._settings.pressed.emit()
	await tree.create_timer(0.5).timeout
	viewport.get_texture().get_image().save_jpg(out.path_join("ride-settings.jpg"), 0.9)
	settings._tabs.current_tab = settings._profile.get_parent().get_index()
	await tree.create_timer(0.5).timeout
	viewport.get_texture().get_image().save_png(out.path_join("ride-profile.png"))
	print("saved course ride settings and profile")
