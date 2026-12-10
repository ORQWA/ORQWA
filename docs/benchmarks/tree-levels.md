# Per-tree levels of detail

2026-12-06, Apple M5 Pro (20 GPU cores), Metal, Forward+, Godot 4.7.2, a 1280 × 720 window at
the Retina scale (1728 × 972 interface units reported, about 3456 × 1944 pixels), the native
measuring tool (`app/tools/measure_frames.gd` with `TIMED=1`, see
[measuring frame rate](../development.md#measuring-frame-rate)); counts under software Vulkan
in the dev container where noted. ADR 0047, step 3, first part.

## What changed

Godot's own mesh LOD chose one level per 160 m cell of trees from the cell's closest point, so
one near tree kept its whole cell at full detail, and every switch popped. Now the core sorts
each cell's trees into the full, medium and far forms by each tree's own distance
(`TreeLevels`, `orqwa_app::authored::copies`), every 20 m the camera moves, a few chunks a
frame, at the preset's distances:

| Preset | Full to | Medium to | Far to (unchanged) | In a crowd |
|---|---:|---:|---:|---:|
| Low | 50 m | 140 m | 600 m | × 0.5 |
| Medium | 80 m | 220 m | 1,200 m | × 0.5 |
| High | 110 m | 320 m | 2,200 m | × 0.5 |
| Ultra | 140 m | 450 m | 3,240 m | × 0.6 |

(The first part's distances; the second part below moves them.)

A tree with four others within 10 m stands in a crowd, whose neighbours hide the change. Two
levels share a band 5 % of the switch distance either side (4 to 60 m), where the shaders fade
one out as they fade the other in by a screen-space dither turned over between the levels
(`tree_fade.gdshaderinc`): each pixel is drawn by exactly one level, in the opaque or cut-out
path with depth and shadows, and no tree pops. Each tree ends at the range the same way,
instead of whole cells fading through the transparent path. The cells stay at 160 m, a node
per cell and level, drawn only where the cell has trees at that level.

## Conditions

- The bundled Twann – Chasseral course, chase camera, the rider paused at 2,750 m (the wooded
  climb above Twann), 9,000 m (the plateau) and 16,000 m (below the summit); Ultra and Low.
  "Trees" is the frame minus the frame without the trees' nodes (`TAKE=kinds`).
- Before: `main` at `181fb611`. After: this change. Ultra was run twice each, alternating, on an
  idle Mac; the pairs agree to 0.3 ms. Each run opens its own Godot; a run started while the
  previous one was still up was capped at the display's 120 Hz and discarded.

## Frame times

| Place | Preset | Frame before → after | Trees before → after |
|---|---|---:|---:|
| 2,750 m | Ultra | 35.4 → 35.5 ms | 22.6 → 22.5 ms |
| 9,000 m | Ultra | 51.1 → 47.5 ms | 35.1 → 31.4 ms |
| 16,000 m | Ultra | 48.6 → 47.7 ms | 38.2 → 35.5 ms |
| 2,750 m | Low | 5.5 → 6.2 ms | 0.9 → 0.7 ms |
| 9,000 m | Low | 3.9 → 4.6 ms | 0.1 → 0.1 ms |
| 16,000 m | Low | 4.9 → 5.5 ms | 0.7 → 0.8 ms |

Low's frames without trees differed by 0.7 ms between the two runs (system noise, the same
nodes hidden); its trees cost under a millisecond on this GPU either way.

Two earlier forms were measured and dropped: one node per chunk (no cells) cost 4 ms more at
Ultra in forest and on the summit view, as whole chunks of far trees went into the shadow
cascades and the camera's frustum; and bands of 12 % cost 2 ms more in forest, as every tree in
a band is rasterised by both levels. Trees remained 22 to 36 ms of an Ultra frame on this
machine: the far form's cards, tens of thousands of them across kilometres, which the second
part below takes on.

## Draw calls and primitives

Native, in view (Godot's primitive counter multiplies a plain mesh's primitives by its
instances but not a mesh with built-in LODs, so before/after primitives are not comparable;
draw calls are):

| Place | Preset | Draw calls before → after |
|---|---|---:|
| 2,750 m | Ultra | 3,685 → 3,483 |
| 9,000 m | Ultra | 5,452 → 5,388 |
| 16,000 m | Ultra | 4,375 → 4,221 |
| 2,750 m | Low | 528 → 580 |
| 9,000 m | Low | 394 → 396 |
| 16,000 m | Low | 437 → 455 |

## Renders

Before and after at the standard views on Medium under software rendering
(`scripts/render-views.sh`), all 38 views compared pixel by pixel (channels differing by more
than 20/255) with an earlier form of the change: at most 4.7 % of a frame (junction-drone),
3.2 % on the hairpin, 0.1 % on the climb, nothing on the city and Oberalp views. The four
pairs below are the final form: 5.7 % on the forest floor and the junction from above, 2.8 %
on the hairpin, 2.2 % in the village; the differences are the wind between captures and
crowded trees in the middle distance in their medium form. In `docs/images/tree-levels/`:

| Before | After |
|---|---|
| ![Hairpin, before](../images/tree-levels/hairpin-chase-before.jpg) | ![Hairpin, after](../images/tree-levels/hairpin-chase-after.jpg) |
| ![Forest floor, before](../images/tree-levels/forest-floor-before.jpg) | ![Forest floor, after](../images/tree-levels/forest-floor-after.jpg) |
| ![Junction from above, before](../images/tree-levels/junction-drone-before.jpg) | ![Junction from above, after](../images/tree-levels/junction-drone-after.jpg) |
| ![Village, before](../images/tree-levels/village-chase-before.jpg) | ![Village, after](../images/tree-levels/village-chase-after.jpg) |

## Impostors, thinning and a shorter range

2026-12-06, the second part (R331): a fourth form, an impostor of three cards baked from each
model (`art/vegetation/impostors.py`: the front, the side and the crown from above, 512 × 512
each, the leaves tinted per tree by a mask), six triangles a tree and no shadow; every second
tree from the preset's thinning distance and every fourth from half as far again, chosen by a
hash of where each stands; and the switches and the range nearer, where the ground's canopy
carries the forest:

| Preset | Full to | Medium to | Far to | Impostors to (range) | Thinned from |
|---|---:|---:|---:|---:|---:|
| Low | 60 m | 120 m | 220 m | 500 m (was 600) | 300 m |
| Medium | 110 m | 200 m | 400 m | 900 m (was 1,200) | 500 m |
| High | 180 m | 350 m | 700 m | 1,600 m (was 2,200) | 900 m |
| Ultra | 260 m | 500 m | 1,000 m | 2,500 m (was 3,240) | 1,200 m |

Measured on the generated Lake Biel course (`bielersee.oqc`, the owner's; 2026-12-06, the same
Mac, full screen on the 4K main display, 3840 × 2160 pixels), chase camera, the rider paused at
200 m (the lakeside village), 1,500 m (below the cliff) and 3,000 m (the slope's wooded foot).
Before: `main` at `ba62df27`, after: this change, one run each, a pause between runs, Godot's
window forced to full screen by the tool so both runs draw the same pixels (an earlier pair at
differing window sizes was discarded).

### Frame times

| Place | Preset | Frame before → after | Trees before → after |
|---|---|---:|---:|
| 200 m | Ultra | 19.8 → 17.4 ms | 4.5 → 1.9 ms |
| 1,500 m | Ultra | 31.2 → 24.9 ms | 12.2 → 6.2 ms |
| 3,000 m | Ultra | 37.7 → 28.5 ms | 17.4 → 8.8 ms |
| 200 m | High | 13.7 → 12.5 ms | 1.7 → 0.2 ms |
| 1,500 m | High | 20.8 → 17.9 ms | 4.9 → 1.6 ms |
| 3,000 m | High | 19.0 → 15.9 ms | 5.3 → 1.6 ms |
| 200 m | Medium | 10.3 → 9.2 ms | 1.1 → 0.0 ms |
| 1,500 m | Medium | 14.2 → 13.8 ms | 1.1 → 0.7 ms |
| 3,000 m | Medium | 12.9 → 12.0 ms | 1.6 → 0.6 ms |
| 200 m | Low | 5.2 → 5.2 ms | 0.0 → 0.0 ms |
| 1,500 m | Low | 5.8 → 5.5 ms | 0.1 → 0.0 ms |
| 3,000 m | Low | 5.6 → 5.6 ms | 0.0 → 0.0 ms |

"Trees" is the frame minus the frame with the trees' nodes hidden; a difference under half a
millisecond is noise between runs. Ultra's trees halve; what remains of them is the far form's
cards to 1,000 m and the impostors beyond, and the rest of the frame (15 to 20 ms without
trees at 4K: terrain, grass, shadows) is for the later steps of ADR 0047. Medium and Low draw
their trees in a millisecond or less on this GPU already, so they gain little here; their
nearer switches are for integrated GPUs, where every card counts
([Intel UHD 620](intel-uhd-620.md)).

### Draw calls

| Place | Ultra before → after | High before → after | Medium before → after |
|---|---:|---:|---:|
| 200 m | 3,048 → 2,513 | 2,414 → 1,521 | 1,091 → 678 |
| 1,500 m | 3,698 → 2,218 | 2,403 → 1,291 | 983 → 694 |
| 3,000 m | 3,964 → 2,342 | 2,272 → 1,365 | 939 → 713 |

### Renders

Native Ultra captures from the measuring runs on the 4K display (scaled to 1280 wide): the
drone camera over the wooded shore at 6,000 m, over the slope above the village at 9,000 m and
the chase camera at 3,000 m. Trees to about 500 m are the same models as before; beyond,
impostors stand where cards stood, and the far slopes' thinned trees sit on the canopy. In
`docs/images/tree-levels/`:

| Before | After |
|---|---|
| ![Wooded shore from above, before](../images/tree-levels/impostors-forest-drone-before.jpg) | ![Wooded shore from above, after](../images/tree-levels/impostors-forest-drone-after.jpg) |
| ![Slope above the village, before](../images/tree-levels/impostors-slope-drone-before.jpg) | ![Slope above the village, after](../images/tree-levels/impostors-slope-drone-after.jpg) |
| ![Foot of the slope, before](../images/tree-levels/impostors-foot-chase-before.jpg) | ![Foot of the slope, after](../images/tree-levels/impostors-foot-chase-after.jpg) |

### A world file, and its ground cover ahead of the rider (#751)

The same Mac and display, the Twann – Chasseral world file (its own trees and levels, which
this change leaves as their author wrote them), the rider paused at 2,750 m and 9,000 m:
before, `main`; after, this branch. Low 14.6 / 15.4 → 10.2 / 11.5 ms; Medium 33.2 / 29.2 →
34.8 / 20.6 ms (one run each; the 2,750 m Medium pair is within a run's spread). With it, the
fix for #751: a world's placed copies are measured from 8 m ahead of the camera, and its
short-reach assets (ground cover, rocks) are chosen again every 4 m instead of 20. Sorting
every asset of every placed section cost 5.4 ms a time (600 groups); the short-reach groups of
the sections within reach alone cost 1.2 ms (p95 2.4 ms) every 4 m on this CPU, 156 times along
the climb to 2,750 m. The renders at rest show no difference: the trailing circle shows while
riding.
