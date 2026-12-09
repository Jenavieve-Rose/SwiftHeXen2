<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 0 audit: foundation and seed

Run on 9 December 2026 on Apple Silicon (arm64), macOS 27.2.1, Xcode 27.2, Swift 6.4.3,
swift-format 6.4.3, XcodeGen 2.49.0. Retail data: `GameData/data1` (v1.11 `pak0`/`pak1`) and
`GameData/Portals` (`pak3`), all SHA-256 checked. Source release: `hexen2/H2MP/code`.

## Tests

| Id | Result | Evidence |
| --- | --- | --- |
| T0.1 | Pass | `Scripts/verify.sh` builds the engine package (debug and release) and the app (Debug and Release) for arm64 with warnings as errors |
| T0.2 | Pass | `RetailDataTests`, 13 tests in three suites: the retail data is found in `GameData/data1` and in plain `data1`; the three pack digests match; a wrong-content pack is rejected; `SWIFTHEXEN2_DATA` overrides the search; the mission pack and the string table are found, with the source-release fallback |
| T0.3 | Pass | The pinned SwiftQuake package lists 295 tests; `swift test list` here lists the same 295 under their new names plus 8 new ones, 303. Through the Xcode scheme, with the 12 app tests: 315 test functions, 243 passed, 72 skipped, 0 failed. The 72 skipped are exactly the parked tests |
| T0.4 | Pass | `Reference/verify_progdefs.py`: the source `progdefs.h` hashes to 26905 and claims 26905; the header regenerated from `progs.dat` and from `progs2.dat` hashes to 38488, the CRC both programs store; the header regenerated from the mission pack's `progs.dat` equals the source header byte for byte |
| T0.5 | Pass | Every file a commit would hold (`git ls-files --others --exclude-standard`) was copied into an empty folder with only the source release and the game data beside it. There `Scripts/verify.sh` exited 0 (315 tests: 243 passed, 72 skipped, 0 failed) and `Scripts/parity.sh` exited 0. Run again after this audit's fixes, with the same result |

## Phase items

| Id | Result | Evidence |
| --- | --- | --- |
| A0.1 | Clean | All 23 package targets use `strictSwiftSettings` (four upcoming features, warnings as errors) with `swiftLanguageModes: [.v6]`. `xcodebuild -showBuildSettings` for `SwiftHeXen2` and `SwiftHeXen2Tests`: `SWIFT_VERSION = 6.0`, `SWIFT_STRICT_CONCURRENCY = complete`, `SWIFT_TREAT_WARNINGS_AS_ERRORS = YES`, the four `SWIFT_UPCOMING_FEATURE_*` = YES, `ARCHS = arm64`, `MACOSX_DEPLOYMENT_TARGET = 26.0` |
| A0.2 | Clean | 34 `.disabled("Needs Phase N: …")` marks in 32 test files park 72 test functions. Each of the 32 files has a row in the design doc's ledger (L-1 to L-32), and no ledger row names a file that is not parked. No test was deleted: all 295 pinned package tests and all 12 pinned app tests are still listed |
| A0.3 | Clean | `Reference/build.py` reads C files only from `hexen2/H2MP/code` and from `Reference/` (`reference.h`, `shim/`, `platform/`, `patches/`, `capture.c`). In the clean copy, with nothing else present, it built both variants and reproduced the five pinned captures. `otool -L` on both binaries shows only `libSystem` |
| A0.4 | Clean | No file, module, product, tool, bundle identifier or environment variable of the port carries a *Quake* name. The two deliberate exceptions name Quake's data on purpose: the test-support type `SeededQuakeData` and its variable `SWIFTHEXEN2_SEED_QUAKE_DATA`, which the parked tests use until their phase adapts them. See the note on what the row does not cover |

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Clean | `Scripts/verify.sh` log: Debug and Release, arm64 only, 0 compiler warnings |
| S2 | Clean | `swift format lint --strict --recursive Engine App AppTests` reports nothing |
| S3 | Clean | No `try!`, `as!`, `fatalError`, `preconditionFailure`, `@unchecked Sendable` or force unwrap in `Engine/Sources` or `App` (search of 274 files, plus the lint rules) |
| S4 | Clean | Review of the Phase 0 Swift code (`RetailData`, `Tags`): optionals rather than sentinels, `StringTableSource` is an enum with payloads, the digests are named constants, no globals |
| S5 | Clean | Review: `RetailData.locateDirectory(environment:searchingUpwardFrom:)`, `locateMissionPack(besideDataDirectory:)`, `hasExpectedDigest(_:in:)` read as sentences. Adapted code holds no *Quake*-only name (A0.4) |
| S6 | Clean for Phase 0's code | No Swift file is over 300 lines (the largest is `MetalRenderer+Encoding.swift`, 280). The Phase 0 code's longest function is 11 lines. See the note on inherited long functions |
| S7 | Clean | Phase 0 adds no decoder. The seeded malformed-input tests still pass: BSP corrupt lumps (6 cases), pack entry past the end, sound loop past the data, empty BSP, program header, statement and other faults |
| S8 | Clean | The new suites cover the success path, bad input and boundaries (wrong digest, empty folder, unset and bad environment value, missing string table). The deferred-test ledger is current (A0.2) |
| S9 | Clean after fixes | Every `.swift`, `.py`, `.sh`, `.c`, `.h`, `.yml`, `.patch` and `.md` file carries `SPDX-License-Identifier: GPL-2.0-or-later` (JSON cannot hold comments). No retail bytes: the tracked data files are the seed's synthetic fixtures (`room.bsp`, `room.idx`/`.pal`, `ramp.idx`/`.pal`, `changelevel.dem`), text traces, and five `first-frame` captures that hold only counts |

