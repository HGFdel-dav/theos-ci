// SPDX-License-Identifier: MIT
// Copyright (c) 2026 OwnGoal Studio

#import "STKernel.h"
#import "ApelinBootstrap.h"
#import "STPolicy.h"
#import "STPaths.h"
#import "STSafetyCore.h"
#import "STLocate.h"

#include <dlfcn.h>
#include <string.h>

// The documented libjailbreak prefix layouts are decoded by STSafetyCore.h.
// These are dependency ABI fields, never kernel offsets or version guesses.

// The read primitives, only ever the read side.
typedef int (*STReadBufferFunction)(uint64_t address, void *buffer, size_t size);
typedef uint32_t (*STRead32Function)(uint64_t address);
typedef uint64_t (*STRead64Function)(uint64_t address);

static void *gLibrary;
static NSString *gLibraryPath;
static const uint8_t *gSystemInfo;
static int (*gInitialize)(void);
static STReadBufferFunction gReadBuffer;
static STRead32Function gRead32;
static STRead64Function gRead64;



static void STAppendCandidate(NSMutableArray<NSString *> *candidates, NSString *path) {
    if (path.length > 0 && ![candidates containsObject:path]) {
        [candidates addObject:path];
    }
}

static NSArray<NSString *> *STLibraryCandidates(void) {
    NSMutableArray<NSString *> *candidates=[NSMutableArray array];
    // Stay with this image/current bootstrap; never select a random old UUID.
    STAppendCandidate(candidates,ApelinBootstrapPath(@"/basebin/libjailbreak.dylib"));
    STAppendCandidate(candidates,ApelinBootstrapPath(@"/var/jb/basebin/libjailbreak.dylib"));
    NSString *root=STPathsBootstrapRoot();
    if(root)STAppendCandidate(candidates,[root stringByAppendingPathComponent:@"basebin/libjailbreak.dylib"]);
#ifndef APELIN_BOOTSTRAP_ROOTHIDE
    STAppendCandidate(candidates,@"/var/jb/basebin/libjailbreak.dylib");
#endif
    return candidates;
}

BOOL STKernelLoad(NSString **error) {
    if(geteuid()!=0||!STPolicyTargetSupported(error)) {
        if(error&&!*error)*error=@"kernel diagnostics require root on the scoped target; no automatic elevation";
        return NO;
    }
    if (gLibrary) {
        return YES;
    }

    NSString *lastError = nil;
    for (NSString *path in STLibraryCandidates()) {
        const char *file = path.fileSystemRepresentation;
        if (!file) {
            continue;
        }
        void *handle = dlopen(file, RTLD_NOW | RTLD_LOCAL);
        if (!handle) {
            const char *reason = dlerror();
            lastError = [NSString stringWithFormat:@"%s: %s", file,
                         reason ? reason : "dlopen failed"];
            continue;
        }

        void *initializeSymbol = dlsym(handle, "jbclient_initialize_primitives");
        void *systemInfoSymbol = dlsym(handle, "gSystemInfo");
        void *readBufferSymbol = dlsym(handle, "kreadbuf");
        void *read32Symbol = dlsym(handle, "kread32");
        void *read64Symbol = dlsym(handle, "kread64");
        if (!initializeSymbol || !systemInfoSymbol || !readBufferSymbol) {
            dlclose(handle);
            lastError = [NSString stringWithFormat:
                         @"%s: jbclient_initialize_primitives/gSystemInfo/kreadbuf missing", file];
            continue;
        }

        gInitialize = (int (*)(void))initializeSymbol;
        gSystemInfo = (const uint8_t *)systemInfoSymbol;
        gReadBuffer = (STReadBufferFunction)readBufferSymbol;
        gRead32 = read32Symbol ? (STRead32Function)read32Symbol : NULL;
        gRead64 = read64Symbol ? (STRead64Function)read64Symbol : NULL;
        gLibraryPath = [path copy];

        int result = gInitialize();
        if (result != 0) {
            // A failed initialization is reported as it is: no second
            // technique, no guessed address. The next candidate is the same
            // library seen from another path, so it is tried before giving up.
            lastError = [NSString stringWithFormat:
                         @"%s: jbclient_initialize_primitives() answered %d (%s)",
                         file, result, strerror(result)];
            gInitialize = NULL;
            gSystemInfo = NULL;
            gReadBuffer = NULL;
            gRead32 = NULL;
            gRead64 = NULL;
            gLibraryPath = nil;
            dlclose(handle);
            continue;
        }
        gLibrary = handle;
        return YES;
    }

    if (error) {
        *error = lastError ?: @"libjailbreak.dylib not found";
    }
    return NO;
}

