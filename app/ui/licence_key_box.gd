class_name LicenceKeyBox
extends VBoxContainer
## A paid world's licence key (R323, R326), on the world's page and in the dialog after
## importing it: World locked and the field while there is none, the field again while another
## key is entered, otherwise the kept key's last five characters with Change key and Remove key.

## The key kept for the world changed: entered, replaced or removed.
signal key_changed

var _orqwa: OrqwaApp
## Any route of the world: the core finds the world from it.
var _path: String = ""
var _locked: bool = false
var _changing: bool = false
var _status: Label = Label.new()
var _explanation: Label = Label.new()
var _kept: Label = Label.new()
var _entry: HBoxContainer = HBoxContainer.new()
var _field: LineEdit = LineEdit.new()
var _cancel: Button = Button.new()
var _error: Label = Label.new()
var _actions: HBoxContainer = HBoxContainer.new()
var _confirm_remove: ConfirmationDialog = ConfirmationDialog.new()
## Only the field, as the dialog after importing asks: no Change key or Remove key.
var _entry_only: bool = false


func _init(entry_only: bool = false) -> void:
	_entry_only = entry_only
	add_theme_constant_override("separation", 8)
	_status.text = tr("World locked")
	_status.add_theme_font_size_override("font_size", 18)
	# The paused banner's yellow, so a locked world is not missed.
	_status.add_theme_color_override("font_color", UiTheme.WARNING)
	add_child(_status)
	_explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_explanation)
	_kept.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	add_child(_kept)
	_entry.add_theme_constant_override("separation", 10)
	_field.placeholder_text = tr("Licence key")
	_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_field.custom_minimum_size.x = 280
	_field.text_submitted.connect(func(_text: String) -> void: _unlock())
	_field.text_changed.connect(func(_text: String) -> void: _error.hide())
	_entry.add_child(_field)
	var unlock: Button = Button.new()
	unlock.text = tr("Unlock")
	unlock.pressed.connect(_unlock)
	_entry.add_child(unlock)
	_cancel.text = tr("Cancel")
	_cancel.pressed.connect(_set_changing.bind(false))
	_entry.add_child(_cancel)
	add_child(_entry)
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error.add_theme_color_override("font_color", UiTheme.DANGER)
	_error.hide()
	add_child(_error)
	_actions.add_theme_constant_override("separation", 10)
	var change: Button = Button.new()
	change.text = tr("Change key")
	change.pressed.connect(_set_changing.bind(true))
	_actions.add_child(change)
	var remove: Button = Button.new()
	remove.text = tr("Remove key")
	remove.pressed.connect(_confirm_remove.popup_centered)
	_actions.add_child(remove)
	add_child(_actions)
	_confirm_remove.title = tr("Remove licence key?")
	_confirm_remove.dialog_text = tr(
		"This computer forgets the key. You need it again to ride this world."
	)
	_confirm_remove.ok_button_text = tr("Remove key")
	UiTheme.danger_button(_confirm_remove.get_ok_button())
	_confirm_remove.confirmed.connect(_remove)
	add_child(_confirm_remove)


func bind(orqwa: OrqwaApp) -> void:
	_orqwa = orqwa


## Shows the key of the world whose route is `path`, as `world` (`OrqwaApp.courses()`'s
## `world`) tells of it; hidden for a world that needs none.
func show_world(path: String, world: Dictionary) -> void:
	_path = path
	_locked = world.get("locked", false)
	_changing = false
	visible = world.get("needs_key", false)
	var key: String = world.get("key", "")
	_kept.text = "" if key.is_empty() else tr("Licence key …%s") % key
	_show_state()


## Whether the world still needs a key on this computer.
func locked() -> bool:
	return _locked


func focus_field() -> void:
	_field.grab_focus()


func _show_state() -> void:
	var entering: bool = _locked or _changing or _entry_only
	# The dialog's title says it already.
	_status.visible = _locked and not _entry_only
	_explanation.text = (
		tr("Enter the licence key you received with this world to ride it.")
		if _locked
		else tr(
			"Enter another licence key for this world. Your current key stays until the new one opens it."
		)
	)
	_explanation.visible = entering
	_kept.visible = not _locked and not _kept.text.is_empty()
	_entry.visible = entering
	_cancel.visible = _changing and not _locked
	_actions.visible = not entering
	_field.text = ""
	_error.hide()


func _set_changing(changing: bool) -> void:
	_changing = changing
	_show_state()
	if changing:
		_field.grab_focus()


## Checks the key typed in and keeps it: the world opens at once, on this computer for good. A
## refused key leaves the one kept before.
func _unlock() -> void:
	var refusal: String = _orqwa.unlock_world(_path, _field.text)
	if not refusal.is_empty():
		_error.text = refusal
		_error.show()
		return
	_changing = false
	key_changed.emit()


func _remove() -> void:
	if _orqwa.forget_world_key(_path):
		key_changed.emit()
