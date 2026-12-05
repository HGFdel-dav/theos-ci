// SPDX-License-Identifier: MIT
// Copyright (c) 2026 OwnGoal Studio

#import "STProbe.h"
#import "STPolicy.h"

#include <errno.h>
#include <limits.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <stdbool.h>
#include <stdint.h>
#include <sys/mount.h>
#include <sys/sysctl.h>

NSString *const STCategoryDevice = @"device";
NSString *const STCategorySwap = @"swap";
NSString *const STCategoryMemoryStatus = @"memorystatus";
NSString *const STCategoryVM = @"vm";
NSString *const STCategoryDisk = @"disk";

typedef NS_ENUM(NSInteger, STReadMode) {
    STReadAuto = 0,     // 4 bytes -> int, 8 bytes -> uint64, else raw
    STReadString,       // NUL-terminated C string
    STReadBytes,        // 8-byte byte count, shown with a human size
    STReadSwapUsage,    // struct xsw_usage
};

// One row of the probe set. A writable row is an int knob: it is written as a
// 32-bit integer with sysctlbyname() and must still be 4 bytes wide when the
// write happens. minimum/maximum are this tool's own, deliberately conservative
// bounds, not values taken from anyone else's package.
typedef struct {
    const char *name;
    const char *category;
    const char *note;
    STReadMode mode;
    long long minimum;
    long long maximum;
    BOOL writable;
} STKnobSpec;

static const STKnobSpec kSpecs[] = {
    // Device identity: read for the report, never written.
    { "hw.machine", "device",
      "device model identifier (product type)", STReadString, 0, 0, NO },
    { "kern.osversion", "device",
      "system build string", STReadString, 0, 0, NO },
    { "hw.memsize", "device",
      "physical memory", STReadBytes, 0, 0, NO },

    // Swap usage: a struct of counters, not a knob.
    { "vm.swapusage", "swap",
      "swap totals, available and used, in bytes", STReadSwapUsage, 0, 0, NO },

    // memorystatus: the freezer / jetsam swap knobs.
    { "kern.memorystatus_swap_all_apps", "memorystatus",
      "let every app take part in swap (0/1)", STReadAuto, 0, 1, YES },
    { "kern.memorystatus_freeze_private_shared_pages_ratio", "memorystatus",
      "private/shared page ratio used when scoring freeze candidates",
      STReadAuto, 0, 100, YES },
    { "kern.memorystatus_freeze_pages_max", "memorystatus",
      "upper bound of pages frozen per pass; original target remains budget-limited",
      STReadAuto, 1, INT32_MAX, YES },
    { "kern.memorystatus_freeze_pages_min", "memorystatus",
      "lower bound of pages frozen per pass", STReadAuto, 0, 65536, YES },
    { "kern.memorystatus_freeze_processes_max", "memorystatus",
      "most processes frozen at once", STReadAuto, 1, 64, YES },
    { "kern.memorystatus_max_freeze_demotions_daily", "memorystatus",
      "daily cap of freeze demotions", STReadAuto, 0, 64, YES },
    { "kern.memorystatus_freeze_max_candidate_band", "memorystatus",
      "highest band a freeze candidate may sit in (15.5 adjacent XNU: max minus one)", STReadAuto, 0, 20, YES },
    { "kern.memorystatus_freeze_min_processes", "memorystatus",
      "fewest processes needed before freezing starts", STReadAuto, 0, 64, YES },
    { "kern.memorystatus_apps_idle_delay_time", "memorystatus",
      "seconds an app waits before it counts as idle", STReadAuto, 0, 3600, YES },
    { "kern.memorystatus_sysprocs_idle_delay_time", "memorystatus",
      "seconds a system process waits before it counts as idle",
      STReadAuto, 0, 3600, YES },
    { "kern.memorystatus_freeze_budget_pages_remaining", "memorystatus",
      "pages left in the current freeze budget", STReadAuto, 0, 0, NO },

    // Paging targets.
    { "vm.vm_page_free_target", "vm",
      "free page target the pager aims for", STReadAuto, 0, 1048576, YES },
    { "vm.vm_ripe_target_age_in_secs", "vm",
      "age in seconds at which a page is ripe for reclaim",
      STReadAuto, 0, 2592000, YES },
};

