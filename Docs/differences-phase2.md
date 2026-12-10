<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 2 differences: HeXen II against WinQuake

Chunk 2.1. Each file of `hexen2/H2MP/code` that Phase 2 owns was compared with WinQuake 1.09
(`Quake_Mac/Quake/WinQuake`) with `diff -w`, after dropping carriage returns. Changes that only swap
Quake's `Q_str*`/`Q_mem*` helpers for the C library's, rename hunk allocations (`loadname` →
`"texture"`, `"faces"` and so on), add licence headers, Visual SourceSafe logs or whitespace are not
listed: they do not change what is decoded.

**Ported** means Phase 2 changes the Swift code to match; **phase N** means the difference belongs to
code another phase adapts, and that phase's difference chunk picks it up; **not ported** says why.

## `BSPFILE.H`

| Difference | Port |
| --- | --- |
| `MAX_MAP_HULLS` is 8, not 4, so `dmodel_t.headnode` holds eight roots and the model record is 80 bytes, not 64 | Ported: `BSPMap.Submodel.clipHullRoots` holds the seven clip roots after the point hull (chunk 2.6). Every retail map stores valid clip-node indices in all seven |
| `MAX_MAP_PLANES` 32,767 and `MAX_MAP_LEAFS` 8,192 (id's 1.07 values) | None needed: the decoder takes its counts from the lumps and validates indices, not table sizes |
| Every other record (`dplane_t`, `dnode_t`, `texinfo_t`, `dface_t`, `dclipnode_t`, `dleaf_t`, contents codes, `BSPVERSION` 29) | Unchanged |
| `dclipnode_t.children` is `short`, and five retail maps have more than 32,767 clip nodes (`demo2` 42,747, `egypt2` 36,084; Portals `keep5` 33,772, `tibet7` 37,125; `keep3` has 32,195, just under). Their hull 4 and hull 5 trees, and some brush models', point past 32,767, so the child wraps to a number from -32,768 to -22,790. `SV_HullPointContents` and `SV_RecursiveHullCheck` (`WORLD.C`) read it as contents: not solid, so a trace through it counts as open water (`inwater`). Read as unsigned, every such child is a valid clip-node index | Decoded as `ClipChild.wrappedNode(index)`, keeping the index the map compiler meant, so the decoder rejects nothing the game loads (chunk 2.6). The Swift walkers follow the index for now. Phase 6 (chunk 6.2) decides between C's reading and the index, and the hull-trace parity check on `demo2` must use whichever it picks |

## `MODEL.C`, `MODEL.H`

| Difference | Port |
| --- | --- |
| Six hulls instead of three, all sharing the map's one clip-node lump (`Mod_LoadClipnodes`): 1 player `±16, -24…32`; 2 scorpion `±24, -20…20`; 3 crouch `±16, -12…16`; 4 hydra `±8, -8…8` (the mission-pack engine's size; v1.11 used `±40, -42…42` for the hydra, which the `#if 0` keeps); 5 golem `±48, -50…50`. Hulls 6 and 7 are never given a size | Ported: `ClipHull` names the six, with their boxes (chunk 2.7). The server picks among them in Phase 6 (chunk 6.2); until then `HullTree.swift`'s `MapHulls` builds hulls 1 and 2 with Quake's sizes (`±16` and `±32`) |
| `Mod_LoadSubmodels` copies all eight head nodes; `Mod_LoadBrushModel` points hulls 1–7 at them | Ported (chunk 2.6) |
| `Mod_LoadFaces`: a texture named `*black…` is drawn tiled and black (`SURF_DRAWBLACK`) and skips the turbulent flags | Phase 5 (chunk 5.9). The decoder keeps the name; `BSPMap.Texture.isBlack` names the rule |
| `Mod_LoadFaces`: with `r_transwater` set, `*rtex078…` and `*lowlight…` faces are translucent (`SURF_TRANSLUCENT`). The condition's parentheses make `*lowlight` translucent even with `r_transwater` 0 | Phase 5 (chunk 5.5). `BSPMap.Texture.isTranslucentWater` and `isAlwaysTranslucent` name the two tests so the renderer can apply C's precedence |
| `MAX_MOD_KNOWN` 512 (precache limit) | Phase 4 (512 model precaches, chunk 4.5) |
| `entity_file_size` records the entity lump's length for the loading plaque | Phase 8 (loading progress) |
| Alias models: a second format, `RAPO` version 50 (`Mod_LoadAliasModelNew`), with a separate count of texture coordinates (`num_st_verts`) and triangles of 16-bit vertex and texture-coordinate indices (`dnewtriangle_t`) | Ported: `AliasModel` reads both (chunk 2.8). For version 6, `stindex` copies `vertindex` |
| `Mod_LoadAliasModel` casts each version 6 vertex index to `short` | None needed: indices above 1,999 (`MAXALIASVERTS`) are rejected first |
| Alias model bounds are computed from every pose of every frame, transformed by the header's scale and origin (`R_AliasTransformVector2`), instead of WinQuake's fixed `±16` | Ported: `AliasModel.bounds` |
| `Mod_LoadAliasModelNew` rejects a model with no texture coordinates; the skin height limit is `MAX_SKIN_HEIGHT` 480 (`D_IFACE.H`) | Ported |
| `dnewtriangle_t` gives each corner its own texture-coordinate index | The decoder keeps `textureCoordinateIndices`. The renderers still index texture coordinates by vertex index until Phase 5 (chunk 5.6, `SoftwareRenderer+AliasVertices.swift`) and Phase 7 (chunk 7.4, `FramePlan+Models.swift`); for version 6 models the two are the same |
| `MODEL.H` defines 25 model flags, `EF_ROCKET` (bit 0) to `EF_MIP_MAP_FAR` (bit 24); WinQuake has eight | Ported: `ModelFlags`, an option set with all 25 (chunk 2.8). The trails they start are Phase 4; the draw modes (`EF_HOLEY`, `EF_TRANSPARENT`, `EF_SPECIAL_TRANS`, `EF_FACE_VIEW`) are Phase 5 |
| `Mod_LoadSpriteModel` sets `mod->flags = 0` | Recorded: a sprite never carries `EF_TRANSPARENT`, so `D_SPRITE.C`'s transparent branch (`D_SpriteDrawSpansT2`) is reached only by alias-model flags it never sees. Sprite translucency comes from the entity's `DRF_TRANSLUCENT` draw flag (Phase 5, chunk 5.8) |
| `Mod_PointInLeaf` names the model in its error | None needed: the Swift query cannot be called without nodes |
| Sprite models are freed from the cache on every map change (`Mod_ClearAll`) | Not ported: decoded models are values, never cached in place |

