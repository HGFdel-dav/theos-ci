// SPDX-License-Identifier: MIT
// Candidate apply targets are opt-in only, not performance recommendations.
// Unselected targets preserve the values sampled before this invocation.
// Unsupported values remain visible and are rejected; never silently clamp.
#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include "STLocalRepairCore.h"
typedef struct { const char *key; int32_t value; } STSmoothDefault;
static const STSmoothDefault STSmoothDefaults[] = {
    {"kern.memorystatus_freeze_private_shared_pages_ratio",0},
    {"kern.memorystatus_freeze_pages_max",INT32_MAX},
    {"kern.memorystatus_freeze_pages_min",64},
    {"kern.memorystatus_freeze_processes_max",32},
    {"kern.memorystatus_max_freeze_demotions_daily",4},
    {"kern.memorystatus_freeze_max_candidate_band",40},
    {"kern.memorystatus_freeze_min_processes",0},
    {"kern.memorystatus_apps_idle_delay_time",0},
    {"kern.memorystatus_sysprocs_idle_delay_time",0},
};
#define ST_SMOOTH_DEFAULT_COUNT (sizeof(STSmoothDefaults)/sizeof(STSmoothDefaults[0]))
static inline bool STSmoothChoiceEnabled(bool enabled,bool explicitlySelected) { return STLocalCapChoiceEnabled(enabled,explicitlySelected); }
static inline bool STSmoothTarget(const char *key, int32_t current, int32_t *target) {
    if (!key || !target || current < 0) return false;
    for (size_t i=0;i<ST_SMOOTH_DEFAULT_COUNT;i++) {
        if (!strcmp(key,STSmoothDefaults[i].key)) { *target=STSmoothDefaults[i].value;return true; }
    }
    return false;
}
static inline bool STSmoothTargetForChoice(const char *key,int32_t current,int32_t *target,bool enabled,bool explicitlySelected) {
    if(!STSmoothChoiceEnabled(enabled,explicitlySelected)||!STLocalCoreDefaultSelected(key,explicitlySelected))return false;
    return STSmoothTarget(key,current,target);
}
// Only the deliberately excluded default band row is an expected skip.
// Explicit requests and any outstanding band record remain unresolved errors.
static inline bool STSmoothDefaultSkip(const char *key,const char *state,bool optedIn,
                                       bool explicitlyRequested,bool hasRecord) {
    return optedIn&&!explicitlyRequested&&!hasRecord&&key&&state&&
        !strcmp(key,"kern.memorystatus_freeze_max_candidate_band")&&!strcmp(state,"unsupported");
}
// The same original ordinary whitelist serves apply and recorded restoration.
// Paging targets are explicit overrides only; no new default paging values.
static inline bool STSmoothKnownKnob(const char *key) {
    int32_t unused;
    return key && (STSmoothTarget(key,0,&unused) ||
        !strcmp(key,"kern.memorystatus_swap_all_apps") ||
        !strcmp(key,"vm.vm_page_free_target") ||
        !strcmp(key,"vm.vm_ripe_target_age_in_secs"));
}
static inline bool STSmoothRetargetAllowed(int32_t current,int32_t previousAfter,const char *state) {
    return state && !strcmp(state,"readback_verified") && current==previousAfter;
}
// An unresolved operation is not permission to repeat either apply OR restore.
// Equality can be reported separately; it does not prove this writer succeeded.
static inline bool STSmoothAttemptUnresolved(const char *state) {
    return !state || strcmp(state,"readback_verified") != 0;
}
static inline const char *STSmoothFreezerReceipt(bool protectionOnly,bool priorMatches,
                                                const char *priorState,bool failed,
                                                bool enabled,bool dry) {
    if (protectionOnly)
        return priorMatches && priorState ? priorState : "deferred";
    if (failed) return "failed";
    return dry ? "planned" : enabled ? "applied" : "disabled";
}
// Exact stale-value detection, NOT an atomic compare-and-swap guarantee.
static inline bool STSmoothOwnedValue(int32_t now,int32_t before,int32_t after) {
    return now==before || now==after;
}
static inline bool STSmoothRecordBoot(long long a,long long b,long long x,long long y) {
    return a>0 && x>0 && a==x && b>=0 && y>=0 && b==y;
}
