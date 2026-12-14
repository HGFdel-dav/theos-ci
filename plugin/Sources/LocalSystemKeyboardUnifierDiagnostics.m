#import "LocalSystemKeyboardUnifierJournal.h"
#import <os/log.h>
#include <stdatomic.h>

// Frequent events are milestones, not a stream of key or character activity.
static _Atomic(uint64_t) seen;
static NSMutableArray<NSNumber *> *pending;
static void LKUFlush(unsigned retry){
 if(LKUJournal(pending,NO)){pending=nil;return;}
 if(!retry){
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,200*NSEC_PER_MSEC),LKUJournalQueue(),^{LKUFlush(1);});
  return;
 }
 static dispatch_once_t once;
 dispatch_once(&once,^{os_log_error(OS_LOG_DEFAULT,"LKU 0.1.6: diagnostic storage unavailable");});
 pending=nil;
}
void LKUReport(LKUDiagEvent event){
 if((unsigned)event>=LKUConfigSaved)return;
 if(event==LKULoad)os_log_info(OS_LOG_DEFAULT,"LKU 0.1.6: Notes startup");
 if(event==LKUForeground||event==LKUNotice)atomic_store(&seen,0);
 if(event>=LKULayoutMissing){
  uint64_t bit=UINT64_C(1)<<event;
  if(atomic_fetch_or(&seen,bit)&bit)return;
 }
 dispatch_async(LKUJournalQueue(),^{
  if(!pending){
   pending=[NSMutableArray array];
   dispatch_after(dispatch_time(DISPATCH_TIME_NOW,80*NSEC_PER_MSEC),LKUJournalQueue(),^{LKUFlush(0);});
  }
  if(pending.count<96)[pending addObject:@(event)];
 });
}
