// SPDX-License-Identifier: MIT
#ifndef ST_BOOT_IDENTITY_H
#define ST_BOOT_IDENTITY_H
#import <Foundation/Foundation.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <string.h>
#include "STBootSessionCore.h"
// Shared by daemon, process protection and Preferences. The time pair remains
// observation data for legacy decoding; only a validated session UUID is identity.
static inline BOOL STBootUUIDObject(id value) {
    if(![value isKindOfClass:NSString.class]||[value length]!=36)return NO;
    const char *s=[value UTF8String];return s&&STBSValidUUID(s,[value lengthOfBytesUsingEncoding:NSUTF8StringEncoding]+1);
}
static inline BOOL STBootWhole(id value) {
    return [value isKindOfClass:NSNumber.class]&&CFGetTypeID((__bridge CFTypeRef)value)==CFNumberGetTypeID()&&
        strchr("cCsSiIlLqQ",[value objCType][0])&&[value compare:@([value longLongValue])]==NSOrderedSame;
}
static inline BOOL STBootValid(id boot) {
    if(![boot isKindOfClass:NSDictionary.class]||([boot count]!=2&&[boot count]!=3))return NO;
    if(!STBootWhole(boot[@"seconds"])||[boot[@"seconds"] longLongValue]<=0||
       !STBootWhole(boot[@"microseconds"])||[boot[@"microseconds"] longLongValue]<0||[boot[@"microseconds"] longLongValue]>=1000000)return NO;
    return [boot count]==2?!boot[@"sessionUUID"]:STBootUUIDObject(boot[@"sessionUUID"]);
}
static inline BOOL STBootModern(id boot) {return STBootValid(boot)&&STBootUUIDObject(boot[@"sessionUUID"]);}
static inline BOOL STBootSame(id a,id b) {
    return STBootModern(a)&&STBootModern(b)&&[a[@"sessionUUID"] isEqual:b[@"sessionUUID"]];
}
static inline NSString *STBootStamp(id boot) {
    if(!STBootValid(boot))return nil;
    return STBootModern(boot)?[@"session:" stringByAppendingString:boot[@"sessionUUID"]]:
        [NSString stringWithFormat:@"%lld:%d",[boot[@"seconds"] longLongValue],[boot[@"microseconds"] intValue]];
}
static inline NSDictionary *STBootRead(void) {
    char uuid[37]={0};size_t n=sizeof(uuid);
    if(sysctlbyname("kern.bootsessionuuid",uuid,&n,NULL,0)||!STBSValidUUID(uuid,n))return nil;
    struct timeval t={0};n=sizeof(t);
    if(sysctlbyname("kern.boottime",&t,&n,NULL,0)||n!=sizeof(t)||t.tv_sec<=0||t.tv_usec<0||t.tv_usec>=1000000)return nil;
    // Recheck across the observation read, never combine two different sessions.
    char again[37]={0};n=sizeof(again);
    if(sysctlbyname("kern.bootsessionuuid",again,&n,NULL,0)||!STBSSameUUID(uuid,sizeof(uuid),again,n))return nil;
    return @{@"seconds":@((long long)t.tv_sec),@"microseconds":@((long long)t.tv_usec),@"sessionUUID":[NSString stringWithUTF8String:uuid]};
}
static inline BOOL STBootLegacyNeedsHold(NSDictionary *journal,NSDictionary *current) {
    if(!journal||STBootModern(journal[@"boot"]))return NO;
    NSString *seen=journal[@"legacyObservedSession"],*now=current[@"sessionUUID"];
    if(!STBootUUIDObject(now)|| (seen&&!STBootUUIDObject(seen)))return YES;
    return STBSLegacyHold(seen.UTF8String,seen?37:0,now.UTF8String,37);
}
static inline BOOL STBootLegacyReceiptBound(id status,id journal,NSDictionary *current) {
    if(![status isKindOfClass:NSDictionary.class]||![journal isKindOfClass:NSDictionary.class]||
       !STBootValid(journal[@"boot"])||STBootModern(journal[@"boot"])||!STBootModern(current)||
       ![journal[@"legacyObservedSession"] isEqual:current[@"sessionUUID"]])return NO;
    id lifecycle=status[@"lifecycle"],recovery=status[@"recovery"];
    if(![lifecycle isKindOfClass:NSDictionary.class]||![recovery isKindOfClass:NSDictionary.class])return NO;
    return [status[@"state"] isEqual:@"conflict"]&&[lifecycle[@"operation"] isEqual:@"legacy-hold"]&&
        [lifecycle[@"journalSnapshot"] isEqual:journal]&&[recovery[@"journalSnapshot"] isEqual:journal];
}
// End shared boot identity definitions.
#endif