static const size_t kSpecCount = sizeof(kSpecs) / sizeof(kSpecs[0]);

static const STKnobSpec *STFindSpec(NSString *name) {
    const char *wanted = name.UTF8String;
    if (!wanted) {
        return NULL;
    }
    for (size_t index = 0; index < kSpecCount; index++) {
        if (strcmp(kSpecs[index].name, wanted) == 0) {
            return &kSpecs[index];
        }
    }
    return NULL;
}

NSString *STKnobCanonicalName(NSString *name) {
    if (name.length == 0) {
        return nil;
    }
    static NSString *const prefixes[] = { @"kern.", @"kern.memorystatus_", @"vm." };
    if (STFindSpec(name)) {
        return name;
    }
    for (size_t index = 0; index < sizeof(prefixes) / sizeof(prefixes[0]); index++) {
        NSString *candidate = [prefixes[index] stringByAppendingString:name];
        if (STFindSpec(candidate)) {
            return candidate;
        }
    }
    return nil;
}

// Layout of struct xsw_usage (sysctl vm.swapusage) on 64-bit Darwin.
struct st_swap_usage {
    uint64_t su_total;
    uint64_t su_avail;
    uint64_t su_used;
    uint32_t su_pagesize;
    int32_t su_encrypted;
};

#pragma mark - helpers

static NSString *STBytesLabel(unsigned long long bytes) {
    static const char *units[] = { "B", "KiB", "MiB", "GiB", "TiB", "PiB" };
    double value = (double)bytes;
    int unit = 0;
    while (value >= 1024.0 && unit < 5) {
        value /= 1024.0;
        unit++;
    }
    if (unit == 0) {
        return [NSString stringWithFormat:@"%llu B", bytes];
    }
    return [NSString stringWithFormat:@"%.2f %s", value, units[unit]];
}

static const char *STErrnoName(int error) {
    switch (error) {
        case 0:            return "OK";
        case ENOENT:       return "ENOENT";
        case ENOTDIR:      return "ENOTDIR";
        case EPERM:        return "EPERM";
        case EACCES:       return "EACCES";
        case EINVAL:       return "EINVAL";
        case ERANGE:       return "ERANGE";
        case ENOMEM:       return "ENOMEM";
        case EIO:          return "EIO";
        case ENOTSUP:      return "ENOTSUP";
        case ENAMETOOLONG: return "ENAMETOOLONG";
        default:           return "errno";
    }
}

static STState STStateForErrno(int error) {
    switch (error) {
        case ENOENT:
        case ENOTDIR:
            return STStateMissing;
        case EPERM:
        case EACCES:
            return STStateDenied;
        default:
            return STStateFailed;
    }
}

// One read of sysctlbyname: size query, then the value. Returns nil and sets
// *outError on failure. The new value is always NULL, so nothing is written.
static NSData *STReadSysctl(NSString *name, int *outError, size_t *outSize) {
    const char *cName = name.UTF8String;
    size_t size = 0;
    if (sysctlbyname(cName, NULL, &size, NULL, 0) != 0) {
        *outError = errno;
        return nil;
    }
    if (size == 0) {
        *outError = EIO;
        return nil;
    }
    if (size > 65536) {
        *outError = ENAMETOOLONG;
        return nil;
    }
    void *buffer = calloc(1, size);
    if (!buffer) {
        *outError = ENOMEM;
        return nil;
    }
    for (int attempt = 0; attempt < 3; attempt++) {
        size_t actual = size;
        if (sysctlbyname(cName, buffer, &actual, NULL, 0) == 0) {
            NSData *data = [NSData dataWithBytes:buffer length:actual];
            free(buffer);
            *outError = 0;
            *outSize = actual;
            return data;
        }
        int error = errno;
        if (error == ENOMEM && actual > size && actual <= 65536) {
            void *grown = realloc(buffer, actual);
            if (!grown) {
                free(buffer);
                *outError = ENOMEM;
                return nil;
            }
            buffer = grown;
            size = actual;
            continue;
        }
        free(buffer);
        *outError = error;
        return nil;
    }
    free(buffer);
    *outError = ENOMEM;
    return nil;
}

