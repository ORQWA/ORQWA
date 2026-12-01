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
var _confirm_discard: AcceptDialog = AcceptDialog.new()


func _ready() -> void:
	theme = UiTheme.build()
	title = tr("Ride paused")
	get_ok_button().hide()
	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	_resume.text = tr("Resume ride")
	_resume.custom_minimum_size.y = 48.0
	_resume.pressed.connect(resume_requested.emit)
	UiTheme.success_button(_resume)
	_finish.text = tr("Finish & save")
	_finish.custom_minimum_size.y = 48.0
	_finish.pressed.connect(finish_requested.emit)
	UiTheme.success_button(_finish)
	body.add_child(_action_row(_resume, _finish))
	_settings.text = tr("Settings")
	_settings.pressed.connect(settings_requested.emit)
	UiTheme.navigation_button(_settings)
	_discard.text = tr("Discard ride…")
	_discard.pressed.connect(_ask_to_discard)
	UiTheme.danger_button(_discard)
	body.add_child(_action_row(_settings, _discard))
	add_child(body)
	_confirm_discard.theme = theme
	_confirm_discard.title = tr("Discard ride?")
	_confirm_discard.dialog_text = tr("The ride ends and nothing is saved.")
	_confirm_discard.ok_button_text = tr("Cancel")
	UiTheme.danger_button(_confirm_discard.add_button(tr("Discard ride"), true, "discard"))
	_confirm_discard.custom_action.connect(
		func(_action: StringName) -> void: discard_requested.emit()
	)
	add_child(_confirm_discard)


## A ride that had to stop for a world error can still be saved or discarded.
func open(can_resume: bool) -> void:
	set_resume_available(can_resume)
	UiScale.popup(self, Vector2i(480, 145))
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


func _ask_to_discard() -> void:
	UiScale.popup(_confirm_discard, Vector2i(435, 125))
	_confirm_discard.get_ok_button().grab_focus()


func _action_row(left: Button, right: Button) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	for button: Button in [left, right]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)
	return row
