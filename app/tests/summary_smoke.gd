extends SceneTree
## Finished rides open their quick summary without another click (R113).

var _failed: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1024, 640)
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var orqwa: OrqwaApp = main.get_node("Orqwa")
	var start: StartPage = main.get_node("StartPage")
	var ride: RideScreen = main.get_node("RideScreen")
	var summary: RideSummaryDialog = main.get("_quick_summary")
	var detail: HistoryScreen = main.get_node("HistoryScreen")
	var path: String = OS.get_user_data_dir().path_join("summary-smoke.gpx")
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(
		(
			"<gpx><trk><name>Finish test</name><trkseg>"
			+ '<trkpt lat="46" lon="7"><ele>500</ele></trkpt>'
			+ '<trkpt lat="46.00005" lon="7"><ele>500</ele></trkpt>'
			+ "</trkseg></trk></gpx>"
		)
	)
	file.close()
	orqwa.load_route(path, true)
	await orqwa.route_loaded
	_check(orqwa.connect_fake_trainer(250.0, 90.0), "fake trainer connected")
	_check(orqwa.start_ride(50.0, false, {"kind": "none"}), "short route started")
	start.ride_started.emit(start.ride_options())
	var until: int = Time.get_ticks_msec() + 15000
	while not summary.visible and Time.get_ticks_msec() < until:
		await process_frame
	_check(summary.visible, "crossing the finish opens the summary automatically")
	_check(ride.visible and not detail.visible, "the dialog stays over the ride")
	_check(not orqwa.ambient_sound_active(), "finishing stops the core audio stream")
	await process_frame
	var sound: RideSound = ride.get("_sound")
	_check(not sound.playing, "the finished ride's playback stops behind the quick summary")
	var bar: RideBar = ride.get("_bar")
	var back: Button = bar.get("_back")
	_check(not back.visible, "a saved ride needs no extra finish button")
	var stats: ReflowGrid = summary.get("_stats")
	var captions: Array[String] = []
	for cell: Node in stats.get_children():
		captions.append((cell.get_child(0) as Label).text)
	_check(
		captions.has("Time") and captions.has("Distance") and captions.has("Avg power"),
		"key figures shown: %s" % [captions]
	)
	var saved: String = summary.get("_path")
	var recap: RideRecap = summary.get("_recap")
	# Earlier runs may have ridden the course already: then it tells of the week, if anything.
	_check(
		not recap.text.contains("{") and not recap.text.contains("enjoy"),
		"at most one line, looking back on the ride (R124): %s" % recap.text
	)
	# A record uses its own duration's watts; other efforts in the curve are not PRs.
	var record_ride: Dictionary = {}
	for entry: Dictionary in orqwa.history():
		if entry["path"] == saved:
			record_ride = entry.duplicate(true)
	record_ride["power_records"] = PackedFloat64Array([5.0, 60.0])
	record_ride["power_curve"] = PackedVector2Array(
		[Vector2(60, 321.4), Vector2(5, 789.6), Vector2(300, 123)]
	)
	summary.call("_show_ride", record_ride)
	var records: PowerRecordBadges = summary.get("_power_records")
	_check(records.visible and records.get_child_count() == 2, "only power PRs get badges")
	record_ride["assisted"] = true
	summary.call("_show_ride", record_ride)
	_check(
		summary._assisted.visible and records.visible,
		"assisted rides are labelled and keep real power records"
	)
	record_ride["assisted"] = false
	# Segment times (R304), as a card told at the finish may have gone with the ride screen.
	record_ride["simulated"] = true
	record_ride["segments"] = [
		{"name": "Wabern sprint", "time_s": 41.0, "avg_power": 412.4, "record": false},
		{"name": "Gurten wall", "time_s": 125.0, "avg_power": null, "record": true},
	]
	summary.call("_show_ride", record_ride)
	var segments: VBoxContainer = summary.get("_segments")
	var rows: Array[String] = []
	for row: Node in segments.get_children().slice(1):
		rows.append("%s %s" % [(row.get_child(0) as Label).text, (row.get_child(1) as Label).text])
	_check(
		segments.visible and rows == ["Wabern sprint 0:41 · 412 W", "Gurten wall 2:05  ★"],
		"the ride's segment times and power, its best starred: %s" % [rows]
	)
	_check(
		summary._assisted.visible and summary._assisted.text == "Simulated ride · no records",
		"simulated rides are labelled"
	)
	record_ride["simulated"] = false
	record_ride["segments"] = []
	summary.call("_show_ride", record_ride)
	_check(not segments.visible and not summary._assisted.visible, "no segments, no label")
	var five_seconds: Label = records.get_child(0)
	var one_minute: Label = records.get_child(1)
	_check(
		five_seconds.text == "★ Best 5 s: 790 W" and one_minute.text == "★ Best 1 min: 321 W",
		"power PR durations and watts: %s, %s" % [five_seconds.text, one_minute.text]
	)
	record_ride["power_records"] = PackedFloat64Array()
	summary.call("_show_ride", record_ride)
	_check(not records.visible and records.get_child_count() == 0, "no stale power PR badges")
	# Missing readings are omitted, and distance and climbing follow the rider's units.
	var rider: Dictionary = orqwa.profile()
	var rider_id: String = rider["id"]
	var imperial: Dictionary = rider.duplicate(true)
	imperial["units"] = "imperial"
	orqwa.save_profile(rider_id, imperial)
	var missing_sensors: Dictionary = {
		"elapsed_s": 3661.0,
		"distance_m": 1609.344,
		"elevation_gain_m": 304.8,
		"avg_power": null,
		"avg_heart_rate": null,
		"avg_cadence": null,
	}
	summary.call("_fill_stats", missing_sensors)
	_check(stats.get_child_count() == 3, "missing sensor values have no figure")
	var distance: Label = stats.get_child(1).get_child(1)
	var climbing: Label = stats.get_child(2).get_child(1)
	_check(distance.text == "1.0 mi" and climbing.text == "1000 ft", "imperial figures")
	orqwa.save_profile(rider_id, rider)
	var title: EditableTitle = summary.get("_title")
	title.text = "Finish summary test"
	summary.get_ok_button().pressed.emit()
	await process_frame
	_check(start.visible and not summary.visible, "Done returns home")
	var named: bool = false
	for entry: Dictionary in orqwa.history():
		if entry["path"] == saved:
			named = entry["name"] == "Finish summary test"
	_check(named, "the quick summary keeps the ride's name")
	orqwa.delete_ride(saved)

	# Replay #710 from the workout and pause controls.
	await _pause_and_finish(main, orqwa, start, ride)
	_check(summary.visible, "Finish & save opens the same dialog")
	saved = summary.get("_path")
	_check(
		(
			not orqwa.has_unsaved_recording()
			and orqwa.history().any(func(entry: Dictionary) -> bool: return entry["path"] == saved)
		),
		"the finished workout is in History"
	)
	summary.custom_action.emit(&"details")
	_check(not summary.visible and detail.visible, "View details opens charts and uploads")
	detail.go_back()
	_check(start.visible, "details return home")
	main.call("_show_quick_summary", saved)
	summary.canceled.emit()
	_check(start.visible and FileAccess.file_exists(saved), "closing keeps the saved ride")
	main.call("_show_quick_summary", saved)
	summary.custom_action.emit(&"discard")
	var confirm: ConfirmationDialog = summary.get("_confirm_discard")
	_check(confirm.visible and FileAccess.file_exists(saved), "discard asks before deleting")
	confirm.hide()
	confirm.confirmed.emit()
	_check(not FileAccess.file_exists(saved) and start.visible, "confirmed discard returns home")

	await _finish_and_abort_from_settings(orqwa, start, ride, summary)
	await _discard_paused_workout(orqwa, start, ride)
	_check(start.visible and not summary.visible, "aborted rides show no summary")
	await _continuation(main, orqwa, start, ride, summary, path)
	DirAccess.remove_absolute(path)
	await _confirm_quit(main, orqwa, start)
	main.free()
	if not _failed:
		print("SUMMARY SMOKE TEST PASSED")
	quit(1 if _failed else 0)