#pragma mark - item

@implementation STItem

- (instancetype)initWithName:(NSString *)name
                    category:(NSString *)category
                        note:(NSString *)note {
    self = [super init];
    if (self) {
        _name = [name copy];
        _category = [category copy];
        _note = [note copy];
        _state = STStateMissing;
        _errorNumber = 0;
        _kind = STKindRaw;
    }
    return self;
}

- (BOOL)present {
    return self.state == STStatePresent;
}

- (NSString *)stateLabel {
    switch (self.state) {
        case STStatePresent: return @"present";
        case STStateMissing: return @"absent";
        case STStateDenied:  return @"denied";
        case STStateFailed:  return @"error";
    }
    return @"error";
}

- (NSString *)typeLabel {
    switch (self.kind) {
        case STKindInt:       return @"int";
        case STKindUInt64:    return @"uint64";
        case STKindBytes:     return @"uint64";
        case STKindString:    return @"string";
        case STKindSwapUsage: return @"struct";
        case STKindDisk:      return @"struct";
        case STKindRaw:       return @"raw";
    }
    return @"raw";
}

- (NSString *)errorLabel {
    if (self.present) {
        return @"";
    }
    const char *message = strerror(self.errorNumber);
    NSString *reason = message ? [NSString stringWithUTF8String:message] : @"unknown";
    return [NSString stringWithFormat:@"%s (%d): %@",
            STErrnoName(self.errorNumber), self.errorNumber, reason];
}

- (NSString *)rawHex {
    if (!self.rawData || self.rawData.length == 0) {
        return @"";
    }
    const unsigned char *bytes = (const unsigned char *)self.rawData.bytes;
    NSUInteger limit = MIN(self.rawData.length, (NSUInteger)16);
    NSMutableString *hex = [NSMutableString string];
    for (NSUInteger index = 0; index < limit; index++) {
        [hex appendFormat:@"%02x", bytes[index]];
    }
    if (self.rawData.length > limit) {
        [hex appendString:@"..."];
    }
    return hex;
}

- (NSString *)valueSummary {
    switch (self.kind) {
        case STKindInt:
            return [NSString stringWithFormat:@"int %d", (int)self.signedValue];
        case STKindUInt64:
            return [NSString stringWithFormat:@"uint64 %llu", self.unsignedValue];
        case STKindBytes:
            return [NSString stringWithFormat:@"uint64 %llu bytes (%@)",
                    self.unsignedValue, STBytesLabel(self.unsignedValue)];
        case STKindString:
            return [NSString stringWithFormat:@"string \"%@\"", self.textValue ?: @""];
        case STKindSwapUsage:
            return [NSString stringWithFormat:
                    @"struct total %@, avail %@, used %@ (page %u, encrypted %@)",
                    STBytesLabel(self.swapTotalBytes),
                    STBytesLabel(self.swapAvailableBytes),
                    STBytesLabel(self.swapUsedBytes),
                    self.swapPageSize,
                    self.swapEncrypted ? @"yes" : @"no"];
        case STKindDisk:
            return [NSString stringWithFormat:@"struct %@ free of %@",
                    STBytesLabel(self.diskFreeBytes), STBytesLabel(self.diskTotalBytes)];
        case STKindRaw:
            return [NSString stringWithFormat:@"raw %lu bytes: 0x%@",
                    (unsigned long)self.rawData.length, self.rawHex];
    }
    return @"";
}

@end

#pragma mark - reads

