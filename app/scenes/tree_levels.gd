class_name TreeLevels
extends RefCounted
## Each tree of ORQWA's world at the level of detail its own distance from the camera asks for
## (ADR 0047): the full model near, the authored medium and far forms further off, switching at
## the preset's distances and, for trees standing in a crowd, whose neighbours hide the change,
## at a share of them. Godot's own mesh LOD chose one level per 160 m cell from the cell's
## closest point, so one near tree kept a whole cell in full detail. Here the core sorts a
## chunk's trees into the levels as the camera moves, two levels sharing a band around every
## switch where the shaders cross-fade them by a dither (tree_fade.gdshaderinc): no tree pops.

## Trees are sorted again once the camera has moved this far.
const REPLAN_M: float = 20.0
## A tree with this many others within CROWD_M stands in a crowd.
const CROWD_M: float = 10.0
const CROWD_MIN: int = 4
## Half the width of the band two levels share, as a share of the switch distance, between
## BAND_MIN_M and BAND_MAX_M; the shaders fade over the same band (fade_share, fade_min,
## fade_max). Narrow: in the band a tree's cards are rasterised by both levels, and on an M5
## Pro at Ultra bands of 12 % cost 2 ms a frame in forest.
const BAND_SHARE: float = 0.05
const BAND_MIN_M: float = 4.0
const BAND_MAX_M: float = 60.0
## Chunks sorted per frame at most: a sort is a core call per tree model of the chunk.
const CHUNKS_PER_FRAME: int = 4
## Floats per tree in a chunk's buffer (`world_chunk()["plants"]`): its matrix and its tint.
const PER_TREE: int = 16
## Floats the core adds per tree for its fades (`OrqwaCore.copies_by_distance`).
const FADES: int = 4
## Beyond the trees' reach plus half a chunk's diagonal, a chunk's trees need no sorting, and
## its nodes nothing drawn: the nodes' own range, as the trees themselves end one by one.
const CHUNK_REACH_M: float = 340.0
## A chunk's trees are kept in cells of this size, a node per cell and level, as the cells
## were before: the camera and the shadow maps cull by a node's bounds, and one node for a
## whole 480 m chunk cast every tree of a chunk at 700 m into the shadows, those 1,200 m off
## too; 240 m cells still fed the near shadow cascades whole cells of full trees. A level's
## node is drawn only where the cell has trees at that level, so the cells cost few more
## draw calls than before.
const CELL_M: float = 160.0

## Chunk node → `{groups: [{name, buffer, crowded, nodes}], focus, crowded_for}`: the trees
## by model, their crowd flags, a node per level, and where the camera was when last sorted.
var _chunks: Dictionary[Node3D, Dictionary] = {}
var _until: PackedFloat32Array = PackedFloat32Array([120.0, 300.0, 600.0, 1200.0])
var _bands: PackedFloat32Array = PackedFloat32Array([6.0, 15.0, 30.0, 60.0])
## Beyond these, every second and then every fourth tree stays (R331).
var _thinning: PackedFloat32Array = PackedFloat32Array([800.0, 1200.0])
var _crowd_factor: float = 0.5
var _tree_range: float = 1200.0
var _lod_bias: float = 1.0


## Takes the preset's distances (`RideWorld.QUALITY`, R331): full detail to `tree_full`
## metres, the medium form to `tree_medium`, the far form to `tree_far`, the impostor to
## `tree_range`, where each tree fades out on its own; from `tree_thin` on every second tree,
## from half as far again every fourth; crowded trees at `tree_crowd` of the switches. Trees
## in the scene are sorted again over the next frames.
func apply(quality: Dictionary) -> void:
	_tree_range = quality["tree_range"]
	_until = PackedFloat32Array(
		[quality["tree_full"], quality["tree_medium"], quality["tree_far"], _tree_range]
	)
	var thin: float = quality["tree_thin"]
	_thinning = PackedFloat32Array([thin, thin * 1.5])
	_bands = PackedFloat32Array()
	for until: float in _until:
		_bands.append(band(until))
	_crowd_factor = quality["tree_crowd"]
	_lod_bias = quality["tree_lod_bias"]
	for key: Variant in _chunks.keys():
		# A chunk freed without `forget` (a preparation restarted) is let go of here.
		if not is_instance_valid(key):
			_chunks.erase(key)
			continue
		var entry: Dictionary = _chunks[key]
		entry["focus"] = Vector2(INF, INF)
		for group: Dictionary in entry["groups"]:
			var nodes: Array[MultiMeshInstance3D] = group["nodes"]
			for level: MultiMeshInstance3D in nodes:
				_range(level)


## Half the width of the band around a switch at `until` metres.
static func band(until: float) -> float:
	return clampf(BAND_SHARE * until, BAND_MIN_M, BAND_MAX_M)


