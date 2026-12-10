// SPDX-License-Identifier: GPL-2.0-or-later
// The `alias` capture mode (design doc T5.3): a synthetic alias model drawn with HeXen II's entity scale,
// its scale axes and anchor (r_alias.c, R_AliasSetUpTransform) and absolute light (R_AliasDrawModel,
// MLS_ABSLIGHT), compared index for index by Engine/Tests/HexenSoftwareRendererTests/AliasScaleTests.swift.
//
// verify_alias_scale.py writes the model (data1/models/t53.mdl) into the run directory. Host_Init reads the
// retail packs only for the engine to start; nothing drawn comes from them. Each case clears the screen to a
// hashed background and the depth buffer to 0, places one entity in front of the camera at the origin
// looking along +x in a full 320 by 200 view (R_ViewChanged with no status bar, as ViewProjection(viewSize:
// 120, fieldOfView: 90) in Swift), and runs R_PrepareAlias's steps with fixed lighting instead of
// R_LightPoint: R_AliasCheckBBox, then R_AliasDrawModel. The entity's colormap is a hashed one the Swift test
// writes as gfx/colormap.lmp.
//
// captures/alias-scale.bin, little-endian: "T53F", int32 case count, then each case: the entity (float
// origin[3], float angles[3], int32 frame, scale, drawflags, abslight, ambient light, shade light), int32
// trivial_accept (-1 when R_AliasCheckBBox rejected the model), int32 run count, and each run of indices that
// differ from the background: int32 first index, int32 length, the colours (uint8 each), the depths (int16
// each).
#include "quakedef.h"
#include "r_local.h"
#include "d_local.h"

#define WIDTH	320
#define HEIGHT	200
#define PIXELS	(WIDTH * HEIGHT)

void R_TransformFrustum(void);

typedef struct {
    float origin[3], angles[3];
    int frame, scale, drawflags, abslight, ambient, shade;
} alias_case_t;

// Every scale axis and anchor, scales below and above 1, absolute light at several levels, one model lit
// normally, a model near enough to be clipped by the screen edge and near plane, and far ones the recursive
// drawer takes.
static const alias_case_t cases[] = {
    {{110, 0, 0}, {0, 30, 0}, 0, 150, SCALE_ORIGIN_CENTER | MLS_ABSLIGHT, 200, 0, 0},
    {{90, -20, -10}, {10, 200, 0}, 1, 60, SCALE_ORIGIN_BOTTOM | MLS_ABSLIGHT, 64, 0, 0},
    {{140, 15, 10}, {-20, 75, 5}, 0, 230, SCALE_ORIGIN_TOP | MLS_ABSLIGHT, 128, 0, 0},
    {{100, 10, -5}, {0, 120, 0}, 1, 180, SCALE_TYPE_XYONLY | SCALE_ORIGIN_BOTTOM | MLS_ABSLIGHT, 32, 0, 0},
    {{100, -10, 5}, {15, 300, 0}, 0, 175, SCALE_TYPE_ZONLY | SCALE_ORIGIN_TOP | MLS_ABSLIGHT, 255, 0, 0},
    {{120, 0, 0}, {0, 45, 0}, 1, 130, SCALE_TYPE_ZONLY | SCALE_ORIGIN_CENTER, 0, 80, 100},
    {{45, 40, 0}, {0, 10, 0}, 0, 160, SCALE_ORIGIN_CENTER | MLS_ABSLIGHT, 150, 0, 0},
    {{500, 20, 0}, {0, 0, 0}, 0, 250, SCALE_ORIGIN_BOTTOM | MLS_ABSLIGHT, 96, 0, 0},
    {{900, -60, 30}, {30, 160, 0}, 1, 40, SCALE_TYPE_XYONLY | SCALE_ORIGIN_TOP | MLS_ABSLIGHT, 220, 0, 0},
};

#define CASE_COUNT ((int)(sizeof(cases) / sizeof(cases[0])))

static byte hash_byte(uint32_t value, uint32_t key) { return (byte)((value * key) >> 24); }

static byte colormap[64 * 256];

