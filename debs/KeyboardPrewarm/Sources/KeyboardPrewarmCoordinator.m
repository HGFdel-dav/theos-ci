#import <stdatomic.h>
#import <unistd.h>
#import "KeyboardPrewarmRuntime.h"
#import "KeyboardPrewarmPrivate.h"

// All coordinator state lives on main. Worker jobs carry immutable snapshots, plus
// a generation counter for cancellation at every file read and before publication.
static dispatch_queue_t worker;
static dispatch_source_t processExit,memory;
static NSDictionary *settings;
static NSString *executable,*visibleNote,*dailyNote;
static NSString *exitNote;
static double started,pauseUntil,throttle,quietAfter,probeAfter;
static BOOL bootDone,showing,typing,pressure,queued;
static int reads,attempts,failures;
static unsigned revision,job,watch;
static atomic_uint stopToken;
static double kpw_two_time(void) { return NSProcessInfo.processInfo.systemUptime; }
static void kpw_two_delay(double t,dispatch_block_t block) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(t*NSEC_PER_SEC)),dispatch_get_main_queue(),block);
}
static BOOL kpw_two_active(void) {
    return [settings[@"Enabled"] boolValue] && [settings[@"KeyboardBundleID"] length]>0;
}
static BOOL kpw_two_stressed(void) {
    return pressure || kpw_two_time()<pauseUntil || NSProcessInfo.processInfo.thermalState>=NSProcessInfoThermalStateSerious;
}
static void kpw_two_publish(void) {
    NSMutableDictionary *s=[@{@"Version":KPW_VERSION,@"Revision":settings[@"Revision"] ?: @"",@"Target":settings[@"KeyboardBundleID"] ?: @"",
        @"Enabled":settings[@"Enabled"] ?: @NO,@"Silent":settings[@"Silent"] ?: @NO,
        @"Diagnostics":settings[@"Diagnostics"] ?: @NO,@"KeyboardTrace":settings[@"KeyboardTrace"] ?: @NO,
        @"Session":@(getpid()),@"Attempts":@(attempts),@"Reads":@(reads),
        @"Daily":dailyNote ?: @"未尝试",@"Visible":visibleNote ?: @"未尝试"} mutableCopy];
    if (exitNote) s[@"Exit"]=exitNote;
    dispatch_async(worker,^{
        @autoreleasepool {
            NSDateFormatter *f=[NSDateFormatter new]; f.dateFormat=@"MM-dd HH:mm:ss";
            s[@"Time"]=[f stringFromDate:NSDate.date];s[@"IOFailed"]=@(kpw_two_ioFailed());
            BOOL written=kpw_two_report(s);
            if (!written) kpw_two_log(@"status",@"receiptWriteFailed=1");
        }
    });
}
static void kpw_two_interrupt(void) {
    if (queued) kpw_two_log(@"cancel",@"dailyJob=%u stateChanged=1",job);
    atomic_fetch_add(&stopToken,1); queued=NO;job++;
}
static void kpw_two_detach(void) {
    watch++;
    if (processExit) {dispatch_source_cancel(processExit);processExit=nil;}
}
static void kpw_two_schedule(void);
static void kpw_two_watch(pid_t pid) {
    kpw_two_detach();
    if (pid<=0 || !kpw_two_active() || ![settings[@"Silent"] boolValue]) return;
    processExit=dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC,(uintptr_t)pid,DISPATCH_PROC_EXIT,dispatch_get_main_queue());
    if (!processExit) {kpw_two_log(@"watch",@"unavailable pid=%d",pid);return;}
    double since=kpw_two_time();
    kpw_two_log(@"watch",@"requested pid=%d",pid);
    unsigned key=watch;
    dispatch_source_set_event_handler(processExit,^{
        if (key!=watch || !(dispatch_source_get_data(processExit)&DISPATCH_PROC_EXIT)) return;
        exitNote=[NSString stringWithFormat:@"观察到键盘进程 %d 退出，距开始观察 %.1f 秒。原因需结合系统报告。",pid,kpw_two_time()-since];
        kpw_two_log(@"exit",@"%@",exitNote);kpw_two_publish();
        kpw_two_detach(); probeAfter=0;kpw_two_schedule();
    });
    dispatch_resume(processExit);
}
static BOOL kpw_two_ok(void) {
    if (!kpw_two_active() || ![settings[@"Silent"] boolValue] || !bootDone || showing || typing || kpw_two_stressed()) return NO;
    if (NSProcessInfo.processInfo.lowPowerModeEnabled || kpw_two_time()<MAX(throttle,quietAfter)) return NO;
    return kpw_two_desktop();
}
static void kpw_two_finishDaily(unsigned stamp,NSInteger n,double began) {
    if (stamp!=job) return;
    queued=NO;
    if (n==0) {kpw_two_log(@"daily",@"cancelled or timed out");return;}
    kpw_two_log(@"daily",@"job=%u bytes=%ld elapsedMs=%.0f",stamp,(long)n,(kpw_two_time()-began)*1000);
    failures=n<0 ? MIN(failures+1,3):0;
    throttle=kpw_two_time()+kpw_two_wait(failures);
    if (n>0) {
        reads++;
        dailyNote=[NSString stringWithFormat:@"已预读 %ld KB，%.0f 毫秒（不代表键盘已启动）",(long)n/1024,(kpw_two_time()-began)*1000];
    } else dailyNote=failures>=3 ? @"连续未完成，暂停 1 小时" : @"未确认进程或文件，稍后再试";
    kpw_two_log(@"daily",@"%@ failureCount=%d cooldown=%d",dailyNote,failures,kpw_two_wait(failures));
    kpw_two_publish();
}
static void kpw_two_skip(void) {
    static double nextSkip;
    if (kpw_two_time()<nextSkip) return;
    nextSkip=kpw_two_time()+30;
    NSString *reason=typing ? @"输入中" : kpw_two_stressed()?@"内存或温度保护" : NSProcessInfo.processInfo.lowPowerModeEnabled?@"低电量模式" : kpw_two_time()<MAX(probeAfter,throttle)?@"冷却中或桌面未就绪" : @"未解锁或不在桌面";
    kpw_two_log(@"skip",@"%@",reason);
}
static void kpw_two_schedule(void) {
    if (queued || !bootDone || !kpw_two_active() || ![settings[@"Silent"] boolValue] || showing) return;
    if (typing || kpw_two_stressed() || kpw_two_time()<MAX(throttle,probeAfter)) {kpw_two_skip();return;}
    unsigned stamp=++job;queued=YES;
    unsigned token=atomic_load(&stopToken);
    kpw_two_delay(3,^{
        if (stamp!=job) return;
        if (!kpw_two_ok()) {queued=NO;kpw_two_skip();return;}
        double began=kpw_two_time();probeAfter=began+30;
        NSString *bid=settings[@"KeyboardBundleID"];
        NSString *previous=executable;
        dispatch_async(worker,^{
            if (atomic_load(&stopToken)!=token) return;
            NSString *path=previous;
            if (!path.length || ![NSFileManager.defaultManager fileExistsAtPath:path]) path=kpw_two_list(bid).firstObject[@"Path"];
            pid_t pid=kpw_two_pid(path);
            dispatch_async(dispatch_get_main_queue(),^{
                if (stamp!=job) return;
                executable=path;
                kpw_two_log(@"probe",@"job=%u executableFound=%d pid=%d",stamp,path.length>0,pid);
                if (!kpw_two_ok()) {queued=NO;kpw_two_skip();return;}
                if (pid>0) {
                    queued=NO; kpw_two_watch(pid);
                    if (![dailyNote isEqual:@"键盘在运行，已跳过"]) {dailyNote=@"键盘在运行，已跳过";kpw_two_publish();}
                    return;
                }
                if (pid<0) {kpw_two_finishDaily(stamp,-1,began);return;}
                if (!kpw_two_allowRead(kpw_two_active(),[settings[@"Silent"] boolValue],bootDone,kpw_two_desktop(),typing,kpw_two_stressed(),pid,kpw_two_time(),throttle)) {queued=NO;return;}
                dispatch_async(worker,^{
                    BOOL (^stop)(void)=^BOOL{ return atomic_load(&stopToken)!=token || kpw_two_time()-began>3.0; };
                    NSInteger n=stop() ? 0 : kpw_two_readAhead(path,stop);
                    dispatch_async(dispatch_get_main_queue(),^{kpw_two_finishDaily(stamp,n,began);});
                });
            });
        });
    });
}

