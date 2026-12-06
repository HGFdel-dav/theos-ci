// SPDX-License-Identifier: MIT
// Portable safety core; no syscalls or writes without caller-supplied callbacks.
#pragma once
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include <string.h>
#include <limits.h>

#define ST_PROTECT_PRIORITY 4
#define ST_PRIORITY_MAX 21
#define ST_TX_MAX 32

typedef struct { int32_t priority; uint32_t reserved; uint64_t user_data; } STPriorityProperties;
typedef struct { int32_t pid, priority; uint64_t user_data; int32_t limit; uint32_t state; } STPriorityEntry;
_Static_assert(sizeof(STPriorityProperties)==16, "priority properties ABI");
_Static_assert(offsetof(STPriorityProperties,user_data)==8, "priority user data ABI");
_Static_assert(sizeof(STPriorityEntry)==24, "priority query ABI");

static inline bool STCoreTarget(const char *machine,const char *build,int major,int minor) {
    return machine && build && !strcmp(machine,"iPhone13,2") && !strcmp(build,"19F77") && major==15 && minor==5;
}
static inline bool STCoreRange(uint64_t start,uint64_t size,uint64_t address,size_t bytes) {
    return bytes && size && address>=start && bytes<=size && address-start<=size-bytes;
}
static inline bool STCoreKernelAddress(uint64_t address) {
    uint32_t high=(uint32_t)(address>>32);
    return high>=0xfffffff0u && high<0xffffffffu;
}

typedef struct {
    uint64_t slide,staticBase,base,virtBase,virtSize,physBase,physSize;
    int layout;
} STCoreConstants;
static inline bool STCoreConstantsValid(STCoreConstants c) {
    if (!STCoreKernelAddress(c.staticBase)||!STCoreKernelAddress(c.base)||!STCoreKernelAddress(c.virtBase))return false;
    if ((c.staticBase&0x3fff)||(c.base&0x3fff)||(c.slide&0x3fff)||c.slide>UINT64_C(0x80000000))return false;
    if (c.staticBase>UINT64_MAX-c.slide || c.base!=c.staticBase+c.slide)return false;
    // RootHide's boot initializer deliberately leaves virtSize unreported (0).
    // No consumer uses this field to authorize reads: segment/19F77 identity
    // validation remains mandatory. Never invent a size; a reported size must
    // still satisfy the original bounds.
    if (c.virtSize&&(c.virtSize<UINT64_C(0x1000000)||c.virtSize>UINT64_C(0x10000000000)))return false;
    if (!c.physBase||c.physBase>=UINT64_C(0x1000000000000)||c.physSize<UINT64_C(0x8000000)||c.physSize>UINT64_C(0x10000000000))return false;
    return true;
}
// Two documented libjailbreak PREFIX layouts, not guesses of kernel offsets.
// Ambiguous or corrupt layout is rejected, not selected by OS major alone.
static inline bool STCoreConstantsDecode(const uint64_t *w,size_t n,STCoreConstants *out) {
    if (!w||n<11||!out)return false;
    STCoreConstants old={w[0],w[1],w[2],w[3],w[4],w[5],w[6],2};
    STCoreConstants now={w[0],w[1],w[4],w[5],w[6],w[7],w[8],3};
    bool a=STCoreConstantsValid(old),b=STCoreConstantsValid(now);
    if (a==b)return false;
    *out=a?old:now;return true;
}

typedef struct { uint64_t address,before,after; unsigned width; } STTxOp;
typedef bool (*STTxRead)(void *,uint64_t,unsigned,uint64_t *);
typedef bool (*STTxWrite)(void *,uint64_t,unsigned,uint64_t,bool);
typedef bool (*STTxPermit)(void *);
typedef enum { STTxOK,STTxDryRun,STTxInvalid,STTxPreflight,STTxCanceled,STTxRolledBack,STTxUncertain } STTxState;
typedef struct { STTxState state; size_t changed,attempted,rollbackFailures; } STTxResult;
static inline bool STTxOpsValid(const STTxOp *ops,size_t count) {
    if (!ops||!count||count>ST_TX_MAX)return false;
    for(size_t i=0;i<count;i++) {
        const STTxOp *o=&ops[i];
        if ((o->width!=4&&o->width!=8)||(o->address&(o->width-1))||o->address>UINT64_MAX-o->width)return false;
        if (o->width==4&&(o->before>UINT32_MAX||o->after>UINT32_MAX))return false;
        for(size_t j=0;j<i;j++)if(o->address<ops[j].address+ops[j].width&&ops[j].address<o->address+o->width)return false;
    }
    return true;
}
// Preflight ALL reads before the first write. Recheck permission and expected
// value on every write. A failed write may have changed memory: include that
// attempted slot in rollback. Detect an observed intervening value; callers
// must NOT infer atomic compare-and-write from separate callbacks. Runtime
// sysctl mutation stays blocked until cross-writer coordination is resolved.
static inline STTxResult STCoreTransaction(const STTxOp *ops,size_t count,
    STTxRead read,STTxWrite write,STTxPermit permit,void *ctx,bool dryRun) {
    STTxResult r={STTxInvalid,0,0,0};
    if(!STTxOpsValid(ops,count)||!read||!write||!permit)return r;
    r.state=STTxPreflight;
    if(!dryRun&&!permit(ctx))return r;
    for(size_t i=0;i<count;i++) {
        uint64_t v=0;
        if(!read(ctx,ops[i].address,ops[i].width,&v)||v!=ops[i].before)return r;
    }
    if(dryRun){r.state=STTxDryRun;return r;}
    bool attempted[ST_TX_MAX]={false};
    for(size_t i=0;i<count;i++) {
        const STTxOp *o=&ops[i];uint64_t current=0;
        if(o->before==o->after)continue;
        if(!permit(ctx)){r.state=STTxCanceled;goto rollback;}
        if(!read(ctx,o->address,o->width,&current)||current!=o->before){r.state=STTxCanceled;goto rollback;}
        attempted[i]=true;r.attempted++;
        bool ok=write(ctx,o->address,o->width,o->after,false);
        uint64_t back=0;
        if(!read(ctx,o->address,o->width,&back)||!ok||back!=o->after){r.state=STTxRolledBack;goto rollback;}
        r.changed++;
    }
    // Confirm the complete result, not only each individual write. Permission
    // revoked after the last write still cancels this operation and rolls back.
    if(!permit(ctx)){r.state=STTxCanceled;goto rollback;}
    for(size_t i=0;i<count;i++) {
        uint64_t back=0;
        if(!read(ctx,ops[i].address,ops[i].width,&back)||back!=ops[i].after) {
            r.state=STTxRolledBack;goto rollback;
        }
    }
    if(!permit(ctx)){r.state=STTxCanceled;goto rollback;}
    r.state=STTxOK;return r;
rollback:
    for(size_t index=count;index>0;index--) {
        size_t i=index-1;if(!attempted[i])continue;
        uint64_t current=0;
        if(!read(ctx,ops[i].address,ops[i].width,&current)){r.rollbackFailures++;continue;}
        if(current==ops[i].before)continue;
        if(current!=ops[i].after){r.rollbackFailures++;continue;}
        uint64_t back=0;
        if(!write(ctx,ops[i].address,ops[i].width,ops[i].before,true)||
           !read(ctx,ops[i].address,ops[i].width,&back)||back!=ops[i].before)r.rollbackFailures++;
    }
    r.state=r.rollbackFailures?STTxUncertain:(r.state==STTxCanceled?STTxCanceled:STTxRolledBack);
    return r;
}
