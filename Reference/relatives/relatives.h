// SPDX-License-Identifier: GPL-2.0-or-later
// The translation comparison program (design doc T5.7), built by build.py with relatives=True and run by
// verify_translations.py. It draws seeded synthetic inputs through each routine of translated/ and through
// its nearest C relative, into separate copies of one starting screen and depth buffer, and compares every
// index. The C relatives that share a name with a translation (d_polyse.c's alias routines, d_part.c's
// D_DrawParticle) are compiled a second time with every symbol renamed Cref_<name>; the others are the
// engine's own C, linked once.
//
// Each check prints one line, "match" or "DIFFERS", the translated routine, the relative it is compared
// with, and how many cases and indices were compared. Nothing here reads the game data.
#ifndef REFERENCE_RELATIVES_H
#define REFERENCE_RELATIVES_H

#include "quakedef.h"
#include "r_local.h"
#include "d_local.h"

#define REL_WIDTH	320
#define REL_HEIGHT	200
#define REL_PIXELS	(REL_WIDTH * REL_HEIGHT)

// One screen and depth buffer the routines draw into, and the two results kept for comparing.
typedef struct {
	byte	pixels[REL_PIXELS];
	short	depth[REL_PIXELS];
} rel_screen_t;

extern rel_screen_t	rel_live, rel_start, rel_first, rel_second;
// Tables that return their row: table[row * 256 + column] = row. Blending through one draws the source
// texel, so a translucent writer must then draw what its opaque form draws.
extern byte	rel_source_table[65536];
extern byte	*transTable;	// r_part.c: gfx/tinttab.lmp; mainTransTable (r_main.c) is in r_shared.h
// A colormap that returns the texel at every light level.
extern byte	rel_identity_colormap[64 * 256];

// A seeded generator (xorshift32): the same inputs on every run.
void Rel_Seed (uint32_t seed);
uint32_t Rel_Next (void);
int Rel_Range (int low, int high);	// low..high inclusive
static inline int Rel_Clamp (int low, int value, int high) { return value < low ? low : value > high ? high : value; }

// Points the engine's screen globals (d_viewbuffer, d_scantable, zspantable, d_pzbuffer, ...) at rel_live.
void Rel_UseLiveScreen (void);
// Fills rel_start with seeded colours and the given depth (or seeded depths when depth < 0).
void Rel_FillStart (int depth);
void Rel_Begin (void);			// rel_live = rel_start
void Rel_KeepFirst (void);		// rel_first = rel_live
void Rel_KeepSecond (void);		// rel_second = rel_live

// Counts the differing indices of rel_first and rel_second (colour and depth), and remembers the first.
typedef struct {
	const char	*routine, *relative;
	int			cases;
	long		compared, differing;
	char		first[160];
} rel_tally_t;

void Rel_Start (rel_tally_t *tally, const char *routine, const char *relative);
// Compares the two kept results. With depth_untouched, the first result's depth is compared with rel_start's
// instead of with the second result's: the routine never writes depth, its relative does.
void Rel_Compare (rel_tally_t *tally, qboolean depth_untouched);
void Rel_CompareBytes (rel_tally_t *tally, const char *what, const void *first, const void *second, int count);
void Rel_CompareInts (rel_tally_t *tally, const char *what, const int *first, const int *second, int count);
// Prints the tally's line and returns 1 when anything differed.
int Rel_Report (const rel_tally_t *tally);

int Rel_CheckAlias (void);
int Rel_CheckAliasModes (void);
int Rel_CheckWorldSpans (void);
int Rel_CheckSprites (void);
int Rel_CheckParticles (void);
int Rel_CheckEdges (void);
// Writes the translucent-writer fixture of design doc T5.2 (relatives_fixture.c); 0 on success.
int Rel_WriteTranslucentFixture (const char *path);

#endif
