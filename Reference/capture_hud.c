// SPDX-License-Identifier: GPL-2.0-or-later
// The `hud` capture mode (design doc Phase 8, chunks 8.4 and 8.6): HeXen II's status bar, inventory row,
// information panel, plaques and intermission screens over a reference demo.
//
// Plays `playdemo <name>` at 60 host frames a second with drawing on, as the frame capture does
// (capture_frame.c), and follows the script named by HEXEN2_REFERENCE_HUD. Each line is a host frame, a tab
// and an action:
//   command <text>     console text, run at the start of that host frame (invright, +showinfo, ...)
//   message <hex ...>  a server message, parsed by CL_ParseServerMessage just before that host frame
//                      (svc_update_inv, svc_plaque, svc_intermission)
//   capture            after that host frame, the finished 320 by 200 screen goes to hud-NNNNNN.idx
// Lines starting with # are comments. `hexentool hud` plays the same script through the Swift renderer.
#include "quakedef.h"

#define FRAME_SECONDS (1.0 / 60.0)
#define FRAME_LIMIT 36000
#define ACTION_LIMIT 64

void Ref_RunHostFrameOf(double seconds);

typedef struct {
    int frame;
    char text[256];
} hud_action_t;

static hud_action_t actions[ACTION_LIMIT];
static int action_count;

static void read_script(const char *path) {
    char line[300];
    FILE *file = fopen(path, "r");
    if (!file) Sys_Error("Cannot read the hud script %s", path);
    while (fgets(line, sizeof(line), file)) {
        char *text = strchr(line, '\t');
        size_t length;
        if (line[0] == '#' || !text) continue;
        if (action_count == ACTION_LIMIT) Sys_Error("The hud script has more than %d actions", ACTION_LIMIT);
        *text++ = 0;
        length = strlen(text);
        while (length && (text[length - 1] == '\n' || text[length - 1] == '\r')) text[--length] = 0;
        actions[action_count].frame = atoi(line);
        snprintf(actions[action_count].text, sizeof(actions[action_count].text), "%s", text);
        ++action_count;
    }
    fclose(file);
}

// Parses hex bytes as a server message, as if it had come in with the demo's own messages.
static void deliver(const char *bytes) {
    const char *text = bytes;
    SZ_Clear(&net_message);
    while (*text) {
        char *end;
        long value = strtol(text, &end, 16);
        if (end == text) break;
        MSG_WriteByte(&net_message, (int)value);
        text = end;
    }
    MSG_BeginReading();
    CL_ParseServerMessage();
    SZ_Clear(&net_message);
}

static void write_screen(int frame) {
    char path[160];
    int row;
    FILE *file;
    if (vid.width != 320 || vid.height != 200) Sys_Error("The hud capture expects a 320 x 200 screen");
    snprintf(path, sizeof(path), "captures/hud-%06d.idx", frame);
    file = fopen(path, "wb");
    if (!file) Sys_Error("Cannot write %s", path);
    for (row = 0; row < 200; ++row)
        if (fwrite(vid.buffer + row * vid.rowbytes, 1, 320, file) != 320) Sys_Error("Cannot write %s", path);
    if (fclose(file)) Sys_Error("Cannot write %s", path);
    Con_Printf("captured %s: time %.6f, intermission %d since %.6f\n", path, cl.time, cl.intermission,
               cl.completed_time);
}

// Runs the frame's console text and messages; returns whether the frame is captured.
static qboolean prepare_frame(int frame) {
    qboolean captures = false;
    int index;
    for (index = 0; index < action_count; ++index) {
        const char *text = actions[index].text;
        if (actions[index].frame != frame) continue;
        if (!strncmp(text, "command ", 8)) {
            Cbuf_AddText(text + 8);
            Cbuf_AddText("\n");
        } else if (!strncmp(text, "message ", 8)) {
            deliver(text + 8);
        } else if (!strcmp(text, "capture")) {
            captures = true;
        } else {
            Sys_Error("Unknown hud action: %s", text);
        }
    }
    return captures;
}

void Ref_HudCapture(void) {
    const char *name = getenv("HEXEN2_REFERENCE_DEMO");
    const char *script = getenv("HEXEN2_REFERENCE_HUD");
    qboolean started = false;
    int frame, captured = 0;

    if (!name || !*name) name = "demo1";
    if (!script || !*script) Sys_Error("Set HEXEN2_REFERENCE_HUD to a hud script");
    read_script(script);
    // As the frame capture: the menu closed, the view filling the screen, no notify lines.
    Cbuf_AddText("togglemenu\nviewsize 110\ncon_notifytime 0\n");
    Cbuf_AddText(va("playdemo %s\n", name));
    for (frame = 1; frame <= FRAME_LIMIT; ++frame) {
        qboolean captures = prepare_frame(frame);
        Ref_RunHostFrameOf(FRAME_SECONDS);
        if (captures) {
            write_screen(frame);
            ++captured;
        }
        if (cls.demoplayback) started = true;
        if (started && !cls.demoplayback) break;
    }
    Con_Printf("drew %s: %d hud screens in %d host frames\n", name, captured, frame);
}
