// SPDX-License-Identifier: GPL-2.0-or-later
// d_spr8t2.c: mixed opaque/translucent (EF_TRANSPARENT) sprite span drawing for the reference build.
//
// Translated by hand from Raven Software's x86 MASM file d_spr8t2.asm (HeXen II source release), routine
// _D_SpriteDrawSpansT, instruction for instruction, so the id386-off reference renders exactly what the
// shipped assembly rendered. Nothing here comes from any other engine or port.
//
// Register-width behaviour is kept with uint32_t/int32_t/int16_t arithmetic. x87 math runs as C float
// operations in the assembly's order (the renderer ran under single_cw: 24-bit precision, chop
// rounding; arithmetic rounding is left IEEE round-to-nearest by project decision, fistp truncates).
//
// Self-modified operands: TranPatch1..16 ("12345678h + eax") are patched by _R_TranPatch5 with the value
// of mainTransTable, so they are read here as mainTransTable. The patch routine is not translated.
//
// The routine keeps its scratch in d_varsa.asm's data (s, t, snext, tnext, sfracf, tfracf, pbase, izi,
// izistep, pz, zi8stepu, sdivz8stepu, tdivz8stepu, spancountminus1, advancetable, sstep, tstep). Every
// one of them is written before it is read within a call, so they are locals here.

#include "quakedef.h"
#include "r_local.h"
#include "d_local.h"

// d_varsa.asm: reciprocal_table. 2^31 / n, truncated, for n = 2..7; indexed as reciprocal_table-8+ecx*4,
// i.e. [ecx-2]. Only six entries exist: ecx never exceeds 7 where it is read.
static const int32_t spr8t2_reciprocal_table[6] =
{
	0x40000000, 0x2aaaaaaa, 0x20000000, 0x19999999, 0x15555555, 0x12492492
};

// The registers the unrolled pixel code carries from pixel to pixel.
typedef struct
{
	uint32_t	ebp;	// 1/z in ror-16 form: low 16 bits = integer z (bp), high 16 bits = fraction
	uint32_t	edx;	// t fraction accumulator (t's 16 fraction bits in the high half)
	uint32_t	ebx;	// s fraction accumulator (s's 16 fraction bits in the high half)
	byte		*esi;	// texel pointer
} spr8t2_regs_t;

// fistp to a 32-bit integer under single_cw: chop (truncate toward zero). A value that does not fit,
// or a NaN, stores the x87 "integer indefinite" 0x80000000 instead of being undefined as a C cast is.
static int32_t Spr8T2_Fistp (float value)
{
	if (!(value >= -2147483648.0f && value < 2147483648.0f))
		return (int32_t)0x80000000u;
	return (int32_t)value;
}

// ror reg,16
static uint32_t Spr8T2_Ror16 (uint32_t value)
{
	return (value >> 16) | (value << 16);
}

// One step after a pixel (the block after each LpN label):
//	add ebp,izistep / adc ebp,0
//	add edx,tstep / sbb eax,eax
//	add ebx,sstep / adc esi,advancetable[4+eax*4]
static void Spr8T2_Step (spr8t2_regs_t *r, uint32_t izistep, uint32_t tstep, uint32_t sstep,
	const int32_t *advancetable)
{
	uint32_t	sum, carry, tcarry, scarry;

	// QUIRK: 1/z is stepped in ror-16 form with an end-around carry. The low halves (integer z) add
	// first and their carry goes into the high halves (the fraction), not out; the carry out of bit 31
	// (from the fraction) is then added back into bit 0 (the integer). So whenever the 16-bit integer
	// add wraps (e.g. every step with a negative integer step whose sum stays >= 0), the fraction gains
	// 1/65536 that the C relative's plain izi += izistep does not have. The adc's own carry is lost.
	sum = r->ebp + izistep;
	carry = (sum < r->ebp);
	r->ebp = sum + carry;

	// sbb eax,eax: eax = -CF of the t fraction add
	sum = r->edx + tstep;
	tcarry = (sum < r->edx);
	r->edx = sum;

	sum = r->ebx + sstep;
	scarry = (sum < r->ebx);
	r->ebx = sum;

	// advancetable+4+eax*4: [1] (no t carry) or [0] (t carry: one more texture row); plus the s carry
	r->esi += advancetable[tcarry ? 0 : 1] + (int32_t)scarry;
}