func _pause_and_finish(main: Control, orqwa: OrqwaApp, start: StartPage, ride: RideScreen) -> void:
	await _record_workout(orqwa, start)
	_cancel_quit(main, root)
	_check(not orqwa.is_paused(), "canceling quit leaves a running workout running")
	var bar: RideBar = ride.get("_bar")
	var pause: RidePauseDialog = ride.get("_pause_dialog")
	var settings: RideSettingsDialog = ride.get("_settings_dialog")
	var pause_button: Button = bar.get("_pause")
	var resume: Button = pause.get("_resume")
	var finish: Button = pause.get("_finish")
	var banner: Control = ride.get_node("%PauseBanner")
	pause_button.pressed.emit()
	await process_frame
	_check(orqwa.is_paused() and pause.visible and resume.has_focus(), "pause focuses Resume ride")
	_check(not banner.visible, "the open pause menu shows the pause state")
	for button: Button in [resume, finish]:
		var ring: StyleBoxFlat = button.get_theme_stylebox("focus") as StyleBoxFlat
		_check(ring.border_color == UiTheme.SUCCESS, "green actions have a matching focus ring")
	var discard: Button = pause.get("_discard")
	var discard_ring: StyleBoxFlat = discard.get_theme_stylebox("focus") as StyleBoxFlat
	_check(discard_ring.border_color == UiTheme.DANGER, "discard has a red focus ring")
	_cancel_quit(main, pause)
	_check(orqwa.is_paused() and pause.visible, "canceling quit preserves the paused workout")
	var settings_button: Button = pause.get("_settings")
	var settings_style: StyleBoxFlat = settings_button.get_theme_stylebox("normal") as StyleBoxFlat
	_check(settings_style.bg_color == Color(UiTheme.ACCENT, 0.2), "settings uses the accent colour")
	settings_button.pressed.emit()
	await process_frame
	_check(
		settings.visible and not pause.visible and settings._back.text == "Back to pause menu",
		"pause opens contextual settings"
	)
	settings._back.pressed.emit()
	await process_frame
	_check(pause.visible and not settings.visible and orqwa.is_paused(), "settings return to pause")
	pause.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	await process_frame
	_check(
		not pause.visible and banner.visible and orqwa.is_paused(),
		"closing the pause menu leaves the banner and keeps the workout paused"
	)
	_check(banner.find_children("*", "Button").is_empty(), "pause banner only shows status")
	pause_button.pressed.emit()
	_check(not orqwa.is_paused() and not banner.visible, "the control bar still resumes a ride")
	var was_folded: bool = bar.folded
	bar.folded = true
	var key: InputEventKey = InputEventKey.new()
	key.keycode = KEY_P
	key.pressed = true
	root.push_input(key)
	_check(pause.visible and orqwa.is_paused(), "P opens the pause menu with the bar folded")
	bar.folded = was_folded
	resume.pressed.emit()
	_check(
		not orqwa.is_paused() and not banner.visible and not pause.visible,
		"Resume ride closes the pause menu and clears the banner"
	)
	ride.set_overlay(true)
	ride._overlay_hud.pause_requested.emit()
	_check(orqwa.is_paused() and not pause.visible, "pausing in the overlay keeps the compact view")
	ride.set_overlay(false)
	await process_frame
	_check(pause.visible and orqwa.is_paused(), "Full view opens the paused ride menu directly")
	finish.pressed.emit()
	await process_frame
	await process_frame


