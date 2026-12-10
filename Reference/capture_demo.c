// SPDX-License-Identifier: GPL-2.0-or-later
// The `record-demo` and `replay` capture modes (design doc Phase 4).
//
// record-demo: reads `demo-steps.txt` from the run folder, one step a line: a host-frame count, a tab,
// then console text run before those frames. The steps start a recording (`record <name> <map>`),
// move and fight as a player would, and `stop`. Every host frame is one server tick, so a recording
// repeats byte for byte; the finished demo is copied to captures/<name>.dem.
//
// replay: runs `playdemo <name>` (or `timedemo` with HEXEN2_REFERENCE_TIMEDEMO) at 60 host frames a
// second until playback stops, writing captures/opcodes.txt (each record read and each message's
// start offset and command, with the host frame that read it) and, after each host frame listed in
// HEXEN2_REFERENCE_CHECKPOINTS, captures/checkpoint-NNNNNN.tsv: what the client holds after the frame.
// Nothing is drawn: R_RenderView keeps only what drawing changes (patches/50-replay-trace.patch).
// Engine/Sources/hexentool/ReplayCapture.swift writes the same files.
#include "quakedef.h"

#define REPLAY_FRAME_SECONDS (1.0 / 60.0)
// A demo that has not stopped after this many host frames (ten minutes) has hung.
#define REPLAY_FRAME_LIMIT 36000

extern particle_t *active_particles;
extern cvar_t scr_fov;
extern int d_lightstylevalue[256];
void Ref_CopyPalette(byte *destination);
uint32_t Ref_RandomState(void);
void Ref_RunHostFrameOf(double seconds);

// hexen.rc ends with `menu_main`. Left open, the menu fades the screen every frame, drawing 2,248 random
// numbers each time (Draw_FadeScreen); the player closes it first, as Escape would.
#define CLOSE_MENU "togglemenu\n"

static FILE *opcodes;
static int replay_frame, replay_records;
static qboolean skips_drawing;

int Ref_SkipsDrawing(void) { return skips_drawing; }
// The play mode draws nothing either (capture_play.c).
void Ref_SkipDrawing(void) { skips_drawing = true; }
int Ref_ReplayFrame(void) { return replay_frame; }

void Ref_DemoRecord(int size) {
    if (opcodes) fprintf(opcodes, "P %d %d %d\n", ++replay_records, replay_frame, size);
}

void Ref_MessageStart(int offset) {
    if (opcodes) fprintf(opcodes, "%d", offset);
}

void Ref_MessageCommand(int command) {
    if (opcodes) fprintf(opcodes, " %d\n", command);
}

static FILE *open_capture(const char *name) {
    char path[160];
    FILE *file;
    snprintf(path, sizeof(path), "captures/%s", name);
    file = fopen(path, "wb");
    if (!file) Sys_Error("Cannot open %s", path);
    return file;
}

static const char *environment(const char *name, const char *fallback) {
    const char *value = getenv(name);
    return value && *value ? value : fallback;
}

// ---- record-demo ----

static void copy_file(const char *from, const char *to) {
    char buffer[65536];
    size_t count;
    FILE *source = fopen(from, "rb"), *destination;
    if (!source) Sys_Error("No demo at %s", from);
    destination = open_capture(to);
    while ((count = fread(buffer, 1, sizeof(buffer), source)) > 0) fwrite(buffer, 1, count, destination);
    fclose(source);
    if (fclose(destination)) Sys_Error("Cannot write %s", to);
}

void Ref_RecordDemoCapture(void) {
    const char *name = environment("HEXEN2_REFERENCE_DEMO", "demo1");
    char line[512], path[MAX_OSPATH];
    FILE *steps = fopen("demo-steps.txt", "r");
    int frames, frame, total = 0;
    if (!steps) Sys_Error("record-demo needs demo-steps.txt in the run folder");
    skips_drawing = true;
    Cbuf_AddText(CLOSE_MENU);
    // The engine always writes into the mission pack's folder (com_gamedir), even with no pack there.
    mkdir(com_gamedir, 0755);
    while (fgets(line, sizeof(line), steps)) {
        char *command = strchr(line, '\t');
        if (line[0] == '#' || !command) continue;
        *command++ = 0;
        frames = atoi(line);
        Cbuf_AddText(command);
        if (command[strlen(command) - 1] != '\n') Cbuf_AddText("\n");
        for (frame = 0; frame < frames; ++frame, ++total) Ref_RunHostFrame();
    }
    fclose(steps);
    if (cls.demorecording) Sys_Error("demo-steps.txt ends while still recording");
    snprintf(path, sizeof(path), "%s/%s.dem", com_gamedir, name);
    copy_file(path, va("%s.dem", name));
    Con_Printf("recorded %s in %d host frames\n", name, total);
}

// ---- replay ----

static int entity_number(entity_t *entity) {
    if (entity >= cl_entities && entity < cl_entities + MAX_EDICTS) return entity - cl_entities;
    if (entity >= cl_static_entities && entity < cl_static_entities + MAX_STATIC_ENTITIES)
        return MAX_EDICTS + (entity - cl_static_entities);
    return -1;
}

static const char *model_name(struct model_s *model) { return model ? model->name : ""; }

static void print_entity(FILE *file, const char *kind, int number, entity_t *e) {
    fprintf(file, "%s\t%d\t%s\t%d\t%d\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g\t%d\t%d\t%d\t%d\t%d\n", kind, number,
            model_name(e->model), e->frame, e->skinnum, e->origin[0], e->origin[1], e->origin[2], e->angles[0],
            e->angles[1], e->angles[2], e->scale, e->drawflags, e->abslight, e->colorshade, e->effects);
}

