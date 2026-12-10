// SPDX-License-Identifier: GPL-2.0-or-later
// The translucent-writer fixture (design doc T5.2): every translucent writer of translated/ drawn over a known
// screen through synthetic 64 KB tint tables, its inputs and the indices it changed written to one file.
// Engine/Tests/HexenSoftwareRendererTests/TranslucentWriterTests.swift draws the same inputs with the Swift
// renderer and expects every index of colour and depth to equal the C's. verify_translations.py --pin writes
// the committed copy; without --pin it checks that a fresh one is byte for byte the same.
//
// The background, the depth buffer, the alias colormap and both tint tables are formulas (fixture_* below), repeated by the Swift
// test, so the file holds only inputs and changes. The inputs are seeded and deliberately not tidy: unlike the
// relatives checks, these compare the Swift renderer with the translation quirk for quirk, so perspective
// spans, partly hidden spans, clamps and a +0.0 depth step are all welcome. Texture reads stay inside the
// textures (the clamps keep them there; alias skins have zeroed padding, which the Swift reads as 0).
//
// File layout, little-endian: "T52F", int32 record count, then each record: int32 kind (fixture_kind_t),
// int32 input byte count, the inputs, int32 run count, and each run of changed indices: int32 first index,
// int32 length, the colours (uint8 each), the depths (int16 each).
#include "relatives_alias.h"

typedef enum {
	FIXTURE_TEXTURED = 1,	// D_DrawSpans16T
	FIXTURE_TURBULENT,		// Turbulent8 on a SURF_TRANSLUCENT surface with r_transwater 1
	FIXTURE_SPRITE,			// D_SpriteDrawSpansT
	FIXTURE_PARTICLES,		// D_DrawParticle, colours with bits 8..15 set and clear
	FIXTURE_ALIAS_TRANSLUCENT,	// D_PolysetDrawT (DRF_TRANSLUCENT)
	FIXTURE_ALIAS_SPECIAL	// D_PolysetDrawT5 (EF_SPECIAL_TRANS)
} fixture_kind_t;

#define RECORDS_PER_KIND	6
#define SPANS				40
#define PARTICLES			200
#define ALIAS_RECORDS		2
#define TRIANGLES			40
#define ALIAS_EXTENT		48	// the widest triangle kept, in pixels

extern cvar_t	r_transwater;
void R_InitTurb (void);
void D_PolysetDrawT (void);
void D_PolysetDrawT5 (void);

static byte		main_table[65536], model_table[65536];
static byte		input[1 << 20];
static int		input_size;
static FILE		*output;

// The formulas the Swift test repeats: a multiplicative hash's top byte.
static byte fixture_hash (uint32_t value, uint32_t key) { return (byte)((value * key) >> 24); }

static void fill_background (void)
{
	int	index, x, y;

	for (index = 0 ; index < REL_PIXELS ; index++)
	{
		x = index % REL_WIDTH;
		y = index / REL_WIDTH;
		rel_start.pixels[index] = fixture_hash ((uint32_t)index, 0x9E3779B1u);
		rel_start.depth[index] = (short)(x < REL_WIDTH / 2 ? 0 : 3000 + y * 50 + (x * 7) % 300);
	}
	for (index = 0 ; index < 64 * 256 ; index++)
		rel_colormap[index] = fixture_hash ((uint32_t)index ^ 0x5151u, 0xC2B2AE3Du);
	for (index = 0 ; index < 65536 ; index++)
	{
		main_table[index] = fixture_hash ((uint32_t)index ^ 0x1234u, 0x9E3779B1u);
		model_table[index] = fixture_hash ((uint32_t)index ^ 0x9E37u, 0x85EBCA77u);
	}
	mainTransTable = main_table;
	transTable = model_table;
}

static void put (const void *bytes, int count)
{
	memcpy (input + input_size, bytes, count);
	input_size += count;
}

static void put_int (int value) { put (&value, 4); }
static void put_float (float value) { put (&value, 4); }