// One mixed pixel (cmp bp,word ptr[2k+ecx] ... bt ax,8 / jnc SkipN ... TranPatchN, SkipN:
// mov byte ptr[k+edi],ah).
static void Spr8T2_Pixel (const spr8t2_regs_t *r, byte *pdest, const short *pz)
{
	byte	texel;

	// cmp bp,word ptr[ecx] / jl: signed 16-bit compare of the integer half of the ror-16 1/z
	if ((int16_t)(r->ebp & 0xffff) < pz[0])
		return;

	// mov ah,[esi] / cmp ah,255 / jz
	texel = *r->esi;
	if (texel == 255)
		return;

	// bt ax,8 / jnc SkipN: bit 8 of ax is bit 0 of ah, the texel. An even texel jumps to SkipN and is
	// written as it is (opaque); an odd texel is blended through the table.
	// ; mov ds:word ptr[ecx],bp  -- the z write is commented out in the assembly: no pixel, opaque or
	// blended, is written to the z-buffer.
	if ((texel & 1) == 0)
	{
		*pdest = texel;					// SkipN: mov [edi],ah
		return;
	}
	// mov al,[edi] / and eax,0ffffh / mov ah,[12345678h+eax] (TranPatchN -> mainTransTable)
	*pdest = mainTransTable[((uint32_t)texel << 8) | *pdest];
}

