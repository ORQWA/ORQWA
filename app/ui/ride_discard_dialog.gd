class_name RideDiscardDialog
extends AcceptDialog
## Confirmation before discarding the current recording from Ride settings.

signal discard_requested


func _ready() -> void:
	theme = (get_parent() as Window).theme
	title = tr("Discard ride?")
	dialog_text = tr("The ride ends and nothing is saved.")
	ok_button_text = tr("Cancel")
	UiTheme.danger_button(add_button(tr("Discard ride"), true, "discard"))
	custom_action.connect(func(_action: StringName) -> void: discard_requested.emit())


## Keeps the action that preserves the recording focused when the dialog opens.
func ask() -> void:
	UiScale.popup(self, Vector2i(435, 125))
	get_ok_button().grab_focus()
