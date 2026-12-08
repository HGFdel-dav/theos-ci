// Apple Foundation host harness. Production code comes ONLY from ServiceRuntime.inc.
// Substitutes: raw plist IO, lock acquisition/close, target/root/cancel observation,
// sysctl/probe, proc APIs, bundle Info.plist. No device or host kernel mutation.
#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>
#import "STPaths.h"
#import "STPolicy.h"
#import "STProbe.h"
#import "STMutations.h"
#import "STRuntime.h"
#import "STBand.h"
#import "STBandCore.h"
#import "STLocalRepairCore.h"
#import "STBandPathCore.h"
#import "STSmoothCore.h"
#import "STCapacity.h"
#import "STLocate.h"
#import "STKernel.h"
#import "STDiagnostics.h"
#import "STBootSessionCore.h"
static NSString *const bootNow=@"01D8EAC7-C513-424D-84AB-5ECD2E769D91";
static NSString *const bootOld=@"01D8EAC7-C513-424D-84AB-5ECD2E769D92";
static NSString *fixtureSession;
static long fixtureBootSec=123,fixtureBootUsec=4;
static unsigned fixtureUUIDReads,fixtureFlipAt;
static BOOL fixtureUUIDFailure;
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/sysctl.h>
#include <sysexits.h>
#include <math.h>
#include <signal.h>

NSString *const STPathsErrorDomain=@"fixture.paths";
static NSMutableDictionary<NSString *,NSData *> *disk;
static NSMutableDictionary<NSString *,NSNumber *> *knobs;
static BOOL root, supported, canceled, daemonBusy, mutationBusy, daemonHeld, mutationHeld;
static BOOL requireDaemon, badQuiesce, badIntent, changeAfterPending, failRead, failNative;
static BOOL probeDenied, probeWide;
static BOOL cancelAfterPending, denyAfterPending, wideAfterPending, readAfterPending, denyAfterSubmit;
static unsigned checks, cases, writes, settingsWrites, knobWrites, ordinaryWrites;
static unsigned enableCalls, clearCalls, procReads, lists, daemonCalls, mutationCalls, closes;
static unsigned unlockedWrites, backupAttempts, failBackupAt;
static STSIObservation capacityLive;
static unsigned capacityReads,capacityWrites,capacityFailReadAt,capacitySaveCalls,capacityFailSaveAt;
static BOOL capacityCancelPending,capacityChangePending,capacityLateFailure;
static NSTimeInterval inputMtime;static unsigned inputGeneration;
NSString *STPathsPreferencesDirectory(void){return @"/fixture/preferences";}
static int fixtureLstat(const char *path,struct stat *info) {
    NSString *leaf=[@(path) lastPathComponent];
    if(!disk[leaf]){errno=ENOENT;return -1;}
    memset(info,0,sizeof(*info));info->st_mode=S_IFREG|0600;
    info->st_mtimespec.tv_sec=(time_t)inputMtime;info->st_mtimespec.tv_nsec=(long)((inputMtime-floor(inputMtime))*1e9);
    info->st_dev=1;info->st_ino=inputGeneration;return 0;
}
static BOOL keyboardFixture,keyboardBadInfo,keyboardNoApplication,keyboardCancelPending,keyboardVersionChange;
static BOOL keyboardPIDChange,keyboardFailedSubmit;static int keyboardPriority;
static unsigned keyboardPathReads;
static NSString *const keyboardPath=@"/var/containers/Bundle/Application/22222222-2222-2222-2222-222222222222/Keyboard.app/PlugIns/Input.appex/Input";
static NSString *const keyboardParent=@"net.example.keyboard";
static NSString *const keyboardID=@"net.example.keyboard.input";
static NSString *const knob=@"kern.memorystatus_freeze_min_processes";
static NSString *const bundle=@"net.example.demo";
static NSString *const executable=@"/var/containers/Bundle/Application/11111111-1111-1111-1111-111111111111/Demo.app/Demo";
#define T(c,label) do { checks++; if(!(c)){fprintf(stderr,"SERVICE_RUNTIME_FAIL %s\n",label);abort();} } while(0)

