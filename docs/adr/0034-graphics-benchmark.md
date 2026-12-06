# ADR 0034 — Graphics calibration from rendered frames

- Status: accepted
- Date: 2026-10-26

## Context

Choosing a graphics preset by hand requires trial rides (#353, R151). Device names cannot
reliably predict performance across GPUs, rendering backends, screen resolutions and power
modes. A calibration must work before a rider imports a course, without network requests,
and preserve their course, devices, ride history and settings on cancellation.

## Decision

Settings → Graphics offers **Benchmark graphics**. A separate viewport draws a deterministic
offline road, village, dense forest, grass and water using `RideWorld`, the production mesh
conversion, instance selection, model loaders, shaders and quality presets. Its 3D target is
the main window's current render resolution. It owns its world and environment; the loaded
course is never replaced. The fixture is built in Rust and adds no downloads or assets.

Every preset from Low to Ultra has three seconds of shader warm-up followed by three seconds
of frame samples. Uploads and background ground simplification finish before timing starts.
Wall time is measured between `RenderingServer.frame_post_draw` signals, so it includes CPU
and rendering costs rather than a smoothed FPS counter. A repeating camera pan covers the
same views for each preset. The frame cap and V-Sync are temporarily disabled.

The Rust application layer chooses the highest preset whose 95th-percentile frame time is
within the 60 fps budget with 5% scheduling tolerance. Repeated stutters therefore fail even
when average FPS is high. If none meets the target, Low is selected and the rider is told it
was below target. Only a complete run can yield a result. Applying it atomically saves the
preset and clears every detail override in `computer.toml`, including the frame cap and
V-Sync overrides, so the next ride uses what was measured with the usual 60 fps cap.

*Amended 2026-12-06 (R333, ADR 0047):* on integrated GPUs no preset reaches 60 fps, and Low
with its details at Auto can stay far from rideable. When none of the four presets meets the
budget, the run goes on with Low relieved step by step (`orqwa_app::graphics::RELIEF`: a
render scale of 40 %, then 33 %, then 33 % without sun shadows), each measured as the presets
are. The recommendation is the first relief that meets the budget; failing that, the sharpest
of plain Low and its reliefs that keeps 30 fps with the same tolerance; failing that, Low with
every relief. Applying a relieved result saves those details set and the others Auto, in one
write, with the frame rate limit at 30 when the result stays below the budget: on a 60 Hz
display 40 fps wavers between one and two refresh intervals, a steady 30 does not, and the
chip runs cooler. The settings say what was applied. Fast computers see no change: the run ends
with the presets as before.


Cancel, Escape, closing the preview, application focus loss, resizing the main window or a
two-minute timeout discards the run. Completion and cancellation restore the previous live
frame cap, V-Sync and global shadow-atlas size before closing the preview. Headless rendering
cannot calibrate hardware. No ride is started, recorded or uploaded.

## Consequences

The result is a starting preset for this resolution and power mode, not a promise that
every course holds 60 fps: dense cities, weather and thermal throttling can differ from the
bounded workload. Riders can rerun after changing display or power mode, and choose manually.
No generator or stored-world version changes, dependencies or network endpoints are needed.

Rust tests cover warm-up, preset selection, stutters, incomplete and invalid samples and
atomic settings updates. The Godot smoke test covers the binding, application and cancelled
settings, and can exercise the actual preview under software Vulkan. Software-renderer FPS
is not evidence for native GPU performance; native runs remain the way to check calibration
on macOS, Windows, Linux and Android hardware.

## Amendment 2026-10-27 — Physical pixels and an isolated preview

On an M5 Pro, the 2722 × 1710 pixel window reported a 5444 × 3420 texture size at a UI
scale of 2. Godot's window texture metadata includes its stretch transform
([upstream issue](https://github.com/godotengine/godot/issues/110922)); reading the actual
framebuffer image confirmed 2722 × 1710. Calibration had therefore drawn four times the
pixels a ride would draw. The preview now takes the physical `Window.size`, independent of
the interface scale, and reports those dimensions with its result.

The main viewport's 3D is suspended while the separate preview runs. A hidden ride still
owns its camera and post-processing, which otherwise add a second 3D workload even though
its geometry is hidden. Its original `disable_3d` value is restored alongside the other
rendering settings. Settings is hidden before the exclusive preview opens, then shown with
the result (or cancellation): two exclusive children of the root window conflicted on macOS.
The rendered regression opens Settings first and exercises a non-unit interface scale.
The preview shows rolling live FPS; completion shows measured FPS and physical dimensions,
and each preset's mean FPS and p95 are logged for diagnosis. The native
[M5 Pro comparison](../benchmarks/graphics-calibration.md) selected Ultra at 81.5 fps after
these fixes, with the selection budget unchanged.

## Amendment 2026-12-05 — 3D off whenever the world is hidden

The hidden ride's camera and post-processing were suspended only during calibration. Behind the
start page, the ride summary and video rides, the root viewport still drew the sky (its
atmosphere, clouds, sun and haze passes), bloom, fog and tone mapping at the window's full
resolution: about 27 ms a frame on a Galaxy Tab S7, the "floor of a frame with no 3D world" in
[the tablet measurements](../benchmarks/tablet-frame-rate.md), and about 45 ms on an Intel
UHD 620 at 3200 × 1800, where the start page alone ran at 21 fps. `main.gd` now turns the
window's 3D off whenever the world is not visible, and in picture-in-picture as before; the
benchmark saves and restores that value as it did. Rides draw exactly as before.

*Amended 2026-12-06 (R333, ADR 0047):* on integrated GPUs no preset reaches 60 fps, and Low
with its details at Auto can stay far from rideable. When none of the four presets meets the
budget, the run goes on with Low relieved step by step (`orqwa_app::graphics::RELIEF`: a
render scale of 40 %, then 33 %, then 33 % without sun shadows), each measured as the presets
are. The recommendation is the first relief that meets the budget; failing that, the sharpest
of plain Low and its reliefs that keeps 30 fps with the same tolerance; failing that, Low with
every relief. Applying a relieved result saves those details set and the others Auto, in one
write, with the frame rate limit at 30 when the result stays below the budget: on a 60 Hz
display 40 fps wavers between one and two refresh intervals, a steady 30 does not, and the
chip runs cooler. The settings say what was applied. Fast computers see no change: the run ends
with the presets as before.
