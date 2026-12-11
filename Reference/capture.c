// SPDX-License-Identifier: GPL-2.0-or-later
// The reference harness: the entry point, the injected clock, the seeded random generator and the
// capture modes. Run it inside a private run directory (see run.py); it writes under captures/.
#include "quakedef.h"

// One server tick (HX_FRAME_TIME). Each host frame the harness runs advances the clock by this much.
#define HOST_FRAME_SECONDS 0.05
#define CLOCK_READ_SECONDS 0.0001
#define HEAP_BYTES (32 * 1024 * 1024)
// Enough host frames for the map command to load any retail level; a run that needs more has hung.
#define FRAME_LIMIT 64

static double wall_clock;
static uint32_t random_state = 1;
static uint32_t random_calls;
static byte active_palette[768];

// Visual C++'s rand(), so a seeded run draws the numbers the Windows build would.
#ifdef REF_RANDOM_CALLERS
#include <dlfcn.h>
int Ref_ReplayFrame(void);
#endif
int Ref_Rand(void) {
#ifdef REF_RANDOM_CALLERS
    static int printed;
    Dl_info info;
    if (Ref_ReplayFrame() == atoi(getenv("REF_RANDOM_CALLERS")) && printed++ < 4000 &&
        dladdr(__builtin_return_address(0), &info))
        fprintf(stderr, "rand from %s\n", info.dli_sname ? info.dli_sname : "?");
#endif
    random_state = random_state * 214013u + 2531011u;
    ++random_calls;
    return (random_state >> 16) & 32767;
}

// Visual C++ 5's atof: leading white space, a sign, digits with an optional point, an optional
// exponent. The prefix is handed to strtod, which rounds the same way in the C locale.
double Ref_Atof(const char *text) {
    char number[512];
    const char *start, *end;
    int digits = 0;
    while (*text == ' ' || (*text >= '\t' && *text <= '\r')) ++text;
    start = end = text;
    if (*end == '+' || *end == '-') ++end;
    while (*end >= '0' && *end <= '9') ++end, ++digits;
    if (*end == '.') for (++end; *end >= '0' && *end <= '9'; ++end) ++digits;
    if (!digits) return 0;
    if (*end == 'e' || *end == 'E') {
        const char *exponent = end + 1;
        if (*exponent == '+' || *exponent == '-') ++exponent;
        if (*exponent >= '0' && *exponent <= '9') {
            while (*exponent >= '0' && *exponent <= '9') ++exponent;
            end = exponent;
        }
    }
    if (end - start >= (int)sizeof(number)) return 0;
    memcpy(number, start, end - start);
    number[end - start] = 0;
    return strtod(number, NULL);
}

// The injected wall clock. The engine waits on it in loops (NET_Connect searches for servers for 1.5
// seconds before it connects, even to the local server), so each read moves it on a little: the
// loops end, and a run still reads the clock the same number of times, so it stays repeatable.
double Ref_Time(void) { return wall_clock += CLOCK_READ_SECONDS; }
void Ref_SetPalette(const byte *palette) { memcpy(active_palette, palette, sizeof(active_palette)); }

// HOST_CMD.C and PR_EDICT.C copy the player's class into a system global that only the v1.12
// program declares.
void Ref_SetPlayerClassGlobal(float playerClass) {
#ifndef REF_PROGRAM_V111
    pr_global_struct->cl_playerclass = playerClass;
#endif
}

static const char *setting(const char *name, const char *fallback) {
    const char *value = getenv(name);
    return value && *value ? value : fallback;
}

static FILE *output(const char *name) {
    char path[128];
    FILE *file;
    snprintf(path, sizeof(path), "captures/%s", name);
    file = fopen(path, "wb");
    if (!file) Sys_Error("Cannot open %s", path);
    return file;
}

void Ref_RunHostFrameOf(double seconds) {
    wall_clock += seconds;
    Host_Frame(seconds);
}

void Ref_RunHostFrame(void) { Ref_RunHostFrameOf(HOST_FRAME_SECONDS); }

// The replay capture's checkpoint reads these (capture_demo.c).
void Ref_CopyPalette(byte *destination) { memcpy(destination, active_palette, sizeof(active_palette)); }
uint32_t Ref_RandomState(void) { return random_state; }

// The spawn capture restarts the generator where ED_LoadFromFile begins (capture_spawn.c).
void Ref_RestartRandom(void) { random_state = 1; }

