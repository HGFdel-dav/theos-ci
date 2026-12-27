#import <UIKit/UIKit.h>
#import <notify.h>
#import <mach/mach_host.h>
#import <mach/host_info.h>
#import <mach/mach_time.h>
#import <stdatomic.h>
#import <stdint.h>
#import <limits.h>
#import <objc/runtime.h>
#import <unistd.h>
#import <substrate.h>
#import "KeyboardPrewarmPreferences.h"
#import "KeyboardPrewarmTraceProtocol.h"

static atomic_bool kpw_two_traceEnabled;
static dispatch_queue_t kpw_two_traceQueue;
static int kpw_two_traceControlToken=NOTIFY_TOKEN_INVALID;
static int kpw_two_traceAckToken=NOTIFY_TOKEN_INVALID;
static int kpw_two_traceSlotTokens[KPW_TRACE_SLOT_COUNT];
static BOOL kpw_two_traceHooked;
static BOOL kpw_two_traceHookAttempted;
static uint16_t kpw_two_traceNextEpisode;
static uint8_t kpw_two_traceSession;
static uint16_t kpw_two_tracePID;
static uint16_t kpw_two_traceHookCount;
static IMP kpw_two_traceViewWillOriginal;
static IMP kpw_two_traceViewDidOriginal;
static IMP kpw_two_traceViewWillHideOriginal;
static IMP kpw_two_traceViewDidHideOriginal;
static uint32_t kpw_two_traceConstructorTicks;
@class KeyboardPrewarmTraceEpisode;
static KeyboardPrewarmTraceEpisode *kpw_two_traceCurrent;

@interface KeyboardPrewarmTraceEpisode : NSObject
@property(nonatomic) uint16_t episode;
@property(nonatomic) uint8_t session;
@property(nonatomic,weak) UIViewController *controller;
@property(nonatomic) uint32_t willUptimeTicks;
@property(atomic) BOOL closed;
@property(nonatomic) BOOL baseValid;
@property(nonatomic) uint64_t baseSampleTick;
@property(nonatomic) uint32_t user,system,idle,nice;
@end
@implementation KeyboardPrewarmTraceEpisode
@end


