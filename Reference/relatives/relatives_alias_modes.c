// SPDX-License-Identifier: GPL-2.0-or-later
// The four draw-mode copies of the alias routines (d_polysa2.c to d_polysa5.c) against the opaque one
// (d_polysa.c), on inputs where they must draw the same thing:
// - skins and textures with no colour 0, which every mode but the opaque one leaves undrawn;
// - mainTransTable and transTable return their row (the source texel), so a blend draws the source;
// - the special mode (T5) blends the unlit texel, so it is compared with the opaque mode through a colormap
//   that returns the texel at every light level;
// - the translucent (T) and special (T5) modes never write depth: their triangles have one depth and are
//   drawn over a cleared depth buffer, so every pixel the opaque mode draws passes for them too (subdivision
//   can plot one pixel twice; at one depth the opaque mode draws the second as well), and their depth buffer
//   must be left as it was. The transparent (T2) and holey (T3) modes write depth like the opaque one and
//   are compared over generated depth.
#include "relatives_alias.h"

#define CASES	300

typedef struct {
	const char	*suffix;
	int			drawflags, modelflags;
	qboolean	writes_depth, unlit;
	void		(*draw) (void);
	void		(*final_verts) (finalvert_t *, finalvert_t *, finalvert_t *);
	void		(*recursive) (int *, int *, int *);
	void		(*spans) (translated_spanpackage_t *);
} rel_mode_t;

void D_PolysetDrawT (void); void D_PolysetDrawT2 (void); void D_PolysetDrawT3 (void); void D_PolysetDrawT5 (void);
void D_PolysetDrawFinalVertsT3 (finalvert_t *, finalvert_t *, finalvert_t *);
void D_PolysetDrawFinalVertsT5 (finalvert_t *, finalvert_t *, finalvert_t *);
void D_PolysetRecursiveTriangleT (int *, int *, int *); void D_PolysetRecursiveTriangleT2 (int *, int *, int *);
void D_PolysetRecursiveTriangleT3 (int *, int *, int *); void D_PolysetRecursiveTriangleT5 (int *, int *, int *);
void D_PolysetDrawSpans8T (translated_spanpackage_t *); void D_PolysetDrawSpans8T2 (translated_spanpackage_t *);
void D_PolysetDrawSpans8T3 (translated_spanpackage_t *); void D_PolysetDrawSpans8T5 (translated_spanpackage_t *);

static const rel_mode_t	modes[] = {
	{"T", DRF_TRANSLUCENT, 0, false, false, D_PolysetDrawT, D_PolysetDrawFinalVertsT,
		D_PolysetRecursiveTriangleT, D_PolysetDrawSpans8T},
	{"T2", 0, EF_TRANSPARENT, true, false, D_PolysetDrawT2, D_PolysetDrawFinalVertsT2,
		D_PolysetRecursiveTriangleT2, D_PolysetDrawSpans8T2},
	{"T3", 0, EF_HOLEY, true, false, D_PolysetDrawT3, D_PolysetDrawFinalVertsT3,
		D_PolysetRecursiveTriangleT3, D_PolysetDrawSpans8T3},
	{"T5", 0, EF_SPECIAL_TRANS, false, true, D_PolysetDrawT5, D_PolysetDrawFinalVertsT5,
		D_PolysetRecursiveTriangleT5, D_PolysetDrawSpans8T5},
};

// Draws with the mode's routine and with the opaque one, from the same start, and compares.
#define REL_BOTH_RUNS(tally, mode_call, opaque_call) do { \
	Rel_SetMode (mode->drawflags, mode->modelflags); \
	Rel_Begin (); mode_call; Rel_KeepFirst (); \
	Rel_SetMode (0, 0); \
	Rel_Begin (); opaque_call; Rel_KeepSecond (); \
	Rel_Compare (tally, !mode->writes_depth); } while (0)

static int check_mode (const rel_mode_t *mode)
{
	static translated_spanpackage_t	packages[REL_SPANS];
	rel_tally_t						draw, final_verts, recursive, spans;
	rel_triangle_t					triangle;
	char							names[4][64];
	int								count, lp[3][6], i;

	snprintf (names[0], 64, "D_PolysetDraw%s", mode->suffix);
	snprintf (names[1], 64, "D_PolysetDrawFinalVerts%s", mode->suffix);
	snprintf (names[2], 64, "D_PolysetRecursiveTriangle%s", mode->suffix);
	snprintf (names[3], 64, "D_PolysetDrawSpans8%s", mode->suffix);
	Rel_Start (&draw, names[0], "D_PolysetDraw (both paths) through a source-returning table");
	Rel_Start (&final_verts, names[1], "D_PolysetDrawFinalVerts through a source-returning table");
	Rel_Start (&recursive, names[2], "D_PolysetRecursiveTriangle through a source-returning table");
	Rel_Start (&spans, names[3], "D_PolysetDrawSpans8 through a source-returning table");
	mainTransTable = transTable = rel_source_table;
	acolormap = mode->unlit ? rel_identity_colormap : rel_colormap;
	for (count = 0 ; count < CASES ; count++)
	{
		Rel_SetSkin (true);
		Rel_MakeTriangle (&triangle, mode->writes_depth ? REL_VARYING : REL_FLAT_DEPTH);
		Rel_FillStart (mode->writes_depth ? -1 : 0);
		Rel_UseTriangle (&triangle, count & 1);
		REL_BOTH_RUNS (&draw, mode->draw (), D_PolysetDraw ());

		REL_BOTH_RUNS (&final_verts,
			mode->final_verts (&triangle.verts[0], &triangle.verts[1], &triangle.verts[2]),
			D_PolysetDrawFinalVerts (&triangle.verts[0], &triangle.verts[1], &triangle.verts[2]));

		for (i = 0 ; i < 3 ; i++)
			memcpy (lp[i], triangle.verts[i].v, sizeof (lp[i]));
		d_pcolormap = (byte *)acolormap + (lp[0][4] & 0xFF00);
		REL_BOTH_RUNS (&recursive, mode->recursive (lp[0], lp[1], lp[2]),
			D_PolysetRecursiveTriangle (lp[0], lp[1], lp[2]));

		Rel_FillSpanTexture (true);
		Rel_MakePackages (packages);
		Rel_SetSpanSteps ();
		Rel_FillStart (mode->writes_depth ? -1 : 0);
		REL_BOTH_RUNS (&spans, (d_aspancount = 0, errorterm = -1, mode->spans (packages)),
			(d_aspancount = 0, errorterm = -1, D_PolysetDrawSpans8 (packages)));
	}
	return Rel_Report (&draw) + Rel_Report (&final_verts) + Rel_Report (&recursive) + Rel_Report (&spans);
}

int Rel_CheckAliasModes (void)
{
	int	failures = 0, index;

	Rel_Seed (0x5eed0002);
	for (index = 0 ; index < (int)(sizeof (modes) / sizeof (modes[0])) ; index++)
		failures += check_mode (&modes[index]);
	mainTransTable = transTable = NULL;
	return failures;
}
