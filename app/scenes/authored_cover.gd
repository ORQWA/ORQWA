class_name AuthoredCover
extends RefCounted
## Rendering for assets that opt into the world file's cutout distance fade.

const SHADER: Shader = preload("res://shaders/authored_cover.gdshader")
const LOAD_FADE_SECONDS: float = 0.3


static func faded_mesh(mesh: Mesh, tinted: bool) -> Mesh:
	if mesh == null:
		return null
	var copy: Mesh = mesh.duplicate() as Mesh
	for surface: int in copy.get_surface_count():
		var source: BaseMaterial3D = copy.surface_get_material(surface) as BaseMaterial3D
		if (
			source == null
			or source.transparency != BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			or source.albedo_texture == null
			or source.cull_mode != BaseMaterial3D.CULL_BACK
			or source.specular_mode != BaseMaterial3D.SPECULAR_DISABLED
		):
			return null
		var material: ShaderMaterial = ShaderMaterial.new()
		material.shader = SHADER
		material.set_shader_parameter("base_texture", source.albedo_texture)
		material.set_shader_parameter("base_colour", source.albedo_color)
		material.set_shader_parameter("tint_is_srgb", tinted)
		material.set_shader_parameter("cutoff", source.alpha_scissor_threshold)
		material.set_shader_parameter("roughness", source.roughness)
		copy.surface_set_material(surface, material)
	return copy


static func arrive(instance: MultiMeshInstance3D) -> void:
	instance.set_instance_shader_parameter("fade_in", 0.0)
	var tween: Tween = instance.create_tween()
	tween.tween_method(
		func(value: float) -> void: instance.set_instance_shader_parameter("fade_in", value),
		0.0,
		1.0,
		LOAD_FADE_SECONDS
	)