static STItem *STProbeSpec(const STKnobSpec *spec) {
    NSString *name = [NSString stringWithUTF8String:spec->name];
    STItem *item = [[STItem alloc] initWithName:name
                                       category:[NSString stringWithUTF8String:spec->category]
                                           note:[NSString stringWithUTF8String:spec->note]];
    int error = 0;
    size_t size = 0;
    NSData *data = STReadSysctl(name, &error, &size);
    if (!data) {
        item.state = STStateForErrno(error);
        item.errorNumber = error;
        return item;
    }
    item.state = STStatePresent;
    item.rawSize = size;

    switch (spec->mode) {
        case STReadString: {
            const char *bytes = (const char *)data.bytes;
            NSUInteger length = 0;
            while (length < data.length && bytes[length] != '\0') {
                length++;
            }
            NSString *text = [[NSString alloc] initWithBytes:bytes
                                                      length:length
                                                    encoding:NSUTF8StringEncoding];
            if (text.length > 0) {
                item.kind = STKindString;
                item.textValue = text;
            } else {
                item.kind = STKindRaw;
                item.rawData = data;
            }
            break;
        }
        case STReadBytes: {
            if (size == sizeof(uint64_t)) {
                uint64_t value = 0;
                memcpy(&value, data.bytes, sizeof(value));
                item.kind = STKindBytes;
                item.unsignedValue = value;
                item.signedValue = (long long)value;
            } else {
                item.kind = STKindRaw;
                item.rawData = data;
            }
            break;
        }
        case STReadSwapUsage: {
            struct st_swap_usage usage;
            memset(&usage, 0, sizeof(usage));
            if (size == sizeof(usage)) {
                memcpy(&usage, data.bytes, sizeof(usage));
                item.kind = STKindSwapUsage;
                item.swapTotalBytes = usage.su_total;
                item.swapAvailableBytes = usage.su_avail;
                item.swapUsedBytes = usage.su_used;
                item.swapPageSize = usage.su_pagesize;
                item.swapEncrypted = usage.su_encrypted != 0;
            } else {
                item.kind = STKindRaw;
                item.rawData = data;
            }
            break;
        }
        case STReadAuto:
        default: {
            // The observed size decides the type, so a knob that is 8 bytes on
            // one build is not read as a 4-byte one.
            if (size == 4) {
                int32_t value = 0;
                memcpy(&value, data.bytes, sizeof(value));
                item.kind = STKindInt;
                item.signedValue = value;
                item.unsignedValue = (unsigned long long)(uint32_t)value;
            } else if (size == 8) {
                uint64_t value = 0;
                memcpy(&value, data.bytes, sizeof(value));
                item.kind = STKindUInt64;
                item.unsignedValue = value;
                item.signedValue = (long long)value;
            } else {
                item.kind = STKindRaw;
                item.rawData = data;
            }
            break;
        }
    }
    return item;
}

static STItem *STMakeDisk(NSString *path, NSString *note) {
    NSString *name = [NSString stringWithFormat:@"statfs(%@)", path];
    STItem *item = [[STItem alloc] initWithName:name category:STCategoryDisk note:note];
    struct statfs info;
    memset(&info, 0, sizeof(info));
    if (statfs(path.fileSystemRepresentation, &info) != 0) {
        int error = errno;
        item.state = STStateForErrno(error);
        item.errorNumber = error;
        return item;
    }
    item.state = STStatePresent;
    item.kind = STKindDisk;
    item.rawSize = sizeof(info);
    item.diskBlockSize = (unsigned long long)info.f_bsize;
    item.diskTotalBytes = (unsigned long long)info.f_blocks * item.diskBlockSize;
    item.diskFreeBytes = (unsigned long long)info.f_bavail * item.diskBlockSize;
    return item;
}

NSArray<STItem *> *STProbeAll(void) {
    NSMutableArray<STItem *> *items = [NSMutableArray arrayWithCapacity:kSpecCount + 2];
    for (size_t index = 0; index < kSpecCount; index++) {
        if (strcmp(kSpecs[index].category, STCategoryDevice.UTF8String) == 0) {
            [items addObject:STProbeSpec(&kSpecs[index])];
        }
    }
    [items addObject:STMakeDisk(@"/", @"root volume: free blocks x block size")];
    [items addObject:STMakeDisk(@"/private/var",
                                @"data volume (the space apps and tweaks use)")];
    for (size_t index = 0; index < kSpecCount; index++) {
        if (strcmp(kSpecs[index].category, STCategoryDevice.UTF8String) != 0) {
            [items addObject:STProbeSpec(&kSpecs[index])];
        }
    }
    return items;
}

