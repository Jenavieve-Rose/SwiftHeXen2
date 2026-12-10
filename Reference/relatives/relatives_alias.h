// SPDX-License-Identifier: GPL-2.0-or-later
// The alias-model half of the translation comparison: translated/d_polysa.c (and its draw-mode copies
// d_polysa2.c to d_polysa5.c) against d_polyse.c's C forms, renamed Cref_<name> by build.py.
#ifndef REFERENCE_RELATIVES_ALIAS_H
#define REFERENCE_RELATIVES_ALIAS_H

#include "relatives.h"
#include "d_polysa.h"

// Every global d_polyse.c defines exists twice: the translation reads the engine's, the C relative its
// Cref_ copy. The harness sets both to the same inputs.
#define REL_BOTH(type, name) extern type name; extern type Cref_##name;
REL_BOTH (int, d_xdenom)
REL_BOTH (int, a_sstepxfrac) REL_BOTH (int, a_tstepxfrac) REL_BOTH (int, r_lstepx) REL_BOTH (int, a_ststepxwhole)
REL_BOTH (int, r_sstepx) REL_BOTH (int, r_tstepx) REL_BOTH (int, r_lstepy) REL_BOTH (int, r_sstepy)
REL_BOTH (int, r_tstepy) REL_BOTH (int, r_zistepx) REL_BOTH (int, r_zistepy)
REL_BOTH (int, d_aspancount) REL_BOTH (int, d_countextrastep)
REL_BOTH (translated_spanpackage_t *, a_spans) REL_BOTH (translated_spanpackage_t *, d_pedgespanpackage)
REL_BOTH (byte *, d_pdest) REL_BOTH (byte *, d_ptex) REL_BOTH (short *, d_pz) REL_BOTH (byte *, d_pcolormap)
REL_BOTH (int, d_sfrac) REL_BOTH (int, d_tfrac) REL_BOTH (int, d_light) REL_BOTH (int, d_zi)
REL_BOTH (int, d_ptexextrastep) REL_BOTH (int, d_sfracextrastep) REL_BOTH (int, d_tfracextrastep)
REL_BOTH (int, d_lightextrastep) REL_BOTH (int, d_pdestextrastep) REL_BOTH (int, d_lightbasestep)
REL_BOTH (int, d_pdestbasestep) REL_BOTH (int, d_ptexbasestep) REL_BOTH (int, d_sfracbasestep)
REL_BOTH (int, d_tfracbasestep) REL_BOTH (int, d_ziextrastep) REL_BOTH (int, d_zibasestep)
REL_BOTH (int, d_pzextrastep) REL_BOTH (int, d_pzbasestep)
#undef REL_BOTH
extern int	r_p0[6], r_p1[6], r_p2[6], Cref_r_p0[6], Cref_r_p1[6], Cref_r_p2[6];
extern int	ubasestep, errorterm, erroradjustup, erroradjustdown;	// d_edge.c: shared
extern void	*acolormap;

void D_PolysetUpdateTables (void);
void Cref_D_PolysetUpdateTables (void);
void Cref_D_PolysetDraw (void);
void Cref_D_DrawNonSubdiv (void);
void Cref_D_PolysetRecursiveTriangle (int *lp1, int *lp2, int *lp3);
void Cref_D_PolysetDrawFinalVertsQuake (finalvert_t *fv, int numverts);
void Cref_D_PolysetCalcGradients (int skinwidth);
void Cref_D_PolysetScanLeftEdge (int height);
void Cref_D_PolysetDrawSpans8 (translated_spanpackage_t *pspanpackage);

#define REL_SKIN_WIDTH		64
#define REL_SKIN_HEIGHT		64
#define REL_SPANS			(MAXHEIGHT + 4)

// One generated triangle and what it is drawn with.
typedef struct {
	finalvert_t		verts[3];
	mtriangle_t		triangle;
} rel_triangle_t;

// How a triangle's inputs are chosen.
typedef enum {
	REL_VARYING,	// light and depth vary over the triangle
	REL_FLAT_DEPTH	// one depth for all three corners (for the modes that never write depth)
} rel_depth_t;

extern byte			rel_colormap[64 * 256];
extern entity_t		rel_entity;
extern model_t		rel_model;

// Fills the skin (no colour 0 when holes_free) and points r_affinetridesc and both skintables at it.
void Rel_SetSkin (qboolean holes_free);
// A triangle with a negative area (the facing the span path draws), inside the screen.
void Rel_MakeTriangle (rel_triangle_t *out, rel_depth_t depth);
// Points r_affinetridesc at the triangle, drawn by subdivision when subdivides.
void Rel_UseTriangle (rel_triangle_t *triangle, qboolean subdivides);
// The entity flags D_RasterizeAliasPolySmooth dispatches on: 0 opaque, or DRF_TRANSLUCENT, EF_*.
void Rel_SetMode (int drawflags, int modelflags);

// Span packages over a 256-texel-wide texture (relatives_alias_spans.c), and the steps across them in each
// copy's form. Rel_FillSpanTexture also makes the texture the skin width.
void Rel_FillSpanTexture (qboolean holes_free);
int Rel_MakePackages (translated_spanpackage_t *packages);
void Rel_SetSpanSteps (void);

#endif
