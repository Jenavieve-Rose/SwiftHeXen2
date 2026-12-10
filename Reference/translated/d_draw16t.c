// SPDX-License-Identifier: GPL-2.0-or-later
// D_DrawSpans16T, the translucent world-surface span drawer of HeXen II, in scalar C.
//
// Translated from Raven Software's x86 assembly (d_draw16t.asm, label _D_DrawSpans16T), which the
// source release holds in no C form. It is id's _D_DrawSpans16 (d_draw16.asm) with three changes:
// it calls _D_DrawSingleZSpans for each span first; every pixel write became "blend or skip"
// (mainTransTable[texel*256 + destination] where the span's scanList flag is 1, nothing at all
// where it is 0); and the texel is held in ah/bh instead of al/bl to make that index.
//
// Register model: esi = texture pointer (pt), edi = destination (pdest), ebx = s fraction (sfrac),
// edx = t fraction (tfrac), ebp = s fraction step (sstepf), ecx = the sbb borrow (tborrow, 0 or -1)
// that picks advancetable[1 + tborrow]. Carries between the 32-bit adds are reproduced exactly.
// The x87 code ran under single_cw: float arithmetic in the assembly's order, fistp truncating.
// The self-modified operand "12345678h" (TranPatch1 to TranPatch32) is the address _R_TranPatch3
// stores: mainTransTable.
//
// The callers' globals need no conversion: D_CalcGradients (D_EDGE.C) sets sadjust, tadjust,
// bbextents and bbextentt the same way for both builds, and d_scantable holds byte offsets.

#include "quakedef.h"
#include "r_local.h"
#include "d_local.h"

// reciprocal_table_16 (d_varsa.asm): 2^31/n for n = 2..15, read as "reciprocal_table_16-8+ecx*4".
static const int32_t	reciprocal_table_16[14] =
{
	0x40000000, 0x2aaaaaaa, 0x20000000,
	0x19999999, 0x15555555, 0x12492492,
	0x10000000, 0x0e38e38e, 0x0ccccccc, 0x0ba2e8ba,
	0x0aaaaaaa, 0x09d89d89, 0x09249249, 0x08888888
};

// fistp under single_cw: truncation toward zero. A value outside int32 (or a NaN) stores the x87
// "integer indefinite", 0x80000000, where a C cast would be undefined.
static int32_t D_FistpTrunc16T (float value)
{
	if (!(value >= -2147483648.0f && value < 2147483648.0f))
		return (int32_t)0x80000000u;
	return (int32_t)value;
}

// add edx,x / sbb ecx,ecx
#define TADD(x) \
	do { uint32_t old_ = tfrac; tfrac += (uint32_t)(x); tborrow = (tfrac < old_) ? -1 : 0; } while (0)
// add ebx,ebp / adc esi,[advancetable+4+ecx*4]
#define SADV() \
	do { uint32_t old_ = sfrac; sfrac += sstepf; \
		pt += advancetable[1 + tborrow] + ((sfrac < old_) ? 1 : 0); } while (0)
// mov al,[off+edi] / and eax,0ffffh / mov al,[mainTransTable + eax] / mov [off+edi],al
#define BLEND(off) \
	do { pdest[off] = mainTransTable[((uint32_t)texel << 8) | pdest[off]]; } while (0)