static qboolean changed (int index)
{
	return rel_live.pixels[index] != rel_start.pixels[index] || rel_live.depth[index] != rel_start.depth[index];
}

// Writes the record: its inputs, then every run of indices the draw changed from the background.
static void write_record (fixture_kind_t kind)
{
	int	index, start, length, runs = 0;

	fwrite (&kind, 4, 1, output);
	fwrite (&input_size, 4, 1, output);
	fwrite (input, 1, input_size, output);
	for (index = 0 ; index < REL_PIXELS ; index++)
		runs += changed (index) && (index == 0 || !changed (index - 1));
	fwrite (&runs, 4, 1, output);
	for (start = 0 ; start < REL_PIXELS ; start += length)
	{
		for (length = 1 ; start + length < REL_PIXELS && changed (start + length) == changed (start) ; length++)
			;
		if (!changed (start))
			continue;
		fwrite (&start, 4, 1, output);
		fwrite (&length, 4, 1, output);
		fwrite (rel_live.pixels + start, 1, length, output);
		fwrite (rel_live.depth + start, 2, length, output);
	}
}

// A texture, its gradients and a span list, as both world writers read them.
static void put_surface (int width, int height, int holes, float depth_step)
{
	static byte	texture[128 * 128];
	int			index;

	for (index = 0 ; index < width * height ; index++)
		texture[index] = holes && !Rel_Range (0, 7) ? 255 : (byte)Rel_Next ();
	cacheblock = texture;
	cachewidth = width;
	d_ziorigin = Rel_Range (400, 9000) / 32768.0f;
	d_zistepu = depth_step;
	d_zistepv = Rel_Range (-60, 60) / 1048576.0f;
	d_sdivzorigin = d_ziorigin * Rel_Range (0, width * 8) / 8.0f;
	d_tdivzorigin = d_ziorigin * Rel_Range (0, height * 8) / 8.0f;
	d_sdivzstepu = d_ziorigin * Rel_Range (-160, 160) / 1024.0f;
	d_sdivzstepv = d_ziorigin * Rel_Range (-160, 160) / 1024.0f;
	d_tdivzstepu = d_ziorigin * Rel_Range (-160, 160) / 1024.0f;
	d_tdivzstepv = d_ziorigin * Rel_Range (-160, 160) / 1024.0f;
	sadjust = Rel_Range (-4 << 16, 4 << 16);
	tadjust = Rel_Range (-4 << 16, 4 << 16);
	bbextents = (width << 16) - 1;
	bbextentt = (height << 16) - 1;
	put_int (width);
	put_int (height);
	put (texture, width * height);
	put_float (d_sdivzstepu); put_float (d_tdivzstepu); put_float (d_sdivzstepv); put_float (d_tdivzstepv);
	put_float (d_sdivzorigin); put_float (d_tdivzorigin);
	put_float (d_zistepu); put_float (d_zistepv); put_float (d_ziorigin);
	put_int (sadjust); put_int (tadjust); put_int (bbextents); put_int (bbextentt);
}

// Spans anywhere on screen, so some lie over the cleared half of the depth buffer and some over the rest.
static void make_spans (espan_t *spans, int count)
{
	int	index;

	put_int (count);
	for (index = 0 ; index < count ; index++)
	{
		spans[index].count = Rel_Range (1, 80);
		spans[index].u = Rel_Range (0, REL_WIDTH - spans[index].count);
		spans[index].v = Rel_Range (0, REL_HEIGHT - 1);
		spans[index].pnext = index + 1 < count ? &spans[index + 1] : NULL;
		put_int (spans[index].u); put_int (spans[index].v); put_int (spans[index].count);
	}
}

// A step across of +0.0 takes the depth test's quirk path; the others are small steps either way.
static float depth_step_for (int record)
{
	return record == 0 ? 0.0f : Rel_Range (-60, 60) / 1048576.0f;
}

