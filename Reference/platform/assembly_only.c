// SPDX-License-Identifier: GPL-2.0-or-later
// What is left of the routines Raven's source release holds only as x86 assembly.
//
// HeXen II's additions to Quake's software renderer (translucent surfaces, water, sprites and every
// alias-model routine) were written straight in MASM, with no C form. They are compiled from our scalar
// translation in translated/ (design doc D-10, chunks 5.2-5.4); no stub is left.
//
// The assembly patches its own code for the surface format. The C paths have nothing to patch
// (WinQuake's nonintel.c).
void R_SurfacePatch(void) {}
