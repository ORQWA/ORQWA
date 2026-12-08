extends SceneTree
## A paid world's licence key on its page (R324, R327): imported, the world's page says it is
## locked and asks for its key; a wrong key is refused beside the field, one of its keys opens it
## for all its routes and a Licensed pill beside the World pill changes it. A route opened from
## the world's page right after its key is entered can be ridden. Uses the released fixture
## licensed-loop.oqx, sealed with the development key.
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
		await _route_after_key()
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
	_check(detail._locked_panel.visible, "a world without its key says it is locked")
	_check(not detail._licensed.visible, "and is not licensed")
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
	_check(not detail._locked_panel.visible, "and opens the world")
	_check(detail._licensed.visible and detail._key == "9D7FP", "it shows as licensed")
	for course: Dictionary in _orqwa.courses():
		var world: Dictionary = course.get("world", {})
		if not world.is_empty():
			var locked: bool = world["locked"]
			_check(not locked, "every route of the world opens with it")
	detail._change_key()
	_check(detail._change_dialog.visible, "its key opens a dialog to change it")
	_orqwa.forget_world_key(_added)
	detail._on_key_changed()
	_check(detail._locked_panel.visible, "without a key the world is locked again")
	detail.queue_free()
	await process_frame


## As a rider goes: the world's page asks for its key after importing it, and a route opened
## from that page once the key is entered is no longer locked.
func _route_after_key() -> void:
	_orqwa.forget_world_key(_added)
	var start: StartPage = _main.get_node("StartPage")
	start._courses.refresh()
	start._open_world(_card(), PackedByteArray())
	var world: WorldDetail = start._world_detail
	world.ask_for_key()
	world._dialog_box._field.text = KEY
	world._dialog_box._unlock()
	await process_frame
	var route: Button = null
	for node: Node in world.find_children("*", "Button", true, false):
		if node.has_meta("course") and not node.is_queued_for_deletion():
			route = node
			break
	_check(route != null, "the world's page lists its routes")
	if route == null:
		return
	route.pressed.emit()
	var detail: CourseDetail = start._detail
	_check(detail.visible, "a route opens from the world's page")
	_check(not detail._locked, "a route opened right after entering the key is not locked")
	start._show_gallery()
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
