#import "PXVisibleActivity.h"
#import "PXVisibleActivityPolicy.h"
#import "PXActivityDiagnosticPolicy.h"
#import "PXWindowMemory.h"
#import "PXCloneRuntime.h"
#import "PXCloneProbe.h"
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <objc/message.h>
#include <string.h>
#if __has_feature(ptrauth_calls)
#include <ptrauth.h>
#endif
/* iOS 15.5 native C function: x0 = SBApplication, w0 = 0/1.
 * It is NOT an Objective-C IMP and has no self/selector parameters. */
typedef bool (*PXVANativePredicate)(id application);
typedef id (*PXVANativeSceneSet)(void);
static PXVANativePredicate PXVAOriginal;
static PXVANativeSceneSet PXVASceneSet;
static SEL PXVAHandleApplicationSelector;
static uintptr_t PXVACallerReturn;
static BOOL PXVAInstalled;

static uintptr_t PXVAAddress(const void *pointer) {
#if __has_feature(ptrauth_calls)
    return (uintptr_t)ptrauth_strip(pointer, ptrauth_key_function_pointer);
#else
    return (uintptr_t)pointer;
#endif
}
static BOOL PXVAUnlocked(void) {
    if (!NSThread.isMainThread || !UIApplication.sharedApplication.protectedDataAvailable) return NO;
    Class cls = NSClassFromString(@"SBLockScreenManager");
    SEL shared = NSSelectorFromString(@"sharedInstance");
    SEL locked = NSSelectorFromString(@"isUILocked");
    if (!PXCloneClassMethodMatches(cls, shared, @encode(id), @[], NULL)) return NO;
    @try {
        id manager = PXCloneSendId((id)cls, shared);
        return manager && PXCloneInstanceMethodMatches(manager, locked, @encode(BOOL), @[]) &&
               !PXCloneSendBool(manager, locked);
    } @catch (__unused NSException *exception) { return NO; }
}
/* This is used ONLY if a backend patched the entry but failed to return its
 * trampoline. Use the original collector and the exact selector loaded by
 * the native function, verified before any hook. No visibility supplement.
 * Keep native enumeration/message semantics, including propagated exceptions. */
static bool PXVANativeFallback(id application) {
    id handles = PXVASceneSet();
    for (id handle in handles) {
        id candidate = ((id (*)(id,SEL))objc_msgSend)(handle, PXVAHandleApplicationSelector);
        if (((bool (*)(id,SEL,id))objc_msgSend)(candidate,
                NSSelectorFromString(@"isSameExecutableAsApplication:"), application)) return true;
    }
    return false;
}
/* The result is already fixed. A mutable identifier or failed extraction
 * is unknown; never fall back to another event, PID, scene or last touch. */
static unsigned PXVADGroup(NSString *checked) {
    @try {
        if (!checked || [checked isKindOfClass:NSMutableString.class]) return PXVADUnknown;
        NSUInteger n = checked.length;
        if (!n) return PXVADUnknown;
        unichar units[32] = {0};
        if (n > sizeof(units) / sizeof(units[0])) return PXVADOther;
        [checked getCharacters:units range:NSMakeRange(0, n)];
        return PXVADClassify(units, n);
    } @catch (__unused NSException *exception) { return PXVADUnknown; }
}
static void PXVADRecord(NSString *checked, PXWMIdentityReport initial, unsigned reason, bool accepted) {
    /* Only called on the main thread. Do not recursively sample the sink. */
    static PXVADBudget budget;
    static bool recording;
    if (recording) return;
    recording = true;
    @try {
        unsigned group = initial.identifier == PXWMDOK ? PXVADGroup(checked) : PXVADUnknown;
        if (PXVADTake(&budget, group, reason, accepted, CACurrentMediaTime())) {
            [PXCloneProbe log:@"VISIBLE_ACTIVITY build=clone0.156 group=%u native=0 supplement=%d reason=%u input=%u ident=%u proc=%u reverse=%u end=1",
                group, (int)accepted, reason, initial.input, initial.identifier, initial.process, initial.reverse];
        }
    } @catch (__unused NSException *exception) {
        /* Best effort. A logging error must not affect the decision. */
    } @finally { recording = false; }
}
static bool PXVAHasVisibleApplication(id application) {
    /* Save the native caller BEFORE calling the trampoline. Never extend the
     * URL forwarding depth across SpringBoard's asynchronous event queue. */
    const void *returnAddress = __builtin_return_address(0);
#if __has_feature(ptrauth_calls)
    returnAddress = ptrauth_strip(returnAddress, ptrauth_key_return_address);
#endif
    uintptr_t caller = (uintptr_t)returnAddress;
    if (!PXVAOriginal) return PXVANativeFallback(application);
    bool nativeResult = PXVAOriginal(application);
    if (nativeResult || caller != PXVACallerReturn || !NSThread.isMainThread) return nativeResult;
    BOOL unlocked = PXVAUnlocked();
    if (!unlocked) return nativeResult;
    unsigned reason = 0;
    PXWMIdentityReport initial = {0};
    NSString *checked = nil;
    BOOL visible = PXWindowMemoryHasVisibleApplicationObserved(application, &reason, &initial, &checked);
    unlocked = unlocked && PXVAUnlocked();
    bool accepted = PXVisibleActivityDecision(nativeResult, YES, YES, unlocked,
                                               visible ? PXVARequired : 0);
    PXVADRecord(checked, initial, reason, accepted);
    return accepted;
}

