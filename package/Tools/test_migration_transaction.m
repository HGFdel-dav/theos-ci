// Native Foundation end-to-end migration fixtures; real temporary files only.
// Caller-permit is a synthetic maintained-window contract, NOT a process-scan
// proof. Actual STMaintenance on iOS still needs independent validation.
#import <Foundation/Foundation.h>
#include <spawn.h>
#include <sys/wait.h>
#include <assert.h>
static int checkpointMode,activeWriter=-1;static BOOL canceled;
static NSString *testCurrent;static void stage_hook(int);
#define ST_MIGRATION_STAGE_HOOK(stage) stage_hook(stage)
#define ST_PATHS_TESTING 1
#define ST_PATHS_IMPLEMENTATION 1
#import "STPaths.h"
extern char **environ;
static void dir(NSString *path){assert([NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:NULL]);}
static NSData *plist(id object){return [NSPropertyListSerialization dataWithPropertyList:object format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];}
static void put(NSString *path,NSData *bytes){dir(path.stringByDeletingLastPathComponent);assert([bytes writeToFile:path atomically:YES]);assert(!chmod(path.fileSystemRepresentation,0600));}
static void stage_hook(int stage) {
    if(stage==STBatchPublishing&&checkpointMode==1)canceled=YES;
    if(stage==STBatchPublishing&&checkpointMode==2)put([testCurrent stringByAppendingPathComponent:ST_SETTINGS_LEAF],[@"FOREIGN" dataUsingEncoding:NSUTF8StringEncoding]);
    if(stage==STBatchPublishing&&checkpointMode==3){assert(activeWriter>=0);assert(pwrite(activeWriter,"MUTATED",7,0)==7&&!fsync(activeWriter));}
    if(stage==100&&checkpointMode==7)_exit(77);
    if((stage==STBatchCaptured&&checkpointMode==4)||(stage==STBatchVerifying&&checkpointMode==5)||(stage==STBatchCommitted&&checkpointMode==6))_exit(70+checkpointMode);
}
static NSDictionary *run(NSString *action){NSError *error=nil;NSDictionary *result=STPathsRunMaintenance(action,^BOOL{return YES;},^BOOL{return canceled;},&error);if(error)fprintf(stderr,"fixture receipt %s: %s\n",[result[@"state"] UTF8String],error.localizedDescription.UTF8String);return result;}
static void spawn_crash(NSString *self,NSString *root,int scenario) {
    pid_t child;NSString *mode=[NSString stringWithFormat:@"child-%d",scenario];
    char *args[]={(char *)self.fileSystemRepresentation,(char *)mode.UTF8String,(char *)root.fileSystemRepresentation,NULL};
    assert(posix_spawn(&child,self.fileSystemRepresentation,NULL,NULL,args,environ)==0);
    int status;assert(waitpid(child,&status,0)==child&&WIFEXITED(status)&&WEXITSTATUS(status)==70+scenario);
}
static NSArray *captureSlots(NSString *prefs){NSString *root=[prefs stringByAppendingPathComponent:@".dev.pear.swaptune.migration"];NSMutableArray *rows=[NSMutableArray array];for(NSString *n in [NSFileManager.defaultManager contentsOfDirectoryAtPath:root error:NULL])if([n hasPrefix:@"capture-"])[rows addObject:[root stringByAppendingPathComponent:n]];return rows;}
int main(int argc,char **argv) {
 @autoreleasepool {
    assert(argc==2||argc==3);NSString *mode=@(argv[1]);BOOL child=[mode hasPrefix:@"child-"];
    NSString *root=child?@(argv[2]):[NSTemporaryDirectory() stringByAppendingPathComponent:[@"st-migration-batch-" stringByAppendingString:NSUUID.UUID.UUIDString]];
    if(!child)dir(root);char resolved[PATH_MAX];assert(realpath(root.fileSystemRepresentation,resolved));root=@(resolved);
    NSString *base=[root stringByAppendingPathComponent:@"roots"],*current=[base stringByAppendingPathComponent:@".jbroot-current"],*old=[base stringByAppendingPathComponent:@".jbroot-old"];
    NSString *prefs=[current stringByAppendingPathComponent:@"var/mobile/Library/Preferences"],*legacy=[old stringByAppendingPathComponent:@"var/mobile/Library/Preferences"];
    testCurrent=prefs;NSString *image=[current stringByAppendingPathComponent:@"usr/bin/swaptune"];
    NSMutableDictionary<NSString *,NSData *> *before=[NSMutableDictionary dictionary];
    if(!child) {
        put(image,[NSData data]);dir(prefs);dir(legacy);
        NSDictionary *input=@{[prefs stringByAppendingPathComponent:ST_SETTINGS_LEAF]:plist(@{@"capacity_mb":@256,@"tuning_enabled":@YES}),
          [legacy stringByAppendingPathComponent:@"dev.pear.swaptune.settings.json"]:[NSJSONSerialization dataWithJSONObject:@{@"capacity_mb":@640,@"tuning_enabled":@YES,@"targets":@{@"unsafe":@1}} options:0 error:NULL],
          [legacy stringByAppendingPathComponent:@"dev.pear.swaptune.protect.json"]:[NSJSONSerialization dataWithJSONObject:@[@"com.example.keep"] options:0 error:NULL],
          [legacy stringByAppendingPathComponent:@"dev.pear.swaptune.status.json"]:[NSJSONSerialization dataWithJSONObject:@{@"state":@"applied",@"capacityApplied":@YES} options:0 error:NULL],
          [legacy stringByAppendingPathComponent:@"dev.pear.swaptune.backup.json"]:[NSJSONSerialization dataWithJSONObject:@{@"schema":@1,@"values":@[]} options:0 error:NULL]};
        for(NSString *path in input){put(path,input[path]);before[path]=input[path];}
        assert([NSFileManager.defaultManager setAttributes:@{NSFileModificationDate:[NSDate dateWithTimeIntervalSince1970:100]} ofItemAtPath:[prefs stringByAppendingPathComponent:ST_SETTINGS_LEAF] error:NULL]);
    }
    STPathsTestingConfigure(@[base],[root stringByAppendingPathComponent:@"absent"],image);
    if(child){checkpointMode=[[mode substringFromIndex:6] intValue];(void)run(@"apply");assert(!"crash stage not reached");}
    NSDictionary *result=nil;
    if([mode isEqual:@"commit"])result=run(@"apply");
    else if([mode isEqual:@"cancel"]) {checkpointMode=1;result=run(@"apply");assert([result[@"rolledBack"] boolValue]);}
    else if([mode isEqual:@"conflict"]) {checkpointMode=2;result=run(@"apply");assert(![result[@"committed"] boolValue]&&![result[@"rolledBack"] boolValue]);assert([[NSData dataWithContentsOfFile:[prefs stringByAppendingPathComponent:ST_SETTINGS_LEAF]] isEqual:[@"FOREIGN" dataUsingEncoding:NSUTF8StringEncoding]]);assert(captureSlots(prefs).count==5);}
    else if([mode isEqual:@"open_fd"]) {activeWriter=open([[legacy stringByAppendingPathComponent:@"dev.pear.swaptune.settings.json"] fileSystemRepresentation],O_WRONLY|O_CLOEXEC);assert(activeWriter>=0);checkpointMode=3;result=run(@"apply");close(activeWriter);assert(![result[@"committed"] boolValue]&&![result[@"rolledBack"] boolValue]);BOOL retained=NO;for(NSString *slot in captureSlots(prefs)){NSData *bytes=[NSData dataWithContentsOfFile:[slot stringByAppendingPathComponent:@"captured"]];if(bytes.length>=7&&!memcmp(bytes.bytes,"MUTATED",7))retained=YES;}assert(retained);}
    else if([mode hasPrefix:@"resume_"]) {int stage=[mode isEqual:@"resume_captured"]?4:([mode isEqual:@"resume_published"]?5:([mode isEqual:@"resume_archived"]?7:6));spawn_crash(NSProcessInfo.processInfo.arguments[0],root,stage);if(stage==6)assert(![run(@"rollback")[@"committed"] boolValue]);if(stage==7){assert(STPathsMaintenancePending());assert([STPathsMigrationInventory(NULL)[@"state"] isEqual:@"blocked_preserved"]);assert(STPathsMaintenancePending());BOOL changed=NO;assert(!STPathsUpdateObject(ST_SETTINGS_LEAF,^id(id previous){return previous;},&changed,NULL));}result=run(@"resume");}
    else if([mode isEqual:@"rollback_after_exit"]) {spawn_crash(NSProcessInfo.processInfo.arguments[0],root,5);result=run(@"rollback");assert([result[@"rolledBack"] boolValue]);}
    else if([mode isEqual:@"bad_checkpoint"]) {spawn_crash(NSProcessInfo.processInfo.arguments[0],root,4);NSString *pending=[prefs stringByAppendingPathComponent:@".dev.pear.swaptune.migration"];put([pending stringByAppendingPathComponent:@"checkpoint-00000003"],[@"broken" dataUsingEncoding:NSUTF8StringEncoding]);result=run(@"resume");assert([result[@"state"] isEqual:@"unconfirmed_preserved"]&&captureSlots(prefs).count==5);}
    else if([mode isEqual:@"bad_plan"]) {
        spawn_crash(NSProcessInfo.processInfo.arguments[0],root,4);
        NSString *pending=[prefs stringByAppendingPathComponent:@".dev.pear.swaptune.migration"];
        NSString *planPath=[pending stringByAppendingPathComponent:@"plan.plist"];
        NSMutableDictionary *plan=[[NSPropertyListSerialization propertyListWithData:[NSData dataWithContentsOfFile:planPath] options:NSPropertyListMutableContainersAndLeaves format:NULL error:NULL] mutableCopy];
        NSMutableArray *targets=[plan[@"targets"] mutableCopy];
        for(NSUInteger n=0;n<targets.count;n++)if([targets[n][@"leaf"] isEqual:ST_SETTINGS_LEAF]) {
            NSMutableDictionary *row=[targets[n] mutableCopy];NSData *changedBytes=plist(@{@"capacity_mb":@768,@"tuning_enabled":@NO});
            NSString *prepared=[[pending stringByAppendingPathComponent:row[@"slot"]] stringByAppendingPathComponent:@"snapshot"];
            put(prepared,changedBytes);struct stat stamp;assert(!lstat(prepared.fileSystemRepresentation,&stamp));
            row[@"bytes"]=changedBytes;row[@"stamp"]=[NSData dataWithBytes:&stamp length:sizeof(stamp)];targets[n]=row;
        }
        plan[@"targets"]=targets;put(planPath,plist(plan));
        result=run(@"resume");assert([result[@"state"] isEqual:@"unconfirmed_preserved"]&&captureSlots(prefs).count==5);
    }
    else assert(!"unknown fixture");
    if([mode isEqual:@"commit"]||[mode hasPrefix:@"resume_"]) {
        assert([result[@"committed"] boolValue]);NSDictionary *settings=STPathsReadObject(ST_SETTINGS_LEAF,NULL);assert([settings[@"capacity_mb"] intValue]==640&&![settings[@"tuning_enabled"] boolValue]&&!settings[@"targets"]);
        assert([STPathsReadObject(ST_PROTECT_LEAF,NULL) isEqual:@[@"com.example.keep"]]);assert([STPathsReadObject(ST_STATUS_LEAF,NULL)[@"state"] isEqual:@"historical_migrated"]);
        assert([NSFileManager.defaultManager contentsOfDirectoryAtPath:legacy error:NULL].count==0);
        assert(![NSFileManager.defaultManager fileExistsAtPath:[prefs stringByAppendingPathComponent:@".dev.pear.swaptune.migration"]]);
    }
    if([mode isEqual:@"cancel"]||[mode isEqual:@"rollback_after_exit"])for(NSString *path in before)assert([[NSData dataWithContentsOfFile:path] isEqual:before[path]]);
    assert([NSFileManager.defaultManager removeItemAtPath:root error:NULL]);printf("NATIVE_BATCH_CASE_PASS %s\n",mode.UTF8String);
 }
 return 0;
}
