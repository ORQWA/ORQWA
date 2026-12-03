extends SceneTree
## A small Vulkan fixture checks the same MultiMesh shader used by authored worlds.

const BACKGROUND: Color = Color(0.08, 0.08, 0.08)

var _camera: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(200, 200)
	var environment: Environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = BACKGROUND
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	var lighting: WorldEnvironment = WorldEnvironment.new()
	lighting.environment = environment
	root.add_child(lighting)
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 2.0
	root.add_child(_camera)
	_camera.make_current()

	var white: Image = Image.create(8, 8, false, Image.FORMAT_RGBA8)
	white.fill(Color.WHITE)
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	material.albedo_texture = ImageTexture.create_from_image(white)
	var quad: QuadMesh = QuadMesh.new()
	quad.material = material
	var source: ArrayMesh = ArrayMesh.new()
	source.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, quad.get_mesh_arrays())
	source.surface_set_material(0, material)

	var instance: MultiMeshInstance3D = MultiMeshInstance3D.new()
	instance.multimesh = MultiMesh.new()
	instance.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	instance.multimesh.instance_count = 1
	instance.multimesh.set_instance_transform(0, Transform3D.IDENTITY)
	instance.multimesh.mesh = AuthoredCover.faded_mesh(source, false)
	if instance.multimesh.mesh == null:
		push_error("Cutout fixture did not get the authored fade material")
		quit(1)
		return
	root.add_child(instance)
	instance.set_instance_shader_parameter("fade_range", Vector2(20, 40))
	AuthoredCover.arrive(instance)
	if instance.get_instance_shader_parameter("fade_in") != 0.0:
		push_error("A streaming arrival must start hidden")
		quit(1)
		return
	await create_timer(AuthoredCover.LOAD_FADE_SECONDS + 0.1).timeout

	var near: int = await _covered_pixels(15.0)
	var middle: int = await _covered_pixels(30.0)
	var far: int = await _covered_pixels(45.0)
	if near < 5000 or middle < near * 0.40 or middle > near * 0.60 or far > 0:
		push_error("The grass fade produced unexpected pixel counts %s" % [[near, middle, far]])
		quit(1)
		return
	# A 20× simulation at 10 km/h travels just under 2 m per frame at 30 FPS.
	var previous: int = near
	for distance_m: int in range(20, 41, 2):
		var covered: int = await _covered_pixels(float(distance_m))
		if covered > previous or previous - covered > near * 0.18:
			push_error("Grass coverage jumped at %d m: %d to %d" % [distance_m, previous, covered])
			quit(1)
			return
		previous = covered
	print("Authored grass fades per copy on Vulkan: %s" % [[near, middle, far]])
	quit(0)


func _covered_pixels(distance_m: float) -> int:
	_camera.position.z = distance_m
	await RenderingServer.frame_post_draw
	var frame: Image = root.get_texture().get_image()
	var covered: int = 0
	for y: int in frame.get_height():
		for x: int in frame.get_width():
			if frame.get_pixel(x, y).r > 0.35:
				covered += 1
	return covered
