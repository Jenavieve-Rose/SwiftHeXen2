// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's d_polysa4.asm (holey models (EF_HOLEY)) translated to scalar C by the SwiftHeXen2 project (design doc D-10,
// chunk 5.3). The file is d_polysa.asm with every name suffixed T3 and the pixel rule changed; the routines are
// translated once, in d_polysa.c, and this file gives them d_polysa4.asm's names.
//
// The pixel rule: A texel of colour 0 is not drawn; any other is written as d_polysa.asm writes it, depth included.
// Where depth is written, single points (_D_PolysetRecursiveTriangleT3, _L_PDFVertT3) write it before the colour 0
// test and the span loop after it. See plot() in d_polysa.c.
#include "quakedef.h"
#include "r_local.h"
#include "d_local.h"
#include "d_polysa.h"

void D_PolysetDrawT3 (void) { Translated_PolysetDraw (POLYSET_HOLEY); }
void D_DrawNonSubdivT3 (void) { Translated_DrawNonSubdiv (); }
void D_PolysetRecursiveTriangleT3 (int *lp1, int *lp2, int *lp3)
{
	Translated_PolysetRecursiveTriangle (POLYSET_HOLEY, lp1, lp2, lp3);
}
void D_PolysetDrawFinalVertsT3 (finalvert_t *p1, finalvert_t *p2, finalvert_t *p3)
{
	Translated_PolysetDrawFinalVerts (POLYSET_HOLEY, p1, p2, p3);
}
void D_PolysetCalcGradientsT3 (int skinwidth) { Translated_PolysetCalcGradients (skinwidth); }
void D_PolysetScanLeftEdgeT3 (int height) { Translated_PolysetScanLeftEdge (height); }
void D_PolysetDrawSpans8T3 (translated_spanpackage_t *pspanpackage)
{
	Translated_PolysetDrawSpans8 (POLYSET_HOLEY, pspanpackage);
}
