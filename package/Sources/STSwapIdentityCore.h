// SPDX-License-Identifier: MIT
// Read-only exact-image observation. Never a lock, allocation or write permit.
#ifndef ST_SWAP_IDENTITY_CORE_H
#define ST_SWAP_IDENTITY_CORE_H
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <limits.h>
#include "STSwapIdentity19F77.h"

typedef enum {
    STSIOK=0, STSITarget, STSIBase, STSIHeader, STSIUUID,
    STSILayout, STSICodeMismatch, STSIReadFailed, STSICanceled,
    STSIChanged, STSIValues
} STSIState;
typedef struct {
    bool (*read)(void *,uint64_t,void *,size_t);
    bool (*canceled)(void *);
    void *context;
} STSIOps;
typedef struct {
    uint64_t configAddress,activeAddress,hiwaterAddress;
    uint32_t configRaw,configEffective,active;
    uint64_t segmentBytes,hiwater,reclaim,minimum;
    uint64_t initialHiwater,initialReclaim,initialMinimum;
    bool overConfigured;
} STSIObservation;
static inline uint32_t STSIU32(const uint8_t *p) {
    return (uint32_t)p[0]|((uint32_t)p[1]<<8)|((uint32_t)p[2]<<16)|((uint32_t)p[3]<<24);
}
static inline uint64_t STSIU64(const uint8_t *p) {
    return (uint64_t)STSIU32(p)|((uint64_t)STSIU32(p+4)<<32);
}
static inline STSIState STSIRead(const STSIOps *ops,uint64_t a,void *p,size_t n) {
    if(!ops||!ops->read||!ops->canceled||!p||!n||a>UINT64_MAX-n)return STSIReadFailed;
    size_t done=0;
    while(done<n) {
        if(ops->canceled(ops->context))return STSICanceled;
        size_t step=4096-(size_t)((a+done)&4095);if(step>n-done)step=n-done;
        if(!ops->read(ops->context,a+done,(uint8_t *)p+done,step))return STSIReadFailed;
        done+=step;
    }
    return ops->canceled(ops->context)?STSICanceled:STSIOK;
}
static inline STSIState STSICheckCommands(const uint8_t *commands,uint64_t slide) {
    size_t at=0;unsigned uuidCount=0;uint32_t seen=0;int mode=-1;
    const size_t segmentCount=sizeof(STSI_SEGMENTS)/sizeof(STSI_SEGMENTS[0]);
    for(unsigned i=0;i<STSI_NCMDS;i++) {
        if(at>STSI_COMMAND_BYTES||STSI_COMMAND_BYTES-at<8)return STSIHeader;
        const uint8_t *p=commands+at;uint32_t kind=STSIU32(p),n=STSIU32(p+4);
        if(n<8||(n&7)||n>STSI_COMMAND_BYTES-at)return STSIHeader;
        if(kind==0x1b) {
            if(n!=24||++uuidCount!=1||memcmp(p+8,STSI_UUID,16))return STSIUUID;
        } else if(kind==0x19) {
            if(n<72)return STSILayout;
            size_t j=0;while(j<segmentCount&&memcmp(p+8,STSI_SEGMENTS[j].name,16))j++;
            if(j==segmentCount||(seen&(1u<<j)))return STSILayout;
            seen|=1u<<j;const STSISegment *s=&STSI_SEGMENTS[j];
            if(n!=72+80*s->nsects||STSIU32(p+64)!=s->nsects||
               STSIU64(p+32)!=s->size||STSIU64(p+40)!=s->fileoff||
               STSIU64(p+48)!=s->filesize||STSIU32(p+56)!=s->maxprot||
               STSIU32(p+60)!=s->initprot)return STSILayout;
            uint64_t address=STSIU64(p+24);
            if(s->address>UINT64_MAX-slide)return STSILayout;
            int thisMode=address==s->address?0:(address==s->address+slide?1:-1);
            if(thisMode<0)return STSILayout;
            // Accept either header representation, never add slide twice.
            // Empty prelink placeholders authorize no reads and need no mode.
            if(s->size) {
                if(mode>=0&&mode!=thisMode)return STSILayout;
                mode=thisMode;
            }
        }
        at+=n;
    }
    return at==STSI_COMMAND_BYTES&&uuidCount==1&&
        seen==((1u<<segmentCount)-1)&&mode>=0?STSIOK:STSILayout;
}
static inline bool STSIRange(const char *name,uint64_t a,size_t n) {
    for(size_t i=0;i<sizeof(STSI_SEGMENTS)/sizeof(STSI_SEGMENTS[0]);i++) {
        const STSISegment *s=&STSI_SEGMENTS[i];
        if(!strcmp(s->name,name)&&n&&n<=s->size&&a>=s->address&&a-s->address<=s->size-n)return true;
    }
    return false;
}
static inline STSIState STSIObserve(bool target,uint64_t staticBase,uint64_t liveBase,
                                    uint64_t slide,const STSIOps *ops,STSIObservation *out) {
    if(!out)return STSIValues;
    memset(out,0,sizeof(*out));
    if(!target)return STSITarget;
    if(staticBase!=STSI_STATIC_BASE||slide>UINT64_C(0x100000000)||(slide&0x3fff)||
       staticBase>UINT64_MAX-slide||liveBase!=staticBase+slide)return STSIBase;
    uint8_t header[32],commands[STSI_COMMAND_BYTES];
    STSIState r=STSIRead(ops,liveBase,header,sizeof(header));if(r!=STSIOK)return r;
    if(STSIU32(header)!=0xfeedfacf||STSIU32(header+4)!=0x100000c||
       STSIU32(header+8)!=0xc0000002||STSIU32(header+12)!=2||
       STSIU32(header+16)!=STSI_NCMDS||STSIU32(header+20)!=STSI_COMMAND_BYTES)return STSIHeader;
    r=STSIRead(ops,liveBase+32,commands,sizeof(commands));if(r!=STSIOK)return r;
    r=STSICheckCommands(commands,slide);if(r!=STSIOK)return r;
    uint8_t buffer[256];
    for(size_t i=0;i<sizeof(STSI_CODE)/sizeof(STSI_CODE[0]);i++) {
        const STSICode *code=&STSI_CODE[i];
        if(!STSIRange("__TEXT_EXEC",code->address,code->size)||code->address>UINT64_MAX-slide-code->size)return STSILayout;
        for(size_t done=0;done<code->size;) {
            size_t n=code->size-done;if(n>sizeof(buffer))n=sizeof(buffer);
            r=STSIRead(ops,code->address+slide+done,buffer,n);if(r!=STSIOK)return r;
            if(memcmp(buffer,code->bytes+done,n))return STSICodeMismatch;
            done+=n;
        }
    }
    if(!STSIRange("__DATA",STSI_CONFIG,8)||STSI_ACTIVE!=STSI_CONFIG+4||
       !STSIRange("__DATA",STSI_SEGMENT_BYTES,32)||STSI_HIWATER!=STSI_SEGMENT_BYTES+8||
       STSI_RECLAIM!=STSI_SEGMENT_BYTES+16||STSI_MINIMUM!=STSI_SEGMENT_BYTES+24||
       STSI_CONFIG>UINT64_MAX-slide-8||STSI_SEGMENT_BYTES>UINT64_MAX-slide-32)return STSILayout;
    uint8_t pairs[2][8],thresholds[2][32];
    for(unsigned sample=0;sample<2;sample++) {
        r=STSIRead(ops,STSI_CONFIG+slide,pairs[sample],8);if(r!=STSIOK)return r;
        r=STSIRead(ops,STSI_SEGMENT_BYTES+slide,thresholds[sample],32);if(r!=STSIOK)return r;
    }
    if(memcmp(pairs[0],pairs[1],8)||memcmp(thresholds[0],thresholds[1],32))return STSIChanged;
    STSIObservation value={0};value.configRaw=STSIU32(pairs[1]);value.active=STSIU32(pairs[1]+4);
    value.segmentBytes=STSIU64(thresholds[1]);
    if(value.configRaw>INT32_MAX||value.active>INT32_MAX||!value.segmentBytes||value.segmentBytes>(UINT64_C(128)<<20))return STSIValues;
    value.configEffective=value.configRaw?value.configRaw:5;
    value.hiwater=STSIU64(thresholds[1]+8);value.reclaim=STSIU64(thresholds[1]+16);value.minimum=STSIU64(thresholds[1]+24);
    value.initialHiwater=(UINT64_C(64)<<20)/value.segmentBytes;
    uint32_t maxSegments=(uint32_t)((UINT64_C(128)<<20)/value.segmentBytes);
    // Exact init uses W-register 17*x / 10 and 13*x / 10; it does NOT
    // multiply the 128MiB base by 34/26. Preserve 32-bit multiply semantics.
    value.initialReclaim=(uint32_t)(maxSegments*17u)/10u;value.initialMinimum=(uint32_t)(maxSegments*13u)/10u;
    value.overConfigured=value.active>value.configEffective;
    value.configAddress=STSI_CONFIG+slide;value.activeAddress=STSI_ACTIVE+slide;value.hiwaterAddress=STSI_HIWATER+slide;
    if(ops->canceled(ops->context))return STSICanceled;
    *out=value;return STSIOK; // two equal observations, NOT a lock/atomic snapshot
}
#endif