/*
=============
D_DrawSpans16T

d_draw16t.asm: _D_DrawSpans16T.
=============
*/
void D_DrawSpans16T (espan_t *pspan)
{
	espan_t		*pspantemp;
	byte		*pbase, *pt, *pdest;
	float		sdivz16stepu, tdivz16stepu, zi16stepu;
	float		du, dv, sdivz, tdivz, zi, z, scm1;
	int32_t		s, t, snext, tnext, sclamp, tclamp, sdelta, tdelta, advance;
	int32_t		advancetable[2];
	int32_t		tborrow;
	uint32_t	sfracf, tfracf, sfrac, tfrac, sstepf, tstep;
	uint32_t	count, counttemp, mask, bl, k;
	byte		texel;

	tborrow = 0;
	sfracf = tfracf = 0;
	advancetable[0] = advancetable[1] = 0;

	// fld / fmul fp_16 / fstp: each rounded to float
	sdivz16stepu = d_sdivzstepu * 16.0f;
	tdivz16stepu = d_tdivzstepu * 16.0f;
	zi16stepu = d_zistepu * 16.0f;
	pbase = (byte *)cacheblock;		// mov pbase,_cacheblock

LSpanLoop:
	// fild v / fild u and the products, in the assembly's order of addition:
	// sdivz = (v*sdivzstepv + u*sdivzstepu) + sdivzorigin
	// tdivz = (u*tdivzstepu + v*tdivzstepv) + tdivzorigin
	// zi    = (u*zistepu + v*zistepv) + ziorigin
	du = (float)pspan->u;
	dv = (float)pspan->v;
	sdivz = (dv * d_sdivzstepv + du * d_sdivzstepu) + d_sdivzorigin;
	tdivz = (du * d_tdivzstepu + dv * d_tdivzstepv) + d_tdivzorigin;
	zi = (du * d_zistepu + dv * d_zistepv) + d_ziorigin;
	z = 65536.0f / zi;				// fld fp_64k / fdiv st(1),st(0)
	pspantemp = pspan;

	// push eax/ecx/edx/ebx / call _D_DrawSingleZSpans: fills scanList for this span
	D_DrawSingleZSpans(pspan);

	pdest = (byte *)d_viewbuffer + d_scantable[pspan->v] + pspan->u;
	count = (uint32_t)pspan->count;		// ecx
	if (count > 16)						// cmp ecx,16 / ja LSetupNotLast1 (unsigned)
		goto LSetupNotLast1;
	count--;							// dec ecx: from here ecx is the step count, not pixels
	if (count == 0)
		goto LCleanup1;
	s = D_FistpTrunc16T(z * sdivz);
	t = D_FistpTrunc16T(z * tdivz);
	scm1 = (float)(int32_t)count;		// fild spancountminus1
	zi = zi + d_zistepu * scm1;
	tdivz = tdivz + d_tdivzstepu * scm1;
	sdivz = sdivz + scm1 * d_sdivzstepu;
	z = 65536.0f / zi;
	goto LFDIVInFlight1;
LCleanup1:
	s = D_FistpTrunc16T(z * sdivz);
	t = D_FistpTrunc16T(z * tdivz);
	goto LFDIVInFlight1;
LSetupNotLast1:
	s = D_FistpTrunc16T(z * sdivz);
	t = D_FistpTrunc16T(z * tdivz);
	zi = zi + zi16stepu;
	sdivz = sdivz + sdivz16stepu;
	tdivz = tdivz + tdivz16stepu;
	z = 65536.0f / zi;

LFDIVInFlight1:
	sclamp = (int32_t)((uint32_t)sadjust + (uint32_t)s);	// add esi,s
	tclamp = (int32_t)((uint32_t)tadjust + (uint32_t)t);	// add edx,t
	// cmp esi,ebx / ja LClampHighOrLow0 / jg LClampHigh0: unsigned above, then signed greater
	// picks bbextents, otherwise (negative) 0.
	if ((uint32_t)sclamp > (uint32_t)bbextents)
		sclamp = (sclamp > bbextents) ? bbextents : 0;
// LClampReentry0:
	s = sclamp;
	sfracf = (uint32_t)sclamp << 16;
	if ((uint32_t)tclamp > (uint32_t)bbextentt)
		tclamp = (tclamp > bbextentt) ? bbextentt : 0;
// LClampReentry1:
	t = tclamp;
	tfracf = (uint32_t)tclamp << 16;
	pt = pbase + (s >> 16) + (t >> 16) * cachewidth;	// sar, sar, imul
	if (count <= 16)					// cmp ecx,16 / jna LLastSegment
		goto LLastSegment;

LNotLastSegment:
	// ecx = pixels left (> 16). Pixel j of these 16 is flagged by scanList[ecx - 1 - j].
	snext = D_FistpTrunc16T(z * sdivz);
	tnext = D_FistpTrunc16T(z * tdivz);

	// xor ebx,ebx / 16 x (add bl,[_scanList + ecx - k] / shl ebx,1) with no shift after the last:
	// bit 15 = scanList[ecx-1] (pixel 0) ... bit 0 = scanList[ecx-16] (pixel 15). The adds are 8-bit
	// (bl); with flags of 0 or 1 no carry reaches bh. mov masktemp,bx keeps 16 bits.
	mask = 0;
	for (k = 1; k <= 16; k++)
	{
		bl = (mask + scanList[count - k]) & 0xFF;
		mask = (mask & ~0xFFu) | bl;
		if (k != 16)
			mask <<= 1;
	}
	mask &= 0xFFFF;

	texel = *pt;						// mov bh,[esi]
	count -= 16;
	counttemp = count;
	if (mask & 0x8000)					// bt masktemp,15
		BLEND(0);
// SkipTran1:
	sclamp = (int32_t)((uint32_t)sadjust + (uint32_t)snext);
	tclamp = (int32_t)((uint32_t)tadjust + (uint32_t)tnext);
	// cmp ebp,4096 / jl LClampLow2 (signed) / cmp ebp,eax / ja LClampHigh2 (unsigned)
	if (sclamp < 4096)
		sclamp = 4096;
	else if ((uint32_t)sclamp > (uint32_t)bbextents)
		sclamp = bbextents;
// LClampReentry2:
	if (tclamp < 4096)
		tclamp = 4096;
	else if ((uint32_t)tclamp > (uint32_t)bbextentt)
		tclamp = bbextentt;
// LClampReentry3:
	snext = sclamp;
	tnext = tclamp;
	sdelta = (int32_t)((uint32_t)sclamp - (uint32_t)s);
	tdelta = (int32_t)((uint32_t)tclamp - (uint32_t)t);
	// sar eax,20 / sar edx,20 / imul eax,_cachewidth (LZero skips the imul of 0)
	advance = (tdelta >> 20) * cachewidth;
// LSetUp1:
	advance += sdelta >> 20;
	advancetable[1] = advance;
	advancetable[0] = advance + cachewidth;
	sstepf = (uint32_t)sdelta << 12;	// shl ebp,12
	tstep = (uint32_t)tdelta << 12;		// shl ecx,12
	tfrac = tfracf;
	sfrac = sfracf;
	TADD(tstep);						// add edx,ecx / sbb ecx,ecx
	SADV();
	texel = *pt;						// mov ah,[esi]
	if (mask & 0x4000)					// bt masktemp,14
		BLEND(1);
// SkipTran2:
	TADD(tstep);
	SADV();
	TADD(tstep);
	texel = *pt;
	if (mask & 0x2000)
		BLEND(2);
// SkipTran3:
	SADV();
	TADD(tstep);
	texel = *pt;
	if (mask & 0x1000)
		BLEND(3);
// SkipTran4:
	SADV();
	TADD(tstep);
	texel = *pt;
	if (mask & 0x0800)
		BLEND(4);
// SkipTran5:
	SADV();
	TADD(tstep);
	texel = *pt;
	if (mask & 0x0400)
		BLEND(5);
// SkipTran6:
	SADV();
	TADD(tstep);
	texel = *pt;
	if (mask & 0x0200)
		BLEND(6);
// SkipTran7:
	SADV();
	TADD(tstep);
	texel = *pt;
	if (mask & 0x0100)
		BLEND(7);
// SkipTran8:
	SADV();
	TADD(tstep);
	texel = *pt;						// add ebx,ebp / mov ah,[esi] / adc esi: pixel 8's texel
	SADV();

	// The next segment's divide, started in mid-segment as in d_draw16.asm.
	count = counttemp;
	if (count > 16)
		goto LSetupNotLast2;
	count--;							// the last segment works with the step count
	if (count == 0)
		goto LFDIVInFlight2;
	scm1 = (float)(int32_t)count;
	zi = zi + d_zistepu * scm1;
	tdivz = tdivz + d_tdivzstepu * scm1;
	sdivz = sdivz + scm1 * d_sdivzstepu;
	z = 65536.0f / zi;
	goto LFDIVInFlight2;
LSetupNotLast2:
	zi = zi + zi16stepu;
	sdivz = sdivz + sdivz16stepu;
	tdivz = tdivz + tdivz16stepu;
	z = 65536.0f / zi;
LFDIVInFlight2:
	counttemp = count;
	TADD(tstep);
	if (mask & 0x0080)					// bt masktemp,7: pixel 8, texel read before the divide
		BLEND(8);
// SkipTran9:
	texel = *pt;
	if (mask & 0x0040)
		BLEND(9);
// SkipTran10:
	SADV();
	TADD(tstep);
	texel = *pt;
	if (mask & 0x0020)
		BLEND(10);
// SkipTran11:
	SADV();
	TADD(tstep);
	texel = *pt;
	if (mask & 0x0010)
		BLEND(11);
// SkipTran12:
	SADV();
	TADD(tstep);
	texel = *pt;
	if (mask & 0x0008)
		BLEND(12);
// SkipTran13:
	SADV();
	TADD(tstep);
	texel = *pt;
	if (mask & 0x0004)
		BLEND(13);
// SkipTran14:
	SADV();
	TADD(tstep);
	texel = *pt;
	if (mask & 0x0002)
		BLEND(14);
// SkipTran15:
	SADV();
	TADD(tstep);
	texel = *pt;						// pixel 15's texel
	SADV();
	pdest += 16;
	tfracf = tfrac;
	sfracf = sfrac;
	s = snext;
	t = tnext;
	count = counttemp;
	if (mask & 0x0001)					// bt masktemp,0
		BLEND(-1);
// SkipTran16:
	if (count > 16)
		goto LNotLastSegment;

LLastSegment:
	// ecx = pixels left - 1 (N - 1). Pixel p >= 1 of these N is flagged by scanList[N - 1 - p].
	if (count == 0)
		goto LNoSteps;
	snext = D_FistpTrunc16T(z * sdivz);
	tnext = D_FistpTrunc16T(z * tdivz);
	texel = *pt;						// mov ah,[esi]
	// Quirk: cmp byte ptr[_scanList + ecx - 1],1 with ecx = N - 1 already decremented, so pixel 0
	// of the last segment reads scanList[N - 2], the flag of pixel 1, not its own scanList[N - 1].
	if (scanList[count - 1] == 1)
		BLEND(0);
// SkipTran17:
	sclamp = (int32_t)((uint32_t)sadjust + (uint32_t)snext);
	tclamp = (int32_t)((uint32_t)tadjust + (uint32_t)tnext);
	if (sclamp < 4096)
		sclamp = 4096;
	else if ((uint32_t)sclamp > (uint32_t)bbextents)
		sclamp = bbextents;
// LClampReentry4:
	snext = sclamp;						// tnext keeps its unclamped value (it is not read again)
	if (tclamp < 4096)
		tclamp = 4096;
	else if ((uint32_t)tclamp > (uint32_t)bbextentt)
		tclamp = bbextentt;
// LClampReentry5:
	if (count == 1)
	{
// LOnlyOneStep: the whole difference is the step
		sdelta = (int32_t)((uint32_t)sclamp - (uint32_t)s);
		tdelta = (int32_t)((uint32_t)tclamp - (uint32_t)t);
	}
	else
	{
		// add eax,eax / imul [reciprocal_table_16-8+ecx*4]: high dword of the signed 64-bit
		// product of 2*difference (32-bit, wrapping) and 2^31/ecx.
		sdelta = (int32_t)((uint32_t)sclamp - (uint32_t)s);
		tdelta = (int32_t)((uint32_t)tclamp - (uint32_t)t);
		sdelta = (int32_t)(((int64_t)(int32_t)((uint32_t)sdelta * 2u)
			* reciprocal_table_16[count - 2]) >> 32);
		tdelta = (int32_t)(((int64_t)(int32_t)((uint32_t)tdelta * 2u)
			* reciprocal_table_16[count - 2]) >> 32);
	}
// LSetEntryvec: sdelta (ebp) and tdelta (edx) are now 16.16 steps per pixel
	advance = (tdelta >> 16) * cachewidth + (sdelta >> 16);
	advancetable[1] = advance;
	advancetable[0] = advance + cachewidth;
	sstepf = (uint32_t)sdelta << 16;
	tstep = (uint32_t)tdelta << 16;
	sfrac = sfracf;
	tfrac = tfracf;
	TADD(tstep);						// mov edx,ecx / add edx,eax / sbb ecx,ecx
	SADV();
	// jmp [entryvec_table_16T + ecx*4]: Entry(ecx + 1)_16T, i.e. Entry N for N pixels.
	// Each entry moves edi back 16 - N so the fixed offsets below land on pixel p = offset-(16-N).
	pdest -= 16 - (count + 1);
	if (count + 1 == 2)
	{
// Entry2_16T: sub edi,14 / mov ah,[esi] / jmp LEntry2_16
		texel = *pt;
		goto LEndSpan;
	}
	// Entry3_16T .. Entry16_16T: add edx,eax / mov ah,[esi] / sbb / add ebx,ebp / adc esi
	TADD(tstep);
	texel = *pt;
	SADV();
	if (count + 1 == 3)
		goto LEntry3_16;
	TADD(tstep);						// add edx,_tstep (its sbb is at LEntryN_16)
	// Entry16_16T falls into the block before LEntry15_16; EntryN_16T (N = 4..15) jumps to
	// LEntryN_16. Block K (K = N down to 5) blends offset 17-K by scanList[K-2], then reads the
	// next texel and steps: cmp _scanList+(K-2) / blend [17-K+edi] / add ebx,ebp / mov ah,[esi] /
	// adc esi / add edx,_tstep / sbb (at the next label).
	for (k = count + 1; k >= 5; k--)
	{
		if (scanList[k - 2] == 1)
			BLEND(17 - k);
		texel = *pt;
		SADV();
		TADD(tstep);
	}
// LEntry4_16:
	if (scanList[2] == 1)
		BLEND(13);
// SkipTran30:
	texel = *pt;
	SADV();
LEntry3_16:
	if (scanList[1] == 1)
		BLEND(14);
// SkipTran31:
	texel = *pt;
	goto LEndSpan;

LNoSteps:
	texel = *pt;						// one pixel: sub edi,15, drawn at [15+edi] by scanList[0]
	pdest -= 15;

LEndSpan:
	// LEntry2_16 / LEndSpan: fstp x3, then the last pixel at [15+edi] by scanList[0]
	pspan = pspantemp->pnext;
	if (scanList[0] == 1)
		BLEND(15);
// SkipTran32:
	if (pspan)
		goto LSpanLoop;
}

#undef TADD
#undef SADV
#undef BLEND
