// SPDX-License-Identifier: MIT
// Shared, header-only Foundation contract. No STPaths, process or input access.
#pragma once
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#include "STKeyboardPathCore.h"

NS_ASSUME_NONNULL_BEGIN
// Bundle identifiers are exact ASCII tokens, not paths or wildcard patterns.
static inline BOOL STKIdentifierValid(id _Nullable value) {
    if(![value isKindOfClass:NSString.class])return NO;
    NSString *text=value;const char *p=text.UTF8String;
    NSUInteger n=[text lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if(!p||!n||n>255||strlen(p)!=n)return NO;
    BOOL dot=NO;size_t part=0;
    for(size_t i=0;i<n;i++) {
        unsigned char c=(unsigned char)p[i];
        if(c=='.'){if(!part)return NO;part=0;dot=YES;continue;}
        if(!((c>='a'&&c<='z')||(c>='A'&&c<='Z')||(c>='0'&&c<='9')||c=='-'))return NO;
        part++;
    }
    NSString *lower=text.lowercaseString;
    return dot&&part&&![lower isEqual:@"com.apple"]&&![lower hasPrefix:@"com.apple."];
}
static inline BOOL STKBoolean(id _Nullable value) {
    return [value isKindOfClass:NSNumber.class]&&CFGetTypeID((__bridge CFTypeRef)value)==CFBooleanGetTypeID();
}
static inline BOOL STKSettingsValid(id _Nullable settings) {
    if(![settings isKindOfClass:NSDictionary.class])return NO;
    id enabled=settings[@"keyboard_protection_enabled"],targets=settings[@"keyboard_targets"];
    if(enabled&&!STKBoolean(enabled))return NO;
    if(!targets)return YES;
    if(![targets isKindOfClass:NSArray.class]||[targets count]>128)return NO;
    NSMutableSet *seen=[NSMutableSet set];
    for(id pair in targets) {
        if(![pair isKindOfClass:NSDictionary.class]||[pair count]!=2||
           !STKIdentifierValid(pair[@"parent"])||!STKIdentifierValid(pair[@"extension"])||
           [pair[@"parent"] isEqual:pair[@"extension"]]||[seen containsObject:pair])return NO;
        [seen addObject:pair];
    }
    return YES;
}
static inline BOOL STKEnabled(NSDictionary * _Nullable settings) {
    return STKSettingsValid(settings)&&[settings[@"keyboard_protection_enabled"] boolValue];
}
static inline NSArray<NSDictionary<NSString *,NSString *> *> * _Nullable STKTargets(NSDictionary * _Nullable settings) {
    if(!STKSettingsValid(settings))return nil;
    return settings[@"keyboard_targets"]?:@[];
}
static inline BOOL STKSelected(NSDictionary * _Nullable settings,NSString * _Nullable parent,NSString * _Nullable extension) {
    if(!STKIdentifierValid(parent)||!STKIdentifierValid(extension))return NO;
    for(NSDictionary *pair in STKTargets(settings))
        if([pair[@"parent"] isEqual:parent]&&[pair[@"extension"] isEqual:extension])return YES;
    return NO;
}
static inline NSDictionary<NSString *,NSString *> * _Nullable STKPathParts(NSString * _Nullable path) {
    if(![path isKindOfClass:NSString.class])return nil;
    const char *p=path.UTF8String;
    if(!p||strlen(p)!=[path lengthOfBytesUsingEncoding:NSUTF8StringEncoding])return nil;
    STKPParts parts={0};if(STKPClassify(p,&parts)!=STKPKeyboard)return nil;
    NSString *parent=[[NSString alloc] initWithBytes:p length:parts.parentLength encoding:NSUTF8StringEncoding];
    NSString *extension=[[NSString alloc] initWithBytes:p length:parts.extensionLength encoding:NSUTF8StringEncoding];
    if(!parent||!extension)return nil;
    return @{@"parentDirectory":parent,@"extensionDirectory":extension};
}
// Versions are opaque bounded strings, not numeric values to be coerced.
static inline BOOL STKText(id _Nullable value,NSUInteger limit,BOOL component) {
    if(![value isKindOfClass:NSString.class])return NO;
    NSString *text=value;const char *p=text.UTF8String;
    NSUInteger n=[text lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if(!p||!n||n>limit||strlen(p)!=n)return NO;
    for(NSUInteger i=0;i<n;i++) {
        unsigned char c=(unsigned char)p[i];
        if(c<32||c==127||c=='/'||c=='\\')return NO;
    }
    return !component||(![text isEqual:@"."]&&![text isEqual:@".."]);
}
static inline NSDictionary<NSString *,NSString *> * _Nullable STKIdentity(NSString * _Nullable path,
    NSDictionary * _Nullable parentInfo,NSDictionary * _Nullable extensionInfo) {
    NSDictionary *parts=STKPathParts(path);
    if(!parts||![parentInfo isKindOfClass:NSDictionary.class]||![extensionInfo isKindOfClass:NSDictionary.class])return nil;
    NSString *parent=parentInfo[@"CFBundleIdentifier"],*extension=extensionInfo[@"CFBundleIdentifier"];
    if(!STKIdentifierValid(parent)||!STKIdentifierValid(extension)||[parent isEqual:extension]||
       ![parentInfo[@"CFBundlePackageType"] isEqual:@"APPL"]||parentInfo[@"NSExtension"]||
       ![extensionInfo[@"CFBundlePackageType"] isEqual:@"XPC!"])return nil;
    id point=extensionInfo[@"NSExtension"];
    if(![point isKindOfClass:NSDictionary.class]||![point[@"NSExtensionPointIdentifier"] isEqual:@"com.apple.keyboard-service"])return nil;
    NSString *parentExe=parentInfo[@"CFBundleExecutable"],*extensionExe=extensionInfo[@"CFBundleExecutable"];
    if(!STKText(parentExe,255,YES)||!STKText(extensionExe,255,YES)||![path.lastPathComponent isEqual:extensionExe])return nil;
    NSString *parentVersion=parentInfo[@"CFBundleVersion"],*extensionVersion=extensionInfo[@"CFBundleVersion"];
    id parentShort=parentInfo[@"CFBundleShortVersionString"],extensionShort=extensionInfo[@"CFBundleShortVersionString"];
    if(!STKText(parentVersion,128,NO)||!STKText(extensionVersion,128,NO)||
       (parentShort&&!STKText(parentShort,128,NO))||(extensionShort&&!STKText(extensionShort,128,NO)))return nil;
    // Empty shortVersion denotes an absent optional Info key (present-empty is invalid).
    return @{@"executable":path,@"parentDirectory":parts[@"parentDirectory"],@"extensionDirectory":parts[@"extensionDirectory"],
        @"parentIdentifier":parent,@"extensionIdentifier":extension,@"parentExecutable":parentExe,@"extensionExecutable":extensionExe,
        @"parentVersion":parentVersion,@"extensionVersion":extensionVersion,@"parentShortVersion":parentShort?:@"",@"extensionShortVersion":extensionShort?:@""};
}
// Journal validation uses the very same identity contract, without filesystem IO.
static inline NSDictionary<NSString *,NSString *> * _Nullable STKValidatedIdentity(id _Nullable identity) {
    if(![identity isKindOfClass:NSDictionary.class]||[identity count]!=11)return nil;
    for(NSString *key in @[@"executable",@"parentDirectory",@"extensionDirectory",@"parentIdentifier",@"extensionIdentifier",
        @"parentExecutable",@"extensionExecutable",@"parentVersion",@"extensionVersion",@"parentShortVersion",@"extensionShortVersion"])
        if(![identity[key] isKindOfClass:NSString.class])return nil;
    NSMutableDictionary *parent=[@{@"CFBundleIdentifier":identity[@"parentIdentifier"],@"CFBundleExecutable":identity[@"parentExecutable"],
        @"CFBundleVersion":identity[@"parentVersion"],@"CFBundlePackageType":@"APPL"} mutableCopy];
    NSMutableDictionary *extension=[@{@"CFBundleIdentifier":identity[@"extensionIdentifier"],@"CFBundleExecutable":identity[@"extensionExecutable"],
        @"CFBundleVersion":identity[@"extensionVersion"],@"CFBundlePackageType":@"XPC!",
        @"NSExtension":@{@"NSExtensionPointIdentifier":@"com.apple.keyboard-service"}} mutableCopy];
    if([identity[@"parentShortVersion"] length])parent[@"CFBundleShortVersionString"]=identity[@"parentShortVersion"];
    if([identity[@"extensionShortVersion"] length])extension[@"CFBundleShortVersionString"]=identity[@"extensionShortVersion"];
    NSDictionary *checked=STKIdentity(identity[@"executable"],parent,extension);
    return [checked isEqual:identity]?checked:nil;
}
NS_ASSUME_NONNULL_END
#endif // __OBJC__
