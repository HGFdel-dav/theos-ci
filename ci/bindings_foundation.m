#import <Foundation/Foundation.h>
#import "LocalSystemKeyboardUnifierBindings.h"
#include <assert.h>
int main(void){@autoreleasepool{
 assert([local_systemkeyboardunifier_panelValue(@"systemKeyCornerRadius",@" 4.5 ") isEqual:@4.5]);
 assert([local_systemkeyboardunifier_panelValue(@"symbolOpacity",@"0.25") isEqual:@0.25]);
 assert(local_systemkeyboardunifier_panelValue(@"enabled",@YES));
 for(NSString *bad in @[@"",@"1x",@"1e1",@"-1",@"nan",@"1.2.3",@"1,2",@"3 4",@"31"])
  assert(!local_systemkeyboardunifier_panelValue(@"systemKeyCornerRadius",bad));
 assert(!local_systemkeyboardunifier_panelValue(@"enabled",@"1"));
 assert(!local_systemkeyboardunifier_panelValue(@"holdDelayMS",@YES));
 NSDictionary *base=@{@"enabled":@YES,@"gestureActions":@{@"A.hold":@14,@"Q.up":@2},@"gestureText":@{@"Q.up":@"old"}};
 NSDictionary *change=local_systemkeyboardunifier_bindingChanges(base,@"Q.up",@0,nil);
 assert(change&&[change[@"gestureActions"] isEqual:@{@"A.hold":@14}]&&[change[@"gestureText"] isEqual:@{}]);
 assert([base[@"gestureText"][@"Q.up"] isEqual:@"old"]);
 change=local_systemkeyboardunifier_bindingChanges(base,@"Q.up",@2,@"new");
 assert([change[@"gestureText"][@"Q.up"] isEqual:@"new"]&&[change[@"gestureActions"][@"A.hold"] isEqual:@14]);
 for(int k=0;k<26;k++)for(NSString *direction in @[@"up",@"down",@"left",@"right",@"hold"]){
  NSString *binding=[NSString stringWithFormat:@"%c.%@",'A'+k,direction];
  assert(local_systemkeyboardunifier_bindingChanges(@{},binding,@6,nil));
 }
 for(NSNumber *action in @[@YES,@(-1),@1.5,@29,@12,@17,@18,@19,@21,@22,@28])assert(!local_systemkeyboardunifier_bindingChanges(base,@"Q.left",action,nil));
 assert(!local_systemkeyboardunifier_bindingChanges(base,@"Q.down",@1,nil));
 assert(local_systemkeyboardunifier_bindingChanges(base,@"Q.up",@1,nil));
 assert(!local_systemkeyboardunifier_bindingChanges(base,@"q.up",@6,nil));
 assert(!local_systemkeyboardunifier_bindingChanges(base,@"Q.up",@2,@""));
 unichar nul=0;NSString *invalid=[NSString stringWithCharacters:&nul length:1];
 assert(!local_systemkeyboardunifier_bindingChanges(base,@"Q.up",@2,invalid));
 assert(!local_systemkeyboardunifier_bindingChanges(base,@"Q.up",@6,@"extra"));
 puts("PASS real Foundation typed panel values and 130 independent binding edits; no preference writes");
}return 0;}
