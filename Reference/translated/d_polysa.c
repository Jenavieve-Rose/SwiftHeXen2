// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's d_polysa.asm (alias-model triangles) translated to scalar C by the SwiftHeXen2 project, routine for
// routine, in the assembly's order of operations (design doc D-10, chunk 5.2). The four draw-mode copies,
// d_polysa2.asm to d_polysa5.asm, differ only in the pixel rule, so the routines here take the rule as a
// parameter; d_polysa2.c to d_polysa5.c give each copy its public names.
//
// Where the assembly differs from the C in d_polyse.c, the difference is kept and commented. The renderer ran
// with the x87 in single precision (Sys_LowFPPrecision, single_cw); float arithmetic here is IEEE single
// precision rounded to nearest, like every other C path of the reference (design doc D-20). `fistp` under
// single_cw chops (a C cast); under ceil_cw it rounds up (ceilf).
//
// The reference compiles the C renderer with id386 off, so its callers prepare fractions in the low 16 bits
// and pointer steps in elements. The assembly kept fractions in the high 16 bits so that the carry flag moved
// the texture pointer; each routine converts at entry, which gives the same carries.
#include "quakedef.h"
#include "r_local.h"
#include "d_local.h"
#include "d_polysa.h"

#define SPAN_LIST_END	-999999
// d_polysa.asm's stack buffer: (DPS_MAXSPANS + 1 + cache-line slack) span packages.
#define SPAN_BUFFER_COUNT	(MAXHEIGHT + 1 + 1 + 1)

extern translated_spanpackage_t	*a_spans, *d_pedgespanpackage;
extern void		*acolormap;
extern byte		*d_pcolormap, *skintable[], *d_pdest, *d_ptex;
extern short	*d_pz;
extern byte		*mainTransTable, *transTable;
extern int		d_xdenom, r_p0[6], r_p1[6], r_p2[6];
extern int		a_sstepxfrac, a_tstepxfrac, r_lstepx, a_ststepxwhole;
extern int		r_sstepx, r_tstepx, r_lstepy, r_sstepy, r_tstepy, r_zistepx, r_zistepy;
extern int		d_aspancount, d_countextrastep;
extern int		d_sfrac, d_tfrac, d_light, d_zi;
extern int		d_ptexextrastep, d_sfracextrastep, d_tfracextrastep, d_lightextrastep, d_pdestextrastep;
extern int		d_lightbasestep, d_pdestbasestep, d_ptexbasestep, d_sfracbasestep, d_tfracbasestep;
extern int		d_ziextrastep, d_zibasestep, d_pzextrastep, d_pzbasestep;

void D_PolysetSetEdgeTable (void);
void D_RasterizeAliasPolySmooth (void);

// Where a pixel is drawn from. The draw-mode copies write the depth of a holey or transparent model at
// different moments on the two paths: before testing for a transparent texel when one point is plotted, after
// it in the span loop.
typedef enum { PLOT_POINT, PLOT_SPAN } plot_path_t;

static uint32_t rotate16 (uint32_t value)
{
	return (value >> 16) | (value << 16);
}

// The pixel rule of each file, after the depth test has passed. `shade` is the colormap row for the
// pixel's light; d_polysa5.asm (special translucency) reads no light.
static void plot (polyset_rule_t rule, plot_path_t path, byte *dest, short *pz, short z, byte texel, byte *shade)
{
	byte	color;

	switch (rule)
	{
	case POLYSET_OPAQUE:		// d_polysa.asm: LDraw, LDraw8, _L_PDFVert
		*pz = z;
		*dest = shade[texel];
		break;
	case POLYSET_TRANSLUCENT:	// d_polysa2.asm: color 0 is not drawn; the depth is not written (";rj2")
		if (!texel)
			break;
		*dest = mainTransTable[(shade[texel] << 8) + *dest];	// TranPatch1..11: mainTransTable
		break;
	case POLYSET_TRANSPARENT:	// d_polysa3.asm: `bt ax,0`: only texels with bit 0 set blend
	case POLYSET_HOLEY:			// d_polysa4.asm: color 0 is not drawn
		if (path == PLOT_POINT)
			*pz = z;
		if (!texel)
			break;
		if (path == PLOT_SPAN)
			*pz = z;
		color = shade[texel];
		if (rule == POLYSET_TRANSPARENT && (texel & 1))
			color = mainTransTable[(color << 8) + *dest];
		*dest = color;
		break;
	case POLYSET_SPECIAL:		// d_polysa5.asm: the texel itself, unlit, through transTable (TranPatch6)
		if (!texel)
			break;
		*dest = transTable[(texel << 8) + *dest];
		break;
	}
}

