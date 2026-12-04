// SPDX-License-Identifier: MIT
// Retains upstream JSON/info/check display. Mutation routes are explicit and
// separate; read-only commands never migrate, create config or load services.
#import <Foundation/Foundation.h>
#import "STProbe.h"
#import "STKernel.h"
#import "STLocate.h"
#import "STBand.h"
#import "STStats.h"
#import "STSwapFiles.h"
#import "STPaths.h"
#import "STPolicy.h"
#import "STMutations.h"
#import "STMaintenance.h"
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include <sysexits.h>
#include <notify.h>
#ifndef APELIN_VERSION
#define APELIN_VERSION "0.6.14"
#endif
#ifndef APELIN_BUILD_ID
#define APELIN_BUILD_ID "local-unbuilt"
#endif
static NSString *const STToolName=@"swaptune";
#pragma mark - json

static void STJSONString(FILE *out, NSString *value) {
    const char *text = value.UTF8String ?: "";
    fputc('"', out);
    for (const unsigned char *cursor = (const unsigned char *)text; *cursor; cursor++) {
        switch (*cursor) {
            case '"':  fputs("\\\"", out); break;
            case '\\': fputs("\\\\", out); break;
            case '\n': fputs("\\n", out); break;
            case '\r': fputs("\\r", out); break;
            case '\t': fputs("\\t", out); break;
            default:
                if (*cursor < 0x20) {
                    fprintf(out, "\\u%04x", *cursor);
                } else {
                    fputc(*cursor, out);
                }
                break;
        }
    }
    fputc('"', out);
}

static void STJSONValue(FILE *out, STItem *item) {
    switch (item.kind) {
        case STKindInt:
            fprintf(out, "%d", (int)item.signedValue);
            break;
        case STKindUInt64:
        case STKindBytes:
            fprintf(out, "%llu", item.unsignedValue);
            break;
        case STKindString:
            STJSONString(out, item.textValue ?: @"");
            break;
        case STKindSwapUsage:
            fprintf(out,
                    "{\"total\":%llu,\"available\":%llu,\"used\":%llu,"
                    "\"pageSize\":%u,\"encrypted\":%s}",
                    item.swapTotalBytes, item.swapAvailableBytes, item.swapUsedBytes,
                    item.swapPageSize, item.swapEncrypted ? "true" : "false");
            break;
        case STKindDisk:
            fprintf(out, "{\"freeBytes\":%llu,\"totalBytes\":%llu,\"blockSize\":%llu}",
                    item.diskFreeBytes, item.diskTotalBytes, item.diskBlockSize);
            break;
        case STKindRaw:
            fprintf(out, "{\"hex\":\"%s\"}", item.rawHex.UTF8String ?: "");
            break;
    }
}

static void STJSONItem(FILE *out, STItem *item, BOOL isLast) {
    fprintf(out, "  {\n");
    fprintf(out, "    \"name\": ");
    STJSONString(out, item.name);
    fprintf(out, ",\n    \"category\": ");
    STJSONString(out, item.category);
    fprintf(out, ",\n    \"present\": %s", item.present ? "true" : "false");
    fprintf(out, ",\n    \"state\": ");
    STJSONString(out, item.stateLabel);

    if (item.present) {
        fprintf(out, ",\n    \"type\": ");
        STJSONString(out, item.typeLabel);
        if (item.kind != STKindDisk) {
            fprintf(out, ",\n    \"size\": %lu", (unsigned long)item.rawSize);
        }
        fprintf(out, ",\n    \"value\": ");
        STJSONValue(out, item);
    } else {
        fprintf(out, ",\n    \"type\": null");
        fprintf(out, ",\n    \"errno\": %d", item.errorNumber);
        fprintf(out, ",\n    \"error\": ");
        STJSONString(out, item.errorLabel);
        fprintf(out, ",\n    \"value\": null");
    }

    fprintf(out, ",\n    \"display\": ");
    STJSONString(out, item.present ? item.valueSummary : item.errorLabel);
    fprintf(out, ",\n    \"description\": ");
    STJSONString(out, item.note);
    fprintf(out, "\n  }%s\n", isLast ? "" : ",");
}

