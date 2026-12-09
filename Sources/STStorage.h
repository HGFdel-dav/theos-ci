// SPDX-License-Identifier: MIT
//
// One place that spells the preferences directory the way this process must
// open it. The pane writes JSON files there and the root daemon reads them.
// roothide names the jbroot anew at every jailbreak, so the path is resolved
// from this image at runtime and never persisted.
#pragma once
#import <Foundation/Foundation.h>
#import "ApelinBootstrap.h"

static inline NSString *_Nullable STStorageRoot(void) {
#ifdef APELIN_BOOTSTRAP_ROOTHIDE
    NSString *root = ApelinBootstrapRoot();
    if (root == nil) {
        return nil;
    }
    // The shared App Group carries the same .jbroot- name. Prefer it; some
    // bootstrap layouts only carry the bundle-side tree, which is the fallback.
    NSString *shared = [@"/var/mobile/Containers/Shared/AppGroup"
        stringByAppendingPathComponent:root.lastPathComponent];
    if ([[NSFileManager defaultManager] fileExistsAtPath:shared]) {
        return shared;
    }
    return root;
#else
    return @"/var/jb";
#endif
}

/// A bootstrap-relative path (leading slash), or nil when the root is unknown.
static inline NSString *_Nullable STStoragePath(NSString * _Nonnull suffix) {
    NSString *root = STStorageRoot();
    return root == nil ? nil : [root stringByAppendingString:suffix];
}

/// The preferences directory inside the resolved root.
static inline NSString *_Nullable STStoragePreferencesDirectory(void) {
    return STStoragePath(@"/var/mobile/Library/Preferences");
}

/// One leaf inside the resolved preferences directory.
static inline NSString *_Nullable STStorageLeaf(NSString * _Nonnull leaf) {
    NSString *directory = STStoragePreferencesDirectory();
    return directory == nil ? nil : [directory stringByAppendingPathComponent:leaf];
}