// d_polysa.asm: _D_PolysetDraw. Draws the one triangle r_affinetridesc.ptriangles points at (the loop over
// numtriangles is commented out in every copy; R_ALIAS.C calls once per triangle).
void Translated_PolysetDraw (polyset_rule_t rule)
{
	translated_spanpackage_t	spans[SPAN_BUFFER_COUNT];
	mtriangle_t					*ptri;
	finalvert_t					*index0, *index1, *index2;
	float						area;
	int							s0, s1, s2;

	a_spans = spans;
	if (!r_affinetridesc.drawtype)
	{
		Translated_DrawNonSubdiv ();	// `jz _D_DrawNonSubdiv`
		return;
	}
	ptri = r_affinetridesc.ptriangles;
	index0 = r_affinetridesc.pfinalverts + ptri->vertindex[0];
	index1 = r_affinetridesc.pfinalverts + ptri->vertindex[1];
	index2 = r_affinetridesc.pfinalverts + ptri->vertindex[2];

	// Llooptop: the facing test in floating point, stored and tested by its bits. `sub eax,080000001h;
	// jc Lskip` skips +0, -0 and every positive value: only a negative area is drawn.
	area = (float)(index0->v[1] - index1->v[1]) * (float)(index0->v[0] - index2->v[0]) -
		(float)(index0->v[1] - index2->v[1]) * (float)(index0->v[0] - index1->v[0]);
	d_pcolormap = (byte *)acolormap + (index0->v[4] & 0xFF00);
	if (!(area < 0))
		return;

	if (ptri->facesfront)
	{
		Translated_PolysetRecursiveTriangle (rule, index0->v, index1->v, index2->v);
		return;
	}
	// Lfacesback: a back-facing triangle's seam vertices read the right half of the skin.
	s0 = index0->v[2];
	s1 = index1->v[2];
	s2 = index2->v[2];
	if (index0->flags & ALIAS_ONSEAM)
		index0->v[2] += r_affinetridesc.seamfixupX16;
	if (index1->flags & ALIAS_ONSEAM)
		index1->v[2] += r_affinetridesc.seamfixupX16;
	if (index2->flags & ALIAS_ONSEAM)
		index2->v[2] += r_affinetridesc.seamfixupX16;
	Translated_PolysetRecursiveTriangle (rule, index0->v, index1->v, index2->v);
	index2->v[2] = s2;
	index1->v[2] = s1;
	index0->v[2] = s0;
}

static void copy_vertex (int *destination, const finalvert_t *vertex)
{
	int		i;

	for (i = 0 ; i < 6 ; i++)
		destination[i] = vertex->v[i];
}

