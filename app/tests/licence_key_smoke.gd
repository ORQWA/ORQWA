extends SceneTree
## A paid world's licence key on its page (R323, R326): imported, the world is marked World locked
## and asks for its key; a wrong key is refused beside the field, one of its keys opens it for all
## its routes, and removing it locks the world again. Uses the released fixture licensed-loop.oqx,
## sealed with the development key.
## Run: godot --headless --path app -s res://tests/licence_key_smoke.gd

const FIXTURE: String = "../core/fixtures/worlds/licensed-loop.oqx"
## One of the fixture's keys (core/orqwa-storage/src/world/tests.rs).
const KEY: String = "VW96M-YBEYH-7WAST-2J9Q5-9D7FP"

var _failed: bool = false
var _main: Control
var _orqwa: OrqwaApp
var _added: String = ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Control
	root.add_child(_main)
	await process_frame
	_orqwa = _main.get_node("Orqwa")
	_orqwa.course_added.connect(func(path: String) -> void: _added = path)
	var fixture: String = ProjectSettings.globalize_path("res://").path_join(FIXTURE)
	_orqwa.import_course(fixture.simplify_path())
	await _wait_until(func() -> bool: return not _added.is_empty(), "the world is imported")
	if not _added.is_empty():
		await _page()
	_main.queue_free()
	await process_frame
	if not _failed:
		print("LICENCE KEY SMOKE TEST PASSED")
	quit(1 if _failed else 0)


func _page() -> void:
	# A key kept from an earlier run would open it already.
	_orqwa.forget_world_key(_added)
	var detail: WorldDetail = WorldDetail.new()
	detail.bind(_orqwa)
	root.add_child(detail)
	detail.open(_card(), PackedByteArray(), false)
	_check(_badge(detail) == "World locked", "a world without its key is marked World locked")
	_check(detail._licence.visible and detail._licence._entry.visible, "its page asks for the key")
	detail.ask_for_key()
	_check(detail._key_dialog.visible, "after importing it, a dialog asks for the key")
	var box: LicenceKeyBox = detail._dialog_box
	box._field.text = "ABCDE-FGHJK-MNPQR-STVWX-YZ012"
	box._unlock()
	_check(box._error.visible and not box._error.text.is_empty(), "a wrong key says why")
	_check(detail._key_dialog.visible, "and the dialog stays")
	box._field.text = KEY.to_lower()
	box._unlock()
	await process_frame
	_check(not detail._key_dialog.visible, "one of its keys closes the dialog")
	_check(_badge(detail) == "World", "and opens the world")
	_check(detail._licence._actions.visible, "its page offers Change key and Remove key")
	for course: Dictionary in _orqwa.courses():
		var world: Dictionary = course.get("world", {})
		if not world.is_empty():
			var locked: bool = world["locked"]
			_check(not locked, "every route of the world opens with it")
	detail._licence._remove()
	_check(_badge(detail) == "World locked", "removing the key locks the world again")
	detail.ask_for_key()
	_check(detail._key_dialog.visible, "and it asks for a key again")
	detail.queue_free()
	await process_frame


## The world's summary card, as the gallery opens it.
func _card() -> Dictionary:
	for group: Dictionary in _orqwa.course_library({})["groups"]:
		for card: Dictionary in group["courses"]:
			for route: Dictionary in card.get("routes", []):
				if route["path"] == _added:
					return card
	_check(false, "the world has a card")
	return {}


func _badge(detail: WorldDetail) -> String:
	var labels: Array[Node] = detail._badge_slot.find_children("*", "Label", true, false)
	return (labels[0] as Label).text if labels.size() == 1 else ""


func _wait_until(done: Callable, what: String) -> void:
	for _frame: int in 1200:
		if done.call():
			return
		await process_frame
	_check(false, what)


func _check(condition: bool, what: String) -> void:
	if not condition:
		_failed = true
		push_error("FAILED: " + what)
