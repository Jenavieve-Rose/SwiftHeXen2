// SPDX-License-Identifier: GPL-2.0-or-later
// Null input, CD, MIDI and sound-device drivers, adapted from WinQuake's in_null.c and cd_null.c.
// The reference is driven by commands and injected moves, and plays nothing.
#include "quakedef.h"

void IN_Init(void) {}
void IN_Shutdown(void) {}
void IN_Commands(void) {}
void IN_Move(usercmd_t *cmd) {}
void IN_ClearStates(void) {}

int CDAudio_Init(void) { return 0; }
void CDAudio_Play(byte track, qboolean looping) {}
void CDAudio_Stop(void) {}
void CDAudio_Pause(void) {}
void CDAudio_Resume(void) {}
void CDAudio_Shutdown(void) {}
void CDAudio_Update(void) {}

qboolean MIDI_Init(void) { return false; }
void MIDI_Cleanup(void) {}
void MIDI_Play(char *name) {}
void MIDI_Stop(void) {}
void MIDI_Pause(void) {}
void MIDI_Loop(int newValue) {}

// No sound device: S_Startup leaves the mixer off. Design doc phase 8 replaces this with a capture buffer.
qboolean SNDDMA_Init(void) { return false; }
int SNDDMA_GetDMAPos(void) { return 0; }
void SNDDMA_Shutdown(void) {}
void SNDDMA_Submit(void) {}
