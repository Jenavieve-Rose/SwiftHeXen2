// SPDX-License-Identifier: GPL-2.0-or-later
// Span generation for HeXen II's translucent surfaces, in scalar C.
//
// Translated from Raven Software's x86 assembly (r_edgeb.asm, labels _R_GenerateTSpans and its
// TrailingEdge subroutine), which the source release holds in no C form. It is id's r_edgea.asm
// span generator with one change: a span is emitted only for a surface whose flags have
// SURF_TRANSLUCENT (bit 7, "bt [24+esi],7"). It reads and writes no FoundTrans: R_EDGE.C's
// R_GenerateSpans sets that flag and R_ScanEdges calls this routine only on lines that had one.
//
// The self-modified operands set by _R_SurfacePatchT are &surfaces[1] (LPatch4) and the dword at
// that address, surfaces[1].next (LPatch0, LPatch2, LPatch3). The assembly indexes surfaces by
// "shl 6" (64-byte surf_t) and reads edge->surfs[0..1] as one dword at +16; here they are fields.

#include "quakedef.h"
#include "r_local.h"
#include "d_local.h"

// The flag R_EDGE.C sets when a line meets a translucent surface (r_edgea.asm's _FoundTrans,
// a dword). This translation of the HeXen II assembly owns its definition.
long FoundTrans;

extern espan_t	*span_p;
extern int		current_iv;
extern int		edge_head_u_shift20, edge_tail_u_shift20;
extern float	fv;

// float_1_div_0100000h (035800000h, exactly 2^-20), float_point_999 and float_1_point_001, as
// stored in r_edgeb.asm's data: single-precision 0.999 and 1.001 (R_EDGE.C's C form uses 0.99 and
// 1.01 in double).
static const float	float_1_div_0100000h = 1.0f / 1048576.0f;
static const float	float_point_999 = 0.999f;
static const float	float_1_point_001 = 1.001f;

// The span emit block shared by TrailingEdge, Lnewtop and Lgs_lastspan: [0+ebp]=u, [8+ebp]=count,
// [4+ebp]=_current_iv, [12+ebp]=surf->spans, surf->spans=ebp, add ebp,16.
static espan_t *R_EmitSpanT (espan_t *pspan, surf_t *surf, int u, int count)
{
	pspan->u = u;
	pspan->count = count;
	pspan->v = current_iv;
	pspan->pnext = surf->spans;
	surf->spans = pspan;
	return pspan + 1;
}

// r_edgeb.asm: TrailingEdge (esi = surf, ebx = edge, ebp = next free span; returns the new ebp).
static espan_t *R_TrailingEdgeTAsm (surf_t *surf, edge_t *edge, espan_t *pspan)
{
	int		iu, last_u;
	surf_t	*next, *prev;

	// mov eax,[20+esi] / dec eax / jnz LInverted
	if (surf->spanstate - 1 != 0)
	{
// LInverted: the decremented count is stored (the C R_TrailingEdge stores 0 instead).
		surf->spanstate = surf->spanstate - 1;
		return pspan;
	}
	surf->spanstate = 0;
	// mov ecx,[40+esi] / sub _r_bmodelactive,ecx: subtracts insubmodel itself
	r_bmodelactive -= surf->insubmodel;
	if (surfaces[1].next != surf)	// mov edx,[LPatch0] / cmp edx,esi / jnz LNoEmit
		goto LNoEmit;

	iu = (int)((uint32_t)edge->u >> 20);	// shr eax,20 (logical shift)
	last_u = surf->last_u;					// edx
	next = surf->next;						// ecx
	if (iu <= last_u)						// cmp eax,edx / jle LNoEmit2 (signed)
		goto LNoEmit2;
	if (!(surf->flags & SURF_TRANSLUCENT))	// bt [24+esi],7 / jnc LNoEmit2
		goto LNoEmit2;

	next->last_u = iu;						// mov [16+ecx],eax
	pspan = R_EmitSpanT(pspan, surf, last_u, iu - last_u);
	next = surf->next;						// unlink
	prev = surf->prev;
	prev->next = next;
	next->prev = prev;
	return pspan;

LNoEmit2:
	next->last_u = iu;						// mov [16+ecx],eax
LNoEmit:
	next = surf->next;
	prev = surf->prev;
	prev->next = next;
	next->prev = prev;
	return pspan;
}