static uint32_t kpw_two_traceNowTicks(void) {
    static mach_timebase_info_data_t scale;
    static dispatch_once_t once;
    dispatch_once(&once,^{ (void)mach_timebase_info(&scale); });
    uint64_t t=mach_continuous_time();
    if (!scale.denom) return (uint32_t)(t/100000000u);
    return (uint32_t)(((__uint128_t)t*scale.numer/scale.denom)/100000000u);
}
static BOOL kpw_two_traceAck(uint32_t code) {
    if (kpw_two_traceAckToken==NOTIFY_TOKEN_INVALID && notify_register_check(KPW_TRACE_ACK,&kpw_two_traceAckToken)!=NOTIFY_STATUS_OK) return NO;
    uint64_t value=kpw_two_trace_ack_pack(kpw_two_tracePID,kpw_two_traceSession,kpw_two_traceHookCount,code),readback=0;
    if (notify_set_state(kpw_two_traceAckToken,value)!=NOTIFY_STATUS_OK ||
        notify_get_state(kpw_two_traceAckToken,&readback)!=NOTIFY_STATUS_OK || readback!=value) return NO;
    return notify_post(KPW_TRACE_ACK)==NOTIFY_STATUS_OK;
}
static uint32_t kpw_two_traceNowTicks(void);
static void kpw_two_traceWrite(uint16_t episode,uint8_t session,uint8_t phase,uint32_t uptimeTicks,uint8_t status,uint8_t cpu);
static BOOL kpw_two_traceInstallHooks(void);
static void kpw_two_traceInvoke(id self,SEL cmd,BOOL animated,uint8_t phase,IMP original);
static void kpw_two_traceWillReplacement(id self,SEL cmd,BOOL animated);
static void kpw_two_traceDidReplacement(id self,SEL cmd,BOOL animated);
static void kpw_two_traceWillHideReplacement(id self,SEL cmd,BOOL animated);
static void kpw_two_traceDidHideReplacement(id self,SEL cmd,BOOL animated);
static BOOL kpw_two_traceSetEnabled(uint64_t state) {
    BOOL enabled=state==KPW_TRACE_ENABLED_MAGIC;
    if (!enabled) {
        atomic_store(&kpw_two_traceEnabled,false);
        kpw_two_traceCurrent=nil;
        return kpw_two_traceAck(KPW_TRACE_ACK_OFF);
    }
    if (!kpw_two_traceHookAttempted) {
        kpw_two_traceHookAttempted=YES;
        kpw_two_traceHooked=kpw_two_traceInstallHooks();
    }
    if (!kpw_two_traceHooked) {atomic_store(&kpw_two_traceEnabled,false);(void)kpw_two_traceAck(KPW_TRACE_ACK_ERROR);return NO;}
    if (!kpw_two_traceAck(KPW_TRACE_ACK_ON)) { atomic_store(&kpw_two_traceEnabled,false); return NO; }
    atomic_store(&kpw_two_traceEnabled,true);
    kpw_two_traceWrite(0,kpw_two_traceSession,KPWTraceExtensionLoad,kpw_two_traceConstructorTicks,KPWTraceNoCPU,KPW_TRACE_CPU_UNKNOWN);
    return YES;
}
static void kpw_two_traceRefresh(int token) {
    uint64_t state=0;
    if (notify_get_state(token,&state)!=NOTIFY_STATUS_OK) {atomic_store(&kpw_two_traceEnabled,false);(void)kpw_two_traceAck(KPW_TRACE_ACK_ERROR);return;}
    if (!kpw_two_traceSetEnabled(state)) {atomic_store(&kpw_two_traceEnabled,false);(void)kpw_two_traceAck(KPW_TRACE_ACK_ERROR);}
}
static NSString *kpw_two_traceName(uint32_t slot) {
    return [NSString stringWithFormat:@"%s%02u",KPW_TRACE_EVENT_PREFIX,slot];
}
static void kpw_two_traceWrite(uint16_t episode,uint8_t session,uint8_t phase,uint32_t uptimeTicks,uint8_t status,uint8_t cpu) {
    if (!atomic_load(&kpw_two_traceEnabled)) return;
    uint32_t slot=kpw_two_trace_slot((uint8_t)episode,phase);
    if (kpw_two_traceSlotTokens[slot]==NOTIFY_TOKEN_INVALID) {
        NSString *name=kpw_two_traceName(slot);
        if (notify_register_check(name.UTF8String,&kpw_two_traceSlotTokens[slot])!=NOTIFY_STATUS_OK) return;
    }
    uint64_t value=kpw_two_trace_pack(phase,status,session,(uint8_t)episode,uptimeTicks,cpu);
    (void)notify_set_state(kpw_two_traceSlotTokens[slot],value);
}
typedef struct { uint32_t user,system,idle,nice; } KPWTraceCPUSnapshot;
static BOOL kpw_two_traceCPU(KPWTraceCPUSnapshot *out,uint64_t *sampleTick) {
    if (!out) return NO;
    host_cpu_load_info_data_t info={0};
    mach_msg_type_number_t count=HOST_CPU_LOAD_INFO_COUNT;
    kern_return_t kr=host_statistics(mach_host_self(),HOST_CPU_LOAD_INFO,(host_info_t)&info,&count);
    uint64_t now=mach_continuous_time();
    if (sampleTick) *sampleTick=now;
    if (kr!=KERN_SUCCESS || count<HOST_CPU_LOAD_INFO_COUNT) return NO;
    out->user=info.cpu_ticks[CPU_STATE_USER];out->system=info.cpu_ticks[CPU_STATE_SYSTEM];
    out->idle=info.cpu_ticks[CPU_STATE_IDLE];out->nice=info.cpu_ticks[CPU_STATE_NICE];
    return YES;
}
static uint8_t kpw_two_traceCPUPercent(KeyboardPrewarmTraceEpisode *e,uint8_t *status) {
    if (status) *status=KPWTraceCPUIndeterminate;
    if (!e || !e.baseValid) { if(status)*status=KPWTraceCPUUnavailable; return KPW_TRACE_CPU_UNKNOWN; }
    KPWTraceCPUSnapshot now={0};uint64_t sampled=0;
    if (!kpw_two_traceCPU(&now,&sampled)) { if(status)*status=KPWTraceCPUUnavailable; return KPW_TRACE_CPU_UNKNOWN; }
    mach_timebase_info_data_t tb={0};(void)mach_timebase_info(&tb);
    if (!tb.denom) return KPW_TRACE_CPU_UNKNOWN;
    uint64_t spanMs=(uint64_t)(((__uint128_t)(sampled-e.baseSampleTick)*tb.numer/tb.denom)/1000000u);
    if (spanMs<1100 || spanMs>120000) return KPW_TRACE_CPU_UNKNOWN;
    uint64_t user=(uint32_t)(now.user-e.user),system=(uint32_t)(now.system-e.system);
    uint64_t idle=(uint32_t)(now.idle-e.idle),nice=(uint32_t)(now.nice-e.nice);
    if (!kpw_two_trace_cpu_window_ok(e.willUptimeTicks,kpw_two_traceNowTicks()) ||
        (user==0 && system==0 && idle==0 && nice==0)) return KPW_TRACE_CPU_UNKNOWN;
    uint64_t total=(uint64_t)user+system+idle+nice,busy=user+system+nice;
    if (!kpw_two_trace_cpu_valid(busy,total)) return KPW_TRACE_CPU_UNKNOWN;
    if (status) *status=KPWTraceCPUApproximate;
    return kpw_two_trace_cpu_percent(busy,total);
}
static void kpw_two_traceWill(UIViewController *controller,BOOL animated,uint32_t callbackTicks) {
    (void)animated;
    if (!atomic_load(&kpw_two_traceEnabled)) return;
    KeyboardPrewarmTraceEpisode *previous=kpw_two_traceCurrent;
    if (previous) previous.closed=YES;
    KeyboardPrewarmTraceEpisode *e=[KeyboardPrewarmTraceEpisode new];
    e.controller=controller;e.session=kpw_two_traceSession;
    e.episode=(uint16_t)((++kpw_two_traceNextEpisode)&0x1fu);if(!e.episode)e.episode=(uint16_t)((++kpw_two_traceNextEpisode)&0x1fu);
    e.willUptimeTicks=callbackTicks;kpw_two_traceCurrent=e;
    dispatch_async(kpw_two_traceQueue,^{
        if (!atomic_load(&kpw_two_traceEnabled)) return;
        if (!e.closed) {
            uint64_t sample=0;KPWTraceCPUSnapshot cpu={0};e.baseValid=kpw_two_traceCPU(&cpu,&sample);
            if (e.baseValid) {e.user=cpu.user;e.system=cpu.system;e.idle=cpu.idle;e.nice=cpu.nice;e.baseSampleTick=sample;}
        }
        kpw_two_traceWrite(e.episode,e.session,KPWTraceWillAppear,e.willUptimeTicks,KPWTraceNoCPU,KPW_TRACE_CPU_UNKNOWN);
    });
}
static void kpw_two_traceDid(UIViewController *controller,BOOL animated,uint32_t callbackTicks) {
    (void)animated;
    KeyboardPrewarmTraceEpisode *e=kpw_two_traceCurrent;
    if (!e || e.controller!=controller || !atomic_load(&kpw_two_traceEnabled)) return;
    dispatch_async(kpw_two_traceQueue,^{
        if (!atomic_load(&kpw_two_traceEnabled)) return;
        kpw_two_traceWrite(e.episode,e.session,KPWTraceDidAppear,callbackTicks,KPWTraceNoCPU,KPW_TRACE_CPU_UNKNOWN);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,1250*NSEC_PER_MSEC),kpw_two_traceQueue,^{
            if (!atomic_load(&kpw_two_traceEnabled) || e.closed) return;
            uint8_t status=KPWTraceCPUIndeterminate;
            uint8_t cpu=kpw_two_traceCPUPercent(e,&status);
            kpw_two_traceWrite(e.episode,e.session,KPWTraceCPU,kpw_two_traceNowTicks(),status,cpu);
        });
    });
}
static void kpw_two_traceDisappeared(uint8_t phase,UIViewController *controller,BOOL animated,uint32_t callbackTicks) {
    (void)animated;
    KeyboardPrewarmTraceEpisode *e=kpw_two_traceCurrent;
    if (!e || e.controller!=controller || !atomic_load(&kpw_two_traceEnabled)) return;
    e.closed=YES;
    dispatch_async(kpw_two_traceQueue,^{if(atomic_load(&kpw_two_traceEnabled))kpw_two_traceWrite(e.episode,e.session,phase,callbackTicks,KPWTraceNoCPU,KPW_TRACE_CPU_UNKNOWN);});
}

