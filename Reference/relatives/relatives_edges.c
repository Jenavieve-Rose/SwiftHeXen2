// SPDX-License-Identifier: GPL-2.0-or-later
// translated/r_edgeb.c R_GenerateTSpans against the C it shares its job with: the second pass of r_edge.c's
// R_GenerateSpans (R_LeadingEdgeT, R_TrailingEdgeT, R_CleanupSpanT), which HeXen II's C runs over the same
// edges when the first pass met a translucent surface (design doc T5.7). Both must give each translucent
// surface the same spans, in the same order; R_GenerateTSpans must give no other surface any.
//
// Each case is one scan line of generated surfaces, translucent or not, in a submodel or not, each with a
// leading and a trailing edge; where one surface ends at the pixel where another starts, the two edges are
// one, as R_InsertNewEdges leaves them. Every key is different: two submodel surfaces with one key are sorted
// on 1/z, which the assembly does in single precision with 0.999 and 1.001 where the C uses 0.99 and 1.01 in
// double (r_edgeb.c), and no such pair occurs here.
#include "relatives.h"

#define CASES		2000
#define SURFACES	12
#define EDGES		(2 * SURFACES)

extern edge_t	edge_head, edge_tail;
extern int		edge_head_u_shift20, edge_tail_u_shift20, current_iv, r_bmodelactive;
extern espan_t	*span_p;
void R_GenerateSpans (void);
void R_GenerateTSpans (void);

static surf_t	template_surfaces[SURFACES + 2], live_surfaces[SURFACES + 2];
static edge_t	edges[EDGES];
static espan_t	span_buffer[4 * EDGES + 8];

static int compare_edges (const void *a, const void *b)
{
	const edge_t	*first = a, *second = b;
	return first->u < second->u ? -1 : first->u > second->u;
}

// Surfaces 2.. with their edges, sorted on u and linked between edge_head and edge_tail.
static int make_scan_line (void)
{
	int	count = Rel_Range (1, SURFACES), index, edge_count = 0, start, end, keys[SURFACES];

	memset (template_surfaces, 0, sizeof (template_surfaces));
	template_surfaces[1].key = 0x7FFFFFFF;
	template_surfaces[1].flags = SURF_DRAWBACKGROUND;
	for (index = 0 ; index < count ; index++)
		keys[index] = index * 7 + Rel_Range (0, 6);
	for (index = 0 ; index < count ; index++)
	{
		int	other = Rel_Range (0, count - 1), swap = keys[index];
		keys[index] = keys[other];
		keys[other] = swap;
	}
	memset (edges, 0, sizeof (edges));
	for (index = 0 ; index < count ; index++)
	{
		surf_t	*surface = &template_surfaces[index + 2];
		surface->key = keys[index];
		surface->insubmodel = Rel_Range (0, 1);
		surface->flags = Rel_Range (0, 1) ? SURF_TRANSLUCENT : 0;
		start = Rel_Range (0, 15) * 20;
		end = start + Rel_Range (1, 16) * 20;
		if (end > REL_WIDTH)
			end = REL_WIDTH;
		edges[edge_count].u = (start << 20) | 0x80000;
		edges[edge_count++].surfs[1] = index + 2;
		edges[edge_count].u = (end << 20) | 0x80000;
		edges[edge_count++].surfs[0] = index + 2;
	}
	qsort (edges, edge_count, sizeof (edge_t), compare_edges);
	// A trailing edge followed by a leading edge at the same place becomes one edge with both surfaces.
	for (index = 0 ; index + 1 < edge_count ; index++)
	{
		if (edges[index].u == edges[index + 1].u && edges[index].surfs[0] && !edges[index].surfs[1]
			&& !edges[index + 1].surfs[0] && edges[index + 1].surfs[1])
		{
			edges[index].surfs[1] = edges[index + 1].surfs[1];
			memmove (&edges[index + 1], &edges[index + 2], (edge_count - index - 2) * sizeof (edge_t));
			edge_count--;
		}
	}
	edge_head.next = edge_count ? &edges[0] : &edge_tail;
	for (index = 0 ; index < edge_count ; index++)
		edges[index].next = index + 1 < edge_count ? &edges[index + 1] : &edge_tail;
	return count;
}

// Starts a run: fresh surfaces and span buffer.
static void begin_run (int count)
{
	memcpy (live_surfaces, template_surfaces, sizeof (live_surfaces));
	surfaces = live_surfaces;
	surface_p = &live_surfaces[count + 2];
	span_p = span_buffer;
	r_bmodelactive = 0;
}

// Each surface's span list as numbers: its length, then u, v and count of each span. Surfaces that are not
// translucent are left out when only_translucent.
static int list_spans (int count, int *out, qboolean only_translucent)
{
	int		index, written = 0, *length;
	espan_t	*span;

	for (index = 1 ; index < count + 2 ; index++)
	{
		length = &out[written++];
		*length = 0;
		if (only_translucent && !(live_surfaces[index].flags & SURF_TRANSLUCENT))
			continue;
		for (span = live_surfaces[index].spans ; span ; span = span->pnext)
		{
			out[written++] = span->u;
			out[written++] = span->v;
			out[written++] = span->count;
			++*length;
		}
	}
	return written;
}

int Rel_CheckEdges (void)
{
	rel_tally_t	tally;
	int			count, surfaces_used, first[1024], second[1024], size;

	Rel_Seed (0x5eed0006);
	Rel_Start (&tally, "R_GenerateTSpans", "r_edge.c R_GenerateSpans, its translucent pass");
	edge_head_u_shift20 = 0;
	edge_tail_u_shift20 = REL_WIDTH;
	for (count = 0 ; count < CASES ; count++)
	{
		surfaces_used = make_scan_line ();
		current_iv = Rel_Range (0, REL_HEIGHT - 1);
		begin_run (surfaces_used);
		R_GenerateTSpans ();
		size = list_spans (surfaces_used, first, false);
		begin_run (surfaces_used);
		R_GenerateSpans ();
		if (list_spans (surfaces_used, second, true) != size)
			second[0] = -1;	// differently long lists: the comparison below reports where they part
		Rel_CompareInts (&tally, "span list", first, second, size);
		tally.cases++;
	}
	return Rel_Report (&tally);
}
