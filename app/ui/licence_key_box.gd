class_name LicenceKeyBox
extends VBoxContainer
## The field for a paid world's licence key (R323, R326): on the world's page while it is locked,
## in the dialog after importing it, and in the one that changes it.

## A key the rider entered now opens the world.
signal key_changed

var _orqwa: OrqwaApp
## Any route of the world: the core finds the world from it.
var _path: String = ""
var _status: Label = Label.new()
var _current: Label = Label.new()
var _explanation: Label = Label.new()
var _field: LineEdit = LineEdit.new()
var _error: Label = Label.new()


func _init() -> void:
	add_theme_constant_override("separation", 8)
	_status.text = tr("World locked")
	_status.add_theme_font_size_override("font_size", 18)
	# The paused banner's yellow, so a locked world is not missed.
	_status.add_theme_color_override("font_color", UiTheme.WARNING)
	add_child(_status)
	_current.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	add_child(_current)
	_explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_explanation)
	var entry: HBoxContainer = HBoxContainer.new()
	entry.add_theme_constant_override("separation", 10)
	_field.placeholder_text = tr("Licence key")
	_field.custom_minimum_size.x = 320
	_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_field.text_submitted.connect(func(_text: String) -> void: _unlock())
	_field.text_changed.connect(func(_text: String) -> void: _error.hide())
	entry.add_child(_field)
	var unlock: Button = Button.new()
	unlock.text = tr("Unlock")
	unlock.pressed.connect(_unlock)
	entry.add_child(unlock)
	add_child(entry)
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error.add_theme_color_override("font_color", UiTheme.DANGER)
	_error.hide()
	add_child(_error)


func bind(orqwa: OrqwaApp) -> void:
	_orqwa = orqwa


## Asks for a key for the world whose route is `path`: while it is `locked`, the key it opens
## with, saying World locked if `titled` (a dialog's title says it otherwise); else another key in
## place of the one ending in `current`, kept until the new one opens the world.
func ask(path: String, locked: bool, titled: bool = true, current: String = "") -> void:
	_path = path
	_status.visible = locked and titled
	_current.text = tr("Current key: …%s") % current
	_current.visible = not locked and not current.is_empty()
	_explanation.text = (
		tr("Enter the licence key you received with this world to ride it.")
		if locked
		else tr(
			"Enter another licence key for this world. Your current key stays until the new one opens it."
		)
	)
	_field.text = ""
	_error.hide()


func focus_field() -> void:
	_field.grab_focus()


## Checks the key typed in and keeps it: the world opens at once, on this computer for good. A
## refused key says why and leaves the one kept before.
func _unlock() -> void:
	var refusal: String = _orqwa.unlock_world(_path, _field.text)
	if not refusal.is_empty():
		_error.text = refusal
		_error.show()
		return
	_field.text = ""
	key_changed.emit()
