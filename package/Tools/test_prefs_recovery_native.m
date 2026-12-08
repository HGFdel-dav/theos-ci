// Real extracted recovery display + strict boolean. No UIKit, disk or service.
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "StrictBoolean.inc"
#include "PrefsRecovery.inc"
static unsigned checks;
static void T(BOOL ok,const char *label) {
    checks++;if(!ok){fprintf(stderr,"PREFS_RECOVERY_FAIL %s\n",label);fflush(stderr);exit(73);}
}
static NSMutableDictionary *R(id journal) {
    NSMutableDictionary *r=[@{@"remainingKnobs":@0,@"remainingMainProtection":@0,
        @"remainingKeyboardProtection":@0,@"remainingCapacity":@NO} mutableCopy];
    if(journal)r[@"journalSnapshot"]=journal;return r;
}
static NSString *Text(id r) {return STPrefsRecoveryText(r?@{@"recovery":r}:@{});}
static void Has(id r,NSString *needle,const char *label) {
    id before=[r copy];NSString *out=Text(r);
    T([out containsString:needle],label);T(!r||[before isEqual:r],"input-unchanged");
}
static void absent(void) {
    for(id v in @[[NSNull null],@[],@"text",@1])Has(v,@"尚无可信恢复回执","missing-recovery");
    Has(nil,@"尚无可信恢复回执","missing-recovery");
    for(id v in @[[NSNull null],@[],@"text",@1])Has(R(v),@"尚无当前执行记录的可信读回","bad-journal");
    Has(R(nil),@"尚无当前执行记录的可信读回","missing-journal");
}
static void empty(void) {
    NSMutableDictionary *r=R(@{});Has(r,@"仍有参数 0 项、主App 0 项、键盘 0 项、容量 0 项记录。","empty-counts");
    Has(r,@"记录不等于仍在生效；未知不重放。","not-active-proof");
    Has(r,@"容量即时缩回尚未实现，关闭不等于全部恢复。","shrink-not-implemented");
    for(NSString *key in @[@"remainingKnobs",@"remainingMainProtection",@"remainingKeyboardProtection",@"remainingCapacity"]) {
        r=R(@{});r[key]=[key isEqual:@"remainingCapacity"]?@YES:@1;
        Has(r,@"空记录与恢复计数不符","empty-mismatch");
    }
}
static void mixed(void) {
    NSDictionary *j=@{@"knobs":@{@"one":@{},@"two":@{}},@"protectionRecords":@[
        @{@"origin":@"stband-v1"},@{@"origin":@"stkeyboard-v1"},@{@"origin":@"stkeyboard-v1"}],
        @"capacity":@{@"state":@"pending"}};
    NSMutableDictionary *r=R(j);r[@"remainingKnobs"]=@2;r[@"remainingMainProtection"]=@1;r[@"remainingKeyboardProtection"]=@2;r[@"remainingCapacity"]=@YES;
    Has(r,@"仍有参数 2 项、主App 1 项、键盘 2 项、容量 1 项记录。","mixed-counts");
    Has(r,@"未知不重放","mixed-unknown");
    r[@"legacyUnbound"]=@YES;Has(r,@"旧记录缺少启动编号", "legacy-unbound");
    Has(r,@"不重放、不自动撤销","legacy-no-replay");Has(r,@"尚未恢复","legacy-not-restored");
    [r removeObjectForKey:@"legacyUnbound"];
    Has(r,@"仍有参数 2 项、主App 1 项、键盘 2 项、容量 1 项记录。","mixed-capacity-true-cfboolean");
    for(id bad in @[@0,@1]) { r=R(j);r[@"remainingKnobs"]=@2;r[@"remainingMainProtection"]=@1;r[@"remainingKeyboardProtection"]=@2;r[@"remainingCapacity"]=bad;Has(r,@"容量恢复记录未知","mixed-capacity-number-rejected"); }
    r=R(j);r[@"remainingKnobs"]=@2;r[@"remainingMainProtection"]=@1;r[@"remainingKeyboardProtection"]=@2;r[@"remainingCapacity"]=@YES;r[@"legacyUnbound"]=@1;Has(r,@"仍有参数 2 项","legacy-marker-strict-bool");
}
static void integers(void) {
    for(NSString *key in @[@"remainingKnobs",@"remainingMainProtection",@"remainingKeyboardProtection"]) {
        for(id bad in @[@YES,@"0",@(-1),@0.5,[NSNull null],@[],@{}]) {
            NSMutableDictionary *r=R(@{});r[key]=bad;Has(r,@"恢复计数无效","bad-integer");
        }
        NSMutableDictionary *r=R(@{});[r removeObjectForKey:key];Has(r,@"恢复计数无效","missing-integer");
    }
}
static void boolean(void) {
    for(id bad in @[@0,@1,@"false",[NSNull null],@[],@{}]) {
        NSMutableDictionary *r=R(@{});r[@"remainingCapacity"]=bad;Has(r,@"容量恢复记录未知","bad-boolean");
    }
    NSMutableDictionary *r=R(@{});[r removeObjectForKey:@"remainingCapacity"];Has(r,@"容量恢复记录未知","missing-boolean");
}
static void shape(void) {
    for(id bad in @[[NSNull null],@[],@"bad",@0]) {
        Has(R(@{@"knobs":bad,@"protectionRecords":@[]}),@"恢复记录结构无效","bad-knobs");
    }
    for(id bad in @[[NSNull null],@{},@"bad",@0]) {
        Has(R(@{@"knobs":@{},@"protectionRecords":bad}),@"恢复记录结构无效","bad-record-list");
    }
    Has(R(@{@"knobs":@{}}),@"恢复记录结构无效","missing-record-list");
    Has(R(@{@"protectionRecords":@[]}),@"恢复记录结构无效","missing-knobs");
    for(id bad in @[[NSNull null],@[],@"bad",@0])
        Has(R(@{@"knobs":@{},@"protectionRecords":@[bad]}),@"保护记录无效","bad-record");
}
static void origin(void) {
    for(NSDictionary *bad in @[@{},@{@"origin":@"unknown"},@{@"origin":@0}])
        Has(R(@{@"knobs":@{},@"protectionRecords":@[bad]}),@"存在未知保护记录","unknown-origin");
}
static void capacityPresent(void) {
    NSDictionary *j=@{@"knobs":@{},@"protectionRecords":@[],@"capacity":@{@"policy":@"increase-only-19F77-v1",@"state":@"pending",@"before":@5,@"after":@8,@"previousAfter":@0}};
    NSMutableDictionary *r=R(j);r[@"remainingCapacity"]=@YES;
    Has(r,@"仍有参数 0 项、主App 0 项、键盘 0 项、容量 1 项记录。","present-capacity-true-display");
    for(id bad in @[@0,@1]) { r=R(j);r[@"remainingCapacity"]=bad;Has(r,@"容量恢复记录未知","present-capacity-number-rejected"); }
}
static void mismatch(void) {
    for(NSString *key in @[@"remainingKnobs",@"remainingMainProtection",@"remainingKeyboardProtection",@"remainingCapacity"]) {
        NSMutableDictionary *r=R(@{@"knobs":@{},@"protectionRecords":@[]});r[key]=[key isEqual:@"remainingCapacity"]?@YES:@1;
        Has(r,@"恢复计数与执行记录不符","mismatched-counts");
    }
    for(NSDictionary *j in @[@{@"knobs":@{@"a":@{}},@"protectionRecords":@[]},
        @{@"knobs":@{},@"protectionRecords":@[@{@"origin":@"stband-v1"}]},
        @{@"knobs":@{},@"protectionRecords":@[@{@"origin":@"stkeyboard-v1"}]},
        @{@"knobs":@{},@"protectionRecords":@[],@"capacity":[NSNull null]}])
        Has(R(j),@"恢复计数与执行记录不符","unreported-record");
    capacityPresent();
}
struct Case {const char *name;void (*run)(void);};
static const struct Case cases[]={{"absent",absent},{"empty",empty},{"mixed",mixed},{"integers",integers},{"boolean",boolean},{"shape",shape},{"origin",origin},{"mismatch",mismatch}};
int main(int argc,char **argv) {
    @autoreleasepool {
        if(argc>2)return 64;unsigned ran=0;
        for(unsigned i=0;i<sizeof(cases)/sizeof(cases[0]);i++)if(argc==1||!strcmp(argv[1],cases[i].name)){cases[i].run();ran++;}
        if(!ran)return 64;
        printf("PREFS_RECOVERY_PASS %u groups %u checks REAL_EXTRACTED_FOUNDATION_NOT_UI_OR_DEVICE\n",ran,checks);
    }
    return 0;
}
