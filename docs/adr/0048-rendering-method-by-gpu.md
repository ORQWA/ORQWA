# ADR 0048 — The rendering method by graphics chip

- Status: accepted
- Date: 2026-12-06

## Context

ORQWA runs on Godot's Forward+ rendering method everywhere but Android. Forward+ clusters
lights, keeps a depth pre-pass and several full-resolution buffers for effects, and draws its
sky and post-processing in passes that suit discrete GPUs. On an Intel UHD 620 (a ThinkPad X1,
[docs/benchmarks/intel-uhd-620.md](../benchmarks/intel-uhd-620.md)) the same scenes drew 1.4
times faster on Low and 1.6 to 1.9 times faster on the other presets with
`--rendering-method mobile`, with the same shaders and nothing visibly missing on Low and
Medium: the integrated GPU is bandwidth-bound, and the Mobile method's single pass with fewer
buffers is what it needs. The goal of ADR 0047 is 30 fps on such chips; nothing else gives
that much at once.

Godot fixes the rendering method when the engine starts, from the project settings or the
`--rendering-method` argument; a running app cannot switch. A project setting can differ by
platform (Android already runs Mobile), not by GPU.

## Decision

- **Auto chooses by GPU** (R332): Mobile when the adapter is an integrated GPU on Windows or
  Linux, Forward+ otherwise. Apple's GPUs report as integrated and keep Forward+: they are
  fast, and Ultra's temporal upscaling and reflections need it. A rider can choose
  **Standard** or **Mobile** among the graphics details (R90), for a laptop with both chips or
  to compare.
- **ORQWA starts itself again** when the method it runs on is not the one wanted
  (`RenderingMethod`, `app/scenes/rendering_method.gd`): before anything else is set up it
  starts its own executable with the same command line plus `--rendering-method <method>`,
  hides its window and waits for it, quitting with its exit code: a launcher or a measuring
  script (`scripts/perf/windows.ps1`) sees one ORQWA from start to end. The started copy carries the method in its environment, so one the engine would not
  take starts nothing further. The editor, headless runs (tests, the measuring tools under
  software rendering) and the fixed systems (Android, iOS, the web) never start anything. A
  change of the detail applies at the next start, which the settings say, rather than
  restarting under the rider.
- **Nothing is drawn differently on purpose.** The presets, details and the benchmark keep
  their meaning. The Mobile method leaves out what it cannot do (screen-space reflections and
  ambient occlusion, FSR 2) as it does on tablets; the upscaling falls back to FSR 1 or
  bilinear as `RenderOutput` already decides by method.

## Consequences

- An integrated-GPU laptop starts ORQWA twice every time: a Forward+ process that idles
  hidden at four frames a second, and the Mobile one that rides. The cost is a second or two
  at start-up and the idle process's memory. A project
  setting would avoid it only by choosing one method for every computer of a platform, which
  would take Forward+ from the graphics cards or Mobile from the integrated chips.
- Measuring (`scripts/perf/windows.ps1`, ADR 0034) runs on whichever method the computer gets;
  a measurement of the other takes the **Renderer** detail set first.
- Shaders stay written for both methods: no Forward+-only built-ins without a fallback, as the
  Android build requires already.