func _cancel_quit(main: Control, owner: Window) -> void:
	main.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	var dialog: AcceptDialog = main.get("_quit_dialog")
	_check(dialog != null and dialog.visible, "window close asks about the unsaved workout")
	if dialog == null:
		return
	_check(dialog.get_parent() == owner, "quit confirmation opens over the current window")
	_check(dialog.get_ok_button().has_focus(), "quit confirmation focuses Cancel")
	main.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	var same_dialog: AcceptDialog = main.get("_quit_dialog")
	_check(same_dialog == dialog, "a second close keeps the same confirmation")
	dialog.get_ok_button().pressed.emit()
	var quitting: bool = main.get("_quitting")
	_check(not dialog.visible and not quitting, "Cancel closes only the confirmation")


func _discard_paused_workout(orqwa: OrqwaApp, start: StartPage, ride: RideScreen) -> void:
	await _record_workout(orqwa, start)
	var bar: RideBar = ride.get("_bar")
	var pause: RidePauseDialog = ride.get("_pause_dialog")
	var pause_button: Button = bar.get("_pause")
	pause_button.pressed.emit()
	var discard: Button = pause.get("_discard")
	discard.pressed.emit()
	var confirm: AcceptDialog = pause.get("_confirm_discard")
	_check(confirm.visible and orqwa.has_unsaved_recording(), "discard asks before losing progress")
	confirm.get_ok_button().pressed.emit()
	_check(not confirm.visible and pause.visible and orqwa.is_paused(), "cancel returns to pause")
	discard.pressed.emit()
	confirm.custom_action.emit(&"discard")
	await process_frame
	_check(not orqwa.has_unsaved_recording(), "confirmed discard removes the recording")


