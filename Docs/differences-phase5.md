<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 5 differences: HeXen II against WinQuake

Chunk 5.1. The software renderer of `hexen2/H2MP/code` was compared with WinQuake 1.09
(`Quake_Mac/Quake/WinQuake`) with `diff -w`, after dropping carriage returns and id's licence header:
every `r_*.c` and `d_*.c`, `draw.c` (the 2D layer), the 3D-view and fade parts of `screen.c`, and the
palette and colormap globals of `vid_win.c`. Where HeXen II's routine exists only as Raven's x86
assembly, the assembly and its scalar translation in `Reference/translated/` were read instead. Changes
that only swap string helpers (`Q_memcpy` to `memcpy`), add Visual SourceSafe headers and logs, or
change whitespace are not listed.

Raven's project defines `QUAKE2RJ` and `RJNET` in every configuration, so the `#ifdef QUAKE2RJ` branches
below are the ones the game ran.

The **Port** column says what the Swift renderer must do. **Keep** means the Quake behaviour the Swift
code has today is already right. **Translation** names the scalar C in `Reference/translated/` that the
Swift code follows; the shipped game ran Raven's assembly, not the C that sits beside it in the source
release. The status bar, inventory, menus, intermission and finale screens and plaques are Phase 8.

## Files with no renderer change

| Difference | Port |
| --- | --- |
| `d_fill.c`, `d_init.c`, `d_part.c`, `d_sky.c`, `d_vars.c`, `d_zpoint.c`, `r_bsp.c`, `r_efrag.c` and `r_vars.c` differ from WinQuake only in the licence header. `d_part.c` is still WinQuake's C, but the game drew particles with `d_parta.asm`, which is not the same (see Particles) | Keep |
| `d_modech.c` `D_ViewChanged` only adds `Sys_MakeCodeWriteable` calls for the assembly copies; `r_sprite.c` only renames `Q_memcpy` | Keep |

## Translucency tables

| Difference | Port |
| --- | --- |
| `r_main.c` `R_Init`: `mainTransTable` is a 65,536-byte block read from `gfx/tinttab2.lmp` with `COM_FOpenFile` and `fread`. A missing file leaves the block uninitialised, with no error. Indexed `mainTransTable[source * 256 + destination]`: the row is the colour being drawn, the column the pixel already on screen | Load once at renderer start as a 256 × 256 table and refuse to start without it (retail `pak0` has it, 65,536 bytes). One accessor, `blend(source:destination:)`, used by every user below |
| `r_part.c` `R_InitParticles`: `transTable` is loaded the same way from `gfx/tinttab.lmp`. Indexed `transTable[row * 256 + destination]` | Same, as a second table |
| Users of `mainTransTable`: translucent world spans (`D_DrawSpans16T`), translucent water (`D_DrawTurbulent8TSpan`, `D_DrawTurbulent8TQuickSpan`), alias models drawn `DRF_TRANSLUCENT` and `EF_TRANSPARENT`, sprites drawn `DRF_TRANSLUCENT` and `EF_TRANSPARENT`, and `draw.c` `Draw_FadeScreen`. The source row is always the lit or raw texel | As listed; each section below gives the row each one uses |
| Users of `transTable`: translucent particles (`d_parta.asm` `D_DrawParticle`, row `colour & 255`), `EF_SPECIAL_TRANS` alias models (`d_polysa5.asm`, row the unlit texel), and the colour shade of an alias model (`r_alias.c` `R_AliasDrawModel`, row `colorshade`) | As listed |
| `r_main.c` `R_Init`: `playerTranslation` is `gfx/player.lmp` (10,752 bytes), loaded with `COM_LoadHunkFile`; a missing file is a `Sys_Error`. Its readers are `cl_parse.c` `CL_NewTranslation` (Phase 4), `menu.c` and `sbar.c` (Phase 8): per class, `playerTranslation + 256 + color_offsets[class - 1]` gives a mask row for the top colour, a mask row for the bottom colour, then one source row per colour; a mask byte of 255 leaves the entry alone | The renderer itself reads only the finished per-player colormap. Load the file where the client and Phase 8 can both reach it |
| `vid_win.c` adds `globalcolormap[VID_GRADES * 256]`, `lastglobalcolor` and `lastsourcecolormap`, used only by the colour shade in `R_AliasDrawModel`. `vid.colormap` is still `gfx/colormap.lmp` (64 light rows of 256), `vid.fullbright` still comes from its trailing integer, and colormap entries of palette index 0 are still remapped to the nearest other colour, as in WinQuake. `VID_Shutdown` frees the two tables | Keep the colormap handling. Add the shade cache described under Alias models |

## `r_main.c`: frame order and entity lists

