// SPDX-License-Identifier: GPL-2.0-or-later
// Routines that Raven's source release holds only as x86 assembly.
//
// The engine's `#if !id386` C paths cover what Quake's software renderer had. What HeXen II added
// to it (translucent surfaces, water, sprites and every alias-model routine) was written straight
// in MASM (d_polysa*.asm, d_draw16t.asm, d_spr8t*.asm, d_scana.asm, r_edgeb.asm), with no C form.
// Until the reference has a scalar form of each (design doc risk R10, phase 5), calling one ends
// the run, so no capture can come from a picture this build could not draw.
//
// This file includes no engine header on purpose: the stubs take no arguments, and the linker
// matches them by name.
void Sys_Error(char *error, ...);

#define ASSEMBLY_ONLY(name) \
    void name(void) { Sys_Error(#name " exists only as x86 assembly in the source release"); }

// d_polysa.asm and d_polysa2.asm to d_polysa5.asm: alias models, plain and in four translucent kinds.
ASSEMBLY_ONLY(D_PolysetDrawFinalVerts)
ASSEMBLY_ONLY(D_PolysetDrawFinalVertsT)
ASSEMBLY_ONLY(D_PolysetDrawFinalVertsT2)
ASSEMBLY_ONLY(D_PolysetDrawFinalVertsT3)
ASSEMBLY_ONLY(D_PolysetDrawFinalVertsT5)
ASSEMBLY_ONLY(D_PolysetDrawT)
ASSEMBLY_ONLY(D_PolysetDrawT2)
ASSEMBLY_ONLY(D_PolysetDrawT3)
ASSEMBLY_ONLY(D_PolysetDrawT5)
ASSEMBLY_ONLY(D_PolysetCalcGradientsT)
ASSEMBLY_ONLY(D_PolysetCalcGradientsT2)
ASSEMBLY_ONLY(D_PolysetCalcGradientsT3)
ASSEMBLY_ONLY(D_PolysetCalcGradientsT5)
ASSEMBLY_ONLY(D_PolysetDrawSpans8T)
ASSEMBLY_ONLY(D_PolysetDrawSpans8T2)
ASSEMBLY_ONLY(D_PolysetDrawSpans8T3)
ASSEMBLY_ONLY(D_PolysetDrawSpans8T5)
ASSEMBLY_ONLY(D_PolysetScanLeftEdgeT)
ASSEMBLY_ONLY(D_PolysetScanLeftEdgeT2)
ASSEMBLY_ONLY(D_PolysetScanLeftEdgeT3)
ASSEMBLY_ONLY(D_PolysetScanLeftEdgeT5)

// d_draw16t.asm, d_scana.asm, d_spr8t.asm, d_spr8t2.asm: translucent world, water and sprite spans.
ASSEMBLY_ONLY(D_DrawSpans16T)
ASSEMBLY_ONLY(D_DrawSingleZSpans)
ASSEMBLY_ONLY(D_DrawTurbulent8TSpan)
ASSEMBLY_ONLY(D_DrawTurbulent8TQuickSpan)
ASSEMBLY_ONLY(D_SpriteDrawSpansT)
ASSEMBLY_ONLY(D_SpriteDrawSpansT2)

// r_edgeb.asm: span generation for translucent surfaces, and the flag R_EDGE.C sets for it.
ASSEMBLY_ONLY(R_GenerateTSpans)
long FoundTrans;

// The assembly patches its own code for the surface format. The C paths have nothing to patch
// (WinQuake's nonintel.c).
void R_SurfacePatch(void) {}