NSArray<STItem *> *STTunableKnobs(void) {
    NSMutableArray<STItem *> *items = [NSMutableArray arrayWithCapacity:kSpecCount];
    for (size_t index = 0; index < kSpecCount; index++) {
        const char *category = kSpecs[index].category;
        if (strcmp(category, STCategoryDevice.UTF8String) == 0) {
            continue;
        }
        [items addObject:STProbeSpec(&kSpecs[index])];
    }
    return items;
}

STItem *STProbeNamed(NSString *name) {
    name=STKnobCanonicalName(name) ?: name;
    const STKnobSpec *spec = STFindSpec(name);
    return spec ? STProbeSpec(spec) : nil;
}

#pragma mark - write side

BOOL STKnobIsWritable(NSString *name, NSString **reason) {
    const STKnobSpec *spec = STFindSpec(name);
    if (!spec) {
        if (reason) {
            *reason = @"not in the probe set; run `swaptune info` for the names";
        }
        return NO;
    }
    if (!spec->writable) {
        if (reason) {
            if (strcmp(spec->name, "vm.swapusage") == 0) {
                *reason = @"a struct of swap counters, not a knob; never writable";
            } else if (strcmp(spec->name, "kern.memorystatus_freeze_budget_pages_remaining") == 0) {
                *reason = @"64-bit knob whose meaning is unverified; this tool never writes it";
            } else {
                *reason = @"read-only entry (identity or statfs), not a tuning knob";
            }
        }
        return NO;
    }
    return YES;
}

BOOL STKnobRange(NSString *name, long long *minimum, long long *maximum, NSString **error) {
    const STKnobSpec *spec = STFindSpec(name);
    if (!spec || !spec->writable) {
        if (error) {
            *error = @"not a writable knob";
        }
        return NO;
    }
    if (minimum) {
        *minimum = spec->minimum;
    }
    if (maximum) {
        *maximum = spec->maximum;
    }
    return YES;
}

BOOL STKnobIntegerValue(NSString *name, long long *value, NSString **error) {
    STItem *item = STProbeNamed(name);
    if (!item) {
        if (error) {
            *error = @"not in the probe set";
        }
        return NO;
    }
    if (!item.present) {
        if (error) {
            *error = [NSString stringWithFormat:@"%@ is not readable here (%@)",
                      name, item.errorLabel];
        }
        return NO;
    }
    if (item.kind == STKindInt) {
        *value = item.signedValue;
        return YES;
    }
    if (item.kind == STKindUInt64) {
        *value = item.signedValue;
        return YES;
    }
    if (error) {
        *error = [NSString stringWithFormat:@"%@ holds a %@, not an integer",
                  name, item.typeLabel];
    }
    return NO;
}

int STWriteKnob(NSString *name, long long value, NSString **error) {
    name=STKnobCanonicalName(name) ?: name;
    if(!STPolicyWriteAllowed(error))return EPERM;
    const STKnobSpec *spec = STFindSpec(name);
    if (!spec) {
        if (error) {
            *error = @"not in the probe set";
        }
        return ENOENT;
    }
    if (!spec->writable) {
        if (error) {
            *error = @"not a writable knob";
        }
        return EPERM;
    }
    if (value < spec->minimum || value > spec->maximum) {
        if (error) {
            *error = [NSString stringWithFormat:@"outside %lld...%lld",
                      spec->minimum, spec->maximum];
        }
        return ERANGE;
    }

    // The width is re-read every time: a write is only made when the knob is
    // the 4-byte integer this tool knows how to write.
    size_t size = 0;
    if (sysctlbyname(spec->name, NULL, &size, NULL, 0) != 0) {
        int failure = errno;
        if (error) {
            *error = [NSString stringWithFormat:@"size query failed: %s (%d)",
                      STErrnoName(failure), failure];
        }
        return failure;
    }
    if (size != sizeof(int32_t)) {
        if (error) {
            *error = [NSString stringWithFormat:
                      @"%s is %lu bytes wide, not a 4-byte int; refusing to write",
                      spec->name, (unsigned long)size];
        }
        return EINVAL;
    }
    if (value < INT32_MIN || value > INT32_MAX) {
        if (error) {
            *error = @"does not fit a 32-bit integer";
        }
        return ERANGE;
    }

    if(!STPolicyWriteAllowed(error))return ECANCELED;
    int32_t payload = (int32_t)value;
    if (sysctlbyname(spec->name, NULL, NULL, &payload, sizeof(payload)) != 0) {
        int failure = errno;
        if (error) {
            *error = [NSString stringWithFormat:@"write failed: %s (%d)",
                      STErrnoName(failure), failure];
        }
        return failure;
    }
    return 0;
}

