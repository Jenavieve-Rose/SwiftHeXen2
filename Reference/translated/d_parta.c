// SPDX-License-Identifier: GPL-2.0-or-later
// D_DrawParticle, the software particle drawer of HeXen II, in scalar C.
//
// Raven's d_parta.asm translated to scalar C by the SwiftHeXen2 project, routine for routine, in the
// assembly's order of operations (design doc D-10). The file replaces the C D_DrawParticle of d_part.c,
// which is WinQuake's and draws every particle opaque. Raven's assembly adds translucent particles: a
// particle whose colour, truncated to an integer, has any bit set in bits 8..15 (HeXen II uses colours
// 256..511 for this, r_part.c) is blended through transTable (gfx/tinttab.lmp, loaded by R_InitParticles).
//
// Public routines: _D_DrawParticle is the only callable one; R_DrawParticles (r_part.c) calls it once per
// particle (several times for pt_rain and pt_snow, with the origin moved between calls). The other public
// labels, DP_1x1..DP_4x4 and DP_T1x1..DP_T4x4, are jump targets of d_varsa.asm's DP_EntryTable and
// DP_EntryTransTable, entered with _D_DrawParticle's registers live and leaving through its epilogue; they
// are static functions here, called the way the jump tables dispatch them.
//
// Floating point: the renderer ran with the x87 under single_cw (Sys_LowFPPrecision is set around
// R_RenderView, and R_DrawParticles runs inside it): 24-bit precision, chop rounding. Float arithmetic here
// is IEEE single precision rounded to nearest, like every other C path of the reference (design doc D-20).
// No control word is loaded in this file, so every fistp chops: a C cast, with the x87 "integer indefinite"
// 0x80000000 for a value out of int32 range or a NaN.
//
// The routine keeps its scratch in d_varsa.asm's data (DP_u, DP_v, DP_Color, DP_Pix, izi). Every one is
// written before it is read within a call, so they are locals here.

#include "quakedef.h"
#include "r_local.h"
#include "d_local.h"

extern byte	*transTable;	// r_part.c; the assembly loads the pointer's value from _transTable

// fistp under single_cw: truncation toward zero. A value outside int32 (or a NaN) stores the x87
// "integer indefinite", 0x80000000, where a C cast would be undefined.
static int32_t DP_Fistp (float value)
{
	if (!(value >= -2147483648.0f && value < 2147483648.0f))
		return (int32_t)0x80000000u;
	return (int32_t)value;
}

// One pixel of the opaque drawers:
//	cmp word ptr[z],bp / jg skip / mov word ptr[z],bp / mov byte ptr[dest],cl
// QUIRK: the depth test is a signed 16-bit compare against bp, the low 16 bits of izi (the C compares the
// short with the full int izi). The two agree while izi fits in 16 bits, which it does for z >= 8.
static void DP_Plot (byte *pdest, short *pz, int16_t z, byte color)
{
	if (*pz > z)
		return;
	*pz = z;
	*pdest = color;
}

// One pixel of the translucent drawers (DP_T*, LTDefault):
//	cmp word ptr[z],bp / jg skip / mov word ptr[z],bp
//	mov cl,[dest] / mov cl,[table+ecx] / mov [dest],cl
// ch holds the particle's colour byte, so the index is colour * 256 + destination: the particle colour
// picks the row, the pixel already on screen the column. A translucent pixel that passes writes depth too.
static void DP_PlotT (byte *pdest, short *pz, int16_t z, uint32_t ch_row, const byte *table)
{
	if (*pz > z)
		return;
	*pz = z;
	*pdest = table[ch_row | *pdest];
}

// Advance a depth pointer by a byte count (d_zrowbytes), as the assembly addresses the z-buffer.
static short *DP_ZRow (short *pz, uint32_t bytes)
{
	return (short *)((byte *)pz + bytes);
}

// The unrolled n x n opaque drawers. Rows are d_zrowbytes apart in depth and screenwidth apart on screen;
// pixels go left to right, rows top to bottom (DP_4x4 re-bases both pointers by two rows after row 1, which
// addresses the same pixels).
static void DP_Square (int n, byte *pdest, short *pz, int16_t z, byte color)
{
	int	row, col;

	for (row = 0 ; row < n ; row++)
	{
		for (col = 0 ; col < n ; col++)
			DP_Plot (pdest + col, pz + col, z, color);
		pdest += screenwidth;
		pz = DP_ZRow (pz, d_zrowbytes);
	}
}

