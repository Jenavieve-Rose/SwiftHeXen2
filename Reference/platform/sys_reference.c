// SPDX-License-Identifier: GPL-2.0-or-later
// The system driver of the reference build, adapted from WinQuake's sys_null.c: file handles over
// stdio, errors that end the process, and the harness's injected clock in place of the wall clock.
#include "quakedef.h"
#include "winquake.h"

#define MAX_HANDLES 10
static FILE *open_files[MAX_HANDLES];

qboolean isDedicated = false;
// SYS_WIN.C sets this after its CD check; CMD.C registers no commands without it.
qboolean LegitCopy = true;

static int free_handle(void) {
    int handle;
    for (handle = 1; handle < MAX_HANDLES; ++handle)
        if (!open_files[handle]) return handle;
    Sys_Error("out of handles");
    return -1;
}

static int file_length(FILE *file) {
    int position = ftell(file), end;
    fseek(file, 0, SEEK_END);
    end = ftell(file);
    fseek(file, position, SEEK_SET);
    return end;
}

int Sys_FileOpenRead(char *path, int *handle) {
    int slot = free_handle();
    FILE *file = fopen(path, "rb");
    if (!file) {
        *handle = -1;
        return -1;
    }
    open_files[slot] = file;
    *handle = slot;
    return file_length(file);
}

int Sys_FileOpenWrite(char *path) {
    int slot = free_handle();
    FILE *file = fopen(path, "wb");
    if (!file) Sys_Error("Error opening %s: %s", path, strerror(errno));
    open_files[slot] = file;
    return slot;
}

void Sys_FileClose(int handle) {
    fclose(open_files[handle]);
    open_files[handle] = NULL;
}

void Sys_FileSeek(int handle, int position) { fseek(open_files[handle], position, SEEK_SET); }
int Sys_FileRead(int handle, void *destination, int count) { return fread(destination, 1, count, open_files[handle]); }
int Sys_FileWrite(int handle, void *data, int count) { return fwrite(data, 1, count, open_files[handle]); }

int Sys_FileTime(char *path) {
    FILE *file = fopen(path, "rb");
    if (!file) return -1;
    fclose(file);
    return 1;
}

void Sys_mkdir(char *path) { mkdir(path, 0777); }

void Sys_Error(char *error, ...) {
    va_list arguments;
    printf("Sys_Error: ");
    va_start(arguments, error);
    vprintf(error, arguments);
    va_end(arguments);
    printf("\n");
    fflush(stdout);
    exit(1);
}

void Sys_Printf(char *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    vprintf(format, arguments);
    va_end(arguments);
}

void Sys_Quit(void) {
    fflush(stdout);
    exit(0);
}

double Sys_FloatTime(void) { return Ref_Time(); }
char *Sys_ConsoleInput(void) { return NULL; }
void Sys_Sleep(void) {}
void Sys_SendKeyEvents(void) {}
void Sys_HighFPPrecision(void) {}
void Sys_LowFPPrecision(void) {}

// A Visual C++ library function the zone allocator's listing uses.
char *strlwr(char *text) {
    char *cursor;
    for (cursor = text; *cursor; ++cursor) *cursor = tolower((unsigned char)*cursor);
    return text;
}
