#pragma once
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#include <math.h>

static inline BOOL local_systemkeyboardunifier_isBoolean(id value) {
    return value && CFGetTypeID((__bridge CFTypeRef)value)==CFBooleanGetTypeID();
}
static inline BOOL local_systemkeyboardunifier_numeric(id value,double minimum,double maximum,BOOL integer) {
    if(![value isKindOfClass:NSNumber.class] || local_systemkeyboardunifier_isBoolean(value))return NO;
    double n=[value doubleValue];
    return isfinite(n)&&n>=minimum&&n<=maximum&&(!integer||floor(n)==n);
}
static inline NSSet *local_systemkeyboardunifier_booleanKeys(void) {
    return [NSSet setWithArray:@[@"enabled",@"symbolSwipeEnabled",@"optionalGesturesEnabled",
        @"nativeSwipeToDismissKeyboardEnabled",@"nativeTapHapticFeedbackEnabled",@"hideNativeTapShadowEnabled",
        @"hideNativeHighlightEnabled",@"hideNativeCandidateArrowDecorationsEnabled",@"hideNativeSeparatorsEnabled",
        @"nativeCandidateGradientEnabled",@"enableSmoothCaret",@"hideGlobeAndDictationEnabled",
        @"customBackgroundEnabled",@"lexiconEnabled",@"filterExtended",@"filterMissingGlyphs"]];
}
static inline BOOL local_systemkeyboardunifier_validBinding(NSString *key) {
    if(![key isKindOfClass:NSString.class])return NO;
    NSArray *parts=[key componentsSeparatedByString:@"."];
    if(parts.count!=2 || [parts[0] length]!=1)return NO;
    unichar c=[parts[0] characterAtIndex:0];
    return c>='A'&&c<='Z'&&[@[@"up",@"down",@"left",@"right",@"hold"] containsObject:parts[1]];
}
static inline BOOL local_systemkeyboardunifier_validColor(id value) {
    if(![value isKindOfClass:NSString.class]||![value hasPrefix:@"#"]||([value length]!=7&&[value length]!=9))return NO;
    NSCharacterSet *hex=[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"];
    return [[value substringFromIndex:1] rangeOfCharacterFromSet:hex.invertedSet].location==NSNotFound;
}
static inline BOOL local_systemkeyboardunifier_validPreference(NSString *key,id value) {
    if([local_systemkeyboardunifier_booleanKeys() containsObject:key])return local_systemkeyboardunifier_isBoolean(value);
    NSDictionary *ranges=@{@"nativeKeycapDelta":@[@0,@12],@"systemKeyCornerRadius":@[@0,@30],
        @"outerCornerRadius":@[@0,@60],@"lowerKeyboardBottomHeight":@[@0,@100],
        @"symbolFontSize":@[@6,@15],@"symbolOpacity":@[@0,@1],@"swipeThreshold":@[@8,@80],
        @"holdDelayMS":@[@250,@1500]};
    NSArray *range=ranges[key];if(range)return local_systemkeyboardunifier_numeric(value,[range[0] doubleValue],[range[1] doubleValue],NO);
    if([key isEqual:@"cloudProvider"])return [@[@"off",@"baidu",@"sogou"] containsObject:value];
    if([key isEqual:@"cloudPosition"])return local_systemkeyboardunifier_numeric(value,0,1,YES);
    if([key isEqual:@"cloudDelayMS"])return local_systemkeyboardunifier_numeric(value,200,2000,YES);
    if([@[@"lightBackgroundColor",@"darkBackgroundColor",@"nativeCandidateGradientStartHex",@"nativeCandidateGradientEndHex"] containsObject:key])return local_systemkeyboardunifier_validColor(value);
    if([key isEqual:@"gestureActions"]||[key isEqual:@"gestureText"]) {
        if(![value isKindOfClass:NSDictionary.class]||[value count]>130)return NO;
        for(id binding in value) {
            if(!local_systemkeyboardunifier_validBinding(binding))return NO;
            id entry=value[binding];
            if([key isEqual:@"gestureActions"]) {
                if(!local_systemkeyboardunifier_numeric(entry,0,28,YES))return NO;
                if([entry integerValue]==1&&![binding hasSuffix:@".up"])return NO;
            } else if(![entry isKindOfClass:NSString.class]||[entry length]>256||[entry rangeOfString:@"\0"].location!=NSNotFound)return NO;
        }
        return YES;
    }
    if([key isEqual:@"menuActions"]) {
        if(![value isKindOfClass:NSArray.class]||[value count]>12)return NO;
        for(id v in value)if(!local_systemkeyboardunifier_numeric(v,2,28,YES)||[v intValue]==14)return NO;
        return YES;
    }
    if([key isEqual:@"lexiconCategories"]) {
        if(![value isKindOfClass:NSArray.class]||[value count]>5)return NO;
        NSSet *allowed=[NSSet setWithArray:@[@"base",@"ext",@"tencent",@"others",@"large"]];
        for(id v in value)if(![allowed containsObject:v])return NO;
        return [[NSSet setWithArray:value] count]==[value count];
    }
    return NO;
}
static inline BOOL local_systemkeyboardunifier_validPreferences(id values) {
    if(![values isKindOfClass:NSDictionary.class]||[values count]>64)return NO;
    for(id k in values)if(![k isKindOfClass:NSString.class]||!local_systemkeyboardunifier_validPreference(k,values[k]))return NO;
    return YES;
}
