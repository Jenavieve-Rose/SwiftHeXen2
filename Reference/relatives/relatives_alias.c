// SPDX-License-Identifier: GPL-2.0-or-later
// translated/d_polysa.c's opaque routines against d_polyse.c's C forms (design doc T5.7).
//
// Inputs avoid the translation's documented differences (each a QUIRK or a "differs" comment in d_polysa.c):
// - the span loop packs the light in the low 16 bits of edx beside the t fraction, so a negative r_lstepx
//   (or a light that wraps 16 bits) carries 1 into the t fraction. Light here grows left to right (0 to 8
//   levels a pixel) from 0x0C00..0x2000, so r_lstepx >= 0 and the light stays below 0x4000;
// - 1/z is stepped rotated by 16 bits, so a negative integer step adds 1 to the fraction each pixel, and the
//   depth test compares 16 bits. Depth here grows left to right (r_zistepx >= 0) and stays in 1..32767;
// - a span of fewer than one pixel is skipped by the assembly but run by the C's do-while; the triangles
//   come from the shared edge walker, which never produces one;
// - D_PolysetDraw draws the one triangle r_affinetridesc.ptriangles names (R_ALIAS.C calls it per
//   triangle) where the C loops over numtriangles, so numtriangles is 1;
// - the C D_PolysetDrawFinalVerts is Quake's (an array and a count): it is called with the three vertices.
#include "relatives_alias.h"

#define CASES	400

static byte		rel_skin_storage[(REL_SKIN_HEIGHT + 16) * 256];
static byte		*const rel_skin_base = rel_skin_storage + 8 * 256;
byte			rel_colormap[64 * 256];
entity_t		rel_entity;
model_t			rel_model;

void Rel_SetSkin (qboolean holes_free)
{
	int	index;

	for (index = 0 ; index < (int)sizeof (rel_skin_storage) ; index++)
		rel_skin_storage[index] = holes_free ? (byte)Rel_Range (1, 255) : (byte)Rel_Next ();
	r_affinetridesc.pskin = rel_skin_base;
	r_affinetridesc.skinwidth = REL_SKIN_WIDTH;
	r_affinetridesc.skinheight = REL_SKIN_HEIGHT;
	r_affinetridesc.seamfixupX16 = (REL_SKIN_WIDTH / 2) << 16;
	D_PolysetUpdateTables ();
	Cref_D_PolysetUpdateTables ();
}

void Rel_SetMode (int drawflags, int modelflags)
{
	rel_entity.model = &rel_model;
	rel_entity.drawflags = drawflags;
	rel_model.flags = modelflags;
	currententity = &rel_entity;
}

static int area_of (const finalvert_t *v)
{
	return (v[0].v[1] - v[1].v[1]) * (v[0].v[0] - v[2].v[0]) - (v[0].v[0] - v[1].v[0]) * (v[0].v[1] - v[2].v[1]);
}

void Rel_MakeTriangle (rel_triangle_t *out, rel_depth_t depth)
{
	static const int	sizes[] = {2, 4, 12, 40, 120, 300};
	finalvert_t			swap;
	int					size, x0, y0, i, light, slope, zbase, zx, zy, flat;

	do
	{
		size = sizes[Rel_Range (0, 5)];
		x0 = Rel_Range (0, REL_WIDTH - 1);
		y0 = Rel_Range (0, REL_HEIGHT - 1);
		light = Rel_Range (0x0C00, 0x2000);
		slope = Rel_Range (0, 8);
		zbase = Rel_Range (8000, 14000);	// at most 31,800 at the far corner
		zx = Rel_Range (0, 40);
		zy = Rel_Range (-25, 25);
		flat = Rel_Range (1, 16000) << 16;	// two corners' sum stays below 2^31
		for (i = 0 ; i < 3 ; i++)
		{
			finalvert_t	*v = &out->verts[i];
			v->v[0] = Rel_Clamp (0, x0 + Rel_Range (-size, size), REL_WIDTH - 1);
			v->v[1] = Rel_Clamp (0, y0 + Rel_Range (-size, size), REL_HEIGHT - 1);
			v->v[2] = (Rel_Range (0, REL_SKIN_WIDTH / 2 - 1) << 16) | Rel_Range (0, 0xFFFF);
			v->v[3] = (Rel_Range (0, REL_SKIN_HEIGHT - 1) << 16) | Rel_Range (0, 0xFFFF);
			v->v[4] = light + slope * v->v[0];
			v->v[5] = depth == REL_FLAT_DEPTH ? flat
				: ((zbase + zx * v->v[0] + zy * v->v[1]) << 16) | Rel_Range (0, 0xFFFF);
			v->flags = Rel_Range (0, 1) ? ALIAS_ONSEAM : 0;
		}
	} while (area_of (out->verts) == 0);
	if (area_of (out->verts) > 0)
	{
		swap = out->verts[1];
		out->verts[1] = out->verts[2];
		out->verts[2] = swap;
	}
	out->triangle.facesfront = Rel_Range (0, 1);
	for (i = 0 ; i < 3 ; i++)
		out->triangle.vertindex[i] = out->triangle.stindex[i] = i;
}

