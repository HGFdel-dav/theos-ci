#include "DYYYRotationTracePolicy.h"
#include <assert.h>
#include <stdio.h>
int main(void) {
    DYYYTraceEpoch s={0};
    assert(!DYYYTraceEpochLive(&s,0));
    assert(!DYYYTraceEpochBegin(&s,NAN));
    assert(!DYYYTraceEpochBegin(&s,-1));
    assert(DYYYTraceEpochBegin(&s,1)==1);
    assert(DYYYTraceEpochLive(&s,1));
    assert(!DYYYTraceEpochLive(&s,0.9));
    assert(DYYYTraceEpochLive(&s,16));
    assert(!DYYYTraceEpochLive(&s,16.001));
    assert(!DYYYTraceEpochTake(&s,2,0,false));
    for (unsigned i=0;i<12;i++) assert(DYYYTraceEpochTake(&s,2,4,false));
    assert(s.geometry==48 && !DYYYTraceEpochTake(&s,2,1,false));
    assert(DYYYTraceEpochTake(&s,2,8,true));
    assert(!DYYYTraceEpochTake(&s,2,1,true));
    s.completion_seen=true;
    assert(DYYYTraceEpochBegin(&s,3)==2);
    assert(s.geometry==0 && s.control==0 && !s.completion_seen);
    DYYYTraceEpochEnd(&s,1);assert(s.active);
    DYYYTraceEpochEnd(&s,2);assert(!s.active);
    assert(!DYYYTraceEpochTake(&s,4,1,false));
    for(unsigned i=3;i<=DYYY_TRACE_EPOCH_MAX;i++) assert(DYYYTraceEpochBegin(&s,i+3)==i);
    assert(!DYYYTraceEpochBegin(&s,99));
    s.geometry=49;assert(!DYYYTraceEpochTake(&s,12,1,false));
    s.control=9;assert(!DYYYTraceEpochTake(&s,12,1,true));
    assert(!DYYYTraceEpochTake(NULL,1,1,true));
    puts("PASS actual rotation quota, expiry, reset, stale completion, process cap, invalid/overflow guards");
}