| Difference | Port |
| --- | --- |
| `R_RenderView_` order: `R_SetupFrame`, `R_MarkLeaves`, `R_EdgeDrawing (false)` (world and brush entities), `R_DrawEntitiesOnList` (opaque models and sprites, then translucent ones), then `R_EdgeDrawing (true)` when `TransCount && AllowTranslucency`, then `R_DrawViewModel`, `R_DrawParticles`, `D_WarpScreen` when `r_dowarp`, `V_SetContentsColor`, `R_TimeGraph` | Reorder the frame to match. The translucent world pass comes after every model and sprite, translucent ones included, and before the view model and particles |
| `R_DrawEntitiesOnList` walks `cl_visedicts` twice. The first pass draws sprites without `EF_TRANSPARENT` or `DRF_TRANSLUCENT`, and alias models with none of `EF_TRANSPARENT`, `EF_HOLEY`, `EF_SPECIAL_TRANS` and `DRF_TRANSLUCENT`. The second pass draws the rest, in list order. Holey models go in the second pass although they are opaque | Two passes with exactly these tests, so that blends read a screen with every opaque model already on it |
| Both passes skip the view entity only when `chase_active` is 0; WinQuake always skips it | Draw the player's own model in chase view |
| `R_PrepareAlias` (Quake's alias case, moved into a function): the light point is the origin raised by `(model mins.z + maxs.z) / 2`. A dynamic light with negative radius adds `Length(dist) + radius` when that is negative. The ambient light is clamped to 0 and up, after the 128 cap, before the shade cap of 192 | Port the three changes |
| `R_DrawViewModel`: health is read from `cl.v.health`; nothing is drawn in chase view; the `cl.items & IT_INVISIBILITY` test (bit 19) is still there; negative lights subtract as above and the ambient light is clamped at 0. The light point stays at the weapon's origin. With `QUAKE2RJ` it stores `cl.light_level = r_viewlighting.ambientlight` before drawing, and `cl_input.c` sends that byte with every move | Port. The renderer must hand the view model's ambient light, before `R_AliasDrawModel` replaces it for light styles, to the client's move command |
| `R_DrawBEntitiesOnList` bounds a brush entity with `RotatedBBox` (the eight corners turned by the entity's angles) instead of origin plus mins and maxs | Port `RotatedBBox`; it returns the box unchanged when all three angles are 0 |
| `R_NewMap` allocates `SaveSurfaces` (`r_cnumsurfs` surfaces) and `SaveEdges` (`r_numallocatededges` edges) on the hunk for the translucent pass | Allocate the two copies with the edge and surface pools |
| `R_ViewChanged` takes `horizontalFieldOfView` from `scr_fov.value`; `r_refdef` has no `fov_x` or `fov_y` | Keep the value; only its source changes |
| Cvars: `r_clearcolor` defaults to 0 (Quake 2); new `r_aliasmip` 80, `r_wholeframe` 1 (archived), `r_transwater` 1 (archived) | Register them with these defaults |

## The world: the second, translucent edge pass

| Difference | Port |
| --- | --- |
| `r_main.c` `R_EdgeDrawing (Translucent)`. With `false` it runs as Quake, and after `R_DrawBEntitiesOnList`, before the scan, copies `edge_p - r_edges` edges and `surface_p - surfaces` surfaces into `SaveEdges` and `SaveSurfaces`. If either byte count exceeds its copy, `AllowTranslucency` is false and that frame draws no translucent world surface (the warning is commented out). With `true` it copies both back and goes straight to `R_ScanEdges (true)`: no `R_BeginEdgeFrame`, `R_RenderWorld`, `D_TurnZOn` or brush entities | Keep a copy of the edge and surface arrays as they stand before the first scan, including the overflow rule, and restore it for the second scan |
| `r_edge.c` `R_ScanEdges (Translucent)`: returns at once in the second pass when `r_draworder` is set. The first pass zeroes `TransCount`, and after generating each line's spans stores `TransList[iv] = FoundTrans` and adds it to `TransCount`. The second pass calls `pdrawTfunc` (`R_GenerateTSpans`) only on lines with `TransList[iv]` set. Both pass `Translucent` to `D_DrawSurfaces`, at a span-list flush and at the end | Port the per-line flag list and count |
| `r_edge.c` `R_LeadingEdge`, first pass: a surface with `SURF_TRANSLUCENT` never enters the surface stack; the edge sets `FoundTrans` and returns. `R_TrailingEdge` then finds its `spanstate` at -1 and resets it to 0 (the new `else`). `R_TrailingEdge`, `R_LeadingEdge` and `R_CleanupSpan` emit no span for a translucent surface. So whatever is behind water is drawn opaque in the first pass | Port. The first pass sorts and draws as if translucent surfaces were not there |
| `r_edge.c` `R_GenerateSpans` (C): after `R_CleanupSpan`, if `FoundTrans` is set, it walks the line again with `R_TrailingEdgeT`, `R_LeadingEdgeT` and `R_CleanupSpanT`, which emit spans only for translucent surfaces. The shipped `r_edgea.asm` has that call commented out, and also sets `FoundTrans` at a translucent trailing edge. The extra spans go to surfaces that `D_DrawSurfaces (false)` skips, and the second pass starts from the copy taken before the scan, so they use span-list space and draw nothing | Follow the assembly: the first pass emits no translucent spans. The reference build runs the C, so its span-list flushes can fall on other lines |
| `r_edgeb.asm` `R_GenerateTSpans`, the second pass: id's span generator with one change, a span is emitted only for a surface with `SURF_TRANSLUCENT`. Every surface, opaque or not, is sorted as in the first pass (bmodel surfaces on one plane by 1/z with the 0.99 and 1.01 factors), so a translucent surface gets a span only where it is on top: never behind an opaque world surface, and of two overlapping translucent surfaces only the nearer is drawn | Translation: `r_edgeb.c`, including id's quirk of taking a leading edge with `surfs[0] == 0` without testing `surfs[1]` |
| `r_edge.c` `R_RemoveEdges` (C only) prints `Bad!!!!` and stops at an edge whose `next` or `prev` is null | Not needed; an assertion will do |

## The world: drawing surfaces

| Difference | Port |
| --- | --- |
| `model.h`: `SURF_TRANSLUCENT` is 0x80, `SURF_DRAWBLACK` 0x200. `model.c` `Mod_LoadFaces` gives a texture named `*black…` `SURF_DRAWTILED` and `SURF_DRAWBLACK` (no `SURF_DRAWTURB`, and its extents are not widened). A turbulent texture gets `SURF_TRANSLUCENT` at load time by a test that, for want of brackets, reads "`r_transwater` and `*rtex078`, or `*lowlight`": `*lowlight` is translucent whatever `r_transwater` is | Set the two flags at load time with the same tests, the missing brackets included |
| `r_draw.c` `R_RenderFace` and `R_RenderBmodelFace`: when the current entity has `DRF_TRANSLUCENT`, every surface it emits gets `SURF_TRANSLUCENT` | Port |
| `d_edge.c` `D_DrawSurfaces`: every call starts by setting the current entity to the world, restoring `vpn`, `vup`, `vright` and `modelorg` from their `base_` copies and calling `R_TransformFrustum` | Port the restore; it should change no pixel |
| `D_DrawSurfaces (false)`: a surface with `SURF_TRANSLUCENT` is skipped (after `r_drawnpolycount` counts it). `SURF_DRAWBLACK` is tested before sky: `D_DrawSolidSurface (s, 0)` and `D_DrawZSpans`. `Turbulent8` now takes the surface, not its spans | Port |
| `D_DrawSurfaces (true)`: nothing under `r_drawflat`. Otherwise every surface with spans and `SURF_TRANSLUCENT`, in surface order: `SURF_DRAWBLACK` draws colour 0 and writes depth; `SURF_DRAWTURB` calls `Turbulent8 (s)` with no `D_DrawZSpans`; anything else is built in the surface cache and drawn with `D_DrawSpans16T`, which writes no depth. Brush-model rotation is set up and restored as in the first pass. A sky face of a translucent brush entity takes the surface-cache path | Port. No translucent world pixel writes the z-buffer, so particles and the view model test against what is behind the water |
| `D_DrawSpans16T` (`d_draw16t.asm`): id's 16-pixel `D_DrawSpans16`, with `D_DrawSingleZSpans` run on each span first; a pixel whose flag is 1 becomes `mainTransTable[texel * 256 + destination]`, one whose flag is 0 is left alone | Translation: `d_draw16t.c`. Translucent spans use the 16-pixel subdivision even though opaque spans use `D_DrawSpans8`. Keep its quirk: pixel 0 of the last segment reads the flag of pixel 1 |
| `D_DrawSingleZSpans` (`d_draw.asm`): for one span (it never follows `pnext`), compares the surface's 1/z with the z-buffer and fills `scanList` with 1 where the surface is in front (stored z less than or equal, signed 16-bit), back to front: the span's first pixel is `scanList[count - 1]`. `ZScanCount` counts hidden pixels. It never writes the z-buffer | Translation: `d_draw.c`. Keep its quirks: a step of +0.0 takes the "negative" path, whose first pixel is not counted in `ZScanCount`; 1/z above 0.5 clamps and zeroes the step |
| `d_scan.c` `Turbulent8 (s)`, when `r_transwater` is set and the surface has `SURF_TRANSLUCENT`: each span runs `D_DrawSingleZSpans`; a span with `ZScanCount == count` is skipped; otherwise each 16-pixel segment copies its slice of the flags (`origscanList[count]`, where `count` is the pixels left after the segment) and calls `D_DrawTurbulent8TSpan`, or `D_DrawTurbulent8TQuickSpan` when no pixel of the span was hidden. Both blend the turbulent texel through `mainTransTable` | Translation: `d_scana.c`. Keep its quirk: in `D_DrawTurbulent8TSpan` a hidden pixel moves the destination but not s and t |
| `Turbulent8` on a `SURF_TRANSLUCENT` surface while `r_transwater` is 0 (the second pass still reaches it for `*lowlight` and for water of a translucent brush entity) draws `D_DrawTurbulent8Span`: opaque, with no depth test, over any model in front | Port as written |
| `d_scan.c` `D_DrawSpans8T` and `d_sprite.c` `D_SpriteDrawTransSpans` have no callers | Do not port |

## The world: lighting

| Difference | Port |
| --- | --- |
| `r_light.c` `R_AnimateLight`: a style whose first letter is `'1'`, `'2'` or `'3'` animates at 10, 20 or 30 Hz over the letters after it (`(int)(cl.time * rate) % (length - 1)`, read at `map[v + 1]`); such a style of length 1 gives 256. Other styles run at 10 Hz as in Quake | Port |
| `r_light.c` `R_MarkLights`: a light with negative radius splits nodes on the absolute radius | Port |
| `r_surf.c` `R_AddDynamicLights` (the `QUAKE2RJ` branch): the reach uses the absolute radius, and the radius sign is put back after the `minlight` test. A light with `dark` set (`EF_DARKLIGHT`, positive radius) subtracts `(rad - dist) * 256`, flooring at 0. A positive light adds as Quake. A negative light computes `lightval = (dist + rad) * 256` and sets the sample to 0 when `-lightval` exceeds it, or adds the (negative) float to the unsigned sample otherwise. `local0` and `local1` subtract `texturemins` in the same expression; `fastfabs` is `fabs` | Port the three cases with the same float-to-unsigned conversions. `dark` lights are subtracted only here: the model lighting in `R_PrepareAlias` and `R_DrawViewModel` ignores `dark` and adds them |
| `r_surf.c` `R_BuildLightMap`: `currententity->drawflags & MLS_ABSLIGHT == MLS_ABSLIGHT` parses as `drawflags & (7 == 7)`, that is `drawflags & 1`. For any odd `drawflags` (`MLS_FULLBRIGHT`, `MLS_TORCH`, `MLS_ABSLIGHT`, 5) every sample becomes `(255 - abslight) << VID_CBITS`, with no styles, no dynamic lights and no invert-and-clamp. The test runs after the `r_fullbright` check | Test bit 0, exactly as the C does, and comment why |
| `d_surf.c` `D_CacheSurface`: a cache entry stores the entity's `drawflags` and `abslight`. Its first rebuild test parses as `(cache->drawflags & 1) && (currententity->drawflags & 0)` and is never true; the second rebuilds when `abslight` differs. So an entity leaving absolute light with an unchanged `abslight` keeps its old lighting until something else rebuilds the surface | Key the cache on `abslight` alone, as the C does |
| `d_local.h`: the surface cache is 768 KB at 320 × 200 (Quake 600 KB) | Port the size. It only changes eviction, but eviction decides when the stale case above ends |

## Alias models (`r_alias.c`, `r_aclip.c`, `d_polyse.c`)

| Difference | Port |
| --- | --- |
| The model is `newmdl_t`: each triangle has its own `stindex`. `R_AliasPreparePoints` writes each triangle's s, t and seam flag into the shared final vertices just before drawing it, OR-ing `onseam` into `flags`, so a seam flag set by one triangle stays on a vertex for later triangles. `R_AliasPrepareUnclippedPoints` assigns `flags = onseam` per triangle and draws one triangle at a time (`numtriangles = 1`); with `drawtype` it calls the three-vertex `D_PolysetDrawFinalVerts` and then `D_PolysetDraw`. The s and t that `R_AliasTransformAndProjectFinalVerts` still copies per vertex are always overwritten | Port the per-triangle order, the sticky seam flag in the clipped path and the assigned one in the unclipped path |
| Draw mode, chosen the same way in `R_AliasPreparePoints`, `R_AliasPrepareUnclippedPoints`, `R_AliasClipTriangle`, `R_AliasDrawModel` (`D_Aff8Patch…`) and `d_polyse.c`: `EF_SPECIAL_TRANS` (model flag) first, then `DRF_TRANSLUCENT` (entity), then `EF_TRANSPARENT`, then `EF_HOLEY`, else opaque | One enum, picked once per model in this order |
| Pixel rules after the depth test. Opaque: as Quake. `DRF_TRANSLUCENT` (`d_polysa2.asm`): texel 0 is skipped; the lit colour is blended, `mainTransTable[lit * 256 + destination]`; depth is never written. `EF_TRANSPARENT` (`d_polysa3.asm`): texel 0 is skipped; depth is written; an odd texel blends its lit colour, an even one is written. `EF_HOLEY` (`d_polysa4.asm`): texel 0 is skipped, the rest as opaque. `EF_SPECIAL_TRANS` (`d_polysa5.asm`): texel 0 is skipped; the unlit texel indexes `transTable[texel * 256 + destination]`; depth is never written | Translation: `d_polysa.c` with the rule parameter (`d_polysa2.c` to `d_polysa5.c`). Keep the depth-write moment: before the colour 0 test for a single point, after it in a span |
| `d_polysa.asm` differs from `d_polyse.c` even for opaque models: the 16-bit depth compare, 1/z kept rotated by 16 bits with an end-around carry, the light wrapping at 16 bits with its carry going into the t fraction, the area test in floating point, and `d_xdenom` kept as a float reciprocal | Translation: `d_polysa.c`; every difference is commented there |
| `r_aclip.c` `R_AliasClipTriangle` is reorganised (seam fix-up only on back faces, as before) and draws each clipped fan triangle in the current draw mode | Keep the clipping; add the dispatch |
| `R_AliasSetUpTransform`, `EF_FACE_VIEW`: yaw and pitch of the direction from the model to the view, each truncated to whole degrees by `(int)`, made 0–360; straight up or down gives yaw 0 and pitch 90 or 270. The angles are `-pitch`, `yaw` and the entity's roll, with no further pitch negation | Port with the truncation |
| `EF_ROTATE`: yaw is `anglemod((origin.x + origin.y) * 0.8 + 108 * cl.time)`; the model's z offset gains `sin(origin.x + origin.y + cl.time * 3) * 5.5`; lighting is described below | Port; this is the spin and bob Phase 4 left to the renderer |
| Scale: when `scale` is neither 0 nor 100, `entScale = scale / 100`. `drawflags & 24` picks uniform (0), XY only (8) or Z only (16); the unscaled axes take the model scale, and the shift factor of each scaled axis is `(entScale - 1) * 127.95`. `drawflags & 96` picks the origin: centre (0) subtracts `scale * factor` on all three axes, bottom (32) keeps z, top (64) subtracts twice the z factor. Quirks: XY only sets the z factor to 1.0 and Z only sets the XY factor to 1.0, not 0, so the origin moves by one model-scale step on those axes; the matrix is `static`, so a type of 24 or an origin of 96 keeps the previous model's values, with the factors uninitialised | Port the arithmetic in float as written, including the 1.0 factors. For 24 and 96, keep the previous model's values and record the choice in a comment |
| `R_AliasCheckBBox` sets `EF_MIP_MAP_FAR` on the shared model when the nearest unclipped box corner, truncated to an integer, is at least `r_aliasmip` and no corner is z-clipped, and clears it otherwise. `R_AliasSetupSkin` uses the next skin when the model has `EF_MIP_MAP` and `EF_MIP_MAP_FAR` and that skin exists. The view model never runs `R_AliasCheckBBox`, so it sees whatever the last entity with its model left | Keep the flag on the model, not the entity, so the view model reads the same stale value |
| `R_AliasSetupSkin`: a skin number of 100 or more looks up skin 0 for the descriptor, then draws `gfx/skin<N>.lmp` loaded with `Draw_CachePic` instead, with that picture's width, height and seam (`width / 2`) | Port; retail has `skin100` and `skin101` (160 × 480) |
| `R_AliasDrawModel` lighting, after `R_AliasSetupSkin` and the transform: `EF_ROTATE` first sets ambient and shade to `60 + 34 + sin(origin.x + origin.y + cl.time * 3.8) * 34`, truncated to an integer, and zeroes the light vector after `R_AliasSetupLighting`. Otherwise `mls = drawflags & 7`: `MLS_ABSLIGHT` (7) sets both to `abslight` and zeroes the light vector; 1 to 6 set both to `d_lightstylevalue[24 + mls] / 2` (integer division, styles 25–30) and keep the vector; 0 is Quake | Port in this order |
| Colour shade: an entity with nonzero `colorshade` uses `globalcolormap`. Before drawing, if `colorshade` or `sourcecolormap` differ from the last ones built, every entry becomes `transTable[colorshade * 256 + sourcecolormap[entry]]`. The view model takes its shade from `svc_set_view_tint` | A shaded colormap per (shade, source colormap), built from `transTable`, gives the same pixels |
| `d_polyse.c`: `skintable` has `MAX_SKIN_HEIGHT` (480) rows, the same size as before. All its routines are replaced by the assembly | Translation, as above |
| Draw order: translucent and special models write no depth and are drawn before the translucent world pass, so translucent water in front of them blends over them, and water behind them also blends over them. Holey and transparent models write depth, so water behind them is hidden | Nothing extra: the order above produces it |
| View model: entity flags come from `svc_set_view_flags` and `svc_clear_view_flags` (OR in and clear `drawflags`, so a translucent weapon uses `D_PolysetDrawT`); `view.c` copies `MLS_POWERMODE` (Phase 4), which lights the weapon from style 26; `ziscale` is still tripled; the weapon is drawn after the translucent world pass | Port through the same alias path; no weapon-only branch beyond Quake's |

## Sprites (`r_sprite.c`, `d_sprite.c`)

| Difference | Port |
| --- | --- |
| `r_sprite.c` is unchanged: Quake's five orientation types and clipping | Keep |
| `d_sprite.c` `D_DrawSprite`: `DRF_TRANSLUCENT` draws with `D_SpriteDrawSpansT`, then `EF_TRANSPARENT` with `D_SpriteDrawSpansT2`, else Quake's `D_SpriteDrawSpans`. `model.c` `Mod_LoadSpriteModel` sets the flags of a sprite model to 0, so only `DRF_TRANSLUCENT` reaches a blend | Port both branches in this order |
| `D_SpriteDrawSpansT` (`d_spr8t.asm`): colour 255 is skipped; depth is tested (signed 16-bit) and never written; the texel blends as `mainTransTable[texel * 256 + destination]`. `D_SpriteDrawSpansT2` (`d_spr8t2.asm`): the same, except an even texel is written opaque, still without depth | Translation: `d_spr8t.c` and `d_spr8t2.c`. Keep the 1/z stepping with its end-around carry, which the C relative does not have |

## Particles (`r_part.c`, `d_parta.asm`)

| Difference | Port |
| --- | --- |
| Particle physics, kinds, ramps, rain and snow spawning, and the kill pass of `R_DrawParticles` are Phase 4. `particle_t.color` is a float (WinQuake: int); colours 256 and up are translucent | Already ported; the colour must reach the drawer unrounded |
| `r_part.c` `R_DrawParticles`, `pt_rain`: five points, at the origin and then four steps of `vel * 0.001` each; the origin is put back | Port |
| `pt_snow`: one point at the origin, then for i = 1 to `count - 1`: right (`+vright`), up (`+vup`), left, down, each one unit from the saved origin. Above 5, each extra i prints `count too big!` and draws again at the last offset. The origin is put back | Port, including the repeat |
| Every other type: one point | Keep |
| `D_DrawParticle` as shipped (`d_parta.asm`): projection, pixel size (`izi >> d_pix_shift` clamped to `d_pix_min`…`d_pix_max`) and the depth test as Quake. The colour is the float stored with `fistp` under chop: truncated. A colour whose bits 8 to 15 are 0 is written opaque. Any other is translucent: each covered pixel becomes `transTable[(colour & 255) * 256 + destination]`. Translucent pixels still write depth | Port the assembly's rule. `d_part.c` (WinQuake's C, which the reference compiles) knows only opaque colours and stores `(byte)` of the float, so the reference draws translucent particles as solid `colour & 255`. No translation of `d_parta.asm` exists yet |
| `d_partb.asm` `D_DrawParticle1x1b` is declared in `d_iface.h` and never called | Do not port |

## Sky, turbulence and underwater warp

| Difference | Port |
| --- | --- |
| `r_sky.c`: `iskyspeed` 4 and `iskyspeed2` 1 (Quake 8 and 2): both layers scroll at half Quake's speed. `R_SetSkyFrame`'s wrap period is still 512 | Change the two speeds |
| `d_sky.c`, `R_MakeSky` and the sky span drawer are unchanged | Keep |
| `d_scan.c` `D_WarpScreen` and the opaque `D_DrawTurbulent8Span` are unchanged; the translucent water paths are under The world: drawing surfaces | Keep |
| `r_main.c` still calls `V_SetContentsColor (r_viewleaf->contents)` after the warp; the colour shifts are `view.c`'s (Phase 4) | Keep |

## `r_misc.c`

| Difference | Port |
| --- | --- |
| `R_SetupFrame` is unchanged | Keep |
| `R_TimeGraph`: the whole part of `r_timegraph` picks the graph: 1 frame time, 2 the last server message size divided by 10 (then reset to 0); anything else draws nothing. The first decimal digit (`(value - floor(value) + 0.001) * 10`) is a draw type: bit 0 condensed, bit 1 holey, bit 2 no background | Port |
| `R_LineGraph (x, y, h, drawType, marker)`: bars of colour 255, with every `marker`-th row (10,000 for frame times, 10 for packets) in 143; the background is 53 (Quake 0x30); the height is capped at `r_graphheight` and at the view height; a condensed bar steps one row per unit, an expanded one two, and an expanded solid bar fills the row between with 53 | Port |
| `R_PrintTimes` prints frames per second as well, and sets `r_lasttime1`. With `r_wholeframe` set, `R_RenderView_` starts its timer from `r_lasttime1`, so the frame time covers the whole previous frame | Port; timing only, no parity |

## The 2D layer (`draw.c`)

| Difference | Port |
| --- | --- |
| `Draw_Init`: `draw_smallchars` is the `tinyfont` lump of `gfx.wad`; `draw_chars` is `gfx/menu/conchars.lmp`, read with `COM_LoadHunkFile` and used as raw 256 × 128 pixels from byte 0 (32,768 bytes, no header); `draw_disc` is 18 pictures `gfx/menu/skull0.lmp` to `skull17.lmp` (28 × 24), loaded from 17 down to 0; `draw_backtile` is `gfx/menu/backtile.lmp` (64 × 64). The pictures are not byte-swapped. `MAX_CACHED_PICS` is 256 | Load these files |
| `Draw_Character (x, y, unsigned num)`: `num &= 511`; 32 glyphs per row (`row = num >> 5`, `col = num & 31`), source rows 256 bytes apart; colour 0 is transparent; clipping at the top as Quake. `Draw_String` passes a `char`, which is signed, so the bytes 128–255 become 384–511 after the mask, while a caller passing an `int` 128–255 gets 128–255 | Port the layout and the sign extension: through `Draw_String` a byte b ≥ 128 draws glyph `b + 256` |
| `Draw_DebugChar` and `Draw_CharToConback` use the same 512-glyph layout | Port |
| New `Draw_SmallCharacter (x, y, num)`: codes below 32 and above `'_'` draw glyph 0, `'a'`–`'z'` draw the capitals (`num - 64`), the rest `num - 32`; 16 glyphs per row in a 128-pixel-wide font, 8 rows per glyph row, of which 5 are drawn, clipped at the bottom of the screen; colour 0 is transparent. `Draw_SmallString` advances 6 pixels; a byte of 128 or more is negative and draws glyph 0 | Port |
| `Draw_Pic`, `Draw_TransPic` (colour 255 transparent; only the error message changed), `Draw_TransPicTranslate` (`translation[texel]`, 255 transparent) and `Draw_Fill` are unchanged | Keep |
| New `Draw_PicCropped` and `Draw_TransPicCropped`: x outside the screen is a `Sys_Error`; a picture wholly above or below the screen draws nothing; otherwise it is clipped at the top and bottom. The cropped plain picture draws colour 255 too | Port |
| `Draw_ConsoleBackground`: the picture is `gfx/menu/conback.lmp` (320 × 200); the version burned into it is `HEXEN2_VERSION` printed `%4.2f` ("1.12"), at `320 * 186 + 320 - 43`, glyph pixels plus 0x60, with the 512-glyph layout. Scaling to the console is Quake's | Port |
| `Draw_TileClear` is unchanged; the tile is now the 64 × 64 menu backtile | Keep |
| `Draw_FadeScreen`: fills 2,048 entries with `(164 + rand() % 6) * 256`, then for each screen row starts at entry `rand() % 256` and sets each pixel to `mainTransTable[entry + pixel]`, one entry per pixel: rows 164–169 of the table, chosen at random. That is 2,048 plus one per row `rand()` calls per call, which move the stream particles and effects draw from. Quake's checkerboard is gone | Port with the shared `rand()` the client uses, in the same order |
| `Draw_BeginDisc`: does nothing while `loading_stage` is set or the skull is missing; otherwise advances the skull index first (so the first one shown is skull 1), draws it 28 × 24 at `vid.width - 28` and sets `scr_topupdate = 0`. `Draw_EndDisc` returns before erasing | Port the animation and the top refresh; erase nothing |

## `screen.c`: the 3D view and the fade

| Difference | Port |
| --- | --- |
| `SCR_CalcRefdef`: `viewsize` is bounded 30–110 (Quake 120) and `fov` 10–110 (Quake 170); the status bar takes 46 lines below 110 and none from 110 up; the intermission counts as 110 | Port. `R_SetVrect` is unchanged apart from float literals |
| `SCR_UpdateScreen`: a full update still tiles the whole screen; the new `scr_topupdate` (reset by the disc, the status bar and `SCR_EndLoadingPlaque`) tiles the top 100 rows for `vid.numpages` frames. `scr_needfull` is set by the plaque drawers and never cleared; from then on a frame is a full update when the plaque message is empty, or when `SCR_CheckDrawCenterString2` returns false (a call that also counts down `scr_centertime_off`, and is made only when a plaque message is up) | Phase 8: Swift tiles round the view every frame, which is what a full update draws; the partial updates only decide when areas the plaques, the status bar and the disc draw over are repainted, and all three are Phase 8's |
| `SCR_UpdateScreen` renders the 3D view only when `cl.intermission` is outside 1–12 | Port |
| `Draw_FadeScreen` is drawn, after `SB_Draw`, under `scr_drawdialog` and under `scr_drawloading`; `menu.c` also fades behind open menus (Phase 8) | Phase 8: both callers are plaques. The primitive is ported, drawing from a `rand()` stream of the overlay's own until Phase 8 hands it the client's |

## Assembly-only routines

The C beside each of these in the source release is Quake's, or missing. The Swift renderer follows the
translation.

| Difference | Port |
| --- | --- |
| `d_draw.asm` `D_DrawSingleZSpans`: called by `D_DrawSpans16T` for each span, and by `Turbulent8` for each span of translucent water when `r_transwater` is set | Translation: `d_draw.c` |
| `d_draw16t.asm` `D_DrawSpans16T`: called by `D_DrawSurfaces (true)` for every translucent surface that is neither turbulent nor black | Translation: `d_draw16t.c` |
| `d_scana.asm` `D_DrawTurbulent8TSpan` and `D_DrawTurbulent8TQuickSpan`: called by `Turbulent8` per 16-pixel segment of translucent water, the first when some pixel of the span is hidden, the second when none is | Translation: `d_scana.c` |
| `r_edgeb.asm` `R_GenerateTSpans`: called through `pdrawTfunc` by `R_ScanEdges (true)` on lines whose `TransList` entry is set | Translation: `r_edgeb.c` |
| `d_polysa.asm` `D_PolysetDraw`, `D_DrawNonSubdiv`, `D_PolysetRecursiveTriangle`, `D_PolysetDrawFinalVerts` (three vertices), `D_PolysetCalcGradients`, `D_PolysetScanLeftEdge`, `D_PolysetDrawSpans8`: every opaque alias triangle, from `r_alias.c`, `r_aclip.c` and `d_polyse.c` | Translation: `d_polysa.c` (rule opaque). The C in `d_polyse.c` has Quake's signatures and is switched off in the reference |
| `d_polysa2.asm` to `d_polysa5.asm`, the same routines suffixed `T`, `T2`, `T3` and `T5`: `DRF_TRANSLUCENT`, `EF_TRANSPARENT`, `EF_HOLEY` and `EF_SPECIAL_TRANS` models, from the same callers | Translation: `d_polysa2.c` to `d_polysa5.c` |
| `d_spr8t.asm` `D_SpriteDrawSpansT` and `d_spr8t2.asm` `D_SpriteDrawSpansT2`: called by `D_DrawSprite` for `DRF_TRANSLUCENT` and `EF_TRANSPARENT` sprites | Translation: `d_spr8t.c` and `d_spr8t2.c`. `Mod_LoadSpriteModel` sets every sprite model's flags to 0, so `EF_TRANSPARENT` never holds for a sprite and `D_SpriteDrawSpansT2` is never reached; Swift ports `D_SpriteDrawSpansT` only |
| `d_parta.asm` `D_DrawParticle`: called by `R_DrawParticles` for every point drawn, the extra rain and snow points included | Translation: `d_parta.c` (design doc D-22) |
| `d_polysa*.asm` `D_Aff8Patch`, `D_Aff8PatchT`, `T2`, `T3`, `T5`: called by `R_AliasDrawModel` before a non-recursive draw to patch the colormap address into the code. `R_TranPatch1` to `R_TranPatch7` (called once by `R_Init`) and `R_SurfacePatchT` patch table and surface addresses the same way | Not needed: Swift passes the tables |
| `d_partb.asm` `D_DrawParticle1x1b`: no caller | Do not port |
| `r_edgea.asm`, `d_draw16.asm`, `d_spr8.asm`, `r_aliasa.asm`, `r_drawa.asm`, `r_aclipa.asm`, `surf8.asm`, `surf16.asm`, `worlda.asm`, `math.asm`, `d_varsa.asm` and the opaque routine of `d_scana.asm` have C relatives. They were not compared with id's assembly, which the sources here do not include; the `r_edgea.asm` changes above are read from Raven's own comments (`;rj`) | Keep the C, with the `r_edgea.asm` behaviour described under the translucent edge pass |

## Not in this phase

| Difference | Port |
| --- | --- |
| The status bar and inventory, menus, intermission and finale screens, plaques and the loading plaque's contents (`sbar.c`, `menu.c`, `SB_IntermissionOverlay`, `Plaque_Draw`, `SCR_DrawLoading`) | Phase 8 |
| The `scr_topupdate` and `scr_needfull` refreshes and the two `Draw_FadeScreen` calls in `SCR_UpdateScreen` (see `screen.c` above) | Phase 8 |
| The frame capture leaves the status bar out in both engines (`patches/65-frame-stages.patch`, `drawsStatusBar = false`): HeXen II draws it at every view size (design doc D-24) | Phase 8 removes both |
| The OpenGL renderer (`gl_*.c`) | Not ported |
