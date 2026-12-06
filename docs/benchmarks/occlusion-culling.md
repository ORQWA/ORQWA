# Occlusion culling from the ground

2026-12-05, dev container on x86-64 Linux, software Vulkan (lavapipe), Godot 4.7.2, a 1280 × 720
window. Occlusion culling runs on the CPU, so the draw calls and primitives counted here are
what a GPU would be given; the frame times under software rendering say nothing and are not
shown. ADR 0047, step 4.

## Conditions

- `app/tools/frame_measurer.gd` with `ORQWA_MEASURE=1`, `TAKE=effects`, chase camera, the rider
  paused at 2,750 m (the wooded climb above Twann), 9,000 m (the plateau) and 16,000 m (the open
  view below the summit), on Low and Ultra.
- The bundled Twann – Chasseral course (`core/orqwa-gd/courses/twann-chasseral.oqc`, ORQWA's own
  world) and the Twann – Chasseral world file (orqwa-worlds, sealed with the development key),
  its route of the same name.
- Occluders: `GroundOccluder` under every chunk's ground and every section's `terrain` mesh, a
  grid of about 24 cells across whose nodes take the lowest vertex around them, 2 m lower. The
  `-occlusion` sample turns the viewport's occlusion culling off; everything else is the same
  frame. The shadow passes are not culled by occluders and come out identical.

## In view, with and without occlusion culling

| Place | Preset | Draw calls | Primitives |
|---|---|---:|---:|
| Course, 2,750 m | Low | 536 → 383 (−29 %) | 600,725 → 410,372 (−32 %) |
| Course, 9,000 m | Low | 482 → 446 (−7 %) | 396,721 → 371,345 (−6 %) |
| Course, 16,000 m | Low | 452 → 451 | 465,496 → 465,450 |
| Course, 2,750 m | Ultra | 3,685 → 747 (−80 %) | 1,699,988 → 1,071,242 (−37 %) |
| Course, 9,000 m | Ultra | 4,375 → 3,101 (−29 %) | 904,398 → 808,947 (−11 %) |
| Course, 16,000 m | Ultra | 5,452 → 5,448 | 3,280,172 → 3,280,008 |
| World file, 2,750 m | Low | 1,191 → 379 (−68 %) | 5,307,309 → 2,999,077 (−43 %) |
| World file, 9,000 m | Low | 711 → 584 (−18 %) | 6,380,452 → 5,130,370 (−20 %) |
| World file, 16,000 m | Low | 781 → 749 (−4 %) | 6,747,140 → 6,743,867 |

The world file on Ultra did not finish loading its sections around the first place within the
run's 50-minute limit under software rendering (its lod0 sections are up to 70 MB, decoded on
the CPU there), so it has no row; a GPU run measures it.

Where a hillside stands in front of the rider, a third to two fifths of the primitives and most
of the draw calls go: whole cells of trees, buildings and props behind the hill, and in the
world file whole sections. On the open view below the summit nothing is hidden and nothing is
saved. An occluder hides only instances whose whole bounds lie behind it, so a 480 m chunk's
ground or a street mesh rarely goes; the trees' and buildings' 160 m cells do.

## What the world file draws

At Low the world file gives the GPU 3 to 6.7 million primitives a frame against the course's
0.4 to 0.6 million at the same places: its trees keep 2,152 to 2,408 triangles to 70 m, then a
56-triangle card to the view's end, and its ground cover is 309,000 cards. That is ADR 0047's
step 3 (impostors and an intermediate level), measured here before it is done.

## What is not measured here

The CPU cost of the culling itself: Godot raycasts the occluders on worker threads each frame.
On a four-core laptop that cost is part of the frame times `scripts/perf/windows.ps1` reports
with `TAKE=effects` (`-occlusion`), and of the Tab S7's. The occluders are built once per chunk
or section, on the worker threads that already simplify the ground or make the scene.
