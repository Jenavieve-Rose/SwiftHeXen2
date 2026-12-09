// SPDX-License-Identifier: GPL-2.0-or-later
// The video driver of the reference build, adapted from WinQuake's vid_null.c: a 320 x 200 indexed
// buffer in memory that is never shown. It also owns the globals VID_WIN.C defines for the renderer.
#include "quakedef.h"
#include "winquake.h"
#include "d_local.h"

#define BASEWIDTH 320
#define BASEHEIGHT 200

viddef_t vid;
// The original game ran full screen; M_Menu_Options_f hides its mouse option unless windowed.
modestate_t modestate = MS_FULLSCREEN;

static byte vid_buffer[BASEWIDTH * BASEHEIGHT];
static short zbuffer[BASEWIDTH * BASEHEIGHT];
// A union so the cache starts on a pointer boundary, as D_InitCaches expects.
static union {
    void *alignment;
    byte bytes[SURFCACHE_SIZE_AT_320X200];
} surface_cache;

unsigned short d_8to16table[256];
unsigned d_8to24table[256];
byte globalcolormap[VID_GRADES * 256], lastglobalcolor = 0;
byte *lastsourcecolormap = NULL;

void VID_SetPalette(unsigned char *palette) { Ref_SetPalette(palette); }
void VID_ShiftPalette(unsigned char *palette) { Ref_SetPalette(palette); }

void VID_Init(unsigned char *palette) {
    vid.maxwarpwidth = vid.width = vid.conwidth = BASEWIDTH;
    vid.maxwarpheight = vid.height = vid.conheight = BASEHEIGHT;
    vid.aspect = ((float)vid.height / vid.width) * (320.0 / 240.0);
    vid.numpages = 1;
    vid.colormap = host_colormap;
    vid.fullbright = 256 - LittleLong(*((int *)vid.colormap + 2048));
    vid.buffer = vid.conbuffer = vid_buffer;
    vid.rowbytes = vid.conrowbytes = BASEWIDTH;
    Ref_SetPalette(palette);

    d_pzbuffer = zbuffer;
    D_InitCaches(surface_cache.bytes, sizeof(surface_cache.bytes));
}

void VID_Shutdown(void) {}
void VID_Update(vrect_t *rects) {}
void D_BeginDirectRect(int x, int y, byte *pbitmap, int width, int height) {}
void D_EndDirectRect(int x, int y, int width, int height) {}
// VID_WIN.C draws the loading bar straight to the display here; nothing is displayed.
void D_ShowLoadingSize(void) {}
