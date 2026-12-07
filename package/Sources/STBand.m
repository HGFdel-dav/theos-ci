// SPDX-License-Identifier: MIT
// Copyright (c) 2026 OwnGoal Studio

#import "STBand.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

// This bootstrap ships neither libproc.h nor kern_memorystatus.h, so the few
// calls needed are declared here rather than guessed from a header that is not
// on the device. All of them live in libSystem.
extern int proc_listallpids(void *buffer, int buffersize);
extern int proc_pidpath(int pid, void *buffer, uint32_t buffersize);
extern int memorystatus_control(uint32_t command, int32_t pid, uint32_t flags,
                                void *buffer, size_t buffersize);

#import "STPaths.h"
#import "STPolicy.h"
#import "STSafetyCore.h"
#import "STBandCore.h"
#import "STLocalRepairCore.h"
#import "STBandPathCore.h"
#import "STKeyboard.h"
#import "STMutations.h"
#include <sys/sysctl.h>
extern int proc_pidinfo(int pid,int flavor,uint64_t arg,void *buffer,int buffersize);

BOOL STBandSupported(void) {
    // Scope support, not proof of entitlement/MAC/sandbox permission.
    return STPolicyTargetSupported(NULL);
}
int STBandSet(pid_t pid,uint32_t band) {
    (void)pid;(void)band;return ENOTSUP;
}
int STBandQuery(pid_t pid,STPriorityEntry *entry) {
    if(pid<=0||!entry||!STPolicyTargetSupported(NULL))return EINVAL;
    STPriorityEntry value={0};errno=0;
    int bytes=memorystatus_control(1,pid,0,&value,sizeof(value));
    if(bytes!=(int)sizeof(value)||value.pid!=pid||value.priority<0||value.priority>ST_PRIORITY_MAX)
        return bytes<0?(errno?:EIO):EPROTO;
    *entry=value;return 0;
}
NSString *STBandBundleIdentifierForPid(pid_t pid) {
    char path[4096];
    memset(path, 0, sizeof(path));
    if (proc_pidpath(pid, path, sizeof(path)) <= 0) {
        return nil;
    }
    return STBandBundleIdentifierForExecutable(@(path));
}

// Read from the bundle's Info.plist rather than NSBundle: the watcher asks for
// every process on every pass, and NSBundle would keep one object (and its
// parsed plist) alive per app it ever saw.
NSString *STBandBundleIdentifierForExecutable(NSString *executable) {
    NSString *bundlePath = executable.stringByDeletingLastPathComponent;
    if (bundlePath.length == 0) {
        return nil;
    }
    NSString *plistPath = [bundlePath stringByAppendingPathComponent:@"Info.plist"];
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:plistPath];
    NSString *identifier = info[@"CFBundleIdentifier"];
    return [identifier isKindOfClass:NSString.class] && identifier.length
        ? identifier
        : nil;
}

NSArray<NSString *> *STBandProtectedIdentifiers(void) {
    id object=STPathsReadObject(ST_PROTECT_LEAF,NULL);
    return [object isKindOfClass:NSArray.class]?object:@[];
}
static BOOL STBandChange(NSString *identifier,BOOL add,NSString **error) {
    NSError *failure=nil;BOOL changed=NO;
    BOOL ok=STPathsUpdateObject(ST_PROTECT_LEAF,^id(id current){
        NSMutableArray *items=[current isKindOfClass:NSArray.class]?[current mutableCopy]:[NSMutableArray array];
        if(add){if(![items containsObject:identifier])[items addObject:identifier];}
        else [items removeObject:identifier];
        return [items sortedArrayUsingSelector:@selector(compare:)];
    },&changed,&failure);
    if(!ok&&error)*error=failure.localizedDescription?:@"cannot safely save protected list";
    return ok;
}
// A bundle identifier is one token: no whitespace, no slash, and short enough
// for every place that stores it. A path typed by mistake is refused instead of
// being written into a list the daemon then compares against real ids.
static NSString *STBandCleanIdentifier(NSString *text) {
    NSString *identifier = [text
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (identifier.length == 0 || identifier.length > 255) {
        return nil;
    }
    static NSCharacterSet *forbidden;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        forbidden = [NSCharacterSet characterSetWithCharactersInString:@"/\\ \t\r\n"];
    });
    if ([identifier rangeOfCharacterFromSet:forbidden].location != NSNotFound) {
        return nil;
    }
    return identifier;
}

BOOL STBandAddProtected(NSString *bundleIdentifier, NSString **error) {
    NSString *identifier = STBandCleanIdentifier(bundleIdentifier);
    if (!identifier) {
        if (error) {
            *error = @"a bundle identifier is required (no spaces or slashes)";
        }
        return NO;
    }
    return STBandChange(identifier,YES,error);
}

