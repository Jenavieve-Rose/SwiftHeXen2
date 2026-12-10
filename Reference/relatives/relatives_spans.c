// SPDX-License-Identifier: GPL-2.0-or-later
// The translucent world spans against their opaque relatives in d_scan.c (design doc T5.7):
// - translated/d_draw16t.c D_DrawSpans16T against D_DrawSpans8;
// - translated/d_draw.c D_DrawSingleZSpans against D_DrawZSpans;
// - translated/d_scana.c D_DrawTurbulent8TSpan and D_DrawTurbulent8TQuickSpan against D_DrawTurbulent8Span,
//   and Turbulent8 on a translucent surface (r_transwater) against Turbulent8 on an opaque one.
// The translucent writers blend through mainTransTable, which here returns its row (the source texel), over a
// cleared depth buffer, so they must draw what the opaque writers draw.
#include "relatives.h"

#define CASES			400
#define WORLD_TEXTURE	1024
#define LIQUID_TEXTURE	64

extern int		ZScanCount;
extern unsigned char	*r_turb_pbase, *r_turb_pdest;
extern fixed16_t		r_turb_s, r_turb_t, r_turb_sstep, r_turb_tstep;
extern int		*r_turb_turb;
extern int		r_turb_spancount;
extern cvar_t	r_transwater;
void D_DrawTurbulent8Span (void);
void D_DrawTurbulent8TSpan (void);
void D_DrawTurbulent8TQuickSpan (void);
void R_InitTurb (void);

static byte		world_texture[WORLD_TEXTURE * WORLD_TEXTURE];
static byte		liquid_texture[LIQUID_TEXTURE * LIQUID_TEXTURE];
static espan_t	spans[64];

// One span list: count spans at random places, each ending its last 16-pixel segment with 1, 2, 3, 5 or 9
// pixels, so the step count of that segment is 0, 1, 2, 4 or 8. D_DrawSpans16T divides the segment's
// difference by its step count through a truncated reciprocal (2^31/n): exact only for those counts, where
// D_DrawSpans8 divides exactly. (d_draw16t.c, LLastSegment.)
static espan_t *make_world_spans (void)
{
	static const int	last[] = {1, 2, 3, 5, 9};
	int					count = Rel_Range (1, 20), index;

	for (index = 0 ; index < count ; index++)
	{
		spans[index].count = 16 * Rel_Range (0, 4) + last[Rel_Range (0, 4)];
		spans[index].u = Rel_Range (0, REL_WIDTH - spans[index].count);
		spans[index].v = Rel_Range (0, REL_HEIGHT - 1);
		spans[index].pnext = index + 1 < count ? &spans[index + 1] : NULL;
	}
	return spans;
}

// An affine surface: 1/z is 0.25 everywhere, and s and t move by a multiple of a quarter texel a pixel, from
// 300 texels in. Every product and sum is exact in single precision, so the two drawers' different orders of
// addition and their 16- and 8-pixel corrections land on the same coordinates, and no coordinate comes
// near the clamps (D_DrawSpans16T clamps segment ends to 4096, D_DrawSpans8 to 8).
static void set_affine_gradients (void)
{
	static const float	steps[] = {-0.5f, -0.25f, 0.0f, 0.25f, 0.5f};

	d_ziorigin = 0.25f;
	d_zistepu = d_zistepv = 0.0f;
	d_sdivzorigin = 300.0f / 4.0f;
	d_tdivzorigin = 300.0f / 4.0f;
	d_sdivzstepu = steps[Rel_Range (0, 4)] / 4.0f;
	d_sdivzstepv = steps[Rel_Range (0, 4)] / 4.0f;
	d_tdivzstepu = steps[Rel_Range (0, 4)] / 4.0f;
	d_tdivzstepv = steps[Rel_Range (0, 4)] / 4.0f;
	sadjust = tadjust = 0;
	bbextents = bbextentt = (WORLD_TEXTURE << 16) - 1;
	cacheblock = world_texture;
	cachewidth = WORLD_TEXTURE;
}

