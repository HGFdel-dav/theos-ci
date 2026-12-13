#ifndef LOCAL_SYSTEMKEYBOARDUNIFIER_CLOUD_LIFECYCLE_H
#define LOCAL_SYSTEMKEYBOARDUNIFIER_CLOUD_LIFECYCLE_H
#include "LocalSystemKeyboardUnifierCloudCore.h"
/* Values are generations, not object addresses. Advance session on every focus
 * transition (including A->B->A), composition on every marked-text change/end,
 * layout on input-mode change and settings after a new configuration snapshot. */
typedef enum { LKUCloudProviderOff=0, LKUCloudProviderBaidu=1, LKUCloudProviderSogou=2 } LKUCloudProvider;
typedef struct {
 uint64_t session, composition, layout, settings;
 LKUCloudProvider provider;
 bool enabled, secureKnown, secure, systemChinesePhonetic;
} LKUCloudContext;
typedef struct {
 uint64_t next, pending;
 LKUCloudContext context;
 char query[97];
 bool active;
} LKUCloudLifecycle;
/* Zero initialization is disabled. Confine one instance to one serial executor.
 * Query must be canonical lowercase ASCII and never exceed 96 bytes. */
bool local_systemkeyboardunifier_cloudEligible(const LKUCloudContext *context,const char *query);
bool local_systemkeyboardunifier_cloudContextEqual(const LKUCloudContext *a,const LKUCloudContext *b);
uint64_t local_systemkeyboardunifier_cloudStart(LKUCloudLifecycle *state,const LKUCloudContext *context,const char *query);
bool local_systemkeyboardunifier_cloudMatches(const LKUCloudLifecycle *state,uint64_t token,const LKUCloudContext *current,const char *query);
bool local_systemkeyboardunifier_cloudTake(LKUCloudLifecycle *state,uint64_t token,const LKUCloudContext *current,const char *query);
void local_systemkeyboardunifier_cloudInvalidate(LKUCloudLifecycle *state);
#endif
