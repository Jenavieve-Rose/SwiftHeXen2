// SPDX-License-Identifier: GPL-2.0-or-later
// The `save` capture mode (design doc T8.2, T8.3): the play capture (capture_play.c) for scripts that
// save and load, with the wall clock Host_SavegameComment stamps each comment with pinned, so a save
// folder the C engine writes can be compared byte for byte with the one `hexentool save` writes.
//
// It reads `play-steps.txt` as the play mode does and writes the same captures/play.tsv and
// captures/contacts.tsv. Saves go where the engine puts them, `com_savedir/<name>/` (the mission pack's
// folder, `portals`, even in v111, so the mode creates it); a folder to load is staged there before the
// run. The clock is `HEXEN2_REFERENCE_CLOCK` seconds after 1970 (default 1600000000), read through the
// run's `TZ` as localtime reads it; verify_save.py runs both engines with TZ=UTC.
#include "quakedef.h"
#include <sys/stat.h>
#include <time.h>

static qboolean pins_clock;
static time_t pinned_clock;

// Host_SavegameComment's `time (NULL)`, through patches/85-save-clock.patch.
time_t Ref_SaveClock(void) { return pins_clock ? pinned_clock : time(NULL); }

void Ref_SaveCapture(void) {
    const char *clock = getenv("HEXEN2_REFERENCE_CLOCK");
    pinned_clock = clock ? (time_t)strtoll(clock, NULL, 10) : (time_t)1600000000;
    pins_clock = true;
    mkdir("portals", 0755);
    Ref_PlayCapture();
}