static int check_textured (void)
{
	rel_tally_t	tally;
	int			count;
	espan_t		*list;

	Rel_Start (&tally, "D_DrawSpans16T", "d_scan.c D_DrawSpans8, affine, through a source-returning table");
	for (count = 0 ; count < (int)sizeof (world_texture) ; count++)
		world_texture[count] = (byte)Rel_Next ();
	mainTransTable = rel_source_table;
	for (count = 0 ; count < CASES ; count++)
	{
		list = make_world_spans ();
		set_affine_gradients ();
		Rel_FillStart (0);
		Rel_Begin (); D_DrawSpans16T (list); Rel_KeepFirst ();
		Rel_Begin (); D_DrawSpans8 (list); Rel_KeepSecond ();
		Rel_Compare (&tally, false);
	}
	return Rel_Report (&tally);
}

// D_DrawSingleZSpans against the depths D_DrawZSpans would write: a pixel is in front (flag 1) where the
// depth buffer holds no more than that depth. The gradients are dyadic and keep 1/z in 0.07..0.43, so both
// orders of addition are exact and the assembly's clamp above 0.5 never applies; the step across is never
// +0.0, whose path does not count its first hidden pixel.
static int check_depth_test (void)
{
	rel_tally_t	tally;
	espan_t		span;
	short		written[REL_WIDTH];
	byte		expected[REL_WIDTH];
	int			count, index, hidden, offset;

	Rel_Start (&tally, "D_DrawSingleZSpans", "d_scan.c D_DrawZSpans (the depths it would write)");
	for (count = 0 ; count < 4 * CASES ; count++)
	{
		d_ziorigin = 0.25f;
		do
			d_zistepu = Rel_Range (-4, 4) / 16384.0f;
		while (d_zistepu == 0.0f);
		d_zistepv = Rel_Range (-4, 4) / 8192.0f;
		span.count = Rel_Range (1, REL_WIDTH);
		span.u = Rel_Range (0, REL_WIDTH - span.count);
		span.v = Rel_Range (0, REL_HEIGHT - 1);
		span.pnext = NULL;
		offset = span.v * REL_WIDTH + span.u;
		Rel_FillStart (-1);
		for (index = 0 ; index < REL_PIXELS ; index++)
			rel_start.depth[index] = (short)Rel_Range (2000, 15000);
		Rel_Begin ();
		D_DrawZSpans (&span);
		memcpy (written, rel_live.depth + offset, span.count * sizeof (short));
		for (index = hidden = 0 ; index < span.count ; index++)
		{
			expected[span.count - 1 - index] = rel_start.depth[offset + index] <= written[index];
			hidden += !expected[span.count - 1 - index];
		}
		Rel_Begin ();
		D_DrawSingleZSpans (&span);
		Rel_CompareBytes (&tally, "scanList", scanList, expected, span.count);
		Rel_CompareInts (&tally, "ZScanCount", &ZScanCount, &hidden, 1);
		Rel_CompareBytes (&tally, "depth", rel_live.depth, rel_start.depth, sizeof (rel_live.depth));
		tally.cases++;
	}
	return Rel_Report (&tally);
}

// The turbulent span state Turbulent8 leaves for its span drawers.
typedef struct {
	fixed16_t	s, t, sstep, tstep;
	int			count, offset, phase;
} turbulent_span_t;

static void set_turbulent_span (const turbulent_span_t *span)
{
	r_turb_pbase = liquid_texture;
	r_turb_turb = sintable + span->phase;
	r_turb_s = span->s;
	r_turb_t = span->t;
	r_turb_sstep = span->sstep;
	r_turb_tstep = span->tstep;
	r_turb_spancount = span->count;
	r_turb_pdest = rel_live.pixels + span->offset;
}

