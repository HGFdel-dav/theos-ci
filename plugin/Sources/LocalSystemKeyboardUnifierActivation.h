#pragma once
#include <stdbool.h>
/* Only lifecycle notifications drive retries. No timer or input activity. */
enum { LKUMaxProbes=8 };
typedef struct { unsigned probes; bool probing; } LKUProbeBudget;
static inline bool LKUProbeBegin(LKUProbeBudget *b,bool enabled){
 if(!enabled||b->probing||b->probes>=LKUMaxProbes)return false;
 ++b->probes;b->probing=true;return true;
}
static inline bool LKUProbeFinish(LKUProbeBudget *b,bool incomplete){
 b->probing=false;
 return incomplete && b->probes==LKUMaxProbes;
}
/* A missing interface can appear later. A request already sent to a backend
   without a status return must never be replayed, even on partial failure. */
typedef struct { unsigned sent,ready; } LKURegistration;
static inline bool LKUReserve(LKURegistration *r,unsigned bit,bool compatible){
 if(!compatible||!bit||(bit&(bit-1))||(r->sent&bit))return false;
 r->sent|=bit;return true;
}
static inline void LKUConfirm(LKURegistration *r,unsigned bit,bool original){
 if(original&&(bit&r->sent)==bit)r->ready|=bit;
}
enum { LKUBaseLayout=1,LKUTraits=2,LKURenderer=4,LKUTouches=8,LKUEvents=16,LKUHoldAction=32 };
typedef struct {bool draw,gestures,swipe,feedback,hold;} LKURoutes;
static inline LKURoutes LKURoutePlan(unsigned ready){
 const unsigned drawing=LKUBaseLayout|LKUTraits|LKURenderer;
 bool draw=(ready&drawing)==drawing;
 bool touch=draw&&(ready&LKUTouches)!=0;
 bool submit=touch&&(ready&LKUEvents)!=0;
 LKURoutes routes={draw,touch,submit,submit,touch&&(ready&LKUHoldAction)!=0};
 return routes;
}