## The trees of one model in `chunk` (`buffer`: PER_TREE floats each, relative to the chunk's
## centre), in cells of CELL_M, as a node per cell and level, filled by the next `update`.
func add(chunk: Node3D, name: String, buffer: PackedFloat32Array) -> void:
	var entry: Dictionary = _chunks.get_or_add(
		chunk, {"groups": [], "focus": Vector2(INF, INF), "crowded_for": -1}
	)
	var cells: Dictionary[Vector2i, PackedFloat32Array] = {}
	for offset: int in range(0, buffer.size(), PER_TREE):
		var key: Vector2i = Vector2i(
			floori(buffer[offset + 3] / CELL_M), floori(buffer[offset + 11] / CELL_M)
		)
		var trees: PackedFloat32Array = cells.get(key, PackedFloat32Array())
		trees.append_array(buffer.slice(offset, offset + PER_TREE))
		cells[key] = trees
	var groups: Array = entry["groups"]
	for trees: PackedFloat32Array in cells.values():
		var nodes: Array[MultiMeshInstance3D] = []
		var meshes: Array[Mesh] = VegetationModels.level_meshes(name)
		for level: int in meshes.size():
			var multimesh: MultiMesh = MultiMesh.new()
			multimesh.transform_format = MultiMesh.TRANSFORM_3D
			multimesh.use_colors = true
			multimesh.use_custom_data = true
			multimesh.mesh = meshes[level]
			var placed: MultiMeshInstance3D = MultiMeshInstance3D.new()
			placed.multimesh = multimesh
			placed.set_meta("tree", true)
			placed.set_meta("tree_level", true)
			placed.visible = false
			# The impostors, the farthest form, cast no shadow (R331).
			if level == meshes.size() - 1:
				placed.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_range(placed)
			chunk.add_child(placed)
			nodes.append(placed)
		groups.append({"name": name, "buffer": trees, "crowded": PackedByteArray(), "nodes": nodes})
	entry["focus"] = Vector2(INF, INF)


## The chunk was let go of; its nodes go with it.
func forget(chunk: Node) -> void:
	_chunks.erase(chunk)


## Sorts the trees of the chunks within reach the camera (at `camera`, in the world) has moved
## REPLAN_M from since they were last sorted, a few chunks a frame.
func update(camera: Vector3) -> void:
	var here: Vector2 = Vector2(camera.x, camera.z)
	var sorted: int = 0
	for key: Variant in _chunks.keys():
		if not is_instance_valid(key):
			_chunks.erase(key)
			continue
		var node: Node3D = key
		var entry: Dictionary = _chunks[node]
		var local: Vector2 = here - Vector2(node.position.x, node.position.z)
		var focus: Vector2 = entry["focus"]
		if focus.is_finite() and focus.distance_to(local) < REPLAN_M:
			continue
		# Nothing of a chunk beyond the trees' reach is drawn: it is sorted once it comes near.
		if local.length() > _reach():
			continue
		_sort(entry, local)
		sorted += 1
		if sorted >= CHUNKS_PER_FRAME:
			return


func _sort(entry: Dictionary, local: Vector2) -> void:
	var groups: Array = entry["groups"]
	if entry["crowded_for"] != groups.size():
		_crowd(entry)
	# A tree is in both levels of a switch from before the camera can bring it into the
	# shaders' band until the next sort: drawn by one level alone there, it dithered away and
	# came back when the sort caught up.
	var membership: PackedFloat32Array = PackedFloat32Array()
	for band_m: float in _bands:
		membership.append(band_m + REPLAN_M * 1.5)
	for group: Dictionary in groups:
		var buffer: PackedFloat32Array = group["buffer"]
		var crowded: PackedByteArray = group["crowded"]
		var levels: Array[PackedFloat32Array] = OrqwaCore.copies_by_distance(
			buffer,
			PER_TREE,
			local.x,
			local.y,
			_until,
			membership,
			crowded,
			_crowd_factor,
			_thinning,
			true
		)
		var nodes: Array[MultiMeshInstance3D] = group["nodes"]
		for level: int in mini(nodes.size(), levels.size()):
			_draw(nodes[level], levels[level])
	entry["focus"] = local


## Which of a chunk's trees stand in a crowd, all its models together: a spruce among beeches
## is as hidden as among spruces.
func _crowd(entry: Dictionary) -> void:
	var groups: Array = entry["groups"]
	var all: PackedFloat32Array = PackedFloat32Array()
	for group: Dictionary in groups:
		var buffer: PackedFloat32Array = group["buffer"]
		all.append_array(buffer)
	var flags: PackedByteArray = OrqwaCore.crowded_copies(all, PER_TREE, CROWD_M, CROWD_MIN)
	var at: int = 0
	for group: Dictionary in groups:
		var buffer: PackedFloat32Array = group["buffer"]
		var count: int = buffer.size() / PER_TREE
		group["crowded"] = flags.slice(at, at + count)
		at += count
	entry["crowded_for"] = groups.size()


func _draw(instance: MultiMeshInstance3D, copies: PackedFloat32Array) -> void:
	var count: int = copies.size() / (PER_TREE + FADES)
	instance.visible = count > 0
	if count == 0:
		return
	var multimesh: MultiMesh = instance.multimesh
	if multimesh.instance_count != count:
		multimesh.instance_count = count
	multimesh.buffer = copies


## Each tree ends at the preset's range on its own, dithered out over the band (the core drops
## those beyond it); the node is only culled once none of its chunk's trees can be in reach.
func _range(placed: MultiMeshInstance3D) -> void:
	placed.visibility_range_end = _reach()
	placed.visibility_range_end_margin = 0.0
	placed.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	placed.lod_bias = _lod_bias


## How far from the camera a chunk's centre may be with one of its trees still in reach.
func _reach() -> float:
	return _tree_range + band(_tree_range) + CHUNK_REACH_M