static BOOL kpw_two_traceSignature(Method method) {
    if(!method || method_getNumberOfArguments(method)!=3)return NO;
    char ret[32]={0},arg0[32]={0},arg1[32]={0},arg2[32]={0};
    method_getReturnType(method,ret,sizeof(ret));method_getArgumentType(method,0,arg0,sizeof(arg0));
    method_getArgumentType(method,1,arg1,sizeof(arg1));method_getArgumentType(method,2,arg2,sizeof(arg2));
    return ret[0]=='v' && arg0[0]=='@' && arg1[0]==':' && (arg2[0]=='B'||arg2[0]=='c');
}
static void kpw_two_traceInvoke(id self,SEL cmd,BOOL animated,uint8_t phase,IMP original) {
    if(!original)return;
    if(atomic_load(&kpw_two_traceEnabled) && [self isKindOfClass:objc_getClass("UIInputViewController")]) {
        uint32_t stamp=kpw_two_traceNowTicks();
        if(phase==0)kpw_two_traceWill((UIViewController *)self,animated,stamp);
        else if(phase==1)kpw_two_traceDid((UIViewController *)self,animated,stamp);
        else kpw_two_traceDisappeared(phase,(UIViewController *)self,animated,stamp);
    }
    ((void(*)(id,SEL,BOOL))original)(self,cmd,animated);
}
static void kpw_two_traceWillReplacement(id self,SEL cmd,BOOL animated){kpw_two_traceInvoke(self,cmd,animated,0,kpw_two_traceViewWillOriginal);}
static void kpw_two_traceDidReplacement(id self,SEL cmd,BOOL animated){kpw_two_traceInvoke(self,cmd,animated,1,kpw_two_traceViewDidOriginal);}
static void kpw_two_traceWillHideReplacement(id self,SEL cmd,BOOL animated){kpw_two_traceInvoke(self,cmd,animated,2,kpw_two_traceViewWillHideOriginal);}
static void kpw_two_traceDidHideReplacement(id self,SEL cmd,BOOL animated){kpw_two_traceInvoke(self,cmd,animated,3,kpw_two_traceViewDidHideOriginal);}
static BOOL kpw_two_traceInstallHooks(void) {
    Class view=objc_getClass("UIInputViewController");if(!view)return NO;
    SEL sels[4]={@selector(viewWillAppear:),@selector(viewDidAppear:),@selector(viewWillDisappear:),@selector(viewDidDisappear:)};
    IMP replacements[4]={(IMP)kpw_two_traceWillReplacement,(IMP)kpw_two_traceDidReplacement,
        (IMP)kpw_two_traceWillHideReplacement,(IMP)kpw_two_traceDidHideReplacement};
    IMP originals[4]={0};
    for(unsigned i=0;i<4;i++) {
        Method method=class_getInstanceMethod(view,sels[i]);if(!kpw_two_traceSignature(method))return NO;
        originals[i]=method_getImplementation(method);if(!originals[i])return NO;
    }
    IMP *slots[4]={&kpw_two_traceViewWillOriginal,&kpw_two_traceViewDidOriginal,&kpw_two_traceViewWillHideOriginal,&kpw_two_traceViewDidHideOriginal};
    for(unsigned i=0;i<4;i++) {
        IMP old=NULL;MSHookMessageEx(view,sels[i],replacements[i],&old);
        *slots[i]=old?old:originals[i];
        if(!old)return NO;
    }
    kpw_two_traceHookCount=4;
    return YES;
}

