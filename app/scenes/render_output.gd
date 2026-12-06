class_name RenderOutput
extends RefCounted
## How the 3D is brought to the window's pixels (R329, R330, ADR 0047): rendered below them
## and upscaled, and capped at the display's refresh rate.


## The upscaler for 3D drawn at `render_scale` of the window's pixels: FSR 2 (temporal,
## anti-aliasing on its own) or FSR 1, as the preset asks (`upscale`), on the Forward+
## renderer; the Mobile renderer has neither and scales bilinearly. With multisampling asked
## for apart from the preset, FSR 1 keeps it.
static func scaling_mode(render_scale: float, upscale: String, msaa: int) -> Viewport.Scaling3DMode:
	if render_scale >= 1.0:
		return Viewport.SCALING_3D_MODE_BILINEAR
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		return Viewport.SCALING_3D_MODE_BILINEAR
	if upscale == "fsr2" and msaa == Viewport.MSAA_DISABLED:
		return Viewport.SCALING_3D_MODE_FSR2
	return Viewport.SCALING_3D_MODE_FSR


## Auto's frame rate limit: the refresh rate of the display `window` is on (R330), 60 where it
## cannot be read.
static func display_refresh_rate(window: Window) -> int:
	var rate: float = DisplayServer.screen_get_refresh_rate(window.current_screen)
	return roundi(rate) if rate > 0.0 else 60