NSString *STKernelLibraryPath(void) {
    return gLibraryPath;
}

BOOL STKernelConstantsRead(STKernelConstants *constants,NSString **error) {
    if(!gSystemInfo){if(error)*error=@"libjailbreak is not loaded";return NO;}
    uint64_t words[11]={0};memcpy(words,gSystemInfo,sizeof(words));
    STCoreConstants decoded;
    if(!STCoreConstantsDecode(words,11,&decoded)) {
        if(error)*error=@"Unrecognized/ambiguous libjailbreak constants ABI; no kernel access";
        return NO;
    }
    STKernelConstants values;memset(&values,0,sizeof(values));
    values.slide=decoded.slide;values.staticBase=decoded.staticBase;values.kernelBase=decoded.base;
    values.virtualBase=decoded.virtBase;values.virtualSize=decoded.virtSize;
    values.physBase=decoded.physBase;values.physSize=decoded.physSize;
    if(decoded.layout==3){values.staticSptmBase=words[2];values.staticTxmBase=words[3];values.sptmBase=words[9];values.sptmSlide=words[10];}
    if(constants)*constants=values;
    return YES;
}

BOOL STKernelReadBuffer(uint64_t address,void *buffer,size_t size) {
    if(!gReadBuffer||!buffer||!size||size>0x1000000||address>UINT64_MAX-size)return NO;
    // Bound every primitive read to a 4KiB boundary, including load commands.
    size_t done=0;
    while(done<size) {
        size_t part=4096-(size_t)((address+done)&4095);
        if(part>size-done)part=size-done;
        if(gReadBuffer(address+done,(uint8_t *)buffer+done,part)!=0)return NO;
        done+=part;
    }
    return YES;
}

BOOL STKernelRead32(uint64_t address, uint32_t *value) {
    uint32_t buffer = 0;
    if (gReadBuffer) {
        if (gReadBuffer(address, &buffer, sizeof(buffer)) != 0) {
            return NO;
        }
    } else if (gRead32) {
        buffer = gRead32(address);
    } else {
        return NO;
    }
    if (value) {
        *value = buffer;
    }
    return YES;
}

BOOL STKernelRead64(uint64_t address, uint64_t *value) {
    uint64_t buffer = 0;
    if (gReadBuffer) {
        if (gReadBuffer(address, &buffer, sizeof(buffer)) != 0) {
            return NO;
        }
    } else if (gRead64) {
        buffer = gRead64(address);
    } else {
        return NO;
    }
    if (value) {
        *value = buffer;
    }
    return YES;
}

BOOL STKernelAddressLooksKernel(uint64_t address) {
    return STCoreKernelAddress(address);
}

// Dedicated file-count increase, never an arbitrary-address writer. The
// primitive is the original libjailbreak int kwrite32(uint64_t,uint32_t) ABI.
// Rechecking is a best-effort conflict check, NOT atomic against other tweaks.
STCapDispatch STKernelIncreaseSwapConfig(const STSIObservation *expected,uint32_t files) {
    STCapDispatch result={false,0};
    if(!gLibrary||!STCapObservationValid(expected)||files<=expected->configRaw||files>32||
       !STPolicyCapacityIncreaseAllowed(files))return result;
    int (*write32)(uint64_t,uint32_t)=(int (*)(uint64_t,uint32_t))dlsym(gLibrary,"kwrite32");
    if(!write32)return result; // no alternate backend, no 64-bit fallback
    STSIObservation current={0};
    if(STLocateSwapObserve(&current)!=STSIOK||!STCapObservationValid(&current)||
       current.configAddress!=expected->configAddress||current.configRaw!=expected->configRaw||
       current.segmentBytes!=expected->segmentBytes||files<=current.configRaw||
       STPolicyCanceled()||!STPolicyCapacityIncreaseAllowed(files))return result;
    result.submitted=true;
    result.result=write32(current.configAddress,files); // exactly one 4-byte request
    return result; // even a nonzero result may have changed memory; caller keeps intent
}

BOOL STKernelWrite32(uint64_t address,uint32_t value) {
    (void)address;(void)value;return NO;
}
BOOL STKernelWrite64(uint64_t address,uint64_t value) {
    (void)address;(void)value;return NO;
}
