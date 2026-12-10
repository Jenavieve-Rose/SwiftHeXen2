// SPDX-License-Identifier: GPL-2.0-or-later
// The `play` capture mode (design doc Phase 6): local play with the engine's own server, client and
// loopback connection, driven by a script, recorded a row per host frame.
//
// It reads `play-steps.txt` from the run folder, in the format of the demo scripts: a host-frame count,
// a tab, then console text run before those frames. Each host frame is one server tick (0.05 s), as in
// the record-demo mode. A step whose text starts with `route ` walks the waypoint table named after it
// instead (`route <file>`), steering the player as Engine/Sources/HexenHost/ScriptedPlay+Route.swift does,
// until the player is on another level or the frame count runs out.
//
// Writes captures/play.tsv: once the player is signed on, after every host frame, the frame, the level,
// the server time, the player's origin, velocity and view angles, health, the two manas, experience,
// level, flags and the inventory counts; and captures/contacts.tsv: the first touch of each trigger,
// button, door or level exit by the player, in order (Ref_PlayTouch, patches/80-play-trace.patch).
// `hexentool play` writes the same two files from the Swift session.
#include "quakedef.h"

#define CLOSE_MENU "togglemenu\n"
#define ROUTE_LEG_FRAME_LIMIT 600

void Ref_RunHostFrame(void);
void Ref_SkipDrawing(void);

static FILE *table, *contacts;
static qboolean skips_fade;
static int play_frame;
static char touched[MAX_EDICTS];

static FILE *open_capture(const char *name) {
    char path[160];
    FILE *file;
    snprintf(path, sizeof(path), "captures/%s", name);
    file = fopen(path, "wb");
    if (!file) Sys_Error("Cannot open %s", path);
    return file;
}

// Draw_FadeScreen draws 2,248 random numbers each time the menu or the loading plaque fades the screen
// (a restart does). The play capture draws nothing, so the fade's numbers stay out of the game's sequence too
// (design doc D-25): the Swift session it is compared with has no renderer.
int Ref_SkipsFade(void) { return skips_fade; }

// The view model is lit though nothing is drawn: R_DrawViewModel sets cl.light_level, which each move
// sends and monsters read to see the player (get_visibility, MG_AI.HC). Without it the player is invisible.
int Ref_LightsViewModel(void) { return skips_fade; }

static qboolean records_contact(const char *class_name) {
    // Doors and buttons rename themselves when they spawn (`door`, `door_rotating`, `button`; DOORS.HC, BUTTONS.HC).
    static const char *const kinds[] = {"trigger_", "door", "button", "func_door", "func_button"};
    int index;
    for (index = 0; index < (int)(sizeof(kinds) / sizeof(kinds[0])); ++index)
        if (!strncmp(class_name, kinds[index], strlen(kinds[index]))) return true;
    return false;
}

// Called before a touch function runs (SV_TouchLinks, SV_Impact): `toucher` touched `touched_entity`.
void Ref_PlayTouch(edict_t *touched_entity, edict_t *toucher) {
    int number = NUM_FOR_EDICT(touched_entity);
    const char *class_name;
    if (!contacts || toucher != EDICT_NUM(1) || touched[number]) return;
    class_name = pr_strings + touched_entity->v.classname;
    if (!records_contact(class_name)) return;
    touched[number] = 1;
    fprintf(contacts, "%d\t%s\t%d\t%s\n", play_frame, sv.name, number, class_name);
}

static void write_row(void) {
    edict_t *player = EDICT_NUM(1);
    entvars_t *v = &player->v;
    fprintf(table,
            "%d\t%s\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g"
            "\t%.9g\t%d\t%.9g\t%.9g\t%.9g\n",
            play_frame, sv.name, sv.time, v->origin[0], v->origin[1], v->origin[2], v->velocity[0], v->velocity[1],
            v->velocity[2], v->v_angle[0], v->v_angle[1], v->v_angle[2], v->health, v->bluemana, v->greenmana,
            v->experience, v->level, v->playerclass, v->weapon, (int)v->flags, v->cnt_h_boost, v->cnt_torch, v->light_level);
}

