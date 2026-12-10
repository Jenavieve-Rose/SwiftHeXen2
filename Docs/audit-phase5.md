<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 5 audit: Software renderer

Run on 10 December 2026 on Apple Silicon (arm64), macOS 27.2.1, Xcode 27.2, Swift 6.4.3,
swift-format 6.4.3. Retail data: `GameData/data1` (v1.11 `pak0`/`pak1`) and `GameData/Portals` (`pak3`),
all SHA-256 checked. Source release: `hexen2/H2MP/code`. The differences this phase acts on are in
`Docs/differences-phase5.md`; decisions D-20 to D-24 are in the design doc.

## Tests

| Id | Result | Evidence |
| --- | --- | --- |
| T5.1 | Pass | `DepthRuleTests` ("Depth and mask rules"): alias triangles, sprites and particles draw over equal depth and not over nearer depth; alias skins draw index 255, sprites skip it |
| T5.2 | Pass | `TranslucentWriterTests` "T5.2: the translucent writers match the translated assembly in every index" against `Fixtures/translucent-writers.bin`, drawn by the translated C (`Reference/relatives/relatives_fixture.c`): `D_DrawSpans16T`, translucent `Turbulent8`, `D_SpriteDrawSpansT`, particles in colours 0–511, and the translucent and special-translucent alias modes on both the span and subdivision paths. `Reference/verify_translations.py` checks the committed fixture is what the C writes now |
| T5.3 | Pass | `AliasScaleTests` "T5.3: scaled, absolutely lit alias models match the C reference in every index": 9 cases (every scale axis and anchor, scales 0.4 to 2.5, several `abslight` levels, one normally lit) over the clipped, unclipped and subdivided paths, against `Fixtures/alias-scale.bin` from the C reference's `alias` capture mode; the bounding-box verdict of each case is checked too. Shifting the light or the scale by one makes every drawn case fail. `Reference/verify_alias_scale.py` regenerates both fixtures and finds them unchanged |
| T5.4 | Pass | `RoomTests` "T5.4: the room fixture matches HeXen II's reference in all 64,000 indices" |
| T5.5 | Pass | `RetailCheckpointTests` (ledger L-8, re-enabled): the screens at frames 32, 128 and 256 of `paladin-demo1`, `crusader-village1` and `paladin-rider1a`, plus `crusader-village1` 230, 700 and 900 (D-23), have the SHA-256 of the C reference's screens: 0 differing indices |
| T5.6 | Pass | `Reference/verify_frames.py` (run by `Scripts/parity.sh`): all 12 checkpoint screens and their 72 stage images (world, models, translucent pass, view model, particles, warp) match the C reference in every index, depth buffers included. Twelve, not nine: D-23 added three frames to reach a centre print, an alias draw mode and a translucent pass |
| T5.7 | Pass | `Reference/verify_translations.py` (run by `Scripts/parity.sh`): 33 translated routines against their nearest C relative, from `D_PolysetDraw` against `d_polyse.c` to each draw mode through a source-returning table, `D_DrawSpans16T` against `D_DrawSpans8`, `D_DrawSingleZSpans` against `D_DrawZSpans` and `R_GenerateTSpans` against `R_GenerateSpans`: every index equal (for example 205,064,078 depths for `D_DrawSingleZSpans`) |
| T5.8 | Pass | `Reference/verify_frames.py` draws every checkpoint twice in C and compares images and depth buffers: identical. `platform/assembly_only.c` holds no stub; reaching one would stop the capture |

## Phase items