// d_polysa.asm: _D_DrawNonSubdiv. Unlike d_polyse.c, it leaves the reciprocal of the area in d_xdenom as
// a float (`fdivr float_1`, `fstp _d_xdenom`), which _D_PolysetCalcGradients loads with `fld`.
void Translated_DrawNonSubdiv (void)
{
	mtriangle_t		*ptri;
	finalvert_t		*index0, *index1, *index2;
	int				area;
	float			reciprocal;

	ptri = r_affinetridesc.ptriangles;
	index0 = r_affinetridesc.pfinalverts + ptri->vertindex[0];
	index1 = r_affinetridesc.pfinalverts + ptri->vertindex[1];
	index2 = r_affinetridesc.pfinalverts + ptri->vertindex[2];

	// LNDLoop: `imul`, `sub`, `jns LNextTri`.
	area = (index0->v[1] - index1->v[1]) * (index0->v[0] - index2->v[0]) -
		(index0->v[1] - index2->v[1]) * (index0->v[0] - index1->v[0]);
	if (area >= 0)
		return;
	// `fild` is exact; the single-precision divide rounds once. Through double, the result rounds the same.
	reciprocal = (float)(1.0 / (double)area);

	copy_vertex (r_p0, index0);
	copy_vertex (r_p1, index1);
	copy_vertex (r_p2, index2);
	if (!ptri->facesfront)
	{	// LOnseamDone0..2
		if (index0->flags & ALIAS_ONSEAM)
			r_p0[2] += r_affinetridesc.seamfixupX16;
		if (index1->flags & ALIAS_ONSEAM)
			r_p1[2] += r_affinetridesc.seamfixupX16;
		if (index2->flags & ALIAS_ONSEAM)
			r_p2[2] += r_affinetridesc.seamfixupX16;
	}
	memcpy (&d_xdenom, &reciprocal, sizeof (reciprocal));	// LFacesFront: `fstp _d_xdenom`
	D_PolysetSetEdgeTable ();
	D_RasterizeAliasPolySmooth ();
}

// d_polysa.asm: _D_PolysetRecursiveTriangle. As d_polyse.c, but the depth test compares 16 bits
// (`cmp dx,word ptr[...]`, `jnge`).
void Translated_PolysetRecursiveTriangle (polyset_rule_t rule, int *lp1, int *lp2, int *lp3)
{
	int		*temp;
	int		d;
	int		new[6];
	short	z, *zbuf;

	d = lp2[0] - lp1[0];
	if (d < -1 || d > 1)
		goto split;
	d = lp2[1] - lp1[1];
	if (d < -1 || d > 1)
		goto split;
	d = lp3[0] - lp2[0];
	if (d < -1 || d > 1)
		goto split2;
	d = lp3[1] - lp2[1];
	if (d < -1 || d > 1)
		goto split2;
	d = lp1[0] - lp3[0];
	if (d < -1 || d > 1)
		goto split3;
	d = lp1[1] - lp3[1];
	if (d < -1 || d > 1)
		goto split3;
	return;			// LDone: the whole triangle is filled

split3:				// LSplit3
	temp = lp1;
	lp1 = lp3;
	lp3 = lp2;
	lp2 = temp;
	goto split;

split2:				// LSplit2
	temp = lp1;
	lp1 = lp2;
	lp2 = lp3;
	lp3 = temp;

split:				// LSplit: the light (new[4]) is never computed; d_pcolormap holds the triangle's
	new[2] = (lp1[2] + lp2[2]) >> 1;
	new[3] = (lp1[3] + lp2[3]) >> 1;
	new[5] = (lp1[5] + lp2[5]) >> 1;
	new[0] = (lp1[0] + lp2[0]) >> 1;
	new[1] = (lp1[1] + lp2[1]) >> 1;
	new[4] = 0;

	// Draw the point only when splitting a leading edge.
	if (lp2[1] > lp1[1])
		goto nodraw;
	if (lp2[1] == lp1[1] && lp2[0] < lp1[0])
		goto nodraw;

	// LDraw
	z = (short)(new[5] >> 16);
	zbuf = zspantable[new[1]] + new[0];
	if (z >= *zbuf)
		plot (rule, PLOT_POINT, d_viewbuffer + d_scantable[new[1]] + new[0], zbuf, z,
			skintable[new[3] >> 16][new[2] >> 16], d_pcolormap);

nodraw:				// LNoDraw
	Translated_PolysetRecursiveTriangle (rule, lp3, lp1, new);
	Translated_PolysetRecursiveTriangle (rule, lp3, new, lp2);
}