#pragma mark - info / check

static NSString *STGroupTitle(NSString *category) {
    if ([category isEqualToString:STCategoryDevice]) {
        return @"device";
    }
    if ([category isEqualToString:STCategorySwap]) {
        return @"swap";
    }
    if ([category isEqualToString:STCategoryMemoryStatus]) {
        return @"memorystatus (freezer / jetsam swap)";
    }
    if ([category isEqualToString:STCategoryVM]) {
        return @"vm (paging targets)";
    }
    if ([category isEqualToString:STCategoryDisk]) {
        return @"flash";
    }
    return category;
}

static NSUInteger STNameWidth(NSArray<STItem *> *items) {
    NSUInteger width = 0;
    for (STItem *item in items) {
        width = MAX(width, item.name.length);
    }
    return width;
}

static int STRunInfo(BOOL asJSON) {
    NSArray<STItem *> *items = STProbeAll();

    if (asJSON) {
        fprintf(stdout, "[\n");
        for (NSUInteger index = 0; index < items.count; index++) {
            STJSONItem(stdout, items[index], index + 1 == items.count);
        }
        fprintf(stdout, "]\n");
        return EX_OK;
    }

    NSUInteger width = STNameWidth(items);
    NSUInteger present = 0;
    for (STItem *item in items) {
        if (item.present) {
            present++;
        }
    }

    printf("%s %s (%s)\n",
           STToolName.UTF8String, APELIN_VERSION, APELIN_BUILD_ID);
    printf("read-only probe: %lu sysctls and statfs, nothing is written\n\n",
           (unsigned long)items.count);

    NSString *currentGroup = nil;
    for (STItem *item in items) {
        if (currentGroup == nil || ![item.category isEqualToString:currentGroup]) {
            if (currentGroup != nil) {
                printf("\n");
            }
            currentGroup = item.category;
            printf("%s\n", STGroupTitle(currentGroup).UTF8String);
        }
        printf("  %-*s  %-8s  %s\n",
               (int)width, item.name.UTF8String,
               item.stateLabel.UTF8String,
               (item.present ? item.valueSummary : item.errorLabel).UTF8String);
        printf("  %-*s             %s\n",
               (int)width, "", item.note.UTF8String);
    }

    printf("\n%lu of %lu entries read on this device.\n",
           (unsigned long)present, (unsigned long)items.count);
    return EX_OK;
}

static int STRunCheck(void) {
    NSArray<STItem *> *all = STProbeAll();
    NSMutableArray<STItem *> *tunables = [NSMutableArray array];
    for (STItem *item in all) {
        if ([item.category isEqualToString:STCategoryDevice] ||
            [item.category isEqualToString:STCategoryDisk]) {
            continue;
        }
        [tunables addObject:item];
    }

    NSString *machine = @"?";
    NSString *osversion = @"?";
    for (STItem *item in all) {
        if ([item.name isEqualToString:@"hw.machine"] && item.present && item.textValue) {
            machine = item.textValue;
        }
        if ([item.name isEqualToString:@"kern.osversion"] && item.present && item.textValue) {
            osversion = item.textValue;
        }
    }
    NSOperatingSystemVersion os = NSProcessInfo.processInfo.operatingSystemVersion;

    NSUInteger width = STNameWidth(tunables);
    NSMutableArray<STItem *> *readable = [NSMutableArray array];
    NSMutableArray<STItem *> *unreadable = [NSMutableArray array];
    NSUInteger memoryStatusReadable = 0;
    NSUInteger memoryStatusTotal = 0;

    for (STItem *item in tunables) {
        BOOL isMemoryStatus = [item.category isEqualToString:STCategoryMemoryStatus];
        if (isMemoryStatus) {
            memoryStatusTotal++;
        }
        if (item.present) {
            [readable addObject:item];
            if (isMemoryStatus) {
                memoryStatusReadable++;
            }
        } else {
            [unreadable addObject:item];
        }
    }

    printf("%s check: %s, iOS %ld.%ld.%ld (%s)\n",
           STToolName.UTF8String, machine.UTF8String,
           (long)os.majorVersion, (long)os.minorVersion, (long)os.patchVersion,
           osversion.UTF8String);
    printf("%lu tunables probed, read-only via sysctlbyname\n\n",
           (unsigned long)tunables.count);

    printf("readable (%lu/%lu):\n", (unsigned long)readable.count,
           (unsigned long)tunables.count);
    if (readable.count == 0) {
        printf("  (none)\n");
    }
    for (STItem *item in readable) {
        printf("  %-*s  %s\n",
               (int)width, item.name.UTF8String, item.valueSummary.UTF8String);
    }

    printf("\nnot readable (%lu/%lu):\n", (unsigned long)unreadable.count,
           (unsigned long)tunables.count);
    if (unreadable.count == 0) {
        printf("  (none)\n");
    }
    for (STItem *item in unreadable) {
        printf("  %-*s  %s\n",
               (int)width, item.name.UTF8String, item.errorLabel.UTF8String);
    }

    printf("\nconclusion: %lu of %lu tunables are readable with a plain sysctl read "
           "(memorystatus %lu/%lu); ",
           (unsigned long)readable.count, (unsigned long)tunables.count,
           (unsigned long)memoryStatusReadable, (unsigned long)memoryStatusTotal);
    if (readable.count == tunables.count) {
        printf("all listed knobs are readable; this does not prove writable or safe tuning.\n");
    } else {
        printf("%lu are unavailable/gated or missing on this build, "
               "so sysctl-only tuning can cover only the readable ones.\n",
               (unsigned long)unreadable.count);
    }
    return EX_OK;
}

