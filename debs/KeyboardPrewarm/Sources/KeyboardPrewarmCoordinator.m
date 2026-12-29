#import <stdatomic.h>
#import <unistd.h>
#import "KeyboardPrewarmRuntime.h"
#import "KeyboardPrewarmPrivate.h"
#import "KeyboardPrewarmRecovery.h"

// All coordinator state lives on main. Worker jobs carry immutable snapshots, plus
// a generation counter for cancellation at every file read and before publication.
static dispatch_queue_t worker;
static dispatch_source_t processExit,memory;
static NSDictionary *settings;
static NSString *executable,*visibleNote,*dailyNote;
static NSString *exitNote;
static double started,throttle,quietAfter,probeAfter,successUntil;
static KPWRecovery recovery;
static dispatch_block_t wake,foregroundWake;
static pid_t watchedPID;
static BOOL bootDone,showing,typing,queued,pending,resigned,foregroundRunning;
static int reads,attempts,failures;
static unsigned revision,job,watch,foregroundJob;
static atomic_uint stopToken;
static double kpw_two_time(void) { return NSProcessInfo.processInfo.systemUptime; }
static void kpw_two_delay(double t,dispatch_block_t block) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(t*NSEC_PER_SEC)),dispatch_get_main_queue(),block);
}
static BOOL kpw_two_active(void) {
    return [settings[@"Enabled"] boolValue] && [settings[@"KeyboardBundleID"] length]>0;
}
static BOOL kpw_two_hot(void) {
    return NSProcessInfo.processInfo.thermalState>=NSProcessInfoThermalStateSerious;
}
static BOOL kpw_two_stressed(void) {
    return kpw_two_unsafe(&recovery,kpw_two_time(),kpw_two_hot());
}
static BOOL kpw_two_dailyEnabled(void) {
    return kpw_two_active() && [settings[@"Silent"] boolValue];
}
static double kpw_two_limit(void) { return MAX(throttle,successUntil); }
static NSString *kpw_two_waitReason(void) {
    double t=kpw_two_time();
    if (recovery.elevated) return @"等待系统确认内存恢复";
    if (kpw_two_hot() || t<recovery.heatUntil) return @"温度保护";
    if (t<recovery.memoryUntil) return recovery.unconfirmed ? @"内存警告，保留原保护期" : @"内存恢复，等待稳定 30 秒";
    if (typing || t<quietAfter) return @"正在输入或刚收起键盘";
    if (resigned) return @"桌面未激活";
    if (NSProcessInfo.processInfo.lowPowerModeEnabled) return @"低电量模式";
    if (t<kpw_two_limit()) return t<successUntil ? @"上次预读成功后 15 分钟内" : @"失败退避中";
    if (t<probeAfter) return @"等待下次进程检查";
    return @"等待解锁并在桌面停留";
}
static NSString *kpw_two_dailySummary(void) {
    if (!kpw_two_dailyEnabled()) return @"已关闭或未选择目标";
    if (!pending) return dailyNote ?: @"未尝试";
    return [NSString stringWithFormat:@"待复查：%@%@%@",kpw_two_waitReason(),dailyNote ? @"；前次：" : @"",dailyNote ?: @""];
}
// Pending updates can repeat on foreground changes. Always send the full
// settings, exit and completion reports; coalesce only unchanged wait notices.
static NSString *lastDaily;
static double lastPublished;
static void kpw_two_publish(void) {
    lastDaily=kpw_two_dailySummary();lastPublished=kpw_two_time();
    NSMutableDictionary *s=[@{@"Version":KPW_VERSION,@"Revision":settings[@"Revision"] ?: @"",@"Target":settings[@"KeyboardBundleID"] ?: @"",
        @"Enabled":settings[@"Enabled"] ?: @NO,@"Silent":settings[@"Silent"] ?: @NO,
        @"Diagnostics":settings[@"Diagnostics"] ?: @NO,@"KeyboardTrace":settings[@"KeyboardTrace"] ?: @NO,
        @"Session":@(getpid()),@"Attempts":@(attempts),@"Reads":@(reads),
        @"Daily":lastDaily,@"Visible":visibleNote ?: @"未尝试"} mutableCopy];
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
static void kpw_two_interrupt(NSString *reason) {
    if (queued) kpw_two_log(@"cancel",@"dailyJob=%u reason=%@",job,reason);
    atomic_fetch_add(&stopToken,1); queued=NO;job++;foregroundJob++;foregroundRunning=NO;
    if (wake) {dispatch_block_cancel(wake);wake=nil;}
    if (foregroundWake) {dispatch_block_cancel(foregroundWake);foregroundWake=nil;}
}
static void kpw_two_detach(void) {
    watch++;watchedPID=0;
    if (processExit) {dispatch_source_cancel(processExit);processExit=nil;}
}
static void kpw_two_schedule(void);
static void kpw_two_watch(pid_t pid) {
    if (pid>0 && pid==watchedPID && processExit && kpw_two_dailyEnabled()) return;
    kpw_two_detach();
    if (pid<=0 || !kpw_two_dailyEnabled()) return;
    processExit=dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC,(uintptr_t)pid,DISPATCH_PROC_EXIT,dispatch_get_main_queue());
    if (!processExit) {kpw_two_log(@"watch",@"unavailable pid=%d",pid);return;}
    double since=kpw_two_time();
    kpw_two_log(@"watch",@"requested pid=%d",pid);
    unsigned key=watch;
    dispatch_source_set_event_handler(processExit,^{
        if (key!=watch || !(dispatch_source_get_data(processExit)&DISPATCH_PROC_EXIT)) return;
        exitNote=[NSString stringWithFormat:@"观察到键盘进程 %d 退出，距开始观察 %.1f 秒。原因需结合系统报告。",pid,kpw_two_time()-since];
        kpw_two_detach();probeAfter=0;pending=YES;
        // A preference read may be in flight. Its completion reconciles the target.
        if (!settings) return;
        kpw_two_interrupt(@"键盘进程已退出");
        kpw_two_log(@"exit",@"%@ 已标记待复查",exitNote);kpw_two_publish();
        kpw_two_schedule();
    });
    watchedPID=pid;
    dispatch_resume(processExit);
}
static BOOL kpw_two_ok(void) {
    if (!kpw_two_dailyEnabled() || !bootDone || showing || typing || resigned || kpw_two_stressed()) return NO;
    if (NSProcessInfo.processInfo.lowPowerModeEnabled || kpw_two_time()<MAX(kpw_two_limit(),quietAfter)) return NO;
    return kpw_two_desktop();
}
static void kpw_two_finishDaily(unsigned stamp,NSInteger n,double began) {
    // An I/O completion racing a cancellation still consumes the read budget.
    if (n>0) successUntil=kpw_two_time()+kpw_two_wait(0);
    if (stamp!=job) return;
    queued=NO;
    if (n==0) {
        kpw_two_log(@"cancel",@"dailyJob=%u reason=预读超时或文件条件不符",stamp);
        dailyNote=@"本轮未完成：超时或文件条件不符";kpw_two_publish();return;
    }
    pending=NO;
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
    kpw_two_log(@"skip",@"%@ pending=%d",kpw_two_waitReason(),pending);
}
static void kpw_two_publishWait(void) {
    if (pending && settings && (kpw_two_time()-lastPublished>=60 || ![lastDaily isEqual:kpw_two_dailySummary()]))
        kpw_two_publish();
}
static void kpw_two_defer(void) {
    queued=NO;kpw_two_skip();kpw_two_publishWait();
}
static void kpw_two_found(pid_t pid) {
    BOOL update=pending || ![dailyNote isEqual:@"键盘进程存在，已跳过"];
    queued=NO;pending=NO;foregroundRunning=NO;kpw_two_watch(pid);
    dailyNote=@"键盘进程存在，已跳过";
    if (update) kpw_two_publish();
}
static NSString *kpw_two_preflightGateReason(void) {
    double now=kpw_two_time();
    if (!kpw_two_dailyEnabled()) return @"daily-disabled";
    if (!bootDone) return @"boot-not-ready";
    if (showing) return @"startup-visible";
    if (foregroundWake || foregroundRunning) return @"preflight-in-flight";
    if (typing) return @"input-active";
    if (recovery.elevated) return @"memory-pressure-latched";
    if (kpw_two_hot() || now<recovery.heatUntil) return @"thermal-protection";
    if (now<recovery.memoryUntil) return recovery.unconfirmed ? @"memory-warning-unconfirmed" : @"memory-settle-window";
    if (NSProcessInfo.processInfo.lowPowerModeEnabled) return @"low-power";
    if (now<quietAfter) return @"keyboard-quiet-window";
    if (now<kpw_two_limit()) return @"cache-cooldown";
    NSString *blocker=kpw_two_desktopBlocker();
    if ([blocker isEqualToString:@"锁屏中或无法确认解锁"]) return @"locked-or-unknown";
    if ([blocker isEqualToString:@"尚未解锁受保护数据"]) return @"protected-data-unavailable";
    if (![blocker isEqualToString:@"已有应用在前台"] && !kpw_two_foregroundHost()) return @"host-not-confirmed";
    return nil;
}
static BOOL kpw_two_preflightOK(void) {
    double now=kpw_two_time();
    BOOL constrained=showing || kpw_two_stressed() ||
        NSProcessInfo.processInfo.lowPowerModeEnabled || now<quietAfter;
    return kpw_two_allowPreflight(kpw_two_active(),[settings[@"Silent"] boolValue],bootDone,
        kpw_two_foregroundHost(),typing,constrained,0,now,kpw_two_limit());
}
static void kpw_two_finishPreflight(unsigned stamp,unsigned rev,NSInteger n,double began,NSString *path) {
    // A completed read still consumes the cache-warm budget if cancellation raced it.
    if (n>0) successUntil=kpw_two_time()+kpw_two_wait(0);
    if (stamp!=foregroundJob || rev!=revision) return;
    foregroundRunning=NO;
    if (path.length) executable=path;
    if (n==0) {kpw_two_log(@"preflight-cancel",@"设置变更、宿主切换或保护条件结束缓存预检");return;}
    failures=n<0 ? MIN(failures+1,3):0;
    throttle=kpw_two_time()+kpw_two_wait(failures);
    if (n>0) {
        reads++;pending=NO;
        dailyNote=[NSString stringWithFormat:@"切换宿主后预读 %ld KB（缓存提示，不代表键盘已就绪）",(long)n/1024];
    } else dailyNote=failures>=3 ? @"前台预读连续失败，暂停 1 小时" : @"前台预读未能确认可执行文件";
    kpw_two_log(@"preflight",@"job=%u bytes=%ld elapsedMs=%.0f failures=%d",stamp,(long)n,(kpw_two_time()-began)*1000,failures);
    kpw_two_publish();
}
static void kpw_two_preflightLogGate(NSString *reason) {
    if (![settings[@"Diagnostics"] boolValue] || !reason.length) return;
    static NSString *lastReason;
    static double lastTime;
    double now=kpw_two_time();
    if ([lastReason isEqualToString:reason] && now-lastTime<30.0) return;
    lastReason=[reason copy];lastTime=now;
    kpw_two_log(@"preflight-gate",@"reason=%@",reason);
}
static void kpw_two_foregroundPreflight(void) {
    if (foregroundWake || foregroundRunning) return;
    NSString *gate=kpw_two_preflightGateReason();
    if (gate) {kpw_two_preflightLogGate(gate);return;}
    double now=kpw_two_time();
    BOOL blocked=recovery.elevated || kpw_two_hot() || NSProcessInfo.processInfo.lowPowerModeEnabled || typing;
    double delay=kpw_two_preflightDelay(now,blocked,recovery.memoryUntil,recovery.heatUntil,quietAfter,kpw_two_limit());
    if (delay<0) {kpw_two_preflightLogGate(@"deferred-window-over-30s");return;}
    if ([settings[@"Diagnostics"] boolValue]) kpw_two_log(@"preflight-plan",@"宿主已解锁且离开主屏，%.2f 秒后进行一次有界缓存预检",delay);
    unsigned rev=revision;
    kpw_two_interrupt(@"稳定宿主切换后限量预读");
    unsigned stamp=foregroundJob,token=atomic_load(&stopToken);
    foregroundWake=dispatch_block_create(0,^{
        if (stamp!=foregroundJob || rev!=revision || atomic_load(&stopToken)!=token) return;
        foregroundWake=nil;
        if (!kpw_two_preflightOK()) {kpw_two_preflightLogGate(kpw_two_preflightGateReason() ?: @"state-changed-after-debounce");return;}
        foregroundRunning=YES;
        double began=kpw_two_time();probeAfter=began+30;
        NSString *bid=[settings[@"KeyboardBundleID"] copy],*previous=[executable copy];
        dispatch_async(worker,^{
            NSString *path=previous;
            if (!path.length || ![NSFileManager.defaultManager fileExistsAtPath:path]) path=kpw_two_list(bid).firstObject[@"Path"];
            pid_t pid=kpw_two_pid(path);
            dispatch_async(dispatch_get_main_queue(),^{
                if (stamp!=foregroundJob || rev!=revision || atomic_load(&stopToken)!=token) return;
                if (!kpw_two_preflightOK()) {foregroundRunning=NO;kpw_two_preflightLogGate(kpw_two_preflightGateReason() ?: @"state-changed-during-pid-check");return;}
                if (pid>0) {kpw_two_found(pid);return;}
                if (pid<0 || !path.length) {kpw_two_finishPreflight(stamp,rev,-1,began,path);return;}
                if (!kpw_two_allowPreflight(kpw_two_active(),[settings[@"Silent"] boolValue],bootDone,
                    kpw_two_foregroundHost(),typing,NO,pid,kpw_two_time(),kpw_two_limit())) {foregroundRunning=NO;return;}
                kpw_two_log(@"preflight",@"稳定宿主前台，复核目标进程不存在后读缓存页");
                dispatch_async(worker,^{
                    BOOL (^stop)(void)=^BOOL{
                        return atomic_load(&stopToken)!=token || kpw_two_time()-began>3.0;
                    };
                    // A foreground host may request its keyboard while the first
                    // process scan is in flight. Query again on the worker queue
                    // immediately before the first cache read.
                    pid_t before=stop() ? -1 : kpw_two_pid(path);
                    NSInteger n=stop() ? 0 : (before>0 ? 0 : (before<0 ? -1 : kpw_two_readAhead(path,stop)));
                    pid_t after=before>0 ? before : (stop() ? -1 : kpw_two_pid(path));
                    if (after<0 && n>0) n=-1;
                    dispatch_async(dispatch_get_main_queue(),^{
                        if (after>0 && stamp==foregroundJob && rev==revision) {kpw_two_found(after);return;}
                        kpw_two_finishPreflight(stamp,rev,n,began,path);
                    });
                });
            });
        });
    });
    kpw_two_delay(delay,foregroundWake);
}
static void kpw_two_schedule(void) {
    if (queued || !bootDone || !kpw_two_dailyEnabled() || showing) return;
    double now=kpw_two_time();
    BOOL busy=typing || resigned || kpw_two_hot() || NSProcessInfo.processInfo.lowPowerModeEnabled;
    double due=kpw_two_due(&recovery,now,pending,busy,kpw_two_limit(),probeAfter,quietAfter);
    if (due<0) {kpw_two_skip();return;}
    unsigned stamp=++job;queued=YES;
    unsigned token=atomic_load(&stopToken);
    if (pending) kpw_two_log(@"plan",@"job=%u 约 %.1f 秒后复查一次",stamp,due-now);
    wake=dispatch_block_create(0,^{
        if (stamp!=job) return;
        wake=nil;
        if (!kpw_two_ok()) {kpw_two_defer();return;}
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
                if (!kpw_two_ok()) {kpw_two_defer();return;}
                if (pid>0) {kpw_two_found(pid);return;}
                if (pid<0) {kpw_two_finishDaily(stamp,-1,began);return;}
                if (!kpw_two_allowRead(kpw_two_active(),[settings[@"Silent"] boolValue],bootDone,kpw_two_desktop(),typing,kpw_two_stressed(),pid,kpw_two_time(),kpw_two_limit())) {kpw_two_defer();return;}
                kpw_two_log(@"prepare",@"job=%u 桌面空闲，复核进程后预读",stamp);
                dispatch_async(worker,^{
                    BOOL (^stop)(void)=^BOOL{ return atomic_load(&stopToken)!=token || kpw_two_time()-began>3.0; };
                    pid_t again=stop() ? -1 : kpw_two_pid(path);
                    NSInteger n=stop() ? 0 : (again==0 ? kpw_two_readAhead(path,stop) : -1);
                    dispatch_async(dispatch_get_main_queue(),^{
                        if (again>0 && stamp==job) {
                            kpw_two_log(@"cancel",@"dailyJob=%u reason=键盘已重新启动",stamp);
                            kpw_two_found(again);return;
                        }
                        kpw_two_finishDaily(stamp,n,began);
                    });
                });
            });
        });
    });
    kpw_two_delay(due-now,wake);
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
        kpw_two_log(@"skip",@"startup retry=%d note=%@",retry,visibleNote);kpw_two_publish();
        kpw_two_foregroundPreflight();
        if (pending && !foregroundWake) kpw_two_schedule();
        return;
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
        kpw_two_foregroundPreflight();
        if (pending && !foregroundWake) kpw_two_schedule();
    });
}
static void kpw_two_reload(BOOL first) {
    unsigned key=++revision;
    kpw_two_interrupt(@"设置变更");
    if (!first) {bootDone=YES;kpw_two_cancelVisible(@"设置已变更，停止预热");}
    static NSString *lastTarget;
    settings=nil;
    dispatch_async(worker,^{
        NSDictionary *fresh=kpw_two_config();NSString *target=fresh[@"KeyboardBundleID"];
        NSString *path=first && [fresh[@"Enabled"] boolValue] && target.length ? kpw_two_list(target).firstObject[@"Path"] : nil;
        dispatch_async(dispatch_get_main_queue(),^{
            if (revision!=key) return;
            if (![target isEqual:lastTarget]) {
                kpw_two_detach();pending=NO;lastTarget=[target copy];
                exitNote=nil;dailyNote=nil;visibleNote=nil;attempts=reads=failures=0;throttle=probeAfter=0;
            }
            settings=fresh;executable=path;kpw_two_logging([fresh[@"Diagnostics"] boolValue]);
            if (!kpw_two_dailyEnabled()) {kpw_two_detach();pending=NO;}
            else if (kpw_two_stressed()) pending=YES;
            if (!kpw_two_traceSettings([fresh[@"KeyboardTrace"] boolValue])) kpw_two_log(@"trace-config",@"enabled=%d statePublishOrReadbackFailed=1",[fresh[@"KeyboardTrace"] boolValue]);
            kpw_two_log(first?@"ctor":@"config",@"enabled=%d selected=%@ silent=%d revision=%@",[fresh[@"Enabled"] boolValue],kpw_two_cleanID(target),[fresh[@"Silent"] boolValue],kpw_two_cleanID(fresh[@"Revision"]));
            kpw_two_publish();
            if (first) kpw_two_delay(MAX(0.0,3.0-(kpw_two_time()-started)),^{kpw_two_boot(key,0);});
            else kpw_two_schedule();
        });
    });
}
static void kpw_two_shed(NSString *reason,BOOL heat,BOOL elevated) {
    kpw_two_interrupt(reason);
    if (heat) kpw_two_thermalWarning(&recovery,kpw_two_time());
    else kpw_two_memoryWarning(&recovery,kpw_two_time(),elevated);
    kpw_two_cancelVisible(reason);
    if (!kpw_two_dailyEnabled()) return;
    pending=YES;
    kpw_two_log(@"pause",@"%@：%@",reason,kpw_two_waitReason());
    kpw_two_publishWait();kpw_two_schedule();
}
static void kpw_two_pressureEvent(unsigned long data) {
    // Dispatch may merge flags. Never treat a warning mixed with NORMAL as safe.
    if (data&(DISPATCH_MEMORYPRESSURE_WARN|DISPATCH_MEMORYPRESSURE_CRITICAL)) {
        kpw_two_shed((data&DISPATCH_MEMORYPRESSURE_CRITICAL) ? @"内存严重紧张" : @"内存紧张",NO,YES);
        return;
    }
    if (data!=DISPATCH_MEMORYPRESSURE_NORMAL || !kpw_two_normal(&recovery,kpw_two_time())) return;
    if (!kpw_two_dailyEnabled()) return;
    kpw_two_interrupt(@"内存恢复，重新计时");pending=YES;
    kpw_two_log(@"recover",@"系统已报告内存正常，稳定至少 30 秒后复查，其他保护继续有效");
    kpw_two_publish();kpw_two_foregroundPreflight();
    if (!foregroundWake) kpw_two_schedule();
}
static void kpw_two_change(NSString *reason) {
    kpw_two_interrupt(reason);
    if (showing) {
        NSString *blocker=kpw_two_desktopBlocker();
        if (blocker) kpw_two_cancelVisible(blocker);
    }
    if (kpw_two_foregroundHost()) {
        kpw_two_foregroundPreflight();
        if (foregroundWake) return;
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
    kpw_two_event("com.apple.springboard.lockstate",^{kpw_two_change(@"锁屏状态变化");});
    kpw_two_event("com.apple.springboard.frontmostapplicationchanged",^{kpw_two_change(@"前台应用变化");});
    kpw_two_observe(UIApplicationDidBecomeActiveNotification,^{resigned=NO;kpw_two_change(@"桌面激活");});
    kpw_two_observe(UIApplicationWillResignActiveNotification,^{
        resigned=YES;kpw_two_interrupt(@"桌面失去前台");kpw_two_cancelVisible(@"桌面失去前台，已让位");kpw_two_foregroundPreflight();
    });
    kpw_two_observe(NSProcessInfoPowerStateDidChangeNotification,^{kpw_two_change(@"电量模式变化");if(!NSProcessInfo.processInfo.lowPowerModeEnabled)kpw_two_foregroundPreflight();});
    kpw_two_observe(NSProcessInfoThermalStateDidChangeNotification,^{
        if (kpw_two_hot()) kpw_two_shed(@"温度过高",YES,NO);
        else kpw_two_change(@"温度变化");
    });
    kpw_two_observe(UIKeyboardWillShowNotification,^{
        if (!showing || !kpw_two_expectsKeyboard()) {
            typing=YES;kpw_two_interrupt(@"开始输入");
            if (showing) kpw_two_cancelVisible(@"其他输入框正在使用键盘");
        }
    });
    kpw_two_observe(UIKeyboardDidHideNotification,^{
        typing=NO;quietAfter=kpw_two_time()+2;
        if (!showing) kpw_two_change(@"键盘已收起，重算空闲时间");
    });
    kpw_two_observe(UIApplicationDidReceiveMemoryWarningNotification,^{kpw_two_shed(@"应用收到内存警告",NO,NO);});
    memory=dispatch_source_create(DISPATCH_SOURCE_TYPE_MEMORYPRESSURE,0,DISPATCH_MEMORYPRESSURE_WARN|DISPATCH_MEMORYPRESSURE_CRITICAL|DISPATCH_MEMORYPRESSURE_NORMAL,dispatch_get_main_queue());
    if (memory) {
        dispatch_source_set_event_handler(memory,^{
            kpw_two_pressureEvent(dispatch_source_get_data(memory));
        });
        dispatch_resume(memory);
    }
    kpw_two_reload(YES);
}
