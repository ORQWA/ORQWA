class_name GroundOccluder
extends RefCounted
## Occluders from the ground, so that what lies behind a hill is not drawn (ADR 0046): Godot's
## occlusion culling drops every instance whose bounds an occluder hides from the camera. An
## occluder must never stand above the real ground, or things in plain view would vanish, so it
## is a coarse grid of the ground's lowest points: each grid node takes the lowest vertex of the
## cells around it, lowered a little more, and the surface between nodes therefore stays under
## every vertex of the ground. Hills lose a cell's worth of height at their edges and still hide
## the valley behind them; tunnels, cuts and bridges lie under the ground's lowest points, so
## nothing seen from them is hidden.

## About this many cells across an occluder: a 480 m chunk gets 20 m cells, 800 triangles.
const CELLS_ACROSS: int = 24
## Cells no smaller than this, whatever the ground's size.
const MIN_CELL_M: float = 10.0
## Lowered below the lowest vertex by this much: coarser levels of a world file's ground stray
## from the finest by metres.
const MARGIN_M: float = 2.0
## Ground with fewer vertices than this hides nothing worth an occluder.
const MIN_VERTICES: int = 16


## The occluder's vertices and indices for `vertices`, a ground's positions in its own frame:
## `[PackedVector3Array, PackedInt32Array]`, both empty when there is too little ground. Pure
## arithmetic on the arrays: runs on a worker thread.
static func grid(vertices: PackedVector3Array) -> Array:
	var points: PackedVector3Array = PackedVector3Array()
	var indices: PackedInt32Array = PackedInt32Array()
	if vertices.size() < MIN_VERTICES:
		return [points, indices]
	var low: Vector3 = vertices[0]
	var high: Vector3 = vertices[0]
	for vertex: Vector3 in vertices:
		low = low.min(vertex)
		high = high.max(vertex)
	var extent: Vector2 = Vector2(high.x - low.x, high.z - low.z)
	if extent.x <= 0.0 or extent.y <= 0.0:
		return [points, indices]
	var cell: float = maxf(maxf(extent.x, extent.y) / CELLS_ACROSS, MIN_CELL_M)
	var across: int = maxi(ceili(extent.x / cell), 1)
	var down: int = maxi(ceili(extent.y / cell), 1)
	# The lowest vertex of each cell; INF where a cell has none (a hole, or beyond the ground).
	var lowest: PackedFloat32Array = PackedFloat32Array()
	lowest.resize(across * down)
	lowest.fill(INF)
	for vertex: Vector3 in vertices:
		var column: int = mini(int((vertex.x - low.x) / cell), across - 1)
		var row: int = mini(int((vertex.z - low.z) / cell), down - 1)
		var at: int = row * across + column
		lowest[at] = minf(lowest[at], vertex.y)
	# A node takes the lowest of the cells it is a corner of, so the surface drawn between the
	# four nodes of a cell never rises above that cell's lowest vertex.
	var columns: int = across + 1
	var heights: PackedFloat32Array = PackedFloat32Array()
	heights.resize(columns * (down + 1))
	for row: int in down + 1:
		for column: int in columns:
			var height: float = INF
			for dz: int in [-1, 0]:
				for dx: int in [-1, 0]:
					var cell_row: int = row + dz
					var cell_column: int = column + dx
					if (
						cell_row >= 0
						and cell_row < down
						and cell_column >= 0
						and cell_column < across
					):
						height = minf(height, lowest[cell_row * across + cell_column])
			heights[row * columns + column] = height
	points.resize(columns * (down + 1))
	for row: int in down + 1:
		for column: int in columns:
			var at: int = row * columns + column
			var height: float = heights[at]
			points[at] = Vector3(
				low.x + column * cell,
				(height if is_finite(height) else low.y) - MARGIN_M,
				low.z + row * cell
			)
	# Two triangles per cell whose four nodes all have ground under them.
	for row: int in down:
		for column: int in across:
			var a: int = row * columns + column
			var b: int = a + 1
			var c: int = a + columns
			var d: int = c + 1
			if not (
				is_finite(heights[a])
				and is_finite(heights[b])
				and is_finite(heights[c])
				and is_finite(heights[d])
			):
				continue
			indices.append_array(PackedInt32Array([a, c, b, b, c, d]))
	if indices.is_empty():
		points.clear()
	return [points, indices]


## An occluder node from `arrays` (`grid`), or null when they hold nothing.
static func instance(arrays: Array) -> OccluderInstance3D:
	var points: PackedVector3Array = arrays[0]
	var indices: PackedInt32Array = arrays[1]
	if points.is_empty() or indices.is_empty():
		return null
	var occluder: ArrayOccluder3D = ArrayOccluder3D.new()
	occluder.set_arrays(points, indices)
	var node: OccluderInstance3D = OccluderInstance3D.new()
	node.occluder = occluder
	return node