void Rel_UseTriangle (rel_triangle_t *triangle, qboolean subdivides)
{
	r_affinetridesc.pfinalverts = triangle->verts;
	r_affinetridesc.ptriangles = &triangle->triangle;
	r_affinetridesc.numtriangles = 1;
	r_affinetridesc.drawtype = subdivides;
}

static void set_colormap (void)
{
	int	index;

	for (index = 0 ; index < 64 * 256 ; index++)
		rel_colormap[index] = (byte)Rel_Next ();
	acolormap = rel_colormap;
}

// D_PolysetDraw (both paths), D_DrawNonSubdiv and D_PolysetRecursiveTriangle on whole triangles.
static int check_triangles (void)
{
	translated_spanpackage_t	spans[2][REL_SPANS];
	rel_tally_t					draw, nonsubdiv, recursive;
	rel_triangle_t				triangle;
	int							count, failures = 0, lp[3][6], i;

	Rel_Start (&draw, "D_PolysetDraw", "d_polyse.c D_PolysetDraw (D_DrawSubdiv, D_DrawNonSubdiv)");
	Rel_Start (&nonsubdiv, "D_DrawNonSubdiv", "d_polyse.c D_DrawNonSubdiv");
	Rel_Start (&recursive, "D_PolysetRecursiveTriangle", "d_polyse.c D_PolysetRecursiveTriangle");
	Rel_SetMode (0, 0);
	for (count = 0 ; count < CASES ; count++)
	{
		Rel_MakeTriangle (&triangle, REL_VARYING);
		Rel_FillStart (count & 1 ? -1 : 0);
		Rel_UseTriangle (&triangle, count & 1);
		Rel_Begin (); D_PolysetDraw (); Rel_KeepFirst ();
		Rel_Begin (); Cref_D_PolysetDraw (); Rel_KeepSecond ();
		Rel_Compare (&draw, false);

		Rel_UseTriangle (&triangle, false);
		a_spans = spans[0];
		Cref_a_spans = spans[1];
		Rel_Begin (); D_DrawNonSubdiv (); Rel_KeepFirst ();
		Rel_Begin (); Cref_D_DrawNonSubdiv (); Rel_KeepSecond ();
		Rel_Compare (&nonsubdiv, false);

		for (i = 0 ; i < 3 ; i++)
			memcpy (lp[i], triangle.verts[i].v, sizeof (lp[i]));
		d_pcolormap = Cref_d_pcolormap = rel_colormap + (lp[0][4] & 0xFF00);
		Rel_Begin (); D_PolysetRecursiveTriangle (lp[0], lp[1], lp[2]); Rel_KeepFirst ();
		Rel_Begin (); Cref_D_PolysetRecursiveTriangle (lp[0], lp[1], lp[2]); Rel_KeepSecond ();
		Rel_Compare (&recursive, false);
	}
	failures += Rel_Report (&draw);
	failures += Rel_Report (&nonsubdiv);
	return failures + Rel_Report (&recursive);
}