static int precache_count(char **names, int capacity) {
    int count = 0;
    while (count < capacity && names[count]) ++count;
    return count;
}

// Server time when SV_SpawnServer last finished, after its two settling frames. Zero before any spawn.
static double spawn_time;
void Ref_SpawnComplete(void) { spawn_time = sv.time; }
double Ref_SpawnTime(void) { return spawn_time; }

void Ref_AliasCapture(void);  // capture_alias.c

// Starts a map as the chosen class and stops after the host frame in which the server first runs
// physics on the spawned level. Nothing has been drawn by then: the client is still signing on.
static void first_frame(void) {
    const char *map = setting("HEXEN2_REFERENCE_MAP", "demo1");
    const char *player_class = setting("HEXEN2_REFERENCE_CLASS", "1");
    int frame;
    FILE *file;

    Cbuf_AddText(va("playerclass %s\nmap %s\n", player_class, map));
    for (frame = 1; frame <= FRAME_LIMIT; ++frame) {
        Ref_RunHostFrame();
        if (spawn_time > 0 && sv.time > spawn_time) break;
    }
    if (frame > FRAME_LIMIT) Sys_Error("%s did not reach its first server frame in %d host frames", map, FRAME_LIMIT);

    file = output("first-frame.tsv");
    fprintf(file, "map\t%s\n", sv.name);
    fprintf(file, "program_crc\t%d\n", progs->crc);
    fprintf(file, "player_class\t%d\n", (int)cl_playerclass.value);
    fprintf(file, "skill\t%d\n", current_skill);
    fprintf(file, "host_frames\t%d\n", frame);
    fprintf(file, "spawn_time\t%.9g\n", spawn_time);
    fprintf(file, "server_time\t%.9g\n", sv.time);
    fprintf(file, "edicts\t%d\n", sv.num_edicts);
    fprintf(file, "models\t%d\n", precache_count(sv.model_precache, MAX_MODELS));
    fprintf(file, "sounds\t%d\n", precache_count(sv.sound_precache, MAX_SOUNDS));
    fprintf(file, "signon_bytes\t%d\n", sv.signon.cursize);
    fprintf(file, "random_calls\t%u\n", random_calls);
    if (fclose(file)) Sys_Error("Cannot write first-frame.tsv");
}

int main(int argc, char **argv) {
    // The VM stores strings as 32-bit offsets from the program's string table, so the engine's heap
    // must sit within 2 GB of its static data. A static heap is; one from malloc may not be.
    static union {
        void *alignment;
        byte bytes[HEAP_BYTES];
    } heap;
    quakeparms_t parms = {0};
    const char *mode = setting("HEXEN2_REFERENCE_MODE", "");

    parms.memsize = HEAP_BYTES;
    parms.membase = heap.bytes;
    parms.basedir = ".";
    COM_InitArgv(argc, argv);
    parms.argc = com_argc;
    parms.argv = com_argv;
    // Cmd_AddCommand refuses new commands once the host is initialised.
    if (!strcmp(mode, "host")) Ref_RegisterHostCommands();
    Host_Init(&parms);

    if (!strcmp(mode, "first-frame")) first_frame();
    else if (!strcmp(mode, "host")) Ref_HostCapture();
    else if (!strcmp(mode, "spawn")) Ref_SpawnCapture();
    else if (!strcmp(mode, "record-demo")) Ref_RecordDemoCapture();
    else if (!strcmp(mode, "replay")) Ref_ReplayCapture();
    else if (!strcmp(mode, "frame")) Ref_FrameCapture();
    else if (!strcmp(mode, "alias")) Ref_AliasCapture();
    else if (!strcmp(mode, "play")) Ref_PlayCapture();
    else if (!strcmp(mode, "traces")) Ref_TraceCapture();
    else if (!strcmp(mode, "hud")) Ref_HudCapture();
    else if (!strcmp(mode, "menu")) Ref_MenuCapture();
    else if (!strcmp(mode, "mix")) Ref_MixCapture();
    else if (!strcmp(mode, "screenshot")) Ref_ScreenshotCapture();
    else if (!strcmp(mode, "save")) Ref_SaveCapture();
    else if (!strcmp(mode, "campaign")) Ref_CampaignCapture();
    else Sys_Error(
        "Set HEXEN2_REFERENCE_MODE to a capture mode: first-frame, host, spawn, record-demo, replay, frame, alias, play, "
        "traces, hud, menu, mix, screenshot, save, campaign");
    return 0;
}
