<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 7 audit: Metal renderer

Run on 10 December 2026 on Apple Silicon (arm64), macOS 27.2.1, Xcode 27.2, Swift 6.4.3,
swift-format 6.4.3. Retail data: `GameData/data1` (v1.11 `pak0`/`pak1`) and `GameData/Portals` (`pak3`),
all SHA-256 checked. The oracle is the Swift software renderer, which Phase 5 proved against Raven's engine
index for index. The differences this phase acts on are in `Docs/differences-phase7.md`.

## Tests

| Id | Result | Evidence |
| --- | --- | --- |
| T7.1 | Pass | `CalibrationRoomTests` (ledger L-15, re-enabled): the calibration room's silhouettes and every object ID match the ray cast |
| T7.2 | Pass | `CalibrationRoomTests` "T7.2": depth samples within 0.00001 of the expected depth |
| T7.3 | Pass | `PresentationTests` (ledger L-19): all 256 palette entries read back from the drawable; the new "T7.3: tint tables" test reads all 131,072 entries of `tinttab.lmp` and `tinttab2.lmp` back through the GPU's own blend lookup (`tintProbe`) |
| T7.4 | Pass | `SceneParityTests` "T7.4" (ledger L-20): at the 11 checkpoint frames of the three reference demos (frames 32, 128 and 256, and crusader-village1's translucent frames 230 and 1000), every pixel the 2D layer draws below the view equals the software screen; each frame's bar draws more than 500 pixels. The rest of the strip is HeXen II's own status bar, which is Phase 8's (D-24) |
| T7.5 | Pass | `SceneParityTests` "T7.5": at the same 11 frames, every 5 × 5 flat region of the software image (1,671 probes over the three demos) is identical in Metal; 94% to 99% of each view, and 94% to 99.6% of the world faces, are the same index. No hole: one isolated pixel at crusader-village1 frame 128 is a T-junction crack (`Docs/differences-phase7.md`). Water frames 230 and 1000 are translucent through `tinttab2.lmp` |
| T7.6 | Pass | `LiveSwitchTests` (ledger L-18): `demo1` runs live as the Paladin; the test switches renderers, pauses, resumes and records a few frames of each backend into `SwiftHeXen2-T7.6.gputrace` (`MTL_CAPTURE_ENABLED=1`, set by `Scripts/verify.sh`) |

## Phase items

| Id | Result | Evidence |
| --- | --- | --- |
| A7.1 | Clean | `PresentationTests` "A7.1" (ledger L-19): a GPU kernel writes the size, alignment and field offsets of every record in `ShaderLayout.records` as the Metal compiler laid it out, and each equals Swift's `MemoryLayout`, the new `DrawUniforms.identity`, `ModelUniforms.skin` and `LightRecord` fields included |
| A7.2 | Clean | `FrameLifetimeTests` "A7.2" (ledger L-17): drawing `crusader-village1` after `paladin-demo1` frees the first map's level resources and vertex buffer (weak references go nil), and releasing the level leaves 0 bytes held |
| A7.3 | Clean | `FrameLifetimeTests` "A7.3": drawing never waits on the GPU; a frame with no free slot is dropped and counted. The new tint-table textures and colormap buffers are made once per map and per colormap key, never per frame |
| 7 gate | Pass | T7.6 |

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Clean | `Scripts/verify.sh` exits 0: engine package and app, Debug and Release, arm64 only, 0 compiler warnings. `Scripts/parity.sh` exits 0: every earlier phase still matches C |
| S2 | Clean | `swift format lint --strict --recursive Engine App AppTests` reports nothing |
| S3 | Clean | No `!` force unwrap, `try!`, `as!`, `fatalError`, `preconditionFailure`, `@unchecked Sendable` or `nonisolated(unsafe)` in the 36 Swift files this phase added or changed |
| S4 | Clean | Model draw modes are `ModelDrawRule`, made from the software renderer's `AliasDrawMode`; per-draw switches are the option set `BrushDrawOptions`; face kinds are `FaceKind` (black is its own case); colormaps are keyed by `AliasColormapKey`, not by integers |
| S5 | Clean | Every changed source file cites Raven's C or assembly (`r_main.c`, `r_alias.c`, `r_surf.c`, `r_light.c`, `d_parta.asm`, `d_polysa*.asm`, `d_draw16t.asm`, `d_scana.asm` and the rest). The remaining "Quake" words name the coordinate convention HeXen II kept, WinQuake or GLQuake |
| S6 | Clean after fixes | No changed file is over 300 lines: `MetalRenderer+Encoding.swift` reached 308 and the scene's draw calls moved to `MetalRenderer+SceneDraws.swift`. No new or changed function is over 40 lines |
| S7 | Clean | This phase adds no decoder. A missing tint table falls back to an identity table only for the seeded Quake data some older tests use; retail data always has both (T2.2) |
| S8 | Clean | Tests cover the drawn image against software at 11 frames, the calibration room, read-back of every palette and tint entry, resizing, frame drops and the live switch. Ledger rows L-15 to L-20 are re-enabled and pass. The package and app hold 421 tests (419 at Phase 6), 30 of them parked for later phases. The modern HUD style's case moved to its own test, deferred to Phase 8 (L-33): its see-through strips are Quake's |
| S9 | Clean | Every new or changed file starts with `SPDX-License-Identifier: GPL-2.0-or-later`. No retail bytes are committed: the Metal tests read the packs at run time |

## Found and fixed by this audit

| Finding | Fix |
| --- | --- |
| The Metal 2D layer's `blendTable` was empty, so a menu fade would have indexed an empty table | Set from the tint tables when the renderer starts |
| Alias models matched software in about 45% of their pixels, the weapon in 55% | The vertex shader snaps each vertex to the centre of the pixel WinQuake truncates it to: 85% to 95%, and the weapon 96% |
| Outside the view, compose wrote the clear index (2) where software leaves index 0 | Compose returns index 0 there when the 2D layer drew nothing |
| T7.5's 3 × 3 flat probes flipped on a dithered dark texture (indices 0 and 2) when a texel landed a pixel over | 5 × 5 probes, which must all match |
| `MetalRenderer+Encoding.swift` over 300 lines (S6) | Split |
| A temporary screen-dump test used while debugging | Deleted |
| Played in the app, the game window would not take focus: `GPUCommands.commit` kept each frame's drawable alive until its frame slot came round again, so the app held all three of the layer's drawables and `nextDrawable` slept on the main thread for most of every frame, with no time left for events | The drawable is no longer held after it is presented: the main thread now spends about 10% of its time in the frame instead of 90%, and `nextDrawable` returns at once |

## Notes

- **Left for Phase 8.** HeXen II's status bar, menus and the menu fade over the 3D view; the modern HUD style's test (L-33).
- **Kept on purpose.** GPU sampling at pixel centres, T-junction cracks, and no stale absolute light from the surface cache (`Docs/differences-phase7.md`).
- **Parity script.** The C engine has no GPU path, so `Scripts/parity.sh` adds no Phase 7 comparison and says so; the Metal tests compare against the software renderer it proves.