static void set_view(void) {
    vrect_t vrect = {0, 0, WIDTH, HEIGHT};

    if (vid.width != WIDTH || vid.height != HEIGHT || vid.rowbytes != WIDTH)
        Sys_Error("The alias capture expects a 320 x 200 screen");
    VectorCopy(vec3_origin, r_refdef.vieworg);
    VectorCopy(vec3_origin, r_refdef.viewangles);
    r_refdef.vrect = vrect;
    R_ViewChanged(&vrect, 0, vid.aspect);
    VectorCopy(r_refdef.vieworg, r_origin);
    AngleVectors(r_refdef.viewangles, vpn, vright, vup);
    R_TransformFrustum();
    D_SetupFrame();
    cl.time = 0;
}

// The screen every case starts from: the hash relatives_fixture.c uses for its background.
static void clear_screen(void) {
    int index;
    for (index = 0; index < PIXELS; ++index) {
        vid.buffer[index] = hash_byte((uint32_t)index, 0x9E3779B1u);
        d_pzbuffer[index] = 0;
    }
}

static int changed(const byte *background, int index) { return vid.buffer[index] != background[index] || d_pzbuffer[index]; }

static void write_runs(FILE *file) {
    static byte background[PIXELS];
    int index, start, length, runs = 0;

    for (index = 0; index < PIXELS; ++index) background[index] = hash_byte((uint32_t)index, 0x9E3779B1u);
    for (index = 0; index < PIXELS; ++index)
        runs += changed(background, index) && (index == 0 || !changed(background, index - 1));
    fwrite(&runs, 4, 1, file);
    for (start = 0; start < PIXELS; start += length) {
        for (length = 1; start + length < PIXELS && changed(background, start + length) == changed(background, start);
             ++length) {
        }
        if (!changed(background, start)) continue;
        fwrite(&start, 4, 1, file);
        fwrite(&length, 4, 1, file);
        fwrite(vid.buffer + start, 1, length, file);
        fwrite(d_pzbuffer + start, 2, length, file);
    }
}

static void draw_case(const alias_case_t *item, model_t *model, FILE *file) {
    static entity_t entity;
    float lightvec[3] = {-1, 0, 0};
    alight_t lighting;
    int accept = -1;

    memset(&entity, 0, sizeof(entity));
    entity.model = model;
    VectorCopy(item->origin, entity.origin);
    VectorCopy(item->angles, entity.angles);
    entity.frame = item->frame;
    entity.scale = item->scale;
    entity.drawflags = item->drawflags;
    entity.abslight = item->abslight;
    entity.colormap = colormap;
    currententity = &entity;
    clear_screen();
    // R_PrepareAlias, with the light given instead of read from a world.
    VectorCopy(entity.origin, r_entorigin);
    VectorSubtract(r_origin, r_entorigin, modelorg);
    if (R_AliasCheckBBox()) {
        accept = entity.trivial_accept;
        lighting.ambientlight = item->ambient;
        lighting.shadelight = item->shade;
        lighting.plightvec = lightvec;
        R_AliasDrawModel(&lighting);
    }
    fwrite(item, sizeof(*item), 1, file);
    fwrite(&accept, 4, 1, file);
    write_runs(file);
}

void Ref_AliasCapture(void) {
    model_t *model = Mod_ForName("models/t53.mdl", true);
    int count = CASE_COUNT, index;
    FILE *file;

    if (model->type != mod_alias) Sys_Error("models/t53.mdl is not an alias model");
    for (index = 0; index < 64 * 256; ++index) colormap[index] = hash_byte((uint32_t)index ^ 0x5151u, 0xC2B2AE3Du);
    set_view();
    file = fopen("captures/alias-scale.bin", "wb");
    if (!file) Sys_Error("Cannot write captures/alias-scale.bin");
    fwrite("T53F", 1, 4, file);
    fwrite(&count, 4, 1, file);
    for (index = 0; index < CASE_COUNT; ++index) draw_case(&cases[index], model, file);
    if (fclose(file)) Sys_Error("Cannot write captures/alias-scale.bin");
    Con_Printf("drew %d alias cases\n", count);
}
