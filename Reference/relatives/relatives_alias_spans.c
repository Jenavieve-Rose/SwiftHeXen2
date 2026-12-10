// SPDX-License-Identifier: GPL-2.0-or-later
// translated/d_polysa.c's left-edge walker and span drawer against d_polyse.c's, on generated inputs.
// The light and depth steps across a span are non-negative and stay inside 16 bits (see relatives_alias.c);
// edge walks are at most MAXHEIGHT rows, so the assembly's 16-bit row count does not wrap.
#include "relatives_alias.h"

#define CASES		400
#define TEXTURE		256

static byte	texture[TEXTURE * TEXTURE];

// The inputs D_RasterizeAliasPolySmooth leaves for D_PolysetScanLeftEdge, in d_polyse.c's form (fractions in
// the low 16 bits), set for both copies.
static void set_left_edge_inputs (int height)
{
	int	down = Rel_Range (height, height + 60);

#define BOTH(name, value) (name = Cref_##name = (value))
	BOTH (d_pdest, rel_live.pixels + Rel_Range (0, 1000));
	BOTH (d_pz, rel_live.depth + Rel_Range (0, 1000));
	BOTH (d_ptex, texture + Rel_Range (0, 1000));
	BOTH (d_aspancount, Rel_Range (-300, 300));
	BOTH (d_sfrac, Rel_Range (0, 0xFFFF));
	BOTH (d_tfrac, Rel_Range (0, 0xFFFF));
	BOTH (d_light, Rel_Range (0, 0x3FFF));
	BOTH (d_zi, (int)Rel_Next ());
	BOTH (d_pdestbasestep, Rel_Range (-330, 330));
	BOTH (d_pdestextrastep, d_pdestbasestep + 1);
	BOTH (d_pzbasestep, Rel_Range (-330, 330));
	BOTH (d_pzextrastep, d_pzbasestep + 1);
	BOTH (d_ptexbasestep, Rel_Range (-300, 300));
	BOTH (d_ptexextrastep, Rel_Range (-300, 300));
	BOTH (d_sfracbasestep, Rel_Range (0, 0xFFFF));
	BOTH (d_sfracextrastep, Rel_Range (0, 0xFFFF));
	BOTH (d_tfracbasestep, Rel_Range (0, 0xFFFF));
	BOTH (d_tfracextrastep, Rel_Range (0, 0xFFFF));
	BOTH (d_lightbasestep, Rel_Range (-600, 600));
	BOTH (d_lightextrastep, Rel_Range (-600, 600));
	BOTH (d_zibasestep, (int)Rel_Next () >> 8);
	BOTH (d_ziextrastep, (int)Rel_Next () >> 8);
	BOTH (d_countextrastep, Rel_Range (-3, 3));
#undef BOTH
	ubasestep = Rel_Range (-3, 3);
	erroradjustdown = down;
	erroradjustup = Rel_Range (0, down - 1);
	errorterm = -1;
}

// A span package as offsets, so the two runs' pointers compare.
static void package_fields (const translated_spanpackage_t *package, int *out)
{
	out[0] = (int)((byte *)package->pdest - rel_live.pixels);
	out[1] = (int)(package->pz - rel_live.depth);
	out[2] = package->count;
	out[3] = (int)(package->ptex - texture);
	out[4] = package->sfrac;
	out[5] = package->tfrac;
	out[6] = package->light;
	out[7] = package->zi;
}

// D_PolysetScanLeftEdge: the packages it writes, field for field, and the edge state it leaves.
static int check_left_edge (void)
{
	static translated_spanpackage_t	packages[2][REL_SPANS];
	rel_tally_t						tally;
	int								count, height, row, first[8], second[8], after[2][4];

	Rel_Start (&tally, "D_PolysetScanLeftEdge", "d_polyse.c D_PolysetScanLeftEdge");
	r_affinetridesc.skinwidth = TEXTURE;
	for (count = 0 ; count < CASES ; count++)
	{
		height = Rel_Range (1, MAXHEIGHT);
		memset (packages, 0, sizeof (packages));
		set_left_edge_inputs (height);
		d_pedgespanpackage = packages[0];
		D_PolysetScanLeftEdge (height);
		after[0][0] = (int)(d_pdest - rel_live.pixels);
		after[0][1] = (int)(d_pz - rel_live.depth);
		after[0][2] = d_aspancount;
		after[0][3] = errorterm;
		errorterm = -1;
		Cref_d_pedgespanpackage = packages[1];
		Cref_D_PolysetScanLeftEdge (height);
		after[1][0] = (int)(Cref_d_pdest - rel_live.pixels);
		after[1][1] = (int)(Cref_d_pz - rel_live.depth);
		after[1][2] = Cref_d_aspancount;
		after[1][3] = errorterm;
		for (row = 0 ; row < REL_SPANS ; row++)
		{
			package_fields (&packages[0][row], first);
			package_fields (&packages[1][row], second);
			Rel_CompareInts (&tally, "package field", first, second, 8);
		}
		Rel_CompareInts (&tally, "edge state", after[0], after[1], 4);
		tally.cases++;
	}
	return Rel_Report (&tally);
}

