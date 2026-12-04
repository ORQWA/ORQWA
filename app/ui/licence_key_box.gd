class_name LicenceKeyBox
extends VBoxContainer
## The field for a paid world's licence key (R323, R326): on the world's page while it is locked,
## with World locked and a line on what to enter; in the dialog after importing it and in the one
## that changes it, the field alone.

## A key the rider entered now opens the world.
signal key_changed

var _orqwa: OrqwaApp
## Any route of the world: the core finds the world from it.
var _path: String = ""
var _status: Label = Label.new()
var _explanation: Label = Label.new()
var _entry: HBoxContainer = HBoxContainer.new()
var _field: LineEdit = LineEdit.new()
var _error: Label = Label.new()


func _init() -> void:
	add_theme_constant_override("separation", 8)
	_status.text = tr("World locked")
	_status.add_theme_font_size_override("font_size", 18)
	# The paused banner's yellow, so a locked world is not missed.
	_status.add_theme_color_override("font_color", UiTheme.WARNING)
	add_child(_status)
	_explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_explanation)
	_entry.add_theme_constant_override("separation", 10)
	_field.placeholder_text = tr("Licence key")
	_field.custom_minimum_size.x = 320
	_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_field.text_submitted.connect(func(_text: String) -> void: _unlock())
	_field.text_changed.connect(func(_text: String) -> void: _show_refusal(""))
	_entry.add_child(_field)
	var unlock: Button = Button.new()
	unlock.text = tr("Unlock")
	unlock.pressed.connect(_unlock)
	_entry.add_child(unlock)
	add_child(_entry)
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Wrapped at the field's width: a window sizes itself before it knows a label's width.
	_error.custom_minimum_size.x = 420
	_error.add_theme_color_override("font_color", UiTheme.DANGER)
	_error.hide()
	add_child(_error)


func bind(orqwa: OrqwaApp) -> void:
	_orqwa = orqwa


## Asks for a key for the world whose route is `path`. On the world's page (`in_dialog` false)
## it says World locked and what to enter; in a dialog, only the field, showing the last five
## characters of the key it replaces (`current`) where there is one.
func ask(path: String, in_dialog: bool, current: String = "") -> void:
	_path = path
	_status.visible = not in_dialog
	_explanation.visible = not in_dialog
	# A dialog's width; on the page, which is far wider, the field's own.
	_entry.size_flags_horizontal = (Control.SIZE_FILL if in_dialog else Control.SIZE_SHRINK_BEGIN)
	_explanation.text = tr("Enter the licence key you received with this world to ride it.")
	_field.placeholder_text = tr("Licence key") if current.is_empty() else "…" + current
	_field.text = ""
	_show_refusal("")


func focus_field() -> void:
	_field.grab_focus()


## Checks the key typed in and keeps it: the world opens at once, on this computer for good. A
## refused key says why and leaves the one kept before.
func _unlock() -> void:
	var refusal: String = _orqwa.unlock_world(_path, _field.text)
	if not refusal.is_empty():
		_show_refusal(refusal)
		# Ready to be typed again.
		_field.select_all()
		_field.grab_focus()
		return
	_field.text = ""
	key_changed.emit()


## Why the key typed in opens nothing, under a field framed in red; nothing for none.
func _show_refusal(refusal: String) -> void:
	_error.text = refusal
	_error.visible = not refusal.is_empty()
	for state: StringName in [&"normal", &"focus"]:
		_field.remove_theme_stylebox_override(state)
		var box: StyleBoxFlat = _field.get_theme_stylebox(state).duplicate() as StyleBoxFlat
		if box != null and _error.visible:
			box.border_color = UiTheme.DANGER
			box.set_border_width_all(2)
			_field.add_theme_stylebox_override(state, box)
