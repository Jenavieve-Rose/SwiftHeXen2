// SPDX-License-Identifier: GPL-2.0-or-later
// translated/d_spr8t.c D_SpriteDrawSpansT and d_spr8t2.c D_SpriteDrawSpansT2 against d_sprite.c's
// D_SpriteDrawSpans (design doc T5.7), through a mainTransTable that returns its row (the source texel), over
// a cleared depth buffer. The translucent drawers never write depth, so their depth buffer must be left as
// it was; every colour must be the opaque drawer's. Inputs avoid the documented QUIRKs of d_spr8t.c:
// - a span of one pixel tests bbextentt instead of 1/z (LNoSteps): no span here is one pixel long;
// - the last segment divides by its step count through a truncated reciprocal: segments end with 2, 3 or 5
//   pixels (steps 1, 2 or 4, exact reciprocals), or with 1 after a full segment (no division);
// - segment ends clamp to 2048 where the C clamps to 8, and the sums are in another order: the surface is
//   affine (1/z is 0.25 everywhere) with s and t moving a multiple of a quarter texel a pixel from 300 texels
//   in, so every value is exact and none is near a clamp;
// - the 8-pixel steps keep 3 more fraction bits than the C's (delta >> 3): with exact quarter-texel steps the
//   difference over 8 pixels divides by 8, so both land on the same texels;
// - the list ends at the first negative count rather than at -128: the list ends with -128.
#include "relatives.h"

#define CASES	400
#define TEXTURE	1024

static byte		texture[TEXTURE * TEXTURE];
static sspan_t	spans[48];

static void make_spans (void)
{
	static const int	short_counts[] = {2, 3, 5};
	static const int	last[] = {1, 2, 3, 5};
	int					count = Rel_Range (1, 40), index;

	for (index = 0 ; index < count ; index++)
	{
		spans[index].count = Rel_Range (0, 1) ? short_counts[Rel_Range (0, 2)] : 8 * Rel_Range (1, 6) + last[Rel_Range (0, 3)];
		spans[index].u = Rel_Range (0, REL_WIDTH - spans[index].count);
		spans[index].v = Rel_Range (0, REL_HEIGHT - 1);
	}
	spans[count].count = DS_SPAN_LIST_END;
}

static void set_gradients (void)
{
	static const float	steps[] = {-0.5f, -0.25f, 0.0f, 0.25f, 0.5f};

	d_ziorigin = 0.25f;
	d_zistepu = d_zistepv = 0.0f;
	d_sdivzorigin = d_tdivzorigin = 300.0f / 4.0f;
	d_sdivzstepu = steps[Rel_Range (0, 4)] / 4.0f;
	d_sdivzstepv = steps[Rel_Range (0, 4)] / 4.0f;
	d_tdivzstepu = steps[Rel_Range (0, 4)] / 4.0f;
	d_tdivzstepv = steps[Rel_Range (0, 4)] / 4.0f;
	sadjust = tadjust = 0;
	bbextents = bbextentt = (TEXTURE << 16) - 1;
	cacheblock = texture;
	cachewidth = TEXTURE;
}

int Rel_CheckSprites (void)
{
	rel_tally_t	translucent, mixed;
	int			count;

	Rel_Seed (0x5eed0004);
	for (count = 0 ; count < (int)sizeof (texture) ; count++)	// about one texel in eight is a hole (255)
		texture[count] = Rel_Range (0, 7) ? (byte)Rel_Next () : 255;
	Rel_Start (&translucent, "D_SpriteDrawSpansT", "d_sprite.c D_SpriteDrawSpans, through a source-returning table");
	Rel_Start (&mixed, "D_SpriteDrawSpansT2", "d_sprite.c D_SpriteDrawSpans, through a source-returning table");
	mainTransTable = rel_source_table;
	for (count = 0 ; count < CASES ; count++)
	{
		make_spans ();
		set_gradients ();
		Rel_FillStart (0);
		Rel_Begin (); D_SpriteDrawSpans (spans); Rel_KeepSecond ();
		Rel_Begin (); D_SpriteDrawSpansT (spans); Rel_KeepFirst ();
		Rel_Compare (&translucent, true);
		Rel_Begin (); D_SpriteDrawSpansT2 (spans); Rel_KeepFirst ();
		Rel_Compare (&mixed, true);
	}
	mainTransTable = NULL;
	return Rel_Report (&translucent) + Rel_Report (&mixed);
}