| Id | Result | Evidence |
| --- | --- | --- |
| A5.1 | Clean after a fix | The span, edge, sprite, alias and particle loops write into buffers allocated once per mode. The underwater warp rebuilt its two lookup tables every frame; `WarpLookup` now builds them once per view rectangle. `fadeScreen` builds its 2,048-entry row table per call, as `Draw_FadeScreen` does: it is a menu overlay, not a span loop |
| A5.2 | Clean | `SurfaceCache` has a fixed 768 KB budget (`SURFCACHE_SIZE_AT_320X200`) and evicts the least recently used surface; `SurfaceCacheTests` check the budget, eviction and that a new level releases every surface of the old one |
| A5.3 | Clean | The tint tables are `let` arrays loaded once with the level's assets. `TintTableTests` checks that their buffer addresses are unchanged across frames and that the overlay's blend table shares the renderer's |
| A5.4 | Clean | Every file in `Reference/translated/` names its `.asm` file and each routine its label; helpers say which assembly they factor out. A search of `Reference/` for other engines' names and code found nothing: the translations come from Raven's assembly alone (D-10) |
| 5 gate | Pass | T5.6 passes on all 12 checkpoints of the three reference demos |

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Clean | `Scripts/verify.sh` exits 0: engine package and app, Debug and Release, arm64 only, 0 compiler warnings |
| S2 | Clean | `swift format lint --strict --recursive Engine App AppTests` reports nothing |
| S3 | Clean | No `try!`, `as!`, `fatalError`, `preconditionFailure`, `@unchecked Sendable`, `nonisolated(unsafe)` or force unwrap in the 72 Swift files this phase added or changed |
| S4 | Clean | Draw modes are an enum (`AliasDrawMode`); draw and surface flags are option sets (`DrawFlags`, `SurfaceFlags`); a sprite's blend table and a missing picture are optionals; the alias rasterizer's packed fixed-point fields are named structs (`AliasSpanPackage`, `LeftEdgeSteps`) |
| S5 | Clean | Changed files cite Raven's files (`R_MAIN.C`, `R_ALIAS.C`, `R_EDGE.C`, `D_SCAN.C`, `D_SPRITE.C`, `D_PART.C`, `DRAW.C`, `SCREEN.C`, `CL_MAIN.C`) and the assembly they follow (`d_polysa*.asm`, `d_spr8t.asm`, `d_draw16t.asm`, `d_parta.asm`) |
| S6 | Clean after fixes | No changed file is over 300 lines (the largest is 266). Five functions were over 40 lines and were split: the alias left-edge scan, the overlay's draw, the sky spans, the inventory bar and the view projection's set-up |
| S7 | Clean | A missing picture, skin or tint table names its path; a fixture that does not match names the case and the first differing index |
| S8 | Clean | Tests cover success, limits (the 768 KB budget, a one-pixel sprite span, view sizes 30 and 110, a 2040 × 1530 screen) and the quirks kept on purpose. Ledger rows L-7, L-8 and L-9 are re-enabled and pass; no `.disabled` mark names Phase 5. The package and app hold 399 tests (388 at Phase 4), 55 of them parked for later phases |
| S9 | Clean | Every new or changed file starts with `SPDX-License-Identifier: GPL-2.0-or-later`. No retail bytes: the committed fixtures are synthetic (a generated room, a generated ball model, formula-built screens and tables); the checkpoint tests hold only SHA-256 digests. The C reference changes are patches (`60-translated-renderer.patch`, `65-frame-stages.patch`, `70-translated-particles.patch`) and harness files |

## Found and fixed by this audit

| Finding | Fix |
| --- | --- |
| The centre print used *Quake*'s layout | `FindTextBreaks` and `M_Print2`'s red glyphs, centred in the 320 × 200 menu area; the last differing checkpoint then matched |
| The fade was *Quake*'s checkerboard | *HeXen II*'s random rows through `mainTransTable` |
| The 3D view was drawn under intermission screens 1–12 | Skipped, as `SCR_UpdateScreen` does |
| `viewsize` stopped at the client | The host passes it on and bounds it to 30–110, as `SCR_CalcRefdef` does |
| The underwater warp rebuilt its tables every frame (A5.1) | `WarpLookup`, built once per view rectangle |
| Five functions over 40 lines (S6) | Split |
| The surface cache was *Quake*'s 600 KB | 768 KB |

## Notes

- **Not drawn by any checkpoint.** Translucent sprites and the underwater warp are never on screen in the
  three reference demos. Translucent sprites are checked against the translated assembly by T5.2; the warp
  follows `D_WarpScreen` and is checked by unit tests only.
- **The status bar is Phase 8's.** *HeXen II* draws it at every view size, so the frame capture skips
  `SB_Draw` and `hexentool render` leaves it out (D-24). The retail HUD-scale and video-mode suites check
  the centre print instead.
- **C behaviour not reproduced.** `Draw_FadeScreen` reads past its 2,048-entry table on screens wider than
  about 1,792 pixels; the port wraps. The `scr_topupdate` and `scr_needfull` partial updates are deferred to
  Phase 8.
