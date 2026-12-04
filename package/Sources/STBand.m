// SPDX-License-Identifier: MIT
// Copyright (c) 2026 OwnGoal Studio

#import "STBand.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

// This bootstrap ships neither libproc.h nor kern_memorystatus.h, so the few
// calls needed are declared here rather than guessed from a header that is not
// on the device. All of them live in libSystem.
extern int proc_listallpids(void *buffer, int buffersize);
extern int proc_pidpath(int pid, void *buffer, uint32_t buffersize);
extern int memorystatus_control(uint32_t command, int32_t pid, uint32_t flags,
                                void *buffer, size_t buffersize);

#import "STPaths.h"
#import "STPolicy.h"
#import "STSafetyCore.h"

BOOL STBandSupported(void) {
    // Public adjacent XNU confirms commands 1/2, not a reversible priority
    // mutation on this patched kernel. Effective priority != requested priority.
    // No environment override and no band95 on iOS15.5.
    return NO;
}
int STBandSet(pid_t pid,uint32_t band) {
    (void)pid;(void)band;return ENOTSUP;
}
int STBandQuery(pid_t pid,STPriorityEntry *entry) {
    if(pid<=0||!entry||!STPolicyTargetSupported(NULL))return EINVAL;
    STPriorityEntry value={0};
    int bytes=memorystatus_control(1,pid,0,&value,sizeof(value));
    if(bytes!=(int)sizeof(value)||value.pid!=pid||value.priority<0||value.priority>ST_PRIORITY_MAX)
        return bytes<0?(errno?:EIO):EPROTO;
    *entry=value;return 0;
}
NSString *STBandBundleIdentifierForPid(pid_t pid) {
    char path[4096];
    memset(path, 0, sizeof(path));
    if (proc_pidpath(pid, path, sizeof(path)) <= 0) {
        return nil;
    }
    return STBandBundleIdentifierForExecutable(@(path));
}

// Read from the bundle's Info.plist rather than NSBundle: the watcher asks for
// every process on every pass, and NSBundle would keep one object (and its
// parsed plist) alive per app it ever saw.
NSString *STBandBundleIdentifierForExecutable(NSString *executable) {
    NSString *bundlePath = executable.stringByDeletingLastPathComponent;
    if (bundlePath.length == 0) {
        return nil;
    }
    NSString *plistPath = [bundlePath stringByAppendingPathComponent:@"Info.plist"];
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:plistPath];
    NSString *identifier = info[@"CFBundleIdentifier"];
    return [identifier isKindOfClass:NSString.class] && identifier.length
        ? identifier
        : nil;
}

NSArray<NSString *> *STBandProtectedIdentifiers(void) {
    id object=STPathsReadObject(ST_PROTECT_LEAF,NULL);
    return [object isKindOfClass:NSArray.class]?object:@[];
}
static BOOL STBandChange(NSString *identifier,BOOL add,NSString **error) {
    NSError *failure=nil;BOOL changed=NO;
    BOOL ok=STPathsUpdateObject(ST_PROTECT_LEAF,^id(id current){
        NSMutableArray *items=[current isKindOfClass:NSArray.class]?[current mutableCopy]:[NSMutableArray array];
        if(add){if(![items containsObject:identifier])[items addObject:identifier];}
        else [items removeObject:identifier];
        return [items sortedArrayUsingSelector:@selector(compare:)];
    },&changed,&failure);
    if(!ok&&error)*error=failure.localizedDescription?:@"cannot safely save protected list";
    return ok;
}
// A bundle identifier is one token: no whitespace, no slash, and short enough
// for every place that stores it. A path typed by mistake is refused instead of
// being written into a list the daemon then compares against real ids.
static NSString *STBandCleanIdentifier(NSString *text) {
    NSString *identifier = [text
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (identifier.length == 0 || identifier.length > 255) {
        return nil;
    }
    static NSCharacterSet *forbidden;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        forbidden = [NSCharacterSet characterSetWithCharactersInString:@"/\\ \t\r\n"];
    });
    if ([identifier rangeOfCharacterFromSet:forbidden].location != NSNotFound) {
        return nil;
    }
    return identifier;
}

BOOL STBandAddProtected(NSString *bundleIdentifier, NSString **error) {
    NSString *identifier = STBandCleanIdentifier(bundleIdentifier);
    if (!identifier) {
        if (error) {
            *error = @"a bundle identifier is required (no spaces or slashes)";
        }
        return NO;
    }
    return STBandChange(identifier,YES,error);
}

BOOL STBandRemoveProtected(NSString *bundleIdentifier, NSString **error) {
    // Removal accepts what is in the file even when it is not a clean
    // identifier, so an entry written by an earlier build can still be deleted.
    NSString *identifier = STBandCleanIdentifier(bundleIdentifier);
    if (!identifier) {
        identifier = [bundleIdentifier
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    }
    if (identifier.length == 0) {
        if (error) {
            *error = @"a bundle identifier is required";
        }
        return NO;
    }
    return STBandChange(identifier,NO,error);
}

int STBandEnforceProtected(uint32_t band,int *failed) {
    (void)band;
    if(failed)*failed=(int)STBandProtectedIdentifiers().count;
    return 0; // Explicitly unavailable, never a successful protected pass.
}