// The unrolled n x n translucent drawers, same pixel order.
static void DP_SquareT (int n, byte *pdest, short *pz, int16_t z, uint32_t ch_row, const byte *table)
{
	int	row, col;

	for (row = 0 ; row < n ; row++)
	{
		for (col = 0 ; col < n ; col++)
			DP_PlotT (pdest + col, pz + col, z, ch_row, table);
		pdest += screenwidth;
		pz = DP_ZRow (pz, d_zrowbytes);
	}
}

// DP_1x1
static void DP_1x1 (byte *pdest, short *pz, int16_t z, byte color) { DP_Square (1, pdest, pz, z, color); }
// DP_2x2
static void DP_2x2 (byte *pdest, short *pz, int16_t z, byte color) { DP_Square (2, pdest, pz, z, color); }
// DP_3x3
static void DP_3x3 (byte *pdest, short *pz, int16_t z, byte color) { DP_Square (3, pdest, pz, z, color); }
// DP_4x4
static void DP_4x4 (byte *pdest, short *pz, int16_t z, byte color) { DP_Square (4, pdest, pz, z, color); }

// DP_T1x1 .. DP_T4x4: each starts with "mov eax,[_transTable]".
// DP_T1x1
static void DP_T1x1 (byte *pdest, short *pz, int16_t z, uint32_t ch_row) { DP_SquareT (1, pdest, pz, z, ch_row, transTable); }
// DP_T2x2
static void DP_T2x2 (byte *pdest, short *pz, int16_t z, uint32_t ch_row) { DP_SquareT (2, pdest, pz, z, ch_row, transTable); }
// DP_T3x3
static void DP_T3x3 (byte *pdest, short *pz, int16_t z, uint32_t ch_row) { DP_SquareT (3, pdest, pz, z, ch_row, transTable); }
// DP_T4x4
static void DP_T4x4 (byte *pdest, short *pz, int16_t z, uint32_t ch_row) { DP_SquareT (4, pdest, pz, z, ch_row, transTable); }

