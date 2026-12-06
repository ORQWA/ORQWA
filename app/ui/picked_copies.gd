class_name PickedCopies
extends RefCounted
## Files the rider picked, as ORQWA's core can read them: Android's content addresses are copied
## into ORQWA's folder one after another with [PickedCopy] (ADR 0024), paths elsewhere stay as
## they are. Several files picked together are the pieces of a world delivered in pieces (R333,
## docs/world-files.md), which the core joins.

## How far the copies are, from 0 to 1. On the main thread.
signal progressed(share: float)
## The paths for the core, once all are there; never after [method cancel].
signal finished(paths: PackedStringArray)

## The extension of a world file's pieces, `<name>.<i>of<n>.oqxpart`.
const PIECES: String = "oqxpart"

var _left: PackedStringArray = PackedStringArray()
var _done: PackedStringArray = PackedStringArray()
var _count: int = 0
var _copy: PickedCopy


## Why ORQWA does not open `picked`: one file that is none of `extensions` (see
## [method PickedFile.refusal]), or several that are not all pieces of a world; "" if it does.
## The core checks which world and which of its pieces they are.
static func refusal(picked: PackedStringArray, extensions: PackedStringArray) -> String:
	if picked.size() == 1:
		return PickedFile.refusal(picked[0], extensions)
	for file: String in picked:
		if PickedFile.name_of(file).get_extension().to_lower() != PIECES:
			return TranslationServer.translate(
				"Pick one file, or all pieces of one world together."
			)
	return ""


## The world file `pieces` join into: five-passes.1of3.oqxpart is a piece of five-passes.oqx.
static func world_file(pieces: PackedStringArray) -> String:
	return PickedFile.name_of(pieces[0]).get_file().get_basename().get_basename() + ".oqx"


## Starts copying what `picked` holds of content addresses; [signal finished] follows.
func start(picked: PackedStringArray) -> void:
	_left = picked.duplicate()
	_count = picked.size()
	_next()


## Stops copying and removes the copies made: no [signal finished] follows.
func cancel() -> void:
	if _copy != null:
		_copy.cancel()
		_copy = null
	for copied: String in _done:
		PickedFile.forget(copied)
	_left.clear()
	_done.clear()


## Cancels and waits for the copy's thread, for an owner that goes away before it is done.
func stop() -> void:
	var copy: PickedCopy = _copy
	cancel()
	if copy != null:
		copy.stop()


func _next() -> void:
	if _left.is_empty():
		finished.emit(_done)
		return
	var picked: String = _left[0]
	_left.remove_at(0)
	if not picked.begins_with("content://"):
		_done.append(picked)
		_next()
		return
	_copy = PickedCopy.new()
	_copy.progressed.connect(_on_progressed.bind(_copy))
	_copy.finished.connect(_on_copied.bind(_copy, picked))
	_copy.start(picked)


# Each copy's signals carry it: one cancelled reports after its owner has moved on.
func _on_progressed(done: int, total: int, copy: PickedCopy) -> void:
	if copy == _copy:
		var share: float = float(done) / float(maxi(total, 1))
		progressed.emit((float(_done.size()) + share) / float(_count))


func _on_copied(path: String, copy: PickedCopy, picked: String) -> void:
	if copy != _copy:
		return
	_copy = null
	# Not copied: the core reports the address itself as unreadable.
	_done.append(path if not path.is_empty() else picked)
	_next()
