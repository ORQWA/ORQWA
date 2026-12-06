# Presets rendered below the window and upscaled

2026-12-06, Apple M5 Pro (20 GPU cores), Metal, Forward+, Godot 4.7.2, a 1280 × 720 window at
the Retina scale (1728 × 972 interface units, about 3456 × 1944 pixels), the native measuring
tool (`TIMED=1`, [measuring frame rate](../development.md#measuring-frame-rate)), the owner's
own Lake Biel course (bielersee, generated), chase camera, the rider paused at 200, 1,500 and
3,000 m. ADR 0047 (R329, R330); the owner's decision of 2026-12-06.

## What changed

| Preset | 3D rendered at | Upscaler | Anti-aliasing | Shadows |
|---|---:|---|---|---|
| Low | 50 % (was 77 %) | FSR 1 | FXAA | 1 split, 1024, to 80 m (was 2 × 2048 to 180 m) |
| Medium | 77 % (was 100 %) | FSR 1 | FXAA (was MSAA 2×) | 2 × 2048 to 180 m |
| High | 77 % (was 100 %) | FSR 2 | FSR 2's own (was MSAA 2×) | 2 × 4096 to 300 m, no PCSS (was 4 to 600 m, PCSS) |
| Ultra | 67 % (was 100 %) | FSR 2 | FSR 2's own (was MSAA 2×) | 4 × 8192 to 600 m, PCSS (was 900 m) |

The Mobile renderer (Android) has no FSR and scales bilinearly. Auto's frame rate limit is the
display's refresh rate instead of 60 fps (R330).

## Frame times, before → after

| Place | Ultra | High | Medium | Low |
|---|---:|---:|---:|---:|
| 200 m | 18.4 → 16.4 ms | 11.7 → 11.0 ms | 8.6 → 6.0 ms | 4.2 → 3.0 ms |
| 1,500 m | 29.2 → 24.8 ms | 18.1 → 15.5 ms | 12.3 → 8.1 ms | 4.7 → 3.3 ms |
| 3,000 m | 33.1 → 27.6 ms | 16.8 → 15.7 ms | 11.0 → 8.4 ms | 4.8 → 3.5 ms |

Low and Medium gain about 1.4 times, Ultra and High 1.1 to 1.2: on this GPU their frames are not
pixel-bound. The trees' tens of thousands of card instances and the shadow passes are
geometry, which rendering fewer pixels does not touch; the impostors (R331) are that step. FSR 2
itself costs about 2 ms at this size.

Looks: FSR 2 at 67 % on Ultra is the sharpness games on this chip ship with; its temporal
anti-aliasing replaces MSAA's. Renders before and after at the standard views are in the pull
request.

## Renders

Ultra, the standard views, software rendering in the dev container (`QUALITY=ultra
scripts/render-views.sh`), before (native pixels, MSAA 2×, shadows to 900 m) and after (67 %
with FSR 2, shadows to 600 m), in `docs/images/presets-upscaling/`:

| Before | After |
|---|---|
| ![Climb, before](../images/presets-upscaling/climb-chase-before.jpg) | ![Climb, after](../images/presets-upscaling/climb-chase-after.jpg) |
| ![Hairpin from above, before](../images/presets-upscaling/hairpin-drone-before.jpg) | ![Hairpin from above, after](../images/presets-upscaling/hairpin-drone-after.jpg) |
| ![Lake, before](../images/presets-upscaling/lake-chase-before.jpg) | ![Lake, after](../images/presets-upscaling/lake-chase-after.jpg) |
| ![Village, before](../images/presets-upscaling/village-chase-before.jpg) | ![Village, after](../images/presets-upscaling/village-chase-after.jpg) |