func _finish_and_abort_from_settings(
	orqwa: OrqwaApp, start: StartPage, ride: RideScreen, summary: RideSummaryDialog
) -> void:
	var gear: Button = ride._bar._settings
	var settings: RideSettingsDialog = ride._settings_dialog
	await _record_workout(orqwa, start)
	gear.pressed.emit()
	await process_frame
	_check(settings.visible and not orqwa.is_paused(), "gear opens settings while riding")
	_check(settings._back.has_focus(), "Back stays focused in ride settings")
	_check(
		settings._tabs.get_global_rect().end.x <= settings._back.get_global_rect().position.x,
		"ride actions have their own column beside the settings"
	)
	_check(
		settings._abort.position.y < settings._back.position.y,
		"Back stays separate from the actions that end the ride"
	)
	var abort_ring: StyleBoxFlat = settings._abort.get_theme_stylebox("focus") as StyleBoxFlat
	_check(abort_ring.border_color == UiTheme.DANGER, "Abort uses a matching red focus ring")
	settings._finish.pressed.emit()
	await process_frame
	await process_frame
	_check(summary.visible and not settings.visible, "Finish & save from settings opens summary")
	if summary.visible:
		var saved: String = summary.get("_path")
		_check(FileAccess.file_exists(saved), "settings save writes the workout")
		summary.get_ok_button().pressed.emit()
		orqwa.delete_ride(saved)

	await _record_workout(orqwa, start)
	var saved_count: int = orqwa.history().size()
	gear.pressed.emit()
	settings._abort.pressed.emit()
	var confirm: RideDiscardDialog = settings.get("_confirm_discard")
	_check(confirm.visible and orqwa.has_unsaved_recording(), "Abort asks before discarding")
	_check(confirm.get_ok_button().has_focus(), "Cancel is focused in confirmation")
	confirm.get_ok_button().pressed.emit()
	_check(settings.visible and not confirm.visible, "Cancel returns to ride settings")
	_check(not orqwa.is_paused() and orqwa.has_unsaved_recording(), "Cancel keeps recording")
	settings._abort.pressed.emit()
	var discard: Button = _footer_button(confirm, "Discard ride")
	if discard == null:
		return
	discard.pressed.emit()
	await process_frame
	_check(
		start.visible and not settings.visible and not confirm.visible,
		"confirmed abort closes both dialogs and returns home"
	)
	_check(
		not orqwa.has_unsaved_recording() and orqwa.history().size() == saved_count,
		"confirmed abort drops the recording without saving"
	)


