class_name RideSettingsDialog
extends AcceptDialog
## Everything that can be changed during a ride, in one place (R48): the workout (R56), the
## ride options (camera, difficulty, descents, time of day, weather), the rider's HUD and
## profile (R98), applied as they change; the devices, to reconnect them (R69); group voice's
## volume beside the ride's sounds (R194).

signal options_changed(options: Dictionary)
signal workout_changed(workout: Dictionary)
signal hud_changed(layout: PackedStringArray)
## The rider changed their profile (R98): all of it, shaped like `OrqwaApp.profile()`.
signal profile_changed(profile: Dictionary)
signal finish_requested
signal discard_requested

var _tabs: TabContainer = TabContainer.new()
var _workout: WorkoutOptions = WorkoutOptions.new()
var _options: RideOptions = RideOptions.new()
var _hud: HudEditor = HudEditor.new()
var _hud_page: VBoxContainer = VBoxContainer.new()
var _hud_context: Label = Label.new()
var _profile: RideProfile = RideProfile.new()
var _devices: RideDevices = RideDevices.new()
var _back: Button = Button.new()
var _finish: Button = Button.new()
var _abort: Button = Button.new()
var _confirm_discard: RideDiscardDialog = RideDiscardDialog.new()
var _orqwa: OrqwaApp
## The units the HUD editor shows its figures in, to follow the rider's.
var _imperial: bool = false


func _ready() -> void:
	theme = UiTheme.build()
	title = tr("Ride settings")
	get_ok_button().hide()
	set_pause_context(false)
	min_size = Vector2i(860, 270)
	_build_actions()
	_confirm_discard.discard_requested.connect(discard_requested.emit)
	add_child(_confirm_discard)
	_workout.name = tr("Workout")
	_tabs.add_child(_workout)
	_options.name = tr("Ride", "ride_tab")
	_tabs.add_child(_options)
	_hud_page.name = tr("HUD")
	_hud_page.add_child(_hud_context)
	_hud_page.add_child(_hud)
	_tabs.add_child(_hud_page)
	var profile_page: ScrollContainer = UiTheme.scrolling(_profile)
	profile_page.name = tr("Profile")
	_tabs.add_child(profile_page)
	_devices.name = tr("Devices")
	_tabs.add_child(_devices)
	_translate_ride_tab()
	_workout.changed.connect(_on_workout_changed)
	_options.changed.connect(func() -> void: options_changed.emit(_options.options()))
	_options.voice_volume_changed.connect(
		func(volume: float) -> void:
			if _orqwa != null:
				_orqwa.group_voice_volume(volume / 100.0)
	)
	_hud.layout_changed.connect(func(layout: PackedStringArray) -> void: hud_changed.emit(layout))
	_profile.changed.connect(_on_profile_changed)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		_translate_ride_tab()


func _translate_ride_tab() -> void:
	if is_instance_valid(_options) and _options.get_parent() == _tabs:
		_tabs.set_tab_title(_options.get_index(), tr("Ride", "ride_tab"))


## Settings apply immediately. The close button names the screen behind them.
func set_pause_context(paused: bool) -> void:
	_back.text = tr("Back to pause menu") if paused else tr("Back to ride")


## Closes any nested confirmation when the ride ends through another control.
func dismiss() -> void:
	_confirm_discard.hide()
	hide()


