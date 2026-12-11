<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 2 audit: game data

Run on 9 December 2026 on Apple Silicon (arm64), macOS 27.2.1, Xcode 27.2, Swift 6.4.3,
swift-format 6.4.3. Retail data: `GameData/data1` (v1.11 `pak0`/`pak1`) and `GameData/Portals` (`pak3`),
all SHA-256 checked. Source release: `hexen2/H2MP/code`. The differences this phase acts on are in
`Docs/differences-phase2.md`.

## Tests

| Id | Result | Evidence |
| --- | --- | --- |
| T2.1 | Pass | `GameFileSystemTests`: a loose file overrides its folder's packs; `pak0` to `pak9` with gaps; the first duplicate in a pack wins; packed names match case-sensitively and loose names do not; an unregistered game skips loose files in sub-folders; `..`, absolute and empty paths are refused; the `portals` game folder searches before `data1` |
| T2.2 | Pass | `TableTests`: palette, colormap, both tint tables (`blend(_:over:)` indexes `[source << 8 + dest]`), the class colour translation per class (Crusader block 0, Necromancer block 1, the others block 2), the inverse palette, the console font sheet and the big-font kerning (C followed by P gets +3). Retail tables decode with their exact sizes |
| T2.3 | Pass | `SoundEffectTests` (4 tests): a cue-and-mark loop, 8-bit widening and the retail trailing `INFO` list, a loop past the data, and bad chunks: no `fmt `, no `data`, a `data` chunk longer than the file, a non-RIFF header and an empty file each throw `MalformedDataError` |
| T2.4 | Pass | `ModelTests`: MDL version 6 and a synthetic version 50 (`RAPO`) model with separate texture-coordinate indices, all 25 `ModelFlags` bits, bounds over every pose, sprite groups and sprite blending (`flags` is always empty, as `Mod_LoadSpriteModel` sets it) |
| T2.5 | Pass | `BSPMapTests` "A synthetic eight-hull room": the regenerated 80-byte-record `room.bsp` decodes, point contents and PVS match, every `ClipHull` resolves its root, and `ClipHull` carries `MODEL.C`'s six boxes |
| T2.6 | Pass | `BSPMapTests` malformed cases, now including WinQuake's 64-byte model records: each throws with file, section and byte offset |
| T2.7 | Pass | `GameFileSystemTests` "Retail packs are the v1.11 release" and "Retail packs list every entry" (`pak0` 696, `pak1` 523 with 520 distinct names, 1,207 unique); `BSPMapTests` "Retail levels decode with the expected sizes" (`demo1`: 4,802 faces, 1,473 leaves, 100 models, 670 entities; the player starts in open space in hulls 0 and 1) and "Clip children past 32,767 decode as wrapped nodes" (`demo2`, 42,747 clip nodes) |
| T2.8 | Pass | `RetailAssetTests` (suite "T2.8 Retail game data"): 42 BSP, 367 MDL, 50 SPR, 431 WAV, 297 LMP (288 pictures, 9 tables), 16 MIDI and the WAD decode through `GameAssets.decodeAsset(at:)` with no errors and no file left without a decoder; every WAD picture decodes; every file of the mission pack's `pak3.pak` decodes |
| T2.9 | Pass | `TextTableTests`: `PR_LoadStrings` splitting (first break kind wins, stray bytes shift the start, trailing text dropped), 1-based `StringTableIndex`, `puzzles.txt` case-insensitive lookup within its declared count, and retail `maplist.txt`: 10 maps on `progs2.dat`, `rider1a` among them, `demo1` on `progs.dat`. Retail `strings.txt` has 409 lines; the Portals `infolist.txt` has 65 |

## Phase items