static void write_world_spans (void)
{
	static espan_t	spans[SPANS];
	surf_t			surface;
	int				record;

	for (record = 0 ; record < RECORDS_PER_KIND ; record++)
	{
		input_size = 0;
		put_surface (64, 64, 0, depth_step_for (record));
		make_spans (spans, SPANS);
		Rel_Begin (); D_DrawSpans16T (spans);
		write_record (FIXTURE_TEXTURED);
	}
	r_transwater.value = 1;
	memset (&surface, 0, sizeof (surface));
	surface.flags = SURF_TRANSLUCENT;
	surface.spans = spans;
	for (record = 0 ; record < RECORDS_PER_KIND ; record++)
	{
		input_size = 0;
		put_surface (64, 64, 0, depth_step_for (record));
		make_spans (spans, SPANS);
		cl.time = Rel_Range (0, 1 << 20) / 1024.0;
		put (&cl.time, 8);
		Rel_Begin (); Turbulent8 (&surface);
		write_record (FIXTURE_TURBULENT);
	}
}

static void write_sprites (void)
{
	static sspan_t	spans[SPANS + 1];
	int				record, index, width, height;

	for (record = 0 ; record < RECORDS_PER_KIND ; record++)
	{
		input_size = 0;
		width = 8 * Rel_Range (2, 12);
		height = 8 * Rel_Range (2, 12);
		put_surface (width, height, 1, depth_step_for (record));
		put_int (SPANS + 1);
		for (index = 0 ; index < SPANS ; index++)
		{
			spans[index].count = index == 0 && record == 1 ? 0 : Rel_Range (1, 80);
			spans[index].u = Rel_Range (0, REL_WIDTH - 80);
			spans[index].v = Rel_Range (0, REL_HEIGHT - 1);
		}
		spans[SPANS].count = DS_SPAN_LIST_END;
		spans[SPANS].u = spans[SPANS].v = 0;
		for (index = 0 ; index <= SPANS ; index++)
		{
			put_int (spans[index].u); put_int (spans[index].v); put_int (spans[index].count);
		}
		Rel_Begin (); D_SpriteDrawSpansT (spans);
		write_record (FIXTURE_SPRITE);
	}
}

// The projection of the Swift test's view: ViewProjection(viewSize: 120, fieldOfView: 90), a 320 by 200
// view on the classic screen, the camera at the origin looking along +x (R_ViewChanged, D_ViewChanged and
// R_DrawParticles' shrunk axes). The record carries these, and the Swift test checks its own are the same.
static void set_particle_view (void)
{
	float	field = (float)(2.0 * tan (90.0f / 360 * M_PI));
	float	aspect = (float)((double)(200.0f / 320.0f) * (320.0 / 240.0));
	float	shrink = (float)(REL_WIDTH - 6) / field;

	VectorCopy (vec3_origin, r_origin);
	r_ppn[0] = 1; r_ppn[1] = 0; r_ppn[2] = 0;
	r_pright[0] = 0; r_pright[1] = -shrink; r_pright[2] = 0;
	r_pup[0] = 0; r_pup[1] = 0; r_pup[2] = shrink * aspect;
	xcenter = 159.5f;
	ycenter = 99.5f;
	d_y_aspect_shift = 0;
	d_pix_min = 1;
	d_pix_max = 4;
	d_pix_shift = 7;
	d_vrectx = d_vrecty = 0;
	d_vrectright_particle = REL_WIDTH - d_pix_max;
	d_vrectbottom_particle = REL_HEIGHT - d_pix_max;
	put_float (xcenter); put_float (ycenter); put_float (-r_pright[1]); put_float (r_pup[2]);
	put_int (d_pix_min); put_int (d_pix_max); put_int (d_pix_shift);
	put_int (d_vrectright_particle); put_int (d_vrectbottom_particle);
}

