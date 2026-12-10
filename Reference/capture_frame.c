// SPDX-License-Identifier: GPL-2.0-or-later
// The `frame` capture mode (design doc Phase 5, chunk 5.4).
//
// Plays `playdemo <name>` at 60 host frames a second with drawing on, as the game does. In each host frame
// listed in HEXEN2_REFERENCE_CHECKPOINTS (default 32, 128, 256), R_RenderView reports each stage of the 3D
// view (patches/65-frame-stages.patch) and the rows of the view are saved after it:
// captures/frame-NNNNNN.<stage>.idx, 320 palette indices a row. The depth buffer after the particles is
// saved as frame-NNNNNN.z16 (little-endian shorts). After the host frame, the finished 320 by 200 screen
// with the 2D layer, 64,000 indices, goes to demo-NNN.idx and its palette to demo-NNN.pal.
// Engine/Sources/hexentool/RenderCapture.swift writes the same files from the Swift renderer.
#include "quakedef.h"
#include "r_local.h"
#include "d_local.h"

#define FRAME_SECONDS (1.0 / 60.0)
#define FRAME_LIMIT 36000

void Ref_CopyPalette(byte *destination);
void Ref_RunHostFrameOf(double seconds);

// The host frame being captured, or 0 between checkpoints.
static int capturing_frame;
// Each host frame whose translucent world pass changed the view, with the number of pixels it changed, is
// listed in captures/translucent-frames.txt so checkpoints that exercise it can be chosen.
static int host_frame;
static FILE *translucent_frames;
static byte before_translucency[320 * 200];
static int stages_reported;
// The status bar is Phase 8's. HeXen II draws it whatever the view size, over the view, so the frame capture
// leaves it out (patches/65-frame-stages.patch) until Phase 8 (design doc D-24).
static int skips_status_bar;

int Ref_SkipsStatusBar(void) { return skips_status_bar; }

static void write_bytes(const char *name, const void *bytes, size_t count) {
    char path[160];
    FILE *file;
    snprintf(path, sizeof(path), "captures/%s", name);
    file = fopen(path, "wb");
    if (!file || fwrite(bytes, 1, count, file) != count || fclose(file)) Sys_Error("Cannot write %s", path);
}

static void write_rows(const char *name, int rows) {
    int row;
    byte screen[320 * 200];
    if (vid.width != 320 || vid.height != 200) Sys_Error("The frame capture expects a 320 x 200 screen");
    for (row = 0; row < rows; ++row) memcpy(screen + row * 320, vid.buffer + row * vid.rowbytes, 320);
    write_bytes(name, screen, rows * 320);
}

void Ref_RenderStage(const char *stage) {
    if (translucent_frames && !strcmp(stage, "models")) memcpy(before_translucency, vid.buffer, 320 * 200);
    if (translucent_frames && !strcmp(stage, "translucent")) {
        int index, changed = 0;
        for (index = 0; index < 320 * 200; ++index) changed += vid.buffer[index] != before_translucency[index];
        if (changed) fprintf(translucent_frames, "%d\t%d\n", host_frame, changed);
    }
    if (!capturing_frame) return;
    write_rows(va("frame-%06d.%s.idx", capturing_frame, stage), r_refdef.vrectbottom);
    ++stages_reported;
    if (!strcmp(stage, "particles"))
        write_bytes(va("frame-%06d.z16", capturing_frame), d_pzbuffer, 320 * 200 * sizeof(short));
}

static qboolean is_listed(const char *list, int frame) {
    const char *text = list;
    while (*text) {
        if (atoi(text) == frame) return true;
        text = strchr(text, ',');
        if (!text) break;
        ++text;
    }
    return false;
}

void Ref_FrameCapture(void) {
    const char *name = getenv("HEXEN2_REFERENCE_DEMO");
    const char *checkpoints = getenv("HEXEN2_REFERENCE_CHECKPOINTS");
    byte palette[768];
    qboolean started = false;
    int frame, captured = 0;

    if (!name || !*name) name = "demo1";
    if (!checkpoints || !*checkpoints) checkpoints = "32,128,256";
    // hexen.rc opens the main menu; the player closes it, as the replay mode does (capture_demo.c). At viewsize
    // 110 the view fills the screen (design doc D-21). Console lines are not drawn over the view
    // (con_notifytime 0), as `hexentool render` draws none.
    skips_status_bar = 1;
    Cbuf_AddText("togglemenu\nviewsize 110\ncon_notifytime 0\n");
    Cbuf_AddText(va("playdemo %s\n", name));
    translucent_frames = fopen("captures/translucent-frames.txt", "w");
    if (!translucent_frames) Sys_Error("Cannot write captures/translucent-frames.txt");
    for (frame = 1; frame <= FRAME_LIMIT; ++frame) {
        host_frame = frame;
        capturing_frame = is_listed(checkpoints, frame) ? frame : 0;
        stages_reported = 0;
        Ref_RunHostFrameOf(FRAME_SECONDS);
        if (capturing_frame) {
            if (stages_reported != 6) Sys_Error("Host frame %d drew no 3D view (%d stages)", frame, stages_reported);
            write_rows(va("demo-%03d.idx", frame), 200);
            Ref_CopyPalette(palette);
            write_bytes(va("demo-%03d.pal", frame), palette, sizeof(palette));
            ++captured;
        }
        if (cls.demoplayback) started = true;
        if (started && !cls.demoplayback) break;
    }
    capturing_frame = 0;
    fclose(translucent_frames);
    translucent_frames = NULL;
    Con_Printf("drew %s: %d checkpoint frames in %d host frames\n", name, captured, frame);
}