| Id | Result | Evidence |
| --- | --- | --- |
| A2.1 | Clean | Every decoder reads through `BinaryReader`, whose offsets are relative to its own slice. The two direct subscripts in `HexenAssets` are safe: `PackFile` stores ranges taken from the slice's own `startIndex..<endIndex` and subscripts the same `Data`; `ClassColorTranslation` subscripts an `Array(data)` copy. Text tables convert to `[UInt8]` before splitting. Pack entries are slices of the pack's `Data` and are always read through `BinaryReader` |
| A2.2 | Clean | Every count read from a file passes `validatedCount(_:recordSize:)` against the remaining bytes before an array is built: skins, skin groups, texture coordinates, triangles, frames and frame groups (MDL v6 and v50), sprite frames and groups, intervals, BSP lumps (record size divides the lump), WAV loops, MIDI tracks (each chunk length checked before skipping). Fixed-size tables check their exact size first |
| A2.3 | Clean | `SendableAssetTests` "Decoded assets are Sendable values" now compiles a `Sendable` check for 35 types, including every new one: `ClipHull`, `ModelFlags`, `TintTable`, `InversePalette`, `ClassColorTranslation`, `ConsoleFont`, `BigFontKerning`, `StringTable`, `ObjectiveList`, `PuzzleNames`, `ProgramMapList`, `MusicSequence` and `DecodedAsset`. All are structs or enums of `let` properties |

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Clean | `Scripts/verify.sh` exits 0: engine package and app, Debug and Release, arm64 only, 0 compiler warnings |
| S2 | Clean after fixes | `swift format lint --strict --recursive Engine App AppTests` reports nothing |
| S3 | Clean | No `try!`, `as!`, `fatalError`, `preconditionFailure`, `@unchecked Sendable`, `nonisolated(unsafe)` or force unwrap in `HexenAssets` or the other changed source files. `RegisteredCheck.genuineFileContents` is a computed `static var`, not shared state |
| S4 | Clean | Sentinels became optionals (`PuzzleNames.displayName(of:)`, `ProgramMapList.program(forMap:)`, `ClipHull`-indexed `clipRoot(of:)`), bit masks became option sets (`ModelFlags`), integer codes became enums (`ClipHull`, `PlayerClass`, `AliasModel.Format`, `SpriteModel.Blend`, `ClipChild.wrappedNode`). The 128-word `pop[]` table is a named constant with its C source |
| S5 | Clean after fixes | The adapted files cite HeXen II's C files (`MODEL.C`, `BSPFILE.H`, `COMMON.C`, `WORLD.C`, `R_SURF.C`, `Pr_edict.c`, `Sbar.c`). `AliasModel.Effects` became `ModelFlags` with HeXen II's names. The app's game folder is `data1` (`GameFileSystem.baseGame`) and its launcher names HeXen II. `MissionPack.swift` still names Quake's `hipnotic` and `rogue`; Phase 10 replaces it with `portals` |
| S6 | Clean | No file in `HexenAssets` or its tests is over 300 lines and no function in them is over 40 (`AliasModel`'s reader split into `AliasModel+Reading.swift`; `Palette.swift` into `Palette`, `Colormap` and `IndexedImage`; `PackedScripts` out of `GameAssets`) |
| S7 | Clean | Every new decoder bounds-checks through `BinaryReader` and throws `MalformedDataError` with file, section and offset: T2.3, T2.4, T2.6 and the table tests feed truncated, oversized and wrong-signature input |
| S8 | Clean | Tests cover success, malformed input and boundaries (a tint table and the kerning table one byte short, the 65-line Portals objective list, clip children past 32,767). Ledger rows L-1, L-2 and L-3 are re-enabled against `RetailData` and pass; 31 `.disabled` marks remain (34 at Phase 1). `swift test list` lists 336 tests (315 at Phase 1) |
| S9 | Clean | Every new or changed file starts with `SPDX-License-Identifier: GPL-2.0-or-later`. No retail bytes: the `room.bsp` fixtures are synthetic, first made by a one-time script, `widen_bsp_models.py`, since removed; `RegisteredCheck`'s table is the 128 numbers printed in `COMMON.C` |

## Found and fixed by this audit

| Finding | Fix |
| --- | --- |
| The retail scan stopped at `demo2.bsp`: "invalid clip contents -32449". Five retail maps have more than 32,767 clip nodes, and `dclipnode_t`'s `short` children wrap | `ClipChild.wrappedNode(index)` keeps the index the compiler meant; the decoder rejects nothing the game loads. Recorded in `Docs/differences-phase2.md` for Phase 6 (see Notes) |
| `ProgramMapList` split a Swift `String` on `"\n"`, which never matches the `"\r\n"` grapheme, so CR LF files gave one line | It splits the bytes, as `fgets` does |
| Eight lines were not formatted as `swift format` wants (S2) | Formatted |
| `BSPMap.swift`, `BSPMap+Queries.swift` and `BSPMap+Validation.swift` still cited WinQuake's files (S5) | They cite `MODEL.C`, `WORLD.C`, `R_LIGHT.C` and `R_SURF.C` |

## Notes

- **Wrapped clip nodes.** `demo2` (42,747 clip nodes), `egypt2` (36,084) and the mission pack's `keep5`
  (33,772) and `tibet7` (37,125) store children past 32,767 in hulls 4 and 5 (hydra and golem) and in some
  brush models. v1.12's `WORLD.C` reads each as a contents number no rule names, so a trace through it is
  not solid and counts as in water. Read as unsigned, every one is a valid index. Phase 2 keeps both readings
  available; Phase 6 (chunk 6.2) picks one, and the hull-trace parity check on `demo2` must use the same.
- **No parity comparison this phase.** Phase 2 decodes files; nothing in it runs the C reference, so
  `Scripts/parity.sh` gains no step.
- **Renderers and the server still use the Quake readings** of two things the decoder now carries:
  texture coordinates per corner (Phase 5 chunk 5.6, Phase 7 chunk 7.4) and the six hull sizes (Phase 6
  chunk 6.2).
