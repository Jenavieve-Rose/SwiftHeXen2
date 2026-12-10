// SPDX-License-Identifier: GPL-2.0-or-later
// The `screenshot` capture mode (design doc chunk 8.9): Screen.c's `screenshot` command on a known screen.
//
// It fills the 320 by 200 screen with the pattern (3x + 5y) mod 256, then runs SCR_ScreenShot_f twice, which
// writes shots/hexen00.pcx and shots/hexen01.pcx in the game folder (com_gamedir) with WritePCXfile and host_basepal and
// prints "Wrote ..." for each. verify_screenshot.py hashes the first; AppTests/ScreenshotTests.swift encodes
// the same screen with PCXImage and must give the same hash.
#include "quakedef.h"

void SCR_ScreenShot_f(void);

void Ref_ScreenshotCapture(void) {
    int x, y;
    for (y = 0; y < vid.height; ++y) {
        for (x = 0; x < vid.width; ++x) vid.buffer[y * vid.rowbytes + x] = (byte)((x * 3 + y * 5) & 255);
    }
    // v1.12's COM_InitFilesystem always makes `portals` the game folder (com_gamedir), even when the run has
    // no mission pack, and SCR_ScreenShot_f creates only its `shots` folder.
    Sys_mkdir(com_gamedir);
    SCR_ScreenShot_f();
    SCR_ScreenShot_f();
}
