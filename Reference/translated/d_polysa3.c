// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's d_polysa3.asm (transparent models (EF_TRANSPARENT)) translated to scalar C by the SwiftHeXen2 project (design doc D-10,
// chunk 5.3). The file is d_polysa.asm with every name suffixed T2 and the pixel rule changed; the routines are
// translated once, in d_polysa.c, and this file gives them d_polysa3.asm's names.
//
// The pixel rule: A texel of colour 0 is not drawn; any other writes its depth, and is lit through the colormap. An odd texel (`bt ax,0`) is then blended with the screen through mainTransTable; an even one is written as it is.
// Where depth is written, single points (_D_PolysetRecursiveTriangleT2, _L_PDFVertT2) write it before the colour 0
// test and the span loop after it. See plot() in d_polysa.c.
#include "quakedef.h"
#include "r_local.h"
#include "d_local.h"
#include "d_polysa.h"

void D_PolysetDrawT2 (void) { Translated_PolysetDraw (POLYSET_TRANSPARENT); }
void D_DrawNonSubdivT2 (void) { Translated_DrawNonSubdiv (); }
void D_PolysetRecursiveTriangleT2 (int *lp1, int *lp2, int *lp3)
{
	Translated_PolysetRecursiveTriangle (POLYSET_TRANSPARENT, lp1, lp2, lp3);
}
void D_PolysetDrawFinalVertsT2 (finalvert_t *p1, finalvert_t *p2, finalvert_t *p3)
{
	Translated_PolysetDrawFinalVerts (POLYSET_TRANSPARENT, p1, p2, p3);
}
void D_PolysetCalcGradientsT2 (int skinwidth) { Translated_PolysetCalcGradients (skinwidth); }
void D_PolysetScanLeftEdgeT2 (int height) { Translated_PolysetScanLeftEdge (height); }
void D_PolysetDrawSpans8T2 (translated_spanpackage_t *pspanpackage)
{
	Translated_PolysetDrawSpans8 (POLYSET_TRANSPARENT, pspanpackage);
}