// _D_DrawParticle
void D_DrawParticle (particle_t *pparticle)
{
	float		l0, l1, l2, x, y, z, zi, fu, fv;
	int32_t		u, v, color, izi, pix;
	uint32_t	rows, cols, colorbyte, ch;
	int16_t		z16;
	byte		*pdest;
	short		*pz;

	if (Ref_SkipsDrawing ())
		return;	// reference: replay draws nothing (as patches/50-replay-trace.patch does to the C form)

	// transform: local = org - r_origin; each dot product sums as (a0*b0 + a1*b1) + a2*b2.
	l0 = pparticle->org[0] - r_origin[0];
	l1 = pparticle->org[1] - r_origin[1];
	l2 = pparticle->org[2] - r_origin[2];
	z = (r_ppn[0] * l0 + r_ppn[1] * l1) + r_ppn[2] * l2;

	// fld st(0) / fdivr float_1: 1/z is formed before the clip test, in single precision (the C divides
	// in double).
	zi = 1.0f / z;

	// fcomp float_particle_z_clip / test ah,1 / jnz LPop6AndDone
	// QUIRK: C0 is set for "less" and for "unordered", so a NaN depth is rejected; the C's
	// "transformed[2] < PARTICLE_Z_CLIP" lets a NaN through.
	if (!(z >= 8.0f))
		return;

	y = (r_pup[0] * l0 + r_pup[1] * l1) + r_pup[2] * l2;
	x = (l0 * r_pright[0] + l1 * r_pright[1]) + l2 * r_pright[2];

	// project. The +0.5 is a single-precision add (the C's 0.5 is a double constant).
	fu = (x * zi + xcenter) + 0.5f;
	fv = (ycenter - y * zi) + 0.5f;
	u = DP_Fistp (fu);		// fistp DP_u: chop
	v = DP_Fistp (fv);		// fistp DP_v: chop

	// signed clip tests, v before u on each side (same outcome as the C's order)
	if (v > d_vrectbottom_particle)
		return;
	if (u > d_vrectright_particle)
		return;
	if (v < d_vrecty)
		return;
	if (u < d_vrectx)
		return;

	// fld [12+edi] / fistp DP_Color
	// QUIRK: the float colour is chopped to a 32-bit integer; only its low 16 bits (cx) are used. The C
	// converts the float straight to a byte.
	color = DP_Fistp (pparticle->color);

	// edi = d_viewbuffer + u + d_scantable[v]; edx = d_pzbuffer + v * d_zrowbytes + u * 2 (byte offsets,
	// 32-bit imul). The C uses d_zwidth shorts; d_zrowbytes = 2 * d_zwidth, so the address is the same.
	pdest = d_viewbuffer + u + d_scantable[v];
	pz = (short *)((byte *)d_pzbuffer + (int32_t)((uint32_t)v * d_zrowbytes + (uint32_t)u * 2));

	// fistp izi: chop of zi * 32768.0 (single precision)
	izi = DP_Fistp (zi * 32768.0f);
	z16 = (int16_t)izi;		// bp: only the low 16 bits are compared and stored

	// QUIRK: "shr eax,cl" is a logical shift of izi with the count masked to 5 bits (the C's >> is
	// arithmetic and undefined for a negative d_pix_shift, which d_modech.c gives for vrect widths of
	// 2720 and up). The clamp compares are signed: below d_pix_min gives d_pix_min with no max test, else
	// above d_pix_max gives d_pix_max.
	pix = (int32_t)((uint32_t)izi >> ((uint32_t)d_pix_shift & 31));
	if (pix < d_pix_min)
		pix = d_pix_min;
	else if (pix > d_pix_max)
		pix = d_pix_max;

	// mov cx,word ptr[DP_Color]: cl = colour byte, ch = bits 8..15 of the chopped colour.
	colorbyte = (uint32_t)color & 0xff;
	ch = ((uint32_t)color >> 8) & 0xff;

	// QUIRK (the whole HeXen II change): a particle is translucent when ch is non-zero. Colours 256..511
	// blend palette index (colour & 255) over the screen; so does any colour whose bits 8..15 are not all
	// clear (a negative colour, or 512..65535); colours 65536 and up with clear bits 8..15 draw opaque.
	// Opaque particles draw the low byte, as the C does for 0..255.

	// test ebx,ebx / jnz LDefault ; cmp eax,4 / ja LDefault (unsigned)
	if (d_y_aspect_shift == 0 && (uint32_t)pix <= 4)
	{
		// QUIRK: pix is never 0 here (d_modech.c keeps d_pix_min >= 1). If it were, the assembly would jump
		// through the dword before the table (DP_Pix) and crash; this translation draws nothing.
		if (pix == 0)
			return;

		if (ch == 0)
		{
			// jmp dword ptr[DP_EntryTable-4+eax*4]
			switch (pix)
			{
			case 1: DP_1x1 (pdest, pz, z16, (byte)colorbyte); break;
			case 2: DP_2x2 (pdest, pz, z16, (byte)colorbyte); break;
			case 3: DP_3x3 (pdest, pz, z16, (byte)colorbyte); break;
			case 4: DP_4x4 (pdest, pz, z16, (byte)colorbyte); break;
			}
		}
		else
		{
			// Trans: and ecx,0ffh / mov ch,cl / jmp dword ptr[DP_EntryTransTable-4+eax*4]
			// ch now holds the colour byte, the transTable row.
			switch (pix)
			{
			case 1: DP_T1x1 (pdest, pz, z16, colorbyte << 8); break;
			case 2: DP_T2x2 (pdest, pz, z16, colorbyte << 8); break;
			case 3: DP_T3x3 (pdest, pz, z16, colorbyte << 8); break;
			case 4: DP_T4x4 (pdest, pz, z16, colorbyte << 8); break;
			}
		}
		return;
	}

	// LDefault / LTDefault: pix columns, (pix << d_y_aspect_shift) rows (shl count masked to 5 bits).
	// Columns go right to left (eax counts pix down to 1 and addresses [eax-1]), rows top to bottom. Both
	// loops are "dec / jnz", so a zero count would run 2^32 times; neither count can be zero here.
	rows = (uint32_t)pix << ((uint32_t)d_y_aspect_shift & 31);

	if (ch == 0)
	{
		// LDefault / LGenRowLoop / LGenColLoop
		do
		{
			cols = (uint32_t)pix;
			do
			{
				DP_Plot (pdest + cols - 1, pz + cols - 1, z16, (byte)colorbyte);
			} while (--cols != 0);
			pz = DP_ZRow (pz, d_zrowbytes);
			pdest += screenwidth;
		} while (--rows != 0);
	}
	else
	{
		// LTDefault: and ecx,0ffh / mov ch,cl / esi = transTable. "mov cl,[_d_y_aspect_shift]" then
		// clobbers cl, which is harmless: cl is reloaded from the screen before every lookup.
		// LTGenRowLoop / LTGenColLoop
		do
		{
			cols = (uint32_t)pix;
			do
			{
				DP_PlotT (pdest + cols - 1, pz + cols - 1, z16, colorbyte << 8, transTable);
			} while (--cols != 0);
			pz = DP_ZRow (pz, d_zrowbytes);
			pdest += screenwidth;
		} while (--rows != 0);
	}
}
