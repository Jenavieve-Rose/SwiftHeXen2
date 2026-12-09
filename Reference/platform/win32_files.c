// SPDX-License-Identifier: GPL-2.0-or-later
// The Win32 file calls the engine makes when it manages saved-game files (CL_MAIN.C, Host_cmd.c),
// implemented over POSIX. Paths may arrive with backslashes; they are read as slashes.
#include <windows.h>

typedef struct {
    DIR *directory;
    char pattern[MAX_PATH];
} file_search_t;

static void posix_path(char *destination, const char *source) {
    size_t length = 0;
    for (; source[length] && length < MAX_PATH - 1; ++length)
        destination[length] = source[length] == '\\' ? '/' : source[length];
    destination[length] = 0;
}

BOOL FindNextFile(HANDLE handle, WIN32_FIND_DATA *found) {
    file_search_t *search = handle;
    struct dirent *entry;
    while ((entry = readdir(search->directory)) != NULL) {
        if (fnmatch(search->pattern, entry->d_name, FNM_CASEFOLD) != 0) continue;
        snprintf(found->cFileName, sizeof(found->cFileName), "%s", entry->d_name);
        return TRUE;
    }
    return FALSE;
}

BOOL FindClose(HANDLE handle) {
    file_search_t *search = handle;
    closedir(search->directory);
    free(search);
    return TRUE;
}

HANDLE FindFirstFile(const char *pattern, WIN32_FIND_DATA *found) {
    char path[MAX_PATH];
    char *name;
    file_search_t *search = calloc(1, sizeof(*search));
    posix_path(path, pattern);
    name = strrchr(path, '/');
    snprintf(search->pattern, sizeof(search->pattern), "%s", name ? name + 1 : path);
    if (name) *name = 0;
    search->directory = opendir(name ? path : ".");
    if (!search->directory) {
        free(search);
        return INVALID_HANDLE_VALUE;
    }
    if (!FindNextFile(search, found)) {
        FindClose(search);
        return INVALID_HANDLE_VALUE;
    }
    return search;
}

BOOL DeleteFile(const char *path) {
    char name[MAX_PATH];
    posix_path(name, path);
    return unlink(name) == 0;
}

BOOL CopyFile(const char *from, const char *to, BOOL failIfExists) {
    char source_name[MAX_PATH], destination_name[MAX_PATH], block[4096];
    FILE *source, *destination;
    size_t count;
    BOOL copied = TRUE;
    posix_path(source_name, from);
    posix_path(destination_name, to);
    if (failIfExists && access(destination_name, F_OK) == 0) return FALSE;
    source = fopen(source_name, "rb");
    if (!source) return FALSE;
    destination = fopen(destination_name, "wb");
    if (!destination) {
        fclose(source);
        return FALSE;
    }
    while ((count = fread(block, 1, sizeof(block), source)) > 0)
        if (fwrite(block, 1, count, destination) != count) copied = FALSE;
    fclose(source);
    return fclose(destination) == 0 && copied;
}

// The engine keeps the maps of the hub in play here. The harness gives each run its own folder.
DWORD GetTempPath(DWORD capacity, char *buffer) {
    static const char folder[] = "temp/";
    if (capacity < sizeof(folder)) return 0;
    memcpy(buffer, folder, sizeof(folder));
    return sizeof(folder) - 1;
}