#pragma mark - safe commands
static BOOL STParseInteger(NSString *text,long long *value) {
    const char *p=text.UTF8String;if(!p||!*p||isspace((unsigned char)*p))return NO;
    char *end=NULL;errno=0;long long n=strtoll(p,&end,10);
    if(errno||end==p||*end)return NO;*value=n;return YES;
}
static void STPrintUsage(FILE *out) {
    fputs("usage: swaptune [info --json] | check | status [--json] | report\n"
          "       set <key> <value> [--dry-run] | set <key> --info\n"
          "       settings [enable|disable|target <key> <value>|clear-targets]\n"
          "       apply [--dry-run] | backup save|show|restore | restore [--dry-run]\n"
          "       protect [list|add <id>|remove <id>|apply] | band <pid>\n"
          "       migration status [--json] (read-only)\n"
          "       budget [status] [--json] (read-only)\n"
          "       budget renew --confirm-budget-reset [--json] [--dry-run]\n"
          "       migration apply|resume|rollback --maintenance-confirmed (native validation required)\n"
          "       klocate | swapfind | clean --dry-run | stats [all] | watch [5...3600]\n"
          "Default is inspection; no install/startup apply, cleanup or elevation.\n"
          "Ordinary whitelist writes remain closed; only the separately confirmed budget action may attempt once.\n"
          "Budget reset is NOT reversible: may permit extra NAND writes, changes window/statistics, no automatic retry.\n"
          "Capacity is saved only; generic sysctl/kernel writes and priority changes are unavailable.\n"
          "Readability/diagnostic candidates do NOT prove permission or correct addresses.\n",out);
}
static void STPrintKnobInfo(NSString *name) {
    name=STKnobCanonicalName(name)?:name;STItem *item=STProbeNamed(name);
    if(!item){puts("unknown whitelist key");return;}
    long long low=0,high=0;BOOL writable=STKnobRange(name,&low,&high,NULL);
    printf("%s: %s\nnow: %s\nwhitelisted: %s; range %lld...%lld\n",
        name.UTF8String,item.note.UTF8String,(item.present?item.valueSummary:item.errorLabel).UTF8String,writable?"yes (sysctl may refuse)":"no",low,high);
}
static int STRunStatus(BOOL json) {
    NSDictionary *settings=STCurrentSettings();
    id targets=settings[@"targets"];if(![targets isKindOfClass:NSDictionary.class])targets=@{};
    NSMutableArray *rows=[NSMutableArray array];NSUInteger pending=0;
    for(NSString *key in [[targets allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        STItem *item=STProbeNamed(key);id target=targets[key];
        BOOL equal=item.present&&item.kind==STKindInt&&[target isKindOfClass:NSNumber.class]&&item.signedValue==[target longLongValue];
        if(!equal)pending++;
        [rows addObject:@{@"key":key,@"target":target,@"current":item.present?item.valueSummary:@"unreadable",@"state":equal?@"equal_now":@"pending"}];
    }
    NSDictionary *status=@{@"tuning_enabled":@(STPolicyTuningEnabled()),@"sysctlWritesAvailable":@(STPolicyRuntimeMutationAvailable()),@"targets":rows,@"pending":@(pending),@"lastTransaction":STMutationStatus(),@"capacityState":@"saved_only_unverified",@"protectionState":@"saved_only_unverified",@"kernelWritesAvailable":@NO,@"cleanupAvailable":@NO};
    if(json) {
        NSData *bytes=[NSJSONSerialization dataWithJSONObject:status options:NSJSONWritingPrettyPrinted error:NULL];
        if(!bytes)return EX_DATAERR;fwrite(bytes.bytes,1,bytes.length,stdout);puts("");
    } else {
        printf("mode: %s; %lu explicit sysctl targets, %lu pending\n",STPolicyTuningEnabled()?"explicit permission (not automatic)":"inspection only",(unsigned long)[targets count],(unsigned long)pending);
        for(NSDictionary *row in rows)printf("%s: %s, current %s\n",[row[@"key"] UTF8String],[row[@"state"] UTF8String],[row[@"current"] UTF8String]);
        printf("capacity/protection: saved only, NOT applied; last transaction %s\n",[STMutationStatus()[@"state"] UTF8String]);
    }
    return pending?EX_SOFTWARE:EX_OK;
}
static int STRunSettings(NSArray<NSString *> *words,BOOL dryRun) {
    if(words.count==0) {
        printf("settings path: %s\n%s\n",STPathsPreference(ST_SETTINGS_LEAF).UTF8String?:"unresolved",STCurrentSettings().description.UTF8String);
        return STRunStatus(NO);
    }
    NSString *action=words[0];NSString *error=nil;BOOL ok=NO;
    if(words.count==1&&([action isEqual:@"enable"]||[action isEqual:@"disable"])) {
        if(dryRun){puts("dry run: no permission saved");return EX_OK;}
        if([action isEqual:@"enable"]&&!STPolicyRuntimeMutationAvailable()){fputs("real parameter writes not released; no permission saved\n",stderr);return EX_UNAVAILABLE;}
        ok=STSaveSetting(@"tuning_enabled",[action isEqual:@"enable"]?@YES:@NO,&error);
    } else if(words.count==1&&[action isEqual:@"clear-targets"]) {
        if(dryRun){puts("dry run: no targets changed");return EX_OK;}
        ok=STSaveSetting(@"targets",@{},&error);
    } else if(words.count==3&&[action isEqual:@"target"]) {
        NSString *key=STKnobCanonicalName(words[1]);long long n=0,low=0,high=0;
        if(!key||!STParseInteger(words[2],&n)||!STKnobRange(key,&low,&high,&error)||n<low||n>high)return EX_DATAERR;
        if(dryRun){printf("dry run: would store %s=%lld, NOT apply\n",key.UTF8String,n);return EX_OK;}
        NSError *failure=nil;BOOL changed=NO;
        ok=STPathsUpdateObject(ST_SETTINGS_LEAF,^id(id old){
            NSMutableDictionary *next=[old isKindOfClass:NSDictionary.class]?[old mutableCopy]:[NSMutableDictionary dictionary];
            id previous=next[@"targets"];NSMutableDictionary *targets=[previous isKindOfClass:NSDictionary.class]?[previous mutableCopy]:[NSMutableDictionary dictionary];
            targets[key]=@(n);next[@"targets"]=targets;return next;
        },&changed,&failure);error=failure.localizedDescription;
    } else return EX_USAGE;
    if(!ok){fprintf(stderr,"settings save failed: %s\n",error.UTF8String?:"unknown");return EX_CANTCREAT;}
    puts("settings saved, read back and notification sent; no kernel apply was performed");return EX_OK;
}
static int STRunProtect(NSArray<NSString *> *words,BOOL dryRun) {
    if(words.count==0||(words.count==1&&[words[0] isEqual:@"list"])) {
        for(NSString *identifier in STBandProtectedIdentifiers())puts(identifier.UTF8String);
        puts("list is saved only; priority protection NOT applied on this candidate");return EX_OK;
    }
    if(words.count==1&&[words[0] isEqual:@"apply"]){fputs("protection restore semantics unverified; no priority set\n",stderr);return EX_UNAVAILABLE;}
    if(words.count!=2||![@[@"add",@"remove"] containsObject:words[0]])return EX_USAGE;
    if(dryRun){puts("dry run: list unchanged");return EX_OK;}
    NSString *error=nil;BOOL ok=[words[0] isEqual:@"add"]?STBandAddProtected(words[1],&error):STBandRemoveProtected(words[1],&error);
    if(!ok){fprintf(stderr,"list: %s\n",error.UTF8String);return EX_CANTCREAT;}
    puts("list saved and read back; this is NOT active process protection");return EX_OK;
}
static int STApplySettings(BOOL dryRun) {
    NSDictionary *settings=STCurrentSettings();
    // Saved capacity/protection choices must not be silently skipped while an
    // unrelated sysctl is changed and the overall operation reported success.
    if(settings[@"capacity_mb"]||[settings[@"swap_all_apps"] boolValue]||STBandProtectedIdentifiers().count) {
        fputs("apply blocked before any write: saved capacity/swap-all/protection is not validated on this kernel\n",stderr);return EX_UNAVAILABLE;
    }
    return STMutationApplySaved(settings,dryRun);
}
static int STRunWatch(NSArray<NSString *> *words,BOOL dryRun) {
    long long interval=15;
    if(words.count>1||(words.count==1&&(!STParseInteger(words[0],&interval)||interval<5||interval>3600)))return EX_USAGE;
    if(dryRun){puts("dry run: inspection-only watch, no startup apply or cleanup");return EX_OK;}
    puts("inspection-only watch: initial read and readback on settings notifications; no automatic apply or cleanup");
    int notification=-1;
    if(notify_register_check(STPathsSettingsChangedNotification.UTF8String,&notification)!=NOTIFY_STATUS_OK)return EX_UNAVAILABLE;
    __block int result=EX_OK;
    @try {
        while(!STPolicyCanceled()) {
            @autoreleasepool {
                int changed=0;notify_check(notification,&changed);
                if(changed){printf("settings notification: %s\n",STCurrentSettings().description.UTF8String);result=STRunStatus(NO);}
                struct timespec remaining={(time_t)interval,0};
                while(nanosleep(&remaining,&remaining)!=0&&errno==EINTR&&!STPolicyCanceled()){}
            }
        }
    } @finally {notify_cancel(notification);}
    return STPolicyCanceled()?EX_TEMPFAIL:result;
}
static void STReportLogTail(void) {
    // Keep the upstream 4KiB report window, but read the resolved bootstrap log
    // with no symlink following and no truncation or new file creation.
    NSString *root=STPathsBootstrapRoot();if(!root){puts("log unavailable: no current root");return;}
    NSString *path=[root stringByAppendingPathComponent:@"var/log/swaptune-apply.log"];
    int fd=open(path.fileSystemRepresentation,O_RDONLY|O_NOFOLLOW|O_CLOEXEC);
    struct stat info;
    if(fd<0||fstat(fd,&info)||!S_ISREG(info.st_mode)){if(fd>=0)close(fd);puts("no verified daemon log");return;}
    off_t offset=info.st_size>4096?info.st_size-4096:0;
    char bytes[4096];ssize_t count=pread(fd,bytes,sizeof(bytes),offset);close(fd);
    if(count>0)fwrite(bytes,1,(size_t)count,stdout);puts("");
}
static int STRunMigrationInventory(BOOL json);
static int STRunReport(void) {
    puts("swaptune report: READ-ONLY; diagnostic candidates are not write authorization");
    printf("version %s build %s; preferences %s\n",APELIN_VERSION,APELIN_BUILD_ID,STPathsPreferencesDirectory().UTF8String?:"unresolved");
    NSString *why=nil;
    printf("scoped target: %s\n",STPolicyTargetSupported(&why)?"matched (not runtime-validated)":why.UTF8String);
    puts("\n=== check ===");int check=STRunCheck();
    puts("\n=== settings ===");int settings=STRunSettings(@[],NO);
    int locate=EX_UNAVAILABLE,swap=EX_UNAVAILABLE;
    if(geteuid()==0&&STPolicyTargetSupported(NULL)) {
        puts("\n=== klocate (diagnostic only) ===");locate=STLocateRun();
        puts("\n=== swapfind (diagnostic only) ===");swap=STLocateSwapRun();
    } else puts("kernel sections skipped (root and target required; no automatic elevation)");
    puts("\n=== apply preflight dry-run ===");int plan=STApplySettings(YES);
    puts("\n=== swap files (inspection only) ===");int clean=STSwapFilesCleanRun(YES);
    puts("\n=== log tail ===");STReportLogTail();
    printf("report results: check=%d settings=%d klocate=%d swapfind=%d plan=%d files=%d\n",check,settings,locate,swap,plan,clean);
    return (check||settings||locate||swap||plan||clean)?EX_UNAVAILABLE:EX_OK;
}
static int STRunMigrationInventory(BOOL json) {
    NSError *error=nil;NSDictionary *inventory=STPathsMigrationInventory(&error);
    if(json) {
        NSData *bytes=[NSJSONSerialization dataWithJSONObject:inventory options:NSJSONWritingPrettyPrinted error:NULL];
        if(!bytes)return EX_DATAERR;fwrite(bytes.bytes,1,bytes.length,stdout);puts("");
    } else {
        printf("migration: %s; capture/runtime gate CLOSED; inspection performed no writes\n",[inventory[@"state"] UTF8String]);
        for(NSDictionary *row in inventory[@"sources"])printf("  %s / %s: %s%s\n",[row[@"directory"] UTF8String]?:"?",[row[@"leaf"] UTF8String]?:"?",[row[@"state"] UTF8String],[row[@"alias"] boolValue]?" (alias)":"");
        for(NSDictionary *row in inventory[@"captures"])printf("  retained capture %s: %s\n",[row[@"slot"] UTF8String]?:"?",[row[@"state"] UTF8String]);
        if(error)fprintf(stderr,"migration scan incomplete: %s\n",error.localizedDescription.UTF8String);
    }
    return [inventory[@"complete"] boolValue]&&[inventory[@"state"] isEqual:@"current_only"]?EX_OK:EX_UNAVAILABLE;
}

static int STRunBudget(NSArray<NSString *> *words,BOOL confirmed,BOOL dry,BOOL json) {
    if(words.count>1)return EX_USAGE;
    NSString *action=words.count?words[0]:@"status";
    BOOL renew=[action isEqual:@"renew"];
    if(!renew&&![action isEqual:@"status"])return EX_USAGE;
    if(!renew&&(confirmed||dry))return EX_USAGE;
    if(renew&&!confirmed&&!dry){fputs("budget reset requires --confirm-budget-reset; same-value write changes the window and is not reversible\n",stderr);return EX_NOPERM;}
    if(renew&&!dry) {
        fputs("Manual budget attempt only: 100-to-100 restarts the window/statistics, may permit extra NAND I/O, and cannot be rolled back. No retry.\n",stderr);
        fflush(stderr);
    }
    NSDictionary *report=STBudgetCommand(renew,confirmed,dry);
    if(json) {
        NSData *data=[NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted error:NULL];
        if(!data){fputs("budget result serialization failed; do not repeat a submitted action\n",stderr);return EX_SOFTWARE;}
        fwrite(data.bytes,1,data.length,stdout);puts("");
    } else {
        printf("budget: %s; write attempts %u; readback errno %d\n",[report[@"state"] UTF8String],[report[@"writeAttempts"] unsignedIntValue],[report[@"readbackErrno"] intValue]);
        for(NSDictionary *sample in report[@"samples"]) {
            printf("  sample %u (not atomic):\n",[sample[@"sequence"] unsignedIntValue]);
            for(NSDictionary *field in sample[@"fields"])printf("    %s: %s (%s)\n",[field[@"name"] UTF8String],[[field[@"value"] description] UTF8String],[field[@"state"] UTF8String]);
        }
        if([report[@"policyReason"] length])fprintf(stderr,"budget policy: %s\n",[report[@"policyReason"] UTF8String]);
        puts("Observed budget/window only; no freezing or Jetsam improvement verified. No automatic retry or rollback.");
    }
    if([report[@"canceledAfterSubmission"] boolValue])return EX_TEMPFAIL;
    if([report[@"commandCompleted"] boolValue])return EX_OK;
    int error=[report[@"errno"] intValue];
    if(error==EPERM||error==EACCES)return EX_NOPERM;
    if(error==ECANCELED)return EX_TEMPFAIL;
    return EX_UNAVAILABLE;
}

int main(int argc,char **argv) {
    (void)argc;(void)argv;setvbuf(stdout,NULL,_IOLBF,0);STPolicyInstallCancelHandlers();
    @autoreleasepool {
        NSArray *args=NSProcessInfo.processInfo.arguments;NSMutableArray *words=[NSMutableArray array];
        NSString *command=nil;BOOL json=NO,dry=NO,info=NO,maintenanceConfirmed=NO,budgetConfirmed=NO;
        for(NSUInteger i=1;i<args.count;i++) {
            NSString *arg=args[i];
            if([arg isEqual:@"--version"]){printf("swaptune %s (%s)\n",APELIN_VERSION,APELIN_BUILD_ID);return EX_OK;}
            if([@[@"--help",@"-h"] containsObject:arg]){STPrintUsage(stdout);return EX_OK;}
            if([@[@"--json",@"-j"] containsObject:arg]){json=YES;continue;}
            if([@[@"--dry-run",@"-n"] containsObject:arg]){dry=YES;continue;}
            if([arg isEqual:@"--info"]){info=YES;continue;}
            if([arg isEqual:@"--maintenance-confirmed"]){maintenanceConfirmed=YES;continue;}
            if([arg isEqual:@"--confirm-budget-reset"]){budgetConfirmed=YES;continue;}
            if([arg hasPrefix:@"-"]){STPrintUsage(stderr);return EX_USAGE;}
            if(!command)command=arg;else[words addObject:arg];
        }
        command=command?:@"info";
        if(json&&![@[@"info",@"status",@"backup",@"migration",@"budget"] containsObject:command])return EX_USAGE;
        if(info&&![command isEqual:@"set"])return EX_USAGE;
        if(maintenanceConfirmed&&![command isEqual:@"migration"])return EX_USAGE;
        if(budgetConfirmed&&![command isEqual:@"budget"])return EX_USAGE;
        if([command isEqual:@"budget"])return STRunBudget(words,budgetConfirmed,dry,json);
        if([command isEqual:@"info"])return (words.count||dry||info)?EX_USAGE:STRunInfo(json);
        if([command isEqual:@"check"])return (words.count||dry||info)?EX_USAGE:STRunCheck();
        if([command isEqual:@"report"])return (words.count||dry||info)?EX_USAGE:STRunReport();
        if([command isEqual:@"status"])return (words.count||dry||info)?EX_USAGE:STRunStatus(json);
        if([command isEqual:@"migration"]) {
            if(dry||info||words.count>1)return EX_USAGE;
            NSString *action=words.count?words[0]:@"status";
            if([action isEqual:@"status"])return maintenanceConfirmed?EX_USAGE:STRunMigrationInventory(json);
            if(![@[@"apply",@"resume",@"rollback"] containsObject:action])return EX_USAGE;
            if(!maintenanceConfirmed){fputs("migration is an explicit maintenance operation: known old writers must be stopped; no automatic stop or elevation\n",stderr);return EX_NOPERM;}
            NSDictionary *inventory=STPathsMigrationInventory(NULL);__block NSString *why=nil;
            BOOL hadDomain=NO;
            for(NSDictionary *row in inventory[@"sources"])if([row[@"leaf"] isEqual:@"dev.pear.swaptune.plist"])hadDomain=YES;
            BOOL needsDomainCheck=hadDomain;
            NSError *error=nil;
            NSDictionary *result=STPathsRunMaintenance(action,^BOOL{NSString *localReason=nil;BOOL permitted=STMaintenanceCheck(needsDomainCheck,&localReason);why=localReason;return permitted;},^BOOL{return STPolicyCanceled();},&error);
            NSData *data=[NSJSONSerialization dataWithJSONObject:result options:NSJSONWritingPrettyPrinted error:NULL];
            if(data){fwrite(data.bytes,1,data.length,stdout);puts("");}
            if(error||why)fprintf(stderr,"maintenance: %s\n",(error.localizedDescription?:why).UTF8String);
            BOOL success=[result[@"committed"] boolValue]||[result[@"noChangesNeeded"] boolValue]||([action isEqual:@"rollback"]&&[result[@"rolledBack"] boolValue]);
            return success?EX_OK:EX_UNAVAILABLE;
        }
        if([command isEqual:@"settings"])return STRunSettings(words,dry);
        if([command isEqual:@"set"]) {
            if(info&&words.count==1){STPrintKnobInfo(words[0]);return STKnobCanonicalName(words[0])?EX_OK:EX_USAGE;}
            if(words.count!=2||info)return EX_USAGE;
            NSString *key=STKnobCanonicalName(words[0]);long long value=0;
            if(!key||!STParseInteger(words[1],&value))return EX_DATAERR;
            return STMutationApply(@{key:@(value)},dry,NO);
        }
        if([command isEqual:@"apply"])return words.count?EX_USAGE:STApplySettings(dry);
        if([command isEqual:@"restore"])return (words.count||json)?EX_USAGE:STMutationRestore(dry);
        if([command isEqual:@"backup"]) {
            if(words.count!=1)return EX_USAGE;
            if([words[0] isEqual:@"show"])return dry?EX_USAGE:STMutationBackupShow(json);
            if(json)return EX_USAGE;
            if([words[0] isEqual:@"save"])return dry?EX_USAGE:STMutationBackupSave();
            if([words[0] isEqual:@"restore"])return STMutationRestore(dry);
            return EX_USAGE;
        }
        if([command isEqual:@"protect"])return STRunProtect(words,dry);
        if([command isEqual:@"band"]) {
            if(words.count!=1||dry)return EX_UNAVAILABLE;
            long long pid=0;if(!STParseInteger(words[0],&pid)||pid<=0||pid>INT32_MAX)return EX_USAGE;
            STPriorityEntry entry;int error=STBandQuery((pid_t)pid,&entry);
            if(error){fprintf(stderr,"priority read failed %d\n",error);return EX_UNAVAILABLE;}
            printf("pid %d effective priority %d (read-only; NOT requested/original priority)\n",entry.pid,entry.priority);return EX_OK;
        }
        if([command isEqual:@"klocate"]||[command isEqual:@"swapfind"]) {
            if(words.count||dry)return EX_USAGE;
            if(geteuid()!=0||!STPolicyTargetSupported(NULL))return EX_NOPERM;
            return [command isEqual:@"klocate"]?STLocateRun():STLocateSwapRun();
        }
        if([command isEqual:@"kset"]||[command isEqual:@"kwrite"]||[command isEqual:@"swapset"]) {
            fputs("raw kernel mutation unavailable: address identity/restore not validated; no write\n",stderr);return EX_UNAVAILABLE;
        }
        if([command isEqual:@"clean"])return words.count?EX_USAGE:STSwapFilesCleanRun(dry);
        if([command isEqual:@"stats"]) {
            if(dry||words.count>1||(words.count==1&&![words[0] isEqual:@"all"]))return EX_USAGE;
            return STStatsRun(words.count?0:40);
        }
        if([command isEqual:@"watch"])return STRunWatch(words,dry);
        STPrintUsage(stderr);return EX_USAGE;
    }
}
