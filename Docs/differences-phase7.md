<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 7 differences: the Metal renderer against HeXen II's software renderer

Chunk 7.1. Phase 5 changed what the software renderer draws from one `RenderFrame` (listed in
`differences-phase5.md`). This table maps each of those changes onto the Metal passes seeded from
SwiftQuake, and says what the Metal port does. The oracle is the Swift software renderer, which Phase 5
proved index for index against `hexen2/H2MP/code`; the Metal tests (T7.1 to T7.6) compare against it.

Both renderers now share the software renderer's package-level helpers for alias placement, shading,
skins, colormaps, tint tables and particle shapes, so the two cannot drift apart in what they compute.

## Frame order

| Software (`r_main.c` `R_RenderView_`) | Metal |
| --- | --- |
| Opaque world and brush entities, then opaque alias models and sprites, then the blended ones in entity-list order (`DRF_TRANSLUCENT`, `EF_TRANSPARENT`, `EF_SPECIAL_TRANS`, holey), then translucent world surfaces, the view model and particles | `encodeScene` follows the same order: `brushDraws`, `opaqueModelDraws`, `blendedModelDraws` in list order, `translucentBrushDraws`, `weaponDraw`, particles |

## World and brush entities

| Difference | Metal |
| --- | --- |
| `*BLACK` faces draw index 0 (`r_surf.c`), tested before sky | `FaceKind.black`, tested first in `surfaceIndex()` |
| Dark dynamic lights (`DL_DARK`) subtract, and a negative radius darkens; marking uses the absolute radius (`r_light.c`) | `LightRecord.minimumLight.y` carries the dark flag; `litSample` subtracts; `DynamicLightMarks` uses `abs(radius)` |
| Brush entities with `drawflags & 1` (absolute light) use the fixed shade `(255 - abslight) << 6` for every sample | `BrushDrawOptions.fixedLight` and `DrawUniforms.identity.w` |
| Translucent water and translucent brush entities blend through `mainTransTable` (`D_DrawSpans16T`, `D_DrawTurbulent8TSpan`) | The tint tables are 256 × 256 `r8Uint` textures. Two passes over a memoryless "nearest translucent depth" attachment: the first stores the nearest depth, the second blends only the nearest surface, so each pixel blends once, as the span list does |

## Models

| Difference | Metal |
| --- | --- |
| Entity scale and the rotate bob (`r_alias.c`) | The shared `aliasPlacement` builds the model-to-world rows |
| Absolute light, light styles and the light point (`R_AliasDrawModel`) | The shared `aliasShading` and `aliasLightPoint` |
| Draw modes: opaque, holey (index 0 discarded), transparent, translucent, special translucent | `ModelDrawRule`, picked from the software `AliasDrawMode`; one blend fragment for the three blended modes, with the row and table each mode uses |
| Class colour translation through `gfx/player.lmp` | The shared `AliasColormaps`, uploaded once per key |
| Projected vertices truncated to whole pixels (`R_AliasProjectFinalVert`) | The vertex shader snaps each vertex to the centre of the pixel WinQuake truncates it to |
| Sprites drawn translucent; `SPR_ORIENTED` and the other facings | `spriteBlendFragment` |
| Particles with colour bits 8 to 15 blend through `transTable` (`d_parta.asm`); rain and snow draw extra points | `particleFragment` and the shared `Particle.drawnOrigins` |

## Deviations kept

| Deviation | Why |
| --- | --- |
| The GPU samples each pixel centre; WinQuake steps textures affinely across 16-pixel spans | Texel edges land up to a pixel apart. T7.5 probes flat regions, where this cannot show, and requires 90% of all view pixels to match |
| A face vertex lying on another face's edge (a T-junction) can leave a one-pixel crack | WinQuake's edge list has no cracks; the GPU rasterizes each edge on its own, as GLQuake does. T7.5 allows at most two isolated crack pixels per frame and no holes |
| `D_CacheSurface` reuses a cached surface lit with a stale absolute light until the cache is flushed | Not copied: Metal lights every frame |
| Black translucent faces do not write depth | Matches what a viewer sees; nothing is drawn behind them later in the frame |
| Opaque turbulent faces are still depth-tested | The software renderer sorts them through the edge list; the result is the same |
| The menu fade (`Draw_FadeScreen`) over the 3D view | Phase 8, with HeXen II's menus and status bar. Its tint table is loaded now, so no Metal path indexes an empty table |
| The modern HUD style's see-through strips | Quake's; HeXen II's HUD is Phase 8's, and its test is deferred to it |