BOOL PXVisibleActivityInstall(void) {
    if (PXVAInstalled) return YES;
    if (!NSThread.isMainThread || ![NSBundle.mainBundle.bundleIdentifier isEqual:@"com.apple.springboard"]) return NO;
    NSOperatingSystemVersion version = NSProcessInfo.processInfo.operatingSystemVersion;
    if (version.majorVersion != 15 || version.minorVersion != 5 || version.patchVersion != 0) return NO;
    static BOOL attempted;
    if (attempted) return NO;
    void *target = dlsym(RTLD_DEFAULT,
        "SBWorkspaceHasApplicationSceneInLockedOrUnlockedEnvironmentLayoutStateMatchingApplication");
    void *collector = dlsym(RTLD_DEFAULT,
        "SBWorkspaceApplicationSceneHandlesInLockedOrUnlockedEnvironmentLayoutState");
    if (!target || !collector) return NO;
    uintptr_t address = PXVAAddress(target);
    Dl_info info = {0};
    if (!dladdr((const void *)address, &info) || !info.dli_fbase || !info.dli_fname ||
        !strstr(info.dli_fname, "/SpringBoard.framework/SpringBoard")) return NO;
    const struct mach_header_64 *header = info.dli_fbase;
    if (header->magic != MH_MAGIC_64 || header->ncmds > 512 || header->sizeofcmds > 65536) return NO;
    uintptr_t base = (uintptr_t)header;
    if (base > UINTPTR_MAX - 0x29f4fb48) return NO;
    uintptr_t call = base + 0x131bdc;
    uintptr_t selectorSlot = base + 0x29f4fb40;
    static const uint8_t expectedUUID[16] = {
        0x4d,0xa7,0x6e,0x7e,0x0d,0x83,0x38,0x1b,0xbe,0xb8,0x97,0xd0,0x76,0x7b,0x31,0xe4
    };
    const uint8_t *cursor = (const uint8_t *)(header + 1);
    const uint8_t *end = cursor + header->sizeofcmds;
    BOOL uuidOK = NO, rangeOK = NO, selectorRangeOK = NO;
    uintptr_t textStart = 0, textEnd = 0;
    for (uint32_t i = 0; i < header->ncmds; ++i) {
        if ((size_t)(end - cursor) < sizeof(struct load_command)) return NO;
        const struct load_command *command = (const void *)cursor;
        if (command->cmdsize < sizeof(*command) || command->cmdsize > (size_t)(end - cursor)) return NO;
        if (command->cmd == LC_UUID && command->cmdsize >= sizeof(struct uuid_command)) {
            const struct uuid_command *uuid = (const void *)command;
            uuidOK = !memcmp(uuid->uuid, expectedUUID, sizeof(expectedUUID));
        }
        if (command->cmd == LC_SEGMENT_64 && command->cmdsize >= sizeof(struct segment_command_64)) {
            const struct segment_command_64 *segment = (const void *)command;
            if (!strcmp(segment->segname, "__TEXT") && (segment->initprot & VM_PROT_EXECUTE) &&
                segment->vmsize <= UINTPTR_MAX - base) {
                textStart = base; textEnd = base + segment->vmsize;
                rangeOK = PXVisibleActivityTargetRange(address, call, base, textStart, textEnd);
            }
            if (segment->nsects > (command->cmdsize - sizeof(*segment)) / sizeof(struct section_64)) return NO;
            const struct section_64 *sections = (const void *)(segment + 1);
            for (uint32_t j = 0; j < segment->nsects; ++j) {
                const struct section_64 *section = sections + j;
                if (strncmp(section->sectname, "__objc_selrefs", 16) ||
                    section->addr < 0x1adf80000 || section->size < sizeof(SEL)) continue;
                uint64_t offset = section->addr - 0x1adf80000;
                if (offset > UINTPTR_MAX - base || section->size > UINTPTR_MAX - (base + offset)) continue;
                uintptr_t begin = base + offset, limit = begin + section->size;
                if (selectorSlot >= begin && selectorSlot <= limit - sizeof(SEL)) selectorRangeOK = YES;
            }
        }
        cursor += command->cmdsize;
    }
    if (!uuidOK || !rangeOK || !selectorRangeOK || PXVAAddress(collector) != base + 0x11e90c) return NO;
    static const uint32_t entry[6] = {
        0xd503237f,0xd104c3ff,0xa90d6ffc,0xa90e67fa,0xa90f5ff8,0xa91057f6
    };
    static const uint32_t caller[6] = {
        0xaa1b03e0,0x97ffb45b,0x370001e0,0xf00e2908,0x9104d501,0xf94037e0
    };
    static const uint32_t selectorLoad[6] = {
        0xb014f188,0xd00e6c69,0xd280001c,0xf945a117,0x911c0938,0xf9400be8
    };
    if (memcmp((const void *)address, entry, sizeof(entry)) ||
        memcmp((const void *)call, caller, sizeof(caller)) ||
        memcmp((const void *)(base + 0x11edd0), selectorLoad, sizeof(selectorLoad))) return NO;
    SEL nativeSelector = *(SEL const *)selectorSlot;
    if (!nativeSelector || strcmp(sel_getName(nativeSelector), "application")) return NO;
    /* Keep authenticated pointers for calls; stripping above was for read-only
     * image/offset checks. The original pointer is supplied by Substrate. */
    PXVASceneSet = (PXVANativeSceneSet)collector;
    PXVAHandleApplicationSelector = nativeSelector;
    /* Before patching, compare the backup with the untouched system function
     * for nil and every currently enumerated application. Any mismatch/exception
     * disables the hook, never changes an entry. */
    @try {
        PXVANativePredicate untouched = (PXVANativePredicate)target;
        if (untouched(nil) != PXVANativeFallback(nil)) return NO;
        for (id handle in PXVASceneSet()) {
            id application = ((id (*)(id,SEL))objc_msgSend)(handle, nativeSelector);
            if (untouched(application) != PXVANativeFallback(application)) return NO;
        }
    } @catch (__unused NSException *exception) { return NO; }
    PXVACallerReturn = call + 8;
    attempted = YES;
    BOOL invoked = PXCloneHookFunction(target, (void *)PXVAHasVisibleApplication, (void **)&PXVAOriginal);
    if (PXVAOriginal && (PXVAAddress((const void *)PXVAOriginal) == address ||
                         PXVAAddress((const void *)PXVAOriginal) == PXVAAddress((const void *)PXVAHasVisibleApplication)))
        PXVAOriginal = NULL;
    PXVAInstalled = invoked && PXVAOriginal != NULL;
    [PXCloneProbe log:@"VISIBLE_ACTIVITY install=%d original=%d", (int)PXVAInstalled, (int)(PXVAOriginal != NULL)];
    return PXVAInstalled;
}