// d_polysa.asm: _L_PDFVert, one vertex. The coordinates are read with `shr` (unsigned) and the depth
// compares 16 bits.
static void draw_final_vert (polyset_rule_t rule, finalvert_t *fv)
{
	short	z, *zbuf;
	byte	texel;

	if (fv->v[0] >= r_refdef.vrectright || fv->v[1] >= r_refdef.vrectbottom)
		return;
	zbuf = zspantable[fv->v[1]] + fv->v[0];
	z = (short)((uint32_t)fv->v[5] >> 16);
	if (z < *zbuf)
		return;
	texel = skintable[(uint32_t)fv->v[3] >> 16][(uint32_t)fv->v[2] >> 16];
	plot (rule, PLOT_POINT, d_viewbuffer + d_scantable[fv->v[1]] + fv->v[0], zbuf, z, texel,
		(byte *)acolormap + (fv->v[4] & 0xFF00));
}

// d_polysa.asm: _D_PolysetDrawFinalVerts, HeXen II's three-vertex form.
void Translated_PolysetDrawFinalVerts (polyset_rule_t rule, finalvert_t *p1, finalvert_t *p2, finalvert_t *p3)
{
	draw_final_vert (rule, p1);
	draw_final_vert (rule, p2);
	draw_final_vert (rule, p3);
}

// d_polysa.asm: _D_PolysetCalcGradients. The x87 stack works out the same expressions as d_polyse.c, in the
// same order; only the reciprocal of the area comes in d_xdenom as a float (see Translated_DrawNonSubdiv),
// and the s and t fractions leave in the high 16 bits.
void Translated_PolysetCalcGradients (int skinwidth)
{
	float	xstepdenominv, ystepdenominv, t0, t1;
	float	p01_minus_p21, p11_minus_p21, p00_minus_p20, p10_minus_p20;

	memcpy (&xstepdenominv, &d_xdenom, sizeof (xstepdenominv));
	p00_minus_p20 = (float)(r_p0[0] - r_p2[0]);
	p01_minus_p21 = (float)(r_p0[1] - r_p2[1]);
	p10_minus_p20 = (float)(r_p1[0] - r_p2[0]);
	p11_minus_p21 = (float)(r_p1[1] - r_p2[1]);
	ystepdenominv = xstepdenominv * -1.0f;	// `fmul float_minus_1`

	// Light rounds up (`fldcw ceil_cw`), so positive steps are exaggerated and negative ones diminished.
	t0 = (float)(r_p0[4] - r_p2[4]);
	t1 = (float)(r_p1[4] - r_p2[4]);
	r_lstepy = (int)ceilf ((t1 * p00_minus_p20 - t0 * p10_minus_p20) * ystepdenominv);
	r_lstepx = (int)ceilf ((t1 * p01_minus_p21 - t0 * p11_minus_p21) * xstepdenominv);

	t0 = (float)(r_p0[2] - r_p2[2]);
	t1 = (float)(r_p1[2] - r_p2[2]);
	r_sstepy = (int)((t1 * p00_minus_p20 - t0 * p10_minus_p20) * ystepdenominv);
	r_sstepx = (int)((t1 * p01_minus_p21 - t0 * p11_minus_p21) * xstepdenominv);

	t0 = (float)(r_p0[3] - r_p2[3]);
	t1 = (float)(r_p1[3] - r_p2[3]);
	r_tstepy = (int)((t1 * p00_minus_p20 - t0 * p10_minus_p20) * ystepdenominv);
	r_tstepx = (int)((t1 * p01_minus_p21 - t0 * p11_minus_p21) * xstepdenominv);

	t0 = (float)(r_p0[5] - r_p2[5]);
	t1 = (float)(r_p1[5] - r_p2[5]);
	r_zistepx = (int)((t1 * p01_minus_p21 - t0 * p11_minus_p21) * xstepdenominv);
	r_zistepy = (int)((t1 * p00_minus_p20 - t0 * p10_minus_p20) * ystepdenominv);

	a_sstepxfrac = (int)((uint32_t)r_sstepx << 16);
	a_tstepxfrac = (int)((uint32_t)r_tstepx << 16);
	a_ststepxwhole = skinwidth * (r_tstepx >> 16) + (r_sstepx >> 16);
}

