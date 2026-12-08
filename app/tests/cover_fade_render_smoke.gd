extends SceneTree
## R314: every patch of a world file's faded ground cover fades by its own distance, however many
## are in the scene. Each takes a block of Godot's instance-uniform buffer; with the default
## buffer a ride on Ultra placed more than the 4,096 it holds (Lake Brienz, km 9: about 5,400),
## and the rest drew without their own fade. Godot logs an error for each it has no room for,
## which fails this check (scripts/checks/godot.py fails on any error line).

## More cover patches than Godot's default buffer holds.
const PATCHES: int = 6000
const SIZE: Vector2i = Vector2i(320, 240)

var _failed: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var view: SubViewport = SubViewport.new()
	view.size = SIZE
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var environment: Environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	var world_environment: WorldEnvironment = WorldEnvironment.new()
	world_environment.environment = environment
	view.add_child(world_environment)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation = Vector3(-1.0, 0.3, 0.0)
	view.add_child(sun)
	var camera: Camera3D = Camera3D.new()
	camera.position = Vector3(0.0, 0.0, 10.0)
	view.add_child(camera)
	camera.make_current()
	var faded: Mesh = AuthoredCover.faded_mesh(_card(), false)
	_expect(faded != null, "the card has no faded mesh")
	if faded == null:
		quit(1)
		return
	# Out of view, as the cover of the sections round a rider is.
	for index: int in PATCHES:
		var at: Vector3 = Vector3(float(index % 100), -50.0, -floorf(index / 100.0))
		_patch(view, faded, at, Vector2(0.0, 2000.0))
	await process_frame
	# Placed last, so the default buffer would have had no room for them: one well in its fade
	# range, one beyond the end of it, both 10 m from the camera.
	_patch(view, faded, Vector3(-3.0, 0.0, 0.0), Vector2(500.0, 1000.0))
	_patch(view, faded, Vector3(3.0, 0.0, 0.0), Vector2(0.0, 2.0))
	for frame: int in range(6):
		await process_frame
	var image: Image = view.get_texture().get_image()
	# 3 m aside at 10 m: 0.29 of the half-width (75° high, 4:3), either side of the middle.
	var shown: float = image.get_pixel(int(SIZE.x * 0.353), SIZE.y / 2).get_luminance()
	var faded_out: float = image.get_pixel(int(SIZE.x * 0.647), SIZE.y / 2).get_luminance()
	print("cover in range %.3f, beyond its range %.3f" % [shown, faded_out])
	_expect(shown > 0.2, "a patch in its fade range is not drawn (%.3f)" % shown)
	_expect(faded_out < 0.05, "a patch beyond its fade range is drawn (%.3f)" % faded_out)
	if _failed:
		quit(1)
		return
	print("COVER FADE RENDER SMOKE TEST PASSED")
	quit(0)


## A ground-cover card as world files make them: a white cut-out quad.
func _card() -> Mesh:
	var image: Image = Image.create(4, 4, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	quad.material = material
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, quad.get_mesh_arrays())
	mesh.surface_set_material(0, material)
	return mesh


func _patch(view: SubViewport, mesh: Mesh, at: Vector3, fade_range: Vector2) -> void:
	var patch: MeshInstance3D = MeshInstance3D.new()
	patch.mesh = mesh
	patch.position = at
	view.add_child(patch)
	patch.set_instance_shader_parameter("fade_range", fade_range)
	patch.set_instance_shader_parameter("fade_in", 1.0)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		push_error("COVER FADE RENDER SMOKE TEST FAILED: " + message)
		_failed = true
