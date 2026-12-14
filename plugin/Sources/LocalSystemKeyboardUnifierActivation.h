#pragma once
#include <stdbool.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
static inline BOOL LKUSupportedMode(id name){
 if(![name isKindOfClass:NSString.class]||[name length]>32)return NO;
 NSString *canonical=[[(NSString *)name stringByReplacingOccurrencesOfString:@"_" withString:@"-"] lowercaseString];
 return [canonical isEqualToString:@"en-us"]||[canonical isEqualToString:@"zh-hans-pinyin"];
}
#endif
/* Only lifecycle notifications drive retries. No timer or input activity. */
enum { LKUMaxProbes=8 };
typedef struct { unsigned probes; bool probing,complete; } LKUProbeBudget;
static inline bool LKUProbeBegin(LKUProbeBudget *b,bool enabled){
 if(!enabled||b->complete||b->probing||b->probes>=LKUMaxProbes)return false;
 ++b->probes;b->probing=true;return true;
}
static inline bool LKUProbeFinish(LKUProbeBudget *b,bool incomplete){
 b->probing=false;b->complete=!incomplete;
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
 bool touch=(ready&LKUTouches)!=0;
 bool submit=touch&&(ready&LKUEvents)!=0;
 LKURoutes routes={draw,touch,submit,submit,touch&&(ready&LKUHoldAction)!=0};
 return routes;
}

/* Native key identity is authoritative. No drawing prerequisite for a tap.
   A passive session never acquires a gesture later in the same touch. */
typedef enum { LKUSkip, LKUPassive, LKUInteractive } LKUSessionKind;
static inline LKUSessionKind LKUPickSession(bool enabled,bool nativeKey,bool feedback,bool actions,bool verifiedLayout){
 if(!enabled||!nativeKey)return LKUSkip;
 if(actions&&verifiedLayout)return LKUInteractive;
 if(feedback)return LKUPassive;
 return LKUSkip;
}