// d_polysa.asm: _D_PolysetScanLeftEdge. The s fraction shares ecx with the row count, the t fraction rides in
// the high half of edx, and each carries into the texture pointer (`adc ebx`, `jnc LSkip1`). The packages
// keep d_polyse.c's form (fraction in the low 16 bits), because D_RasterizeAliasPolySmooth writes some itself.
void Translated_PolysetScanLeftEdge (int height)
{
	translated_spanpackage_t	*package;
	uint32_t					sfrac, tfrac, count;
	uint64_t					sum;
	byte						*ptex;
	int							light, zi, error;

	sfrac = (uint32_t)d_sfrac << 16;
	tfrac = (uint32_t)d_tfrac << 16;
	count = (uint32_t)height & 0xFFFF;
	ptex = d_ptex;
	light = d_light;
	zi = d_zi;
	package = d_pedgespanpackage;
	do
	{	// LScanLoop
		package->ptex = ptex;
		package->pdest = d_pdest;
		package->pz = d_pz;
		package->count = d_aspancount;
		package->light = light;
		package->zi = zi;
		package->sfrac = (int)(sfrac >> 16);
		package->tfrac = (int)(tfrac >> 16);
		d_pedgespanpackage = ++package;

		error = errorterm + erroradjustup;
		if (error >= 0)
		{
			errorterm = error - erroradjustdown;
			d_pdest += d_pdestextrastep;
			d_pz += d_pzextrastep;
			sum = (uint64_t)sfrac + ((uint32_t)d_sfracextrastep << 16);
			sfrac = (uint32_t)sum;
			ptex += d_ptexextrastep + (int)(sum >> 32);
			d_aspancount += d_countextrastep;
			sum = (uint64_t)tfrac + ((uint32_t)d_tfracextrastep << 16);
			tfrac = (uint32_t)sum;
			if (sum >> 32)
				ptex += r_affinetridesc.skinwidth;
			light += d_lightextrastep;
			zi += d_ziextrastep;
		}
		else
		{	// LNoLeftEdgeTurnover
			errorterm = error;
			d_pdest += d_pdestbasestep;
			d_pz += d_pzbasestep;
			sum = (uint64_t)sfrac + ((uint32_t)d_sfracbasestep << 16);
			sfrac = (uint32_t)sum;
			ptex += d_ptexbasestep + (int)(sum >> 32);
			d_aspancount += ubasestep;
			sum = (uint64_t)tfrac + ((uint32_t)d_tfracbasestep << 16);
			tfrac = (uint32_t)sum;
			if (sum >> 32)
				ptex += r_affinetridesc.skinwidth;
			light += d_lightbasestep;
			zi += d_zibasestep;
		}
	} while (--count & 0xFFFF);		// `dec ecx`, `test ecx,0FFFFh`
}

// d_polysa.asm: LExactlyOneLong. A one-pixel span reads its package directly.
static void draw_single_pixel (polyset_rule_t rule, translated_spanpackage_t *package)
{
	short	z;

	z = (short)(rotate16 ((uint32_t)package->zi) & 0xFFFF);
	if (z < *package->pz)
		return;
	plot (rule, PLOT_SPAN, package->pdest, package->pz, z, *package->ptex,
		(byte *)acolormap + (package->light & 0xFF00));
}