// d_spr8t2.asm: _D_SpriteDrawSpansT2 (also labelled _D_SpriteSpansStartT2)
//
// Globals read: cacheblock, cachewidth, d_sdivzstepu, d_tdivzstepu, d_zistepu, d_sdivzstepv,
// d_tdivzstepv, d_zistepv, d_sdivzorigin, d_tdivzorigin, d_ziorigin, d_zrowbytes, d_pzbuffer,
// d_viewbuffer, d_scantable, sadjust, tadjust, bbextents, bbextentt, mainTransTable.
// Written: the view buffer only (never the z-buffer).
void D_SpriteDrawSpansT2 (sspan_t *pspan)
{
	byte			*pbase, *pdest;
	short			*pz;
	float			sdivz8stepu, tdivz8stepu, zi8stepu;
	float			du, dv, sdivz, tdivz, zi, z, fizi, fa, fb, fc, fd, fe, ff, spancountminus1;
	uint32_t		izistep, izi;
	uint32_t		ecx, eax, ebx, ebp, edx, esi, pushed;
	int32_t			count, s, t, snext, tnext, sfracf, tfracf, pzoffset;
	uint32_t		sstep, tstep;
	int32_t			advancetable[2];
	int				entry, skip;
	spr8t2_regs_t	r;

	// --- entry: the per-call constants ---
	sdivz8stepu = d_sdivzstepu * 8.0f;	// fmul fp_8
	tdivz8stepu = d_tdivzstepu * 8.0f;
	zi8stepu = d_zistepu * 8.0f;
	pbase = cacheblock;
	fizi = d_zistepu * 2147483648.0f;	// fmul fp_64kx64k (04f000000h = 2^31)
	izistep = (uint32_t)Spr8T2_Fistp(fizi);
	izistep = Spr8T2_Ror16(izistep);		// ror eax,16

	r.ebp = r.edx = r.ebx = 0;
	r.esi = pbase;
	sstep = tstep = 0;
	advancetable[0] = advancetable[1] = 0;
	pz = NULL;
	snext = tnext = 0;
	z = zi = tdivz = sdivz = 0.0f;

	// QUIRK: the first span is skipped if its count is <= 0 (any value); after that, LNextSpan stops at
	// the first negative count, not only at DS_SPAN_LIST_END (-128) as the C relative does.
	count = pspan->count;
	if (count <= 0)
		goto LNextSpan;

LSpanLoop:
	// calculate the initial s/z, t/z, 1/z, s and t
	dv = (float)pspan->v;			// fild [4+ebx]
	du = (float)pspan->u;			// fild [0+ebx]
	fa = dv * d_sdivzstepv;
	fb = du * d_sdivzstepu;
	fc = du * d_tdivzstepu;
	// QUIRK: the two products are summed before the origin is added: (dv*stepv + du*stepu) + origin,
	// where the C relative computes (origin + dv*stepv) + du*stepu. Same for t/z and 1/z.
	sdivz = fa + fb;
	fd = dv * d_tdivzstepv;
	sdivz = sdivz + d_sdivzorigin;
	fe = dv * d_zistepv;
	tdivz = fc + fd;
	ff = du * d_zistepu;
	tdivz = tdivz + d_tdivzorigin;
	zi = ff + fe;
	zi = zi + d_ziorigin;
	fizi = zi * 2147483648.0f;		// fmul fp_64kx64k
	z = 65536.0f / zi;				// fdiv st(2),st(0) with fp_64k
	izi = (uint32_t)Spr8T2_Fistp(fizi);
	izi = Spr8T2_Ror16(izi);			// ror ebp,16: integer z in the low half

	// pz = d_pzbuffer + v*d_zrowbytes + u*2 (bytes; imul keeps the low 32 bits)
	pzoffset = (int32_t)((uint32_t)pspan->v * (uint32_t)d_zrowbytes + ((uint32_t)pspan->u << 1));
	pz = (short *)((byte *)d_pzbuffer + pzoffset);
	pdest = (byte *)d_viewbuffer + d_scantable[pspan->v] + pspan->u;
	edx = (uint32_t)tadjust;
	esi = (uint32_t)sadjust;

	ecx = (uint32_t)count;
	if (ecx > 8)						// ja LSetupNotLast1
		goto LSetupNotLast1;
	ecx--;
	if (ecx == 0)						// jz LCleanup1
		goto LCleanup1;
	spancountminus1 = (float)(int32_t)ecx;	// fild spancountminus1
	s = Spr8T2_Fistp(z * sdivz);
	t = Spr8T2_Fistp(z * tdivz);
	fa = d_zistepu * spancountminus1;
	fb = d_tdivzstepu * spancountminus1;
	fc = spancountminus1 * d_sdivzstepu;
	zi = zi + fa;
	tdivz = tdivz + fb;
	sdivz = sdivz + fc;
	z = 65536.0f / zi;
	goto LFDIVInFlight1;

LCleanup1:
	s = Spr8T2_Fistp(z * sdivz);
	t = Spr8T2_Fistp(z * tdivz);
	goto LFDIVInFlight1;

LSetupNotLast1:
	s = Spr8T2_Fistp(z * sdivz);
	t = Spr8T2_Fistp(z * tdivz);
	zi = zi + zi8stepu;
	sdivz = sdivz + sdivz8stepu;
	tdivz = tdivz8stepu + tdivz;		// fld tdivz8stepu / faddp st(2),st(0)
	z = 65536.0f / zi;

LFDIVInFlight1:
	esi = esi + (uint32_t)s;			// add esi,s (esi = sadjust)
	edx = edx + (uint32_t)t;			// add edx,t (edx = tadjust)
	ebp = (uint32_t)bbextentt;			// QUIRK (see LNoSteps): ebp now holds bbextentt, not 1/z
	// cmp esi,ebx / ja LClampHighOrLow0 (unsigned) / jg LClampHigh0 (signed) else xor esi,esi
	if (esi > (uint32_t)bbextents)
	{
		if ((int32_t)esi > bbextents)
			esi = (uint32_t)bbextents;
		else
			esi = 0;
	}
	s = (int32_t)esi;
	sfracf = (int32_t)(esi << 16);
	if (edx > ebp)						// LClampHighOrLow1
	{
		if ((int32_t)edx > (int32_t)ebp)
			edx = ebp;
		else
			edx = 0;
	}
	t = (int32_t)edx;
	tfracf = (int32_t)(edx << 16);
	// esi = pbase + (s >> 16) + (t >> 16) * cachewidth (sar; imul keeps the low 32 bits)
	r.esi = pbase + (int32_t)((uint32_t)(s >> 16) + (uint32_t)(t >> 16) * (uint32_t)cachewidth);
	r.ebp = ebp;
	if (ecx <= 8)						// jna LLastSegment
		goto LLastSegment;

LNotLastSegment:
	snext = Spr8T2_Fistp(z * sdivz);
	tnext = Spr8T2_Fistp(z * tdivz);
	ecx -= 8;
	pushed = ecx;						// push ecx
	ebp = (uint32_t)sadjust + (uint32_t)snext;
	ecx = (uint32_t)tadjust + (uint32_t)tnext;
	// QUIRK: snext/tnext clamp low to 2048 (C: 8), and the low test (signed) comes before the high
	// test (unsigned ja); a value clamped low is not then tested high.
	if ((int32_t)ebp < 2048)			// LClampLow2
		ebp = 2048;
	else if (ebp > (uint32_t)bbextents)	// LClampHigh2
		ebp = (uint32_t)bbextents;
	if ((int32_t)ecx < 2048)			// LClampLow3
		ecx = 2048;
	else if (ecx > (uint32_t)bbextentt)	// LClampHigh3
		ecx = (uint32_t)bbextentt;
	snext = (int32_t)ebp;
	tnext = (int32_t)ecx;
	ebp -= (uint32_t)s;
	ecx -= (uint32_t)t;
	// QUIRK: the 8-pixel steps are delta/8 split as integer = delta sar 19 and fraction = delta shl 13,
	// so the fraction keeps the 3 bits the C relative's (delta >> 3) drops (16.19 stepping). After the
	// 8 steps the accumulators land exactly on snext/tnext.
	eax = (uint32_t)((int32_t)ecx >> 19);
	edx = (uint32_t)((int32_t)ebp >> 19);
	if (eax != 0)						// jz LIsZero
		eax = eax * (uint32_t)cachewidth;
	eax += edx;
	advancetable[1] = (int32_t)eax;
	eax += (uint32_t)cachewidth;
	sstep = ebp << 13;
	advancetable[0] = (int32_t)eax;
	tstep = ecx << 13;
	r.edx = (uint32_t)tfracf;
	r.ebx = (uint32_t)sfracf;
	r.ebp = izi;

	Spr8T2_Pixel(&r, pdest + 0, pz + 0);		// TranPatch1
	Spr8T2_Step(&r, izistep, tstep, sstep, advancetable);	// Lp1
	Spr8T2_Pixel(&r, pdest + 1, pz + 1);		// TranPatch2
	Spr8T2_Step(&r, izistep, tstep, sstep, advancetable);	// Lp2
	Spr8T2_Pixel(&r, pdest + 2, pz + 2);		// TranPatch3
	Spr8T2_Step(&r, izistep, tstep, sstep, advancetable);	// Lp3
	Spr8T2_Pixel(&r, pdest + 3, pz + 3);		// TranPatch4
	Spr8T2_Step(&r, izistep, tstep, sstep, advancetable);	// Lp4
	Spr8T2_Pixel(&r, pdest + 4, pz + 4);		// TranPatch5
	Spr8T2_Step(&r, izistep, tstep, sstep, advancetable);	// Lp5

	eax = pushed;						// pop eax
	if (eax > 8)
		goto LSetupNotLast2;
	eax--;
	if (eax == 0)						// jz LFDIVInFlight2: one pixel left, nothing to set up
		goto LFDIVInFlight2;
	spancountminus1 = (float)(int32_t)eax;
	fa = d_zistepu * spancountminus1;
	fb = d_tdivzstepu * spancountminus1;
	zi = zi + fa;
	fc = spancountminus1 * d_sdivzstepu;
	tdivz = tdivz + fb;
	sdivz = sdivz + fc;
	z = 65536.0f / zi;
	goto LFDIVInFlight2;

LSetupNotLast2:
	zi = zi + zi8stepu;
	sdivz = sdivz + sdivz8stepu;
	tdivz = tdivz8stepu + tdivz;
	z = 65536.0f / zi;

LFDIVInFlight2:
	pushed = eax;						// push eax
	Spr8T2_Pixel(&r, pdest + 5, pz + 5);		// TranPatch6
	Spr8T2_Step(&r, izistep, tstep, sstep, advancetable);	// Lp6
	Spr8T2_Pixel(&r, pdest + 6, pz + 6);		// TranPatch7
	Spr8T2_Step(&r, izistep, tstep, sstep, advancetable);	// Lp7
	Spr8T2_Pixel(&r, pdest + 7, pz + 7);		// TranPatch8
	Spr8T2_Step(&r, izistep, tstep, sstep, advancetable);	// Lp8

	pdest += 8;
	pz += 8;							// add ecx,16 (bytes)
	// QUIRK: the texel pointer and the fraction accumulators carry on from the stepping; only the
	// s and t used for the next delta are set to snext/tnext (exact, see the 16.19 note above).
	tfracf = (int32_t)r.edx;
	sfracf = (int32_t)r.ebx;
	s = snext;
	t = tnext;
	izi = r.ebp;
	ecx = pushed;						// pop ecx
	if (ecx > 8)
		goto LNotLastSegment;

LLastSegment:
	// ecx = steps in the last segment (pixels - 1), 0..7
	if (ecx == 0)
		goto LNoSteps;
	snext = Spr8T2_Fistp(z * sdivz);
	tnext = Spr8T2_Fistp(z * tdivz);
	ebx = (uint32_t)tadjust;
	eax = (uint32_t)sadjust;
	eax += (uint32_t)snext;
	ebx += (uint32_t)tnext;
	if ((int32_t)eax < 2048)			// LClampLow4
		eax = 2048;
	else if (eax > (uint32_t)bbextents)	// LClampHigh4
		eax = (uint32_t)bbextents;
	snext = (int32_t)eax;
	if ((int32_t)ebx < 2048)			// LClampLow5
		ebx = 2048;
	else if (ebx > (uint32_t)bbextentt)	// LClampHigh5
		ebx = (uint32_t)bbextentt;
	if (ecx == 1)
		goto LOnlyOneStep;
	eax -= (uint32_t)s;
	ebx -= (uint32_t)t;
	eax += eax;							// add eax,eax (wraps)
	ebx += ebx;
	// QUIRK: step = high 32 bits of (2*delta) * trunc(2^31/n), signed: a floor division by n through a
	// truncated reciprocal, where the C relative divides with truncation toward zero.
	ebp = (uint32_t)(int32_t)(((int64_t)(int32_t)eax * (int64_t)spr8t2_reciprocal_table[ecx - 2]) >> 32);
	edx = (uint32_t)(int32_t)(((int64_t)(int32_t)ebx * (int64_t)spr8t2_reciprocal_table[ecx - 2]) >> 32);

LSetEntryvec:
	// ebp = s step, edx = t step (16.16)
	entry = (int)ecx + 1;				// spr8T2entryvec_table[ecx] = Spr8Entry(ecx+1)_8T2
	eax = edx;
	ecx = (uint32_t)((int32_t)ebp >> 16);
	edx = (uint32_t)((int32_t)edx >> 16);
	if (edx != 0)						// jz LIsZeroLast
		edx = edx * (uint32_t)cachewidth;
	edx += ecx;
	advancetable[1] = (int32_t)edx;
	edx += (uint32_t)cachewidth;
	ebp <<= 16;
	r.ebx = (uint32_t)sfracf;
	eax <<= 16;
	advancetable[0] = (int32_t)edx;
	tstep = eax;
	sstep = ebp;
	r.edx = (uint32_t)tfracf;
	r.ebp = izi;

	// ret into Spr8EntryN_8T2: edi and ecx are biased down by (8-N) pixels so the hardwired offsets
	// [k+edi] / [2k+ecx] of the 8-pixel block land on the span; skip is that bias.
	// (Spr8Entry2_8T2 also does "mov al,[esi]", which has no effect: al is reloaded before use.)
	skip = 8 - entry;
	switch (entry)
	{
	case 8:								// Spr8Entry8_8T2
		Spr8T2_Pixel(&r, pdest + 0 - skip, pz + 0 - skip);	// TranPatch9
		Spr8T2_Step(&r, izistep, tstep, sstep, advancetable);	// Lp9
	case 7:								// LLEntry7_8
		Spr8T2_Pixel(&r, pdest + 1 - skip, pz + 1 - skip);	// TranPatch10
		Spr8T2_Step(&r, izistep, tstep, sstep, advancetable);	// Lp10
	case 6:								// LLEntry6_8
		Spr8T2_Pixel(&r, pdest + 2 - skip, pz + 2 - skip);	// TranPatch11
		Spr8T2_Step(&r, izistep, tstep, sstep, advancetable);	// Lp11
	case 5:								// LLEntry5_8
		Spr8T2_Pixel(&r, pdest + 3 - skip, pz + 3 - skip);	// TranPatch12
		Spr8T2_Step(&r, izistep, tstep, sstep, advancetable);	// Lp12
	case 4:								// LLEntry4_8
		Spr8T2_Pixel(&r, pdest + 4 - skip, pz + 4 - skip);	// TranPatch13
		Spr8T2_Step(&r, izistep, tstep, sstep, advancetable);	// Lp13
	case 3:								// LLEntry3_8
		Spr8T2_Pixel(&r, pdest + 5 - skip, pz + 5 - skip);	// TranPatch14
		Spr8T2_Step(&r, izistep, tstep, sstep, advancetable);	// Lp14
	case 2:								// LLEntry2_8
	default:
		Spr8T2_Pixel(&r, pdest + 6 - skip, pz + 6 - skip);	// TranPatch15
		Spr8T2_Step(&r, izistep, tstep, sstep, advancetable);	// Lp15
		break;
	}
	goto LEndSpan;

LNoSteps:
	// One pixel: mov ecx,pz / sub edi,7 / sub ecx,14 / jmp LEndSpan.
	// QUIRK: ebp is not reloaded from izi here. After a span that is longer than 8 it holds the
	// stepped 1/z (correct), but for a span of count 1 it still holds bbextentt from LFDIVInFlight1,
	// so the z test compares (int16)(bbextentt & 0xffff) with the z-buffer. bbextentt is
	// (height << 16) - 1, so that is -1: a 1-pixel span draws only where the z-buffer value is <= -1.
	skip = 7;
	goto LEndSpan;

LOnlyOneStep:
	eax -= (uint32_t)s;
	ebx -= (uint32_t)t;
	ebp = eax;
	edx = ebx;
	goto LSetEntryvec;

LEndSpan:
	Spr8T2_Pixel(&r, pdest + 7 - skip, pz + 7 - skip);	// TranPatch16, Lp16 (no step after it)

LNextSpan:
	pspan++;							// add ebx,12
	count = pspan->count;
	if (count > 0)						// jg LSpanLoop
		goto LSpanLoop;
	if (count == 0)						// jz LNextSpan
		goto LNextSpan;
}
