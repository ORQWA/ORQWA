extends SceneTree
## R338: kilometres from the route's start, the sun's shadows hold still while the camera moves,
## at the Medium and Ultra shadow settings, and the ground's textures stay where they lie
## however far the world is drawn shifted.

## Far from the start, as the middle of a long ride is: where Godot's shadow maps jittered.
const PLACE: Vector3 = Vector3(8000.0, 0.0, -5000.0)
## Riding creeps the camera on by small steps; at one millimetre a frame the shadows in the
## Lake Brienz world jittered on most frames.
const STEP_M: float = 0.001
const FRAMES: int = 24
## A frame "moved" where this share of its pixels changed by more than `CHANGE` (0 to 1). Drawn
## unshifted, three to five in a hundred did on an RTX 5080; shifted, under two in a thousand.
const CHANGE: float = 0.03
const MOVED_SHARE: float = 0.006
## The dapple under the canopy: at least this share of the ground below the horizon is darker
## than the sunlit ground by `SHADE` or more.
const SHADOWED_SHARE: float = 0.03
const SHADE: float = 0.04
## Textures may differ by rounding alone, however far the world is shifted.
const TEXTURE_CHANGE: float = 0.01
## The ride's world, made twice: the ride's and one made and freed while it is shifted.
const WORLD: PackedScene = preload("res://scenes/world.tscn")

var _failed: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var world: RideWorld = WORLD.instantiate() as RideWorld
	# A world bound to no app has no course to stream or follow; the test moves its camera.
	world.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(world)
	_dapple(world)
	var camera: Camera3D = world.get("_camera")
	camera.make_current()
	var sun: DirectionalLight3D = world.get("_sun")
	for preset: String in ["medium", "ultra"]:
		# The preset's shadows, as `RideWorld.apply_quality` sets them.
		var settings: Dictionary = RideWorld.QUALITY[preset]
		var atlas: int = settings["shadow_atlas"]
		var splits: int = settings["shadow_splits"]
		RenderingServer.directional_shadow_atlas_set_size(atlas, true)
		sun.directional_shadow_max_distance = settings["shadow_distance"]
		sun.directional_shadow_mode = (
			DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			if splits == 4
			else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		)
		sun.light_angular_distance = settings["soft_shadows"]
		camera.transform = Transform3D(Basis.IDENTITY, PLACE + Vector3(-3.0, 1.7, 9.0)).looking_at(
			PLACE + Vector3(0.0, 0.0, -2.0), Vector3.UP
		)
		world.keep_camera_near_origin()
		var near: float = Vector2(camera.global_position.x, camera.global_position.z).length()
		_expect(
			near < SceneShift.AFTER_M * 1.5, "%s: camera %.0f m from the origin" % [preset, near]
		)
		var moved: Array[float] = await _creep(world, camera)
		var worst: float = moved.max()
		print("%s: worst frame changed %.4f of its pixels" % [preset, worst])
		_expect(worst < MOVED_SHARE, "%s: shadows moved with the camera (%.4f)" % [preset, worst])
	await _nested_world_gives_back(world)
	camera.make_current()
	await _ground_stays(world, camera)
	if _failed:
		quit(1)
		return
	print("SHADOW RENDER SMOKE TEST PASSED")
	quit(0)


## Ground and, above it, a canopy of small leaves in a loose grid: its shadow is a fine dapple of
## sun flecks, as under the roadside trees.
func _dapple(world: RideWorld) -> void:
	var ground: MeshInstance3D = MeshInstance3D.new()
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(60.0, 60.0)
	ground.mesh = plane
	var grey: StandardMaterial3D = StandardMaterial3D.new()
	grey.albedo_color = Color(0.6, 0.6, 0.6)
	ground.material_override = grey
	ground.position = PLACE
	world.add_child(ground)
	var leaf: BoxMesh = BoxMesh.new()
	leaf.size = Vector3(0.12, 0.03, 0.12)
	var leaves: MultiMesh = MultiMesh.new()
	leaves.transform_format = MultiMesh.TRANSFORM_3D
	leaves.mesh = leaf
	var side: int = 60
	leaves.instance_count = side * side
	var noise: RandomNumberGenerator = RandomNumberGenerator.new()
	noise.seed = 338
	for index: int in leaves.instance_count:
		var at: Vector3 = Vector3(
			(index % side) * 0.25 - side * 0.125 + noise.randf_range(-0.08, 0.08),
			5.0 + noise.randf_range(-0.3, 0.3),
			(index / side) * 0.25 - side * 0.125 + noise.randf_range(-0.08, 0.08)
		)
		leaves.set_instance_transform(
			index, Transform3D(Basis(Vector3.UP, noise.randf() * TAU), at)
		)
	var canopy: MultiMeshInstance3D = MultiMeshInstance3D.new()
	canopy.multimesh = leaves
	canopy.position = PLACE
	world.add_child(canopy)


