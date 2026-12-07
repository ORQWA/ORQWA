# ADR 0047 — Drawing the same picture cheaper

- Status: proposed
- Date: 2026-12-05

## Context

ORQWA is meant to run on as many devices as possible, and its worlds, ORQWA's own and the sold
world files, must still look as they do (R43, R89, R282). On 2026-12-05 the maintainer's
ThinkPad X1 (Intel i7-10510U, Intel UHD Graphics 620, 16 GB, Windows, a 3840 × 2160 display at
200 %) rode both kinds of world at 6 to 9 fps on Low. Measured there
([Intel UHD 620](../benchmarks/intel-uhd-620.md)):

- The benchmark's own Low scene takes about 106 ms a frame (9.4 fps) with the start page's 3D
  off; Medium 4.3 fps, High 2.8, Ultra 2.4. The Mobile rendering method gives 13.3 / 8.3 / 5.1 /
  3.9 fps. A window with 1.6 times fewer pixels gives 11.7 fps on Low: the frame is only partly
  pixel-bound.
- The start page, with no world drawn, runs at 21 fps: the hidden world's camera and
  environment still render the sky, bloom, fog and tone mapping at 3200 × 1800 every frame. The
  Galaxy Tab S7 showed the same floor at 27 ms
  ([tablet frame rate](../benchmarks/tablet-frame-rate.md)).
- On a Galaxy Tab S7 (Adreno 650) Low takes about 80 ms of GPU time a frame in Twann –
  Chasseral; the trees' cut-out cards' overdraw, the terrain and the sun's shadows are the large
  parts.
- On an Apple M5 Pro the Twann – Chasseral world file rides at 36 fps on Ultra, 52 on High, 76
  on Medium and 178 on Low (its `memory.md`).

Every preset was tuned on the M5 Pro; nothing was ever measured on an integrated Intel GPU.
Where the frame goes, in the order the measurements and the code support:

1. **A fixed cost every frame, world or not**: the sky is ray-marched (12 steps, each with 4
   sun steps) over two 6-octave cloud noises, and the post-processing runs at the window's full
   resolution, also behind the start page.
2. **Geometry that does not shrink with distance.** World-file trees keep 2,152 to 2,408
   triangles out to 350 m, where a tree is 30 pixels tall; roadside variants have no coarser
   level at all; village sections hold up to 1.1 M triangles and are shown to 2.5 km. The
   tablet study found trees cost 12 to 29 ms, nearly all of it cut-out overdraw.
3. **No occlusion culling**: only the frustum culls, so a ridge hides nothing behind it.
4. **Shadows re-render the near scene** two to four times, PCSS soft shadows to 900 m on Ultra,
   trees, ground cover and lod0 sections all casting; Low still casts to 180 m, with no Off.
5. **Per-pixel shader weight at every distance**: the terrain reads up to 14 anisotropic
   textures plus noise on nearly every pixel; a world file's ground up to 32 taps within 160 m.
6. **Uncompressed textures in world files**: every image becomes RGBA8 with runtime mipmaps
   (`Image.compress` is editor-only), a village section 17 megapixels, about 90 MB, 4 to 8
   times the bandwidth of BC7 or ASTC. Integrated GPUs share their memory bandwidth with the CPU.
7. **Draw calls Godot cannot merge**: 775 horizon materials in Twann – Chasseral (683 of them
   per-section backdrops), up to 91 in one village lod0, up to 82 asset groups per section with
   a node per level, and dithered fades forcing the transparent pass.

Godot's Forward+ is not a bespoke engine pipeline: no GPU-driven culling, no virtual texturing,
no mesh merging. ORQWA will not match games built on such engines, but two to four times is
within reach by drawing the same picture more cheaply.

## Decision

Performance is won by not drawing what cannot be seen and by drawing distant things in a form
sized to their pixels, never by making the near view plainer on High and Ultra (R329). The
work goes in measured steps, each a pull request from `main` of its own, each compared before
and after on three devices (the UHD 620, the Tab S7 and the M5 Pro) at the same places and
cameras with `app/tools/frame_measurer.gd`, which any installed build runs with
`ORQWA_MEASURE=1`:

1. **Measure first.** The measuring tool in every installed build, a Windows script, samples for
   the floor (sky as a flat colour, 3D off) and for a world file's sections, assets, horizon and
   backdrops. Baselines for the three devices in `docs/benchmarks/`.
2. **The floor.** The window's 3D is off whenever the world is hidden (ADR 0034's amendment).
   The sky is rendered into a cubemap and refreshed only when the sun, the weather or the cloud
   drift have moved visibly, so the per-frame sky is one texture read. Bloom off below High; the
   radiance map smaller on Low. Target: under 10 ms with no world on both the UHD 620 and the
   Tab S7.
