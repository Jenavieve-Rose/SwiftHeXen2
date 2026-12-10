// SPDX-License-Identifier: GPL-2.0-or-later
// The `menu` capture mode (design doc Phase 8, chunk 8.5).
//
// Reads `menu-steps.txt` from the run folder: per line, key names (Key_StringToKeynum's, spaces between, or
// `-` for none), a tab, a host-frame count, a tab, and a capture name or `-`. Each key goes through Key_Event
// down and up before the frames run, as a player's key between frames does; then the host frames run at one
// server tick each; then, if named, the finished 320 by 200 screen goes to captures/<name>.idx (64,000
// palette indices) and its palette to captures/<name>.pal. `#` lines are comments.
//
// No level is loaded, so the console is forced down and M_Draw draws the console background, not
// Draw_FadeScreen: no screen depends on the random numbers the fade draws (design doc D-19, D-25).
//
// Two things stand in for a player's machine. The pseudo-key SAVEMENU opens the save menu, which needs a running
// single-player game: sv.active is set around M_Menu_Save_f and cleared again. The reference's video driver has
// no video menu, so vid_menudrawfn and vid_menukeyfn are set to empty functions, which brings back the options
// menu's "Video Options" line that VID_WIN.C gives the Windows game; no step opens the video menu itself.
// Engine/Sources/hexentool/MenuCapture.swift writes the same files from the Swift menus.
#include "quakedef.h"

#define STEP_LINE 512

void Ref_CopyPalette(byte *destination);
int Key_StringToKeynum(char *str);
extern void (*vid_menudrawfn)(void);
extern void (*vid_menukeyfn)(int key);
void M_Menu_Save_f(void);

static void no_video_menu_draw(void) {}
static void no_video_menu_key(int key) {}

static void write_screen(const char *name) {
    char path[160];
    byte screen[320 * 200], palette[768];
    FILE *file;
    int row;
    if (vid.width != 320 || vid.height != 200) Sys_Error("The menu capture expects a 320 x 200 screen");
    for (row = 0; row < 200; ++row) memcpy(screen + row * 320, vid.buffer + row * vid.rowbytes, 320);
    Ref_CopyPalette(palette);
    snprintf(path, sizeof(path), "captures/%s.idx", name);
    file = fopen(path, "wb");
    if (!file || fwrite(screen, 1, sizeof(screen), file) != sizeof(screen) || fclose(file))
        Sys_Error("Cannot write %s", path);
    snprintf(path, sizeof(path), "captures/%s.pal", name);
    file = fopen(path, "wb");
    if (!file || fwrite(palette, 1, sizeof(palette), file) != sizeof(palette) || fclose(file))
        Sys_Error("Cannot write %s", path);
}

static void press(char *name) {
    int key;
    if (!strcmp(name, "SAVEMENU")) {
        sv.active = true;
        M_Menu_Save_f();
        sv.active = false;
        return;
    }
    key = Key_StringToKeynum(name);
    if (key < 0) Sys_Error("Unknown key %s in menu-steps.txt", name);
    Key_Event(key, true);
    Key_Event(key, false);
}

void Ref_MenuCapture(void) {
    char line[STEP_LINE];
    FILE *steps = fopen("menu-steps.txt", "r");
    int captured = 0;

    if (!steps) Sys_Error("Cannot read menu-steps.txt");
    vid_menudrawfn = no_video_menu_draw;
    vid_menukeyfn = no_video_menu_key;
    while (fgets(line, sizeof(line), steps)) {
        char *keys = line, *frames, *name, *key;
        int count;
        if (line[0] == '#' || line[0] == '\n') continue;
        frames = strchr(keys, '\t');
        if (!frames) Sys_Error("Bad menu step: %s", line);
        *frames++ = 0;
        name = strchr(frames, '\t');
        if (!name) Sys_Error("Bad menu step: %s", line);
        *name++ = 0;
        name[strcspn(name, "\r\n")] = 0;
        if (strcmp(keys, "-"))
            for (key = strtok(keys, " "); key; key = strtok(NULL, " ")) press(key);
        for (count = atoi(frames); count > 0; --count) Ref_RunHostFrame();
        if (strcmp(name, "-")) {
            write_screen(name);
            ++captured;
        }
    }
    fclose(steps);
    Con_Printf("menu capture: %d screens\n", captured);
}
