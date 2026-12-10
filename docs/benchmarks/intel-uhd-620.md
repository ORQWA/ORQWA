# Intel UHD 620 frame rates

2026-12-05, ThinkPad X1 with touch, Intel Core i7-10510U, Intel UHD Graphics 620 (shared
memory), 16 GB, Windows, a 3840 × 2160 display at 200 %. ORQWA 0.7.0 (`feat/world-licence-keys`
at `ce21797`), Godot 4.7.2, Vulkan 1.3.215. The first measurements on an integrated Intel GPU;
every preset so far was tuned on an Apple M5 Pro and checked on a Galaxy Tab S7
([tablet frame rate](tablet-frame-rate.md)).

## Conditions

- `ORQWA.exe --print-fps` from PowerShell, windowed. The default window is 1600 × 900 interface
  units, 3200 × 1800 pixels at this display's scale; `--resolution 1280x720` is read in interface
  units too and opened at 2560 × 1440. V-Sync was on, as the preset leaves it.
- Preset Low, chosen by the rider; the graphics benchmark (R151) then run from Settings, which
  draws its scene with the main viewport's 3D off and logs each preset's mean fps and p95.
- One run each; the numbers are Godot's one-second fps prints and the benchmark's log lines.

## The start page and a ride

| Where | Forward+, 3200 × 1800 |
|---|---:|
| Start page, course gallery (no world drawn) | 19–23 fps (43–53 ms) |
| Riding a GPX course on Low, open country | 20–26 fps |
| Riding a GPX course on Low, forest and village | 8–9 fps |
| Riding a world file on Low | 6–9 fps (the rider's report) |

The start page costs 45 ms a frame with no world: the hidden world's camera and environment
still render the sky, bloom, fog and tone mapping at full resolution
([ADR 0034](../adr/0034-graphics-benchmark.md), amendment of 2026-12-05). Open country adds
little to that floor; forest and village add 60 to 70 ms.

## The benchmark scene

| Preset | Forward+, 3200 × 1800 | Forward Mobile, 3200 × 1800 | Forward+, 2560 × 1440 |
|---|---:|---:|---:|
| Low | 9.4 fps, p95 113.9 ms | 13.3 fps, p95 77.7 ms | 11.7 fps, p95 88.2 ms |
| Medium | 4.3 fps, p95 239.5 ms | 8.3 fps, p95 124.0 ms | 5.2 fps, p95 200.0 ms |
| High | 2.8 fps, p95 363.5 ms | 5.1 fps, p95 199.4 ms | 3.1 fps, p95 333.5 ms |
| Ultra | 2.4 fps, p95 430.1 ms | 3.9 fps, p95 268.8 ms | 2.6 fps, p95 401.1 ms |

- The Mobile rendering method (`--rendering-method mobile`) is 1.4 times faster on Low and 1.6
  to 1.9 times on the other presets. It warned that FSR 1 is Forward+ only, so Low's 0.77 render
  scale fell back to bilinear scaling there.
- 1.6 times fewer pixels gave 1.25 times the frame rate on Low: a large part of the frame does
  not depend on resolution (draw calls, the shadow pass, vertex work, the sky's fixed passes).
- No preset comes near the benchmark's 60 fps budget; it chose Low and said so.

## What follows

[ADR 0047](../adr/0047-drawing-cheaper.md) sets the plan: the floor first, then trees, occlusion,
shadows, textures and shaders, and the presets last. The next measurement on this computer runs
`scripts/perf/windows.ps1` with `TAKE=floor,kinds,effects` at `PIXELS=1920x1080`
([Measuring frame rate](../development.md#measuring-frame-rate)), so each part's cost is known
before anything is tuned.

## 2026-12-07: the chain, Low, Forward Mobile

The same laptop with the whole chain (#740 to #750, build `perf/renderer@891579e`), started
on the Mobile rendering method by #750, the generated Lake Biel course (`bielersee.oqc`),
`scripts/perf/windows.ps1` with `QUALITY=low` and `TAKE=floor,kinds,effects`, a 1728 × 929
unit window (3456 × 1858 pixels at 200 %), the 3D at half of that. Building the course took
10 minutes; uploading 114 chunks had an 984 ms frame. The laptop throttles during the
7-minute run: samples that change nothing drift from 71 ms to 77, 85 and 106 ms at 1,500 m,
so the steady frame is read from the early samples at each place and only savings above the
drift count.

| Place | Steady frame | GPU | Without 3D | Terrain | Sun shadows | Sky | Trees |
|---|---:|---:|---:|---:|---:|---:|---:|
| 200 m | 71 ms | 66 | 19.9 (GPU 15.8) | 8 | 8 | — | — |
| 1,500 m | 67 ms | 64 | 17.5 (GPU 14.7) | 18 | — | 5 | 1 |
| 3,000 m | 67 ms | 63 | 17.5 (GPU 13.1) | 14 | — | 7 | 4 |

Render CPU is 5 ms and the main loop waits for the GPU: the frame is the GPU's. Water, roads
and props cost 2 to 4 ms each; buildings, SSR, SSAO, glow, MSAA and occlusion culling nothing
measurable (Mobile draws no SSR or SSAO). The one number nobody expected is the floor: 13 to
16 ms of GPU time before a triangle of world, the 2D interface, the minimap and the
compositing at 6.4 million pixels. At 30 fps that is half the budget, hence R337.

Ultra on the same run, for the ceiling: 222 ms a frame (GPU 210 ms) at 200 m.

### Medium on the same run

Medium (3D at 77 %, shadows to 300 m in two 4096 splits, grass, the same window) drew 133 to
188 ms a frame, 5 to 7.5 fps. Steady frames and what each part costs, in ms:

| Place | Steady frame | Without 3D | Terrain | Sun shadows | Sky | Grass |
|---|---:|---:|---:|---:|---:|---:|
| 200 m | 150 | 20.6 (GPU 10.4) | 19 | 36 | 0 | 0 |
| 1,500 m | 142 | 16.6 (GPU 14.8) | 26 | 23 | 16 | 4 |
| 3,000 m | 133 | 17.5 (GPU 16.2) | 16 | 13 | 12 | 0 |

Against Low the whole frame doubles and the shadows quadruple: the two 4096 splits to 300 m
are what Medium adds most of on this GPU, then the sky and the terrain at 2.4 times the
pixels. SSR and SSAO cost nothing because the Mobile method draws neither. Medium is not a
preset for this chip; the benchmark's relief of Low (R334) is.
