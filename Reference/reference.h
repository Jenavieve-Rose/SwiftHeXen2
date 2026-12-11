// SPDX-License-Identifier: GPL-2.0-or-later
// Included before every file of the reference build. Developer-only: no engine state is shared with Swift.
//
// Raven's source was written for 32-bit Windows and Visual C++ 5. This header gives it the same
// ground to stand on under clang for arm64, so the engine's own files need few patches.
#ifndef REFERENCE_H
#define REFERENCE_H

// Every system header the engine or the harness uses.
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <fnmatch.h>
#include <math.h>
#include <setjmp.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>

// Visual C++ spellings. Its inline functions are private to each file; GNU C89's are not.
#define _inline static __inline__
#define __inline static __inline__
#define __cdecl
#define stricmp strcasecmp
#define strcmpi strcasecmp
#define strnicmp strncasecmp
#define _strnicmp strncasecmp
#define DebugBreak() abort()
char *strlwr(char *text);

// The harness's injected clock, seeded random generator and palette record (capture.c).
double Ref_Time(void);
int Ref_Rand(void);
#define rand Ref_Rand
// Its range too: the engine scales rand() by 1.0/RAND_MAX, and macOS's RAND_MAX is 0x7fffffff.
#undef RAND_MAX
#define RAND_MAX 0x7fff
// Raven's engine reads every number with the C library's atof. The shipped game linked Visual C++ 5's,
// which reads decimals only: no hexadecimal (C99) and no inf or nan. Design doc D-12.
double Ref_Atof(const char *text);
#define atof Ref_Atof
void Ref_SetPalette(const unsigned char *rgb);

// A system global that only the v1.12 program has; see REF_PROGRAM_V111 in build.py.
void Ref_SetPlayerClassGlobal(float playerClass);

// Capture hooks, called from the engine through patches/30-capture-hooks.patch.
void Ref_SpawnComplete(void);
void Ref_HostStep(double frameDuration);

// The spawn trace (capture_spawn.c), called through patches/40-spawn-trace.patch.
void Ref_EntitiesLoading(void);
void Ref_EntitiesLoaded(void);
void Ref_SpawnEntity(int entity, const char *className);
void Ref_BuiltinCall(int slot);
void Ref_PointerWrite(int op, int address, const int *value, int words);
void Ref_SpawnCapture(void);
void Ref_RunHostFrame(void);

// Console text, as Con_Printf formats it.
void Ref_ConsolePrint(const char *text);

// The host capture mode (capture_host.c).
void Ref_RegisterHostCommands(void);
void Ref_HostCapture(void);

// The demo capture modes (capture_demo.c), called through patches/50-replay-trace.patch.
int Ref_SkipsDrawing(void);
void Ref_DemoRecord(int size);
void Ref_MessageStart(int offset);
void Ref_MessageCommand(int command);
void Ref_RecordDemoCapture(void);
void Ref_ReplayCapture(void);


// The frame capture mode (capture_frame.c), called through patches/65-frame-stages.patch.
void Ref_RenderStage(const char *stage);
void Ref_FrameCapture(void);

// The hud capture mode (capture_hud.c).
void Ref_HudCapture(void);

// capture_play.c
struct edict_s;
void Ref_PlayTouch(struct edict_s *touched, struct edict_s *toucher);
void Ref_PlayCapture(void);
int Ref_SkipsFade(void);
// Whether a frame that skips drawing still lights the view model, so cl.light_level reaches the move (play).
int Ref_LightsViewModel(void);

// capture_traces.c
void Ref_TraceCapture(void);
void Ref_MixCapture(void);

// capture_menu.c
void Ref_MenuCapture(void);

// The screenshot capture mode (capture_screenshot.c).
void Ref_ScreenshotCapture(void);

// capture_save.c; Ref_SaveClock is called through patches/85-save-clock.patch.
#include <time.h>
time_t Ref_SaveClock(void);
void Ref_SaveCapture(void);

// capture_campaign.c
void Ref_CampaignCapture(void);

#endif