func _build_actions() -> void:
	var body: HBoxContainer = HBoxContainer.new()
	body.add_theme_constant_override("separation", 18)
	_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(_tabs)
	var divider: VSeparator = VSeparator.new()
	var rule: StyleBoxLine = StyleBoxLine.new()
	rule.color = Color(UiTheme.TEXT, 0.16)
	var vertical: StyleBoxLine = rule.duplicate() as StyleBoxLine
	vertical.vertical = true
	divider.add_theme_stylebox_override("separator", vertical)
	body.add_child(divider)
	var actions: VBoxContainer = VBoxContainer.new()
	actions.custom_minimum_size.x = 218.0
	actions.add_theme_constant_override("separation", 10)
	UiTheme.navigation_button(_back)
	_back.pressed.connect(
		func() -> void:
			hide()
			confirmed.emit()
	)
	_finish.text = tr("Finish & save")
	UiTheme.success_button(_finish)
	_finish.pressed.connect(finish_requested.emit)
	_abort.text = tr("Abort without saving")
	UiTheme.danger_button(_abort)
	_abort.pressed.connect(_confirm_discard.ask)
	for button: Button in [_back, _finish, _abort]:
		button.custom_minimum_size.y = 48.0
	var separation: HSeparator = HSeparator.new()
	separation.add_theme_stylebox_override("separator", rule)
	actions.add_child(_back)
	actions.add_child(_finish)
	actions.add_child(separation)
	actions.add_child(_abort)
	body.add_child(actions)
	add_child(body)


## Shows the devices of `orqwa` and reconnects them (R69), and shows its rider's profile.
func bind(orqwa: OrqwaApp) -> void:
	_orqwa = orqwa
	_options.bind(orqwa)
	_devices.bind(orqwa)


## The rider's heart-rate zones, FTP and structured workouts, for changing a workout (see
## `WorkoutOptions`); files are imported before a ride, not during it. The workout shown
## stays, also when the rider's FTP changed while the dialog is open (R98).
func configure_workout(zones: PackedVector2Array, ftp_w: float, plans: Array) -> void:
	var shown: Dictionary = _workout.workout()
	_workout.configure(zones, ftp_w)
	_workout.set_plans(plans)
	_workout.allow_import(false)
	if visible:
		_workout.set_workout(shown)


## Opens the dialog showing the ride's current `options` and HUD `layout`; `world_options`
## false shows those of a ride along a video instead of those of the 3D world. A workout's
## options carry `workout` and `on_course` (see `StartPage.ride_started`): its workout shows,
## and a workout on its own has no ride options.
func edit(
	options: Dictionary, layout: PackedStringArray, imperial: bool, world_options: bool = true
) -> void:
	var workout: Dictionary = options.get("workout", {})
	var on_course: bool = options.get("on_course", false)
	var shared: bool = _orqwa != null and _orqwa.group_status().get("workout_shared", false)
	_tabs.set_tab_hidden(_workout.get_index(), workout.is_empty() or shared)
	_tabs.set_tab_hidden(_options.get_index(), not workout.is_empty() and not on_course)
	_tabs.current_tab = 0 if not workout.is_empty() else _options.get_index()
	if shared:
		_tabs.current_tab = _options.get_index() if on_course else _hud_page.get_index()
	if not workout.is_empty():
		_workout.set_workout(workout)
	_options.set_options(options)
	_options.show_option_groups(world_options, not world_options, workout.is_empty())
	var group: Dictionary = {} if _orqwa == null else _orqwa.group_status()
	var gain: float = group.get("voice_volume", 0.6)
	var voice: bool = group.get("voice", false)
	_options.show_voice(voice, gain * 100.0)
	_imperial = imperial
	_hud_context.text = tr("Ride HUD") if workout.is_empty() else tr("Workout HUD")
	_hud.edit(layout, imperial)
	if _orqwa != null:
		_profile.edit(_orqwa.profile())
	_devices.refresh()
	var workout_only: bool = not workout.is_empty() and not on_course and not shared
	UiScale.popup(self, Vector2i(920, 320) if workout_only else Vector2i(960, 600))
	_back.grab_focus()


func _on_workout_changed() -> void:
	var workout: Dictionary = _workout.workout()
	workout["plan"] = _workout.plan()
	workout_changed.emit(workout)


## Other units show in the HUD editor too.
func _on_profile_changed(profile: Dictionary) -> void:
	var imperial: bool = profile.get("units", "metric") == "imperial"
	if imperial != _imperial:
		_imperial = imperial
		_hud.edit(_hud.layout(), imperial)
	profile_changed.emit(profile)