static void write_particles (void)
{
	particle_t	particle;
	int			record, index, color;

	for (record = 0 ; record < RECORDS_PER_KIND ; record++)
	{
		input_size = 0;
		set_particle_view ();
		put_int (PARTICLES);
		Rel_Begin ();
		for (index = 0 ; index < PARTICLES ; index++)
		{
			memset (&particle, 0, sizeof (particle));
			particle.org[0] = Rel_Range (4, 2000) / 4.0f;	// some nearer than the clip at 8
			particle.org[1] = (Rel_Range (-1100, 1100) / 1000.0f) * particle.org[0];
			particle.org[2] = (Rel_Range (-750, 750) / 1000.0f) * particle.org[0];
			color = Rel_Range (0, 255) + (Rel_Range (0, 1) ? 256 * Rel_Range (1, 255) : 0);
			particle.color = color;
			put_float (particle.org[0]); put_float (particle.org[1]); put_float (particle.org[2]);
			put_int (color);
			D_DrawParticle (&particle);
		}
		write_record (FIXTURE_PARTICLES);
	}
}

static int extent_of (const rel_triangle_t *triangle)
{
	int	axis, corner, low, high, widest = 0;

	for (axis = 0 ; axis < 2 ; axis++)
	{
		low = high = triangle->verts[0].v[axis];
		for (corner = 1 ; corner < 3 ; corner++)
		{
			int	value = triangle->verts[corner].v[axis];
			low = value < low ? value : low;
			high = value > high ? value : high;
		}
		widest = high - low > widest ? high - low : widest;
	}
	return widest;
}

// Triangles of the shared alias generator, over a skin with holes (colour 0) and zeroed padding.
static void write_alias (fixture_kind_t kind)
{
	static byte		skin_storage[(REL_SKIN_HEIGHT + 16) * REL_SKIN_WIDTH];
	byte			*skin = skin_storage + 8 * REL_SKIN_WIDTH;
	rel_triangle_t	triangle;
	int				record, index, corner;

	for (record = 0 ; record < ALIAS_RECORDS ; record++)
	{
		input_size = 0;
		Rel_SetSkin (false);
		for (index = 0 ; index < REL_SKIN_WIDTH * REL_SKIN_HEIGHT ; index++)
			skin[index] = Rel_Range (0, 7) ? (byte)Rel_Next () : 0;
		r_affinetridesc.pskin = skin;
		D_PolysetUpdateTables ();	// skintable, which the subdivision path reads, follows pskin
		acolormap = rel_colormap;
		put (skin, REL_SKIN_WIDTH * REL_SKIN_HEIGHT);
		put_int (TRIANGLES);
		if (kind == FIXTURE_ALIAS_TRANSLUCENT)
			Rel_SetMode (DRF_TRANSLUCENT, 0);
		else
			Rel_SetMode (0, EF_SPECIAL_TRANS);
		Rel_Begin ();
		for (index = 0 ; index < TRIANGLES ; index++)
		{
			do
				Rel_MakeTriangle (&triangle, REL_VARYING);
			while (extent_of (&triangle) > ALIAS_EXTENT);
			Rel_UseTriangle (&triangle, index & 1);
			put_int (index & 1);
			put_int (triangle.triangle.facesfront);
			for (corner = 0 ; corner < 3 ; corner++)
			{
				put (triangle.verts[corner].v, 6 * 4);
				put_int (triangle.verts[corner].flags);
			}
			if (kind == FIXTURE_ALIAS_TRANSLUCENT)
				D_PolysetDrawT ();
			else
				D_PolysetDrawT5 ();
		}
		write_record (kind);
	}
}

int Rel_WriteTranslucentFixture (const char *path)
{
	int	records = 4 * RECORDS_PER_KIND + 2 * ALIAS_RECORDS;

	output = fopen (path, "wb");
	if (!output)
		return 1;
	Rel_Seed (0x5eed0052);
	R_InitTurb ();
	fill_background ();
	fwrite ("T52F", 1, 4, output);
	fwrite (&records, 4, 1, output);
	write_world_spans ();
	write_sprites ();
	write_particles ();
	write_alias (FIXTURE_ALIAS_TRANSLUCENT);
	write_alias (FIXTURE_ALIAS_SPECIAL);
	fclose (output);
	mainTransTable = transTable = NULL;
	return 0;
}