BOOL STBandRemoveProtected(NSString *bundleIdentifier, NSString **error) {
    // Removal accepts what is in the file even when it is not a clean
    // identifier, so an entry written by an earlier build can still be deleted.
    NSString *identifier = STBandCleanIdentifier(bundleIdentifier);
    if (!identifier) {
        identifier = [bundleIdentifier
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    }
    if (identifier.length == 0) {
        if (error) {
            *error = @"a bundle identifier is required";
        }
        return NO;
    }
    return STBandChange(identifier,NO,error);
}

int STBandEnforceProtected(uint32_t band,int *failed) {
    (void)band;
    if(failed)*failed=(int)STBandProtectedIdentifiers().count;
    return 0; // Legacy raw-band entry has no journal and remains unavailable.
}

#pragma mark - bounded elevated-inactive reconciliation
static NSString *STBandBoot(void) {
    struct timeval t={0};size_t n=sizeof(t);
    if(sysctlbyname("kern.boottime",&t,&n,NULL,0)||n!=sizeof(t)||t.tv_sec<=0||t.tv_usec<0||t.tv_usec>=1000000)return nil;
    return [NSString stringWithFormat:@"%lld:%d",(long long)t.tv_sec,(int)t.tv_usec];
}
static int STBandBSD(pid_t pid,STMProcBSDInfo *v) {
    memset(v,0,sizeof(*v));errno=0;
    int n=proc_pidinfo(pid,STM_PID_BSD_INFO,0,v,sizeof(*v));
    if(n!=(int)sizeof(*v))return errno?:EPROTO;
    return v->pid==(uint32_t)pid&&v->startSeconds>0&&v->startMicros<1000000?0:EPROTO;
}
static int STBandPath(pid_t pid,NSString **out) {
    char path[STM_MAX_PID_PATH]={0};errno=0;int n=proc_pidpath(pid,path,sizeof(path));
    if(n<=0)return errno?:EIO;
    if(n>=(int)sizeof(path)||path[0]!='/'||path[n]!=0||strlen(path)!=(size_t)n)return EPROTO;
    *out=[NSString stringWithUTF8String:path];return *out?0:EPROTO;
}
static BOOL STBandMainPath(NSString *path) {
    // Classify only; never rewrite proc_pidpath bytes used by STBandSame,
    // Info.plist validation, journal identity or the final submission recheck.
    const char *bytes=path.UTF8String;
    if(!bytes||[path lengthOfBytesUsingEncoding:NSUTF8StringEncoding]!=strlen(bytes))return NO;
    return STBPClassify(path.UTF8String)==STBPMain;
}
static NSDictionary *STBandInfo(NSString *path) {
    return [NSDictionary dictionaryWithContentsOfFile:[path.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"Info.plist"]];
}
static BOOL STBandMainInfo(NSString *path,NSDictionary *info) {
    NSString *bundle=info[@"CFBundleIdentifier"];
    return STBandMainPath(path)&&[bundle isKindOfClass:NSString.class]&&bundle.length&&
        ![bundle hasPrefix:@"com.apple."]&&[info[@"CFBundlePackageType"] isEqual:@"APPL"]&&
        [info[@"CFBundleExecutable"] isEqual:path.lastPathComponent]&&!info[@"NSExtension"];
}
static NSDictionary *STBandKeyboardIdentity(NSString *path) {
    NSDictionary *parts=STKPathParts(path);if(!parts)return nil;
    // STBandInfo removes the last component. A synthetic child selects the
    // parent Info only; it is never used as a PID/executable identity.
    NSDictionary *parent=STBandInfo([parts[@"parentDirectory"] stringByAppendingPathComponent:@".st-info-child"]);
    return STKIdentity(path,parent,STBandInfo(path));
}
static BOOL STBandIsKeyboard(NSDictionary *identity) {
    return [identity[@"origin"] isEqual:@"stkeyboard-v1"]||identity[@"keyboardIdentity"]!=nil;
}
static BOOL STBandChosen(NSDictionary *identity,NSSet *main,NSDictionary *settings) {
    if(!STBandIsKeyboard(identity))return [main containsObject:identity[@"bundleIdentifier"]];
    NSDictionary *key=identity[@"keyboardIdentity"];
    return STKEnabled(settings)&&STKSelected(settings,key[@"parentIdentifier"],key[@"extensionIdentifier"]);
}
static STMProcBSDInfo STBandBirth(NSDictionary *d) {
    STMProcBSDInfo b={0};b.pid=[d[@"pid"] unsignedIntValue];b.startSeconds=[d[@"birthSec"] unsignedLongLongValue];b.startMicros=[d[@"birthUSec"] unsignedLongLongValue];return b;
}
static BOOL STBandSame(NSDictionary *a,NSDictionary *b) {
    return a&&b&&STMProcessIdentity(STBandBirth(a),STBandBirth(b))&&
        [a[@"executable"] isEqual:b[@"executable"]]&&[a[@"bundleIdentifier"] isEqual:b[@"bundleIdentifier"]]&&[a[@"boot"] isEqual:b[@"boot"]]&&
        ((!STBandIsKeyboard(a)&&!STBandIsKeyboard(b))||
         (STBandIsKeyboard(a)&&STBandIsKeyboard(b)&&[a[@"keyboardIdentity"] isEqual:b[@"keyboardIdentity"]]));
}
// Only BSD identity, executable/Info.plist and one PID's priority; no task ports
// or VM-region walk. ESRCH means BSD confirmed exit, not a missing jetsam entry.
static int STBandRead(pid_t pid,NSString *boot,NSDictionary **out) {
    *out=nil;STMProcBSDInfo a={0},b={0};int error=STBandBSD(pid,&a);if(error)return error;
    NSString *path=nil,*again=nil;error=STBandPath(pid,&path);if(error)return error==ESRCH?EAGAIN:error;
    NSDictionary *info=STBandInfo(path);NSString *bundle=info[@"CFBundleIdentifier"];
    BOOL keyboardPath=STKPathParts(path)!=nil;
    NSDictionary *keyboard=keyboardPath?STBandKeyboardIdentity(path):nil;
    if(keyboardPath&&!keyboard)return EPROTO;
    if(![bundle isKindOfClass:NSString.class]||!bundle.length)return EPROTO;
    STPriorityEntry entry={0};int query=STBandQuery(pid,&entry);
    error=STBandBSD(pid,&b);if(error)return error;
    if(!STMProcessIdentity(a,b))return ESTALE;
    error=STBandPath(pid,&again);if(error)return error==ESRCH?EAGAIN:error;
    NSDictionary *infoAgain=STBandInfo(again);
    NSDictionary *keyboardAgain=keyboardPath?STBandKeyboardIdentity(again):nil;
    if(![path isEqual:again]||![bundle isEqual:infoAgain[@"CFBundleIdentifier"]]||
       (keyboardPath&&(![keyboard isEqual:keyboardAgain]||![bundle isEqual:keyboard[@"extensionIdentifier"]])))return ESTALE;
    BOOL application=(b.flags&STB_APPLICATION)!=0;
    BOOL third=(STBandMainPath(path)||keyboardPath)&&![bundle hasPrefix:@"com.apple."]&&a.uid==501&&a.ruid==501&&b.uid==501&&b.ruid==501&&
        (b.flags&STB_APPLICATION)&&!(b.flags&(STB_APPLEDAEMON|STB_INEXIT));
    if(keyboardPath&&(!(a.flags&STB_APPLICATION)||(a.flags&(STB_APPLEDAEMON|STB_INEXIT))))third=NO;
    NSMutableDictionary *snapshot=[@{@"pid":@(pid),@"birthSec":@(b.startSeconds),@"birthUSec":@(b.startMicros),
        @"executable":path,@"bundleIdentifier":bundle,@"boot":boot,@"thirdParty":@(third),
        @"mainApp":@(STBandMainInfo(path,info)&&STBandMainInfo(again,infoAgain)),
        @"application":@(application),@"kind":@(keyboardPath?STBKindKeyboard:STBKindMain),
        @"priority":@(query?-1:entry.priority),@"publicState":@(query?0:entry.state)} mutableCopy];
    if(keyboard)snapshot[@"keyboardIdentity"]=keyboard;
    *out=[snapshot copy];
    return query==ESRCH?EAGAIN:query;
}
static STBPhase STBandPhase(NSString *phase) {
    NSArray *names=@[@"new",@"active",@"pending-enable",@"uncertain-enable",@"enable-failed",@"not-submitted",@"pending-disable",@"uncertain-disable",@"disable-failed"];
    NSUInteger i=[names indexOfObject:phase];return i==NSNotFound?STBNew:(STBPhase)i;
}
static NSString *STBandPhaseName(STBPhase phase) {
    return @[@"new",@"active",@"pending-enable",@"uncertain-enable",@"enable-failed",@"not-submitted",@"pending-disable",@"uncertain-disable",@"disable-failed"][(NSUInteger)phase];
}
static NSDictionary *STBandRecord(NSDictionary *identity,STBPhase phase,int error) {
    BOOL keyboard=STBandIsKeyboard(identity);
    NSMutableDictionary *record=[@{@"schema":keyboard?@2:@1,@"origin":keyboard?@"stkeyboard-v1":@"stband-v1",@"pid":identity[@"pid"],@"birthSec":identity[@"birthSec"],
        @"birthUSec":identity[@"birthUSec"],@"executable":identity[@"executable"],@"bundleIdentifier":identity[@"bundleIdentifier"],
        @"boot":identity[@"boot"],@"phase":STBandPhaseName(phase),@"lastErrno":@(error),@"ownershipNotExclusive":@YES} mutableCopy];
    if(keyboard)record[@"keyboardIdentity"]=identity[@"keyboardIdentity"];
    return [record copy];
}
static BOOL STBandInteger(id n) {
    return [n isKindOfClass:NSNumber.class]&&CFGetTypeID((__bridge CFTypeRef)n)==CFNumberGetTypeID()&&strchr("cCsSiIlLqQ",[n objCType][0]);
}
static NSDictionary *STBandValidRecord(id d) {
    if(![d isKindOfClass:NSDictionary.class])return nil;
    BOOL keyboard=[d[@"origin"] isEqual:@"stkeyboard-v1"];
    if(keyboard) {
        NSDictionary *identity=STKValidatedIdentity(d[@"keyboardIdentity"]);
        if([d count]!=12||!STBandInteger(d[@"schema"])||![d[@"schema"] isEqual:@2]||!identity||
           ![d[@"executable"] isEqual:identity[@"executable"]]||![d[@"bundleIdentifier"] isEqual:identity[@"extensionIdentifier"]]||
           !STKBoolean(d[@"ownershipNotExclusive"])||![d[@"ownershipNotExclusive"] boolValue])return nil;
    } else if(![d[@"origin"] isEqual:@"stband-v1"]||![d[@"schema"] isEqual:@1]||d[@"keyboardIdentity"])return nil;
    for(NSString *key in @[@"pid",@"birthSec",@"birthUSec",@"lastErrno"])if(!STBandInteger(d[key]))return nil;
    if([d[@"pid"] longLongValue]<=0||[d[@"pid"] unsignedLongLongValue]>INT_MAX||[d[@"birthSec"] longLongValue]<=0||
        [d[@"birthUSec"] unsignedLongLongValue]>=1000000||[d[@"lastErrno"] longLongValue]<0||[d[@"lastErrno"] longLongValue]>INT_MAX)return nil;
    for(NSString *key in @[@"executable",@"bundleIdentifier",@"boot",@"phase"])if(![d[key] isKindOfClass:NSString.class]||![d[key] length]||[d[key] length]>4095)return nil;
    if((keyboard?!STKPathParts(d[@"executable"]):!STBandMainPath(d[@"executable"]))||
       [d[@"bundleIdentifier"] hasPrefix:@"com.apple."]||STBandPhase(d[@"phase"])==STBNew)return nil;
    return STBandRecord(d,STBandPhase(d[@"phase"]),[d[@"lastErrno"] intValue]);
}
BOOL STBandValidateRecords(id records) {
    if(![records isKindOfClass:NSArray.class]||[records count]>STB_MAX_RECORDS)return NO;
    NSMutableSet *seen=[NSMutableSet set];
    for(id item in records) {
        NSDictionary *row=STBandValidRecord(item);
        if(!row||[seen containsObject:row[@"pid"]])return NO;
        [seen addObject:row[@"pid"]];
    }
    return YES;
}
static STBInput STBandInput(NSDictionary *record,NSDictionary *snapshot,int error,BOOL selected,BOOL enabled,BOOL capacity) {
    STBInput v={0};v.exists=snapshot!=nil;v.sameIdentity=error!=ESTALE&&(!record||!snapshot||STBandSame(record,snapshot));
    v.thirdParty=[snapshot[@"thirdParty"] boolValue];v.mainApp=[snapshot[@"mainApp"] boolValue];
    v.kind=STBandIsKeyboard(snapshot?:record)?STBKindKeyboard:STBKindMain;
    v.keyboardIdentity=STKValidatedIdentity(snapshot[@"keyboardIdentity"])!=nil;
    v.application=[snapshot[@"application"] boolValue];
    v.target=STBandSupported();v.root=geteuid()==0;v.canceled=STPolicyCanceled();v.master=STPolicyTuningEnabled();
    v.enabled=enabled;v.selected=selected;v.capacity=capacity;v.queryError=error;v.priority=[snapshot[@"priority"] intValue];
    v.state=[snapshot[@"publicState"] unsignedIntValue];v.phase=record?STBandPhase(record[@"phase"]):STBNew;return v;
}
static void STBandNote(NSMutableDictionary *r,pid_t pid,NSString *reason,int error,BOOL failed,BOOL deferred) {
    [r[@"events"] addObject:@{@"pid":@(pid),@"reason":reason,@"errno":@(error)}];
    if(failed)r[@"failed"]=@([r[@"failed"] unsignedIntValue]+1);
    if(deferred)r[@"deferred"]=@([r[@"deferred"] unsignedIntValue]+1);
    if((failed||deferred)&&[r[@"reason"] isEqual:@"reconciled"])r[@"reason"]=reason;
}
static void STBandDiscoverySkip(NSMutableDictionary *r,NSString *reason) {
    NSMutableDictionary *d=r[@"discovery"];if(![d isKindOfClass:NSMutableDictionary.class])return;
    NSMutableDictionary *counts=d[@"skipCounts"];if(![counts isKindOfClass:NSMutableDictionary.class])return;
    NSString *key=[reason isKindOfClass:NSString.class]&&reason.length?reason:@"unknown";
    counts[key]=@([counts[key] unsignedIntegerValue]+1);
}
static void STBandDiscoveryScanned(NSMutableDictionary *r) {
    NSMutableDictionary *d=r[@"discovery"];if([d isKindOfClass:NSMutableDictionary.class])d[@"scanned"]=@([d[@"scanned"] unsignedIntegerValue]+1);
}
static void STBandDiscoveryCandidate(NSMutableDictionary *r) {
    NSMutableDictionary *d=r[@"discovery"];if([d isKindOfClass:NSMutableDictionary.class])d[@"matchedMainCandidates"]=@([d[@"matchedMainCandidates"] unsignedIntegerValue]+1);
}
static NSString *STBandDiscoveryReason(BOOL pathOK,BOOL mainBundlePath,BOOL plistReadable,BOOL identifierValid,
    BOOL selected,BOOL mainApp,BOOL extension) {
    const char *name=STLocalAppSkipReason(pathOK,mainBundlePath,plistReadable,identifierValid,selected,mainApp,extension);
    return [NSString stringWithUTF8String:name]?:@"unknown";
}
static BOOL STBandExtensionPath(NSString *path) {
    for(NSString *part in path.pathComponents)if([part.pathExtension.lowercaseString isEqual:@"appex"])return YES;
    return NO;
}
static BOOL STBandSave(NSMutableArray *records,NSArray *next,STBandPersist persist,NSMutableDictionary *result) {
    BOOL saved=NO;@try{saved=persist&&persist([next copy]);}@catch(NSException *exception){(void)exception;saved=NO;}
    if(!saved){result[@"state"]=@"journal-failed";result[@"reason"]=@"journal-save-failed";result[@"failed"]=@([result[@"failed"] intValue]+1);return NO;}
    [records setArray:next];return YES;
}
static int STBandBaseGate(BOOL enable) {
    if(geteuid()!=0)return EPERM;
    if(!STBandSupported())return ENOTSUP;
    if(STPolicyCanceled())return ECANCELED;
    if(enable&&STPolicyRuntimeRestoreOnly())return EPERM;
    return 0;
}
static int STBandGate(BOOL enable,NSString *bundle) {
    int base=STBandBaseGate(enable);if(base)return base;
    if(enable&&(!STPolicyTuningEnabled()||![STBandProtectedIdentifiers() containsObject:bundle]))return ECANCELED;
    if(!enable&&!STPolicyRuntimeRestoreOnly()&&!STBClearStillRequested(STPolicyTuningEnabled(),[STBandProtectedIdentifiers() containsObject:bundle]))return ECANCELED;
    return STPolicyWriteAllowed(NULL)?0:EPERM;
}
static int STBandIdentityGate(BOOL enable,NSDictionary *identity) {
    if(!STBandIsKeyboard(identity))return STBandGate(enable,identity[@"bundleIdentifier"]);
    int base=STBandBaseGate(enable);if(base)return base;
    NSError *error=nil;id settings=STPathsReadObject(ST_SETTINGS_LEAF,&error);
    if((error&&error.code!=ENOENT)||!STKSettingsValid(settings?:@{}))return EPROTO;
    if(!STKValidatedIdentity(identity[@"keyboardIdentity"]))return EPROTO;
    BOOL selected=STBandChosen(identity,[NSSet set],settings?:@{});
    if(enable&&(!STPolicyTuningEnabled()||!selected))return ECANCELED;
    if(!enable&&!STPolicyRuntimeRestoreOnly()&&STPolicyTuningEnabled()&&selected)return ECANCELED;
    return STPolicyWriteAllowed(NULL)?0:EPERM;
}
static int STBandCheck(void *context,bool enable) {
    NSMutableDictionary *c=(__bridge NSMutableDictionary *)context;
    NSDictionary *expected=c[@"identity"],*snapshot=nil;int e=STBandIdentityGate(enable,expected);if(e)return e;
    e=STBandRead([expected[@"pid"] intValue],c[@"boot"],&snapshot);if(e)return e;
    if(!STBandSame(expected,snapshot))return ESTALE;
    STBInput input=STBandInput(enable?nil:expected,snapshot,0,YES,YES,YES);
    if(!enable){input.enabled=NO;input.phase=STBActive;}
    STBDecision decision=STBDecide(input);
    if(decision.action!=(enable?STBApply:STBClear))return EBUSY;
    // Persist may execute arbitrary journal IO; this check runs a second time
    // after it. Permission/master/list are checked again AFTER identity reads.
    return STBandIdentityGate(enable,expected);
}
static bool STBandIntent(void *context,bool enable) {
    NSMutableDictionary *c=(__bridge NSMutableDictionary *)context;NSMutableArray *records=c[@"records"];
    NSMutableArray *next=[records mutableCopy];NSDictionary *pending=STBandRecord(c[@"identity"],enable?STBPendingEnable:STBPendingDisable,0);
    NSUInteger index=[c[@"index"] unsignedIntegerValue];if(index==NSNotFound)[next addObject:pending];else next[index]=pending;
    return STBandSave(records,next,(STBandPersist)c[@"persist"],c[@"result"]);
}
static int STBandSubmit(void *context,uint32_t command,uint32_t flags) {
    NSMutableDictionary *c=(__bridge NSMutableDictionary *)context;errno=0;
    int rc=memorystatus_control(command,[c[@"identity"][@"pid"] intValue],flags,NULL,0);
    c[@"nativeAccepted"]=@(rc==0);
    return rc==0?0:(rc<0?(errno?:EIO):EPROTO);
}
static int STBandObserve(void *context) {
    NSMutableDictionary *c=(__bridge NSMutableDictionary *)context;NSDictionary *after=nil;
    int e=STBandRead([c[@"identity"][@"pid"] intValue],c[@"boot"],&after);if(e)return e;
    if(!STBandSame(c[@"identity"],after))return ESTALE;
    c[@"after"]=after;
    STBInput eligibility=STBandInput(nil,after,0,YES,YES,YES);
    if(![after[@"thirdParty"] boolValue]||!STBEligible(eligibility)||([after[@"publicState"] unsignedIntValue]&(STB_FROZEN|STB_TRACKED)))return EBUSY;
    if([after[@"publicState"] unsignedIntValue]&~STB_PUBLIC_STATES)return EPROTO;
    if([c[@"nativeAccepted"] boolValue]&&[c[@"enable"] boolValue]&&[after[@"priority"] intValue]<ST_PROTECT_PRIORITY)return EAGAIN;
    return 0; // Observable consistency, NEVER evidence of exclusive ownership.
}
static BOOL STBandOperate(NSMutableArray *records,NSUInteger index,NSDictionary *identity,BOOL enable,
    NSString *boot,STBandPersist persist,NSMutableDictionary *result) {
    NSDictionary *original=index==NSNotFound?nil:records[index];
    NSMutableDictionary *context=[@{@"identity":identity,@"index":@(index),@"records":records,
        @"persist":[persist copy],@"boot":boot,@"result":result,@"enable":@(enable)} mutableCopy];
    STBCallbacks q={STBandCheck,STBandIntent,STBandSubmit,STBandObserve,(__bridge void *)context};
    STBRunResult run=STBRun(&q,enable,false);
    if(run.attempted)result[@"attempted"]=@([result[@"attempted"] intValue]+1);
    if(run.accepted)result[@"changed"]=@([result[@"changed"] intValue]+1);
    int error=STBReceiptError(run);
    NSString *reason=error?@(STBErrorName(error)):(enable?@"enable-accepted-observed":@"clear-accepted-non-immediate");
    STBandNote(result,[identity[@"pid"] intValue],reason,error,error&&error!=ESRCH,error!=0&&error!=ESRCH);
    if(!run.intentSaved)return ![result[@"state"] isEqual:@"journal-failed"];
    NSUInteger slot=index==NSNotFound?records.count-1:index;
    NSMutableArray *next=[records mutableCopy];
    if(run.observationError==ESRCH||(run.accepted&&!run.observationError&&!enable)) {
        [next removeObjectAtIndex:slot];
    } else if(!run.attempted) {
        next[slot]=original?:STBandRecord(identity,STBNotSubmitted,error);
    } else {
        STBPhase phase=enable?STBUncertainEnable:STBUncertainDisable;
        if(!run.error&&!run.observationError)phase=STBActive;
        else if(run.error==EPERM||run.error==EACCES||run.error==EINVAL||run.error==ENOTSUP)phase=enable?STBEnableFailed:STBDisableFailed;
        next[slot]=STBandRecord(identity,phase,error);
    }
    // A failed receipt write retains the DURABLE pending intent, not a claim
    // that a successful syscall was rolled back or that it can be retried.
    return STBandSave(records,next,persist,result);
}
NSDictionary *STBandReconcile(NSArray<NSString *> *selected,NSArray<NSDictionary *> *previousRecords,
    BOOL enabled,BOOL dryRun,STBandPersist persist) {
    NSMutableDictionary *r=[@{@"state":@"ok",@"reason":@"reconciled",@"records":@[],@"events":[NSMutableArray array],
        @"attempted":@0,@"changed":@0,@"failed":@0,@"deferred":@0,@"ownershipNotExclusive":@YES,
        @"permissionVerified":@NO,@"journalUnchanged":@YES,@"maxProtected":@(STB_MAX_PROTECTED),
        @"discovery":[@{@"pathPolicy":@"lexical-main-and-keyboard-v3",@"limit":@(STB_MAX_PIDS),@"scanned":@0,@"matchedMainCandidates":@0,@"matchedKeyboardCandidates":@0,@"scanState":@"not-run",@"skipCounts":[NSMutableDictionary dictionary]} mutableCopy]} mutableCopy];
    NSMutableArray *records=[NSMutableArray array];NSMutableSet *seen=[NSMutableSet set];
    // Malformed journals are never repaired by dropping unknown rows and then
    // enabling new targets. Parent must keep the original journal on error.
    if(![selected isKindOfClass:NSArray.class]||selected.count>STB_MAX_SELECTED||
       ![previousRecords isKindOfClass:NSArray.class]||previousRecords.count>STB_MAX_RECORDS) {
        r[@"state"]=@"invalid-input";r[@"reason"]=@"invalid-list-or-journal";r[@"failed"]=@1;return r;
    }
    for(id item in previousRecords) {
        NSDictionary *record=STBandValidRecord(item);
        if(!record||[seen containsObject:record[@"pid"]]){r[@"state"]=@"invalid-input";r[@"reason"]=@"invalid-or-duplicate-record";r[@"failed"]=@1;return r;}
        [records addObject:record];[seen addObject:record[@"pid"]];
    }
    r[@"records"]=records;
    NSMutableSet *chosen=[NSMutableSet set];
    for(id item in selected) {
        if(![item isKindOfClass:NSString.class]||![STBandCleanIdentifier(item) isEqual:item]) {
            r[@"state"]=@"invalid-input";r[@"reason"]=@"invalid-selection";r[@"failed"]=@1;return r;
        }
        [chosen addObject:item];
    }
    NSError *settingsError=nil;id storedSettings=STPathsReadObject(ST_SETTINGS_LEAF,&settingsError);
    NSDictionary *settings=storedSettings?:@{};
    if((settingsError&&settingsError.code!=ENOENT)||!STKSettingsValid(settings)) {
        r[@"state"]=@"invalid-input";r[@"reason"]=@"invalid-keyboard-settings";r[@"failed"]=@1;return r;
    }
    BOOL keyboardSelected=STKEnabled(settings)&&STKTargets(settings).count>0;
    if(!STBandSupported()||geteuid()!=0){r[@"state"]=@"unavailable";r[@"reason"]=STBandSupported()?@"root-required":@"target-unsupported";r[@"failed"]=@1;return r;}
    if(!dryRun&&!persist){r[@"state"]=@"unavailable";r[@"reason"]=@"persist-required";r[@"failed"]=@1;return r;}
    NSString *boot=STBandBoot();if(!boot){r[@"state"]=@"unavailable";r[@"reason"]=@"boot-identity-unreadable";r[@"failed"]=@1;return r;}
    BOOL running=YES;
    // Existing records first: clear requested targets before admitting any new
    // protection. An old PID remains in seen even if its exit record is removed.
    for(NSDictionary *record in [records copy]) {
        if(STPolicyCanceled()){STBandNote(r,0,@"canceled",ECANCELED,NO,YES);running=NO;break;}
        NSUInteger index=[records indexOfObject:record];pid_t pid=[record[@"pid"] intValue];
        if(![record[@"boot"] isEqual:boot]){STBandNote(r,pid,@"boot-identity-conflict",ESTALE,NO,YES);continue;}
        NSDictionary *snapshot=nil;int error=STBandRead(pid,boot,&snapshot);
        STBInput input=STBandInput(record,snapshot,error,STBandChosen(record,chosen,settings),enabled,YES);
        STBDecision d=STBDecide(input);
        if(d.action==STBForget) {
            STBandNote(r,pid,dryRun?@"would-forget-exited":@"exited",0,NO,NO);
            if(!dryRun){NSMutableArray *next=[records mutableCopy];[next removeObjectAtIndex:index];if(!STBandSave(records,next,persist,r)){running=NO;break;}}
        } else if(d.action==STBClear) {
            if([r[@"attempted"] unsignedIntValue]>=STB_MAX_MUTATIONS){STBandNote(r,pid,@"mutation-budget",0,NO,YES);continue;}
            if(dryRun)STBandNote(r,pid,@"would-clear-non-immediate",0,NO,NO);
            else if(!STBandOperate(records,index,record,NO,boot,persist,r)){running=NO;break;}
        } else {
            BOOL problem=d.action==STBDefer||d.reason==STBSystem||d.reason==STBExtension;
            STBandNote(r,pid,error?@(STBErrorName(error)):@(STBReasonName(d.reason)),error,error&&error!=ESTALE,problem);
        }
    }
    // Reuse the original fixed-size proc_listallpids/path/Info.plist approach,
    // but never repeatedly write a band or inspect tasks/VM regions.
    if(running&&enabled&&(chosen.count||keyboardSelected)&&STPolicyTuningEnabled()&&!STPolicyCanceled()) {
        r[@"discovery"][@"scanState"]=@"entered";
        pid_t *pids=calloc(STB_MAX_PIDS,sizeof(*pids));errno=0;
        int count=pids?proc_listallpids(pids,STB_MAX_PIDS*(int)sizeof(*pids)):-1;
        if(count<=0||count>=STB_MAX_PIDS)STBandNote(r,0,@"process-list-failed-or-truncated",pids?(errno?:EOVERFLOW):ENOMEM,YES,NO);
        else {
            qsort(pids,(size_t)count,sizeof(*pids),STMComparePID);
            unsigned plistReads=0;NSUInteger inspected=0;
            for(int i=0;i<count;i++) {
                if(STPolicyCanceled()){STBandNote(r,0,@"canceled",ECANCELED,NO,YES);break;}
                pid_t pid=pids[i];
                if(pid<=0){STBandDiscoverySkip(r,@"invalid-pid");continue;}
                if(pid==getpid()){STBandDiscoverySkip(r,@"self-process");continue;}
                if([seen containsObject:@(pid)]){STBandDiscoverySkip(r,@"already-seen-pid");continue;}
                [seen addObject:@(pid)];STBandDiscoveryScanned(r);NSString *path=nil;int e=STBandPath(pid,&path);
                if(e){STBandDiscoverySkip(r,STBandDiscoveryReason(NO,NO,NO,NO,NO,NO,NO));continue;}
                BOOL keyboard=STBandExtensionPath(path);NSDictionary *keyboardIdentity=nil;NSString *bundle=nil;
                if(keyboard) {
                    if(!keyboardSelected){STBandDiscoverySkip(r,STBandDiscoveryReason(YES,NO,NO,NO,NO,NO,YES));continue;}
                    if(!STKPathParts(path)){STBandDiscoverySkip(r,@"unsupported-extension-path");continue;}
                    if(!STBTakePlistReads(&plistReads,2)){STBandNote(r,0,@"plist-read-budget",0,NO,YES);break;}
                    keyboardIdentity=STBandKeyboardIdentity(path);
                    if(!keyboardIdentity){STBandDiscoverySkip(r,@"keyboard-identity-invalid");continue;}
                    if(!STKSelected(settings,keyboardIdentity[@"parentIdentifier"],keyboardIdentity[@"extensionIdentifier"])) {
                        STBandDiscoverySkip(r,@"keyboard-not-selected");continue;
                    }
                    bundle=keyboardIdentity[@"extensionIdentifier"];
                    r[@"discovery"][@"matchedKeyboardCandidates"]=@([r[@"discovery"][@"matchedKeyboardCandidates"] unsignedIntegerValue]+1);
                } else {
                    if(!STBandMainPath(path)){STBandDiscoverySkip(r,@(STBPReason(STBPClassify(path.UTF8String))));continue;}
                    if(!STBTakePlistReads(&plistReads,1)){STBandNote(r,0,@"plist-read-budget",0,NO,YES);break;}
                    NSDictionary *info=STBandInfo(path);if(!info){STBandDiscoverySkip(r,STBandDiscoveryReason(YES,YES,NO,NO,NO,NO,NO));continue;}
                    bundle=info[@"CFBundleIdentifier"];
                    if(![bundle isKindOfClass:NSString.class]||!bundle.length){STBandDiscoverySkip(r,STBandDiscoveryReason(YES,YES,YES,NO,NO,NO,NO));continue;}
                    if(![chosen containsObject:bundle]){STBandDiscoverySkip(r,STBandDiscoveryReason(YES,YES,YES,YES,NO,NO,NO));continue;}
                    if(!STBandMainInfo(path,info)){STBandDiscoverySkip(r,STBandDiscoveryReason(YES,YES,YES,YES,YES,NO,NO));STBandNote(r,pid,@"not-third-party-main-app",0,NO,NO);continue;}
                    STBandDiscoveryCandidate(r);
                }
                if(++inspected>STB_MAX_RECORDS){STBandNote(r,0,@"identity-read-budget",0,NO,YES);break;}
                NSDictionary *snapshot=nil;e=STBandRead(pid,boot,&snapshot);
                // Bind selection discovery to the independently re-read bundle.
                if(snapshot&&(![snapshot[@"executable"] isEqual:path]||![snapshot[@"bundleIdentifier"] isEqual:bundle]||
                   (keyboard&&![snapshot[@"keyboardIdentity"] isEqual:keyboardIdentity])))e=ESTALE;
                BOOL capacity=records.count<STB_MAX_PROTECTED&&[r[@"attempted"] unsignedIntValue]<STB_MAX_MUTATIONS;
                STBDecision d=STBDecide(STBandInput(nil,snapshot,e,YES,enabled,capacity));
                if(d.action==STBApply) {
                    if(dryRun)STBandNote(r,pid,@"would-enable-inactive",0,NO,NO);
                    else if(!STBandOperate(records,NSNotFound,snapshot,YES,boot,persist,r))break;
                } else STBandNote(r,pid,e?@(STBErrorName(e)):@(STBReasonName(d.reason)),e,e&&e!=ESRCH&&e!=ESTALE,d.action==STBDefer);
            }
        }
        free(pids);
    } else {
        STBandDiscoverySkip(r,!running?@"prior-operation-stopped":!enabled?@"master-disabled":!(chosen.count||keyboardSelected)?@"empty-selection":
            STPolicyCanceled()?@"scan-canceled":@"master-changed-before-scan");
    }
    NSMutableDictionary *discovery=r[@"discovery"];
    if([discovery isKindOfClass:NSDictionary.class]) {
        NSDictionary *counts=discovery[@"skipCounts"];
        if([counts isKindOfClass:NSDictionary.class]) {
            NSMutableDictionary *bounded=[NSMutableDictionary dictionary];NSArray *keys=[[counts allKeys] sortedArrayUsingSelector:@selector(compare:)];
            NSUInteger used=0;for(NSString *key in keys){if(used++>=16)break;bounded[key]=counts[key];}
            NSMutableDictionary *copy=[discovery mutableCopy];copy[@"skipCounts"]=bounded;r[@"discovery"]=[copy copy];
        }
    }
    r[@"records"]=[records copy];r[@"events"]=[r[@"events"] copy];
    r[@"journalUnchanged"]=@([records isEqual:previousRecords]);
    if([r[@"state"] isEqual:@"ok"]) {
        if([r[@"failed"] intValue])r[@"state"]=@"failed-or-partial";
        else if([r[@"deferred"] intValue])r[@"state"]=@"deferred";
        else if(dryRun)r[@"state"]=@"dry-run";
    }
    return [r copy];
}
