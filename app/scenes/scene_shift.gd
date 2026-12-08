class_name SceneShift
extends RefCounted
## The ride's world drawn shifted on x and z so the camera stays near the scene's origin (R338,
## ADR 0049). Godot fits the sun's shadow maps to the camera in single precision: kilometres
## from the origin, the snapping meant to hold them still jitters by parts of a texel from one
## frame to the next, and leaf shadows and sun flecks flicker. Within a kilometre it stays below
## a fiftieth of a texel. The world's parts keep their places in route metres: code places and
## reads them in the world's own space (`position`, never `global_position`), and shaders add
## the shift back (`route_position`).

## How far the camera may go from the scene's origin, on x or z, before the world is shifted.
const AFTER_M: float = 512.0


## The route metres (x, z) to draw at the scene's origin with the camera at `camera`, in the
## world's own space: `shift` while the camera is within `AFTER_M` of it, else the camera's.
static func for_camera(camera: Vector3, shift: Vector2) -> Vector2:
	if absf(camera.x - shift.x) <= AFTER_M and absf(camera.z - shift.y) <= AFTER_M:
		return shift
	return Vector2(roundf(camera.x), roundf(camera.z))


## Draws `world` with route metres `shift` at the scene's origin. Height is never shifted: the
## fog's height and the seasons' snow line read it.
static func apply(world: Node3D, shift: Vector2) -> void:
	world.position = Vector3(-shift.x, 0.0, -shift.y)
	RenderingServer.global_shader_parameter_set("world_shift", shift)
