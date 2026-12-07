class_name AuthoredBackdrops
extends RefCounted
## The far landscape's backdrops (docs/world-files.md, `ORQWA_section`) of the sections the
## chosen route never comes near. ORQWA hides a backdrop while its section is shown, so each
## is a node of its own: a draw, and a switch at every plan. A section further from the
## route's line than the farthest any preset sees is never shown, so its backdrop never needs
## hiding: those are merged, one mesh a block, their pictures in one atlas. A world of several
## routes carries every route's backdrops (Swiss Alpine Passes: 6,157 of them); ridden from
## Ulrichen they were 300 stutters a minute, where the route's own world, carrying the other
## routes' merged, has ten.

## Beyond this from the route's line a section is never shown: the farthest any preset sees
## (RideWorld.VISIBILITY_RANGE times Ultra's distance), with room for the section's own reach,
## the camera standing off the line, and the line sampled every ROUTE_SAMPLE_M.
const FAR_FROM_ROUTE_M: float = RideWorld.VISIBILITY_RANGE * 1.8 + 1000.0
const ROUTE_SAMPLE_M: float = 100.0
## Merged backdrops share a mesh a block this wide, and an atlas of TILES × TILES pictures of
## TILE_PX a side (a backdrop's picture is 64 or 128 pixels).
const BLOCK_M: float = 4000.0
const TILES: int = 8
const TILE_PX: int = 128
## No route is longer than this many samples (10,000 km).
const MOST_SAMPLES: int = 100_000


## Where the loaded route runs, every ROUTE_SAMPLE_M, in the scene's metres (x, z).
static func route_samples(orqwa: OrqwaApp) -> PackedVector2Array:
	var samples: PackedVector2Array = PackedVector2Array()
	var distance: float = 0.0
	while samples.size() < MOST_SAMPLES:
		var at: Dictionary = orqwa.course_position(distance)
		if at.is_empty():
			break
		var position: Vector2 = at["position"]
		samples.append(Vector2(position.x, -position.y))
		distance += ROUTE_SAMPLE_M
	return samples


## The sections (by index, their centres in the scene's metres (x, z)) further than
## FAR_FROM_ROUTE_M from every sample of the route; none without a route.
static func far_sections(
	centers: PackedVector2Array, route: PackedVector2Array
) -> Dictionary[int, bool]:
	var far: Dictionary[int, bool] = {}
	if route.is_empty():
		return far
	# Sections by a cell of the reach: a sample reaches into its own cell and the eight round it.
	var cells: Dictionary[Vector2i, Array] = {}
	for index: int in centers.size():
		var key: Vector2i = Vector2i(
			floori(centers[index].x / FAR_FROM_ROUTE_M), floori(centers[index].y / FAR_FROM_ROUTE_M)
		)
		var listed: Array = cells.get_or_add(key, [])
		listed.append(index)
	var near: Dictionary[int, bool] = {}
	var limit: float = FAR_FROM_ROUTE_M * FAR_FROM_ROUTE_M
	for sample: Vector2 in route:
		var key: Vector2i = Vector2i(
			floori(sample.x / FAR_FROM_ROUTE_M), floori(sample.y / FAR_FROM_ROUTE_M)
		)
		for dx: int in range(-1, 2):
			for dy: int in range(-1, 2):
				for index: int in cells.get(key + Vector2i(dx, dy), []):
					if not near.has(index) and centers[index].distance_squared_to(sample) < limit:
						near[index] = true
	for index: int in centers.size():
		if not near.has(index):
			far[index] = true
	return far


## Merges the backdrops under `root` (the horizon's scene, not in the tree) of the sections in
## `far`: the backdrops of a block become one mesh with one atlas, added under `root`, and
## their own nodes go. Appends the sections merged to `merged`. Runs on a worker thread.
static func merge(root: Node3D, far: Dictionary[int, bool], merged: Array) -> void:
	var blocks: Dictionary[Vector2i, Array] = {}
	for node: Node in root.find_children("*", "Node3D", true, false):
		if not node.has_meta("ORQWA_section"):
			continue
		var section: int = node.get_meta("ORQWA_section")
		if not far.has(section):
			continue
		var backdrop: Node3D = node as Node3D
		var parts: Array[Dictionary] = _parts(backdrop, root)
		if parts.is_empty():
			continue
		var centre: Vector3 = parts[0]["centre"]
		var key: Vector2i = Vector2i(floori(centre.x / BLOCK_M), floori(centre.z / BLOCK_M))
		var listed: Array = blocks.get_or_add(key, [])
		listed.append({"node": backdrop, "section": section, "parts": parts})
	for key: Vector2i in blocks:
		var backdrops: Array = blocks[key]
		for start: int in range(0, backdrops.size(), TILES * TILES):
			var chunk: Array = backdrops.slice(start, start + TILES * TILES)
			var block: MeshInstance3D = _block(chunk)
			block.name = "backdrops_%d_%d_%d" % [key.x, key.y, start / (TILES * TILES)]
			root.add_child(block)
			for entry: Dictionary in chunk:
				var node: Node3D = entry["node"]
				node.get_parent().remove_child(node)
				node.free()
				merged.append(entry["section"])


