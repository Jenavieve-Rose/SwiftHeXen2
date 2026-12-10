// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's d_polysa5.asm (special translucent models (EF_SPECIAL_TRANS)) translated to scalar C by the SwiftHeXen2 project (design doc D-10,
// chunk 5.3). The file is d_polysa.asm with every name suffixed T5 and the pixel rule changed; the routines are
// translated once, in d_polysa.c, and this file gives them d_polysa5.asm's names.
//
// The pixel rule: A texel of colour 0 is not drawn; any other is not lit: the texel and the screen pixel index transTable (texel row, screen column). The depth is tested but never written.
// Where depth is written, single points (_D_PolysetRecursiveTriangleT5, _L_PDFVertT5) write it before the colour 0
// test and the span loop after it. See plot() in d_polysa.c.
#include "quakedef.h"
#include "r_local.h"
#include "d_local.h"
#include "d_polysa.h"

void D_PolysetDrawT5 (void) { Translated_PolysetDraw (POLYSET_SPECIAL); }
void D_DrawNonSubdivT5 (void) { Translated_DrawNonSubdiv (); }
void D_PolysetRecursiveTriangleT5 (int *lp1, int *lp2, int *lp3)
{
	Translated_PolysetRecursiveTriangle (POLYSET_SPECIAL, lp1, lp2, lp3);
}
void D_PolysetDrawFinalVertsT5 (finalvert_t *p1, finalvert_t *p2, finalvert_t *p3)
{
	Translated_PolysetDrawFinalVerts (POLYSET_SPECIAL, p1, p2, p3);
}
void D_PolysetCalcGradientsT5 (int skinwidth) { Translated_PolysetCalcGradients (skinwidth); }
void D_PolysetScanLeftEdgeT5 (int height) { Translated_PolysetScanLeftEdge (height); }
void D_PolysetDrawSpans8T5 (translated_spanpackage_t *pspanpackage)
{
	Translated_PolysetDrawSpans8 (POLYSET_SPECIAL, pspanpackage);
}
