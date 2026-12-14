#import <Foundation/Foundation.h>
#import "LocalSystemKeyboardUnifierAppearancePreferences.h"
#include <assert.h>
#import "LocalSystemKeyboardUnifierActivation.h"
#include <math.h>
int main(void){@autoreleasepool{
 assert(LKUSupportedMode(@"en_US")&&LKUSupportedMode(@"en-US"));
 assert(LKUSupportedMode(@"zh_Hans-Pinyin")&&LKUSupportedMode(@"zh-Hans-Pinyin"));
 assert(!LKUSupportedMode(nil)&&!LKUSupportedMode(@1)&&!LKUSupportedMode(@"en"));
 assert(!LKUSupportedMode(@"zh-Hans-Pinyin-extra")&&!LKUSupportedMode(@"thirdparty.en_US"));
 NSArray *keys=@[@"lightBackgroundColor",@"darkBackgroundColor",@"nativeCandidateGradientStartHex",@"nativeCandidateGradientEndHex"];
 for(NSString *key in keys){
  assert(local_systemkeyboardunifier_validAppearanceColor(key,@"#abcdef"));
  assert(local_systemkeyboardunifier_validAppearanceColor(key,@"#ABCDEF80"));
  for(id value in @[@"",@"#FFF",@"#1234567",@"#12345Z",@1,@YES])assert(!local_systemkeyboardunifier_validAppearanceColor(key,value));
 }
 assert(!local_systemkeyboardunifier_validAppearanceColor(@"enabled",@"#123456"));
 assert([local_systemkeyboardunifier_appearanceColorHex(1,0,0.5,0.25)isEqual:@"#FF008040"]);
 for(NSNumber *bad in @[@(-0.01),@1.01,@(NAN),@(INFINITY)]){
  double x=bad.doubleValue;
  assert(!local_systemkeyboardunifier_appearanceColorHex(x,0,0,1));
  assert(!local_systemkeyboardunifier_appearanceColorHex(0,x,0,1));
  assert(!local_systemkeyboardunifier_appearanceColorHex(0,0,x,1));
  assert(!local_systemkeyboardunifier_appearanceColorHex(0,0,0,x));
 }
 assert(local_systemkeyboardunifier_validPreference(@"nativeTapHapticFeedbackEnabled",@NO));
 assert(local_systemkeyboardunifier_validPreference(@"nativeTapHapticFeedbackEnabled",@YES));
 assert(!local_systemkeyboardunifier_validPreference(@"nativeTapHapticFeedbackEnabled",@1));
 NSDictionary *original=@{@"enabled":@YES,@"nativeCandidateGradientEnabled":@NO,@"nativeTapHapticFeedbackEnabled":@NO,@"lightBackgroundColor":@"#123456",@"gestureText":@{@"Q.up":@"keep"}};
 NSMutableDictionary *draft=[original mutableCopy];
 draft[@"lightBackgroundColor"]=@"#FF000080";
 assert(local_systemkeyboardunifier_validPreferences(draft));
 assert([original[@"lightBackgroundColor"]isEqual:@"#123456"]); /* cancelled draft cannot change saved snapshot */
 [draft removeObjectForKey:@"lightBackgroundColor"];
 assert([draft[@"enabled"]isEqual:@YES]&&[draft[@"nativeCandidateGradientEnabled"]isEqual:@NO]&&[draft[@"gestureText"]isEqual:original[@"gestureText"]]);
 puts("PASS real Foundation appearance color key/hex validation and cancel/default isolation; no filesystem writes");
}return 0;}
