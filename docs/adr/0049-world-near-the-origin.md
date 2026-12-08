# ADR 0049 — The world drawn near the scene's origin

- Status: accepted
- Date: 2026-12-08

## Context

Riders saw the sun's shadows flicker on an RTX 5080 at Medium and Ultra in the Lake Brienz
world file: sun flecks on the road under roadside trees, the shading inside tree crowns, and
whole stretches of forest seemed to shimmer while riding. ORQWA places everything in a ride's
3D world in route metres, with the route's start at the scene's origin, so a long ride spends
most of its time kilometres from the origin (Lake Brienz's routes are 17 to 80 km long).

Godot 4.7 fits each shadow cascade around the camera and snaps the fit to the shadow map's
texels so that shadows hold still as the camera moves
(`RendererSceneCull::_light_instance_setup_directional_shadow`). The snapping unit is derived
from the cascade's bounding radius, computed in single precision from the camera frustum's
corners in world coordinates. Kilometres from the origin those corners round differently with
every millimetre the camera moves; the radius and the unit change in their last bits; and since
the snapped edge is the unit times a large count, the shadow map's window moves by a sizeable
fraction of a texel from one frame to the next. Thin casters (leaves, branches, cut-out ground
cover) are rasterised differently each frame: they flicker.

Measured on 2026-12-08 (RTX 5080, Lake Brienz, km 9 of Interlaken – Brienz, the camera 7.9 km
from the origin, moved 1 mm a frame with the ride paused, the same moment drawn with and without
the sun's shadows so that only the shadows were compared):

- On Ultra, 112 of every 10,000 32-pixel blocks of the shadows flickered a frame. Turning off
  PCSS, splits, SSR, SSAO, MSAA or 16-bit shadow depth changed nothing; a 4096 atlas doubled
  it; turning off the instanced assets' shadows removed it (trees cast the fine shadows).
- With the camera held still nothing changed; 200 m and 2 km from the origin it was 0.9.
- A model of Godot's cascade fit in single precision moves the window by 0.2 to 0.6 texels on
  93 to 98 % of frames at 8 km, on Medium as on Ultra, and stays below 0.03 texels within 1 km.
- Drawing the same place with the world node moved so that the camera sat at the origin cut the
  flicker to 1.7.

Godot offers no setting for this, and a double-precision Godot build would change every
platform's build and the GDExtension.

## Decision

The 3D world is drawn shifted on x and z so that the camera stays near the scene's origin
(R338):

- `RideWorld.keep_camera_near_origin()` runs first in every frame (`SceneShift`). Once the
  camera is more than `SceneShift.AFTER_M` (512 m) from the origin on x or z, the `World` node
  moves by whole metres so that the camera is at the origin again. Height is never shifted: the
  fog's height and the seasons' snow line read it.
- Everything in the world keeps its place in route metres: code places and reads the world's
  parts in the world's own space (`position`, never `global_position`), as the camera's
  streaming focus, the world file's level-of-detail plan and the tools' cameras now do.
- Shaders that pattern by place (textures, noise, wind phases, seasons) add the shift back
  through the global shader uniform `world_shift` and `route_position()`
  (`shaders/route_position.gdshaderinc`).

A shift itself moves the shadow maps' texel grid once, by a fraction of a texel: at riding
speed that is one change every minute or so, where there was one every frame.

## Consequences

- Shadows hold still on every route and preset, also in ORQWA's own worlds; nothing in world
  files or kept worlds changes.
- New code must not mix the world's own coordinates with global ones; new shaders that pattern
  by world position use `route_position()`. `tests/shadow_render_smoke.gd` checks that shadows
  hold still 9 km out and that the terrain's textures do not move with the shift.
- Raindrops already falling when the world shifts are drawn in global space and stay behind;
  the rain restarts already falling (`preprocess`), so it does not thin. `world_shift` is the
  renderer's, shared by every world: a `RideWorld` sets its own on entering the tree and
  restores the one it found on leaving, so the graphics benchmark's world, made and freed during
  a ride, gives the ride's shift back (`SceneShift.current`).
- If Godot ever fits its cascades in camera-relative coordinates, the shift may go.