## `genmodel.h`, `SPRITEGN.H`

| Difference | Port |
| --- | --- |
| `newmdl_t` (version 50 header: WinQuake's `mdl_t` plus `num_st_verts`), `dnewtriangle_t`, `RAPOLYHEADER`, `ALIAS_NEWVERSION` 50, `DT_FACES_FRONT` | Ported (chunk 2.8) |
| `SPRITEGN.H` is identical to WinQuake's `spritegn.h` | None needed (chunk 2.9) |

## `WAD.C`, `WAD.H`

Identical to WinQuake. `gfx.wad` holds the status bar's pictures and `tinyfont`.

## `DRAW.C` (loading paths)

| Difference | Port |
| --- | --- |
| The console font is the loose picture `gfx/menu/conchars.lmp`, a raw 256 × 128 sheet of 512 characters in 32 columns, not the 128 × 128 `conchars` WAD lump | Ported: `ConsoleFont` decodes the sheet (chunk 2.5). Drawing is Phase 5 (chunk 5.10) |
| The small status-bar font is the WAD lump `tinyfont` | Ported: read as a WAD picture |
| The loading disc is eighteen pictures, `gfx/menu/skull0.lmp` to `skull17.lmp` (`MAX_DISC`); the back tile is `gfx/menu/backtile.lmp` | Ported: ordinary pictures; `MenuPictures` names them (chunk 2.5) |
| `MAX_CACHED_PICS` 256 | Not ported: the Swift picture cache is not a fixed table |
| `Menu.c` reads `gfx/menu/fontsize.lmp`, a 27 × 27 table of the big menu font's kerning (`BigCharWidth`) | Ported: `BigFontKerning` (chunk 2.5). Drawing is Phase 8 |

## `COMMON.C` (search path and registered check)

| Difference | Port |
| --- | --- |
| The base game folder is `data1` (`GAMENAME`), not `id1` | Ported (chunk 2.2) |
| `COM_AddGameDirectory` adds the packs first and the folder last, so the folder is searched **before** its packs: a loose file overrides a packed one. WinQuake searches packs first | Ported (chunk 2.2): the retail `data1` relies on it for its loose `progs.dat`, `progs2.dat`, `strings.txt` and `hexen.rc` |
| Packs `pak0.pak` to `pak9.pak` are each tried; a missing number is skipped, not the end of the list | Ported (chunk 2.2). `pak2.pak` sets the `oem` variable: Phase 8, with the other start-up variables |
| `COM_InitFilesystem` always adds `portals` after `data1` | Phase 10 (chunk 10.2): the mission pack is mounted when the player chooses it |
| `COM_LoadPackFile` CRCs each pack's directory and compares counts (`PAK0_COUNT`, `PAK2_COUNT`) to set `com_modified` | Not ported: `com_modified` only matters to `COM_CheckRegistered` when `gfx/pop.lmp` is missing, and its refusal is for modified demo data |
| `COM_CheckRegistered` compares `gfx/pop.lmp` with the same 128-word table as WinQuake; without the file the game is the demo, and an unregistered game never reads a loose file in a sub-folder (`COM_FindFile`) | Ported: `RegisteredCheck` (chunk 2.3) and `GameFileSystem.isRegistered`. The `ACTIVISION` build's `DecryptFile` is not in the released configuration |
| `LegitCopy` (from Phase 1's `CMD.C` record) | Closed: neither CD-check build (`SECURE`, `ACTIVISION`) is the released one, so `LegitCopy` is always true |

## Tables the renderer, menus and status bar load (`R_MAIN.C`, `R_PART.C`, `Cl_parse.c`)

| Difference | Port |
| --- | --- |
| `gfx/tinttab.lmp` (`transTable`, particles and models) and `gfx/tinttab2.lmp` (`mainTransTable`, translucent spans and sprites), 65,536 bytes each | Ported: `TintTable` (chunk 2.4). Missing tables leave the C buffers uninitialised; the Swift loader throws instead |
| `gfx/player.lmp`: the class colour translation. Rows of 256 bytes; class *n* starts at row `1 + color_offsets[n-1] / 256`, with a top mask, a bottom mask and ten colour rows | Ported: `ClassColorTranslation` (chunk 2.4) |
| `gfx/invpal.lmp`: the GL renderer's 64 × 64 × 64 inverse palette | Ported as `InversePalette` so the retail scan can decode it; nothing in the software path reads it |

## Text tables (`Pr_edict.c`, `Sbar.c`, `Screen.c`)

| Difference | Port |
| --- | --- |
| `strings.txt` (`PR_LoadStrings`) and `infolist.txt` (`PR_LoadInfoStrings`) are split at the first line-break character seen (13 for CR LF files); each later one ends a line, the other kind is skipped, and text after the last break is not a line | Ported: `StringTable` and `ObjectiveList` (chunk 2.10) |
| `puzzles.txt` (`FindName` in `Sbar.c`): a count, then `name Display Name` lines; lookup ignores case and stops at the count | Ported: `PuzzleNames` |
| `maplist.txt`: a count, then `map program` lines. The v1.12 `PR_LoadProgs` has the code that read it commented out (*"don't need this anymore - JFM"*), so the source release always loads `progs.dat`; v1.11 read it | Ported as `ProgramMapList` (chunk 2.10). Phase 3 (chunk 3.6) selects the program with it, as the retail data needs; the `v111` C reference must do the same |
