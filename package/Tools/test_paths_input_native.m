// Apple-host test of the UNMODIFIED release conversion branch. No root discovery.
// The full shared implementation is included; ST_PATHS_TESTING is forbidden.
#ifdef ST_PATHS_TESTING
#error Release path conversion must not use the temporary-prefix substitute
#endif
#define ST_PATHS_IMPLEMENTATION 1
#import "STPaths.h"
#if ST_PATHS_HAS_ROOTHIDE
#error This host fixture must not import a device RootHide runtime
#endif
#include <stdio.h>
#include <stdlib.h>
static const char *caseName="arguments";
static const char *conversionStage="setup";
static unsigned checks;
static void must(BOOL ok,const char *label) {
    checks++;
    if(!ok){fprintf(stderr,"PATHS_INPUT_FAIL %s %s\n",caseName,label);exit(87);}
}
static void emptyCandidate(NSString * _Nullable value) {
    conversionStage="root-length";
    size_t length=STPathsUserRootLength(value);
    conversionStage="assertion";must(length==0,"empty-length-zero");
    conversionStage="root-check";
    BOOL accepted=STPathsUserRoot(value);
    conversionStage="assertion";must(!accepted,"empty-not-root");
}
int main(int argc,char **argv) {
    @autoreleasepool {
        must(argc==2,"one-case-required");caseName=argv[1];NSString *mode=@(caseName);
        NSArray *modes=@[@"nil",@"empty",@"valid_roots",@"children",@"rejected",@"missing_alias",@"broken_alias"];
        if([mode isEqual:@"foundation_reference"]) {
            // Determine this actual Foundation's exception name at the one raw
            // conversion call; never infer its type from an unrelated failure.
            @try { const char *bytes=[@"" fileSystemRepresentation];(void)bytes; }
            @catch(NSException *exception) {
                printf("NATIVE_PATHS_INPUT_REFERENCE %s\n",exception.name.UTF8String);
                return 0;
            }
            must(NO,"foundation-empty-conversion-must-throw");return 88;
        }
        must([modes containsObject:mode],"known-case");
        NSString *owned=nil;
        @try {
            if([mode isEqual:@"nil"]) {
                emptyCandidate(nil);
            } else if([mode isEqual:@"empty"]) {
                emptyCandidate(@"");
            } else if([mode isEqual:@"valid_roots"]||[mode isEqual:@"children"]) {
                // Strings only: never read or create these real device paths.
                NSArray *bases=@[@"/var/mobile/Containers/Shared/AppGroup/",@"/private/var/mobile/Containers/Shared/AppGroup/",@"/rootfs/var/mobile/Containers/Shared/AppGroup/",@"/rootfs/private/var/mobile/Containers/Shared/AppGroup/"];
                for(NSString *base in bases) {
                    NSString *root=[base stringByAppendingString:@".jbroot-fixture-123"];
                    if([mode isEqual:@"children"]) {
                        NSString *child=[root stringByAppendingString:@"/var/mobile/Library/Preferences"];
                        must(STPathsUserRootLength(child)==root.length,"child-root-length");
                        must(!STPathsUserRoot(child),"child-not-exact-root");
                    } else {
                        must(STPathsUserRootLength(root)==root.length,"valid-root-length");
                        must(STPathsUserRoot(root),"valid-exact-root");
                    }
                }
            } else if([mode isEqual:@"rejected"]) {
                NSArray *bad=@[@"/",@"/var/jb",@"/var/mobile/Library/Preferences",@"relative/.jbroot-fixture",@"//var/mobile/Containers/Shared/AppGroup/.jbroot-fixture",@"/var/mobile/Containers/Shared/AppGroup/.jbroot-",@"/var/mobile/Containers/Shared/AppGroup/.jbroot-bad_",@"/var/mobile/Containers/Shared/AppGroup/.jbroot-中文"];
                for(NSString *value in bad) {
                    must(STPathsUserRootLength(value)==0,"invalid-root-length-zero");
                    must(!STPathsUserRoot(value),"invalid-not-root");
                }
            } else {
                NSString *parent=NSProcessInfo.processInfo.environment[@"ST_PATHS_INPUT_TEMP_PARENT"];
                BOOL isDirectory=NO;
                must(parent.length>0&&[NSFileManager.defaultManager fileExistsAtPath:parent isDirectory:&isDirectory]&&isDirectory,"runner-owned-temp-parent");
                owned=[parent stringByAppendingPathComponent:[@"input-" stringByAppendingString:NSUUID.UUID.UUIDString]];
                must([NSFileManager.defaultManager createDirectoryAtPath:owned withIntermediateDirectories:NO attributes:nil error:NULL],"create-owned-temp");
                NSString *image=[owned stringByAppendingPathComponent:@"SwapTunePrefs"];
                NSString *aliasPath=[image.stringByDeletingLastPathComponent stringByAppendingPathComponent:@".jbroot"];
                if([mode isEqual:@"broken_alias"]) {
                    NSString *absent=[owned stringByAppendingPathComponent:@"absent-target"];
                    must(symlink(absent.fileSystemRepresentation,aliasPath.fileSystemRepresentation)==0,"create-owned-dangling-alias");
                }
                NSString *alias=STPathsCanonical(aliasPath);
                must(alias==nil,"missing-canonical-is-nil");
                // Exact expression used by STPathsDiscover at the observed crash.
                conversionStage="root-check";
                BOOL accepted=STPathsUserRoot(alias ?: @"");
                conversionStage="assertion";must(!accepted,"missing-alias-skipped");
                emptyCandidate(alias);
            }
            must(stpRoot==nil&&stpDirectory==nil&&stpOnce==0,"no-real-root-discovery");
        } @catch(NSException *exception) {
            fprintf(stderr,"PATHS_INPUT_EXCEPTION %s %s %s\n",caseName,conversionStage,exception.name.UTF8String);
            return 86;
        } @finally {
            if(owned)must([NSFileManager.defaultManager removeItemAtPath:owned error:NULL],"remove-owned-temp");
        }
        printf("NATIVE_PATHS_INPUT_PASS %s %u checks; RELEASE_CONVERSION_NOT_DEVICE\n",caseName,checks);
    }
    return 0;
}