## A backdrop's meshes, each `{arrays, material, image, transform, centre}`, or none where
## one of them cannot be merged (a material without a picture, a mesh with colours).
static func _parts(backdrop: Node3D, root: Node3D) -> Array[Dictionary]:
	var parts: Array[Dictionary] = []
	var instances: Array[Node] = backdrop.find_children("*", "MeshInstance3D", true, false)
	if backdrop is MeshInstance3D:
		instances.append(backdrop)
	for node: Node in instances:
		var instance: MeshInstance3D = node as MeshInstance3D
		var mesh: ArrayMesh = instance.mesh as ArrayMesh
		if mesh == null:
			return []
		var transform: Transform3D = _to_root(instance, root)
		for surface: int in mesh.get_surface_count():
			var format: int = mesh.surface_get_format(surface)
			var needed: int = (
				Mesh.ARRAY_FORMAT_VERTEX | Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_TEX_UV
			)
			if format & needed != needed or format & Mesh.ARRAY_FORMAT_COLOR:
				return []
			var material: BaseMaterial3D = mesh.surface_get_material(surface) as BaseMaterial3D
			var image: Image = null
			if material != null and material.albedo_texture != null:
				image = material.albedo_texture.get_image()
			if image == null or image.is_empty():
				return []
			var aabb: AABB = transform * mesh.get_aabb()
			(
				parts
				. append(
					{
						"arrays": mesh.surface_get_arrays(surface),
						"material": material,
						"image": image,
						"transform": transform,
						"centre": aabb.get_center(),
					}
				)
			)
	return parts


static func _to_root(node: Node3D, root: Node3D) -> Transform3D:
	var transform: Transform3D = node.transform
	var parent: Node = node.get_parent()
	while parent != null and parent != root:
		if parent is Node3D:
			transform = (parent as Node3D).transform * transform
		parent = parent.get_parent()
	return transform


## One mesh for a chunk of at most TILES × TILES backdrops: their pictures side by side in an
## atlas, their texture coordinates moved into their tiles, their vertices in the root's frame.
static func _block(chunk: Array) -> MeshInstance3D:
	var atlas: Image = Image.create_empty(
		TILES * TILE_PX, TILES * TILE_PX, false, Image.FORMAT_RGB8
	)
	var vertices: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	var indices: PackedInt32Array = PackedInt32Array()
	var material: BaseMaterial3D = null
	var tile: int = 0
	for entry: Dictionary in chunk:
		for part: Dictionary in entry["parts"]:
			var origin: Vector2i = Vector2i(tile % TILES, tile / TILES) * TILE_PX
			tile += 1
			var picture: Image = part["image"]
			var image: Image = picture.duplicate()
			if image.is_compressed():
				image.decompress()
			if image.has_mipmaps():
				image.clear_mipmaps()
			image.convert(Image.FORMAT_RGB8)
			if image.get_width() != TILE_PX or image.get_height() != TILE_PX:
				image.resize(TILE_PX, TILE_PX, Image.INTERPOLATE_BILINEAR)
			atlas.blit_rect(image, Rect2i(0, 0, TILE_PX, TILE_PX), origin)
			var arrays: Array = part["arrays"]
			var transform: Transform3D = part["transform"]
			var first: int = vertices.size()
			var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var facing: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var texture_coordinates: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
			vertices.append_array(transform * positions)
			var turning: Transform3D = Transform3D(
				transform.basis.inverse().transposed(), Vector3.ZERO
			)
			normals.append_array(turning * facing)
			# A picture's edge texel stays its own tile's: coordinates run from the first texel's
			# centre to the last's.
			var side: float = float(TILES * TILE_PX)
			var into: Transform2D = Transform2D(
				Vector2((TILE_PX - 1) / side, 0.0),
				Vector2(0.0, (TILE_PX - 1) / side),
				(Vector2(origin) + Vector2(0.5, 0.5)) / side
			)
			uvs.append_array(into * texture_coordinates)
			var own: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			if own.is_empty():
				for index: int in positions.size():
					indices.append(first + index)
			else:
				for index: int in own:
					indices.append(first + index)
			if material == null:
				var own_material: BaseMaterial3D = part["material"]
				material = own_material.duplicate() as BaseMaterial3D
	for vertex: int in normals.size():
		normals[vertex] = normals[vertex].normalized()
	atlas.generate_mipmaps()
	material.albedo_texture = ImageTexture.create_from_image(atlas)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	var block: MeshInstance3D = MeshInstance3D.new()
	block.mesh = mesh
	block.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return block