// The span drawers on their own: every scanList flag 1 (a hidden pixel does not step s and t in
// D_DrawTurbulent8TSpan, a quirk the opaque drawer has no counterpart of).
static int check_turbulent_spans (void)
{
	rel_tally_t			quick, tested;
	turbulent_span_t	span;
	int					count;

	Rel_Start (&quick, "D_DrawTurbulent8TQuickSpan", "d_scan.c D_DrawTurbulent8Span, through a source-returning table");
	Rel_Start (&tested, "D_DrawTurbulent8TSpan", "d_scan.c D_DrawTurbulent8Span, every pixel in front");
	memset (scanList, 1, sizeof (scanList));
	for (count = 0 ; count < 4 * CASES ; count++)
	{
		span.s = Rel_Range (0, (CYCLE << 16) - 1);
		span.t = Rel_Range (0, (CYCLE << 16) - 1);
		span.sstep = Rel_Range (-4 << 16, 4 << 16);
		span.tstep = Rel_Range (-4 << 16, 4 << 16);
		span.count = Rel_Range (1, 16);
		span.offset = Rel_Range (0, REL_PIXELS - 16);
		span.phase = Rel_Range (0, CYCLE - 1);
		Rel_FillStart (0);
		Rel_Begin (); set_turbulent_span (&span); D_DrawTurbulent8TQuickSpan (); Rel_KeepFirst ();
		Rel_Begin (); set_turbulent_span (&span); D_DrawTurbulent8Span (); Rel_KeepSecond ();
		Rel_Compare (&quick, false);
		Rel_Begin (); set_turbulent_span (&span); D_DrawTurbulent8TSpan (); Rel_KeepFirst ();
		Rel_Compare (&tested, false);
	}
	return Rel_Report (&quick) + Rel_Report (&tested);
}

// Turbulent8 itself, the one C driver, on a translucent surface and on an opaque one: perspective gradients
// are fine here, since both draws step the same coordinates; the depth buffer is cleared, so every pixel is
// in front and the translucent draw takes D_DrawTurbulent8TQuickSpan.
static int check_turbulent (void)
{
	rel_tally_t	tally;
	surf_t		surface;
	int			count;

	Rel_Start (&tally, "Turbulent8 (r_transwater, SURF_TRANSLUCENT)", "d_scan.c Turbulent8 on an opaque surface");
	r_transwater.value = 1;
	memset (&surface, 0, sizeof (surface));
	for (count = 0 ; count < CASES ; count++)
	{
		surface.spans = make_world_spans ();
		cl.time = Rel_Range (0, 100000) / 64.0;
		cacheblock = liquid_texture;
		cachewidth = LIQUID_TEXTURE;
		d_ziorigin = Rel_Range (256, 4096) / 16384.0f;
		d_zistepu = Rel_Range (-8, 8) / 1048576.0f;
		d_zistepv = Rel_Range (-8, 8) / 1048576.0f;
		d_sdivzorigin = Rel_Range (0, 4096) / 256.0f;
		d_tdivzorigin = Rel_Range (0, 4096) / 256.0f;
		d_sdivzstepu = Rel_Range (-64, 64) / 4096.0f;
		d_sdivzstepv = Rel_Range (-64, 64) / 4096.0f;
		d_tdivzstepu = Rel_Range (-64, 64) / 4096.0f;
		d_tdivzstepv = Rel_Range (-64, 64) / 4096.0f;
		sadjust = Rel_Range (0, 32 << 16);
		tadjust = Rel_Range (0, 32 << 16);
		bbextents = bbextentt = (LIQUID_TEXTURE << 16) - 1;
		Rel_FillStart (0);
		surface.flags = SURF_TRANSLUCENT;
		Rel_Begin (); Turbulent8 (&surface); Rel_KeepFirst ();
		surface.flags = 0;
		Rel_Begin (); Turbulent8 (&surface); Rel_KeepSecond ();
		Rel_Compare (&tally, false);
	}
	return Rel_Report (&tally);
}

int Rel_CheckWorldSpans (void)
{
	int	failures, index;

	Rel_Seed (0x5eed0003);
	R_InitTurb ();
	for (index = 0 ; index < (int)sizeof (liquid_texture) ; index++)
		liquid_texture[index] = (byte)Rel_Next ();
	failures = check_textured ();
	failures += check_depth_test ();
	mainTransTable = rel_source_table;
	failures += check_turbulent_spans ();
	failures += check_turbulent ();
	mainTransTable = NULL;
	return failures;
}
