// SPDX-License-Identifier: GPL-2.0-or-later
// D_DrawSingleZSpans, the z-buffer test of HeXen II's translucent surfaces, in scalar C.
//
// Translated from Raven Software's x86 assembly (d_draw.asm, label _D_DrawSingleZSpans), which the
// source release holds in no C form. It reads the z-buffer for one span and writes, for every pixel,
// whether the translucent surface is in front there: scanList[] and ZScanCount. It never writes the
// z-buffer. The rest of d_draw.asm has C forms in the engine (D_DrawSpans8, D_DrawZSpans).
//
// The x87 code ran under single_cw: float arithmetic, and fistp truncating. Float sums follow the
// assembly's order, which is not the order of D_DrawZSpans in D_SCAN.C.

#include "quakedef.h"
#include "r_local.h"
#include "d_local.h"

extern int ZScanCount;	// d_scan.c; the assembly's _ZScanCount

// fistp under single_cw: truncation toward zero. A value outside int32 (or a NaN) stores the x87
// "integer indefinite", 0x80000000, where a C cast would be undefined.
static int32_t D_FistpTrunc (float value)
{
	if (!(value >= -2147483648.0f && value < 2147483648.0f))
		return (int32_t)0x80000000u;
	return (int32_t)value;
}

// d_draw.asm: LZDraw2 (the loop of _D_DrawSingleZSpans, counting up the z step).
// pz: the span's first z-buffer word; izi: 1/z in 2.30 fixed point (edx); izistep: its step (ebx);
// count: pixels still to test (ecx), counted down. The pixel at distance count-1 from the end of the
// span is flagged in scanList[count - 1] ("_scanList + ecx - 1"), so the span's first pixel is
// scanList[spancount - 1] and its last is scanList[0].
static void D_ZScanLoop (short *pz, uint32_t izi, uint32_t izistep, uint32_t count)
{
	uint32_t	eax;

	do
	{
		eax = izi;			// mov eax,edx
		izi += izistep;		// add edx,ebx
		eax >>= 16;			// shr eax,16 (logical shift)
		scanList[count - 1] = 1;
		// cmp word ptr[edi],ax / jle LZSkip: a signed 16-bit compare of the z-buffer word against the
		// low 16 bits of izi>>16. Visible (1) when the stored z is less than or equal.
		if (!((int16_t)*pz <= (int16_t)(uint16_t)eax))
		{
			scanList[count - 1] = 0;
			ZScanCount += 1;	// add _ZScanCount,1
		}
// LZSkip:
		pz++;				// add edi,2
	} while (--count != 0);	// dec ecx / jnz LZDraw2
}

/*
=============
D_DrawSingleZSpans

d_draw.asm: _D_DrawSingleZSpans. Despite the "Spans" it handles only the span it is given: it never
follows pspan->pnext. The z-buffer is read, never written.
=============
*/
void D_DrawSingleZSpans (espan_t *pspan)
{
	union { float f; uint32_t i; }	zistepbits;
	float		u, v, zi;
	uint32_t	izistep, izi, count;
	short		*pz;

	ZScanCount = 0;		// mov _ZScanCount,0

	// mov eax,_d_zistepu / test eax,eax / jz LFNegSpan2: a test of the float's bits, so only +0.0
	// (not -0.0) takes the "negative" path.
	zistepbits.f = d_zistepu;
	if (zistepbits.i == 0)
		goto LFNegSpan2;

	// fld _d_zistepu / fmul Float2ToThe31nd / fistp izistep
	izistep = (uint32_t)D_FistpTrunc(d_zistepu * 2147483648.0f);

// LFSpanLoop2:
	// fild v / fild u / fmul _d_zistepu / fxch / fmul _d_zistepv / fxch / fadd _d_ziorigin / faddp:
	// zi = (u*zistepu + ziorigin) + v*zistepv
	u = (float)pspan->u;
	v = (float)pspan->v;
	zi = (u * d_zistepu + d_ziorigin) + v * d_zistepv;
	// edi = d_pzbuffer + v*d_zrowbytes + u*2 (bytes)
	pz = (short *)((byte *)d_pzbuffer + (int32_t)((uint32_t)pspan->v * d_zrowbytes)) + pspan->u;
	count = (uint32_t)pspan->count;

	// fcom float_point5 / fnstsw ax / test ah,045h / jz LClamp2: clamps when zi > 0.5 (ordered).
	if (zi > 0.5f)
	{
// LClamp2:
		izi = 0x40000000u;	// mov edx,040000000h
		izistep = 0;		// xor ebx,ebx: the clamp also zeroes the step for the whole span
	}
	else
	{
		izi = (uint32_t)D_FistpTrunc(zi * 2147483648.0f);	// fmul Float2ToThe31nd / fistp izi
	}
// LZDraw2:
	D_ZScanLoop(pz, izi, izistep, count);
	return;	// pop esi / jmp LFDone2

LFNegSpan2:
	// fmul FloatMinus2ToThe31nd / fistp izistep. Only reached for d_zistepu == +0.0, so this is 0.
	izistep = (uint32_t)D_FistpTrunc(d_zistepu * -2147483648.0f);

// LFNegSpanLoop2: the same set-up as LFSpanLoop2.
	u = (float)pspan->u;
	v = (float)pspan->v;
	zi = (u * d_zistepu + d_ziorigin) + v * d_zistepv;
	pz = (short *)((byte *)d_pzbuffer + (int32_t)((uint32_t)pspan->v * d_zrowbytes)) + pspan->u;
	count = (uint32_t)pspan->count;

	if (zi > 0.5f)
	{
// LClampNeg2:
		izi = 0x40000000u;
		izistep = 0;
	}
	else
	{
		izi = (uint32_t)D_FistpTrunc(zi * 2147483648.0f);
	}

// LZDrawNeg2: the first pixel only. It subtracts the step and, unlike LZDraw2, does NOT add to
// ZScanCount when the pixel is hidden. Its "jnz LZDraw2" then runs the rest in the counting loop.
	{
		uint32_t	eax;

		eax = izi;
		izi -= izistep;		// sub edx,ebx
		eax >>= 16;
		scanList[count - 1] = 1;
		if (!((int16_t)*pz <= (int16_t)(uint16_t)eax))
			scanList[count - 1] = 0;	// no "add _ZScanCount,1" here
// LZSkip2:
		pz++;
		if (--count != 0)
			D_ZScanLoop(pz, izi, izistep, count);	// jnz LZDraw2
	}
// LFDone2:
}
