// SPDX-License-Identifier: GPL-2.0-or-later
// The reference's sound device: a large DMA buffer whose play position the mix capture sets, so SND_DMA.C
// and SND_MIX.C paint exactly what the Swift mixer paints (design doc T8.1). In every other capture mode the
// device does not start, as the null device before it did, so their outputs do not change.
#include "quakedef.h"

// Mono samples: 2^20 is about 47 seconds of stereo at 11,025 Hz, so a 512-frame capture never wraps.
#define REFERENCE_DMA_SAMPLES (1 << 20)
static unsigned char dma_buffer[REFERENCE_DMA_SAMPLES * 2];
static int dma_position;

int Ref_SoundEnabled(void) {
    const char *mode = getenv("HEXEN2_REFERENCE_MODE");
    return mode && !strcmp(mode, "mix");
}

// The mix capture moves the play position to `frames` stereo sample frames before each S_Update.
void Ref_SetSoundTime(int frames) { dma_position = frames * 2; }
const unsigned char *Ref_SoundBuffer(void) { return dma_buffer; }

qboolean SNDDMA_Init(void) {
    if (!Ref_SoundEnabled()) return false;
    shm = &sn;
    shm->splitbuffer = 0;
    shm->channels = 2;
    shm->samplebits = 16;
    shm->speed = 11025;
    shm->samples = REFERENCE_DMA_SAMPLES;
    shm->submission_chunk = 1;
    shm->samplepos = 0;
    shm->soundalive = true;
    shm->gamealive = true;
    shm->buffer = dma_buffer;
    return true;
}

int SNDDMA_GetDMAPos(void) {
    shm->samplepos = dma_position;
    return dma_position;
}

void SNDDMA_Shutdown(void) {}
void SNDDMA_Submit(void) {}
