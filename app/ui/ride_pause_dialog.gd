class_name RidePauseDialog
extends AcceptDialog
## The actions a rider needs when the clock and trainer are paused.

signal resume_requested
signal finish_requested
signal settings_requested
signal discard_requested

var _resume: Button = Button.new()
var _finish: Button = Button.new()
var _settings: Button = Button.new()
var _discard: Button = Button.new()
var _confirm_discard: RideDiscardDialog = RideDiscardDialog.new()


func _ready() -> void:
	theme = UiTheme.build()
	title = tr("Ride paused")
	get_ok_button().hide()
	var body: HBoxContainer = HBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	_resume.text = tr("Resume ride")
	_resume.pressed.connect(resume_requested.emit)
	UiTheme.success_button(_resume)
	_finish.text = tr("Finish & save")
	_finish.pressed.connect(finish_requested.emit)
	UiTheme.success_button(_finish)
	_settings.text = tr("Settings")
	_settings.pressed.connect(settings_requested.emit)
	UiTheme.navigation_button(_settings)
	_discard.text = tr("Discard ride…")
	_discard.pressed.connect(_confirm_discard.ask)
	UiTheme.danger_button(_discard)
	body.add_child(_action_column(_resume, _settings))
	body.add_child(UiTheme.vertical_divider())
	body.add_child(_action_column(_finish, _discard))
	add_child(body)
	_confirm_discard.discard_requested.connect(discard_requested.emit)
	add_child(_confirm_discard)


## A ride that had to stop for a world error can still be saved or discarded.
func open(can_resume: bool) -> void:
	set_resume_available(can_resume)
	UiScale.popup(self, Vector2i(480, 155))
	(_resume if can_resume else _finish).grab_focus()


## World preparation may fail with the pause menu already open.
func set_resume_available(can_resume: bool) -> void:
	var resume_had_focus: bool = _resume.has_focus()
	_resume.disabled = not can_resume
	if not can_resume and resume_had_focus:
		_finish.grab_focus()


## Also closes a pending discard confirmation when another control finishes or resumes the ride.
func dismiss() -> void:
	_confirm_discard.hide()
	hide()


func _unhandled_key_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == KEY_P:
		if not _resume.disabled and not _confirm_discard.visible:
			set_input_as_handled()
			resume_requested.emit()


func _action_column(first: Button, second: Button) -> VBoxContainer:
	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	for button: Button in [first, second]:
		button.custom_minimum_size.y = 48.0
		column.add_child(button)
	return column
