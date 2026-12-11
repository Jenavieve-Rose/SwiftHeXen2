<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 10 audit: Mission pack and release

Run on 10 December 2026 on a Mac16,7 (M4 Pro, 48 GB) running macOS 27.2.1, with Xcode 27.2, Swift 6.4.3 and
swift-format 6.4.3.

Retail data: `GameData/data1` (v1.11 `pak0`/`pak1`, Raven's original `progs.dat` and `progs2.dat`) and
`GameData/Portals` (`pak3`, its original `progs.dat`), all SHA-256 checked.

The oracle is Raven's engine, built by `Reference/`. This phase adds one capture mode (`campaign`) and two
comparisons, `verify_mission_pack.py` and `verify_campaign.py`, which run last in `Scripts/parity.sh`. Every
Phase 8 difference assigned to this phase is now Done in `Docs/differences-phase8.md`.

## Tests

| Id | Result | Evidence |
| --- | --- | --- |
| T10.1 | Pass | `CampaignTests` "T10.1: each level's checkpoint matches C" runs 47 cases, and `CampaignRenderTests` draws all 47 in Metal and the software renderer, 94 draws in all. `Reference/verify_campaign.py` reports "Every campaign checkpoint matches C: 47 rows, 43 levels" (D-52, D-53). The full suite passes: 486 tests, none parked |
| T10.2 | Pass | `Reference/verify_mission_pack.py` reports "Every one of the mission pack's 17 levels spawned as the C engine spawns it (21 traces, 3256743 lines)". `keep1` runs in all five classes, and every other level in one |
| T10.3 | Pass | `MissionPackAssetTests`: all 245 files of `pak3.pak` decode (BSP, MDL, SPR, WAV, LMP, MIDI), including 100 version 50 (RAPO) models |
| T10.4 | Pass | `GameDataLibraryTests` "First launch without data asks for the HeXen II folder (T10.4)" and "A remembered folder that lost its data asks again (T10.4)". The launcher reads "Choose your HeXen II folder to play", names `data1`, `pak0.pak`/`pak1.pak` and `portals`, and keeps Play disabled until a usable folder is found |
| T10.5 | Pass | A fresh `git clone` of `main` with `GameData` beside it passed `Scripts/verify.sh` in 403 s, and its Release app started with and without data (`Docs/release/clean-clone.md`). The clone was taken before this phase's merge; the merged tree passed the same gate here (D-60) |

## Phase items

| Id | Result | Evidence |
| --- | --- | --- |
| 10.1 | Done | `campaign-checkpoints-v1.tsv` (versioned, written by C through `verify_campaign.py --pin`) and `ScriptedPlay+Campaign.swift`. It covers all 42 levels of `data1` as the Paladin, `demo1` in classes 1–4, and `demo1` and `keep1` as the Demoness, with no level excluded. The checkpoints exposed two bugs, both fixed: live play ignored `maplist.txt` (D-54), and reallocated edicts kept their old baseline and `ClearCount` (`ED_ClearEdict`). Edicts are also now allocated at `sv.time` |
| 10.2 | Done | `MissionPack.swift`: `portals` is mounted over `data1`. `MissionPackTests` (ledger L-28) checks the program (CRC 26905, matched in parity), strings and `infolist.txt` objectives |
| 10.3 | Done | The Demoness and version 50 models: `MissionPackPlayTests` (ledger L-30). An objective set on `keep1`. Messages 50–53: `MissionPackMessageTests`, five tests that follow `Cl_parse.c`. `keep1-demoness`: 329 ticks identical to C. The intro (`intro_playing`), the loading bars (`loading_stage`) and `commands`: `MissionPackIntroTests`, `LoadingScreenTests`, `CommandListTests` (D-55 to D-57) |
| 10.4 | Done | `Docs/performance.md`: p50, p95 and p99 for six demos in both renderers at five sizes. Every p99 is under 14 ms. The Time Profiler's top cost is Swift's exclusivity and bounds checks in the software edge scanner, measured and left in place (D-59). The timedemo found a colormap-row crash, now fixed (D-58). `parity.sh` was re-run after the fix |
| 10.5 | Done | `Scripts/release-audit.sh` passes all 57 checks; its output is in `Docs/release-audit.md`. The app is arm64 only and links only `/System/Library` and `/usr/lib`. `COPYING` and `NOTICE` ship in the app. No tracked or bundled file holds game data |
| 10.6 | Done | T10.5. `BUILDING.md` gives the short build path. The README's Building section now says that XcodeGen is needed for the tests and when the reference-demo tests run |
| A10.1 | Clean | `Docs/release/`: the Release build settings, the verify and xcresult summaries of the merged tree, the hardware, the clean-clone record, and links to the performance and audit records, each stamped with the source revision |
| A10.2 | Clean | Every row of Phases 0–10 is ticked in the design doc with evidence in its phase's audit. The ledger has no open row: L-28 to L-32 are closed at this gate |

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Clean | `Scripts/verify.sh` exits 0 on the merged tree: engine package and app, Debug and Release, arm64 only, 0 compiler warnings, 486 scheme tests passed. `Scripts/parity.sh` exits 0, with the two Phase 10 comparisons appended in phase order, and every earlier phase still matches C |
| S2 | Clean | `swift format lint --strict` reports nothing for `Engine/Sources`, `Engine/Tests`, `App` and `AppTests` |
| S3 | Clean | The 56 Swift files this phase added or changed contain no `!` force unwrap, `try!`, `as!`, `fatalError`, `preconditionFailure`, `@unchecked Sendable` or `nonisolated(unsafe)` |
| S4 | Clean | The loading steps are a typed `LoadingScreen` state. Checkpoint facts are a `CheckpointFacts` record, not columns of integers. The class is a `PlayerClass`, the program a `ProgramLibrary` lookup by name, and the launcher's prompt a `GameDataLibrary.Prompt` |
| S5 | Clean | Changed sources cite Raven's C: `Cl_parse.c`, `Cl_demo.c`, `Host_cmd.c`, `Screen.c`, `Sbar.c`, `KEYS.C`, `PR_EDICT.C`, `SV_MAIN.C`, `d_polysa.asm` |
| S6 | Clean | No changed file is over 300 lines and no new or changed function is over 40. `KeyboardState`'s routing was split out to stay short |
| S7 | Clean | A missing demo for `playdemo` leaves the intro off and the game running (`MissionPackIntroTests`). Unreadable checkpoint rows throw. An entity index past `MAX_EDICTS` in `svc_sound_update_pos` is refused as in `Cl_parse.c`. An alias light past the colormap no longer traps |
| S8 | Clean | Ledger rows L-28 to L-32 are re-enabled and pass. The package and app hold 486 tests (484 at Phase 8, before the network tests went with D-51), all passing and none parked. `SeededQuakeData`, which only parked seeded tests used, is removed now that none reads it |
| S9 | Clean | Every new Swift, C, Python and shell file starts with `SPDX-License-Identifier: GPL-2.0-or-later`. The new play script and pinned fixtures are data rows, like the existing `Reference/Fixtures/play` files. No retail bytes are committed: the checkpoint file and the play fixtures hold numbers that C wrote, and `release-audit.sh` checks the repository and the app |

## Found and fixed this phase

| Finding | Fix |
| --- | --- |
| Live play always ran `progs.dat`, so `eidolon`, `meso9`, `rider1a`, `rider2c` and `romeric6` ran the wrong program. On `eidolon`, `monster_eidolon` never spawned | `LocalGame.spawn` picks each level's program through `ProgramLibrary` and `maplist.txt` (D-54) |
| A reused edict kept its old network baseline and `ClearCount`, so it was sent without `U_CLEAR_ENT`. This shifted the client's random draws, and through them monster damage, on `demo3`, `egypt3` and `egypt6` | `EntityStore` counts clearings, and the server forgets the baseline of any edict whose count moved, as `ED_ClearEdict` does |
| Edicts were allocated and freed at the QuakeC `time` global rather than `sv.time`, which gave `demo3` one edict fewer than C | `VirtualMachine.serverTime`, set by the server frame and by `create` |
| At 1280 × 1024 an alias model's stepped light reached colormap row 64 and trapped | The darkest row is read (D-58). `AliasLightRowTests` pins it |