// d_polysa.asm: LDrawLoop, LDraw8..LDraw1, entered part way (aff8entryvec_table) so the eight-pixel groups
// end on the span's last pixel. Three packed registers give results that d_polyse.c's C does not:
// - edx holds the t fraction in its high half and the light in its low half (`mov dx,[24+esi]`,
//   `mov cx,_r_lstepx`): the light wraps at 16 bits, and its carry adds 1 to the t fraction;
// - ebp holds 1/z rotated by 16 bits (`ror ebp,16`), stepped by `add`, `adc ebp,0`: a carry out of the
//   integer part adds 1 to the fraction, and the depth test compares the low 16 bits, signed;
// - ebx holds the s fraction in its high half; its carry and t's (`sbb eax,eax`, advancetable) step the texel.
static void draw_span (polyset_rule_t rule, translated_spanpackage_t *package, int count)
{
	uint32_t	tfrac_light, sfrac, zi, tstep, zistep;
	uint64_t	sum;
	byte		*pdest, *ptex;
	short		*pz, z;
	int			carry_t;

	tstep = ((uint32_t)a_tstepxfrac & 0xFFFF0000u) | ((uint32_t)r_lstepx & 0xFFFF);
	zistep = rotate16 ((uint32_t)r_zistepx);
	tfrac_light = ((uint32_t)package->tfrac << 16) | ((uint32_t)package->light & 0xFFFF);
	sfrac = (uint32_t)package->sfrac << 16;
	zi = rotate16 ((uint32_t)package->zi);
	pdest = package->pdest;
	pz = package->pz;
	ptex = package->ptex;
	do
	{
		z = (short)(zi & 0xFFFF);
		if (z >= *pz)	// `cmp bp,word ptr[ecx]`, `jl`
			plot (rule, PLOT_SPAN, pdest, pz, z, *ptex, (byte *)acolormap + (tfrac_light & 0xFF00));
		sum = (uint64_t)tfrac_light + tstep;
		tfrac_light = (uint32_t)sum;
		carry_t = (int)(sum >> 32);
		sum = (uint64_t)zi + zistep;
		zi = (uint32_t)sum + (uint32_t)(sum >> 32);
		sum = (uint64_t)sfrac + (uint32_t)a_sstepxfrac;
		sfrac = (uint32_t)sum;
		ptex += a_ststepxwhole + (carry_t ? r_affinetridesc.skinwidth : 0) + (int)(sum >> 32);
		pdest++;
		pz++;
	} while (--count);
}

// d_polysa.asm: _D_PolysetDrawSpans8. Steps the right edge as d_polyse.c does; a span of no pixels or fewer
// (`cmp eax,1`, `jl LNextSpan`) is skipped, and one of exactly one pixel takes LExactlyOneLong.
void Translated_PolysetDrawSpans8 (polyset_rule_t rule, translated_spanpackage_t *pspanpackage)
{
	int		count, error;

	do
	{	// LSpanLoop
		count = d_aspancount - pspanpackage->count;
		error = errorterm + erroradjustup;
		if (error >= 0)
		{
			errorterm = error - erroradjustdown;
			d_aspancount += d_countextrastep;
		}
		else
		{	// LNoTurnover
			errorterm = error;
			d_aspancount += ubasestep;
		}
		if (count == 1)
			draw_single_pixel (rule, pspanpackage);
		else if (count > 1)
			draw_span (rule, pspanpackage, count);
		pspanpackage++;	// LNextSpan
	} while (pspanpackage->count != SPAN_LIST_END);
}

// d_polysa.asm's public names.
void D_PolysetDraw (void) { Translated_PolysetDraw (POLYSET_OPAQUE); }
void D_DrawNonSubdiv (void) { Translated_DrawNonSubdiv (); }
void D_PolysetRecursiveTriangle (int *lp1, int *lp2, int *lp3)
{
	Translated_PolysetRecursiveTriangle (POLYSET_OPAQUE, lp1, lp2, lp3);
}
void D_PolysetDrawFinalVerts (finalvert_t *p1, finalvert_t *p2, finalvert_t *p3)
{
	Translated_PolysetDrawFinalVerts (POLYSET_OPAQUE, p1, p2, p3);
}
void D_PolysetCalcGradients (int skinwidth) { Translated_PolysetCalcGradients (skinwidth); }
void D_PolysetScanLeftEdge (int height) { Translated_PolysetScanLeftEdge (height); }
void D_PolysetDrawSpans8 (translated_spanpackage_t *pspanpackage)
{
	Translated_PolysetDrawSpans8 (POLYSET_OPAQUE, pspanpackage);
}