func _footer_button(dialog: AcceptDialog, label: String) -> Button:
	for child: Node in dialog.get_ok_button().get_parent().get_children():
		var button: Button = child as Button
		if button != null and button.text == label:
			return button
	_check(false, "dialog is missing " + label)
	return null


func _record_workout(orqwa: OrqwaApp, start: StartPage) -> void:
	var workout: Dictionary = {"kind": "power", "power_w": 180.0}
	_check(orqwa.start_workout(workout, false, false), "constant-power workout starts")
	start.ride_started.emit({"workout": workout})
	await create_timer(1.2).timeout
	_check(orqwa.has_unsaved_recording(), "the workout has unsaved samples")


func _confirm_quit(main: Control, orqwa: OrqwaApp, start: StartPage) -> void:
	await _record_workout(orqwa, start)
	var saved_count: int = orqwa.history().size()
	main.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	var dialog: AcceptDialog = main.get("_quit_dialog")
	_check(dialog != null and dialog.visible, "quit asks before discarding the last workout")
	if dialog == null:
		return
	dialog.custom_action.emit(&"quit")
	var quitting: bool = main.get("_quitting")
	_check(
		quitting and not orqwa.has_unsaved_recording() and orqwa.history().size() == saved_count,
		"Quit without saving drops the recording and starts shutdown"
	)