/*
==============
R_GenerateTSpans

r_edgeb.asm: _R_GenerateTSpans.
==============
*/
void R_GenerateTSpans (void)
{
	espan_t		*pspan;			// ebp
	edge_t		*edge;			// ebx
	surf_t		*surf;			// edi
	surf_t		*surf2;			// esi
	uint32_t	surfs;
	int			iu, last_u, count;
	float		fu, newzi, newzibottom, newzitop, testzi;

	pspan = span_p;
	r_bmodelactive = 0;
	surfaces[1].next = &surfaces[1];
	surfaces[1].prev = &surfaces[1];
	surfaces[1].last_u = edge_head_u_shift20;

	edge = edge_head.next;		// mov ebx,[_edge_head+12]
	if (edge == &edge_tail)
		goto Lgs_lastspan;

Lgs_edgeloop:
	// mov edi,[16+ebx]: surfs[0] in the low word, surfs[1] in the high word
	surfs = (uint32_t)edge->surfs[0] | ((uint32_t)edge->surfs[1] << 16);
	if ((surfs & 0xFFFF) == 0)	// and esi,0FFFFh / jz Lgs_leading
		goto Lgs_leading;
	surf2 = &surfaces[surfs & 0xFFFF];
	if ((surfs & 0xFFFF0000u) == 0)
	{
// Lgs_trailing: push offset Lgs_nextedge / jmp TrailingEdge
		pspan = R_TrailingEdgeTAsm(surf2, edge, pspan);
		goto Lgs_nextedge;
	}
	pspan = R_TrailingEdgeTAsm(surf2, edge, pspan);

Lgs_leading:
	// Quirk kept from id's assembly: reached with surfs[0] == 0 the leading edge is taken without
	// testing surfs[1] (R_LeadingEdge tests "if (edge->surfs[1])"); surfs[1] == 0 means surfaces[0].
	surf = &surfaces[surfs >> 16];	// shr edi,16-6 / add edi,_surfaces
	surf2 = surfaces[1].next;		// mov esi,[LPatch2]
	if (surf->insubmodel)
		goto Lbmodel_leading;
	if (surf->spanstate != 0)
		goto Lxl_done;
	surf->spanstate = 1;
	if (surf->key < surf2->key)		// jl Lnewtop (signed)
		goto Lnewtop;
// Lsortloopnb:
	do
	{
		surf2 = surf2->next;
	} while (surf->key >= surf2->key);	// jge Lsortloopnb
	goto LInsertAndExit;

Lbmodel_leading:
	if (surf->spanstate != 0)
		goto Lxl_done;
	surf->spanstate = 1;
	r_bmodelactive++;
	if (surf->key < surf2->key)
		goto Lnewtop;
	if (surf->key == surf2->key)
		goto Lzcheck_for_newtop;

Lsortloop:
	do
	{
		surf2 = surf2->next;
	} while (surf->key > surf2->key);	// jg Lsortloop
	if (surf->key != surf2->key)		// jne LInsertAndExit
		goto LInsertAndExit;

	// Two bmodels on one plane: sort on 1/z, in single precision. Ltemp = u - 0FFFFFh (int32), then
	// fild / fmul float_1_div_0100000h.
	fu = (float)(int32_t)((uint32_t)edge->u - 0xFFFFFu) * float_1_div_0100000h;
	// newzi = (fu*surf.zistepu + surf.ziorigin) + fv*surf.zistepv
	newzi = (fu * surf->d_zistepu + surf->d_ziorigin) + fv * surf->d_zistepv;
	newzibottom = newzi * float_point_999;
	// testzi = (fu*surf2.zistepu + surf2.ziorigin) + fv*surf2.zistepv
	testzi = (fu * surf2->d_zistepu + surf2->d_ziorigin) + fv * surf2->d_zistepv;
	newzitop = newzi * float_1_point_001;
	// fcomp st(1) / test ah,001h / jz Lgotposition_fpop3: C0 clear = newzibottom >= testzi, ordered
	if (newzibottom >= testzi)
		goto LInsertAndExit;
	// fcomp st(1) / test ah,045h / jz Lsortloop_fpop2: all clear = testzi > newzitop, ordered
	if (testzi > newzitop)
		goto Lsortloop;
	// fld [48+edi] / fcomp [48+esi] / test ah,001h / jz Lgotposition_fpop2
	if (surf->d_zistepu >= surf2->d_zistepu)
		goto LInsertAndExit;
	goto Lsortloop;		// fstp / fstp / jmp Lsortloop

Lnewtop:
	iu = (int)((uint32_t)edge->u >> 20);	// shr eax,20 (logical shift)
	last_u = surf2->last_u;
	surf->last_u = iu;						// stored before the compare, emitted or not
	if (iu <= last_u)						// jle LInsertAndExit (signed)
		goto LInsertAndExit;
	if (!(surf2->flags & SURF_TRANSLUCENT))	// bt [24+esi],7 / jnc LInsertAndExit
		goto LInsertAndExit;
	pspan = R_EmitSpanT(pspan, surf2, last_u, iu - last_u);

LInsertAndExit:
	surf->next = surf2;
	surf->prev = surf2->prev;
	surf2->prev = surf;
	surf->prev->next = surf;		// mov [0+eax],edi, eax = the old surf2->prev

Lgs_nextedge:
	edge = edge->next;
	if (edge != &edge_tail)
		goto Lgs_edgeloop;

Lgs_lastspan:
	surf2 = surfaces[1].next;		// mov esi,[LPatch3]
	// mov eax,_edge_tail_u_shift20 / sub eax,[16+esi] / jle Lgs_resetspanstate
	count = (int)((uint32_t)edge_tail_u_shift20 - (uint32_t)surf2->last_u);
	if (!(edge_tail_u_shift20 <= surf2->last_u) && (surf2->flags & SURF_TRANSLUCENT))
		pspan = R_EmitSpanT(pspan, surf2, surf2->last_u, count);

	do
	{
// Lgs_resetspanstate:
		surf2->spanstate = 0;
		surf2 = surf2->next;
	} while (surf2 != &surfaces[1]);	// cmp esi,[LPatch4]
	span_p = pspan;
	return;

Lxl_done:
	surf->spanstate++;		// inc edx / mov [20+edi],edx
	goto Lgs_nextedge;

Lzcheck_for_newtop:
	// The same 1/z sort as after Lsortloop, with "in front" leading to Lnewtop.
	fu = (float)(int32_t)((uint32_t)edge->u - 0xFFFFFu) * float_1_div_0100000h;
	newzi = (fu * surf->d_zistepu + surf->d_ziorigin) + fv * surf->d_zistepv;
	newzibottom = newzi * float_point_999;
	testzi = (fu * surf2->d_zistepu + surf2->d_ziorigin) + fv * surf2->d_zistepv;
	newzitop = newzi * float_1_point_001;
	if (newzibottom >= testzi)			// jz Lnewtop_fpop3
		goto Lnewtop;
	if (testzi > newzitop)				// jz Lsortloop_fpop2
		goto Lsortloop;
	if (surf->d_zistepu >= surf2->d_zistepu)	// jz Lnewtop_fpop2
		goto Lnewtop;
	goto Lsortloop;						// Lsortloop_fpop2
}
