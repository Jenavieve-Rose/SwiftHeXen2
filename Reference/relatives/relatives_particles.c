// SPDX-License-Identifier: GPL-2.0-or-later
// translated/d_parta.c D_DrawParticle against d_part.c's C form (renamed Cref_D_DrawParticle by build.py),
// design doc T5.7: opaque particles against it directly, translucent ones (colour 256..511, blended through a
// transTable that returns its row, the particle's colour) against it with the colour less 256. Both write
// depth, so depth is compared too.
//
// Inputs avoid the documented QUIRKs of d_parta.c: the assembly forms 1/z and the projection in single
// precision where the C divides and adds 0.5 in double, so depths are powers of two from 8 to 256 and the
// view axes and offsets are dyadic: every value is exact in both. Depths stay well inside 16 bits (the
// assembly compares the low 16 bits of izi), no depth is a NaN, and colours are 0..255 plus a fraction (the
// assembly chops the float colour to an integer and reads bits 8..15 as the translucency flag).
#include "relatives.h"

#define CASES		300
#define PARTICLES	60

void Cref_D_DrawParticle (particle_t *pparticle);

static void set_vector (vec3_t vector, float x, float y, float z)
{
	vector[0] = x;
	vector[1] = y;
	vector[2] = z;
}

static void set_view (void)
{
	static const float	shrinks[] = {0.75f, 1.0f, 1.25f, 1.5f};

	set_vector (r_origin, 0, 0, 0);
	set_vector (r_ppn, 1, 0, 0);
	set_vector (r_pright, 0, -shrinks[Rel_Range (0, 3)], 0);
	set_vector (r_pup, 0, 0, shrinks[Rel_Range (0, 3)]);
	xcenter = 159.5f;
	ycenter = 99.5f;
	d_y_aspect_shift = Rel_Range (0, 1);
	d_pix_min = 1;
	d_pix_max = Rel_Range (2, 8);
	d_pix_shift = Rel_Range (7, 10);
	d_vrectx = 0;
	d_vrecty = 0;
	d_vrectright_particle = REL_WIDTH - d_pix_max;
	d_vrectbottom_particle = REL_HEIGHT - (d_pix_max << d_y_aspect_shift);
}

static void make_particle (particle_t *particle)
{
	int	depth = 8 << Rel_Range (0, 5);

	memset (particle, 0, sizeof (*particle));
	particle->org[0] = depth;
	particle->org[1] = Rel_Range (-1500, 1500) * (depth / 8);
	particle->org[2] = Rel_Range (-1000, 1000) * (depth / 8);
	particle->color = Rel_Range (0, 255) + Rel_Range (0, 3) * 0.25f;
}

int Rel_CheckParticles (void)
{
	rel_tally_t	opaque, translucent;
	particle_t	particles[PARTICLES], blended[PARTICLES];
	int			count, index;

	Rel_Seed (0x5eed0005);
	Rel_Start (&opaque, "D_DrawParticle (colours 0..255)", "d_part.c D_DrawParticle");
	Rel_Start (&translucent, "D_DrawParticle (colours 256..511)",
		"d_part.c D_DrawParticle, colour less 256, through a source-returning transTable");
	transTable = rel_source_table;
	for (count = 0 ; count < CASES ; count++)
	{
		set_view ();
		for (index = 0 ; index < PARTICLES ; index++)
		{
			make_particle (&particles[index]);
			blended[index] = particles[index];
			blended[index].color += 256;
		}
		Rel_FillStart (count & 1 ? -1 : 0);
		Rel_Begin ();
		for (index = 0 ; index < PARTICLES ; index++)
			D_DrawParticle (&particles[index]);
		Rel_KeepFirst ();
		Rel_Begin ();
		for (index = 0 ; index < PARTICLES ; index++)
			Cref_D_DrawParticle (&particles[index]);
		Rel_KeepSecond ();
		Rel_Compare (&opaque, false);
		Rel_Begin ();
		for (index = 0 ; index < PARTICLES ; index++)
			D_DrawParticle (&blended[index]);
		Rel_KeepFirst ();
		Rel_Compare (&translucent, false);
	}
	transTable = NULL;
	return Rel_Report (&opaque) + Rel_Report (&translucent);
}
