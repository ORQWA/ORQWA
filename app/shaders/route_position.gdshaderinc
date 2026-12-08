// The scene is drawn shifted on x and z so the camera stays near its origin, where the sun's
// shadow maps hold still (RideWorld.keep_camera_near_origin, R338). Textures, noise and the
// seasons follow the route's own metres instead, wherever the scene is shifted to.
#ifndef ROUTE_POSITION_INCLUDED
#define ROUTE_POSITION_INCLUDED

// Route metres (x, z) drawn at the scene's origin.
global uniform vec2 world_shift;

// A point in the scene, in the route's metres.
vec3 route_position(vec3 scene_position) {
	return scene_position + vec3(world_shift.x, 0.0, world_shift.y);
}

#endif
