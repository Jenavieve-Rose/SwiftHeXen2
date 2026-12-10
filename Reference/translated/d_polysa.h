// SPDX-License-Identifier: GPL-2.0-or-later
// Shared by the scalar translations of Raven's alias-model assembly: d_polysa.asm (opaque) and its four
// draw-mode copies, d_polysa2.asm to d_polysa5.asm. Each copy is d_polysa.asm with the pixel rule changed and
// nothing else (a few register clears move; no result changes), so the routines are translated once, in
// d_polysa.c, and take the rule as a parameter. Design doc D-10, chunks 5.2 and 5.3.
#ifndef TRANSLATED_D_POLYSA_H
#define TRANSLATED_D_POLYSA_H

// Which file's pixel rule a routine follows.
typedef enum {
	POLYSET_OPAQUE,			// d_polysa.asm: D_PolysetDraw
	POLYSET_TRANSLUCENT,	// d_polysa2.asm: D_PolysetDrawT, DRF_TRANSLUCENT
	POLYSET_TRANSPARENT,	// d_polysa3.asm: D_PolysetDrawT2, EF_TRANSPARENT
	POLYSET_HOLEY,			// d_polysa4.asm: D_PolysetDrawT3, EF_HOLEY
	POLYSET_SPECIAL			// d_polysa5.asm: D_PolysetDrawT5, EF_SPECIAL_TRANS
} polyset_rule_t;

// d_polyse.c's span package, which the assembly reads by byte offset (asm_draw.h: spanpackage_t_*).
typedef struct {
	void			*pdest;
	short			*pz;
	int				count;
	byte			*ptex;
	int				sfrac, tfrac, light, zi;
} translated_spanpackage_t;

void Translated_PolysetDraw (polyset_rule_t rule);
void Translated_DrawNonSubdiv (void);
void Translated_PolysetRecursiveTriangle (polyset_rule_t rule, int *lp1, int *lp2, int *lp3);
void Translated_PolysetDrawFinalVerts (polyset_rule_t rule, finalvert_t *p1, finalvert_t *p2, finalvert_t *p3);
void Translated_PolysetCalcGradients (int skinwidth);
void Translated_PolysetScanLeftEdge (int height);
void Translated_PolysetDrawSpans8 (polyset_rule_t rule, translated_spanpackage_t *pspanpackage);

#endif