## The share of pixels that changed, frame by frame, as the camera creeps on and the world keeps
## it near the origin.
func _creep(world: RideWorld, camera: Camera3D) -> Array[float]:
	for frame: int in range(8):
		await process_frame
	var ahead: Vector3 = -camera.basis.z
	ahead.y = 0.0
	ahead = ahead.normalized()
	var before: Image = root.get_texture().get_image()
	var shadowed: float = _shaded(before)
	_expect(shadowed > SHADOWED_SHARE, "the canopy casts no dapple (%.3f)" % shadowed)
	var moved: Array[float] = []
	for frame: int in FRAMES:
		camera.position += ahead * STEP_M
		world.keep_camera_near_origin()
		await process_frame
		await process_frame
		var image: Image = root.get_texture().get_image()
		moved.append(_changed(before, image))
		before = image
	return moved


## A world made and freed while the ride's is shifted, as the graphics benchmark's is during a
## ride, starts unshifted and gives the shaders the ride's shift back when it goes.
func _nested_world_gives_back(world: RideWorld) -> void:
	var shift: Vector2 = world.get("_shift")
	_expect(shift != Vector2.ZERO, "the ride's world was never shifted")
	var other: RideWorld = WORLD.instantiate() as RideWorld
	other.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(other)
	await process_frame
	_expect(SceneShift.current == Vector2.ZERO, "a new world started shifted")
	root.remove_child(other)
	other.free()
	_expect(
		SceneShift.current == shift,
		"the ride's shift was not given back (%s, not %s)" % [SceneShift.current, shift]
	)


## Ground with the terrain's own material looks the same drawn without a shift and shifted by
## the place's kilometres: its textures follow the route's metres.
func _ground_stays(world: RideWorld, camera: Camera3D) -> void:
	var patch: MeshInstance3D = MeshInstance3D.new()
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(12.0, 12.0)
	patch.mesh = plane
	patch.material_override = world.get("_terrain_material")
	patch.position = PLACE + Vector3(0.0, 0.2, 30.0)
	world.add_child(patch)
	camera.transform = Transform3D(Basis.IDENTITY, PLACE + Vector3(0.0, 4.0, 38.0)).looking_at(
		PLACE + Vector3(0.0, 0.2, 30.0), Vector3.UP
	)
	var shots: Array[Image] = []
	for shift: Vector2 in [Vector2.ZERO, Vector2(PLACE.x, PLACE.z)]:
		SceneShift.apply(world, shift)
		for frame: int in range(6):
			await process_frame
		shots.append(root.get_texture().get_image())
	var changed: float = _changed(shots[0], shots[1])
	print("ground: %.4f of the pixels changed with the shift" % changed)
	_expect(changed < TEXTURE_CHANGE, "the ground's textures moved with the shift (%.4f)" % changed)
	patch.queue_free()


func _changed(a: Image, b: Image) -> float:
	var count: int = 0
	var total: int = 0
	for y: int in range(0, a.get_height(), 2):
		for x: int in range(0, a.get_width(), 2):
			total += 1
			var d: Color = a.get_pixel(x, y) - b.get_pixel(x, y)
			if maxf(absf(d.r), maxf(absf(d.g), absf(d.b))) > CHANGE:
				count += 1
	return float(count) / float(total)


## The share of the lower half's pixels darker than its median, the sunlit ground, by `SHADE`.
func _shaded(image: Image) -> float:
	var values: PackedFloat32Array = PackedFloat32Array()
	for y: int in range(image.get_height() / 2, image.get_height(), 2):
		for x: int in range(0, image.get_width(), 2):
			values.append(image.get_pixel(x, y).get_luminance())
	values.sort()
	var lit: float = values[values.size() / 2]
	var count: int = 0
	for value: float in values:
		if value < lit - SHADE:
			count += 1
	return float(count) / float(values.size())


func _expect(condition: bool, message: String) -> void:
	if not condition:
		push_error("SHADOW RENDER SMOKE TEST FAILED: " + message)
		_failed = true