#pragma mark - explicit manual budget action
// BEGIN ST_BUDGET_FLOW_C
// This small flow is also extracted verbatim for portable tests. Only the
// production callbacks below touch sysctl; it is not another transaction layer.
typedef struct {
    uint32_t enabled, interval;
    uint64_t remaining, multiplier;
} STBudgetSnapshot;
typedef struct {
    int (*read)(void *, STBudgetSnapshot *);
    int (*claim)(void *, bool);
    bool (*canceled)(void *);
    int (*write100)(void *);
} STBudgetOps;
typedef struct {
    const char *state;
    int error, readbackError;
    unsigned writeAttempts;
    bool claimConsumed, canceledAfterSubmission;
    STBudgetSnapshot before, finalCheck, after;
} STBudgetResult;
static const char *STBudgetReadFailure(int error) {
    if(error==ENOENT||error==ENOTDIR)return "interface_missing";
    if(error==EPERM||error==EACCES)return "read_denied";
    if(error==EPROTO)return "width_or_value_invalid";
    if(error==EAGAIN)return "window_changed_during_read";
    return "read_failed";
}
static const char *STBudgetPrecondition(STBudgetSnapshot value) {
    if(value.enabled!=1)return "freeze_disabled";
    if(value.multiplier!=100)return "multiplier_not_100";
    if(value.remaining!=0)return "budget_already_available";
    return "eligible_for_manual_attempt_permission_unverified";
}
static STBudgetResult STBudgetExecute(const STBudgetOps *ops,void *context,
                                     bool renew,bool confirmed,bool dryRun) {
    STBudgetResult result={0};result.state="invalid_request";result.error=EINVAL;
    if(!ops||!ops->read||!ops->claim||!ops->canceled||!ops->write100)return result;
    if(renew&&ops->canceled(context)){result.state="canceled_before_submission";result.error=ECANCELED;return result;}
    result.error=ops->read(context,&result.before);
    if(result.error){result.state=STBudgetReadFailure(result.error);return result;}
    result.state=STBudgetPrecondition(result.before);
    if(!renew||dryRun){result.error=0;return result;}
    if(!confirmed){result.state="confirmation_required";result.error=EPERM;return result;}
    if(result.before.enabled!=1||result.before.multiplier!=100||result.before.remaining!=0){result.error=EBUSY;return result;}
    if(ops->canceled(context)){result.state="canceled_before_submission";result.error=ECANCELED;return result;}
    result.error=ops->claim(context,confirmed);
    if(result.error){
        result.state=result.error==EALREADY?"attempt_already_claimed":
            result.error==ECANCELED?"canceled_before_submission":"policy_refused";
        return result;
    }
    result.claimConsumed=true;
    // Claim remains consumed if this final read fails. Never turn an unknown
    // or canceled write into a retry. No persistent/global exclusion claimed.
    result.error=ops->read(context,&result.finalCheck);
    if(result.error){result.state=STBudgetReadFailure(result.error);return result;}
    if(result.finalCheck.enabled!=1||result.finalCheck.multiplier!=100||
       result.finalCheck.remaining!=0||result.finalCheck.interval!=result.before.interval) {
        result.state="precondition_changed";result.error=EAGAIN;return result;
    }
    if(ops->canceled(context)){result.state="canceled_before_submission";result.error=ECANCELED;return result;}
    result.writeAttempts=1;
    result.error=ops->write100(context); // exactly one attempt, even EINTR
    result.readbackError=ops->read(context,&result.after); // observe, never undo
    result.canceledAfterSubmission=ops->canceled(context);
    if(result.error) {
        result.state=(result.error==EPERM||result.error==EACCES)?"write_denied_no_retry":
            (result.error==EINVAL||result.error==ENOTSUP)?"write_refused_no_retry":"write_outcome_unknown_no_retry";
        return result;
    }
    if(result.readbackError){result.state="readback_unknown_no_retry";return result;}
    // An interval change is observational, not proof that no other actor also
    // changed state. All fields remain visible; do not claim freezing succeeded.
    if(result.after.enabled!=1||result.after.multiplier!=100||
       (uint32_t)(result.after.interval-result.finalCheck.interval)!=1) {
        result.state="window_change_unconfirmed_no_retry";return result;
    }
    result.state=result.after.remaining?"new_window_budget_observed":"new_window_no_budget_observed";
    return result;
}
// END ST_BUDGET_FLOW_C