static NSData *encode(id value) {
    NSData *b=[NSPropertyListSerialization dataWithPropertyList:value format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    T(b!=nil,"fixture-encode");return b;
}
static id object(NSString *leaf) {
    NSData *b=disk[leaf];return b?[NSPropertyListSerialization propertyListWithData:b options:NSPropertyListImmutable format:NULL error:NULL]:nil;
}
static void put(NSString *leaf,id value) {if(value)disk[leaf]=encode(value);else [disk removeObjectForKey:leaf];}
static BOOL STPathsFail(NSError **error,NSInteger code,NSString *why) {
    if(error)*error=[NSError errorWithDomain:STPathsErrorDomain code:code userInfo:@{NSLocalizedDescriptionKey:why}];return NO;
}
#include "diagnostic_service_io.inc"
NSData *STPathsReadData(NSString *leaf,NSError **error) {
    [diagServiceTrace addObject:[@"read:" stringByAppendingString:leaf]];
    if([leaf isEqual:diagReadFailureLeaf]){STPathsFail(error,EIO,@"injected leaf read error");return nil;}
    if(error)*error=nil;
    if(failRead){STPathsFail(error,EIO,@"injected read error");return nil;}
    NSData *b=disk[leaf];if(!b)STPathsFail(error,ENOENT,@"absent");return b;
}
BOOL STPathsWriteDataAtomic(NSData *data,NSString *leaf,NSError **error) {
    [diagServiceTrace addObject:[@"write:" stringByAppendingString:leaf]];
    if(diagFailStatusSave&&[leaf isEqual:ST_STATUS_LEAF])return STPathsFail(error,EIO,@"injected status save error");
    if(error)*error=nil;
    if(!mutationHeld||(requireDaemon&&!daemonHeld))unlockedWrites++;
    if([leaf isEqual:ST_BACKUP_LEAF]&&++backupAttempts==failBackupAt)return STPathsFail(error,EIO,@"injected save error");
    id pending=[NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
    if([leaf isEqual:ST_BACKUP_LEAF]&&[pending isKindOfClass:NSDictionary.class]&&pending[@"capacity"]&&
       ++capacitySaveCalls==capacityFailSaveAt)return STPathsFail(error,EIO,@"capacity save failure");
    if(keyboardFixture&&[leaf isEqual:ST_BACKUP_LEAF])for(NSDictionary *row in pending[@"protectionRecords"]) {
        if([row[@"phase"] isEqual:@"pending-enable"]&&keyboardCancelPending){keyboardCancelPending=NO;canceled=YES;}
    }
    disk[leaf]=[data copy];writes++;
    if([leaf isEqual:ST_SETTINGS_LEAF]||[leaf isEqual:ST_PROTECT_LEAF])settingsWrites++;
    NSDictionary *j=object(ST_BACKUP_LEAF);
    if([leaf isEqual:ST_BACKUP_LEAF]&&[j[@"knobs"][knob][@"state"] isEqual:@"pending"]) {
        if(cancelAfterPending){canceled=YES;cancelAfterPending=NO;}
        if(denyAfterPending){probeDenied=YES;denyAfterPending=NO;}
        if(wideAfterPending){probeWide=YES;wideAfterPending=NO;}
        if(readAfterPending){failRead=YES;readAfterPending=NO;}
    }
    if([leaf isEqual:ST_BACKUP_LEAF]&&[j[@"capacity"][@"state"] isEqual:@"pending"]) {
        if(capacityCancelPending){capacityCancelPending=NO;canceled=YES;}
        if(capacityChangePending){capacityChangePending=NO;put(ST_SETTINGS_LEAF,@{@"tuning_enabled":@YES,@"core_tuning_selected":@YES,@"capacity_mb":@1536});}
    }
    if(changeAfterPending&&[leaf isEqual:ST_BACKUP_LEAF]&&[j[@"knobs"][knob][@"state"] isEqual:@"pending"]) {
        changeAfterPending=NO;put(ST_SETTINGS_LEAF,@{@"tuning_enabled":@YES,@"core_tuning_selected":@YES,@"swap_all_apps":@NO});
    }
    return YES;
}
int STPathsDaemonLock(NSError **error) {
    [diagServiceTrace addObject:@"daemon-lock"];
    daemonCalls++;if(daemonBusy||daemonHeld){STPathsFail(error,EWOULDBLOCK,@"busy");return -1;}
    daemonHeld=YES;return 41001;
}
int STPathsMutationLock(NSError **error) {
    [diagServiceTrace addObject:@"mutation-lock"];
    mutationCalls++;if(mutationBusy||mutationHeld){STPathsFail(error,EWOULDBLOCK,@"busy");return -1;}
    mutationHeld=YES;return 41002;
}
static int fixtureClose(int fd) {
    [diagServiceTrace addObject:[NSString stringWithFormat:@"close:%d",fd]];
    if(fd==41001){T(daemonHeld,"double-close-daemon");daemonHeld=NO;}
    else if(fd==41002){T(mutationHeld,"double-close-mutation");mutationHeld=NO;}
    else T(NO,"unexpected-close");closes++;return 0;
}
static uid_t fixtureUid(void){return root?0:501;}
BOOL STPolicyTargetSupported(NSString **reason){(void)reason;return supported;}
BOOL STPolicyCanceled(void){return canceled;}

@implementation STItem
- (instancetype)initWithName:(NSString *)name category:(NSString *)category note:(NSString *)note {
    if((self=[super init])){self.name=name;self.category=category;self.note=note;}return self;
}
- (BOOL)present{return self.state==STStatePresent;}
- (NSString *)stateLabel{return self.present?@"present":@"absent";}
- (NSString *)typeLabel{return @"fixture";}
- (NSString *)errorLabel{return @"fixture absent";}
- (NSString *)valueSummary{return @"fixture";}
- (NSString *)rawHex{return @"";}
@end
STItem *STProbeNamed(NSString *key) {
    STItem *i=[[STItem alloc] initWithName:key category:@"fixture" note:@""];
    i.kind=STKindInt;i.rawSize=4;
    if([key isEqual:@"hw.machine"]||[key isEqual:@"kern.osversion"]){i.kind=STKindString;i.textValue=[key isEqual:@"hw.machine"]?@"iPhone13,2":@"19F77";}
    else if(knobs[key])i.signedValue=[knobs[key] longLongValue];else i.state=STStateMissing;
    if([key isEqual:knob]&&probeDenied)i.state=STStateDenied;
    if([key isEqual:knob]&&probeWide)i.rawSize=8;
    return i;
}
static void observeSubmission(BOOL protection,NSString *name) {
    NSDictionary *j=object(ST_BACKUP_LEAF);
    if(![j[@"quiesced"] boolValue])badQuiesce=YES;
    if(!mutationHeld||(requireDaemon&&!daemonHeld))unlockedWrites++;
    if(protection) {
        NSArray *r=j[@"protectionRecords"];
        if(r.count!=1||![r[0][@"phase"] isEqual:@"pending-disable"])badIntent=YES;
    } else if(![j[@"knobs"][name][@"state"] isEqual:@"pending"])badIntent=YES;
}
static int fixtureSysctl(const char *name,void *old,size_t *size,void *next,size_t n) {
    [diagServiceTrace addObject:[NSString stringWithFormat:@"sysctl:%s:%@",name,next?@"write":@"read"]];
    if(diagBootFailure&&!strcmp(name,"kern.boottime")&&!next){errno=EIO;return -1;}
    if(!strcmp(name,"kern.bootsessionuuid")&&!next) {
        fixtureUUIDReads++;if(fixtureUUIDFailure||!old||!size||*size<37){errno=EIO;return -1;}
        NSString *uuid=fixtureFlipAt&&fixtureUUIDReads>=fixtureFlipAt?bootOld:(fixtureSession?:bootNow);
        memcpy(old,uuid.UTF8String,37);*size=37;return 0;
    }
    if(!strcmp(name,"kern.boottime")&&!next){struct timeval boot={fixtureBootSec,fixtureBootUsec};if(!old||!size||*size<sizeof(boot))return -1;memcpy(old,&boot,sizeof(boot));*size=sizeof(boot);return 0;}
    if(next&&n==sizeof(int32_t)&&STSmoothKnownKnob(name)) {
        observeSubmission(NO,@(name));knobWrites++;
        if(failNative){errno=EIO;return -1;}
        knobs[@(name)]=@(*(int32_t *)next);return 0;
    }
    errno=ENOENT;return -1;
}
int STWriteKnob(NSString *name,long long value,NSString **error) {
    (void)error;ordinaryWrites++;
    T(mutationHeld&&[object(ST_BACKUP_LEAF)[@"knobs"][name][@"state"] isEqual:@"pending"],"ordinary-intent-before-submit");
    if(failNative)return EACCES;
    knobs[name]=@(value);if(denyAfterSubmit){probeDenied=YES;denyAfterSubmit=NO;}return 0;
}
static int fixtureProcInfo(int pid,int flavor,uint64_t arg,void *buffer,int length) {
    (void)arg;procReads++;
    if(keyboardFixture&&pid==35&&flavor==STM_PID_BSD_INFO&&length==(int)sizeof(STMProcBSDInfo)) {
        STMProcBSDInfo info={0};info.pid=35;info.startSeconds=keyboardPIDChange&&keyboardPathReads>=2?127:126;info.startMicros=6;
        info.uid=info.ruid=501;info.flags=keyboardNoApplication?0:STB_APPLICATION;memcpy(buffer,&info,sizeof(info));return sizeof(info);
    }
    if(pid!=34||flavor!=STM_PID_BSD_INFO||length!=(int)sizeof(STMProcBSDInfo)){errno=ESRCH;return -1;}
    STMProcBSDInfo info={0};info.pid=34;info.startSeconds=125;info.startMicros=5;
    info.uid=info.ruid=501;info.flags=STB_APPLICATION;memcpy(buffer,&info,sizeof(info));return sizeof(info);
}
static int fixtureProcPath(int pid,void *buffer,uint32_t length) {
    procReads++;
    if(keyboardFixture&&pid==35) {
        keyboardPathReads++;if(length<=strlen(keyboardPath.UTF8String)){errno=EOVERFLOW;return -1;}
        strcpy(buffer,keyboardPath.UTF8String);return (int)strlen(keyboardPath.UTF8String);
    }
    if(pid!=34||length<=strlen(executable.UTF8String)){errno=ESRCH;return -1;}
    strcpy(buffer,executable.UTF8String);return (int)strlen(executable.UTF8String);
}
static int fixtureProcList(void *buffer,int bytes) {
    lists++;
    if(keyboardFixture){if(bytes<2*(int)sizeof(pid_t))return -1;((pid_t *)buffer)[0]=34;((pid_t *)buffer)[1]=35;return 2;}
    if(bytes<(int)sizeof(pid_t))return -1;*(pid_t *)buffer=34;return 1;
}
static int fixtureMemorystatus(uint32_t command,int32_t pid,uint32_t flags,void *buffer,size_t length) {
    T(pid==34||(keyboardFixture&&pid==35),"fixture-pid");
    if(command==1){T(buffer&&length==sizeof(STPriorityEntry),"fixture-query-shape");STPriorityEntry e={0};e.pid=pid;e.priority=keyboardFixture&&pid==35?keyboardPriority:5;e.state=0;memcpy(buffer,&e,sizeof(e));return sizeof(e);}
    T((command==14&&flags==1)||(command==15&&flags==0),"fixture-native-command");
    T(buffer==NULL&&length==0,"fixture-native-null-payload");
    if(command==14)enableCalls++;else clearCalls++;
    if(keyboardFixture) {
        T(mutationHeld&&(!requireDaemon||daemonHeld),"keyboard-leases-before-submit");
        BOOL intent=NO;for(NSDictionary *row in object(ST_BACKUP_LEAF)[@"protectionRecords"])
            if([row[@"pid"] intValue]==pid&&[row[@"phase"] isEqual:command==14?@"pending-enable":@"pending-disable"])intent=YES;
        T(intent,"keyboard-intent-before-submit");
        if(keyboardFailedSubmit){errno=EIO;return -1;}
        if(pid==35)keyboardPriority=command==14?4:0;
        return 0;
    }
    observeSubmission(YES,nil);if(failNative){errno=EIO;return -1;}return 0;
}
static NSDictionary *STBandInfo(NSString *path) {
    if(keyboardFixture) {
        NSDictionary *parts=STKPathParts(keyboardPath);
        if([path isEqual:[parts[@"parentDirectory"] stringByAppendingPathComponent:@".st-info-child"]])
            return @{@"CFBundleIdentifier":keyboardParent,@"CFBundlePackageType":@"APPL",@"CFBundleExecutable":@"Keyboard",@"CFBundleVersion":@"1"};
        if([path isEqual:keyboardPath])return @{@"CFBundleIdentifier":keyboardID,@"CFBundlePackageType":@"XPC!",@"CFBundleExecutable":@"Input",
            @"CFBundleVersion":keyboardVersionChange&&keyboardPathReads>=2?@"2":@"1",
            @"NSExtension":@{@"NSExtensionPointIdentifier":keyboardBadInfo?@"com.apple.share-services":@"com.apple.keyboard-service"}};
    }
    return [path isEqual:executable]?@{@"CFBundleIdentifier":bundle,@"CFBundlePackageType":@"APPL",@"CFBundleExecutable":@"Demo"}:nil;
}
STSIState STLocateSwapObserve(STSIObservation *value) {
    if(++capacityReads==capacityFailReadAt)return STSIReadFailed;
    *value=capacityLive;return STSIOK;
}
STSIState STLocateSwapObserveDetailed(STSIObservation *value,STLocalCapIssue *issue) {
    STSIState state=STLocateSwapObserve(value);
    if(issue)*issue=state==STSIOK?(STLocalCapIssue){STLocalCapStageNone,STLocalCapKindNone,0}:
        (STLocalCapIssue){STLocalCapStageKernelRead,STLocalCapKindPrimitiveReadResult,17};
    return state;
}
STCapDispatch STKernelIncreaseSwapConfig(const STSIObservation *old,uint32_t files) {
    T(mutationHeld&&STPolicyCapacityIncreaseAllowed(files),"capacity-bound-permission");
    T([object(ST_BACKUP_LEAF)[@"capacity"][@"state"] isEqual:@"pending"], "capacity-durable-intent");
    T(old->configRaw==capacityLive.configRaw&&files>old->configRaw,"capacity-only-increase");
    capacityWrites++;capacityLive.configRaw=files;
    if(capacityLateFailure)return (STCapDispatch){true,-1};
    return (STCapDispatch){true,0};
}
#define lstat fixtureLstat
#define geteuid fixtureUid
#define close fixtureClose
#define sysctlbyname fixtureSysctl
#define proc_pidinfo fixtureProcInfo
#define proc_pidpath fixtureProcPath
#define proc_listallpids fixtureProcList
#define memorystatus_control fixtureMemorystatus
#include "ServiceRuntime.inc"
// Shared strict-bool body is already in the verbatim extraction above.
#include "STDiagnostics.inc"

static NSDictionary *record(NSString *phase,BOOL prior) {
    return @{@"schema":@1,@"origin":@"stband-v1",@"pid":@34,@"birthSec":@125,@"birthUSec":@5,
        @"lastErrno":@0,@"executable":executable,@"bundleIdentifier":bundle,@"boot":[@"session:" stringByAppendingString:prior?bootOld:bootNow],
        @"phase":phase,@"ownershipNotExclusive":@YES};
}
static NSMutableDictionary *journal(BOOL withKnob,NSString *phase,BOOL prior,BOOL quiesced) {
    NSMutableDictionary *j=[@{@"schema":@5,@"kind":@"smooth_runtime",
        @"device":@{@"hw.machine":@"iPhone13,2",@"kern.osversion":@"19F77"},
        @"boot":@{@"seconds":prior?@122:@123,@"microseconds":@4,@"sessionUUID":prior?bootOld:bootNow},
        @"knobs":withKnob?@{knob:@{@"before":@6,@"after":@2,@"state":@"readback_verified"}}:@{},
        @"protectionRecords":phase?@[record(phase,prior)]:@[]} mutableCopy];
    if(quiesced)j[@"quiesced"]=@YES;return j;
}
static void reset(void) {
    T(!daemonHeld&&!mutationHeld,"previous-case-released-locks");STPolicyEndMutation();
    diagIOReset();
    fixtureSession=bootNow;fixtureBootSec=123;fixtureBootUsec=4;fixtureUUIDReads=fixtureFlipAt=0;fixtureUUIDFailure=NO;
    disk=[NSMutableDictionary dictionary];knobs=[@{knob:@2,@"kern.memorystatus_freeze_pages_min":@100,
        @"kern.memorystatus_freeze_private_shared_pages_ratio":@50,@"kern.memorystatus_swap_all_apps":@1} mutableCopy];
    keyboardFixture=keyboardBadInfo=keyboardNoApplication=keyboardCancelPending=keyboardVersionChange=NO;
    keyboardPIDChange=keyboardFailedSubmit=NO;keyboardPriority=0;keyboardPathReads=0;
    root=supported=requireDaemon=YES;probeDenied=probeWide=NO;
    cancelAfterPending=denyAfterPending=wideAfterPending=readAfterPending=denyAfterSubmit=NO;
    canceled=daemonBusy=mutationBusy=badQuiesce=badIntent=changeAfterPending=failRead=failNative=NO;
    writes=settingsWrites=knobWrites=ordinaryWrites=enableCalls=clearCalls=procReads=lists=0;
    capacityLive=(STSIObservation){0};capacityLive.configAddress=STSI_CONFIG;
    capacityLive.activeAddress=STSI_ACTIVE;capacityLive.configRaw=5;capacityLive.active=1;capacityLive.segmentBytes=65536;
    capacityReads=capacityWrites=capacityFailReadAt=capacitySaveCalls=capacityFailSaveAt=0;
    capacityCancelPending=capacityChangePending=capacityLateFailure=NO;inputMtime=124;inputGeneration=1;
    daemonCalls=mutationCalls=closes=unlockedWrites=backupAttempts=failBackupAt=0;
    put(ST_SETTINGS_LEAF,@{@"tuning_enabled":@YES,@"core_tuning_selected":@YES,@"swap_all_apps":@YES});put(ST_PROTECT_LEAF,@[bundle]);
}
static void released(void) {
    T(!daemonHeld&&!mutationHeld,"leases-released");T(!STPolicyRuntimeRestoreOnly(),"restore-scope-released");
    T(!STPolicyWriteAllowed(NULL),"write-scope-released");T(!unlockedWrites,"writes-under-leases");
    T(!settingsWrites,"no-settings-write");
}
static void testMissing(void) {
    reset();NSData *settings=disk[ST_SETTINGS_LEAF],*selected=disk[ST_PROTECT_LEAF];
    T(STRuntimeRestore(NO)==EX_OK,"missing-ok");NSDictionary *j=object(ST_BACKUP_LEAF);
    T([j[@"quiesced"] boolValue],"missing-quiesced");
    T(![j[@"knobs"] count]&&![j[@"protectionRecords"] count],"missing-no-invented-records");
    T(!knobWrites&&!ordinaryWrites&&!enableCalls&&!clearCalls&&!lists,"missing-no-kernel-writes");
    T([settings isEqual:disk[ST_SETTINGS_LEAF]]&&[selected isEqual:disk[ST_PROTECT_LEAF]],"missing-input-bytes");
    T([object(ST_STATUS_LEAF)[@"state"] isEqual:@"quiesced"],"missing-quiesced-status");
    NSDictionary *status=object(ST_STATUS_LEAF);
    T(STPathsStrictBoolean(status[@"recovery"][@"remainingCapacity"])&&![status[@"recovery"][@"remainingCapacity"] boolValue],"recovery-capacity-empty-cfboolean");
    T(STPathsStrictBoolean(status[@"lifecycle"][@"remainingCapacity"])&&![status[@"lifecycle"][@"remainingCapacity"] boolValue],"lifecycle-capacity-empty-cfboolean");
    T(daemonCalls==1&&mutationCalls==1&&closes==2,"missing-real-wrapper-lock-flow");released();
}
static void testMaster(void) {
    reset();put(ST_BACKUP_LEAF,journal(YES,@"active",NO,NO));
    NSData *settings=disk[ST_SETTINGS_LEAF],*selected=disk[ST_PROTECT_LEAF];
    int rc=STRuntimeRestore(NO);
    T(rc==EX_OK,"master-on-ok");T(knobWrites==1&&[knobs[knob] intValue]==6&&clearCalls==1,"master-on-restored");
    T(!badQuiesce,"master-on-quiesced-before-submit");T(!badIntent,"master-on-durable-intent-before-submit");
    T(!ordinaryWrites&&!enableCalls&&!lists,"master-on-only-undo");
    NSDictionary *j=object(ST_BACKUP_LEAF),*s=object(ST_STATUS_LEAF);
    T([j[@"quiesced"] boolValue]&&![j[@"knobs"] count]&&![j[@"protectionRecords"] count],"master-on-drained");
    T([s[@"state"] isEqual:@"quiesced"]&&[s[@"tuningEnabled"] boolValue],"master-on-receipt-preserves-optin");
    T(STPathsStrictBoolean(s[@"tuningEnabled"]),"master-on-optin-is-cfboolean");
    T([settings isEqual:disk[ST_SETTINGS_LEAF]]&&[selected isEqual:disk[ST_PROTECT_LEAF]],"master-on-preserves-input-bytes");
    T(STPolicyTuningEnabled(),"master-on-still-enabled-setting");released();
}
static void testRestoreLock(void) {
    reset();put(ST_BACKUP_LEAF,journal(YES,@"active",NO,NO));NSData *old=disk[ST_BACKUP_LEAF];daemonBusy=YES;
    T(STRuntimeRestore(NO)==EX_TEMPFAIL,"restore-lock-refused");
    T(mutationCalls==0&&writes==0&&knobWrites==0&&clearCalls==0,"restore-lock-no-side-effects");
    T([old isEqual:disk[ST_BACKUP_LEAF]],"restore-lock-journal-intact");released();
    reset();mutationBusy=YES;T(STRuntimeRestore(NO)==EX_TEMPFAIL,"restore-mutation-lock-refused");
    T(!writes&&closes==1,"restore-mutation-lock-unwinds-daemon");released();
}
static void testSettingsChange(void) {
    reset();put(ST_BACKUP_LEAF,journal(YES,@"active",NO,NO));changeAfterPending=YES;
    int rc=STRuntimeRestore(NO);
    T(!knobWrites&&!clearCalls&&!enableCalls&&!ordinaryWrites,"settings-no-submit");
    T(rc!=EX_OK,"settings-change-nonzero");NSDictionary *j=object(ST_BACKUP_LEAF);
    T([j[@"quiesced"] boolValue]&&[j[@"knobs"][knob][@"state"] isEqual:@"readback_verified"]&&
      [j[@"knobs"][knob][@"after"] intValue]==2,"settings-change-keeps-prior-record");
    T([j[@"protectionRecords"] count]==1,"settings-change-keeps-protection");released();
}
static void testUnknown(void) {
    for(NSString *state in @[@"pending",@"write_failed_no_retry",@"readback_unconfirmed"]) {
        reset();NSMutableDictionary *j=journal(YES,nil,NO,NO);
        j[@"knobs"]=@{knob:@{@"before":@6,@"after":@2,@"state":state}};put(ST_BACKUP_LEAF,j);
        int rc=STRuntimeRestore(NO);T(!knobWrites,"unknown-no-replay");T(rc!=EX_OK,"unknown-nonzero");
        NSDictionary *first=object(ST_BACKUP_LEAF);
        T([first[@"knobs"] isEqual:j[@"knobs"]]&&[first[@"quiesced"] boolValue],"unknown-retained");
        T(STRuntimeRestore(NO)!=EX_OK&&!knobWrites,"unknown-second-call-no-replay");released();
    }
    reset();failNative=YES;put(ST_BACKUP_LEAF,journal(YES,nil,NO,NO));
    T(STRuntimeRestore(NO)!=EX_OK&&knobWrites==1,"native-failure-recorded");failNative=NO;
    T(STRuntimeRestore(NO)!=EX_OK&&knobWrites==1,"native-failure-not-retried");released();
}
static void testMalformed(void) {
    reset();NSMutableDictionary *bad=journal(NO,nil,NO,NO);bad[@"boot"]=@{@"seconds":@YES,@"microseconds":@4};
    NSArray *badValues=@[bad,@{@"schema":@5},@{@"schema":@77},@[]];
    for(id value in badValues) {
        reset();put(ST_BACKUP_LEAF,value);NSData *old=disk[ST_BACKUP_LEAF];
        T(STRuntimeRestore(NO)==EX_DATAERR,"malformed-exit");
        T([old isEqual:disk[ST_BACKUP_LEAF]]&&!writes&&!knobWrites&&!clearCalls,"malformed-retain-bytes");released();
    }
    reset();disk[ST_BACKUP_LEAF]=[@"not a plist" dataUsingEncoding:NSUTF8StringEncoding];NSData *old=disk[ST_BACKUP_LEAF];
    T(STRuntimeRestore(NO)==EX_DATAERR,"corrupt-plist-exit");T(!writes&&[old isEqual:disk[ST_BACKUP_LEAF]],"corrupt-plist-retained");released();
    reset();put(ST_BACKUP_LEAF,@{@"schema":@3});old=disk[ST_BACKUP_LEAF];
    T(STRuntimeRestore(NO)==EX_TEMPFAIL&&!writes&&[old isEqual:disk[ST_BACKUP_LEAF]],"legacy-transaction-retained");released();
}
static void testPriorBoot(void) {
    reset();NSDictionary *old=journal(YES,@"active",YES,NO);put(ST_BACKUP_LEAF,old);
    int rc=STRuntimeRestore(NO);T(!knobWrites&&!ordinaryWrites&&!clearCalls&&!enableCalls&&!procReads,"prior-boot-no-submit");
    T(rc==EX_OK,"prior-boot-ok");NSDictionary *j=object(ST_BACKUP_LEAF);
    T(([j[@"priorSnapshot"] isEqual:old]&&[j[@"boot"] isEqual:@{@"seconds":@123,@"microseconds":@4,@"sessionUUID":bootNow}]),"prior-boot-evidence-archived");
    T(![j[@"knobs"] count]&&![j[@"protectionRecords"] count]&&[j[@"quiesced"] boolValue],"prior-boot-clean-current");released();
}
static void testResidual(void) {
    for(NSString *phase in @[@"enable-failed",@"not-submitted",@"pending-disable",@"uncertain-disable",@"disable-failed"]) {
        reset();put(ST_BACKUP_LEAF,journal(NO,phase,NO,NO));int rc=STRuntimeRestore(NO);
        T(rc!=EX_OK,"residual-not-success");T(!clearCalls&&!enableCalls,"residual-no-replay");
        NSDictionary *j=object(ST_BACKUP_LEAF),*s=object(ST_STATUS_LEAF);
        T([j[@"protectionRecords"] count]==1&&[j[@"quiesced"] boolValue],"residual-retain-record");
        T([s[@"state"] isEqual:@"partial"]&&[s[@"lifecycle"][@"remainingProtection"] intValue]==1,"residual-honest-receipt");
        T(STRuntimeRestore(NO)!=EX_OK&&!clearCalls,"residual-second-call-no-replay");released();
    }
}
static void testQuiesced(void) {
    for(NSNumber *protectionOnly in @[@NO,@YES]) {
        reset();put(ST_BACKUP_LEAF,journal(NO,nil,NO,YES));NSData *old=disk[ST_BACKUP_LEAF];requireDaemon=NO;
        T(STRuntimeApply(NO,protectionOnly.boolValue)==EX_TEMPFAIL,"quiesced-apply-refused");
        T(!writes&&!ordinaryWrites&&!knobWrites&&!clearCalls&&!enableCalls&&!lists,"quiesced-no-work");
        T([old isEqual:disk[ST_BACKUP_LEAF]],"quiesced-evidence-intact");released();
    }
}
static void testResumePending(void) {
    for(NSNumber *kind in @[@0,@1]) {
        reset();put(ST_BACKUP_LEAF,journal(kind.intValue==0,kind.intValue?@"active":nil,NO,YES));NSData *old=disk[ST_BACKUP_LEAF];
        T(STRuntimeResume()==EX_TEMPFAIL,"resume-pending-refused");
        T(!writes&&[old isEqual:disk[ST_BACKUP_LEAF]],"resume-pending-retained");released();
    }
}
static void testResumeLock(void) {
    reset();put(ST_BACKUP_LEAF,journal(NO,nil,NO,YES));NSData *old=disk[ST_BACKUP_LEAF];mutationBusy=YES;
    T(STRuntimeResume()==EX_TEMPFAIL,"resume-mutation-lock");
    T(!writes&&closes==1&&[old isEqual:disk[ST_BACKUP_LEAF]],"resume-lock-no-write");released();
    reset();daemonBusy=YES;T(STRuntimeResume()==EX_TEMPFAIL,"resume-daemon-lock");T(!mutationCalls&&!writes,"resume-daemon-lock-no-work");released();
}
static void testResumeClean(void) {
    reset();T(STRuntimeResume()==EX_OK&&!writes,"resume-missing-no-write");released();
    for(NSNumber *prior in @[@NO,@YES]) {
        reset();NSMutableDictionary *old=journal(prior.boolValue,prior.boolValue?@"active":nil,prior.boolValue,YES);
        put(ST_BACKUP_LEAF,old);[old removeObjectForKey:@"quiesced"];
        T(STRuntimeResume()==EX_OK,"resume-clean-ok");T([object(ST_BACKUP_LEAF) isEqual:old],"resume-only-clears-quiesced");
        T(writes==1&&!knobWrites&&!clearCalls&&!enableCalls,"resume-no-kernel-writes");released();
    }
    reset();put(ST_BACKUP_LEAF,@{@"schema":@5});NSData *old=disk[ST_BACKUP_LEAF];
    T(STRuntimeResume()==EX_DATAERR&&!writes&&[old isEqual:disk[ST_BACKUP_LEAF]],"resume-malformed-retained");released();
}
static void testGate(void) {
    reset();NSDictionary *settings=object(ST_SETTINGS_LEAF);
    T(STPolicyBeginRuntimeRestore(NO,settings,NULL),"restore-scope-begins");
    T(STPolicyRuntimeRestoreOnly()&&STPolicyWriteAllowed(NULL),"restore-scope-bound");
    T(STBandGate(YES,bundle)==EPERM,"restore-gate-enable");
    T(STBandGate(NO,bundle)==0,"restore-gate-clear");
    put(ST_SETTINGS_LEAF,@{@"tuning_enabled":@YES,@"core_tuning_selected":@YES,@"swap_all_apps":@NO});
    T(!STPolicyWriteAllowed(NULL)&&STBandGate(NO,bundle)!=0,"restore-gate-change-withdraws");
    STPolicyEndMutation();T(!STPolicyRuntimeRestoreOnly(),"restore-scope-cleared");released();
}
static void testDry(void) {
    reset();put(ST_BACKUP_LEAF,journal(YES,@"active",NO,NO));NSData *old=disk[ST_BACKUP_LEAF];
    int rc=STRuntimeRestore(YES);T(rc!=EX_OK,"dry-unresolved-not-success");
    T(!writes&&!knobWrites&&!ordinaryWrites&&!clearCalls&&!enableCalls,"dry-no-writes");
    T(!daemonCalls&&!mutationCalls&&[old isEqual:disk[ST_BACKUP_LEAF]],"dry-no-lock-or-save");released();
}
static void testRefusals(void) {
    reset();root=NO;T(STRuntimeRestore(NO)==EX_NOPERM&&STRuntimeResume()==EX_NOPERM,"nonroot-refused");T(!daemonCalls&&!writes,"nonroot-no-work");released();
    reset();supported=NO;T(STRuntimeRestore(NO)==EX_NOPERM&&STRuntimeResume()==EX_NOPERM,"unsupported-refused");T(!daemonCalls&&!writes,"unsupported-no-work");released();
    reset();canceled=YES;T(STRuntimeRestore(NO)!=EX_OK&&STRuntimeResume()==EX_NOPERM,"cancel-refused");T(!writes&&!knobWrites&&!clearCalls,"cancel-no-write");released();
    reset();failRead=YES;T(STRuntimeRestore(NO)==EX_DATAERR,"read-error-not-missing");T(!writes,"read-error-no-write");released();
}
static void testSaveFailure(void) {
    reset();put(ST_BACKUP_LEAF,journal(YES,@"active",NO,NO));NSData *old=disk[ST_BACKUP_LEAF];failBackupAt=1;
    T(STRuntimeRestore(NO)==EX_IOERR,"quiesce-save-failure");
    T(!writes&&!knobWrites&&!clearCalls&&[old isEqual:disk[ST_BACKUP_LEAF]],"quiesce-save-before-submit");released();
    reset();put(ST_BACKUP_LEAF,journal(YES,nil,NO,NO));failBackupAt=2;
    T(STRuntimeRestore(NO)!=EX_OK&&!knobWrites,"intent-save-failure-no-submit");released();
}
static void testAlreadyRestored(void) {
    reset();knobs[knob]=@6;NSMutableDictionary *j=journal(YES,nil,NO,NO);
    j[@"knobs"]=@{knob:@{@"before":@6,@"after":@2,@"state":@"pending"}};put(ST_BACKUP_LEAF,j);
    T(STRuntimeRestore(NO)==EX_OK,"already-restored-ok");T(!knobWrites&&![object(ST_BACKUP_LEAF)[@"knobs"] count],"already-restored-no-replay");released();
}
static void ordinaryInputs(void) {
    reset();requireDaemon=NO;put(ST_PROTECT_LEAF,@[]);
    for(size_t i=0;i<ST_SMOOTH_DEFAULT_COUNT;i++)knobs[@(STSmoothDefaults[i].key)]=@(STSmoothDefaults[i].value);
    knobs[@"kern.memorystatus_freeze_max_candidate_band"]=@2;knobs[knob]=@6;
    put(ST_SETTINGS_LEAF,@{@"tuning_enabled":@YES,@"core_tuning_selected":@YES,@"swap_all_apps":@YES,
        @"targets":@{@"kern.memorystatus_freeze_max_candidate_band":@2}});
}
static void testOrdinary(void) {
    ordinaryInputs();
    T(STRuntimeApply(NO,NO)==EX_OK,"ordinary-still-works");
    T(ordinaryWrites==1&&[knobs[knob] intValue]==0&&!knobWrites,"ordinary-not-restore");
    T(![object(ST_BACKUP_LEAF)[@"quiesced"] boolValue]&&[object(ST_STATUS_LEAF)[@"state"] isEqual:@"applied"],"ordinary-not-quiesced");released();
}
static void testReceipt(void) {
    ordinaryInputs();
    T(STRuntimeApply(NO,NO)==EX_OK,"receipt-ordinary-setup");
    T([STRuntimeStatus()[@"state"] isEqual:@"applied"],"receipt-ordinary-current");
    NSMutableDictionary *j=[object(ST_BACKUP_LEAF) mutableCopy];j[@"quiesced"]=@YES;put(ST_BACKUP_LEAF,j);
    T([STRuntimeStatus()[@"state"] isEqual:@"not_applied"],"receipt-stale-apply-rejected");
    requireDaemon=YES;T(STRuntimeRestore(NO)==EX_OK,"receipt-restore-setup");
    T([STRuntimeStatus()[@"state"] isEqual:@"quiesced"],"receipt-restored-current");
    // Keep the original lifecycle gate independently covered for legacy receipts
    // that predate the new recovery binding; no original assertion is removed.
    NSMutableDictionary *legacyReceipt=[object(ST_STATUS_LEAF) mutableCopy];[legacyReceipt removeObjectForKey:@"recovery"];put(ST_STATUS_LEAF,legacyReceipt);
    put(ST_BACKUP_LEAF,journal(YES,nil,NO,YES));
    T([STRuntimeStatus()[@"state"] isEqual:@"not_applied"],"receipt-stale-restore-rejected");released();
}
#include "test_core_runtime_cases.inc"
#include "test_capacity_runtime_cases.inc"
#include "test_service_mutant_cases.inc"
#include "legacy0621_band_validation.inc"
#include "test_keyboard_runtime_cases.inc"
#include "test_boot_runtime_cases.inc"
struct Case {const char *name;void (*run)(void);};
static const struct Case scenarios[]={
    { "missing", testMissing }, { "master-on", testMaster },
    { "restore-lock", testRestoreLock }, { "settings-change", testSettingsChange },
    { "unknown", testUnknown }, { "malformed", testMalformed },
    { "prior-boot", testPriorBoot }, { "residual", testResidual },
    { "quiesced", testQuiesced }, { "resume-pending", testResumePending },
    { "resume-lock", testResumeLock }, { "resume-clean", testResumeClean },
    { "gate", testGate }, { "dry", testDry }, { "refusals", testRefusals },
    { "save-failure", testSaveFailure }, { "already-restored", testAlreadyRestored },
    { "ordinary", testOrdinary }, { "receipt", testReceipt },
    { "core-original", testCoreOriginal }, { "core-override", testCoreOverride },
    { "core-unknown", testCoreUnknown }, { "core-external", testCoreExternal },
    { "core-invalid", testCoreInvalid }, { "core-missing", testCoreMissing },
    { "core-cancel", testCoreCancel }, { "core-refusal", testCoreRefusal },
    { "core-swap", testCoreSwap }, { "core-tick", testCoreTick },
    { "core-policy", testCorePolicyReceipt },
    { "core-retarget-cancel", testCoreRetargetCancel },
    { "core-retarget-unknown", testCoreRetargetUnknown },
    { "core-target-name", testCoreTargetNameCollision },
    { "core-typed-input", testCoreTypedInput },
    { "core-probe-failures", testCoreProbeFailures },
    { "core-retarget-save", testCoreRetargetSaveFailure },
    { "capacity-grow", testCapacityGrow }, { "capacity-decrease", testCapacityDecreaseRestore },
    { "capacity-unknown", testCapacityUnknown }, { "capacity-cancel", testCapacityCancel },
    { "capacity-persistence", testCapacityPersistence }, { "capacity-malformed", testCapacityMalformed },
    { "capacity-fresh", testCapacityFreshReceipt }, { "capacity-permission", testCapacityPermission },
    { "restore-dispatch", testRestoreDispatch },
    { "keyboard-default", testKeyboardDefault }, { "keyboard-apply", testKeyboardApply },
    { "keyboard-bad-identity", testKeyboardBadIdentity }, { "keyboard-identity-race", testKeyboardIdentityRace },
    { "keyboard-cancel", testKeyboardCancel }, { "keyboard-save-failed", testKeyboardSaveFailure },
    { "keyboard-mixed-restore", testKeyboardMixedRestore }, { "keyboard-unknown", testKeyboardUnknown },
    { "keyboard-off", testKeyboardNormalOff }, { "keyboard-selection-off", testKeyboardSelectionOff },
    { "keyboard-time", testKeyboardTimes }, { "keyboard-settings", testKeyboardSettings },
    { "boot-clock", testBootClock }, { "boot-pending", testBootPending },
    { "boot-other", testBootOther }, { "boot-read-error", testBootReadError },
    { "boot-read-race", testBootReadRace }, { "boot-module-race", testBootModuleRace },
    { "boot-legacy-hold", testBootLegacyHold }, { "boot-legacy-save", testBootLegacySave },
    { "boot-legacy-cancel", testBootLegacyCancel }, { "boot-legacy-resume", testBootLegacyResume },
    { "boot-legacy-rollover", testBootLegacyRollover }, { "boot-archive-failure", testBootArchiveFailure },
    { "boot-invalid", testBootInvalid },
    { "core-default-skip", testCoreDefaultSkip }, { "core-skip-failures", testCoreSkipFailures },
    { "core-skip-tick", testCoreSkipTick }
};
#include "test_diagnostic_runtime_cases.inc"
int main(int argc,const char **argv) {@autoreleasepool {
    if(argc==2&&!strncmp(argv[1],"diag-",5))return diagnosticCommand(argv[1]);
    for(size_t i=0;i<sizeof(scenarios)/sizeof(scenarios[0]);i++) {
        if(argc==2&&strcmp(argv[1],scenarios[i].name))continue;
        printf("SERVICE_RUNTIME_CASE_BEGIN %s\n",scenarios[i].name);fflush(stdout);
        scenarios[i].run();cases++;
        printf("SERVICE_RUNTIME_CASE_PASS %s\n",scenarios[i].name);fflush(stdout);
    }
    T(cases>0&&argc<=2,"scenario-selected");
    printf("SERVICE_RUNTIME_PASS %u scenarios %u assertions REAL_PRODUCTION_FAKE_EXTERNAL_IO\n",cases,checks);
    return 0;
}}