__attribute__((constructor)) static void kpw_two_trace_ctor(void) {
    @autoreleasepool {
        kpw_two_traceConstructorTicks=kpw_two_traceNowTicks();
        NSString *bundle=NSBundle.mainBundle.bundleIdentifier;
        NSString *process=NSProcessInfo.processInfo.processName;
        if (![bundle isEqual:@"com.tencent.wetype.keyboard"] ||
            !([process isEqual:@"wxkb_plugin"] || [process isEqual:@"com.tencent.wetype.keyboard"])) return;
        kpw_two_traceQueue=dispatch_queue_create("com.stobhk.keyboardprewarm.keyboardtrace",dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_UTILITY,0));
        kpw_two_tracePID=(uint16_t)getpid();kpw_two_traceSession=(uint8_t)(arc4random_uniform(255u)+1u);kpw_two_traceNextEpisode=(uint16_t)arc4random_uniform(31u);
        for(uint32_t i=0;i<KPW_TRACE_SLOT_COUNT;i++)kpw_two_traceSlotTokens[i]=NOTIFY_TOKEN_INVALID;
        dispatch_async(dispatch_get_main_queue(),^{
            if(notify_register_dispatch(KPW_TRACE_CONTROL,&kpw_two_traceControlToken,dispatch_get_main_queue(),^(int token){kpw_two_traceRefresh(token);})!=NOTIFY_STATUS_OK)return;
            kpw_two_traceRefresh(kpw_two_traceControlToken);
        });
    }
}
