#pragma once
#import <Foundation/Foundation.h>
#include <stdint.h>
#include <string.h>

// The stable id is shared by SpringBoard and Preferences. Keeping one copy
// prevents account OFF detection from guessing which native menu row is ours.
static inline NSString *PXCloneVirtualIdentifierForBundle(NSString *bundleID, NSString *containerID) {
    if (![bundleID isKindOfClass:NSString.class] || !bundleID.length ||
        ![containerID isKindOfClass:NSString.class] || !containerID.length) return nil;
    uint64_t hash = 1469598103934665603ULL;
    NSString *seed = [NSString stringWithFormat:@"clonex|%@|%@", bundleID, containerID];
    const char *bytes = seed.UTF8String;
    if (!bytes) return nil;
    for (size_t i = 0; i < strlen(bytes); i++) {
        hash ^= (uint8_t)bytes[i]; hash *= 1099511628211ULL;
    }
    uint64_t second = hash ^ 0x9E3779B97F4A7C15ULL;
    return [NSString stringWithFormat:@"px.custom.%08X-%04X-%04X-%04X-%012llX",
            (unsigned)(hash >> 32), (unsigned)((hash >> 16) & 0xFFFF),
            (unsigned)(hash & 0xFFFF), (unsigned)((second >> 48) & 0xFFFF),
            (unsigned long long)(second & 0xFFFFFFFFFFFFULL)];
}
