<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Seed record

SwiftHeXen2 was seeded from SwiftQuake on 9 December 2026 (design doc decision D-1, chunks 0.1 and 0.2).

## The pin

| | |
| --- | --- |
| Repository | https://github.com/Jenavieve-Rose/SwiftQuake |
| Commit | `3767938509da7b205c45d9bf606d756b825d1c8e` (all eleven SwiftQuake phases closed) |
| Copied | `Engine/`, `App/`, `AppTests/`, `Scripts/`, `.swift-format`, `.gitignore`, `COPYING`, `project.yml`: 394 files |
| Not copied | `Reference/` (Quake's C reference harness), `Docs/`, `README.md`, `NOTICE` |

The copy was taken with `git archive`, so it holds exactly the tracked files of that commit.

## The rename pass

One scripted pass over file contents and file names, applied in this order:

| From | To |
| --- | --- |
| `SwiftQuakeEngine` | `SwiftHeXen2Engine` |
| `SWIFTQUAKE` | `SWIFTHEXEN2` |
| `SwiftQuake` | `SwiftHeXen2` |
| `swiftquake` | `swifthexen2` |
| `quaketool` | `hexentool` |
| `Quake` followed by a capital letter (except `QuakeEd`) | `Hexen` |
| `quake` followed by a capital letter | `hexen` |

It changed 305 files. The modules became `HexenFoundation`, `HexenAssets`, `HexenCommands`, `HexenVM`, `HexenHost`, `HexenClient`, `HexenServer`, `HexenNetworking`, `HexenSoftwareRenderer`, `HexenMetalRenderer`, `hexentool` and `HexenTestSupport`.

The word "Quake" was left alone where it names the original: citations of C files (`WinQuake`, `NetQuake`), `quake.rc`, display strings, and comments that describe Quake's behaviour. Each phase's difference chunk replaces those as it adapts the code they sit in.

## Changes after the rename

| Change | Why |
| --- | --- |
| `HexenTestSupport/RetailData.swift` rewritten for HeXen II: `SWIFTHEXEN2_DATA`, the `data1` folder, the v1.11 pack digests, the string-table lookup | Chunk 0.5 |
| The old locator kept as `SeededQuakeData` (`SWIFTHEXEN2_SEED_QUAKE_DATA`, `Game Files/id1`) | Parked tests compile unchanged until their phase adapts them |
| 72 seeded test functions in 32 files marked `.disabled("Needs Phase N: …")` | Chunk 0.6; listed in the design doc's deferred-test ledger |
| `.missionPackData` tag added | Design doc D-2 |
| `Scripts/parity.sh` rewritten for the new `Reference/` folder, which is HeXen II's own harness and shares no file with SwiftQuake's | Chunk 0.7 |
| `project.yml`: version 0.1 (build 1), copyright string, design doc references | The app is a new product |
| `.gitignore`: HeXen II data names instead of Quake's | Audit S9 |
| `swift format` run on 36 files | The rename changed import order and line lengths |
| File headers moved back to line 1 in 12 files | The import sort had lifted renamed imports above the SPDX line; found by the Phase 0 audit (S9) |

## Synced from SwiftQuake later

| SwiftQuake | What came over | Not taken |
| --- | --- | --- |
| `main` at `eaab9c4` (10 December 2026): `e081a58` whole-multiple window sizing, `1a05682` spatial sound, `9a521df` README, `eaab9c4` version | The four commits' changes to `App/`, `AppTests/` and `Engine/` since the pin (20 files), through the rename pass above. SwiftQuake's console-variable list became `ConsoleVariable.spatialSound` in `ConsoleVariable+MacDrivers.swift`, where SwiftHeXen2 now registers the Mac variables; the app files were added to the Xcode project with XcodeGen | The version number (SwiftHeXen2 keeps its own); the README text, rewritten in SwiftHeXen2's own README |

## Still Quake

Everything not listed above is SwiftQuake's code under new names. In particular the app's launcher still looks for an `id1` folder, its window title and launcher text still say *Quake* (chunk 8.9 replaces them), the app icon is SwiftQuake's, and every engine module implements Quake's formats, protocol 15 and Quake's rules. Nothing plays HeXen II until the phases adapt it.

## Checking the seed

Every one of the pin's 394 files is in this tree under its renamed path. The files added since are `Docs/DesignDoc.html`, `Docs/SEED.md`, `Docs/audit-phase0.md`, `Docs/images/` (the README's charts and their generator), `NOTICE`, `README.md`, `CLAUDE.md`, `SeededQuakeData.swift`, the generated `SwiftHeXen2.xcodeproj`, and `Reference/`, HeXen II's own C reference harness.

The pinned SwiftQuake package lists 295 tests. After the rename, SwiftHeXen2's package lists the same 295 (under their new module and type names) plus 8 new test-support tests (retail data, mission pack and string-table discovery): 303.

The seed also carries 25 functions longer than the 40-line guide (the longest is `ServerFields.init`, 67 lines). They were in SwiftQuake at the pin. The phase that adapts each file brings it under the guide; see `Docs/audit-phase0.md`, S6.
