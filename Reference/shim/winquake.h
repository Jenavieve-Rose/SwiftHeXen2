// SPDX-License-Identifier: GPL-2.0-or-later
// Stands in for WINQUAKE.H: only the names the portable engine files read from the Windows drivers.
#ifndef REFERENCE_WINQUAKE_H
#define REFERENCE_WINQUAKE_H

#include <windows.h>

typedef enum { MS_WINDOWED, MS_FULLSCREEN, MS_FULLDIB, MS_UNINIT } modestate_t;
extern modestate_t modestate;

// The copy-protection result (SYS_WIN.C). CMD.C registers no commands without it.
extern qboolean LegitCopy;

#endif
