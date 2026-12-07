// SPDX-License-Identifier: MIT
// Real STPaths + STDiagnostics on a private temporary root; no device/user data.
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#include <stdio.h>
#include <stdlib.h>
static NSUInteger checks,diagnosticPosts,otherPosts;
static int storageFault;
static void TestPost(CFNotificationCenterRef center,CFStringRef name,const void *object,CFDictionaryRef userInfo,Boolean deliverImmediately) {
    (void)center;(void)object;(void)userInfo;(void)deliverImmediately;
    if(CFEqual(name,CFSTR("dev.pear.swaptune.diagnostics-changed")))diagnosticPosts++;else otherPosts++;
}
#define CFNotificationCenterPostNotification TestPost
#define ST_PATHS_TESTING 1
#define ST_PATHS_IMPLEMENTATION 1
#define ST_PATHS_TEST_FAULT(stage) (storageFault==(stage))
#import "STPaths.h"
#include "STDiagnostics.inc"
static void T(BOOL yes,const char *label) {checks++;if(!yes){fprintf(stderr,"DIAGNOSTICS_STORAGE_FAIL %s\n",label);exit(73);}}
static void directory(NSString *p) {T([NSFileManager.defaultManager createDirectoryAtPath:p withIntermediateDirectories:YES attributes:nil error:NULL],"fixture-directory");}
static void file(NSString *p,NSData *d) {directory(p.stringByDeletingLastPathComponent);T([d writeToFile:p atomically:YES],"fixture-write");T(!chmod(p.fileSystemRepresentation,0600),"fixture-mode");}
static NSData *fixtureRead(NSString *p) {return [NSData dataWithContentsOfFile:p];}
int main(int argc,const char **argv) {@autoreleasepool {
    // Parent driver owns this new root, including cleanup after exit(73).
    T(argc==2,"fixture-root-argument");NSString *tmp=[NSString stringWithUTF8String:argv[1]];
    T(tmp.isAbsolutePath&&![NSFileManager.defaultManager fileExistsAtPath:tmp],"fixture-root-must-be-new");
    directory(tmp);char *physical=realpath(tmp.fileSystemRepresentation,NULL);T(physical!=NULL,"fixture-realpath");tmp=@(physical);free(physical);
    @try {
        NSString *base=[tmp stringByAppendingPathComponent:@"roots"],*root=[base stringByAppendingPathComponent:@".jbroot-current"];
        NSString *image=[root stringByAppendingPathComponent:@"usr/bin/swaptune"];
        NSString *pref=[root stringByAppendingPathComponent:@"var/mobile/Library/Preferences"];
        file(image,NSData.data);
        NSString *legacy=[base stringByAppendingPathComponent:@".jbroot-old/var/mobile/Library/Preferences/dev.pear.swaptune.settings.json"];
        NSData *sentinel=[@"INVALID-LEGACY-NO-MIGRATION" dataUsingEncoding:NSUTF8StringEncoding];file(legacy,sentinel);
        STPathsTestingConfigure(@[base],[tmp stringByAppendingPathComponent:@"absent"],image);
        T([STPathsPreferencesDirectory() isEqual:pref],"real-root-selected");
        NSDictionary *summary=STDiagnosticsReadSummary();
        T([summary[@"controlValid"] boolValue]&&![summary[@"detailed"] boolValue],"missing-control-default-off");
        T(![NSFileManager.defaultManager fileExistsAtPath:pref]&&diagnosticPosts==0&&otherPosts==0,"summary-does-not-create-or-notify");
        NSError *error=nil;T(STDiagnosticsSetDetailed(YES,&error)&&!error,"real-control-save");
        T(diagnosticPosts==1&&otherPosts==0,"only-diagnostic-notification");
        T([STDiagnosticsReadSummary()[@"detailed"] boolValue],"real-control-readback");
        T(STDiagnosticsSetDetailed(YES,&error)&&diagnosticPosts==1,"real-noop-no-notification");
        NSString *control=[pref stringByAppendingPathComponent:STD_CONTROL];NSData *old=fixtureRead(control);
        for(int stage=1;stage<=2;stage++) {
            storageFault=stage;T(!STDiagnosticsSetDetailed(NO,&error),"fault-is-not-success");storageFault=0;
            T([fixtureRead(control) isEqual:old]&&diagnosticPosts==1&&otherPosts==0,"fault-rollback-no-notification");
        }
        int dir=open(pref.fileSystemRepresentation,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);T(dir>=0,"fixture-open-pref");
        int lease=STPathsCLockNamedAt(dir,geteuid(),getegid(),".dev.pear.swaptune.diagnostics.lock");T(lease>=0,"fixture-hold-diag-lock");
        T(!STDiagnosticsSetDetailed(NO,&error)&&error.code!=0&&[fixtureRead(control) isEqual:old],"busy-lock-original-kept");
        close(lease);close(dir);
        BOOL caught=NO;
        @try {STPathsUpdateDiagnostic(STD_CONTROL,^NSDictionary *(NSDictionary *current){(void)current;[NSException raise:@"Fixture" format:@"controlled exception"];return nil;},NULL);}
        @catch(NSException *exception){(void)exception;caught=YES;}
        T(caught&&[fixtureRead(control) isEqual:old],"transform-exception-keeps-original");
        T(STDiagnosticsSetDetailed(NO,&error)&&diagnosticPosts==2,"exception-releases-lock");
        T(!STPathsUpdateDiagnostic(STD_CONTROL,^NSDictionary *(NSDictionary *current){(void)current;return nil;},&error),"cancelled-transform-not-saved");
        T(diagnosticPosts==2,"cancelled-transform-no-notify");
        NSMutableDictionary *session=STDiagnosticsBegin(@"apply",YES,NO);STDiagnosticsStep(session,@"settings_read");STDiagnosticsEnd(session,EIO);
        STDiagnosticsUIEvent(@"settings_failed",EPERM);
        T([STPathsReadDiagnostic(STD_RUNTIME,NULL)[@"events"] count]==3,"real-runtime-events");
        T([STPathsReadDiagnostic(STD_UI,NULL)[@"events"] count]==1,"real-ui-events");
        NSUInteger before=diagnosticPosts;summary=STDiagnosticsReadSummary();
        T([summary[@"text"] containsString:@"最近非零结果"]&&diagnosticPosts==before&&otherPosts==0,"summary-visible-readonly");
        NSData *broken=[@"not-a-plist" dataUsingEncoding:NSUTF8StringEncoding];file(control,broken);
        T(![STDiagnosticsReadSummary()[@"controlValid"] boolValue],"broken-control-not-default");
        T(!STDiagnosticsSetDetailed(YES,&error)&&[fixtureRead(control) isEqual:broken]&&diagnosticPosts==before,"broken-control-not-overwritten");
        T(!STPathsUpdateDiagnostic(ST_SETTINGS_LEAF,^NSDictionary *(NSDictionary *current){(void)current;return @{};},&error),"ordinary-write-entry-refused");
        for(NSString *leaf in @[ST_SETTINGS_LEAF,ST_PROTECT_LEAF,ST_BACKUP_LEAF,ST_STATUS_LEAF])T(![NSFileManager.defaultManager fileExistsAtPath:[pref stringByAppendingPathComponent:leaf]],"ordinary-leaves-not-created");
        T([fixtureRead(legacy) isEqual:sentinel],"legacy-bytes-preserved-not-deleted");
        NSArray *names=[NSFileManager.defaultManager contentsOfDirectoryAtPath:pref error:NULL];
        T([[NSSet setWithArray:names] isEqual:[NSSet setWithArray:@[STD_CONTROL,STD_RUNTIME,STD_UI,@".dev.pear.swaptune.diagnostics.lock"]]],"only-independent-diagnostic-files");
        for(NSString *leaf in names){struct stat info;T(!lstat([pref stringByAppendingPathComponent:leaf].fileSystemRepresentation,&info)&&S_ISREG(info.st_mode)&&(info.st_mode&07777)==0600,"diagnostic-private-mode");}
        printf("DIAGNOSTICS_STORAGE_PASS %lu checks; REAL_TEMP_ROOT_FAKE_NOTIFICATION_NOT_DEVICE\n",(unsigned long)checks);
    } @finally {T([NSFileManager.defaultManager removeItemAtPath:tmp error:NULL],"fixture-cleanup");}
    return 0;
}}
