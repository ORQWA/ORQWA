extends SceneTree
## R314: every patch of a world file's faded ground cover fades by its own distance, however many
## are in the scene. Each takes a block of Godot's instance-uniform buffer; with the default
## buffer a ride on Ultra placed more than the 4,096 it holds (Lake Brienz, km 9: about 5,400),
## and the rest drew without their own fade.
##
## A grid of more patches than the default buffer holds, all in view, every other one set to
## show and the rest to be faded out: a patch without its own values draws as another's or
## with none, and some of them come out wrong.

const COLUMNS: int = 100
const ROWS: int = 60
const SPACING: float = 0.3
const SIZE: Vector2i = Vector2i(1000, 600)
## Patches stand this far from the camera, well inside the range that shows them and beyond
## the end of the one that fades them out.
const DISTANCE: float = 12.0
const SHOW: Vector2 = Vector2(500.0, 1000.0)
const HIDE: Vector2 = Vector2(0.0, 2.0)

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
	sun.shadow_enabled = false
	view.add_child(sun)
	var camera: Camera3D = Camera3D.new()
	camera.position = Vector3(0.0, 0.0, DISTANCE)
	view.add_child(camera)
	camera.make_current()
	var faded: Mesh = AuthoredCover.faded_mesh(_card(), false)
	_expect(faded != null, "the card has no faded mesh")
	if faded == null:
		quit(1)
		return
	var patches: Array[Vector3] = []
	var shows: Array[bool] = []
	for row: int in ROWS:
		for column: int in COLUMNS:
			var at: Vector3 = Vector3(
				(column - COLUMNS / 2.0) * SPACING, (row - ROWS / 2.0) * SPACING, 0.0
			)
			var shown: bool = (row + column) % 2 == 0
			_patch(view, faded, at, SHOW if shown else HIDE)
			patches.append(at)
			shows.append(shown)
	for frame: int in range(8):
		await process_frame
	var image: Image = view.get_texture().get_image()
	var wrong: int = 0
	for index: int in patches.size():
		var at: Vector2 = camera.unproject_position(patches[index])
		var lit: float = image.get_pixelv(Vector2i(at)).get_luminance()
		if shows[index] != (lit > 0.1):
			wrong += 1
	print("%d of %d cover patches faded wrongly" % [wrong, patches.size()])
	_expect(wrong == 0, "%d cover patches without their own fade" % wrong)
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
	quad.size = Vector2(SPACING * 0.7, SPACING * 0.7)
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
