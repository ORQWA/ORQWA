extends SceneTree
## A world delivered in pieces (R333, docs/world-files.md) imported from the Courses tab: all
## its pieces picked at once, in any order, join into the world; one piece alone, or pieces with
## another file, say what to pick instead. Splits the test world fixture as orqwa-worlds splits
## a world for a shop.
## Run: godot --headless --path app -s res://tests/world_pieces_smoke.gd

const FIXTURE: String = "../core/fixtures/worlds/test-loop.oqx"
const PIECES: String = "user://world-pieces-smoke"

var _failed: bool = false
var _main: Control
var _orqwa: OrqwaApp
var _courses: CoursesTab
var _added: String = ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Control
	root.add_child(_main)
	await process_frame
	_orqwa = _main.get_node("Orqwa")
	_orqwa.course_added.connect(func(path: String) -> void: _added = path)
	_courses = _main.find_children("*", "CoursesTab", true, false)[0]
	var pieces: PackedStringArray = _split(3)
	_check(PickedCopies.world_file(pieces) == "test-loop.oqx", "the pieces name their world file")
	await _one_piece_alone(pieces)
	_pieces_with_another_file(pieces)
	await _all_pieces(pieces)
	_main.queue_free()
	await process_frame
	if not _failed:
		print("WORLD PIECES SMOKE TEST PASSED")
	quit(1 if _failed else 0)


## The fixture in `count` pieces of even size, `test-loop.<i>of<count>.oqxpart`.
func _split(count: int) -> PackedStringArray:
	var fixture: String = ProjectSettings.globalize_path("res://").path_join(FIXTURE)
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(fixture.simplify_path())
	_check(not bytes.is_empty(), "the fixture is there")
	DirAccess.make_dir_recursive_absolute(PIECES)
	var size: int = ceili(float(bytes.size()) / float(count))
	var paths: PackedStringArray = PackedStringArray()
	for i: int in count:
		var path: String = ProjectSettings.globalize_path(
			PIECES.path_join("test-loop.%dof%d.oqxpart" % [i + 1, count])
		)
		var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
		file.store_buffer(bytes.slice(i * size, mini((i + 1) * size, bytes.size())))
		file.close()
		paths.append(path)
	return paths


func _one_piece_alone(pieces: PackedStringArray) -> void:
	_courses._on_files_selected(PackedStringArray([pieces[1]]))
	await _wait_until(func() -> bool: return _courses._status.visible, "one piece alone is refused")
	var said: String = _courses._status.text
	_check(
		said.contains("3") and said.contains("test-loop.oqx") and said.contains("1, 3"),
		"it says how many pieces the world has and which are missing: " + said
	)
	_check(_added.is_empty(), "nothing is imported")


func _pieces_with_another_file(pieces: PackedStringArray) -> void:
	_courses._on_files_selected(PackedStringArray([pieces[0], "/rides/Ride.gpx"]))
	_check(
		_courses._status.visible and _courses._status.text.contains("pieces of one world"),
		"a piece picked with another file asks for one or the other: " + _courses._status.text
	)
	_check(_courses._importing.is_empty(), "and starts nothing")


func _all_pieces(pieces: PackedStringArray) -> void:
	var picked: PackedStringArray = PackedStringArray([pieces[2], pieces[0], pieces[1]])
	_courses._on_files_selected(picked)
	await _wait_until(func() -> bool: return not _added.is_empty(), "all pieces are imported")
	_check(not _courses._status.visible, "without a message")
	var world: Dictionary = {}
	for course: Dictionary in _orqwa.courses():
		if course["path"] == _added:
			world = course.get("world", {})
	_check(not world.is_empty(), "the route added is the joined world's")
	for path: String in pieces:
		_check(FileAccess.file_exists(path), "the rider's own pieces are kept: " + path)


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
