#import "LocalSystemKeyboardUnifierJournal.h"
#import <os/log.h>
#include <stdatomic.h>

// Frequent events are milestones, not a stream of key or character activity.
static _Atomic(uint64_t) seen;
static NSMutableArray *pending;
static _Atomic(int) health,storage;
static uint64_t accepted; // journal queue only
int LKUHealth(void){return atomic_load(&health);}
int LKUStorage(void){return atomic_load(&storage);}
static void LKUFlush(unsigned retry){
 if(LKUJournal(pending,NO)){atomic_store(&storage,1);pending=nil;return;}
 atomic_store(&storage,-1);
 if(retry<3){
  unsigned delay=retry==0?250:retry==1?750:1800;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,delay*NSEC_PER_MSEC),LKUJournalQueue(),^{LKUFlush(retry+1);});
  return;
 }
 static dispatch_once_t once;
 dispatch_once(&once,^{os_log_error(OS_LOG_DEFAULT,"LKU 0.1.9: diagnostic storage unavailable");});
 pending=nil;
}
static void LKUEmit(LKUDiagEvent event,uint64_t revision){
 if((unsigned)event>LKUFileAbsent||event==LKUConfigSaved)return;
 if(event==LKUEnabled||event==LKUDisabled||event==LKUFileAbsent||event==LKUPathError||event==LKUReadError||event==LKUSchemaError)
  atomic_store(&health,(int)event);
 // Fixed milestones only. No app data, keyboard events or file paths.
 static _Atomic(uint64_t) milestones;
 if(event==LKULoad || event==LKUPathError || event==LKUReadError || event==LKUSchemaError || event==LKUSnapshotReady){
  uint64_t marker=UINT64_C(1)<<event;
  if(!(atomic_fetch_or(&milestones,marker)&marker)){
   switch(event){
    case LKULoad: os_log(OS_LOG_DEFAULT,"LKU 0.1.9: host accepted");break;
    case LKUPathError: os_log_error(OS_LOG_DEFAULT,"LKU 0.1.9: config path unavailable");break;
    case LKUReadError: os_log_error(OS_LOG_DEFAULT,"LKU 0.1.9: config unavailable");break;
    case LKUSchemaError: os_log_error(OS_LOG_DEFAULT,"LKU 0.1.9: config invalid");break;
    case LKUSnapshotReady: os_log(OS_LOG_DEFAULT,"LKU 0.1.9: runtime config ready");break;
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
  if(event==LKUSnapshotReady)accepted=revision;
  if(event==LKULoad||event==LKUForeground||event==LKUNotice||event==LKUFileAbsent||event==LKUPathError||event==LKUReadError||event==LKUSchemaError)accepted=0;
  if(pending.count>=96)[pending removeObjectAtIndex:0];
  [pending addObject:@[@(event),@(accepted)]];
 });
}
void LKUReport(LKUDiagEvent event){if(event!=LKUSnapshotReady)LKUEmit(event,0);}
void LKUAcknowledge(uint64_t revision){if(revision)LKUEmit(LKUSnapshotReady,revision);}