static qboolean signed_on(void) { return sv.active && cls.signon == SIGNONS && svs.clients[0].spawned; }

static void run_frame(void) {
    Ref_RunHostFrame();
    ++play_frame;
    if (signed_on()) write_row();
}

typedef struct {
    float x, y, radius, maximum_height;
} waypoint_t;

// The route driver: turn toward the leg's target, run at a speed for the distance left, jump now and
// then on legs whose height limit is 4096 (stairs), and move on when within the leg's radius.
static void walk_route(const char *path, int frame_limit) {
    waypoint_t legs[256];
    int count = 0, leg = 0, age = 0, frame;
    char header[256];
    char start_level[64];
    FILE *file = fopen(path, "r");
    if (!file || !fgets(header, sizeof(header), file)) Sys_Error("Cannot read route %s", path);
    while (count < 256 && fscanf(file, "%f %f %f %f", &legs[count].x, &legs[count].y, &legs[count].radius,
                                 &legs[count].maximum_height) == 4)
        ++count;
    fclose(file);
    if (!count) Sys_Error("Route %s has no legs", path);
    snprintf(start_level, sizeof(start_level), "%s", sv.name);
    for (frame = 0; frame < frame_limit; ++frame) {
        if (signed_on()) {
            vec_t *origin = EDICT_NUM(1)->v.origin;
            waypoint_t *target = &legs[leg < count ? leg : count - 1];
            float dx = target->x - origin[0], dy = target->y - origin[1];
            float distance = sqrt(dx * dx + dy * dy), speed;
            if (strcmp(sv.name, start_level)) return;
            if (leg < count && distance < target->radius && origin[2] < target->maximum_height) {
                ++leg;
                age = 0;
                target = &legs[leg < count ? leg : count - 1];
                dx = target->x - origin[0];
                dy = target->y - origin[1];
                distance = sqrt(dx * dx + dy * dy);
            }
            if (++age > ROUTE_LEG_FRAME_LIMIT)
                Sys_Error("Stalled at waypoint %d at %g %g %g", leg, origin[0], origin[1], origin[2]);
            cl.viewangles[YAW] = (float)((double)(atan2(dy, dx) * 180) / M_PI);
            speed = distance < (target->radius < 10 ? 3 : 12) ? 0 : (distance * 8 < 320 ? distance * 8 : 320);
            Cvar_SetValue("cl_forwardspeed", speed);
            Cbuf_AddText(target->maximum_height == 4096 && age > 65 && age % 35 == 0 ? "+jump\n" : "-jump\n");
        }
        run_frame();
    }
    Sys_Error("Route %s did not leave %s in %d host frames", path, start_level, frame_limit);
}

void Ref_PlayCapture(void) {
    char line[512];
    FILE *steps = fopen("play-steps.txt", "r");
    int frames, frame;
    if (!steps) Sys_Error("play needs play-steps.txt in the run folder");
    table = open_capture("play.tsv");
    contacts = open_capture("contacts.tsv");
    fprintf(table, "frame\tmap\ttime\tx\ty\tz\tvx\tvy\tvz\tpitch\tyaw\troll\thealth\tbluemana\tgreenmana\texperience"
                   "\tlevel\tclass\tweapon\tflags\tvials\ttorch\tlight\n");
    // Nothing is drawn, as in the demo modes, but the view model is still lit (Ref_LightsViewModel).
    Ref_SkipDrawing();
    skips_fade = true;
    Cbuf_AddText(CLOSE_MENU);
    while (fgets(line, sizeof(line), steps)) {
        char *command = strchr(line, '\t');
        if (line[0] == '#' || !command) continue;
        *command++ = 0;
        frames = atoi(line);
        if (command[strlen(command) - 1] == '\n') command[strlen(command) - 1] = 0;
        if (!strncmp(command, "route ", 6)) {
            walk_route(command + 6, frames);
            continue;
        }
        Cbuf_AddText(command);
        Cbuf_AddText("\n");
        for (frame = 0; frame < frames; ++frame) run_frame();
    }
    fclose(steps);
    if (fclose(table) || fclose(contacts)) Sys_Error("Cannot write the play capture");
    table = contacts = NULL;
}
