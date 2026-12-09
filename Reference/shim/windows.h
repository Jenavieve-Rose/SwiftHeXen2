// SPDX-License-Identifier: GPL-2.0-or-later
// Stands in for <windows.h>: the few Win32 types and file calls the portable engine files use.
// The calls are implemented over POSIX in platform/win32_files.c.
#ifndef REFERENCE_WINDOWS_H
#define REFERENCE_WINDOWS_H

typedef unsigned int UINT;
typedef unsigned int DWORD;
typedef int BOOL;
typedef void *HANDLE;

#define TRUE 1
#define FALSE 0
#define MAX_PATH 260
#define INVALID_HANDLE_VALUE ((HANDLE)(intptr_t)-1)

typedef struct {
    char cFileName[MAX_PATH];
} WIN32_FIND_DATA;

HANDLE FindFirstFile(const char *pattern, WIN32_FIND_DATA *found);
BOOL FindNextFile(HANDLE search, WIN32_FIND_DATA *found);
BOOL FindClose(HANDLE search);
BOOL DeleteFile(const char *path);
BOOL CopyFile(const char *from, const char *to, BOOL failIfExists);
DWORD GetTempPath(DWORD capacity, char *buffer);

#endif
