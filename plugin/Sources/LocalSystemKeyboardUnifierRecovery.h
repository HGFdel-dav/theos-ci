#pragma once
#include <stdbool.h>
#include <stdint.h>
typedef enum { LKUNoPath, LKUNoRead, LKUBadData, LKUOff, LKUOn } LKUReadState;
static inline LKUReadState LKUClassify(bool safe,bool readable,bool valid,bool enabled){
    if(!safe)return LKUNoPath;
    if(!readable)return LKUNoRead;
    if(!valid)return LKUBadData;
    return enabled?LKUOn:LKUOff;
}
// A newer reload owns the snapshot. A superseded timer must never publish it.
static inline unsigned LKUDelayMS(LKUReadState result,unsigned step){
    if(result!=LKUNoPath && result!=LKUNoRead)return 0;
    return step==0?300:step==1?1000:step==2?2500:0;
}
static inline bool LKUCurrentReload(uint64_t current,uint64_t requested){
    return requested!=0 && current==requested;
}
static inline bool LKUCanResolve(double now,double next){return now>=next;}
