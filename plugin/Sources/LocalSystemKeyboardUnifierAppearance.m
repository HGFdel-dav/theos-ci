#import "LocalSystemKeyboardUnifierDiagnostics.h"
#import "LocalSystemKeyboardUnifierActivation.h"
#import "LocalSystemKeyboardUnifierAppearance.h"
#import "LocalSystemKeyboardUnifierConfig.h"
#import "LocalSystemKeyboardUnifierABI.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <substrate.h>
#include <math.h>

/* Fixed sample evidence: rewrite-round/keyboardx/hooks.json. Objects/bools/doubles
   use separate functions; instance and class methods are never interchanged. */
static BOOL local_systemkeyboardunifier_feature(NSString *key) {
 LocalSystemKeyboardUnifierConfig *c=[LocalSystemKeyboardUnifierConfig local_systemkeyboardunifier_shared];
 return [c local_systemkeyboardunifier_isEnabled]&&[c local_systemkeyboardunifier_boolForKey:key defaultValue:NO]&&local_systemkeyboardunifier_appearanceInputAllowed();
}
static id (*local_systemkeyboardunifier_oldHighlight)(id,SEL);
static id local_systemkeyboardunifier_highlight(id self,SEL cmd) {
 if(local_systemkeyboardunifier_feature(@"hideNativeHighlightEnabled"))return UIColor.clearColor;
 return local_systemkeyboardunifier_oldHighlight(self,cmd);
}
static id (*local_systemkeyboardunifier_oldLine)(id,SEL);
static id local_systemkeyboardunifier_line(id self,SEL cmd) {
 if(local_systemkeyboardunifier_feature(@"hideNativeSeparatorsEnabled"))return UIColor.clearColor;
 return local_systemkeyboardunifier_oldLine(self,cmd);
}
static BOOL (*local_systemkeyboardunifier_oldDictation)(id,SEL);
static BOOL local_systemkeyboardunifier_dictation(id self,SEL cmd) {
 return local_systemkeyboardunifier_feature(@"hideGlobeAndDictationEnabled")?NO:local_systemkeyboardunifier_oldDictation(self,cmd);
}
static BOOL (*local_systemkeyboardunifier_oldGlobe)(id,SEL);
static BOOL local_systemkeyboardunifier_globe(id self,SEL cmd) {
 return local_systemkeyboardunifier_feature(@"hideGlobeAndDictationEnabled")?NO:local_systemkeyboardunifier_oldGlobe(self,cmd);
}
static void (*local_systemkeyboardunifier_oldRadius)(id,SEL,double);
static void local_systemkeyboardunifier_radius(id self,SEL cmd,double original) {
 LocalSystemKeyboardUnifierConfig *c=[LocalSystemKeyboardUnifierConfig local_systemkeyboardunifier_shared];
 id value=[c local_systemkeyboardunifier_valueForKey:@"systemKeyCornerRadius" defaultValue:@0];
 if([c local_systemkeyboardunifier_isEnabled]&&[value isKindOfClass:NSNumber.class]&&CFGetTypeID((__bridge CFTypeRef)value)!=CFBooleanGetTypeID()){
  double n=[value doubleValue];if(isfinite(n)&&n>0&&n<=30&&local_systemkeyboardunifier_appearanceInputAllowed())original=n;
 }
 local_systemkeyboardunifier_oldRadius(self,cmd,original);
}
static LKURegistration styleRegistry;
static void local_systemkeyboardunifier_hook(unsigned bit,Class c,const char *name,const char *result,NSArray *args,IMP imp,IMP *old) {
 SEL s=sel_registerName(name);if(LKUReserve(&styleRegistry,bit,local_systemkeyboardunifier_methodMatches(c,s,NO,result,args))){
  MSHookMessageEx(c,s,imp,old);
  LKUConfirm(&styleRegistry,bit,*old!=NULL);
 }
}
BOOL local_systemkeyboardunifier_installAppearance(void) {
 if(!LOCAL_SYSTEMKEYBOARDUNIFIER_RUNTIME_ENABLED||!NSThread.isMainThread)return NO;
 BOOL view=local_systemkeyboardunifier_installViewAppearance();
 BOOL trait=local_systemkeyboardunifier_installTraitAppearance();
 local_systemkeyboardunifier_hook(1,objc_getClass("UIKeyboardCandidateViewStyle"),"highlightedBackgroundColor","@",@[],(IMP)local_systemkeyboardunifier_highlight,(IMP *)&local_systemkeyboardunifier_oldHighlight);
 local_systemkeyboardunifier_hook(2,objc_getClass("UIKeyboardCandidateViewStyle"),"lineColor","@",@[],(IMP)local_systemkeyboardunifier_line,(IMP *)&local_systemkeyboardunifier_oldLine);
 local_systemkeyboardunifier_hook(4,objc_getClass("UIKeyboardImpl"),"shouldShowDictationKey","B",@[],(IMP)local_systemkeyboardunifier_dictation,(IMP *)&local_systemkeyboardunifier_oldDictation);
 local_systemkeyboardunifier_hook(8,objc_getClass("UIKeyboardImpl"),"shouldShowInternationalKey","B",@[],(IMP)local_systemkeyboardunifier_globe,(IMP *)&local_systemkeyboardunifier_oldGlobe);
 local_systemkeyboardunifier_hook(16,objc_getClass("UIKBRenderGeometry"),"setRoundRectRadius:","v",@[@"d"],(IMP)local_systemkeyboardunifier_radius,(IMP *)&local_systemkeyboardunifier_oldRadius);
 LKUReport((view||trait||styleRegistry.ready)?LKUAppearanceReady:LKUAppearanceMissing);
 return view&&trait&&styleRegistry.ready==31;
}