// Only startup holds the ticket for the visible keyboard. No daily event can
// create a new one, even after a change, failure, pressure recovery or unlock.
static void kpw_two_boot(unsigned key,int retry) {
    if (key!=revision || bootDone || showing) return;
    double age=kpw_two_time()-started;
    NSString *reason=!kpw_two_active() ? @"未启用或未选择" : typing ? @"正在输入，已让位" :
        kpw_two_stressed() ? @"内存或温度保护" : kpw_two_desktopBlocker();
    if (!kpw_two_mayShow(1,age,attempts,reason==nil,typing || kpw_two_stressed())) {
        if (kpw_two_active() && !typing && !kpw_two_stressed() && retry<10 && age<14) {
            kpw_two_delay(1,^{kpw_two_boot(key,retry+1);}); return;
        }
        bootDone=YES;visibleNote=reason ?: @"已过启动时限";
        kpw_two_log(@"skip",@"startup retry=%d note=%@",retry,visibleNote);kpw_two_publish();return;
    }
    showing=YES;
    kpw_two_launch(settings[@"KeyboardBundleID"],executable,^NSString *(void){
        if (key!=revision || !showing) return @"预热已取消";
        if (typing) return @"正在输入，已让位";
        if (kpw_two_stressed()) return @"内存或温度保护";
        if (kpw_two_time()-started>23) return @"已过启动时限";
        return kpw_two_desktopBlocker();
    },^(NSString *result,int n,pid_t pid){
        showing=NO;bootDone=YES;
        if (key!=revision) return;
        attempts=n;visibleNote=result;kpw_two_watch(pid);kpw_two_publish();
    });
}
static void kpw_two_reload(BOOL first) {
    unsigned key=++revision;
    kpw_two_interrupt();kpw_two_detach();
    if (!first) {bootDone=YES;kpw_two_cancelVisible(@"设置已变更，停止预热");}
    static NSString *lastTarget;
    settings=nil;
    dispatch_async(worker,^{
        NSDictionary *fresh=kpw_two_config();NSString *target=fresh[@"KeyboardBundleID"];
        NSString *path=first && [fresh[@"Enabled"] boolValue] && target.length ? kpw_two_list(target).firstObject[@"Path"] : nil;
        dispatch_async(dispatch_get_main_queue(),^{
            if (revision!=key) return;
            if (![target isEqual:lastTarget]) {
                lastTarget=[target copy];
                exitNote=nil;dailyNote=nil;visibleNote=nil;attempts=reads=failures=0;throttle=probeAfter=0;
            }
            settings=fresh;executable=path;kpw_two_logging([fresh[@"Diagnostics"] boolValue]);
            if (!kpw_two_traceSettings([fresh[@"KeyboardTrace"] boolValue])) kpw_two_log(@"trace-config",@"enabled=%d statePublishOrReadbackFailed=1",[fresh[@"KeyboardTrace"] boolValue]);
            kpw_two_log(first?@"ctor":@"config",@"enabled=%d selected=%@ silent=%d revision=%@",[fresh[@"Enabled"] boolValue],kpw_two_cleanID(target),[fresh[@"Silent"] boolValue],kpw_two_cleanID(fresh[@"Revision"]));
            kpw_two_publish();
            if (first) kpw_two_delay(MAX(0.0,3.0-(kpw_two_time()-started)),^{kpw_two_boot(key,0);});
            else kpw_two_schedule();
        });
    });
}
static void kpw_two_shed(void) {
    kpw_two_log(@"pause",@"pressureOrHeat cooldown=180");
    kpw_two_interrupt();pauseUntil=kpw_two_time()+180;
    kpw_two_cancelVisible(@"内存或温度保护");
}
static void kpw_two_change(void) {
    kpw_two_interrupt();
    if (showing) {
        NSString *blocker=kpw_two_desktopBlocker();
        if (blocker) kpw_two_cancelVisible(blocker);
    }
    kpw_two_schedule();
}
static void kpw_two_event(const char *name,dispatch_block_t handler) {
    int token=0;
    notify_register_dispatch(name,&token,dispatch_get_main_queue(),^(int t){ (void)t;handler(); });
}
static void kpw_two_observe(NSString *name,dispatch_block_t handler) {
    [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){ (void)note;handler(); }];
}
void kpw_two_start(void) {
    if (worker) return;
    started=kpw_two_time();
    worker=dispatch_queue_create("com.stobhk.keyboardprewarm.worker",dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_UTILITY,0));
    kpw_two_event(KPW_CHANGE,^{kpw_two_reload(NO);});
    kpw_two_event("com.apple.springboard.lockstate",^{kpw_two_change();});
    kpw_two_event("com.apple.springboard.frontmostapplicationchanged",^{kpw_two_change();});
    kpw_two_observe(UIApplicationDidBecomeActiveNotification,^{kpw_two_change();});
    kpw_two_observe(UIApplicationWillResignActiveNotification,^{kpw_two_interrupt();kpw_two_cancelVisible(@"桌面失去前台，已让位");});
    kpw_two_observe(NSProcessInfoPowerStateDidChangeNotification,^{kpw_two_change();});
    kpw_two_observe(NSProcessInfoThermalStateDidChangeNotification,^{if (kpw_two_stressed()) kpw_two_shed();else kpw_two_change();});
    kpw_two_observe(UIKeyboardWillShowNotification,^{
        if (!showing || !kpw_two_expectsKeyboard()) {
            typing=YES;kpw_two_interrupt();
            if (showing) kpw_two_cancelVisible(@"其他输入框正在使用键盘");
        }
    });
    kpw_two_observe(UIKeyboardDidHideNotification,^{
        typing=NO;quietAfter=kpw_two_time()+2;
        if (!showing) kpw_two_schedule();
    });
    kpw_two_observe(UIApplicationDidReceiveMemoryWarningNotification,^{kpw_two_shed();});
    memory=dispatch_source_create(DISPATCH_SOURCE_TYPE_MEMORYPRESSURE,0,DISPATCH_MEMORYPRESSURE_WARN|DISPATCH_MEMORYPRESSURE_CRITICAL|DISPATCH_MEMORYPRESSURE_NORMAL,dispatch_get_main_queue());
    if (memory) {
        dispatch_source_set_event_handler(memory,^{
            pressure=(dispatch_source_get_data(memory)&(DISPATCH_MEMORYPRESSURE_WARN|DISPATCH_MEMORYPRESSURE_CRITICAL))!=0;
            if (pressure) kpw_two_shed();
        });
        dispatch_resume(memory);
    }
    kpw_two_reload(YES);
}
