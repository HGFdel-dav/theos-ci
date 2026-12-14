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
 dispatch_once(&once,^{os_log_error(OS_LOG_DEFAULT,"LKU 0.1.8: diagnostic storage unavailable");});
 pending=nil;
}
void LKUReport(LKUDiagEvent event){
 if((unsigned)event>LKUSnapshotReady||event==LKUConfigSaved)return;
 // Fixed milestones only. No app data, keyboard events or file paths.
 static _Atomic(uint64_t) milestones;
 if(event==LKULoad || event==LKUPathError || event==LKUReadError || event==LKUSchemaError || event==LKUSnapshotReady){
  uint64_t marker=UINT64_C(1)<<event;
  if(!(atomic_fetch_or(&milestones,marker)&marker)){
   switch(event){
    case LKULoad: os_log(OS_LOG_DEFAULT,"LKU 0.1.8: host accepted");break;
    case LKUPathError: os_log_error(OS_LOG_DEFAULT,"LKU 0.1.8: config path unavailable");break;
    case LKUReadError: os_log_error(OS_LOG_DEFAULT,"LKU 0.1.8: config unavailable");break;
    case LKUSchemaError: os_log_error(OS_LOG_DEFAULT,"LKU 0.1.8: config invalid");break;
    case LKUSnapshotReady: os_log(OS_LOG_DEFAULT,"LKU 0.1.8: runtime config ready");break;
    default:break;
   }
  }
 }
 if(event==LKUForeground||event==LKUNotice)atomic_store(&seen,0);
 if(event>=LKULayoutMissing&&event<LKUConfigSaved){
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