## Found and fixed by this audit

| Finding | Fix |
| --- | --- |
| In 12 Swift files the import sort that followed the rename had lifted imports above the file header, so the SPDX line was no longer first (S9) | The header comment is back on line 1 in all 12; lint is clean |
| `Docs/SEED.md`, `README.md` and `Reference/README.md` had no SPDX line (S9) | Added |
| `Docs/SEED.md` and the ledger text said the package had 4 new tests; it has 8 (T0.3) | Corrected to 8 new, 303 listed |
| The design doc said `pak1` has 520 entries; it has 523, three names appearing twice | Corrected in section 3.3 and T2.7 |

## Notes

- **What A0.4 does not cover.** The row checks the port's own names, which chunk 0.2 renamed. The seeded
  code still *behaves* like Quake and says so in places that players see: the window title is "Quake" and
  the launcher asks for a "Quake folder" with `id1`. Changing those words before the launcher can open
  `data1` would make them untrue. Chunk 8.9 replaces the launcher; `Docs/SEED.md` lists them under
  "Still Quake". Inside the engine, `netQuakeCRC`, the `QUAKE` network game name and `quake.rc` are
  Quake's behaviour, not names: Phases 3, 9 and 1 replace them.
- **Inherited long functions (S6).** The seed carries 25 functions in `Engine/Sources` and `App` that are
  longer than the 40-line guide; the longest is `ServerFields.init` at 67 lines. They were in SwiftQuake
  at the pin. Phase 0 changes no function body, so they are recorded here, not fixed: the phase that
  adapts each file brings it under the guide, and that phase's S6 row checks it.
- **Licence wording.** Raven's release ships the GPL version 2 text (`gnu.txt`) and no per-file notice
  naming a version. `NOTICE` says so and distributes this port under version 2 or later.
- **The assembly-only renderer.** Phase 0's reference stops with a named error if any of 28 renderer
  routines is called, because the source release holds them only as x86 assembly. Nothing reaches them
  before the first server frame. Design doc D-10, R10 and R11, and chunks 5.2 to 5.4, cover it.
- **Skips.** `verify.sh` prints 87 skip lines for the package: the 72 parked functions, plus a line for
  each parked suite.
