// SPDX-License-Identifier: GPL-2.0-or-later
// The `traces` capture mode (design doc T6.1): moves traced through every clipping hull of a retail level.
//
// It starts `demo1` as the Paladin and stops after the first server frame, as the first-frame mode does,
// then traces the moves below with SV_Move (MOVE_NOMONSTERS, so the world and the doors and other brush
// models clip) for a box of each hull's own size: once with the moving entity's `hull` field naming the
// hull (1 to 6), once with the field clear, so SV_HullForEntity chooses by size. Writes captures/traces.tsv,
// one row per trace, floats as %.9g; Engine/Tests/HexenServerTests/RetailTraceTests.swift reads the pin.
#include "quakedef.h"

#define FRAME_LIMIT 64

void Ref_RunHostFrame(void);
double Ref_SpawnTime(void);

static const float moves[][6] = {
    {-918, -2034, 64, -918, -2034, -200},   // down onto the floor at the start
    {-918, -2034, 40, -400, -2034, 40},     // east along the start area
    {-918, -2034, 40, -918, -1400, 40},     // north
    {-918, -2034, 40, -600, -1700, 300},    // up and across
    {-1944, 2448, -480, -2300, 2448, -480}, // west through the exit
    {-1944, 2448, -400, -1944, 2448, -700}, // down onto the floor at the exit
    {-918, -2034, -100, -918, -2034, 100},  // out of the solid below the start
    {-1500, -1000, 0, 500, 1000, 0},        // a long diagonal through walls
};

static void write_vector(FILE *file, const float *vector) {
    fprintf(file, "\t%.9g\t%.9g\t%.9g", vector[0], vector[1], vector[2]);
}

void Ref_TraceCapture(void) {
    FILE *file;
    edict_t *mover;
    int frame, hull, move, by_field;
    Cbuf_AddText("playerclass 1\nmap demo1\n");
    for (frame = 1; frame <= FRAME_LIMIT; ++frame) {
        Ref_RunHostFrame();
        if (Ref_SpawnTime() > 0 && sv.time > Ref_SpawnTime()) break;
    }
    if (frame > FRAME_LIMIT) Sys_Error("demo1 did not reach its first server frame");
    file = fopen("captures/traces.tsv", "wb");
    if (!file) Sys_Error("Cannot open captures/traces.tsv");
    fprintf(file, "hull\tchosen\tmin_x\tmin_y\tmin_z\tmax_x\tmax_y\tmax_z\tmove\tfraction\tx\ty\tz"
                  "\tnormal_x\tnormal_y\tnormal_z\tstart_solid\tall_solid\tentity\n");
    mover = ED_Alloc();
    for (hull = 0; hull < 6; ++hull) {
        hull_t *box = &sv.worldmodel->hulls[hull];
        VectorCopy(box->clip_mins, mover->v.mins);
        VectorCopy(box->clip_maxs, mover->v.maxs);
        for (by_field = 1; by_field >= 0; --by_field) {
            mover->v.hull = by_field ? hull + 1 : 0;
            for (move = 0; move < (int)(sizeof(moves) / sizeof(moves[0])); ++move) {
                vec3_t start, end;
                trace_t trace;
                const float *from = moves[move], *to = moves[move] + 3;
                VectorCopy(from, start);
                VectorCopy(to, end);
                trace = SV_Move(start, mover->v.mins, mover->v.maxs, end, MOVE_NOMONSTERS, mover);
                fprintf(file, "%d\t%s", hull + 1, by_field ? "field" : "size");
                write_vector(file, box->clip_mins);
                write_vector(file, box->clip_maxs);
                fprintf(file, "\t%d\t%.9g", move, trace.fraction);
                write_vector(file, trace.endpos);
                write_vector(file, trace.plane.normal);
                fprintf(file, "\t%d\t%d\t%d\n", trace.startsolid, trace.allsolid,
                        trace.ent ? NUM_FOR_EDICT(trace.ent) : -1);
            }
        }
    }
    if (fclose(file)) Sys_Error("Cannot write captures/traces.tsv");
}