// D_PolysetDrawFinalVerts: three points, some on the right and bottom limits, which are not drawn.
static int check_final_verts (void)
{
	rel_tally_t		tally;
	rel_triangle_t	triangle;
	int				count, i;

	Rel_Start (&tally, "D_PolysetDrawFinalVerts", "d_polyse.c D_PolysetDrawFinalVerts (Quake's, 3 vertices)");
	for (count = 0 ; count < CASES ; count++)
	{
		Rel_MakeTriangle (&triangle, REL_VARYING);
		for (i = 0 ; i < 3 ; i++)
		{
			if (Rel_Range (0, 3) == 0)
				triangle.verts[i].v[0] = REL_WIDTH;
			if (Rel_Range (0, 3) == 0)
				triangle.verts[i].v[1] = REL_HEIGHT;
			if (Rel_Range (0, 2) == 0)	// two points on one pixel: the second tests the first's depth
				triangle.verts[i] = triangle.verts[0];
		}
		Rel_FillStart (count & 1 ? -1 : 0);
		Rel_Begin (); D_PolysetDrawFinalVerts (&triangle.verts[0], &triangle.verts[1], &triangle.verts[2]);
		Rel_KeepFirst ();
		Rel_Begin (); Cref_D_PolysetDrawFinalVertsQuake (triangle.verts, 3); Rel_KeepSecond ();
		Rel_Compare (&tally, false);
	}
	return Rel_Report (&tally);
}

// D_PolysetCalcGradients: every gradient it leaves, the s and t fractions converted from the assembly's
// high 16 bits to the C's low 16. The translation reads the reciprocal of the area as a float in d_xdenom
// (its D_DrawNonSubdiv stores it so); the C reads the area.
static int check_gradients (void)
{
	rel_tally_t		tally;
	rel_triangle_t	triangle;
	int				count, i, area, ours[11], theirs[11];
	float			reciprocal;

	Rel_Start (&tally, "D_PolysetCalcGradients", "d_polyse.c D_PolysetCalcGradients");
	for (count = 0 ; count < 4 * CASES ; count++)
	{
		Rel_MakeTriangle (&triangle, REL_VARYING);
		for (i = 0 ; i < 6 ; i++)
		{
			r_p0[i] = Cref_r_p0[i] = triangle.verts[0].v[i];
			r_p1[i] = Cref_r_p1[i] = triangle.verts[1].v[i];
			r_p2[i] = Cref_r_p2[i] = triangle.verts[2].v[i];
		}
		area = area_of (triangle.verts);
		reciprocal = (float)(1.0 / (double)area);
		memcpy (&d_xdenom, &reciprocal, sizeof (reciprocal));
		Cref_d_xdenom = area;
		D_PolysetCalcGradients (REL_SKIN_WIDTH);
		Cref_D_PolysetCalcGradients (REL_SKIN_WIDTH);
		{
			int	mine[11] = {r_lstepx, r_lstepy, r_sstepx, r_sstepy, r_tstepx, r_tstepy, r_zistepx, r_zistepy,
				(int)((uint32_t)a_sstepxfrac >> 16), (int)((uint32_t)a_tstepxfrac >> 16), a_ststepxwhole};
			int	cref[11] = {Cref_r_lstepx, Cref_r_lstepy, Cref_r_sstepx, Cref_r_sstepy, Cref_r_tstepx,
				Cref_r_tstepy, Cref_r_zistepx, Cref_r_zistepy, Cref_a_sstepxfrac, Cref_a_tstepxfrac,
				Cref_a_ststepxwhole};
			memcpy (ours, mine, sizeof (ours));
			memcpy (theirs, cref, sizeof (theirs));
		}
		Rel_CompareInts (&tally, "gradient", ours, theirs, 11);
		tally.cases++;
	}
	return Rel_Report (&tally);
}

int Rel_CheckSpanRoutines (void);	// relatives_alias_spans.c

int Rel_CheckAlias (void)
{
	int	failures = 0;

	Rel_Seed (0x5eed0001);
	Rel_SetSkin (false);
	set_colormap ();
	failures += check_triangles ();
	failures += check_final_verts ();
	failures += check_gradients ();
	return failures + Rel_CheckSpanRoutines ();
}