func _continuation(
	main: Control,
	orqwa: OrqwaApp,
	start: StartPage,
	ride: RideScreen,
	summary: RideSummaryDialog,
	path: String
) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(
		(
			'<gpx><trk><name>Continue test</name><trkseg><trkpt lat="46" lon="7">'
			+ '<ele>500</ele></trkpt><trkpt lat="46.004" lon="7"><ele>500</ele></trkpt>'
			+ "</trkseg></trk></gpx>"
		)
	)
	file.close()
	orqwa.load_route(path, true)
	await orqwa.course_added
	orqwa.reset_continuation()
	_check(orqwa.start_ride(50.0, false, {"kind": "none"}), "unfinished course starts")
	start.ride_started.emit(start.ride_options())
	await create_timer(1.3).timeout
	ride.call("_on_finish_requested")
	await process_frame
	var question: ContinuationDialog = ride.get("_continuation_dialog")
	_check(question.visible and ride.visible, "continuation question opens over the course")
	_check(
		(
			question.title == "Continue another day?"
			and question._save_point.text == "Yes"
			and question._not_now.text == "No"
		),
		"the question uses plain language with Yes and No"
	)
	var yes_style: StyleBoxFlat = question._save_point.get_theme_stylebox("normal")
	var no_style: StyleBoxFlat = question._not_now.get_theme_stylebox("normal")
	_check(
		(
			Color(yes_style.bg_color, 1.0).is_equal_approx(UiTheme.ACCENT)
			and Color(no_style.bg_color, 1.0).is_equal_approx(UiTheme.DANGER)
		),
		"Yes is blue and No is red"
	)
	_check(not start.visible and not summary.visible, "question comes before summary and home")
	_check(orqwa.is_paused(), "question pauses the ride")
	var stopped: float = orqwa.ride_state()["position_m"]
	await create_timer(0.2).timeout
	var still_stopped: float = orqwa.ride_state()["position_m"]
	_check(is_equal_approx(still_stopped, stopped), "position stays still")
	_check(
		question._save_point.size.is_equal_approx(question._not_now.size),
		(
			"question actions have equal dimensions: %s / %s"
			% [question._save_point.size, question._not_now.size]
		)
	)
	question._save_point.pressed.emit()
	await process_frame
	_check(summary.visible and not question.visible, "Yes proceeds to the summary")
	var first: String = summary.get("_path")
	var point: Dictionary = orqwa.continuation_point()
	_check(not point.is_empty(), "Yes saves your place")
	var progressing: Dictionary = orqwa.course_library({"in_progress": true})
	var groups: Array = progressing["groups"]
	_check(groups.size() == 1, "In progress returns the course with a saved point")
	var filtered_courses: Array = groups[0]["courses"] if not groups.is_empty() else []
	_check(filtered_courses.size() == 1, "In progress excludes courses without saved points")
	summary.confirmed.emit()
	var course: Dictionary = {}
	for entry: Dictionary in orqwa.courses():
		if entry["path"] == orqwa.loaded_course():
			course = entry
	var in_progress: bool = course.get("in_progress", false)
	_check(in_progress, "gallery marks the course in progress")
	start.call("_open_course", course)
	var page: CourseDetail = start.get("_detail")
	for locale: String in ["en", "de"]:
		TranslationServer.set_locale(locale)
		page.refresh_records()
		await process_frame
		await process_frame
		var primary: Button = page.get("_continue_button")
		var from_start: Button = page.get("_from_start")
		var reset: Button = page.get("_reset_progress")
		_check(
			(
				primary.size.is_equal_approx(from_start.size)
				and primary.size.is_equal_approx(reset.size)
			),
			"equal continuation actions in " + locale
		)
		var profile: ElevationProfile = page.get("_profile")
		var marker: float = profile.get("_rider_distance")
		_check(is_equal_approx(marker, stopped), "profile marks saved point")
		var map: PathCard = page.get("_path_card")
		var saved_position: Dictionary = map.get("_marker")
		var expected: Dictionary = orqwa.course_position(stopped)
		_check(saved_position == expected, "map and profile mark the same saved course position")
		_check(map._marker_screen_position().is_finite(), "the saved map marker is visible")
	TranslationServer.set_locale("en")
	_check(orqwa.continue_ride(50.0, false, {"kind": "none"}), "Continue ride starts")
	var state: Dictionary = orqwa.ride_state()
	var position: float = state["position_m"]
	var metrics: Dictionary = state["metrics"]
	var distance: float = metrics["distance"]
	var elapsed: float = state["elapsed_s"]
	_check(is_equal_approx(position, stopped), "continued course starts at saved point")
	_check(distance == 0.0 and elapsed == 0.0, "today starts from zero")
	start.ride_started.emit(start.ride_options())
	await create_timer(1.3).timeout
	ride.call("_on_finish_requested")
	await process_frame
	question._not_now.grab_focus()
	for pressed: bool in [true, false]:
		var key: InputEventKey = InputEventKey.new()
		key.keycode = KEY_ENTER
		key.pressed = pressed
		question.push_input(key)
	await process_frame
	_check(
		summary.visible and orqwa.continuation_point() == point,
		"Enter on No preserves the old point"
	)
	var second: String = summary.get("_path")
	summary.confirmed.emit()
	page.call("_on_reset_progress")
	_check(orqwa.continuation_point().is_empty(), "Reset progress clears the point")
	var map: PathCard = page.get("_path_card")
	var cleared_marker: Dictionary = map.get("_marker")
	_check(cleared_marker.is_empty(), "Reset progress clears the map marker")
	progressing = orqwa.course_library({"in_progress": true})
	groups = progressing["groups"]
	_check(groups.is_empty(), "reset removes the course from the In progress filter")
	_check(
		FileAccess.file_exists(first) and FileAccess.file_exists(second), "reset keeps activities"
	)
	_check(orqwa.start_ride(50.0, false, {"kind": "none"}), "From start starts")
	var start_position: float = orqwa.ride_state()["position_m"]
	_check(start_position == 0.0, "From start starts at the beginning")
	orqwa.abort_ride()
	orqwa.delete_ride(first)
	orqwa.delete_ride(second)
	main.call("_back_home")


func _check(condition: bool, what: String) -> void:
	if not condition:
		_failed = true
		push_error("SUMMARY SMOKE TEST FAILED: " + what)