// The numeric status fields, in the order of the first status-change set (CL_PARSE.C).
static void print_status(FILE *file) {
    entvars_t *v = &cl.v;
    float values[] = {
        v->health, v->level, v->intelligence, v->wisdom, v->strength, v->dexterity, v->weapon, v->bluemana,
        v->greenmana, v->experience, v->cnt_torch, v->cnt_h_boost, v->cnt_sh_boost, v->cnt_mana_boost,
        v->cnt_teleport, v->cnt_tome, v->cnt_summon, v->cnt_invisibility, v->cnt_glyph, v->cnt_haste, v->cnt_blast,
        v->cnt_polymorph, v->cnt_flight, v->cnt_cubeofforce, v->cnt_invincibility, v->artifact_active,
        v->artifact_low, v->movetype, v->cameramode, v->hasted, v->inventory, v->rings_active, v->rings_low,
        v->armor_amulet, v->armor_bracer, v->armor_breastplate, v->armor_helmet, v->ring_flight, v->ring_water,
        v->ring_turning, v->ring_regeneration, v->haste_time, v->tome_time, v->max_health, v->max_mana, v->flags,
    };
    int i;
    fputs("status", file);
    for (i = 0; i < (int)(sizeof(values) / sizeof(values[0])); ++i) fprintf(file, "\t%.9g", values[i]);
    fprintf(file, "\nobjectives\t%ld\t%ld\n", (long)cl.info_mask, (long)cl.info_mask2);
}

static void write_checkpoint(void) {
    FILE *file = open_capture(va("checkpoint-%06d.tsv", replay_frame));
    byte palette[768];
    particle_t *particle;
    int i;

    fprintf(file, "client\t%s\t%d\t%.9g\t%.9g\t%.9g\t%d\t%d\t%d\n", cl.worldmodel ? cl.worldmodel->name : "",
            cls.signon, cl.time, cl.mtime[0], cl.mtime[1], cl.viewentity, cl.intermission, cl.items);
    fprintf(file, "camera\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g\n", r_refdef.vieworg[0], r_refdef.vieworg[1],
            r_refdef.vieworg[2], r_refdef.viewangles[0], r_refdef.viewangles[1], r_refdef.viewangles[2],
            scr_fov.value);
    for (i = 0; i < cl_numvisedicts; ++i) print_entity(file, "entity", entity_number(cl_visedicts[i]), cl_visedicts[i]);
    if (cl.viewent.model) print_entity(file, "weapon", -1, &cl.viewent);
    for (i = 0; i < MAX_CL_STATS; ++i)
        if (cl.stats[i]) fprintf(file, "stat\t%d\t%d\n", i, cl.stats[i]);
    print_status(file);
    for (i = 0; i < MAX_LIGHTSTYLES; ++i)
        if (cl_lightstyle[i].length) fprintf(file, "style\t%d\t%s\t%d\n", i, cl_lightstyle[i].map, d_lightstylevalue[i]);
    for (i = 0; i < MAX_DLIGHTS; ++i)
        if (cl_dlights[i].die >= cl.time && cl_dlights[i].radius > 0)
            fprintf(file, "light\t%d\t%d\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g\t%d\n", i, cl_dlights[i].key,
                    cl_dlights[i].origin[0], cl_dlights[i].origin[1], cl_dlights[i].origin[2], cl_dlights[i].radius,
                    cl_dlights[i].die, cl_dlights[i].dark);
    for (i = 0; i < MAX_EFFECTS; ++i)
        if (cl.Effects[i].type) fprintf(file, "effect\t%d\t%d\n", i, cl.Effects[i].type);
    for (particle = active_particles; particle; particle = particle->next)
        fprintf(file, "particle\t%d\t%.9g\t%.9g\t%.9g\t%.9g\t%.9g\n", particle->type, particle->color, particle->org[0],
                particle->org[1], particle->org[2], particle->die);
    Ref_CopyPalette(palette);
    fputs("palette\t", file);
    for (i = 0; i < 768; ++i) fprintf(file, "%02x", palette[i]);
    fprintf(file, "\nrandom\t%u\n", Ref_RandomState());
    if (fclose(file)) Sys_Error("Cannot write checkpoint %d", replay_frame);
}

static qboolean is_checkpoint(const char *list, int frame) {
    const char *text = list;
    while (*text) {
        if (atoi(text) == frame) return true;
        text = strchr(text, ',');
        if (!text) break;
        ++text;
    }
    return false;
}

void Ref_ReplayCapture(void) {
    const char *name = environment("HEXEN2_REFERENCE_DEMO", "demo1");
    const char *checkpoints = environment("HEXEN2_REFERENCE_CHECKPOINTS", "");
    qboolean timedemo = getenv("HEXEN2_REFERENCE_TIMEDEMO") != NULL;
    qboolean started = false;

    skips_drawing = true;
    opcodes = open_capture("opcodes.txt");
    Cbuf_AddText(CLOSE_MENU);
    Cbuf_AddText(va("%s %s\n", timedemo ? "timedemo" : "playdemo", name));
    for (replay_frame = 1; replay_frame <= REPLAY_FRAME_LIMIT; ++replay_frame) {
        Ref_RunHostFrameOf(REPLAY_FRAME_SECONDS);
        if (cls.demoplayback) started = true;
        if (is_checkpoint(checkpoints, replay_frame)) write_checkpoint();
        if (started && !cls.demoplayback) break;
    }
    if (replay_frame > REPLAY_FRAME_LIMIT) Sys_Error("%s did not stop in %d host frames", name, REPLAY_FRAME_LIMIT);
    if (fclose(opcodes)) Sys_Error("Cannot write opcodes.txt");
    opcodes = NULL;
    Con_Printf("replayed %s: %d records, %d host frames\n", name, replay_records, replay_frame);
}
