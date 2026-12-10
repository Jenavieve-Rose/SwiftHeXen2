// SPDX-License-Identifier: GPL-2.0-or-later
// The translation comparison program's entry point and shared tools (see relatives.h).
#include "relatives.h"

rel_screen_t	rel_live, rel_start, rel_first, rel_second;
byte			rel_source_table[65536];
byte			rel_identity_colormap[64 * 256];

static uint32_t	rel_state = 1;

void Rel_Seed (uint32_t seed) { rel_state = seed ? seed : 1; }

uint32_t Rel_Next (void)
{
	rel_state ^= rel_state << 13;
	rel_state ^= rel_state >> 17;
	rel_state ^= rel_state << 5;
	return rel_state;
}

int Rel_Range (int low, int high) { return low + (int)(Rel_Next () % (uint32_t)(high - low + 1)); }

void Rel_UseLiveScreen (void)
{
	int	row;

	d_viewbuffer = rel_live.pixels;
	d_pzbuffer = rel_live.depth;
	screenwidth = REL_WIDTH;
	d_zwidth = REL_WIDTH;
	d_zrowbytes = REL_WIDTH * sizeof (short);
	for (row = 0 ; row < REL_HEIGHT ; row++)
	{
		d_scantable[row] = row * REL_WIDTH;
		zspantable[row] = rel_live.depth + row * REL_WIDTH;
	}
	r_refdef.vrectright = REL_WIDTH;
	r_refdef.vrectbottom = REL_HEIGHT;
}

void Rel_FillStart (int depth)
{
	int	index;

	for (index = 0 ; index < REL_PIXELS ; index++)
	{
		rel_start.pixels[index] = (byte)Rel_Next ();
		rel_start.depth[index] = (short)(depth >= 0 ? depth : Rel_Range (0, 32767));
	}
}

void Rel_Begin (void) { rel_live = rel_start; }
void Rel_KeepFirst (void) { rel_first = rel_live; }
void Rel_KeepSecond (void) { rel_second = rel_live; }

void Rel_Start (rel_tally_t *tally, const char *routine, const char *relative)
{
	memset (tally, 0, sizeof (*tally));
	tally->routine = routine;
	tally->relative = relative;
}

static void note (rel_tally_t *tally, const char *what, int index, long first, long second)
{
	if (!tally->differing)
		snprintf (tally->first, sizeof (tally->first), "case %d, %s index %d: %ld against %ld",
			tally->cases, what, index, first, second);
	tally->differing++;
}

void Rel_Compare (rel_tally_t *tally, qboolean depth_untouched)
{
	int		index;
	short	*depth = depth_untouched ? rel_start.depth : rel_second.depth;

	for (index = 0 ; index < REL_PIXELS ; index++)
	{
		if (rel_first.pixels[index] != rel_second.pixels[index])
			note (tally, "colour", index, rel_first.pixels[index], rel_second.pixels[index]);
		if (rel_first.depth[index] != depth[index])
			note (tally, depth_untouched ? "untouched depth" : "depth", index, rel_first.depth[index], depth[index]);
	}
	tally->compared += 2 * REL_PIXELS;
	tally->cases++;
}

void Rel_CompareBytes (rel_tally_t *tally, const char *what, const void *first, const void *second, int count)
{
	const byte	*a = first, *b = second;
	int			index;

	for (index = 0 ; index < count ; index++)
		if (a[index] != b[index])
			note (tally, what, index, a[index], b[index]);
	tally->compared += count;
}

void Rel_CompareInts (rel_tally_t *tally, const char *what, const int *first, const int *second, int count)
{
	int	index;

	for (index = 0 ; index < count ; index++)
		if (first[index] != second[index])
			note (tally, what, index, first[index], second[index]);
	tally->compared += count;
}

int Rel_Report (const rel_tally_t *tally)
{
	if (tally->differing)
	{
		printf ("DIFFERS\t%s\t%s\t%d cases, %ld of %ld indices differ; first: %s\n", tally->routine,
			tally->relative, tally->cases, tally->differing, tally->compared, tally->first);
		return 1;
	}
	printf ("match\t%s\t%s\t%d cases, %ld indices equal\n", tally->routine, tally->relative, tally->cases,
		tally->compared);
	return 0;
}

// With --fixture <path>, writes the translucent-writer fixture (relatives_fixture.c) instead of comparing.
int main (int argc, char **argv)
{
	int	index, failures = 0;

	setvbuf (stdout, NULL, _IOLBF, 0);
	for (index = 0 ; index < 65536 ; index++)
		rel_source_table[index] = (byte)(index >> 8);
	for (index = 0 ; index < 64 * 256 ; index++)
		rel_identity_colormap[index] = (byte)index;
	Rel_UseLiveScreen ();
	if (argc == 3 && !strcmp (argv[1], "--fixture"))
		return Rel_WriteTranslucentFixture (argv[2]);
	failures += Rel_CheckAlias ();
	failures += Rel_CheckAliasModes ();
	failures += Rel_CheckWorldSpans ();
	failures += Rel_CheckSprites ();
	failures += Rel_CheckParticles ();
	failures += Rel_CheckEdges ();
	return failures ? 1 : 0;
}
