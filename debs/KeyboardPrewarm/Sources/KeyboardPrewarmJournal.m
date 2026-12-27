#import "KeyboardPrewarmConfig.h"
#import "KeyboardPrewarmTraceProtocol.h"
#import <mach/mach_time.h>
#import "KeyboardPrewarmPaths.h"
#import <fcntl.h>
#import <unistd.h>
#import <stdatomic.h>
#import <stdio.h>
#import "KeyboardPrewarmRules.h"

// 1.x text wire format. The summary plist is separate from editable settings.
// No input content, app list, active-application identity or raw device paths.
static atomic_bool enabledLog;
static atomic_bool logError;
static dispatch_queue_t kpw_two_writer(void) {
    static dispatch_queue_t q;static dispatch_once_t once;
    dispatch_once(&once,^{q=dispatch_queue_create("com.stobhk.keyboardprewarm.journal",dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_UTILITY,0));});
    return q;
}
void kpw_two_logging(BOOL on) {atomic_store(&enabledLog,on);}
BOOL kpw_two_ioFailed(void) {return atomic_load(&logError);}
static NSString *kpw_two_dir(BOOL create) {
    NSString *p=kpw_two_preferencesPath();
    if (!p.length || !kpw_two_writablePreferencePath(p)) return nil;
    NSString *base=p.stringByDeletingLastPathComponent;
    NSString *dir=[base stringByAppendingPathComponent:@"KeyboardPrewarm"];
    struct stat st;
    if (create && ![NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:NULL]) return nil;
    if (lstat(dir.fileSystemRepresentation,&st) || !S_ISDIR(st.st_mode) || !kpw_two_writablePreferencePath(p)) return nil;
    return dir;
}
static NSString *kpw_two_stamp(NSDate *date) {
    NSDateFormatter *fmt=[NSDateFormatter new];fmt.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    fmt.dateFormat=@"yyyy-MM-dd HH:mm:ss.SSS";
    return [fmt stringFromDate:date];
}
static BOOL kpw_two_append(NSString *line) {
    NSString *dir=kpw_two_dir(YES);
    if (!dir) return NO;
    NSString *p=[dir stringByAppendingPathComponent:@"kpw.log"];
    NSData *data=[line dataUsingEncoding:NSUTF8StringEncoding];
    if (!data.length || data.length>2048) return NO;
    int fd=open(p.fileSystemRepresentation,O_WRONLY|O_APPEND|O_CREAT|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK,0600);
    if (fd<0) return NO;
    struct stat st;
    if (fstat(fd,&st) || !S_ISREG(st.st_mode) || st.st_nlink!=1) {close(fd);return NO;}
    if (st.st_size+(off_t)data.length>65536) {
        close(fd);
        NSString *prev=[dir stringByAppendingPathComponent:@"kpw.log.1"];
        if (rename(p.fileSystemRepresentation,prev.fileSystemRepresentation)!=0) return NO;
        fd=open(p.fileSystemRepresentation,O_WRONLY|O_CREAT|O_EXCL|O_CLOEXEC|O_NOFOLLOW,0600);
        if (fd<0) return NO;
    }
    BOOL ok=write(fd,data.bytes,data.length)==(ssize_t)data.length;
    close(fd);return ok;
}
void kpw_two_log(NSString *tag,NSString *format,...) {
    if (!atomic_load(&enabledLog)) return;
    va_list args;va_start(args,format);
    NSString *message=[[NSString alloc] initWithFormat:format arguments:args];va_end(args);
    if (message.length>500 || [message rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location!=NSNotFound) return;
    NSDate *when=NSDate.date;
    dispatch_async(kpw_two_writer(),^{ @autoreleasepool {
        if (!atomic_load(&enabledLog)) return;
        NSString *entry=[NSString stringWithFormat:@"[%@] [%@] sb=%d %@\n",kpw_two_stamp(when),tag,getpid(),message];
        if (!kpw_two_append(entry)) atomic_store(&logError,true);
    }});
}
void kpw_two_snapshot(NSString *bid,BOOL matches,BOOL shown,BOOL own,int pid,int attempt,NSString *reason) {
    if (!atomic_load(&enabledLog) || !bid.length) return;
    NSString *name=kpw_two_cleanID(bid);
    BOOL ok=kpw_two_ready(own,shown,matches,pid);
    NSDate *when=NSDate.date;
    kpw_two_log(@"result",@"success=%d modeSwitched=%d keyboardShown=%d extensionRunning=%d pid=%d own=%d attempt=%d note=%@",ok,matches,shown,pid>0,pid,own,attempt,reason);
    dispatch_async(kpw_two_writer(),^{ @autoreleasepool {
        if (!atomic_load(&enabledLog)) return;
        NSString *p=[kpw_two_dir(YES) stringByAppendingPathComponent:@"last-result.txt"];
        NSString *content=[NSString stringWithFormat:@"# KeyboardPrewarm " KPW_VERSION @" visible\ntime=%@\nbundle=%@\ninputMode=%@\nmodeSwitched=%d\nkeyboardShown=%d\nextensionRunning=%d\nsuccess=%d\nnote=%@\nsession=%d\npid=%d\nattempt=%d\nowned=%d\n",kpw_two_stamp(when),name,matches?name:@"(nil)",matches,shown,pid>0,ok,reason,getpid(),pid,attempt,own];
        if (!p || ![content writeToFile:p atomically:YES encoding:NSUTF8StringEncoding error:NULL] || ![[NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:NULL] isEqual:content]) atomic_store(&logError,true);
    }});
}

NSString *kpw_two_cleanID(NSString *s) {
    if (![s isKindOfClass:NSString.class] || !s.length || s.length>180) return @"(nil)";
    NSCharacterSet *bad=[NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-_"].invertedSet;
    return [s rangeOfCharacterFromSet:bad].location==NSNotFound?s:@"(invalid)";
}
static NSString *kpw_two_readText(NSString *file) {
    if (!file.length || !kpw_two_regularFile(file)) return nil;
    int fd=open(file.fileSystemRepresentation,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC);
    if (fd<0) return nil;
    struct stat st;NSString *text=nil;
    if (!fstat(fd,&st) && S_ISREG(st.st_mode) && st.st_nlink==1 && st.st_size>0 && st.st_size<=65536) {
        NSMutableData *data=[NSMutableData dataWithLength:(NSUInteger)st.st_size];
        if (read(fd,data.mutableBytes,data.length)==st.st_size) text=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    }
    close(fd);return text;
}
static NSString *kpw_two_flags(NSDictionary *r) {
    NSMutableArray *result=[NSMutableArray array];
    for (NSString *k in @[@"ModeSwitched",@"KeyboardShown",@"ExtensionRunning"]) {
        id n=r[k];[result addObject:[n isKindOfClass:NSNumber.class]?([n boolValue]?@"是":@"否"):@"未知"];
    }
    return [NSString stringWithFormat:@"切到目标 %@ / 弹出 %@ / 检测到进程 %@",result[0],result[1],result[2]];
}
// Read only the original, fixed filenames. Never export old free-form log content.
static NSString *kpw_two_oldFolder(NSString *value) {
    if (![value isKindOfClass:NSString.class] || ![value.lastPathComponent isEqual:@"kpw.log"]) return nil;
    NSString *path=value.stringByDeletingLastPathComponent.stringByStandardizingPath;
    if ([path hasPrefix:@"/private/var/"]) path=[path substringFromIndex:8];
    if ([path isEqual:@"/var/mobile/Library/KeyboardPrewarm"] || [path isEqual:@"/var/mobile/Library/Logs/KeyboardPrewarm"] || [path isEqual:@"/tmp/KeyboardPrewarm"]) return path;
    NSString *prefix=@"/var/mobile/Containers/Data/Application/";
    if ([path hasPrefix:prefix]) {
        NSArray *parts=[[path substringFromIndex:prefix.length] pathComponents];
        if (parts.count==4 && [[NSUUID alloc] initWithUUIDString:parts[0]] && [path hasSuffix:@"/Library/Caches/KeyboardPrewarm"]) return path;
    }
    return nil;
}
static NSString *kpw_two_legacyFiles(NSString *target) {
    id stored=kpw_two_readPlist(kpw_two_preferencesPath())[@"LogFile"] ?: CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("LogFile"),(__bridge CFStringRef)KPW_DOMAIN));
    NSString *hint=kpw_two_oldFolder(stored);
    NSMutableOrderedSet *dirs=[NSMutableOrderedSet orderedSet];
    if (hint) [dirs addObject:hint];
    [dirs addObjectsFromArray:@[@"/var/mobile/Library/KeyboardPrewarm",@"/var/mobile/Library/Logs/KeyboardPrewarm",@"/tmp/KeyboardPrewarm"]];
    for (NSString *dir in dirs) {
        struct stat st;if (lstat(dir.fileSystemRepresentation,&st) || !S_ISDIR(st.st_mode)) continue;
        NSString *snap=kpw_two_readText([dir stringByAppendingPathComponent:@"last-result.txt"]);
        NSMutableDictionary *data=[NSMutableDictionary dictionary];
        for (NSString *line in [snap componentsSeparatedByString:@"\n"]) {
            NSArray *pair=[line componentsSeparatedByString:@"="];
            if (pair.count==2) data[pair[0]]=pair[1];
        }
        if (![data[@"bundle"] isEqual:target]) continue;
        NSMutableDictionary *facts=[NSMutableDictionary dictionary];
        for (NSString *key in @[@"modeSwitched",@"keyboardShown",@"extensionRunning"]) {
            NSString *flag=data[key];
            if (![flag isEqual:@"1"] && ![flag isEqual:@"0"]) continue;
            NSString *title=[[[key substringToIndex:1] uppercaseString] stringByAppendingString:[key substringFromIndex:1]];
            facts[title]=@(flag.boolValue);
        }
        NSString *raw=kpw_two_readText([dir stringByAppendingPathComponent:@"kpw.log"]);
        NSMutableArray *seen=[NSMutableArray array];
        for (NSString *tag in @[@"[ctor]",@"[begin]",@"[mode]",@"[window]",@"[evidence]",@"[result]"]) if ([raw containsString:tag]) [seen addObject:tag];
        return [NSString stringWithFormat:@"\n1.x 旧快照：%@。旧日志能读到的步骤（不一定同一轮）：%@",kpw_two_flags(facts),seen.count?[seen componentsJoinedByString:@" "]:@"无"];
    }
    return @"";
}
static NSString *kpw_two_prior(NSString *target) {
    NSDictionary *prior=kpw_two_readPlist(kpw_two_preferencesPath())[@"LastPreheatResult"];
    if (![prior isKindOfClass:NSDictionary.class]) prior=CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("LastPreheatResult"),(__bridge CFStringRef)KPW_DOMAIN));
    if ([prior isKindOfClass:NSDictionary.class] && [prior[@"BundleID"] isEqual:target] && [prior[@"Time"] isKindOfClass:NSDate.class])
        return [NSString stringWithFormat:@"\n1.x 历史（不代表当前状态）%@：%@",kpw_two_stamp(prior[@"Time"]),kpw_two_flags(prior)];
    return @"";
}
BOOL kpw_two_matched(NSDictionary *v, NSDictionary *s) {
    return s.count && [s[@"Version"] isEqual:KPW_VERSION] && [v[@"Revision"] isEqual:s[@"Revision"]] && [v[@"KeyboardBundleID"] isEqual:s[@"Target"]] &&
        [v[@"Enabled"] isEqual:s[@"Enabled"]] && [v[@"Silent"] isEqual:s[@"Silent"]] && [v[@"Diagnostics"] isEqual:s[@"Diagnostics"]] &&
        [v[@"KeyboardTrace"] isEqual:s[@"KeyboardTrace"]];
}
static uint32_t kpw_two_traceNowTicks(void);
BOOL kpw_two_traceSettings(BOOL enabled) {
    static int token=NOTIFY_TOKEN_INVALID;
    if (token==NOTIFY_TOKEN_INVALID && notify_register_check(KPW_TRACE_CONTROL,&token)!=NOTIFY_STATUS_OK) return NO;
    uint64_t expected=enabled ? KPW_TRACE_ENABLED_MAGIC : 0,readback=UINT64_MAX;
    if (notify_set_state(token,expected)!=NOTIFY_STATUS_OK) return NO;
    if (notify_get_state(token,&readback)!=NOTIFY_STATUS_OK || readback!=expected) return NO;
    return notify_post(KPW_TRACE_CONTROL)==NOTIFY_STATUS_OK;
}
NSString *kpw_two_keyboardTraceSummary(BOOL enabled) {
    uint32_t now=kpw_two_traceNowTicks();uint64_t ackState=0;int ackToken=NOTIFY_TOKEN_INVALID;
    BOOL hasAck=notify_register_check(KPW_TRACE_ACK,&ackToken)==NOTIFY_STATUS_OK;
    if(hasAck){hasAck=notify_get_state(ackToken,&ackState)==NOTIFY_STATUS_OK;notify_cancel(ackToken);}
    uint32_t ackCode=hasAck?kpw_two_trace_ack_code(ackState):0;
    uint16_t activePID=hasAck?kpw_two_trace_ack_pid(ackState):0;
    uint8_t activeSession=hasAck?kpw_two_trace_ack_session(ackState):0;
    uint16_t hookCount=hasAck?kpw_two_trace_ack_hooks(ackState):0;
    NSString *ackText=@"未读到键盘扩展回执";
    if(hasAck && ackCode==KPW_TRACE_ACK_ON)ackText=enabled?[NSString stringWithFormat:@"最近一次扩展回执为开启（PID %u，Hook 原始实现读回数 %u）",activePID,hookCount]:@"最近一次扩展回执曾开启；当前设置关闭，这可能是旧进程状态";
    else if(hasAck && ackCode==KPW_TRACE_ACK_OFF)ackText=enabled?@"最近一次扩展回执为关闭；当前开启设置可能尚未到达新进程":[NSString stringWithFormat:@"最近一次扩展回执为关闭（PID %u）",activePID];
    else if(hasAck && ackCode==KPW_TRACE_ACK_ERROR)ackText=@"扩展报告 Hook 或通知初始化失败";
    else if(hasAck)ackText=@"扩展回执格式未知";
    NSMutableArray<NSDictionary *> *events=[NSMutableArray array];NSUInteger denied=0,stale=0;
    for(uint32_t i=0;i<KPW_TRACE_SLOT_COUNT;i++){
        NSString *name=[NSString stringWithFormat:@"%s%02u",KPW_TRACE_EVENT_PREFIX,i];int token=NOTIFY_TOKEN_INVALID;
        if(notify_register_check(name.UTF8String,&token)!=NOTIFY_STATUS_OK){denied++;continue;}
        uint64_t raw=0;uint32_t rc=notify_get_state(token,&raw);notify_cancel(token);
        if(rc!=NOTIFY_STATUS_OK){denied++;continue;}
        if(!kpw_two_trace_valid(raw))continue;
        uint32_t stamp=kpw_two_trace_uptime_ticks(raw),age=kpw_two_trace_age_ticks(now,stamp);
        if(!kpw_two_trace_recent(now,stamp)){stale++;continue;}
        if(!hasAck || !activePID || kpw_two_trace_session(raw)!=activeSession)continue;
        [events addObject:@{@"Episode":@(kpw_two_trace_episode(raw)),@"Session":@(kpw_two_trace_session(raw)),
            @"Phase":@(kpw_two_trace_phase(raw)),@"Status":@(kpw_two_trace_status(raw)),@"Time":@(stamp),@"Age":@(age),@"CPU":@(kpw_two_trace_cpu(raw))}];
    }
    uint32_t startAge=UINT32_MAX;BOOL hasCurrentConstructor=NO;
    for(NSDictionary *e in events)if([e[@"Phase"] unsignedCharValue]==KPWTraceExtensionLoad){startAge=[e[@"Age"] unsignedIntValue];hasCurrentConstructor=YES;break;}
    for(NSInteger i=(NSInteger)events.count-1;i>=0;i--){
        NSDictionary *e=events[(NSUInteger)i];
        if(!hasCurrentConstructor || [e[@"Age"] unsignedIntValue]>startAge){[events removeObjectAtIndex:(NSUInteger)i];stale++;}
    }
    if(!events.count){
        if(!enabled)return [NSString stringWithFormat:@"\n\n微信键盘自动记录：当前关闭。%@。最近一小时没有这次扩展会话留下的可读事件。",ackText];
        return [NSString stringWithFormat:@"\n\n微信键盘自动记录：设置已发布；%@。暂时没有该扩展会话的事件。它可能还没重新启动、系统尚未让它运行，或状态通道不可用。",ackText];
    }
    [events sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [a[@"Age"] compare:b[@"Age"]];}];
    static NSArray<NSString *> *names;static dispatch_once_t once;
    dispatch_once(&once,^{names=@[@"viewWillAppear",@"viewDidAppear",@"viewWillDisappear",@"viewDidDisappear",@"整机CPU近似样本",@"诊断库构造时点"];});
    NSMutableString *out=[NSMutableString stringWithFormat:@"\n\n微信键盘最近生命周期线索（%@；不是点击到屏幕首帧计时）",ackText];
    if(denied)[out appendFormat:@"；%lu 个状态项无法读取",(unsigned long)denied];
    if(stale)[out appendFormat:@"；忽略 %lu 个过期项",(unsigned long)stale];
    for(NSUInteger i=0;i<events.count;i++){
        NSDictionary *e=events[i];uint8_t phase=[e[@"Phase"] unsignedCharValue],status=[e[@"Status"] unsignedCharValue];
        if(phase>=names.count)continue;
        uint32_t ageTicks=[e[@"Age"] unsignedIntValue];
        [out appendFormat:@"\n- %@：约 %u 秒前，PID %u，会话 %@，轮次 %@",names[phase],ageTicks/10,activePID,e[@"Session"],e[@"Episode"]];
        if(phase==KPWTraceDidAppear){
            for(NSInteger j=(NSInteger)events.count-1;j>=0;j--){
                if(j==(NSInteger)i)continue;
                NSDictionary *w=events[(NSUInteger)j];
                if([w[@"Session"] isEqual:e[@"Session"]]&&[w[@"Episode"] isEqual:e[@"Episode"]]&&[w[@"Phase"] unsignedCharValue]==KPWTraceWillAppear&&[w[@"Age"] unsignedIntValue]>=[e[@"Age"] unsignedIntValue]){
                    uint32_t gapTicks=kpw_two_trace_age_ticks([e[@"Time"] unsignedIntValue],[w[@"Time"] unsignedIntValue]);
                    if(gapTicks<=KPW_TRACE_CPU_INTERVAL_MAX_TICKS)[out appendFormat:@"；Will/Did 两个 UIKit 回调相差约 %u 毫秒",gapTicks*KPW_TRACE_TIME_QUANTUM_MS];
                    break;
                }
            }
        }else if(phase==KPWTraceCPU){
            if(status==KPWTraceCPUApproximate&&[e[@"CPU"] unsignedCharValue]<=100)
                [out appendFormat:@"；整机平均忙碌度约 %@%%（不是具体 App，且可能读取到内核缓存）",e[@"CPU"]];
            else if(status==KPWTraceCPUUnavailable)[out appendString:@"；整机 CPU 计数不可用"];
            else [out appendString:@"；CPU 暂不可判（短区间、计数未变或可能是缓存，不当成 0%%）"];
        }
    }
    [out appendString:@"\n只保存进程号和回调时点，不记输入、App 名称或文件内容；以系统有限状态项暂存，不创建共享日志文件或 SQLite 锁。即使开关关闭，目标键盘启动仍会加载诊断库；开启后 Hook/CPU 采样还会增加工作量。父类回调可能漏掉不调用父类的键盘重写。实际影响未经真机测量；超过一小时的线索会被报告忽略。"];
    return out;
}
static uint32_t kpw_two_traceNowTicks(void) {
    static mach_timebase_info_data_t scale;static dispatch_once_t once;
    dispatch_once(&once,^{(void)mach_timebase_info(&scale);});
    uint64_t t=mach_continuous_time();return scale.denom?(uint32_t)(((__uint128_t)t*scale.numer/scale.denom)/100000000u):(uint32_t)(t/100000000u);
}
NSString *kpw_two_diagnose(NSDictionary *v,NSDictionary *s,BOOL detailed) {
    NSString *target=kpw_two_cleanID(v[@"KeyboardBundleID"]);
    BOOL match=kpw_two_matched(v,s);
    BOOL logging=[v[@"Diagnostics"] boolValue];
    NSMutableString *out=[NSMutableString stringWithFormat:@"键盘预热 " KPW_VERSION @" · %@\n目标 %@ · 启用 %d · 日常 %d · 日志 %d\n",kpw_two_stamp(NSDate.date),target,[v[@"Enabled"] boolValue],[v[@"Silent"] boolValue],logging];
    if (!kpw_two_hiddenRoot().length) [out appendString:@"尚未找到当前插件目录，无法读取设置或结果。\n"];
    if (![v[@"Enabled"] boolValue]) [out appendString:@"总开关已关。\n"];
    else if (![v[@"KeyboardBundleID"] length]) [out appendString:@"还没有选择输入法。\n"];
    if (!match) [out appendString:@"没有符合当前设置的桌面回报；检查桌面插件是否加载、通知和读写权限。历史不当成当前结果。"];
    else {
        [out appendString:kpw_two_summary(s)];
        if ([s[@"IOFailed"] boolValue]) [out appendString:@"\n曾有日志写入失败，记录可能不完整。"];
        if ([s[@"Exit"] isKindOfClass:NSString.class]) [out appendFormat:@"\n%@",s[@"Exit"]];
    }
    if (!detailed) return out;
    if (!logging) { [out appendString:kpw_two_keyboardTraceSummary([v[@"KeyboardTrace"] boolValue])]; return out; }
    NSString *dir=kpw_two_dir(NO);
    [out appendString:kpw_two_prior(target)];
    [out appendString:kpw_two_legacyFiles(target)];
    NSString *snap=kpw_two_readText([dir stringByAppendingPathComponent:@"last-result.txt"]);
    BOOL current=[snap hasPrefix:@"# KeyboardPrewarm " KPW_VERSION @" visible\n"];
    BOOL prior=[snap hasPrefix:@"# KeyboardPrewarm 2.0.0 visible\n"];
    if ((current || prior) && snap.length<1600 && ![snap containsString:@"/"]) {
        NSString *heading=prior ? @"2.0.0 历史快照（不是当前版本的结果）" : @"最近一次前台记录（按时间、桌面编号和目标核对，可能是历史）";
        [out appendFormat:@"\n\n%@\n%@",heading,snap];
    }
    else [out appendString:@"\n未读到有效的前台预热快照。\n"];
    NSMutableArray *lines=[NSMutableArray array];
    for (NSString *name in @[@"kpw.log.1",@"kpw.log"]) {
        NSString *text=kpw_two_readText([dir stringByAppendingPathComponent:name]);
        for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
            if (line.length<24 || line.length>620 || ![line hasPrefix:@"["] || ![line containsString:@"] sb="] || [line containsString:@"/"]) continue;
            [lines addObject:line];
        }
    }
    if (!lines.count) [out appendString:@"\n暂无可读日志。可能尚未记录，或目录不可访问。"];
    else {
        if (lines.count>40) [lines removeObjectsInRange:NSMakeRange(0,lines.count-40)];
        [out appendFormat:@"\n最近过程（按时间排列）\n%@",[lines componentsJoinedByString:@"\n"]];
    }
    [out appendString:kpw_two_keyboardTraceSummary([v[@"KeyboardTrace"] boolValue])];
    return out;
}
