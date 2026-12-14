#import "LocalSystemKeyboardUnifierDiagnostics.h"
#import "LocalSystemKeyboardUnifierActivation.h"
#import "LocalSystemKeyboardUnifierAppearance.h"
#import "LocalSystemKeyboardUnifierConfig.h"
#import "LocalSystemKeyboardUnifierABI.h"
#import "LocalSystemKeyboardUnifierAppearanceCore.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <substrate.h>

/* KeyboardX arm64e replacements 0x6b7c/0x6cb0 temporarily clear
   displayTypeHint before asking for traits, then restore the real key.
   The runtime must independently confirm the int32 ABI; no ivar offsets. */
static __thread LKUStyleKeyStack local_systemkeyboardunifier_traitKeys;
static id (*local_systemkeyboardunifier_originalPrivateTraits)(id,SEL,id,id);
id local_systemkeyboardunifier_shadowTraits(id self,SEL cmd,id key,id plane,IMP original){
 uintptr_t identity=(uintptr_t)(__bridge void *)key;
 BOOL outer=local_systemkeyboardunifier_styleEnterKey(&local_systemkeyboardunifier_traitKeys,identity);
 id result=nil;
 BOOL modified=NO;int originalHint=0;
 SEL getter=sel_registerName("displayTypeHint"),setter=sel_registerName("setDisplayTypeHint:");
 @try{
  NSDictionary *p=[[LocalSystemKeyboardUnifierConfig local_systemkeyboardunifier_shared] local_systemkeyboardunifier_snapshot];
  if(outer&&NSThread.isMainThread&&[p[@"enabled"] isEqual:@YES]&&[p[@"hideNativeTapShadowEnabled"] isEqual:@YES]&&local_systemkeyboardunifier_appearanceInputAllowed()&&
     local_systemkeyboardunifier_canCall(key,getter,"i",@[])&&local_systemkeyboardunifier_canCall(key,setter,"v",@[@"i"])){
   originalHint=((int(*)(id,SEL))objc_msgSend)(key,getter);
   if(originalHint){modified=YES;((void(*)(id,SEL,int))objc_msgSend)(key,setter,0);}
  }
  result=((id(*)(id,SEL,id,id))original)(self,cmd,key,plane);
 }@finally{
  @try{
   if(modified&&((int(*)(id,SEL))objc_msgSend)(key,getter)==0)
    ((void(*)(id,SEL,int))objc_msgSend)(key,setter,originalHint);
  }@finally{
   if(outer)local_systemkeyboardunifier_styleLeaveKey(&local_systemkeyboardunifier_traitKeys,identity);
  }
 }
 return result;
}
static id local_systemkeyboardunifier_privateShadow(id self,SEL cmd,id key,id plane){
 return local_systemkeyboardunifier_shadowTraits(self,cmd,key,plane,(IMP)local_systemkeyboardunifier_originalPrivateTraits);
}
/* The shared traits callback owns the public selector, including retries. */
BOOL local_systemkeyboardunifier_installTraitAppearance(void){
 if(!LOCAL_SYSTEMKEYBOARDUNIFIER_RUNTIME_ENABLED||!NSThread.isMainThread)return NO;
 static LKURegistration reg;
 Class c=objc_getClass("UIKBRenderFactory");
 SEL private=sel_registerName("_traitsForKey:onKeyplane:");
 if(LKUReserve(&reg,1,local_systemkeyboardunifier_methodMatches(c,private,NO,"@",@[@"@",@"@"]))){
  MSHookMessageEx(c,private,(IMP)local_systemkeyboardunifier_privateShadow,(IMP *)&local_systemkeyboardunifier_originalPrivateTraits);
  LKUConfirm(&reg,1,local_systemkeyboardunifier_originalPrivateTraits!=NULL);
 }
 return reg.ready||local_systemkeyboardunifier_hasSharedTraits();
}