3. **Trees and ground cover.** An impostor level (crossed cards baked from the model; octahedral
   if turning shows) and an intermediate level of about 400 triangles, in the Blender pipeline
   for ORQWA's models and in the world pipeline's `lods.py`. Full trees are drawn only while
   taller than about 80 pixels; roadside variants get the far level; card geometry is cut to
   its alpha to reduce overdraw. Ground cover casts no shadows. The impostors parked in
   `OPEN-QUESTIONS.md` were for forest beyond the corridor; these replace meshes already drawn.
4. **Occlusion.** A coarse `OccluderInstance3D` per chunk and per world section, built from the
   ground and sunk a little so it stays conservative; `use_occlusion_culling` on. Measured for
   its CPU cost on four cores before it stays.
5. **Shadows by screen size.** Shadow distance and splits chosen so the far cascade still covers
   a few pixels per tree; cells beyond the shadow reach and coarser section levels stop
   casting; PCSS only on Ultra and High. The look within the first few hundred metres stays.
6. **GPU-compressed textures in world files.** An optional `ORQWA_gpu_textures` extension
   carrying BC7/BC1 (desktop) and ASTC (Android) in KTX beside the PNG/JPEG, loaded at runtime
   (`Image.load_ktx_from_buffer`); an ORQWA without it draws the PNG/JPEG as before (ADR 0042's
   extension rule).
7. **Shaders by distance.** Terrain, road and world-file ground in three tiers: full within
   about 100 m, one texture scale without normal maps to 1 km, colour and canopy beyond,
   branching on the fragment's distance. World pipelines atlas a village's materials and the
   per-section horizon backdrops in blocks, as the other horizon tiles already are.
8. **Presets last.** Only with the numbers in hand is the ladder redefined: Low made for tablets
   and integrated GPUs (no sun shadows, render scale about 0.5, half the view, trees to 400 m,
   grass off, the cheap shader tiers near), Medium roughly today's Low, High roughly today's
   Medium and High, Ultra unchanged near the rider; the Mobile rendering method chosen at
   start-up on integrated GPUs, a render scale floor of 33 %, and the benchmark stepping the
   scale down when even Low misses its budget (R328).
9. **Stutter.** Frames of a second while riding: scene additions and cut-out mipmap finishing
   budgeted per frame, shaders warmed before the ride.

## Amendment 2026-12-06 — draw only what is needed

Measured natively on the M5 Pro in the owner's Lake Biel course, Ultra takes 17, 28 and 34 ms
at 0.2, 1.5 and 3 km, trees 5, 13 and 17 ms of it: the far form's cards out to 3,240 m, where
a tree is a few pixels tall. The owner decided: a fourth tree form, an impostor of a few baked
cards, much nearer, thinning with distance, the canopy carrying the forest beyond (R329);
Ultra and High rendered below the window's pixels and upscaled temporally, as games on this
chip do (R329); the Auto frame cap at the display's refresh rate (R328). Targets: Ultra 60 fps
and High 120 fps on the M5 Pro at the default window, Low 30 fps on the UHD 620 at 1080p and
60 on the Tab S7 (R328).

## Consequences

- High and Ultra look the same within about 100 m. Beyond, trees become impostors and forests
  a canopy, as world files already draw them; renders before and after are compared in the
  pull request. Low and Medium may draw less, by design.
- World files keep opening in every ORQWA (ADR 0042): the texture and level-of-detail changes
  are optional extensions and additional files, and the private world pipelines rebuild their
  worlds for them.
- Each step records its measurements in `docs/benchmarks/` with the device, resolution, preset,
  places and camera, so later steps can be judged against the same frames.
- The Mobile rendering method loses SSAO, SSR, PCSS and FSR 1 and the depth prepass; it is
  chosen only where measured faster, never on discrete GPUs.
- The frame counter (R323) and the benchmark (R151) stay the rider's own view of this work.

*Amended 2026-12-07 (R337, #751's measurements):* the first Low run on the Intel UHD 620
([intel-uhd-620.md](../benchmarks/intel-uhd-620.md)) drew a frame of 67 to 71 ms, of which 17
to 20 ms were there before any 3D: the interface, the minimap and the compositing at the
window's 3456 × 1858 pixels on a 200 % display. Terrain was 8 to 19 ms, sun shadows about 8,
the sky 5 to 7. So the interface is the next step: on Low, on a display above 100 %, the
window draws its content at the display's logical size (Godot's viewport content scale) and
scales it up, a quarter of the 2D pixels, while the 3D scales itself up by the same to keep
the preset's pixels. A rider can keep it sharp with the Interface detail. The terrain tier and
the sky cache follow, each measured on the same laptop.
