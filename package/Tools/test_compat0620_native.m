// Future approved Darwin/GitHub only. Real adapters; synthetic dependency data.
#import <Foundation/Foundation.h>
#import "STKernel.h"
#import "STSafetyCore.h"
#import "STBandPathCore.h"
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
static const uint8_t *gSystemInfo;
static unsigned checks;
#define T(c,label) do { checks++;if(!(c)){fprintf(stderr,"COMPAT_NATIVE_FAIL %s\n",label);abort();}}while(0)
#include "CompatAdapters.inc"
int main(void) { @autoreleasepool {
    uint64_t words[11]={0x21000000,0xfffffff007004000ULL,0,0,0xfffffff028004000ULL,0xfffffff000000000ULL,0,0x800000000ULL,0x100000000ULL,0,0};
    STKernelConstants c;STLocalCapIssue issue={0};NSString *error=nil;
    gSystemInfo=(const uint8_t *)words;
    T(STKernelConstantsReadDetailed(&c,&error,&issue)&&c.virtualSize==0&&c.kernelBase==words[4],"zero-size-adapter");
    T(issue.stage==STLocalCapStageNone&&issue.kind==STLocalCapKindNone,"success-issue-clear");
    words[6]=1;T(!STKernelConstantsReadDetailed(&c,&error,&issue)&&issue.code==EPROTO,"bad-size-adapter");
    words[6]=0;words[4]+=0x4000;T(!STKernelConstantsReadDetailed(&c,&error,&issue),"bad-base-adapter");words[4]-=0x4000;
    gSystemInfo=NULL;T(!STKernelConstantsReadDetailed(&c,&error,&issue)&&issue.code==ENOENT,"missing-constants-adapter");
    NSString *raw=@"/private/var/containers/Bundle/Application/57DA1401-157B-411F-B0AB-E83515CB4193/Minis.app/Minis";
    T(STBandMainPath(raw),"private-path-adapter");
    T(STBandMainPath([@"/rootfs" stringByAppendingString:raw]),"rootfs-path-adapter");
    T(!STBandMainPath([raw stringByAppendingString:@"/../Minis"]),"dot-adapter-refused");
    T(!STBandMainPath(@"/private/var/containers/Bundle/Application/57DA1401-157B-411F-B0AB-E83515CB4193/Minis.app/PlugIns/Widget.appex/Widget"),"nested-extension-adapter-refused");
    const char embedded[]="/var/containers/Bundle/Application/57DA1401-157B-411F-B0AB-E83515CB4193/Minis.app/Minis\0bad";
    NSString *withNul=[[NSString alloc] initWithBytes:embedded length:sizeof(embedded)-1 encoding:NSUTF8StringEncoding];
    T(withNul&&!STBandMainPath(withNul),"embedded-null-adapter");
    NSDictionary *info=@{@"CFBundleIdentifier":@"com.openminis.app",@"CFBundlePackageType":@"APPL",@"CFBundleExecutable":@"Minis"};
    T(STBandMainInfo(raw,info),"main-info-positive");
    NSMutableDictionary *bad=[info mutableCopy];bad[@"NSExtension"]=@{};T(!STBandMainInfo(raw,bad),"extension-info-refused");
    bad=[info mutableCopy];bad[@"CFBundleExecutable"]=@"Other";T(!STBandMainInfo(raw,bad),"executable-mismatch-refused");
    bad=[info mutableCopy];bad[@"CFBundleIdentifier"]=@"com.apple.any";T(!STBandMainInfo(raw,bad),"system-info-refused");
    printf("COMPAT_NATIVE_PASS %u checks; REAL_ADAPTERS_FAKE_DATA_NOT_DEVICE\n",checks);
 }return 0;}