// Separate from kSpecs: these reads never expand the ordinary writable-knob
// list or turn the 64-bit multiplier into an STWriteKnob target.
static const struct {
    STKnobSpec spec;
    size_t width;
    BOOL required;
} kBudgetReads[] = {
    {{"vm.freeze_enabled","vm","freezer enabled (read only)",STReadAuto,0,0,NO},4,YES},
    {{"kern.memorystatus_freeze_budget_pages_remaining","memorystatus","remaining write budget, not free swap space",STReadAuto,0,0,NO},8,YES},
    {{"kern.memorystatus_freeze_budget_multiplier","memorystatus","same-value write resets the window; special permission required",STReadAuto,0,0,NO},8,YES},
    {{"kern.memorystatus_freeze_interval","memorystatus","budget window identifier",STReadAuto,0,0,NO},4,YES},
    {{"kern.memorystatus_freeze_pageouts","memorystatus","pageout counter, not current swap bytes",STReadAuto,0,0,NO},8,NO},
    {{"kern.memorystatus_freezer_process_considered_count","memorystatus","window statistics",STReadAuto,0,0,NO},8,NO},
    {{"kern.memorystatus_freezer_error_excess_shared_memory_count","memorystatus","shared-memory eligibility failures",STReadAuto,0,0,NO},8,NO},
    {{"kern.memorystatus_freezer_error_low_private_shared_ratio_count","memorystatus","private/shared eligibility failures",STReadAuto,0,0,NO},8,NO},
    {{"kern.memorystatus_freezer_error_no_swap_space_count","memorystatus","window no-swap-space failures",STReadAuto,0,0,NO},8,NO},
    {{"kern.memorystatus_freezer_error_no_compressor_space_count","memorystatus","window no-compressor-space failures",STReadAuto,0,0,NO},8,NO},
    {{"kern.memorystatus_swap_all_apps","memorystatus","optional interface; absence does not disable other freezer capabilities",STReadAuto,0,0,NO},4,NO}
};
static int STBudgetCollect(void *raw,STBudgetSnapshot *snapshot) {
    NSMutableDictionary *context=(__bridge NSMutableDictionary *)raw;
    NSMutableArray *rows=[NSMutableArray array];int firstError=0;
    STItem *start=STProbeSpec(&kBudgetReads[3].spec);
    if(!start.present)firstError=start.errorNumber?:EIO;
    else if(start.rawSize!=4)firstError=EPROTO;
    uint64_t values[4]={0};
    for(size_t i=0;i<sizeof(kBudgetReads)/sizeof(kBudgetReads[0]);i++) {
        STItem *item=STProbeSpec(&kBudgetReads[i].spec);
        BOOL widthOK=item.present&&item.rawSize==kBudgetReads[i].width;
        int error=item.present?(widthOK?0:EPROTO):(item.errorNumber?:EIO);
        NSString *readState=error?@(STBudgetReadFailure(error)):@"readable_not_write_permission";
        [rows addObject:@{@"name":item.name,@"state":readState,@"required":@(kBudgetReads[i].required),
            @"width":@(item.rawSize),@"expectedWidth":@(kBudgetReads[i].width),@"errno":@(error),
            @"value":widthOK?@(item.unsignedValue):(id)NSNull.null}];
        if(kBudgetReads[i].required) {
            if(error&&!firstError)firstError=error;
            if(i<4&&widthOK)values[i]=item.unsignedValue;
        }
    }
    STItem *end=STProbeSpec(&kBudgetReads[3].spec);
    if(!end.present&&!firstError)firstError=end.errorNumber?:EIO;
    if(end.present&&end.rawSize!=4&&!firstError)firstError=EPROTO;
    if(!firstError&&(values[0]>1||start.unsignedValue!=values[3]||end.unsignedValue!=values[3]))
        firstError=values[0]>1?EPROTO:EAGAIN;
    snapshot->enabled=(uint32_t)values[0];snapshot->remaining=values[1];
    snapshot->multiplier=values[2];snapshot->interval=(uint32_t)values[3];
    NSMutableArray *samples=context[@"samples"];
    [samples addObject:@{@"sequence":@(samples.count),@"fields":rows,@"readError":@(firstError),
        @"intervalStart":start.present?@(start.unsignedValue):(id)NSNull.null,
        @"intervalEnd":end.present?@(end.unsignedValue):(id)NSNull.null,
        @"simultaneousSnapshot":@NO}];
    return firstError;
}
static bool STBudgetCanceled(void *context) {(void)context;return STPolicyCanceled();}
static int STBudgetClaim(void *raw,bool confirmed) {
    NSMutableDictionary *context=(__bridge NSMutableDictionary *)raw;NSString *reason=nil;
    int error=STPolicyClaimBudgetRenewal(confirmed,&reason);
    if(reason)context[@"policyReason"]=reason;
    return error;
}
static int STBudgetWrite100(void *context) {
    (void)context;
    // The width was read twice in preflight. Keep the payload fixed and never
    // route this effectful same-value write through ordinary 32-bit knobs.
    uint64_t multiplier=100;
    errno=0;
    int result=sysctlbyname("kern.memorystatus_freeze_budget_multiplier",NULL,NULL,
                           &multiplier,sizeof(multiplier));
    return result==0?0:(errno?:EIO);
}
NSDictionary *STBudgetCommand(BOOL renew,BOOL confirmed,BOOL dryRun) {
    NSMutableDictionary *context=[@{@"samples":[NSMutableArray array]} mutableCopy];
    STBudgetOps ops={STBudgetCollect,STBudgetClaim,STBudgetCanceled,STBudgetWrite100};
    STBudgetResult result=STBudgetExecute(&ops,(__bridge void *)context,renew,confirmed,dryRun);
    NSString *state=@(result.state);
    BOOL observed=[state isEqual:@"new_window_budget_observed"];
    BOOL readOK=!renew||dryRun;
    readOK=readOK&&result.error==0;
    return @{@"schema":@1,@"action":renew?@"renew":@"status",@"dryRun":@(dryRun),
        @"state":state,@"errno":@(result.error),@"readbackErrno":@(result.readbackError),
        @"writeAttempts":@(result.writeAttempts),@"claimConsumed":@(result.claimConsumed),
        @"canceledAfterSubmission":@(result.canceledAfterSubmission),
        @"commandCompleted":@(readOK||observed),@"budgetObservedAfter":@(observed),
        @"freezingVerified":@NO,@"reversible":@NO,@"automaticRetry":@NO,
        @"permission":@"experiment entitlement and kernel acceptance required; not proven by readability",
        @"concurrency":@"one claim per process; other processes or kernel changes are not excluded",
        @"warning":@"100-to-100 resets the budget window/statistics; may permit extra NAND writes and energy use; no rollback",
        @"samples":context[@"samples"],@"policyReason":context[@"policyReason"]?:@""};
}