// Span packages for one triangle-like shape: each row starts at x and is width pixels long, which the right
// edge's walk (d_aspancount, ubasestep and the error term, as D_RasterizeAliasPolySmooth sets them up) turns
// back into the width.
int Rel_MakePackages (translated_spanpackage_t *packages)
{
	int	rows = Rel_Range (1, 120), top = Rel_Range (0, REL_HEIGHT - rows), row, x, width, aspancount = 0;
	int	error = -1, up, down;

	ubasestep = Rel_Range (-2, 2);
	down = Rel_Range (1, 40);
	up = Rel_Range (0, down - 1);
	for (row = 0 ; row < rows ; row++)
	{
		width = Rel_Range (1, 100);
		x = Rel_Range (0, REL_WIDTH - width);
		packages[row].pdest = rel_live.pixels + (top + row) * REL_WIDTH + x;
		packages[row].pz = rel_live.depth + (top + row) * REL_WIDTH + x;
		packages[row].count = aspancount - width;
		packages[row].ptex = texture + (TEXTURE / 2 + Rel_Range (-20, 20)) * TEXTURE + TEXTURE / 2 + Rel_Range (-20, 20);
		packages[row].sfrac = Rel_Range (0, 0xFFFF);
		packages[row].tfrac = Rel_Range (0, 0xFFFF);
		packages[row].light = Rel_Range (0x0400, 0x2000);
		packages[row].zi = (Rel_Range (5000, 15000) << 16) | Rel_Range (0, 0xFFFF);
		error += up;
		if (error >= 0)
		{
			aspancount += ubasestep + 1;
			error -= down;
		}
		else
			aspancount += ubasestep;
	}
	packages[rows].count = -999999;
	erroradjustup = up;
	erroradjustdown = down;
	d_countextrastep = Cref_d_countextrastep = ubasestep + 1;
	return rows;
}

// The steps across a span, in each copy's form: the translation's fractions in the high 16 bits.
void Rel_SetSpanSteps (void)
{
	int	sstep = Rel_Range (-0x8000, 0x8000), tstep = Rel_Range (-0x8000, 0x8000);

	r_sstepx = Cref_r_sstepx = sstep;
	r_tstepx = Cref_r_tstepx = tstep;
	a_sstepxfrac = (int)((uint32_t)sstep << 16);
	a_tstepxfrac = (int)((uint32_t)tstep << 16);
	Cref_a_sstepxfrac = sstep & 0xFFFF;
	Cref_a_tstepxfrac = tstep & 0xFFFF;
	a_ststepxwhole = Cref_a_ststepxwhole = TEXTURE * (tstep >> 16) + (sstep >> 16);
	r_lstepx = Cref_r_lstepx = Rel_Range (0, 16);
	r_zistepx = Cref_r_zistepx = Rel_Range (0, 40 << 16);
}

void Rel_FillSpanTexture (qboolean holes_free)
{
	int	index;

	for (index = 0 ; index < (int)sizeof (texture) ; index++)
		texture[index] = holes_free ? (byte)Rel_Range (1, 255) : (byte)Rel_Next ();
	r_affinetridesc.skinwidth = TEXTURE;
}

// D_PolysetDrawSpans8 on generated packages, over generated or cleared depth.
static int check_spans (void)
{
	static translated_spanpackage_t	packages[REL_SPANS];
	rel_tally_t						tally;
	int								count;

	Rel_Start (&tally, "D_PolysetDrawSpans8", "d_polyse.c D_PolysetDrawSpans8");
	Rel_FillSpanTexture (false);
	for (count = 0 ; count < CASES ; count++)
	{
		Rel_MakePackages (packages);
		Rel_SetSpanSteps ();
		Rel_FillStart (count & 1 ? -1 : 0);
		Rel_Begin ();
		d_aspancount = 0;
		errorterm = -1;
		D_PolysetDrawSpans8 (packages);
		Rel_KeepFirst ();
		Rel_Begin ();
		Cref_d_aspancount = 0;
		errorterm = -1;
		Cref_D_PolysetDrawSpans8 (packages);
		Rel_KeepSecond ();
		Rel_Compare (&tally, false);
	}
	return Rel_Report (&tally);
}

int Rel_CheckSpanRoutines (void)
{
	int	failures = check_left_edge ();

	failures += check_spans ();
	Rel_SetSkin (false);
	return failures;
}
