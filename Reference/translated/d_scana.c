// SPDX-License-Identifier: GPL-2.0-or-later
// The translucent water spans of HeXen II's software renderer, in scalar C.
//
// Translated from Raven Software's x86 assembly (d_scana.asm, labels _D_DrawTurbulent8TSpan and
// _D_DrawTurbulent8TQuickSpan), which the source release holds in no C form. The opaque
// _D_DrawTurbulent8Span in the same file has its C form in D_SCAN.C and is not repeated here.
//
// Both read the globals Turbulent8 (D_SCAN.C) prepares: r_turb_s/t/sstep/tstep (16.16), r_turb_pbase,
// r_turb_pdest, r_turb_turb and r_turb_spancount. They write only r_turb_pdest back; r_turb_s,
// r_turb_t and r_turb_spancount are kept in registers and left as they were (the C
// D_DrawTurbulent8Span updates all three; its caller overwrites r_turb_s and r_turb_t anyway).
//
// The self-modified operand "12345678h" (TranPatch1, TranPatch2) is the address _R_TranPatch7
// stores: mainTransTable.

#include "quakedef.h"
#include "r_local.h"
#include "d_local.h"

extern unsigned char	*r_turb_pbase, *r_turb_pdest;
extern fixed16_t		r_turb_s, r_turb_t, r_turb_sstep, r_turb_tstep;
extern int				*r_turb_turb;
extern int				r_turb_spancount;

// The texel index shared by all three turbulent loops (Llp/LlpT/LlpTQ, up to "add edx,eax"):
// ((t + turb[(s>>16)&127]) >> 16 & 63) << 6 + ((s + turb[(t>>16)&127]) >> 16 & 63), with
// arithmetic shifts (sar). The same arithmetic as D_DrawTurbulent8Span in D_SCAN.C.
static uint32_t D_TurbIndex (int32_t s, int32_t t)
{
	int32_t	eax, edx;

	eax = t >> 16;					// mov eax,ecx / sar eax,16
	edx = s >> 16;					// mov edx,esi / sar edx,16
	eax &= 128 - 1;
	edx &= 128 - 1;
	eax = r_turb_turb[eax];			// mov eax,[ebp+eax*4]
	edx = r_turb_turb[edx];			// mov edx,[ebp+edx*4]
	eax = (int32_t)((uint32_t)eax + (uint32_t)s) >> 16;	// add eax,esi / sar eax,16
	edx = (int32_t)((uint32_t)edx + (uint32_t)t) >> 16;	// add edx,ecx / sar edx,16
	eax &= 64 - 1;
	edx &= 64 - 1;
	edx <<= 6;						// shl edx,6
	return (uint32_t)(edx + eax);	// add edx,eax: at most 4095, so bits 16..31 are clear
}

/*
=============
D_DrawTurbulent8TSpan

d_scana.asm: _D_DrawTurbulent8TSpan. Blends each pixel whose scanList flag is 1 and skips the others.
The flag of a pixel is scanList[n - 1], n being the pixels left including this one
("_scanList + ebx - 1"): Turbulent8 copies the 16-pixel slice of the span's list there.
=============
*/
void D_DrawTurbulent8TSpan (void)
{
	int32_t		s, t;
	byte		*pdest;
	uint32_t	count, edx;

	s = r_turb_s;				// esi
	t = r_turb_t;				// ecx
	pdest = r_turb_pdest;		// edi
	count = (uint32_t)r_turb_spancount;	// ebx

LlpT:
	edx = D_TurbIndex(s, t);
	if (scanList[count - 1] != 1)	// cmp byte ptr[_scanList + ebx - 1],1 / jnz skip1
		goto skip1;
	pdest++;																// inc edi
	edx = (edx & 0xFFFF00FFu) | ((uint32_t)r_turb_pbase[edx] << 8);			// mov dh,[ebp+edx]
	s = (int32_t)((uint32_t)s + (uint32_t)r_turb_sstep);					// add esi,_r_turb_sstep
	edx = (edx & 0xFFFFFF00u) | pdest[-1];									// mov dl,[-1+edi]
	t = (int32_t)((uint32_t)t + (uint32_t)r_turb_tstep);					// add ecx,_r_turb_tstep
	// mov dl,[mainTransTable + edx] (TranPatch1): index = texel*256 + destination
	edx = (edx & 0xFFFFFF00u) | mainTransTable[edx];
	pdest[-1] = (byte)edx;
	if (--count != 0)			// dec ebx / jnz LlpT
		goto LlpT;
skip2:
	r_turb_pdest = pdest;		// mov _r_turb_pdest,edi
	return;

skip1:
	// Quirk: a hidden pixel only moves the destination. s and t are NOT stepped (the add esi/ecx
	// are on the blend path only), so every later pixel of this call samples the texture one step
	// further back for each hidden pixel before it.
	pdest++;					// inc edi
	if (--count != 0)			// dec ebx / jnz LlpT
		goto LlpT;
	goto skip2;
}

/*
=============
D_DrawTurbulent8TQuickSpan

d_scana.asm: _D_DrawTurbulent8TQuickSpan. The same loop with no scanList test (commented out in
the assembly): every pixel is blended. Turbulent8 calls it when ZScanCount is 0.
=============
*/
void D_DrawTurbulent8TQuickSpan (void)
{
	int32_t		s, t;
	byte		*pdest;
	uint32_t	count, edx;

	s = r_turb_s;
	t = r_turb_t;
	pdest = r_turb_pdest;
	count = (uint32_t)r_turb_spancount;

	do
	{
// LlpTQ:
		edx = D_TurbIndex(s, t);
		pdest++;																// inc edi
		edx = (edx & 0xFFFF00FFu) | ((uint32_t)r_turb_pbase[edx] << 8);			// mov dh,[ebp+edx]
		s = (int32_t)((uint32_t)s + (uint32_t)r_turb_sstep);
		edx = (edx & 0xFFFFFF00u) | pdest[-1];									// mov dl,[-1+edi]
		t = (int32_t)((uint32_t)t + (uint32_t)r_turb_tstep);
		edx = (edx & 0xFFFFFF00u) | mainTransTable[edx];						// TranPatch2
		pdest[-1] = (byte)edx;
	} while (--count != 0);		// dec ebx / jnz LlpTQ

	r_turb_pdest = pdest;
}
