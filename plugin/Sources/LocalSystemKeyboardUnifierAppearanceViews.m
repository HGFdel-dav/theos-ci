#import "LocalSystemKeyboardUnifierDiagnostics.h"
#import "LocalSystemKeyboardUnifierActivation.h"
#import "LocalSystemKeyboardUnifierAppearance.h"
#import "LocalSystemKeyboardUnifierAppearanceCore.h"
#import "LocalSystemKeyboardUnifierConfig.h"
#import "LocalSystemKeyboardUnifierABI.h"
#import "LocalSystemKeyboardUnifierConstants.h"
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <substrate.h>
static LKUStyleBudget local_systemkeyboardunifier_styleBudget;
static NSObject *local_systemkeyboardunifier_budgetLock;

/* Only sample-evidenced keyboard classes are hooked. UIView/UILabel themselves
   and third-party input method classes are never hooked. All private getters
   are runtime-ABI checked; unsupported combinations remain native. */
@interface LocalSystemKeyboardUnifierViewStyle : NSObject {
@public LKUStyleSlot colorSlot,effectsSlot,blurSlot;
}
@property(nonatomic,strong) UIColor *nativeColor;
@property(nonatomic,strong) UIColor *lastColor;
@property(nonatomic,strong) id nativeEffects;
@property(nonatomic,strong) id lastEffects;
@property(nonatomic,strong) UIVisualEffect *nativeBlur;
@property(nonatomic,strong) NSArray *patternKey;
@property(nonatomic,strong) UIColor *pattern;
@property(nonatomic) BOOL writing;
@property(nonatomic) BOOL label;
@property(nonatomic) BOOL backdrop;
@property(nonatomic) BOOL highlightedCandidate;
@property(nonatomic) size_t patternPixels;
@end
@implementation LocalSystemKeyboardUnifierViewStyle
- (void)dealloc {
 @synchronized(local_systemkeyboardunifier_budgetLock){
  local_systemkeyboardunifier_styleResizeBudget(&local_systemkeyboardunifier_styleBudget,_patternPixels,0);
 }
}
@end
@interface LocalSystemKeyboardUnifierHighlightMark : NSObject
@property(nonatomic,strong) UIColor *nativeColor;
@property(nonatomic,weak) UIColor *placeholder;
@end
@implementation LocalSystemKeyboardUnifierHighlightMark
@end
static char local_systemkeyboardunifier_styleKey,local_systemkeyboardunifier_markKey,local_systemkeyboardunifier_styleMarkCacheKey;
static NSHashTable<UIView *> *local_systemkeyboardunifier_styleViews;
static BOOL local_systemkeyboardunifier_styleHidden,local_systemkeyboardunifier_styleInactive;
static uintptr_t local_systemkeyboardunifier_colorToken(id value){return (uintptr_t)(__bridge void *)value;}
static LKUStyleRect local_systemkeyboardunifier_styleRect(CGRect r){return (LKUStyleRect){r.origin.x,r.origin.y,r.size.width,r.size.height};}
static NSDictionary *local_systemkeyboardunifier_styleConfiguration(void){return [[LocalSystemKeyboardUnifierConfig local_systemkeyboardunifier_shared] local_systemkeyboardunifier_snapshot];}
static BOOL local_systemkeyboardunifier_styleBool(NSDictionary *p,NSString *key){return [p[key] isEqual:@YES];}
static id local_systemkeyboardunifier_styleGet(id object,const char *name){
 SEL sel=sel_registerName(name);
 return local_systemkeyboardunifier_canCall(object,sel,"@",@[])?((id(*)(id,SEL))objc_msgSend)(object,sel):nil;
}
static BOOL local_systemkeyboardunifier_styleFlag(id object,const char *name,BOOL fallback){
 SEL sel=sel_registerName(name);
 return local_systemkeyboardunifier_canCall(object,sel,"B",@[])?((BOOL(*)(id,SEL))objc_msgSend)(object,sel):fallback;
}
static BOOL local_systemkeyboardunifier_styleCheckInProgress;
static BOOL local_systemkeyboardunifier_styleInputMatches(void){
 if(local_systemkeyboardunifier_styleHidden||local_systemkeyboardunifier_styleInactive)return NO;
 Class c=objc_getClass("UIKeyboardImpl");SEL shared=sel_registerName("sharedInstance");
 if(!local_systemkeyboardunifier_methodMatches(c,shared,YES,"@",@[]))return NO;
 id keyboard=((id(*)(id,SEL))objc_msgSend)(c,shared);
 id field=local_systemkeyboardunifier_styleGet(keyboard,"delegateAsResponder");
 if(!local_systemkeyboardunifier_styleFlag(field,"isFirstResponder",NO))return NO;
 id traits=local_systemkeyboardunifier_styleGet(field,"textInputTraits") ?: field;
 if(local_systemkeyboardunifier_styleFlag(traits,"isSecureTextEntry",YES))return NO;
 id mode=local_systemkeyboardunifier_styleGet(keyboard,"inputMode");
 NSString *name=[mode isKindOfClass:NSString.class]?mode:local_systemkeyboardunifier_styleGet(mode,"normalizedIdentifier");
 return LKUSupportedMode(name);
}
static BOOL local_systemkeyboardunifier_styleSystemInput(void){
 if(!NSThread.isMainThread||local_systemkeyboardunifier_styleCheckInProgress)return NO;
 local_systemkeyboardunifier_styleCheckInProgress=YES;
 BOOL allowed=NO;
 @try { allowed=local_systemkeyboardunifier_styleInputMatches(); }
 @catch(NSException *exception){ (void)exception; }
 @finally { local_systemkeyboardunifier_styleCheckInProgress=NO; }
 return allowed;
}
BOOL local_systemkeyboardunifier_appearanceInputAllowed(void){
 return NSThread.isMainThread&&local_systemkeyboardunifier_styleSystemInput();
}
static BOOL local_systemkeyboardunifier_styleScope(UIView *view){
 if(!NSThread.isMainThread||!view.window||view.hidden||view.alpha<=0||!local_systemkeyboardunifier_styleSystemInput())return NO;
 Class host=objc_getClass("UIInputSetHostView");
 for(UIView *v=view;v;v=v.superview) {
  if(host&&[v isKindOfClass:host])return YES;
  if(v==view.window)break;
 }
 return NO;
}
static LocalSystemKeyboardUnifierViewStyle *local_systemkeyboardunifier_viewStyle(UIView *view,BOOL label,BOOL backdrop,BOOL create){
 LocalSystemKeyboardUnifierViewStyle *state=objc_getAssociatedObject(view,&local_systemkeyboardunifier_styleKey);
 if(!state&&create&&local_systemkeyboardunifier_styleViews.count<192){
  state=[LocalSystemKeyboardUnifierViewStyle new];state.label=label;state.backdrop=backdrop;
  objc_setAssociatedObject(view,&local_systemkeyboardunifier_styleKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  [local_systemkeyboardunifier_styleViews addObject:view];
 }
 return state;
}
static UIColor *local_systemkeyboardunifier_styleColor(id text){
 LKUStyleColor c;
 if(![text isKindOfClass:NSString.class]||!local_systemkeyboardunifier_parseStyleColor([text UTF8String],&c))return nil;
 return [UIColor colorWithRed:c.red green:c.green blue:c.blue alpha:c.alpha];
}
static void local_systemkeyboardunifier_applyStyleColor(UIView *,LocalSystemKeyboardUnifierViewStyle *,UIColor *,BOOL);
static void local_systemkeyboardunifier_releasePattern(LocalSystemKeyboardUnifierViewStyle *state){
 /* A failed native setter may leave the old pattern visible. Keep its budget
    until the confirmed restore releases ownership; never count only a new cache. */
 if(state.label&&state->colorSlot.owned)return;
 @synchronized(local_systemkeyboardunifier_budgetLock){
  local_systemkeyboardunifier_styleResizeBudget(&local_systemkeyboardunifier_styleBudget,state.patternPixels,0);
  state.patternPixels=0;
 }
 state.pattern=nil;state.patternKey=nil;
}
static UIColor *local_systemkeyboardunifier_candidatePattern(UILabel *label,LocalSystemKeyboardUnifierViewStyle *state,NSDictionary *p){
 if(label.attributedText.length||!label.text.length||label.text.length>512||label.numberOfLines!=1)return nil;
 CGRect bounds=label.bounds,text=[label textRectForBounds:bounds limitedToNumberOfLines:1];
 size_t width=0,height=0;double start=0,end=0;CGFloat scale=label.window.screen.scale;
 if(!local_systemkeyboardunifier_stylePatternSize(local_systemkeyboardunifier_styleRect(bounds),scale,&width,&height)||
    !local_systemkeyboardunifier_styleTextSpan(local_systemkeyboardunifier_styleRect(bounds),local_systemkeyboardunifier_styleRect(text),&start,&end))return nil;
 UIColor *a=local_systemkeyboardunifier_styleColor(p[@"nativeCandidateGradientStartHex"] ?: @"#0A84FF");
 UIColor *b=local_systemkeyboardunifier_styleColor(p[@"nativeCandidateGradientEndHex"] ?: @"#BF5AF2");
 if(!a||!b)return nil;
 NSArray *key=@[a,b,[NSValue valueWithCGRect:bounds],[NSValue valueWithCGRect:text],@(scale),@(label.traitCollection.userInterfaceStyle)];
 if(state.pattern&&[key isEqual:state.patternKey])return state.pattern;
 /* Reserve before rendering, keep the last native color on resource failure. */
 size_t pixels=width*height;
 local_systemkeyboardunifier_applyStyleColor(label,state,nil,NO);
 if(state->colorSlot.owned)return nil;
 local_systemkeyboardunifier_releasePattern(state);
 @synchronized(local_systemkeyboardunifier_budgetLock){
  if(!local_systemkeyboardunifier_styleResizeBudget(&local_systemkeyboardunifier_styleBudget,0,pixels))return nil;
  state.patternPixels=pixels;
 }
 UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat];format.scale=scale;format.opaque=NO;
 UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:bounds.size format:format];
 __block BOOL drew=NO;
 UIImage *image=[renderer imageWithActions:^(UIGraphicsImageRendererContext *context){
  CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
  if(!space)return;
  CGGradientRef gradient=CGGradientCreateWithColors(space,(__bridge CFArrayRef)@[( __bridge id)a.CGColor,(__bridge id)b.CGColor],NULL);
  if(gradient){CGContextDrawLinearGradient(context.CGContext,gradient,CGPointMake(start*bounds.size.width,0),CGPointMake(end*bounds.size.width,0),kCGGradientDrawsBeforeStartLocation|kCGGradientDrawsAfterEndLocation);drew=YES;CGGradientRelease(gradient);}
  CGColorSpaceRelease(space);
 }];
 if(!drew||!image.CGImage||CGImageGetWidth(image.CGImage)!=width||CGImageGetHeight(image.CGImage)!=height){local_systemkeyboardunifier_releasePattern(state);return nil;}
 state.patternKey=key;state.pattern=[UIColor colorWithPatternImage:image];return state.pattern;
}
static void local_systemkeyboardunifier_applyStyleColor(UIView *view,LocalSystemKeyboardUnifierViewStyle *state,UIColor *wanted,BOOL enabled){
 UIColor *current=state.label?[(UILabel *)view textColor]:view.backgroundColor;
 LKUStyleSlot previous=state->colorSlot;UIColor *savedNative=state.nativeColor,*savedLast=state.lastColor;
 if(enabled&&(!previous.owned||local_systemkeyboardunifier_colorToken(current)!=previous.last))state.nativeColor=current;
 UIColor *request=enabled&&(current==wanted||[current isEqual:wanted])?current:wanted;
 LKUStyleWrite action=local_systemkeyboardunifier_styleWrite(&state->colorSlot,local_systemkeyboardunifier_colorToken(current),local_systemkeyboardunifier_colorToken(request),enabled);
 if(action!=LKU_STYLE_NONE){
  UIColor *value=action==LKU_STYLE_RESTORE?state.nativeColor:wanted;
  state.writing=YES;
  @try{if(state.label)[(UILabel *)view setTextColor:value];else view.backgroundColor=value;}
  @finally{state.writing=NO;}
  UIColor *actual=state.label?[(UILabel *)view textColor]:view.backgroundColor;
  BOOL accepted=local_systemkeyboardunifier_styleConfirm(&state->colorSlot,&previous,action,local_systemkeyboardunifier_colorToken(actual),actual==value||[actual isEqual:value]);
  if(accepted&&action==LKU_STYLE_APPLY)state.lastColor=actual;
  else if(!accepted&&state->colorSlot.owned){state.nativeColor=savedNative;state.lastColor=savedLast;}
 }
 if(!state->colorSlot.owned){state.nativeColor=nil;state.lastColor=nil;}
}
static void local_systemkeyboardunifier_applyEffects(UIView *view,LocalSystemKeyboardUnifierViewStyle *state,BOOL enabled){
 if(!state.backdrop)return;
 SEL get=sel_registerName("backgroundEffects"),set=sel_registerName("setBackgroundEffects:");
 if(!local_systemkeyboardunifier_canCall(view,get,"@",@[])||!local_systemkeyboardunifier_canCall(view,set,"v",@[@"@"]))return;
 id current=((id(*)(id,SEL))objc_msgSend)(view,get);
 if(current&&![current isKindOfClass:NSArray.class])return;
 id wanted=@[];
 LKUStyleSlot previous=state->effectsSlot;id savedNative=state.nativeEffects,savedLast=state.lastEffects;
 if(enabled&&(!state->effectsSlot.owned||local_systemkeyboardunifier_colorToken(current)!=state->effectsSlot.last))state.nativeEffects=current;
 id request=enabled&&(current==wanted||[current isEqual:wanted])?current:wanted;
 LKUStyleWrite action=local_systemkeyboardunifier_styleWrite(&state->effectsSlot,local_systemkeyboardunifier_colorToken(current),local_systemkeyboardunifier_colorToken(request),enabled);
 if(action!=LKU_STYLE_NONE){
  id value=action==LKU_STYLE_RESTORE?state.nativeEffects:wanted;
  state.writing=YES;
  @try{((void(*)(id,SEL,id))objc_msgSend)(view,set,value);}
  @finally{state.writing=NO;}
  id actual=((id(*)(id,SEL))objc_msgSend)(view,get);
  BOOL accepted=local_systemkeyboardunifier_styleConfirm(&state->effectsSlot,&previous,action,local_systemkeyboardunifier_colorToken(actual),actual==value||[actual isEqual:value]);
  if(accepted&&action==LKU_STYLE_APPLY)state.lastEffects=actual;
  else if(!accepted&&state->effectsSlot.owned){state.nativeEffects=savedNative;state.lastEffects=savedLast;}
 }
 if(!state->effectsSlot.owned){state.nativeEffects=nil;state.lastEffects=nil;}
}
static void local_systemkeyboardunifier_applyBlur(UIView *view,LocalSystemKeyboardUnifierViewStyle *state,BOOL enabled){
 if(!state.backdrop||![view isKindOfClass:UIVisualEffectView.class])return;
 UIVisualEffectView *blur=(id)view;UIVisualEffect *current=blur.effect;
 LKUStyleSlot previous=state->blurSlot;UIVisualEffect *savedNative=state.nativeBlur;
 if(enabled&&(!state->blurSlot.owned||local_systemkeyboardunifier_colorToken(current)!=state->blurSlot.last))state.nativeBlur=current;
 LKUStyleWrite action=local_systemkeyboardunifier_styleWrite(&state->blurSlot,local_systemkeyboardunifier_colorToken(current),0,enabled);
 if(action!=LKU_STYLE_NONE){
  UIVisualEffect *value=action==LKU_STYLE_RESTORE?state.nativeBlur:nil;
  state.writing=YES;
  @try{blur.effect=value;}@finally{state.writing=NO;}
  UIVisualEffect *actual=blur.effect;
  if(!local_systemkeyboardunifier_styleConfirm(&state->blurSlot,&previous,action,local_systemkeyboardunifier_colorToken(actual),actual==value||[actual isEqual:value])&&state->blurSlot.owned)state.nativeBlur=savedNative;
 }
 if(!state->blurSlot.owned)state.nativeBlur=nil;
}
static void local_systemkeyboardunifier_updateViewStyle(UIView *view){
 if(!NSThread.isMainThread)return;
 LocalSystemKeyboardUnifierViewStyle *state=objc_getAssociatedObject(view,&local_systemkeyboardunifier_styleKey);
 if(!state||state.writing)return;
 NSDictionary *p=local_systemkeyboardunifier_styleConfiguration();
 BOOL master=local_systemkeyboardunifier_styleBool(p,@"enabled");
 LKUStyleTarget target=local_systemkeyboardunifier_styleTarget(master,master&&local_systemkeyboardunifier_styleScope(view),state.label,state.highlightedCandidate,
  local_systemkeyboardunifier_styleBool(p,@"nativeCandidateGradientEnabled"),local_systemkeyboardunifier_styleBool(p,@"customBackgroundEnabled"),view.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark);
 UIColor *wanted=nil;
 if(target==LKU_STYLE_TEXT)wanted=local_systemkeyboardunifier_candidatePattern((id)view,state,p);
 else if(target==LKU_STYLE_LIGHT||target==LKU_STYLE_DARK){
  NSString *key=target==LKU_STYLE_DARK?@"darkBackgroundColor":@"lightBackgroundColor";
  NSString *fallback=[NSString stringWithUTF8String:local_systemkeyboardunifier_backgroundDefault(target)];
  wanted=local_systemkeyboardunifier_styleColor(p[key] ?: fallback);
 }
 local_systemkeyboardunifier_applyStyleColor(view,state,wanted,wanted!=nil);
 local_systemkeyboardunifier_applyEffects(view,state,wanted!=nil&&!state.label);
 local_systemkeyboardunifier_applyBlur(view,state,wanted!=nil&&!state.label);
 if(!wanted)local_systemkeyboardunifier_releasePattern(state);
}
static void local_systemkeyboardunifier_registerStyle(UIView *view,BOOL label,BOOL backdrop){
 if(!NSThread.isMainThread)return;
 BOOL create=local_systemkeyboardunifier_styleScope(view)&&local_systemkeyboardunifier_styleBool(local_systemkeyboardunifier_styleConfiguration(),@"enabled");
 if(local_systemkeyboardunifier_viewStyle(view,label,backdrop,create))local_systemkeyboardunifier_updateViewStyle(view);
}
static NSUInteger styleCount;
static BOOL labelConsumer;
static BOOL local_systemkeyboardunifier_styleHook(Class c,SEL sel,const char *result,NSArray *args,IMP replacement,IMP *original){
 if(!local_systemkeyboardunifier_methodMatches(c,sel,NO,result,args))return NO;
 MSHookMessageEx(c,sel,replacement,original);if(*original)styleCount++;return *original!=NULL;
}
static void local_systemkeyboardunifier_hookViewStyle(Class c,BOOL label,BOOL backdrop){
 if(!c||![c isSubclassOfClass:(label?UILabel.class:UIView.class)])return;
 for(NSString *method in @[@"layoutSubviews",@"didMoveToWindow"]){
  SEL sel=NSSelectorFromString(method);
  if(!local_systemkeyboardunifier_methodMatches(c,sel,NO,"v",@[]))continue;
  __block IMP original=NULL;
  IMP replacement=imp_implementationWithBlock(^(UIView *view){
   ((void(*)(id,SEL))original)(view,sel);
   local_systemkeyboardunifier_registerStyle(view,label,backdrop);
  });
  if(!local_systemkeyboardunifier_styleHook(c,sel,"v",@[],replacement,&original))imp_removeBlock(replacement);
 }
 SEL trait=@selector(traitCollectionDidChange:);
 if(local_systemkeyboardunifier_methodMatches(c,trait,NO,"v",@[@"@"])){
  __block IMP original=NULL;
  IMP replacement=imp_implementationWithBlock(^(UIView *view,UITraitCollection *previous){
   ((void(*)(id,SEL,id))original)(view,trait,previous);
   local_systemkeyboardunifier_registerStyle(view,label,backdrop);
  });
  if(!local_systemkeyboardunifier_styleHook(c,trait,"v",@[@"@"],replacement,&original))imp_removeBlock(replacement);
 }
 SEL color=label?@selector(setTextColor:):@selector(setBackgroundColor:);
 if(local_systemkeyboardunifier_methodMatches(c,color,NO,"v",@[@"@"])){
  __block IMP original=NULL;
  IMP replacement=imp_implementationWithBlock(^(UIView *view,UIColor *incoming){
   if(!NSThread.isMainThread){((void(*)(id,SEL,id))original)(view,color,incoming);return;}
   LocalSystemKeyboardUnifierViewStyle *state=objc_getAssociatedObject(view,&local_systemkeyboardunifier_styleKey);
   if(state.writing){((void(*)(id,SEL,id))original)(view,color,incoming);return;}
   LocalSystemKeyboardUnifierHighlightMark *mark=label&&incoming?objc_getAssociatedObject(incoming,&local_systemkeyboardunifier_markKey):nil;
   BOOL echo=state&&local_systemkeyboardunifier_styleEcho(&state->colorSlot,local_systemkeyboardunifier_colorToken(incoming));
   UIColor *nativeColor=mark?mark.nativeColor:echo?state.nativeColor:incoming;
   ((void(*)(id,SEL,id))original)(view,color,nativeColor);
   state=local_systemkeyboardunifier_viewStyle(view,label,backdrop,state!=nil||mark!=nil||local_systemkeyboardunifier_styleScope(view));
   if(state){
    state->colorSlot=(LKUStyleSlot){0};state.nativeColor=nil;state.lastColor=nil;
    if(label&&!echo)state.highlightedCandidate=mark!=nil;
    local_systemkeyboardunifier_updateViewStyle(view);
   }
  });
  if(!local_systemkeyboardunifier_styleHook(c,color,"v",@[@"@"],replacement,&original))imp_removeBlock(replacement);
  else if(label)labelConsumer=YES;
 }
 if(backdrop){
  SEL effects=sel_registerName("setBackgroundEffects:");
  if(local_systemkeyboardunifier_methodMatches(c,effects,NO,"v",@[@"@"])){
   __block IMP original=NULL;
   IMP replacement=imp_implementationWithBlock(^(UIView *view,id incoming){
    if(!NSThread.isMainThread){((void(*)(id,SEL,id))original)(view,effects,incoming);return;}
    LocalSystemKeyboardUnifierViewStyle *state=objc_getAssociatedObject(view,&local_systemkeyboardunifier_styleKey);
    if(state.writing){((void(*)(id,SEL,id))original)(view,effects,incoming);return;}
    BOOL echo=state&&local_systemkeyboardunifier_styleEcho(&state->effectsSlot,local_systemkeyboardunifier_colorToken(incoming));
    ((void(*)(id,SEL,id))original)(view,effects,echo?state.nativeEffects:incoming);
    if(state){state->effectsSlot=(LKUStyleSlot){0};state.nativeEffects=nil;state.lastEffects=nil;}
    local_systemkeyboardunifier_registerStyle(view,NO,YES);
   });
   if(!local_systemkeyboardunifier_styleHook(c,effects,"v",@[@"@"],replacement,&original))imp_removeBlock(replacement);
  }
 }
 if(backdrop&&[c isSubclassOfClass:UIVisualEffectView.class]){
  SEL effect=@selector(setEffect:);
  if(local_systemkeyboardunifier_methodMatches(c,effect,NO,"v",@[@"@"])){
   __block IMP original=NULL;
   IMP replacement=imp_implementationWithBlock(^(UIView *view,UIVisualEffect *incoming){
    if(!NSThread.isMainThread){((void(*)(id,SEL,id))original)(view,effect,incoming);return;}
    LocalSystemKeyboardUnifierViewStyle *state=objc_getAssociatedObject(view,&local_systemkeyboardunifier_styleKey);
    if(state.writing){((void(*)(id,SEL,id))original)(view,effect,incoming);return;}
    BOOL echo=state&&local_systemkeyboardunifier_styleEcho(&state->blurSlot,local_systemkeyboardunifier_colorToken(incoming));
    ((void(*)(id,SEL,id))original)(view,effect,echo?state.nativeBlur:incoming);
    if(state){state->blurSlot=(LKUStyleSlot){0};state.nativeBlur=nil;}
    local_systemkeyboardunifier_registerStyle(view,NO,YES);
   });
   if(!local_systemkeyboardunifier_styleHook(c,effect,"v",@[@"@"],replacement,&original))imp_removeBlock(replacement);
  }
 }
 if(label){
  for(NSString *name in @[@"setText:",@"setFont:",@"setAttributedText:"]){
   SEL sel=NSSelectorFromString(name);if(!local_systemkeyboardunifier_methodMatches(c,sel,NO,"v",@[@"@"]))continue;
   __block IMP original=NULL;
   IMP replacement=imp_implementationWithBlock(^(UILabel *view,id incoming){
    ((void(*)(id,SEL,id))original)(view,sel,incoming);
    local_systemkeyboardunifier_registerStyle(view,YES,NO);
   });
   if(!local_systemkeyboardunifier_styleHook(c,sel,"v",@[@"@"],replacement,&original))imp_removeBlock(replacement);
  }
 }
}
static void local_systemkeyboardunifier_refreshStyleViews(void){
 if(!NSThread.isMainThread)return;
 for(UIView *view in local_systemkeyboardunifier_styleViews.allObjects)local_systemkeyboardunifier_updateViewStyle(view);
}
static id (*local_systemkeyboardunifier_originalHighlightedText)(id,SEL);
static id local_systemkeyboardunifier_highlightedTextMark(id self,SEL cmd){
 UIColor *native=local_systemkeyboardunifier_originalHighlightedText(self,cmd);
 if(!NSThread.isMainThread||![native isKindOfClass:UIColor.class])return native;
 NSDictionary *p=local_systemkeyboardunifier_styleConfiguration();
 if(!local_systemkeyboardunifier_styleBool(p,@"enabled")||!local_systemkeyboardunifier_styleSystemInput()||!local_systemkeyboardunifier_styleBool(p,@"nativeCandidateGradientEnabled"))return native;
 LocalSystemKeyboardUnifierHighlightMark *prior=objc_getAssociatedObject(self,&local_systemkeyboardunifier_styleMarkCacheKey);
 UIColor *cached=prior.placeholder;
 if(cached&&prior.nativeColor==native)return cached;
 /* Dynamic provider preserves dark-mode/contrast semantics when a marked
    color is temporarily consumed outside the candidate label. Never attach
    metadata to a potentially interned standard solid-color instance. */
 UIColor *placeholder=[UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits){return [native resolvedColorWithTraitCollection:traits];}];
 if(!placeholder||placeholder==native||objc_getAssociatedObject(placeholder,&local_systemkeyboardunifier_markKey))return native;
 /* The marker has the exact original appearance. It is metadata, not a color
    chosen to compare against every label. Unmarked/normal candidates stay native. */
 LocalSystemKeyboardUnifierHighlightMark *mark=[LocalSystemKeyboardUnifierHighlightMark new];
 mark.nativeColor=native;mark.placeholder=placeholder;
 objc_setAssociatedObject(placeholder,&local_systemkeyboardunifier_markKey,mark,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 objc_setAssociatedObject(self,&local_systemkeyboardunifier_styleMarkCacheKey,mark,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 return placeholder;
}
BOOL local_systemkeyboardunifier_installViewAppearance(BOOL candidates){
 if(!LOCAL_SYSTEMKEYBOARDUNIFIER_RUNTIME_ENABLED||!NSThread.isMainThread)return NO;
 static LKURegistration reg;
 static dispatch_once_t once;
 dispatch_once(&once,^{
 local_systemkeyboardunifier_budgetLock=[NSObject new];
 local_systemkeyboardunifier_styleViews=[NSHashTable weakObjectsHashTable];
 [[NSNotificationCenter defaultCenter]addObserverForName:LocalSystemKeyboardUnifierPreferencesChanged object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){local_systemkeyboardunifier_refreshStyleViews();}];
 for(NSString *name in @[UIKeyboardWillHideNotification,UIKeyboardWillShowNotification,UIApplicationWillResignActiveNotification,UIApplicationDidBecomeActiveNotification,UITextInputCurrentInputModeDidChangeNotification]){
  [[NSNotificationCenter defaultCenter]addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){
   if([note.name isEqual:UIKeyboardWillHideNotification])local_systemkeyboardunifier_styleHidden=YES;
   if([note.name isEqual:UIKeyboardWillShowNotification])local_systemkeyboardunifier_styleHidden=NO;
   if([note.name isEqual:UIApplicationWillResignActiveNotification])local_systemkeyboardunifier_styleInactive=YES;
   if([note.name isEqual:UIApplicationDidBecomeActiveNotification])local_systemkeyboardunifier_styleInactive=NO;
   local_systemkeyboardunifier_refreshStyleViews();
  }];
 }
 });
 if(candidates){
 Class label=objc_getClass("TUICandidateLabel"),style=objc_getClass("UIKeyboardCandidateViewStyle");
 if(LKUReserve(&reg,1,label&&[label isSubclassOfClass:UILabel.class]&&local_systemkeyboardunifier_methodMatches(label,@selector(setTextColor:),NO,"v",@[@"@"]))){
  local_systemkeyboardunifier_hookViewStyle(label,YES,NO);
  LKUConfirm(&reg,1,labelConsumer);
 }
 SEL highlight=sel_registerName("highlightedTextColor");
 if(LKUReserve(&reg,2,(reg.ready&1)&&local_systemkeyboardunifier_methodMatches(style,highlight,NO,"@",@[]))){
  BOOL ok=local_systemkeyboardunifier_styleHook(style,highlight,"@",@[],(IMP)local_systemkeyboardunifier_highlightedTextMark,(IMP *)&local_systemkeyboardunifier_originalHighlightedText);
  LKUConfirm(&reg,2,ok);
 }
 }else{
 unsigned bit=4;
 for(NSString *name in @[@"UIKBBackdropView",@"UIKeyboardDockView",@"TUICandidateView"]){
  Class c=NSClassFromString(name);
  if(LKUReserve(&reg,bit,c&&[c isSubclassOfClass:UIView.class])){
   NSUInteger before=styleCount;
   local_systemkeyboardunifier_hookViewStyle(c,NO,[name isEqual:@"UIKBBackdropView"]);
   LKUConfirm(&reg,bit,styleCount>before);
  }
  bit<<=1;
 }
 }
 unsigned required=candidates?3u:28u;
 LKUReport((reg.ready&required)?LKUViewReady:LKUViewMissing);
 return (reg.ready&required)==required;
}
