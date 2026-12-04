// SPDX-License-Identifier: MIT
// Copyright (c) 2026 OwnGoal Studio
//
// Read-only swap-file observation. File names/mtime and vm.swapusage do not
// prove which vnode the kernel still holds; real deletion is unavailable.

#import "STSwapFiles.h"
#import "STProbe.h"

#include <dirent.h>
#include <errno.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

// The system's folder, spelled the two ways a process on this device may reach
// it: our own code opens the real kernel path, while a roothide vroot-linked
// process calls the system /rootfs. The one holding swap files wins.
static const char *const STSwapFileDirs[] = {
    "/rootfs/private/var/vm",
    "/private/var/vm",
};

static const char *const STSwapFileNamePrefix = "swapfile";
static const int STSwapFileMax = 512;

typedef struct {
    char name[64];
    unsigned index;
    time_t modified;
    off_t size;
} STSwapFileEntry;

// swapfile17 → 17. Anything else in the folder is not ours to touch.
static BOOL STSwapFileIndex(const char *name, unsigned *index) {
    size_t prefix = strlen(STSwapFileNamePrefix);
    if (strncmp(name, STSwapFileNamePrefix, prefix) != 0) {
        return NO;
    }
    const char *digits = name + prefix;
    size_t length = strlen(digits);
    if (length == 0 || length > 6) {
        return NO;
    }
    for (const char *cursor = digits; *cursor; cursor++) {
        if (*cursor < '0' || *cursor > '9') {
            return NO;
        }
    }
    unsigned long parsed = strtoul(digits, NULL, 10);
    if (parsed > UINT_MAX) {
        return NO;
    }
    *index = (unsigned)parsed;
    return YES;
}

// Reads one folder. Returns how many swap files it holds, and says through
// opened whether the folder could be listed at all.
static int STSwapFileScan(const char *dir, STSwapFileEntry *entries, int capacity,
                          BOOL *opened) {
    *opened = NO;
    DIR *stream = opendir(dir);
    if (stream == NULL) {
        return -1;
    }
    *opened = YES;

    int count = 0;
    struct dirent *entry = NULL;
    while ((entry = readdir(stream)) != NULL) {
        unsigned index = 0;
        if (!STSwapFileIndex(entry->d_name, &index)) {
            continue;
        }
        if (count == capacity) {
            break;
        }
        char path[PATH_MAX];
        snprintf(path, sizeof(path), "%s/%s", dir, entry->d_name);
        struct stat info;
        if (lstat(path, &info) != 0 || !S_ISREG(info.st_mode) || info.st_nlink!=1) {
            continue;
        }
        STSwapFileEntry *slot = &entries[count++];
        snprintf(slot->name, sizeof(slot->name), "%s", entry->d_name);
        slot->index = index;
        slot->modified = info.st_mtime;
        slot->size = info.st_size;
    }
    closedir(stream);
    return count;
}

uint64_t STSwapFileSizeBytes(void) {
    STSwapFileEntry entries[STSwapFileMax];
    for (size_t index = 0;
         index < sizeof(STSwapFileDirs) / sizeof(STSwapFileDirs[0]); index++) {
        BOOL opened = NO;
        int count = STSwapFileScan(STSwapFileDirs[index], entries, STSwapFileMax, &opened);
        if (count <= 0) {
            continue;
        }
        // Observation only; never infer kernel ownership from the filename.
        uint64_t size = 0;
        unsigned lowest = UINT_MAX;
        for (int slot = 0; slot < count; slot++) {
            if (entries[slot].size <= 0 || entries[slot].index >= lowest) {
                continue;
            }
            lowest = entries[slot].index;
            size = (uint64_t)entries[slot].size;
        }
        if (size > 0) {
            return size;
        }
    }
    return 0;
}

static NSString *STSwapFileTime(time_t when) {
    struct tm broken;
    if (localtime_r(&when, &broken) == NULL) {
        return @"?";
    }
    char text[32];
    if (strftime(text, sizeof(text), "%m-%d %H:%M", &broken) == 0) {
        return @"?";
    }
    return @(text);
}

int STSwapFilesCleanRun(BOOL dryRun) {
    if(!dryRun){fputs("clean unavailable: in-use vnode identity not proven; nothing deleted\n",stderr);return 69;}
    STSwapFileEntry entries[STSwapFileMax];BOOL readable=NO;
    for(size_t i=0;i<sizeof(STSwapFileDirs)/sizeof(STSwapFileDirs[0]);i++) {
        BOOL opened=NO;int count=STSwapFileScan(STSwapFileDirs[i],entries,STSwapFileMax,&opened);
        if(!opened)continue;readable=YES;
        printf("observed %s: %d files (NOT deletion candidates)\n",STSwapFileDirs[i],count);
        for(int j=0;j<count;j++)printf("  %s %llu MiB mtime %s; retained\n",entries[j].name,
            (unsigned long long)((uint64_t)entries[j].size>>20),STSwapFileTime(entries[j].modified).UTF8String);
        if(count>0)return 0;
    }
    return readable?0:69;
}
