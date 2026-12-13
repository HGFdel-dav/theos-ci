#import <Foundation/Foundation.h>
#import "LocalSystemKeyboardUnifierSchema.h"
#include <assert.h>
#include <math.h>
int main(void){@autoreleasepool{
 assert(local_systemkeyboardunifier_validPreferences(@{}));
 assert(local_systemkeyboardunifier_validPreferences(@{@"enabled":@YES,@"symbolSwipeEnabled":@NO}));
 assert(!local_systemkeyboardunifier_validPreferences(@{@"enabled":@1}));
 assert(!local_systemkeyboardunifier_validPreferences(@{@"enabled":@"yes"}));
 assert(!local_systemkeyboardunifier_validPreferences(@{@"unexpected":@YES}));
 assert(local_systemkeyboardunifier_validPreferences(@{@"gestureActions":@{@"Q.up":@1,@"A.hold":@14}}));
 assert(!local_systemkeyboardunifier_validPreferences(@{@"gestureActions":@{@"Q.down":@1}}));
 assert(!local_systemkeyboardunifier_validPreferences(@{@"gestureActions":@{@"q.up":@2}}));
 assert(!local_systemkeyboardunifier_validPreferences(@{@"gestureActions":@{@"Q.up":@YES}}));
 assert(local_systemkeyboardunifier_validPreferences(@{@"gestureText":@{@"Q.up":@"你好"}}));
 unichar zero=0;NSString *nul=[NSString stringWithCharacters:&zero length:1];
 assert(!local_systemkeyboardunifier_validPreferences(@{@"gestureText":@{@"Q.up":nul}}));
 for(NSNumber *n in @[@(-1),@31,@(NAN),@(INFINITY),@YES])assert(!local_systemkeyboardunifier_validPreference(@"systemKeyCornerRadius",n));
 assert(local_systemkeyboardunifier_validPreference(@"systemKeyCornerRadius",@30));
 assert(local_systemkeyboardunifier_validPreference(@"cloudProvider",@"off"));
 assert(!local_systemkeyboardunifier_validPreference(@"cloudProvider",@"unknown"));
 assert(local_systemkeyboardunifier_validPreference(@"lightBackgroundColor",@"#abcdef80"));
 assert(!local_systemkeyboardunifier_validPreference(@"lightBackgroundColor",@"#ghijkl"));
 assert(!local_systemkeyboardunifier_validPreference(@"menuActions",@[@14]));
 assert(local_systemkeyboardunifier_validPreference(@"lexiconCategories",@[@"base",@"ext"]));
 assert(!local_systemkeyboardunifier_validPreference(@"lexiconCategories",@[@"base",@"base"]));
 puts("PASS real Foundation schema: strict booleans, numeric bounds, map roles, NUL, colors, unique categories");
}return 0;}
