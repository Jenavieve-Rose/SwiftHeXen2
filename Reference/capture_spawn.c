// SPDX-License-Identifier: GPL-2.0-or-later
// The `spawn` capture mode (design doc Phase 3): what ED_LoadFromFile builds when a level starts.
//
// The harness runs `playerclass <class>`, `skill <skill>` and `map <level>` as a player would. When
// SV_SpawnServer reaches ED_LoadFromFile, the seeded generator restarts at its first state, so the
// trace does not depend on how many numbers Host_Init and the earlier frames drew; the Swift spawner
// starts its generator there too. When ED_LoadFromFile returns, before the two settling frames of
// physics, the trace is written to captures/spawn.txt and the run ends.
//
// Plain trace: one `entity` line per spawn function run, then the model and sound precaches and the
// music the world names. With HEXEN2_SPAWN_FIELDS set, also every builtin call and pointer store in
// order, the saved globals, every field of every edict, the sign-on bytes and the light styles.
// Engine/Sources/HexenVM/SpawnTrace.swift prints the same format.
#include "quakedef.h"

void Ref_RestartRandom(void);

static FILE *spawn_trace, *spawn_calls;

void Ref_BuiltinCall(int slot) {
    if (spawn_calls) fprintf(spawn_calls, "call %d\n", slot);
}

// A store through an entity field pointer: STOREP_*, the compound *STOREP_* and BITSETP/BITCLRP.
void Ref_PointerWrite(int op, int address, const int *value, int words) {
    int entity, field, i;
    if (!spawn_calls) return;
    entity = address / pr_edict_size;
    field = (address % pr_edict_size - (int)offsetof(edict_t, v)) / 4;
    fprintf(spawn_calls, "write %d %d %d ", op, entity, field);
    if (op == OP_STOREP_S) fputs(pr_strings + *value, spawn_calls);
    else if (op == OP_STOREP_ENT) fprintf(spawn_calls, "%d", *value / pr_edict_size);
    else for (i = 0; i < words; ++i) fprintf(spawn_calls, i ? ",%u" : "%u", (unsigned)value[i]);
    fputc('\n', spawn_calls);
}

void Ref_SpawnEntity(int entity, const char *class_name) {
    if (spawn_trace) fprintf(spawn_trace, "entity %d %s\n", entity, class_name);
    if (spawn_calls) fprintf(spawn_calls, "spawn %d %s\n", entity, class_name);
}

void Ref_EntitiesLoading(void) {
    if (spawn_trace) Ref_RestartRandom();
}

// Strings print as text, entities as numbers, everything else as raw unsigned words.
static void print_value(const char *prefix, ddef_t *definition, int *base) {
    int type = definition->type & ~DEF_SAVEGLOBAL;
    int *value = base + definition->ofs;
    fprintf(spawn_trace, "%s %s=", prefix, pr_strings + definition->s_name);
    if (type == ev_string) fputs(pr_strings + *value, spawn_trace);
    else if (type == ev_entity) fprintf(spawn_trace, "%d", *value / pr_edict_size);
    else if (type == ev_vector) fprintf(spawn_trace, "%u,%u,%u", (unsigned)value[0], (unsigned)value[1], (unsigned)value[2]);
    else fprintf(spawn_trace, "%u", (unsigned)*value);
    fputc('\n', spawn_trace);
}

static void print_globals(void) {
    int i;
    for (i = 0; i < progs->numglobaldefs; ++i) {
        ddef_t *definition = &pr_globaldefs[i];
        const char *name = pr_strings + definition->s_name;
        if ((definition->type & DEF_SAVEGLOBAL) || !strcmp(name, "self") || !strcmp(name, "time") || !strcmp(name, "mapname"))
            print_value("global", definition, (int *)pr_globals);
    }
}

// Every edict, free or not, with its free flag and free time, then each named field.
static void print_edicts(void) {
    int i, j;
    for (i = 0; i < sv.num_edicts; ++i) {
        edict_t *edict = EDICT_NUM(i);
        char prefix[32];
        fprintf(spawn_trace, "edict %d free=%d freetime=%.9g\n", i, edict->free, edict->freetime);
        sprintf(prefix, "field %d", i);
        for (j = 0; j < progs->numfielddefs; ++j)
            if (pr_strings[pr_fielddefs[j].s_name]) print_value(prefix, &pr_fielddefs[j], (int *)&edict->v);
    }
}

void Ref_EntitiesLoaded(void) {
    int i;
    if (!spawn_trace) return;
    for (i = 1; i < MAX_MODELS && sv.model_precache[i]; ++i) fprintf(spawn_trace, "model %s\n", sv.model_precache[i]);
    for (i = 1; i < MAX_SOUNDS && sv.sound_precache[i]; ++i) fprintf(spawn_trace, "sound %s\n", sv.sound_precache[i]);
    fprintf(spawn_trace, "midi %s\ncd %d\n", sv.midi_name, sv.cd_track);
    if (spawn_calls) {
        int ch;
        rewind(spawn_calls);
        while ((ch = fgetc(spawn_calls)) != EOF) fputc(ch, spawn_trace);
        fclose(spawn_calls);
        print_globals();
        print_edicts();
        fputs("signon ", spawn_trace);
        for (i = 0; i < sv.signon.cursize; ++i) fprintf(spawn_trace, "%02x", sv.signon.data[i]);
        fputc('\n', spawn_trace);
        for (i = 0; i < MAX_LIGHTSTYLES; ++i)
            if (sv.lightstyles[i]) fprintf(spawn_trace, "style %d=%s\n", i, sv.lightstyles[i]);
    }
    if (fclose(spawn_trace)) Sys_Error("Cannot write spawn.txt");
    exit(0);
}

// Starts the level as a player would; Ref_EntitiesLoaded ends the run.
void Ref_SpawnCapture(void) {
    const char *map = getenv("HEXEN2_REFERENCE_MAP");
    const char *player_class = getenv("HEXEN2_REFERENCE_CLASS");
    const char *skill = getenv("HEXEN2_REFERENCE_SKILL");
    spawn_trace = fopen("captures/spawn.txt", "wb");
    if (!spawn_trace) Sys_Error("Cannot open captures/spawn.txt");
    if (getenv("HEXEN2_SPAWN_FIELDS")) spawn_calls = tmpfile();
    Cbuf_AddText(va("playerclass %s\nskill %s\nmap %s\n", player_class && *player_class ? player_class : "1",
                    skill && *skill ? skill : "1", map && *map ? map : "demo1"));
    for (;;) Ref_RunHostFrame();
}
