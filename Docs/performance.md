<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Performance (design doc chunk 10.4)

Source revision: `4178190` with Phase 10 changes (branch `phase10-release`). Measured on 10 December 2026.
The software renderer was later made parallel (`f39fe54`, 11 December 2026); its new numbers are in
[The parallel software renderer](#the-parallel-software-renderer) at the end.

## Machine

| | |
| --- | --- |
| Model | `Mac16,7` (MacBook Pro 16-inch, 2024) |
| Chip | Apple M4 Pro: 14 CPU cores (10 performance, 4 efficiency), 20 GPU cores, Metal 4 |
| Memory | 48 GB |
| System | macOS 27.2.1 (26B131), Xcode 27.2 (27B52) |
| Build | `hexentool`, SwiftPM release configuration (`-O`, whole module), arm64 |

The Mac was not idle: two other builders ran test suites at the same time (load average 4 to 12), so the
numbers are a floor on what the port does, not a best case. Repeating a run moved a percentile by up to about
30 % (most for Metal at 3024 × 1964); the conclusions below hold in every run.

## How it is measured

`timedemo` is in the port: the console command (`CL_TimeDemo_f`) and the client's timedemo source, which plays
one demo message per host frame as fast as it can. Headless, `hexentool benchmark` runs it through the real
client and both renderers (`Engine/Sources/hexentool/Benchmark.swift`, from SwiftQuake's chunk 10.3), so no
new command was needed:

```bash
hexentool benchmark --data <data1> --demo demo1,demo2,demo3 --repeats 3
```

Each frame is timed on its own, from reading the demo to the GPU finishing the picture (`waitUntilIdle`), into
an offscreen Metal target; the software renderer's picture is presented through the same Metal path. A first
pass warms caches and pipelines and is not counted; the three repeats are. The maximum is always the frame
that loads the map (70 to 120 ms), so it is listed but not judged. The software renderer is measured at its
original 320 × 200 and two larger modes; Metal in a 1080p window at the classic 320 × 200 picture and at native
resolution, and in a full-screen 14-inch-Retina-sized window (3024 × 1964) at native resolution.

The demos are the three that ship in `data1` (`demo1.dem` to `demo3.dem`, retail v1.11) and the three
reference demos the C engine records for `Scripts/parity.sh` (`Reference/demos/`, digests in
`Reference/demos/pins.tsv`), copied beside a linked copy of `data1` in a scratch folder.

## Results

Frame times in ms; fps is frames over the summed wall time of the counted passes.

### Retail demos

| Demo | Renderer | Size | Frames | fps | p50 | p95 | p99 | max |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| demo1 | software | 320×200 | 2499 | 787.6 | 1.129 | 2.143 | 3.759 | 93.2 |
| demo1 | software | 640×480 | 2499 | 359.0 | 2.694 | 3.889 | 4.526 | 90.4 |
| demo1 | software | 1280×1024 | 2499 | 137.5 | 6.828 | 10.630 | 13.765 | 103.4 |
| demo1 | Metal | 1920×1080 classic | 2499 | 1025.0 | 0.941 | 1.148 | 1.215 | 99.8 |
| demo1 | Metal | 1920×1080 native | 2499 | 645.7 | 1.568 | 1.925 | 2.017 | 97.4 |
| demo1 | Metal | 3024×1964 native | 2499 | 638.0 | 1.334 | 3.187 | 3.587 | 96.9 |
| demo2 | software | 320×200 | 2376 | 656.2 | 1.171 | 3.675 | 6.944 | 94.5 |
| demo2 | software | 640×480 | 2376 | 400.4 | 2.262 | 3.974 | 4.491 | 78.0 |
| demo2 | software | 1280×1024 | 2376 | 148.4 | 5.831 | 10.859 | 12.528 | 83.1 |
| demo2 | Metal | 1920×1080 classic | 2376 | 1337.4 | 0.727 | 0.852 | 0.974 | 71.6 |
| demo2 | Metal | 1920×1080 native | 2376 | 1138.5 | 0.841 | 0.965 | 1.572 | 77.4 |
| demo2 | Metal | 3024×1964 native | 2376 | 488.8 | 1.434 | 3.553 | 3.868 | 74.5 |
| demo3 | software | 320×200 | 6458 | 1143.1 | 0.818 | 1.439 | 1.610 | 83.1 |
| demo3 | software | 640×480 | 6458 | 497.4 | 1.742 | 3.354 | 3.798 | 85.2 |
| demo3 | software | 1280×1024 | 6458 | 170.8 | 5.423 | 8.879 | 10.941 | 92.7 |
| demo3 | Metal | 1920×1080 classic | 6458 | 1720.6 | 0.570 | 0.763 | 0.844 | 82.4 |
| demo3 | Metal | 1920×1080 native | 6458 | 1423.0 | 0.683 | 0.871 | 1.222 | 83.5 |
| demo3 | Metal | 3024×1964 native | 6458 | 873.1 | 1.119 | 1.345 | 1.724 | 85.1 |

### Reference demos (recorded by the C engine)

| Demo | Renderer | Size | Frames | fps | p50 | p95 | p99 | max |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| paladin-demo1 | software | 320×200 | 493 | 1234.9 | 0.595 | 1.008 | 1.102 | 86.4 |
| paladin-demo1 | software | 640×480 | 493 | 553.1 | 1.518 | 2.667 | 3.092 | 88.9 |
| paladin-demo1 | software | 1280×1024 | 493 | 192.5 | 4.814 | 7.132 | 7.960 | 97.0 |
| paladin-demo1 | Metal | 1920×1080 classic | 493 | 1089.5 | 0.741 | 0.828 | 0.865 | 88.0 |
| paladin-demo1 | Metal | 1920×1080 native | 493 | 663.5 | 1.348 | 1.416 | 1.457 | 86.1 |
| paladin-demo1 | Metal | 3024×1964 native | 493 | 419.4 | 1.957 | 3.007 | 3.141 | 89.6 |
| crusader-village1 | software | 320×200 | 739 | 989.7 | 0.851 | 1.365 | 1.410 | 89.5 |
| crusader-village1 | software | 640×480 | 739 | 422.0 | 2.349 | 3.287 | 3.392 | 90.7 |
| crusader-village1 | software | 1280×1024 | 739 | 155.8 | 6.414 | 8.421 | 9.678 | 92.5 |
| crusader-village1 | Metal | 1920×1080 classic | 739 | 954.4 | 0.875 | 1.212 | 1.252 | 87.0 |
| crusader-village1 | Metal | 1920×1080 native | 739 | 533.8 | 1.804 | 2.143 | 2.182 | 88.4 |
| crusader-village1 | Metal | 3024×1964 native | 739 | 351.6 | 2.714 | 4.129 | 4.604 | 91.5 |
| paladin-rider1a | software | 320×200 | 598 | 1287.1 | 0.590 | 1.209 | 1.339 | 76.5 |
| paladin-rider1a | software | 640×480 | 598 | 590.8 | 1.387 | 2.779 | 3.429 | 77.5 |
| paladin-rider1a | software | 1280×1024 | 598 | 204.6 | 4.421 | 7.386 | 8.998 | 82.7 |
| paladin-rider1a | Metal | 1920×1080 classic | 598 | 1022.2 | 0.829 | 1.045 | 1.110 | 76.1 |
| paladin-rider1a | Metal | 1920×1080 native | 598 | 612.1 | 1.496 | 1.716 | 1.778 | 77.5 |
| paladin-rider1a | Metal | 3024×1964 native | 598 | 364.4 | 2.552 | 3.469 | 3.563 | 78.5 |

Every configuration's p99 is under 14 ms, so every one holds 72 fps (HeXen II's host rate cap) on its slowest
1 % of frames; the game's own 320 × 200 software picture and both Metal resolutions stay under 7 ms.

## Top cost (Instruments)

`xcrun xctrace record --template 'Time Profiler' --launch -- hexentool benchmark --data <data1> --demo demo1
--repeats 1` (61,000 samples at 1 kHz, all six configurations). Inclusive time:

| Share | Where |
| ---: | --- |
| 74.5 % | `SoftwareRenderer.render` (all three software sizes) |
| 54.8 % | `SoftwareRenderer.scanEdges`: R_ScanEdges, generating the spans and drawing the surfaces |
| 16.9 % | `SpanDrawing.drawTextured`: D_DrawSpans8, the textured span loop |
| 12.4 % | `SoftwareRenderer.drawAliasModel`: the alias-model triangles |
| 12.2 % | `MetalRenderer.render` (all three Metal sizes, CPU side) |
| 4.2 % | `DemoPlayer.advance`: reading the demo and running the client |

By the top of the stack, the largest single cost is the Swift runtime's dynamic exclusivity checks
(`swift_beginAccess`/`swift_endAccess` and their stubs, 16 % of all samples), called from the edge-list code
(`leadingEdge`, `trailingEdge`, `generateSpans`, `stepActiveEdges`), which reads and writes the renderer's
`edges` and `surfaces` arrays, stored properties of a class, a few times per edge per row. Array bounds checks
(`Array._checkSubscript`, `_getElement`) are another 14 %. Copying a `BSPMap` per face in `renderFace` (its
retains and releases) is about 3 %.

### What was done about it

In Phase 10, measured, not changed (it was done after 0.9.1: see
[The parallel software renderer](#the-parallel-software-renderer)). Building `hexentool` with `-enforce-exclusivity=unchecked` (an experiment, not kept)
made the software renderer 23 to 29 % faster at p50 (demo1: 1.18 → 0.84 ms at 320 × 200, 7.00 → 5.41 ms at
1280 × 1024) and left Metal unchanged within noise. That flag turns off a memory-safety check for a whole module,
and the project applies its Swift settings to every target alike, so it is not a reasonable fix. The real fix
is to move the scan state (`edges`, `surfaces`, `spans`) into a value the edge loop owns for the length of a
frame, so the checks become static; that rewrites R_EDGE.C's port, which the Phase 5 frame parity pins, for a
renderer that already runs at 137 fps or more at p99 in its largest mode. It is recorded as a candidate for
later, not done in Phase 10.

### A crash the timedemo found, and fixed

The 1280 × 1024 software run of `paladin-demo1` stopped on an index out of range in
`AliasRasterizer.plot`: the light stepped across an alias triangle ended at colormap row 64, one past the
table. Raven's vertex light is at most row 63 (`R_ALIAS.C`: `(255 - light) << VID_CBITS`), but the stepping in
`d_polysa.asm` can pass it, and the assembly then reads whatever memory follows the colormap. The port now
reads the darkest row instead (`AliasRasterizer.lit`, `Engine/Sources/HexenSoftwareRenderer/AliasDrawMode.swift`),
pinned by `AliasLightRowTests` (suite "Alias light rows past the colormap"). No pixel inside the table changes,
and `Scripts/parity.sh` passes after the fix. The retail-demo table above was measured just before the fix
(no retail demo reaches the case); the reference-demo table after it.

## The parallel software renderer

Source revision `f39fe54`, measured on 11 December 2026 on the same Mac (load average 3 to 5). The goal was to
hold 120 fps (8.3 ms) on the slowest 1 % of frames at every software resolution. Every step was checked by
rendering 162 frames of the three retail demos at 320 × 200 (`hexentool render`, frames 50 to 2000) and
comparing them byte for byte with the renderer before the work: every step was identical.

### What changed

1. **The scan state is a value.** `edges`, `surfaces`, `spans` and the per-row lists moved from the renderer
   class into `ScanState`, a struct the edge scanner owns for a frame, so the exclusivity checks became static.
   Brush entities are a class (`PreparedBrush`), so `renderFace` no longer copies a `BSPMap` per face.
2. **Inner loops on buffer pointers.** The span, palette and model loops check exclusivity and bounds once per
   span instead of once per pixel.
3. **Row bands.** A frame's rows are cut into three bands per performance core (`ScreenBand`, at least 16
   rows each), drawn with `DispatchQueue.concurrentPerform`. Each band writes only its own rows, so the
   result cannot depend on the order the bands run in:
   - opaque, sky, turbulent and translucent surfaces (`SurfaceFill`, `TranslucentFill`): the span lists are
     made on one thread, then every band draws its rows of every surface;
   - lit surfaces that miss the cache are built on every core at once, then stored in the order WinQuake
     builds them (`SurfaceBuild`, `ProcessorCores.map`);
   - models, sprites and particles are recorded (`BandDrawRecorder`): each triangle row, point, sprite span and
     particle row is filed by its band, and each band replays its own in the order they were made, so every
     pixel sees the same writes in the same order;
   - the palette upload and the underwater warp.
4. **A larger span pool.** WinQuake's `MAXSPANS` (3000) fills many times a frame on a large screen, and each
   time the surfaces are drawn and the pool starts again, which stopped and restarted the bands dozens of times
   a frame (1.8 cores busy on average at 2040 × 1530). Opaque spans never overlap and each row is drawn once,
   so flushing early changes no pixel; at 65,536 a frame is drawn in one pass (6.7 cores busy), and that step
   alone took 2040 × 1530 from 135 to 241 fps.

### Results

Retail demos, software renderer only (`hexentool benchmark --sizes …`, one repeat; 320 × 200 and 640 × 480
three repeats). 2040 is the widest software screen, so 2560 × 1440 renders as 2040 × 1440.

| Demo | Size | fps | p50 | p95 | p99 | Phase 10 p50 / p99 |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| demo1 | 320×200 | 1111.2 | 0.840 | 1.191 | 1.397 | 1.129 / 3.759 |
| demo1 | 640×480 | 703.1 | 1.330 | 2.103 | 2.375 | 2.694 / 4.526 |
| demo1 | 1280×1024 | 390.6 | 2.518 | 3.324 | 3.650 | 6.828 / 13.765 |
| demo1 | 1920×1080 | 336.3 | 2.904 | 3.776 | 4.208 | |
| demo1 | 2040×1440 | 275.5 | 3.538 | 4.619 | 5.232 | |
| demo1 | 2040×1530 | 267.3 | 3.644 | 4.806 | 5.411 | |
| demo2 | 320×200 | 1128.6 | 0.830 | 1.199 | 1.432 | 1.171 / 6.944 |
| demo2 | 640×480 | 757.1 | 1.208 | 2.009 | 2.279 | 2.262 / 4.491 |
| demo2 | 1280×1024 | 435.8 | 2.212 | 3.430 | 3.824 | 5.831 / 12.528 |
| demo2 | 1920×1080 | 368.7 | 2.609 | 3.994 | 4.407 | |
| demo2 | 2040×1440 | 303.1 | 3.108 | 4.828 | 5.308 | |
| demo2 | 2040×1530 | 293.8 | 3.177 | 5.008 | 5.486 | |
| demo3 | 320×200 | 1425.5 | 0.674 | 1.059 | 1.249 | 0.818 / 1.610 |
| demo3 | 640×480 | 875.6 | 1.063 | 1.710 | 2.548 | 1.742 / 3.798 |
| demo3 | 1280×1024 | 503.8 | 1.735 | 3.073 | 3.395 | 5.423 / 10.941 |
| demo3 | 1920×1080 | 426.6 | 2.310 | 3.486 | 3.972 | |
| demo3 | 2040×1440 | 352.6 | 2.729 | 4.232 | 4.813 | |
| demo3 | 2040×1530 | 345.7 | 2.785 | 4.360 | 4.930 | |

Every resolution's p99 is under 5.5 ms, so the software renderer holds 120 fps on its slowest 1 % of frames
everywhere; the only frame over 8.3 ms is the one that loads the map. All samples ran on the performance cores.

### What is still on one thread

Time Profiler at 2040 × 1530 (demo1): about a third of the main thread's time is inside the parallel sections.
The rest is the edge scan itself (`scanRow`, `generateSpans`, about 18 %), model setup before the triangles are
recorded (`prepareAlias`, about 7 %), building the span lists and band starts, and the demo and client. None of
these stops 120 fps; the edge scan is the next candidate if more is wanted.

### Watching it in the app

`timedemo demo1` in the console plays a demo as fast as the Mac can draw it, with the display's frame sync off,
and prints frames, seconds and fps when it ends. `scr_showfps 1` (saved in the config) draws the frame rate in
the top-right corner at any time.
