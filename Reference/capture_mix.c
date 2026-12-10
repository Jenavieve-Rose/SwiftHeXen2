// SPDX-License-Identifier: GPL-2.0-or-later
// The `mix` capture mode (design doc T8.1): the scripted scene in demo1-mix.tsv mixed by SND_DMA.C and
// SND_MIX.C into the capture DMA buffer (platform/sound_reference.c). `hexentool mix` plays the same
// script through the Swift mixer (Engine/Sources/HexenHost/ScriptedMix.swift).
//
// Each line is an event in a host frame, in order: `static`, `start`, `stop`, `move` (S_UpdateSoundPos,
// which HeXen II added) and `local`; a `listener` line ends the frame by moving the play position to the
// frame's time and calling S_Update. Writes captures/mix.raw: the buffer from time 0 to the painted time,
// little-endian 16-bit stereo at 11,025 Hz.
#include "quakedef.h"

#define MIX_SCRIPT "demo1-mix.tsv"
#define MIX_FRAMES_PER_SECOND 60

void Ref_SetSoundTime(int frames);
const unsigned char *Ref_SoundBuffer(void);
extern int paintedtime;

static sfx_t *mix_sound(const char *name) {
    sfx_t *sound = S_PrecacheSound((char *)name);
    if (!sound) Sys_Error("Cannot load %s", name);
    return sound;
}

static void listen(const char *line) {
    int frame;
    vec3_t origin, angles, forward, right, up;
    sscanf(line, "%*s %d %f %f %f %f %f %f", &frame, &origin[0], &origin[1], &origin[2], &angles[0], &angles[1],
           &angles[2]);
    AngleVectors(angles, forward, right, up);
    Ref_SetSoundTime(frame * shm->speed / MIX_FRAMES_PER_SECOND);
    S_Update(origin, forward, right, up);
}

static void perform(const char *kind, const char *line) {
    char name[64];
    int frame, entity, channel, volume, attenuation;
    vec3_t origin;
    if (!strcmp(kind, "static")) {
        sscanf(line, "%*s %d %63s %f %f %f %d %d", &frame, name, &origin[0], &origin[1], &origin[2], &volume,
               &attenuation);
        S_StaticSound(mix_sound(name), origin, volume, attenuation);
    } else if (!strcmp(kind, "start")) {
        sscanf(line, "%*s %d %d %d %63s %f %f %f %d %d", &frame, &entity, &channel, name, &origin[0], &origin[1],
               &origin[2], &volume, &attenuation);
        S_StartSound(entity, channel, mix_sound(name), origin, volume / 255.0, attenuation / 64.0);
    } else if (!strcmp(kind, "stop")) {
        sscanf(line, "%*s %d %d %d", &frame, &entity, &channel);
        S_StopSound(entity, channel);
    } else if (!strcmp(kind, "move")) {
        sscanf(line, "%*s %d %d %d %f %f %f", &frame, &entity, &channel, &origin[0], &origin[1], &origin[2]);
        S_UpdateSoundPos(entity, channel, origin);
    } else if (!strcmp(kind, "local")) {
        sscanf(line, "%*s %d %63s", &frame, name);
        S_LocalSound(name);
    } else if (!strcmp(kind, "listener")) {
        listen(line);
    } else {
        Sys_Error("Unknown mix event %s", kind);
    }
}

void Ref_MixCapture(void) {
    FILE *script = fopen(MIX_SCRIPT, "r"), *file;
    char line[512], kind[16];
    if (!script) Sys_Error("mix needs " MIX_SCRIPT " in the run folder");
    if (!shm) Sys_Error("mix needs the capture sound device: run without -nosound");
    // The ambient levels come from the leaf the listener is in, as S_UpdateAmbientSounds reads them.
    cl.worldmodel = Mod_ForName("maps/demo1.bsp", true);
    cl.viewentity = 1;
    host_frametime = 1.0 / MIX_FRAMES_PER_SECOND;
    while (fgets(line, sizeof(line), script))
        if (line[0] != '#' && sscanf(line, "%15s", kind) == 1) perform(kind, line);
    fclose(script);
    file = fopen("captures/mix.raw", "wb");
    if (!file || fwrite(Ref_SoundBuffer(), 4, paintedtime, file) != (size_t)paintedtime || fclose(file))
        Sys_Error("Cannot write captures/mix.raw");
}
