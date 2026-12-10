// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's d_polysa2.asm (translucent models (DRF_TRANSLUCENT)) translated to scalar C by the SwiftHeXen2 project (design doc D-10,
// chunk 5.3). The file is d_polysa.asm with every name suffixed T and the pixel rule changed; the routines are
// translated once, in d_polysa.c, and this file gives them d_polysa2.asm's names.
//
// The pixel rule: A texel of colour 0 is not drawn; any other is lit through the colormap and blended with the screen through mainTransTable (colour row, screen column). The depth is tested but never written (Raven's ";rj2" lines).
// Where depth is written, single points (_D_PolysetRecursiveTriangleT, _L_PDFVertT) write it before the colour 0
// test and the span loop after it. See plot() in d_polysa.c.
#include "quakedef.h"
#include "r_local.h"
#include "d_local.h"
#include "d_polysa.h"

void D_PolysetDrawT (void) { Translated_PolysetDraw (POLYSET_TRANSLUCENT); }
void D_DrawNonSubdivT (void) { Translated_DrawNonSubdiv (); }
void D_PolysetRecursiveTriangleT (int *lp1, int *lp2, int *lp3)
{
	Translated_PolysetRecursiveTriangle (POLYSET_TRANSLUCENT, lp1, lp2, lp3);
}
void D_PolysetDrawFinalVertsT (finalvert_t *p1, finalvert_t *p2, finalvert_t *p3)
{
	Translated_PolysetDrawFinalVerts (POLYSET_TRANSLUCENT, p1, p2, p3);
}
void D_PolysetCalcGradientsT (int skinwidth) { Translated_PolysetCalcGradients (skinwidth); }
void D_PolysetScanLeftEdgeT (int height) { Translated_PolysetScanLeftEdge (height); }
void D_PolysetDrawSpans8T (translated_spanpackage_t *pspanpackage)
{
	Translated_PolysetDrawSpans8 (POLYSET_TRANSLUCENT, pspanpackage);
}
