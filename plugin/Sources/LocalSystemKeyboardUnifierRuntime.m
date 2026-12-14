#import "LocalSystemKeyboardUnifierDiagnostics.h"
#import "LocalSystemKeyboardUnifierActivation.h"
#import "LocalSystemKeyboardUnifierRuntime.h"
#import "LocalSystemKeyboardUnifierPlane.h"
#import "LocalSystemKeyboardUnifierAppearance.h"
#import "LocalSystemKeyboardUnifierABI.h"
#import "LocalSystemKeyboardUnifierConfig.h"
#import "LocalSystemKeyboardUnifierConstants.h"
#import <objc/message.h>
#import <substrate.h>
#import "LocalSystemKeyboardUnifierRelease.h"
#include <limits.h>
#include <math.h>
#import <QuartzCore/QuartzCore.h>

/* No guessed ivar offsets. Every private getter below is verified at runtime. */
static id local_systemkeyboardunifier_get(id obj,NSString *name) {
 SEL s=NSSelectorFromString(name);
 return local_systemkeyboardunifier_canCall(obj,s,"@",@[])?((id(*)(id,SEL))objc_msgSend)(obj,s):nil;
}
static BOOL local_systemkeyboardunifier_flag(id obj,NSString *name,BOOL fallback) {
 SEL s=NSSelectorFromString(name);
 return local_systemkeyboardunifier_canCall(obj,s,"B",@[])?((BOOL(*)(id,SEL))objc_msgSend)(obj,s):fallback;
}
static BOOL local_systemkeyboardunifier_pref(NSDictionary *p,NSString *key) {
 id n=p[key];return n && CFGetTypeID((__bridge CFTypeRef)n)==CFBooleanGetTypeID() && [n boolValue];
}
static uint64_t local_systemkeyboardunifier_epoch=1,local_systemkeyboardunifier_serial=0,local_systemkeyboardunifier_sessionEpoch=1;
static __thread unsigned local_systemkeyboardunifier_downDepth;
static char local_systemkeyboardunifier_sessionKey,local_systemkeyboardunifier_beganTouchKey;
static char local_systemkeyboardunifier_planeKey,local_systemkeyboardunifier_traitPlaneKey;
static __weak id local_systemkeyboardunifier_observedField;
static BOOL local_systemkeyboardunifier_epochsExhausted,local_systemkeyboardunifier_hidden,local_systemkeyboardunifier_inactive;
static int local_systemkeyboardunifier_keyIndex(id key);
@interface LocalSystemKeyboardUnifierPlane : NSObject {
@public LKUPlaneSnapshot snapshot;
}
@property(nonatomic,strong) NSMutableDictionary *keys;
@end
@implementation LocalSystemKeyboardUnifierPlane
@end
static LocalSystemKeyboardUnifierPlane *local_systemkeyboardunifier_plane(id root) {
 if(!root)return nil;
 LocalSystemKeyboardUnifierPlane *p=objc_getAssociatedObject(root,&local_systemkeyboardunifier_planeKey);
 if(!p){p=[LocalSystemKeyboardUnifierPlane new];p.keys=[NSMutableDictionary dictionary];objc_setAssociatedObject(root,&local_systemkeyboardunifier_planeKey,p,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
 return p;
}
static char local_systemkeyboardunifier_overlayKey;
static NSHashTable<UIView *> *local_systemkeyboardunifier_layouts;
static void local_systemkeyboardunifier_refreshSoon(void);
static void local_systemkeyboardunifier_clear(UIView *view) {
 CALayer *layer=objc_getAssociatedObject(view,&local_systemkeyboardunifier_overlayKey);
 [layer removeFromSuperlayer];
 if(layer)objc_setAssociatedObject(view,&local_systemkeyboardunifier_overlayKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static LKUBox local_systemkeyboardunifier_rect(CGRect f) {
 return (LKUBox){f.origin.x,f.origin.y,f.size.width,f.size.height};
}
static void local_systemkeyboardunifier_recordFrame(id root,id key,CGRect f) {
 int k=local_systemkeyboardunifier_keyIndex(key);if(!root||k<0)return;
 LocalSystemKeyboardUnifierPlane *p=local_systemkeyboardunifier_plane(root);
 if(!local_systemkeyboardunifier_observeKey(&p->snapshot,k,local_systemkeyboardunifier_rect(f),p.keys[@(k)]==key)){if(p->snapshot.mask)local_systemkeyboardunifier_refreshSoon();return;}
 if((p->snapshot.mask & (p->snapshot.mask-1u))==0)[p.keys removeAllObjects];
 if(p->snapshot.mask&(1u<<k))p.keys[@(k)]=key;
 local_systemkeyboardunifier_refreshSoon();
}

@interface LocalSystemKeyboardUnifierTouchSession : NSObject {
@public LKUTracker tracker; LKUSettings options; LKURelease releaseState;
}
@property(nonatomic,weak) UIView *layout;
@property(nonatomic,weak) id field;
@property(nonatomic,strong) id keyboard;
@property(nonatomic,strong) id key;
@property(nonatomic,strong) id plane;
@property(nonatomic,strong) NSDictionary *configuration;
@property(nonatomic,weak) UITouch *touch;
@property(nonatomic) BOOL suppressing;
@property(nonatomic) BOOL invalid;
@property(nonatomic) BOOL holdWaiting;
@property(nonatomic) BOOL finishing;
@property(nonatomic) BOOL passive;
@property(nonatomic) CGRect initialBounds;
@property(nonatomic,weak) UIWindow *initialWindow;
@property(nonatomic) int nativeIndex;
@end
@implementation LocalSystemKeyboardUnifierTouchSession
@end
static NSHashTable *local_systemkeyboardunifier_sessions;
static LKURegistration local_systemkeyboardunifier_registration;
static LKURoutes local_systemkeyboardunifier_routes;
static BOOL local_systemkeyboardunifier_letterTree(id root,UIView *layout,id target,BOOL display) {
 if(!root||!layout.window||layout.hidden)return NO;
 LocalSystemKeyboardUnifierPlane *p=display?local_systemkeyboardunifier_plane(root):nil;
 if(display&&!p)return NO;
 BOOL found=NO;
 NSMutableArray *stack=[NSMutableArray arrayWithObject:@[root,@0]];NSUInteger visits=0;uint32_t mask=0;
 NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
 while(stack.count && ++visits<=384) {
  NSArray *entry=stack.lastObject;[stack removeLastObject];id node=entry[0];NSUInteger depth=[entry[1] unsignedIntegerValue];
  if([seen containsObject:node])continue;[seen addObject:node];
  int k=local_systemkeyboardunifier_keyIndex(node);
  if(k>=0){
   if(mask&(1u<<k))return NO;
   if(display&&(p->snapshot.mask&(1u<<k))&&p.keys[@(k)]!=node)return NO;
   if(node==target)found=YES;
   mask|=1u<<k;continue;
  }
  if(depth>=6)return NO;
  id children=local_systemkeyboardunifier_get(node,@"subtrees");
  if(!children)continue;
  if(![children isKindOfClass:NSArray.class]||[children count]>64)return NO;
  for(id child in children)[stack addObject:@[child,@(depth+1)]];
 }
 return !stack.count && mask==LKU_LETTERS_MASK && (display||found);
}
static id local_systemkeyboardunifier_keyboard(void) {
 Class c=objc_getClass("UIKeyboardImpl");SEL s=sel_registerName("sharedInstance");
 return local_systemkeyboardunifier_methodMatches(c,s,YES,"@",@[])?((id(*)(id,SEL))objc_msgSend)(c,s):nil;
}
static BOOL local_systemkeyboardunifier_allowedInput(id keyboard,id field) {
 if(!field||!local_systemkeyboardunifier_flag(field,@"isFirstResponder",NO))return NO;
 id traits=local_systemkeyboardunifier_get(field,@"textInputTraits") ?: field;
 if(local_systemkeyboardunifier_flag(traits,@"isSecureTextEntry",YES))return NO;
 id mode=local_systemkeyboardunifier_get(keyboard,@"inputMode");
 id name=[mode isKindOfClass:NSString.class]?mode:local_systemkeyboardunifier_get(mode,@"normalizedIdentifier");
 if(![name isKindOfClass:NSString.class])return NO;
 return LKUSupportedMode(name);
}
static BOOL local_systemkeyboardunifier_current(LocalSystemKeyboardUnifierTouchSession *s);
static void local_systemkeyboardunifier_advanceSession(void);
static BOOL local_systemkeyboardunifier_trackResponder(id field);
static LKUContext local_systemkeyboardunifier_context(LocalSystemKeyboardUnifierTouchSession *s) {
 id field=local_systemkeyboardunifier_get(s.keyboard,@"delegateAsResponder");
 if(field!=local_systemkeyboardunifier_observedField){local_systemkeyboardunifier_observedField=field;local_systemkeyboardunifier_advanceSession();}
 id plane=local_systemkeyboardunifier_get(s.layout,@"keyplane");

 NSDictionary *now=[[LocalSystemKeyboardUnifierConfig local_systemkeyboardunifier_shared] local_systemkeyboardunifier_snapshot];
 BOOL good=!s.invalid && !local_systemkeyboardunifier_hidden && !local_systemkeyboardunifier_inactive && !local_systemkeyboardunifier_epochsExhausted && s.layout.window && now==s.configuration && field==s.field && plane==s.plane && s.initialWindow==s.layout.window && !s.layout.hidden && CGRectEqualToRect(s.initialBounds,s.layout.bounds) &&
  local_systemkeyboardunifier_keyIndex(s.key)==s.nativeIndex && (s.passive?(!s->options.symbols_enabled&&!s->options.optional_enabled&&!s->options.dismiss_down):local_systemkeyboardunifier_letterTree(plane,s.layout,s.key,NO)) && local_systemkeyboardunifier_allowedInput(s.keyboard,field);
 return (LKUContext){(uint64_t)(uintptr_t)(__bridge void *)field,(uint64_t)(uintptr_t)(__bridge void *)plane,local_systemkeyboardunifier_epoch,local_systemkeyboardunifier_sessionEpoch,good,good,!good,good};
}
static BOOL local_systemkeyboardunifier_current(LocalSystemKeyboardUnifierTouchSession *s) {
 if(!NSThread.isMainThread||s.invalid)return NO;
 LKUContext c=local_systemkeyboardunifier_context(s),saved=s->tracker.context;
 BOOL good=(![s.field conformsToProtocol:@protocol(UITextInput)]||![(id<UITextInput>)s.field markedTextRange])&&c.focus&&c.field==saved.field&&c.layout==saved.layout&&c.settings_epoch==saved.settings_epoch&&c.session_epoch==saved.session_epoch;
 if(!good)s.invalid=YES; /* Once stale, same-pointer return must not revive it. */
 return good;
}
static int local_systemkeyboardunifier_keyIndex(id key) {
 id rep=local_systemkeyboardunifier_get(key,@"representedString");
 if(![rep isKindOfClass:NSString.class]||[rep length]!=1)return -1;
 unichar c=[rep characterAtIndex:0];if(c>='a'&&c<='z')c-='a'-'A';
 return c>='A'&&c<='Z'?c-'A':-1;
}
static LKUSettings local_systemkeyboardunifier_options(NSDictionary *p) {
 LKUSettings s;local_systemkeyboardunifier_defaults(&s);
 s.enabled=local_systemkeyboardunifier_pref(p,@"enabled");s.symbols_enabled=local_systemkeyboardunifier_pref(p,@"symbolSwipeEnabled");
 s.optional_enabled=local_systemkeyboardunifier_pref(p,@"optionalGesturesEnabled");s.dismiss_down=local_systemkeyboardunifier_pref(p,@"nativeSwipeToDismissKeyboardEnabled");
 if(p[@"swipeThreshold"])s.threshold=[p[@"swipeThreshold"] doubleValue];
 if(p[@"holdDelayMS"])s.hold_ms=[p[@"holdDelayMS"] doubleValue];
 NSDictionary *map=[p[@"gestureActions"] isKindOfClass:NSDictionary.class]?p[@"gestureActions"]:@{};
 NSArray *directions=@[@"up",@"down",@"left",@"right",@"hold"];
 for(int k=0;k<26;k++)for(int d=0;d<5;d++) {
  NSString *key=[NSString stringWithFormat:@"%c.%@",'A'+k,directions[d]];id v=map[key];
  if([v isKindOfClass:NSNumber.class]&&CFGetTypeID((__bridge CFTypeRef)v)!=CFBooleanGetTypeID()&&[v doubleValue]==[v intValue]&&[v intValue]>=0&&[v intValue]<LKU_ACTION_COUNT)s.actions[k][d]=[v intValue];
 }
 return s;
}
static BOOL local_systemkeyboardunifier_canSuppress(id layout) {
 return local_systemkeyboardunifier_canCall(layout,sel_registerName("setActiveKey:"),"v",@[@"@"]);
}
static void local_systemkeyboardunifier_suppress(LocalSystemKeyboardUnifierTouchSession *s) {
 /* Never clear a key installed by another touch (including a same-key down). */
 UIView *layout=s.layout;
 if(!s||s->tracker.owner!=2||objc_getAssociatedObject(layout,&local_systemkeyboardunifier_sessionKey)!=s||
    !s.touch||local_systemkeyboardunifier_get(layout,@"activeKey")!=s.key||!local_systemkeyboardunifier_canSuppress(layout))return;
 s.suppressing=YES;
 @try {((void(*)(id,SEL,id))objc_msgSend)(layout,sel_registerName("setActiveKey:"),nil);}
 @finally {s.suppressing=NO;}
}
static void local_systemkeyboardunifier_invalidate(LocalSystemKeyboardUnifierTouchSession *s) {
 if(!s)return;s.invalid=YES;local_systemkeyboardunifier_releaseClose(&s->releaseState);
 local_systemkeyboardunifier_step(&s->tracker,&s->options,s->tracker.context,LKU_CANCEL_EVENT,s->tracker.gesture_id,s->tracker.key,0,0,0);
 /* No layout mutation here: delayed invalidation can run after a new down. */
}
static void local_systemkeyboardunifier_advanceSession(void) {
 for(UIView *view in local_systemkeyboardunifier_layouts.allObjects)local_systemkeyboardunifier_clear(view);
 local_systemkeyboardunifier_refreshSoon();
 if(local_systemkeyboardunifier_sessionEpoch==UINT64_MAX)local_systemkeyboardunifier_epochsExhausted=YES;
 else local_systemkeyboardunifier_sessionEpoch++;
 for(LocalSystemKeyboardUnifierTouchSession *s in local_systemkeyboardunifier_sessions.allObjects)local_systemkeyboardunifier_invalidate(s);
}
static char local_systemkeyboardunifier_responderClassKey;
static BOOL local_systemkeyboardunifier_trackResponder(id field) {
 if(![field isKindOfClass:UIResponder.class])return NO;
 Class cls=object_getClass(field);
 if(objc_getAssociatedObject(cls,&local_systemkeyboardunifier_responderClassKey))return YES;
 NSArray *names=@[@"becomeFirstResponder",@"resignFirstResponder"];
 for(NSString *name in names)if(!local_systemkeyboardunifier_methodMatches(cls,NSSelectorFromString(name),NO,"B",@[]))return NO;
 /* Hook the concrete class, not just UIResponder: overrides need not call super.
    These are public lifecycle methods; no guessed document/private ivar. */
 for(NSString *name in names){
  SEL selector=NSSelectorFromString(name);__block IMP original=NULL;
  IMP replacement=imp_implementationWithBlock(^BOOL(id object){
   if(NSThread.isMainThread && (object==local_systemkeyboardunifier_observedField||object==local_systemkeyboardunifier_get(local_systemkeyboardunifier_keyboard(),@"delegateAsResponder")))local_systemkeyboardunifier_advanceSession();
   return ((BOOL(*)(id,SEL))original)(object,selector);
  });
  MSHookMessageEx(cls,selector,replacement,&original);
 }
 objc_setAssociatedObject(cls,&local_systemkeyboardunifier_responderClassKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);return YES;
}
static void local_systemkeyboardunifier_retire(UIView *layout) {
 LocalSystemKeyboardUnifierTouchSession *old=objc_getAssociatedObject(layout,&local_systemkeyboardunifier_sessionKey);
 /* Called before the original down/began, never after it establishes a new key. */
 if(old){local_systemkeyboardunifier_suppress(old);local_systemkeyboardunifier_invalidate(old);}
 objc_setAssociatedObject(layout,&local_systemkeyboardunifier_sessionKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void (*local_systemkeyboardunifier_oldHold)(id,SEL);
static void local_systemkeyboardunifier_processHold(id self,SEL cmd,BOOL nativeCallback);
static void local_systemkeyboardunifier_scheduleHold(LocalSystemKeyboardUnifierTouchSession *s) {
 if(!local_systemkeyboardunifier_oldHold||s.holdWaiting||!local_systemkeyboardunifier_current(s)||!local_systemkeyboardunifier_waitForHold(&s->tracker,local_systemkeyboardunifier_context(s),CACurrentMediaTime()*1000))return;
 s.holdWaiting=YES;
 double delay=MAX(1.0,s->tracker.start_ms+s->options.hold_ms-CACurrentMediaTime()*1000);
 __weak LocalSystemKeyboardUnifierTouchSession *weakSession=s;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*1000000.0)),dispatch_get_main_queue(),^{
  LocalSystemKeyboardUnifierTouchSession *live=weakSession;UIView *view=live.layout;
  if(!live||!view||objc_getAssociatedObject(view,&local_systemkeyboardunifier_sessionKey)!=live||!local_systemkeyboardunifier_current(live))return;
  live.holdWaiting=NO;
  if(live->tracker.owner||live.touch.window!=view.window||(live.touch.phase!=UITouchPhaseBegan&&live.touch.phase!=UITouchPhaseMoved&&live.touch.phase!=UITouchPhaseStationary))return;
  local_systemkeyboardunifier_processHold(view,sel_registerName("longPressAction"),NO);
 });
}
static void local_systemkeyboardunifier_begin(UIView *layout,id key,CGPoint point) {
 UITouch *touch=objc_getAssociatedObject(layout,&local_systemkeyboardunifier_beganTouchKey);
 if(!NSThread.isMainThread||!layout.window||!touch||touch.phase!=UITouchPhaseBegan||touch.window!=layout.window||!isfinite(point.x)||!isfinite(point.y))return;
 NSDictionary *p=[[LocalSystemKeyboardUnifierConfig local_systemkeyboardunifier_shared] local_systemkeyboardunifier_snapshot];
 if(!local_systemkeyboardunifier_routes.gestures&&!local_systemkeyboardunifier_routes.feedback)return;
 LKUSettings options=local_systemkeyboardunifier_options(p);
 if(!local_systemkeyboardunifier_routes.swipe)options.symbols_enabled=NO;
 if(!local_systemkeyboardunifier_routes.hold)for(int k=0;k<26;k++)options.actions[k][LKU_HOLD]=LKU_NATIVE;
 BOOL feedback=local_systemkeyboardunifier_routes.feedback&&local_systemkeyboardunifier_pref(p,@"nativeTapHapticFeedbackEnabled");
 BOOL actions=local_systemkeyboardunifier_routes.gestures&&(options.symbols_enabled||options.optional_enabled||options.dismiss_down);
 if(!options.enabled||(!actions&&!feedback)||layout.hidden)return;
 int index=local_systemkeyboardunifier_keyIndex(key);id keyboard=local_systemkeyboardunifier_keyboard();
 id field=local_systemkeyboardunifier_get(keyboard,@"delegateAsResponder"),plane=local_systemkeyboardunifier_get(layout,@"keyplane");
 if(field!=local_systemkeyboardunifier_observedField){local_systemkeyboardunifier_observedField=field;local_systemkeyboardunifier_advanceSession();}
 if(index<0||!local_systemkeyboardunifier_allowedInput(keyboard,field)||!local_systemkeyboardunifier_trackResponder(field)||!plane||local_systemkeyboardunifier_serial==UINT64_MAX||local_systemkeyboardunifier_epochsExhausted)return;
 CGPoint start=[touch locationInView:layout];
 BOOL nativeKey=local_systemkeyboardunifier_get(layout,@"activeKey")==key && CGRectContainsPoint(layout.bounds,start);
 LKUSessionKind kind=LKUPickSession(options.enabled,nativeKey,feedback,actions,
    actions&&nativeKey&&local_systemkeyboardunifier_letterTree(plane,layout,key,NO));
 if(kind==LKUSkip)return;
 if(kind==LKUPassive){
  options.symbols_enabled=false;options.optional_enabled=false;options.dismiss_down=false;
 }
 LocalSystemKeyboardUnifierTouchSession *s=[LocalSystemKeyboardUnifierTouchSession new];
 s.layout=layout;s.key=key;s.keyboard=keyboard;s.field=field;s.plane=plane;s.configuration=p;s->options=options;s.touch=touch;
 s.passive=kind==LKUPassive;s.initialBounds=layout.bounds;s.initialWindow=layout.window;s.nativeIndex=index;
 local_systemkeyboardunifier_initTracker(&s->tracker);
 if([field conformsToProtocol:@protocol(UITextInput)]&&[(id<UITextInput>)field markedTextRange])return;
 LKUResult r=local_systemkeyboardunifier_step(&s->tracker,&s->options,local_systemkeyboardunifier_context(s),LKU_DOWN_EVENT,++local_systemkeyboardunifier_serial,index,start.x,start.y,CACurrentMediaTime()*1000);
 if(r.decision!=LKU_TRACK)return;
 objc_setAssociatedObject(layout,&local_systemkeyboardunifier_sessionKey,s,OBJC_ASSOCIATION_RETAIN_NONATOMIC);[local_systemkeyboardunifier_sessions addObject:s];
 if(!s.passive)local_systemkeyboardunifier_scheduleHold(s);
}
static void (*local_systemkeyboardunifier_oldBegan)(id,SEL,NSSet *,UIEvent *);
static void (*local_systemkeyboardunifier_oldCancelled)(id,SEL,NSSet *,UIEvent *);
static void (*local_systemkeyboardunifier_oldEnded)(id,SEL,NSSet *,UIEvent *);
static void (*local_systemkeyboardunifier_oldMoveWindow)(id,SEL,UIWindow *);
static void (*local_systemkeyboardunifier_oldSetActive)(id,SEL,id);
static void local_systemkeyboardunifier_touchesBegan(id self,SEL cmd,NSSet *touches,UIEvent *event) {
 if(!NSThread.isMainThread){local_systemkeyboardunifier_oldBegan(self,cmd,touches,event);return;}
 local_systemkeyboardunifier_retire(self);
 for(LocalSystemKeyboardUnifierTouchSession *s in local_systemkeyboardunifier_sessions.allObjects)if(s.layout==self)local_systemkeyboardunifier_invalidate(s);
 UITouch *touch=touches.count==1?touches.anyObject:nil;
 BOOL single=[touch isKindOfClass:UITouch.class]&&touch.phase==UITouchPhaseBegan&&event.allTouches.count==1&&[event.allTouches containsObject:touch];
 /* Identity is only available during this proven public began dispatch. A
    private down outside it is deliberately native, never guessed from info. */
 objc_setAssociatedObject(self,&local_systemkeyboardunifier_beganTouchKey,single?touch:nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 @try {local_systemkeyboardunifier_oldBegan(self,cmd,touches,event);}
 @finally {objc_setAssociatedObject(self,&local_systemkeyboardunifier_beganTouchKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
}
static void local_systemkeyboardunifier_touchesCancelled(id self,SEL cmd,NSSet *touches,UIEvent *event) {
 LocalSystemKeyboardUnifierTouchSession *s=objc_getAssociatedObject(self,&local_systemkeyboardunifier_sessionKey);
 if(NSThread.isMainThread&&s&&[touches containsObject:s.touch]){
  local_systemkeyboardunifier_suppress(s);local_systemkeyboardunifier_invalidate(s);
  objc_setAssociatedObject(self,&local_systemkeyboardunifier_sessionKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 }
 local_systemkeyboardunifier_oldCancelled(self,cmd,touches,event);
}
static void local_systemkeyboardunifier_touchesEnded(id self,SEL cmd,NSSet *touches,UIEvent *event) {
 @try {local_systemkeyboardunifier_oldEnded(self,cmd,touches,event);}
 @finally {
  LocalSystemKeyboardUnifierTouchSession *s=objc_getAssociatedObject(self,&local_systemkeyboardunifier_sessionKey);
  if(NSThread.isMainThread&&s&&[touches containsObject:s.touch]){
   /* No private up arrived: expire, never synthesize an up/action. */
   local_systemkeyboardunifier_suppress(s);local_systemkeyboardunifier_invalidate(s);
   objc_setAssociatedObject(self,&local_systemkeyboardunifier_sessionKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  }
 }
}
static void local_systemkeyboardunifier_willMoveWindow(id self,SEL cmd,UIWindow *window) {
 if(NSThread.isMainThread){
  local_systemkeyboardunifier_clear(self);[local_systemkeyboardunifier_layouts removeObject:self];
  local_systemkeyboardunifier_retire(self);local_systemkeyboardunifier_advanceSession();
  if(window)[local_systemkeyboardunifier_layouts addObject:self];
 }
 local_systemkeyboardunifier_oldMoveWindow(self,cmd,window);
}
static void local_systemkeyboardunifier_setActive(id self,SEL cmd,id key) {
 LocalSystemKeyboardUnifierTouchSession *s=objc_getAssociatedObject(self,&local_systemkeyboardunifier_sessionKey);
 if(NSThread.isMainThread&&s&&!s.suppressing&&key!=s.key&&!(s.finishing&&!key)){
  local_systemkeyboardunifier_giveToNative(&s->tracker);
  if(s->tracker.owner==2)local_systemkeyboardunifier_invalidate(s);
 }
 local_systemkeyboardunifier_oldSetActive(self,cmd,key);
}
static NSString *local_systemkeyboardunifier_text(LocalSystemKeyboardUnifierTouchSession *s,LKUResult r) {
 if(r.action==LKU_SYMBOL)return [NSString stringWithUTF8String:local_systemkeyboardunifier_symbol(r.key)];
 if(r.direction<0||r.direction>=LKU_DIRECTION_COUNT)return nil;
 NSString *binding=[NSString stringWithFormat:@"%c.%@",'A'+r.key,@[@"up",@"down",@"left",@"right",@"hold"][r.direction]];
 id texts=s.configuration[@"gestureText"],text=[texts isKindOfClass:NSDictionary.class]?texts[binding]:nil;
 return [text isKindOfClass:NSString.class]?text:nil;
}
static char local_systemkeyboardunifier_releaseKey;
static id (*local_systemkeyboardunifier_oldFactoryQ)(id,SEL,id,id,unsigned long long);
static id (*local_systemkeyboardunifier_oldFactoryI)(id,SEL,id,id,unsigned int);
static BOOL local_systemkeyboardunifier_factoryAvailable(void){return local_systemkeyboardunifier_oldFactoryQ!=NULL||local_systemkeyboardunifier_oldFactoryI!=NULL;}
static BOOL local_systemkeyboardunifier_liveRelease(LocalSystemKeyboardUnifierTouchSession *s,UIView *layout){
 UITouch *touch=s.touch;
 return touch&&touch.phase==UITouchPhaseEnded&&touch.window&&touch.window==layout.window&&layout==s.layout&&
  local_systemkeyboardunifier_current(s)&&objc_getAssociatedObject(layout,&local_systemkeyboardunifier_sessionKey)==s;
}
static id local_systemkeyboardunifier_factory(id self,SEL cmd,id string,id key,uint64_t flags,BOOL wide){
 LocalSystemKeyboardUnifierTouchSession *s=NSThread.isMainThread?objc_getAssociatedObject(self,&local_systemkeyboardunifier_releaseKey):nil;
 LKUReleaseRoute route=LKU_RELEASE_PASS;BOOL substituted=NO;id originalString=string;
 if(s&&!s->releaseState.closed){
  /* Detach before any getters, including text validation. Re-entry is native. */
  objc_setAssociatedObject(self,&local_systemkeyboardunifier_releaseKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  unsigned letter=[string isKindOfClass:NSString.class]&&[string length]==1?[string characterAtIndex:0]:0;
  route=local_systemkeyboardunifier_releaseTake(&s->releaseState,s->tracker.gesture_id,(uintptr_t)(__bridge void *)key,letter,flags,local_systemkeyboardunifier_liveRelease(s,self));
  if(route==LKU_RELEASE_SYMBOL&&!s.passive){
   const char *symbol=local_systemkeyboardunifier_symbol(s->tracker.key);
   if(symbol){NSString *candidate=[NSString stringWithUTF8String:symbol];if(candidate){string=candidate;substituted=YES;}}
  }
 }
 id event=wide?local_systemkeyboardunifier_oldFactoryQ(self,cmd,string,key,flags):local_systemkeyboardunifier_oldFactoryI(self,cmd,string,key,(unsigned int)flags);
 /* The captured upstream selector is a factory, not a submitter. If it cannot
    construct the replacement, request the original event once and never queue. */
 if(!event&&substituted)event=wide?local_systemkeyboardunifier_oldFactoryQ(self,cmd,originalString,key,flags):local_systemkeyboardunifier_oldFactoryI(self,cmd,originalString,key,(unsigned int)flags);
 if(event&&route==LKU_RELEASE_TAP&&local_systemkeyboardunifier_routes.feedback&&local_systemkeyboardunifier_liveRelease(s,self)){
  @try{
   static UIImpactFeedbackGenerator *feedback;
   if(!feedback)feedback=[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
   [feedback impactOccurred];
  }@catch(NSException *exception){ (void)exception; /* Feedback must never cancel native input. */ }
 }
 return event;
}
static id local_systemkeyboardunifier_factoryQ(id self,SEL cmd,id string,id key,unsigned long long flags){return local_systemkeyboardunifier_factory(self,cmd,string,key,flags,YES);}
static id local_systemkeyboardunifier_factoryI(id self,SEL cmd,id string,id key,unsigned int flags){return local_systemkeyboardunifier_factory(self,cmd,string,key,flags,NO);}
static BOOL local_systemkeyboardunifier_canClaim(LocalSystemKeyboardUnifierTouchSession *s,LKUResult r) {
 if(s.passive)return NO;
 if(r.action==LKU_SYMBOL)return local_systemkeyboardunifier_factoryAvailable()&&local_systemkeyboardunifier_current(s)&&local_systemkeyboardunifier_get(s.layout,@"activeKey")==s.key;
 return local_systemkeyboardunifier_current(s)&&local_systemkeyboardunifier_canSuppress(s.layout)&&
  local_systemkeyboardunifier_canPerformAction(r.action,s.keyboard,s.field,s.layout,s.key,local_systemkeyboardunifier_text(s,r),^BOOL{return local_systemkeyboardunifier_current(s);});
}
static void (*local_systemkeyboardunifier_oldDown4)(id,SEL,id,id,CGPoint,id);
static void (*local_systemkeyboardunifier_oldDown3)(id,SEL,id,CGPoint,id);
static void local_systemkeyboardunifier_down4(id self,SEL cmd,id key,id info,CGPoint p,id context) {
 BOOL top=local_systemkeyboardunifier_downDepth++==0;
 if(top&&NSThread.isMainThread)local_systemkeyboardunifier_retire(self);
 @try {local_systemkeyboardunifier_oldDown4(self,cmd,key,info,p,context);}
 @finally {local_systemkeyboardunifier_downDepth--;}
 if(top)local_systemkeyboardunifier_begin(self,key,p);
}
static void local_systemkeyboardunifier_down3(id self,SEL cmd,id key,CGPoint p,id context) {
 BOOL top=local_systemkeyboardunifier_downDepth++==0;
 if(top&&NSThread.isMainThread)local_systemkeyboardunifier_retire(self);
 @try {local_systemkeyboardunifier_oldDown3(self,cmd,key,p,context);}
 @finally {local_systemkeyboardunifier_downDepth--;}
 if(top)local_systemkeyboardunifier_begin(self,key,p);
}
static void (*local_systemkeyboardunifier_oldDrag)(id,SEL,id);
static void local_systemkeyboardunifier_drag(id self,SEL cmd,id object) {
 LocalSystemKeyboardUnifierTouchSession *s=objc_getAssociatedObject(self,&local_systemkeyboardunifier_sessionKey);
 if(!s||!NSThread.isMainThread||![object isKindOfClass:UITouch.class]||s.touch!=object){local_systemkeyboardunifier_oldDrag(self,cmd,object);return;}
 UITouch *touch=object;
 if(touch.phase==UITouchPhaseCancelled||touch.window!=s.layout.window||!local_systemkeyboardunifier_current(s))local_systemkeyboardunifier_invalidate(s);
 if(s.invalid){if(s->tracker.owner==2){local_systemkeyboardunifier_suppress(s);return;}local_systemkeyboardunifier_oldDrag(self,cmd,object);return;}
 if(s->tracker.owner!=2&&local_systemkeyboardunifier_get(self,@"activeKey")!=s.key)local_systemkeyboardunifier_giveToNative(&s->tracker);
 CGPoint p=[touch locationInView:s.layout];
 double ms=CACurrentMediaTime()*1000;
 LKUContext now=local_systemkeyboardunifier_context(s);
 LKUResult r=local_systemkeyboardunifier_step(&s->tracker,&s->options,now,LKU_MOVE_EVENT,s->tracker.gesture_id,s->tracker.key,p.x,p.y,ms);
 if(s.passive){
  if(r.decision!=LKU_TRACK||r.action!=LKU_NATIVE)local_systemkeyboardunifier_invalidate(s);
  local_systemkeyboardunifier_oldDrag(self,cmd,object);return;
 }
 if(r.decision==LKU_PREVIEW&&local_systemkeyboardunifier_canClaim(s,r)&&local_systemkeyboardunifier_claim(&s->tracker,local_systemkeyboardunifier_context(s),r.gesture_id))return;
 if(r.decision==LKU_ABORT)local_systemkeyboardunifier_invalidate(s);
 if(local_systemkeyboardunifier_releaseMove(&s->tracker,now,r,p.x,p.y,ms)!=LKU_FORWARD)return;
 local_systemkeyboardunifier_oldDrag(self,cmd,object);
}
static void (*local_systemkeyboardunifier_oldUp)(id,SEL,id,id);
static void local_systemkeyboardunifier_up(id self,SEL cmd,id object,id execution) {
 LocalSystemKeyboardUnifierTouchSession *s=objc_getAssociatedObject(self,&local_systemkeyboardunifier_sessionKey);
 if(NSThread.isMainThread){
  LocalSystemKeyboardUnifierTouchSession *outer=objc_getAssociatedObject(self,&local_systemkeyboardunifier_releaseKey);
  if(outer)local_systemkeyboardunifier_releaseClose(&outer->releaseState);
 }
 if(!s||!NSThread.isMainThread||![object isKindOfClass:UITouch.class]||s.touch!=object){local_systemkeyboardunifier_oldUp(self,cmd,object,execution);return;}
 if(s.finishing){
  local_systemkeyboardunifier_releaseClose(&s->releaseState);
  local_systemkeyboardunifier_oldUp(self,cmd,object,execution);return;
 }
 s.finishing=YES;
 UITouch *touch=object;
 @try {
  if(!local_systemkeyboardunifier_liveRelease(s,self))local_systemkeyboardunifier_invalidate(s);
  LKUAction action=LKU_NATIVE;
  LKUReleaseRoute route=LKU_RELEASE_PASS;
  if(!s.invalid){
   if(s->tracker.owner!=2&&local_systemkeyboardunifier_get(self,@"activeKey")!=s.key)local_systemkeyboardunifier_giveToNative(&s->tracker);
   CGPoint p=[touch locationInView:s.layout];double ms=CACurrentMediaTime()*1000;
   LKUResult r=local_systemkeyboardunifier_step(&s->tracker,&s->options,local_systemkeyboardunifier_context(s),LKU_UP_EVENT,s->tracker.gesture_id,s->tracker.key,p.x,p.y,ms);
   if(r.decision==LKU_PROPOSE&&local_systemkeyboardunifier_canClaim(s,r)&&local_systemkeyboardunifier_claim(&s->tracker,local_systemkeyboardunifier_context(s),r.gesture_id)){
    action=local_systemkeyboardunifier_commit(&s->tracker,local_systemkeyboardunifier_context(s),r.gesture_id);
    if(action==LKU_NATIVE)local_systemkeyboardunifier_invalidate(s);
    else if(action!=LKU_SYMBOL){
     local_systemkeyboardunifier_suppress(s);
     BOOL (^current)(void)=^BOOL{return local_systemkeyboardunifier_current(s);};
     if(!local_systemkeyboardunifier_sendAction(action,s.keyboard,s.field,s.layout,s.key,execution,local_systemkeyboardunifier_text(s,r),current))local_systemkeyboardunifier_invalidate(s);
    }
   }else if(s->tracker.owner==2||r.decision==LKU_ABORT)local_systemkeyboardunifier_invalidate(s);
   if(!s.invalid&&(!s.passive||action==LKU_NATIVE)&&(action==LKU_SYMBOL||r.decision==LKU_PASS)&&local_systemkeyboardunifier_factoryAvailable()){
    BOOL live=local_systemkeyboardunifier_get(self,@"activeKey")==s.key&&local_systemkeyboardunifier_liveRelease(s,self);
    route=local_systemkeyboardunifier_releaseEnd(&s->tracker,LKU_RELEASE_PASS,action,(uintptr_t)(__bridge void *)s.key,live,local_systemkeyboardunifier_pref(s.configuration,@"nativeTapHapticFeedbackEnabled"),ms,&s->releaseState);
   }
  }
  if(route!=LKU_RELEASE_PASS){
   objc_setAssociatedObject(self,&local_systemkeyboardunifier_releaseKey,s,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  }else{
   /* setActiveKey:nil is NOT proof of consumption for optional actions. */
   if(action!=LKU_SYMBOL)local_systemkeyboardunifier_suppress(s);
   if(objc_getAssociatedObject(self,&local_systemkeyboardunifier_sessionKey)==s)objc_setAssociatedObject(self,&local_systemkeyboardunifier_sessionKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  }
  local_systemkeyboardunifier_oldUp(self,cmd,object,execution);
 }@finally{
  local_systemkeyboardunifier_releaseClose(&s->releaseState);
  if(objc_getAssociatedObject(self,&local_systemkeyboardunifier_releaseKey)==s)objc_setAssociatedObject(self,&local_systemkeyboardunifier_releaseKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  if(objc_getAssociatedObject(self,&local_systemkeyboardunifier_sessionKey)==s)objc_setAssociatedObject(self,&local_systemkeyboardunifier_sessionKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 }
}
static void local_systemkeyboardunifier_processHold(id self,SEL cmd,BOOL nativeCallback) {
 LocalSystemKeyboardUnifierTouchSession *s=objc_getAssociatedObject(self,&local_systemkeyboardunifier_sessionKey);
 if(!s||!NSThread.isMainThread){if(nativeCallback)local_systemkeyboardunifier_oldHold(self,cmd);return;}
 if(s.passive){local_systemkeyboardunifier_invalidate(s);if(nativeCallback)local_systemkeyboardunifier_oldHold(self,cmd);return;}
 if(!local_systemkeyboardunifier_current(s))local_systemkeyboardunifier_invalidate(s);
 if(s->tracker.owner==2)return; /* Native timer cannot rewrite an owned direction. */
 if(!s.invalid){
  CGPoint point=[s.touch locationInView:s.layout];double ms=CACurrentMediaTime()*1000;
  LKUResult r=local_systemkeyboardunifier_step(&s->tracker,&s->options,local_systemkeyboardunifier_context(s),LKU_MOVE_EVENT,s->tracker.gesture_id,s->tracker.key,point.x,point.y,ms);
  if(r.decision==LKU_PREVIEW&&r.direction==LKU_HOLD&&local_systemkeyboardunifier_canClaim(s,r)&&local_systemkeyboardunifier_claim(&s->tracker,local_systemkeyboardunifier_context(s),r.gesture_id))return;
  if(local_systemkeyboardunifier_waitForHold(&s->tracker,local_systemkeyboardunifier_context(s),ms)){
   local_systemkeyboardunifier_scheduleHold(s);return;
  }
 }
 if(s->tracker.owner==2)return;
 if(local_systemkeyboardunifier_holdFallback(&s->tracker,nativeCallback))local_systemkeyboardunifier_oldHold(self,cmd);
}
static void local_systemkeyboardunifier_hold(id self,SEL cmd) {
 local_systemkeyboardunifier_processHold(self,cmd,YES);
}
static id local_systemkeyboardunifier_oldTraits(id,SEL,id,id);
static id (*local_systemkeyboardunifier_traitsIMP)(id,SEL,id,id);
BOOL local_systemkeyboardunifier_hasSharedTraits(void){return local_systemkeyboardunifier_traitsIMP!=NULL;}
static char local_systemkeyboardunifier_traitKey;
static id local_systemkeyboardunifier_oldTraits(id self,SEL cmd,id key,id plane) {
 id traits=local_systemkeyboardunifier_shadowTraits(self,cmd,key,plane,(IMP)local_systemkeyboardunifier_traitsIMP);
 if(traits&&NSThread.isMainThread){
  LKUReport(LKUFactoryHit);
  objc_setAssociatedObject(traits,&local_systemkeyboardunifier_traitKey,key,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  objc_setAssociatedObject(traits,&local_systemkeyboardunifier_traitPlaneKey,plane,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 }
 return traits;
}
static void (*local_systemkeyboardunifier_renderIMP)(id,SEL,id,id);
static void local_systemkeyboardunifier_render(id self,SEL cmd,id contents,id traits) {
 local_systemkeyboardunifier_renderIMP(self,cmd,contents,traits);
 LKUReport(LKURenderHit);
 if(!NSThread.isMainThread)return;
 NSDictionary *p=[[LocalSystemKeyboardUnifierConfig local_systemkeyboardunifier_shared] local_systemkeyboardunifier_snapshot];
 if(!local_systemkeyboardunifier_pref(p,@"enabled"))return;
 if(!local_systemkeyboardunifier_pref(p,@"symbolSwipeEnabled"))return;
 id keyboard=local_systemkeyboardunifier_keyboard(),field=local_systemkeyboardunifier_get(keyboard,@"delegateAsResponder");
 if(!local_systemkeyboardunifier_allowedInput(keyboard,field)){local_systemkeyboardunifier_refreshSoon();return;}
 id key=objc_getAssociatedObject(traits,&local_systemkeyboardunifier_traitKey);
 id plane=objc_getAssociatedObject(traits,&local_systemkeyboardunifier_traitPlaneKey);
 if(!plane||local_systemkeyboardunifier_keyIndex(key)<0)return;
 id geometry=local_systemkeyboardunifier_get(traits,@"geometry");SEL frameSEL=sel_registerName("paddedFrame");
 CGRect frame=CGRectZero;
 if(local_systemkeyboardunifier_canCall(geometry,frameSEL,@encode(CGRect),@[]))
  frame=((CGRect(*)(id,SEL))objc_msgSend)(geometry,frameSEL);
 local_systemkeyboardunifier_recordFrame(plane,key,frame);
}
/* Never keep the renderer or its graphics context past an individual key.
   Publish a single non-interactive layer after the observed layout is complete. */
static BOOL local_systemkeyboardunifier_refreshQueued;
static char local_systemkeyboardunifier_stampKey;
static void local_systemkeyboardunifier_display(UIView *layout) {
 NSDictionary *config=[[LocalSystemKeyboardUnifierConfig local_systemkeyboardunifier_shared] local_systemkeyboardunifier_snapshot];
 if(local_systemkeyboardunifier_inactive||local_systemkeyboardunifier_hidden||!local_systemkeyboardunifier_pref(config,@"enabled")||
    !local_systemkeyboardunifier_pref(config,@"symbolSwipeEnabled")||!layout.window||layout.hidden){local_systemkeyboardunifier_clear(layout);return;}
 id root=local_systemkeyboardunifier_get(layout,@"keyplane"),keyboard=local_systemkeyboardunifier_keyboard();
 id field=local_systemkeyboardunifier_get(keyboard,@"delegateAsResponder");
 if(!local_systemkeyboardunifier_allowedInput(keyboard,field)){LKUReport(LKUInputSkipped);local_systemkeyboardunifier_clear(layout);return;}
 LocalSystemKeyboardUnifierPlane *observed=local_systemkeyboardunifier_plane(root);
 if(!observed||!observed->snapshot.mask){LKUReport(LKUGeometryMissing);local_systemkeyboardunifier_clear(layout);return;}
 if(!local_systemkeyboardunifier_letterTree(root,layout,nil,YES)){LKUReport(LKUPlaneSkipped);local_systemkeyboardunifier_clear(layout);return;}
 if(!local_systemkeyboardunifier_trackResponder(field)){LKUReport(LKUInputSkipped);local_systemkeyboardunifier_clear(layout);return;}
 LKUReport(LKUQwerty);
 LocalSystemKeyboardUnifierPlane *p=local_systemkeyboardunifier_plane(root);
 CGRect bounds=layout.bounds;
 NSArray *stamp=@[[NSValue valueWithNonretainedObject:root],@(p->snapshot.generation),@(local_systemkeyboardunifier_epoch),[NSValue valueWithCGRect:bounds],@(layout.traitCollection.userInterfaceStyle),@(layout.window.screen.scale)];
 CALayer *old=objc_getAssociatedObject(layout,&local_systemkeyboardunifier_overlayKey);
 if(old&&old.superlayer==layout.layer&&[stamp isEqual:objc_getAssociatedObject(old,&local_systemkeyboardunifier_stampKey)])return;
 LKUSettings settings=local_systemkeyboardunifier_options(config);
 uint32_t mask=local_systemkeyboardunifier_visibleHints(&p->snapshot,local_systemkeyboardunifier_rect(bounds),&settings);
 CGFloat font=config[@"symbolFontSize"]?[config[@"symbolFontSize"] doubleValue]:9;
 CGFloat opacity=config[@"symbolOpacity"]?[config[@"symbolOpacity"] doubleValue]:0.8;
 if(!mask)LKUReport(LKUGeometryMissing);
 if(!mask||opacity<=0){local_systemkeyboardunifier_clear(layout);return;}
 CALayer *container=[CALayer layer];container.frame=bounds;container.masksToBounds=YES;
 UIColor *color=[[UIColor.secondaryLabelColor resolvedColorWithTraitCollection:layout.traitCollection] colorWithAlphaComponent:opacity];
 for(int k=0;k<26;k++)if(mask&(1u<<k)){
  LKUBox b=p->snapshot.frames[k];CGFloat size=MIN(font,b.height*0.28);
  CATextLayer *glyph=[CATextLayer layer];glyph.contentsScale=layout.window.screen.scale;
  glyph.alignmentMode=kCAAlignmentCenter;glyph.foregroundColor=color.CGColor;glyph.fontSize=size;
  glyph.string=[NSString stringWithUTF8String:local_systemkeyboardunifier_symbol(k)];
  glyph.frame=CGRectMake(b.x-bounds.origin.x,b.y-bounds.origin.y+1,b.width,ceil(size*1.4));
  [container addSublayer:glyph];
 }
 [CATransaction begin];[CATransaction setDisableActions:YES];
 local_systemkeyboardunifier_clear(layout);[layout.layer addSublayer:container];
 objc_setAssociatedObject(container,&local_systemkeyboardunifier_stampKey,stamp,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 objc_setAssociatedObject(layout,&local_systemkeyboardunifier_overlayKey,container,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 [CATransaction commit];
 if(container.superlayer==layout.layer&&container.sublayers.count)LKUReport(LKUOverlayAttached);
}
static void local_systemkeyboardunifier_refreshSoon(void) {
 if(local_systemkeyboardunifier_refreshQueued)return;
 local_systemkeyboardunifier_refreshQueued=YES;
 dispatch_async(dispatch_get_main_queue(),^{
  local_systemkeyboardunifier_refreshQueued=NO;
  for(UIView *layout in local_systemkeyboardunifier_layouts.allObjects)local_systemkeyboardunifier_display(layout);
 });
}
static void (*local_systemkeyboardunifier_oldLayout)(id,SEL);
static void local_systemkeyboardunifier_layoutSubviews(UIView *view,SEL cmd) {
 local_systemkeyboardunifier_oldLayout(view,cmd);
 LKUReport(LKULayoutHit);
 if(!NSThread.isMainThread||!view.window)return;
 [local_systemkeyboardunifier_layouts addObject:view];local_systemkeyboardunifier_refreshSoon();
}
static void local_systemkeyboardunifier_observeLayout(void){
 static dispatch_once_t once;
 dispatch_once(&once,^{
 local_systemkeyboardunifier_sessions=[NSHashTable weakObjectsHashTable];
 local_systemkeyboardunifier_layouts=[NSHashTable weakObjectsHashTable];
 [[NSNotificationCenter defaultCenter] addObserverForName:LocalSystemKeyboardUnifierPreferencesChanged object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
  if(local_systemkeyboardunifier_epoch<UINT64_MAX)local_systemkeyboardunifier_epoch++;
  else local_systemkeyboardunifier_epochsExhausted=YES;
  local_systemkeyboardunifier_refreshSoon();
  for(LocalSystemKeyboardUnifierTouchSession *s in local_systemkeyboardunifier_sessions.allObjects)local_systemkeyboardunifier_invalidate(s);
 }];
 for(NSString *name in @[UIApplicationWillResignActiveNotification,UIKeyboardWillHideNotification,UIApplicationDidBecomeActiveNotification,UIKeyboardWillShowNotification,UITextInputCurrentInputModeDidChangeNotification])
 [[NSNotificationCenter defaultCenter] addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
  if([n.name isEqual:UIApplicationWillResignActiveNotification])local_systemkeyboardunifier_inactive=YES;
  if([n.name isEqual:UIApplicationDidBecomeActiveNotification])local_systemkeyboardunifier_inactive=NO;
  if([n.name isEqual:UIKeyboardWillHideNotification])local_systemkeyboardunifier_hidden=YES;
  if([n.name isEqual:UIKeyboardWillShowNotification])local_systemkeyboardunifier_hidden=NO;
  local_systemkeyboardunifier_advanceSession();
 }];
 });
}
BOOL local_systemkeyboardunifier_installKeyboardHooks(void) {
 if(!LOCAL_SYSTEMKEYBOARDUNIFIER_RUNTIME_ENABLED||!NSThread.isMainThread)return NO;
 LKURegistration *r=&local_systemkeyboardunifier_registration;
 Class c=objc_getClass("UIKeyboardLayoutStar");
 static LKUProbeBudget drawing,touching;
 if(LKUProbeBegin(&drawing,true)){
 BOOL layout=c&&[c isSubclassOfClass:UIView.class]&&objc_getClass("UIKeyboardImpl")&&
   local_systemkeyboardunifier_methodMatches(c,@selector(layoutSubviews),NO,"v",@[])&&
   local_systemkeyboardunifier_methodMatches(c,@selector(willMoveToWindow:),NO,"v",@[@"@"]);
 if(LKUReserve(r,LKUBaseLayout,layout)){
  local_systemkeyboardunifier_observeLayout();
 MSHookMessageEx(c,@selector(layoutSubviews),(IMP)local_systemkeyboardunifier_layoutSubviews,(IMP *)&local_systemkeyboardunifier_oldLayout);
 MSHookMessageEx(c,@selector(willMoveToWindow:),(IMP)local_systemkeyboardunifier_willMoveWindow,(IMP *)&local_systemkeyboardunifier_oldMoveWindow);
  LKUConfirm(r,LKUBaseLayout,local_systemkeyboardunifier_oldLayout&&local_systemkeyboardunifier_oldMoveWindow);
 }
 LKUReport((r->ready&LKUBaseLayout)?LKULayoutReady:LKULayoutMissing);
 Class factory=objc_getClass("UIKBRenderFactory"),renderer=objc_getClass("UIKBRenderer");
 BOOL traits=local_systemkeyboardunifier_methodMatches(factory,sel_registerName("traitsForKey:onKeyplane:"),NO,"@",@[@"@",@"@"]);
 BOOL render=local_systemkeyboardunifier_methodMatches(renderer,sel_registerName("renderKeyContents:withTraits:"),NO,"v",@[@"@",@"@"]);
 if(LKUReserve(r,LKUTraits,traits)){
 MSHookMessageEx(factory,sel_registerName("traitsForKey:onKeyplane:"),(IMP)local_systemkeyboardunifier_oldTraits,(IMP *)&local_systemkeyboardunifier_traitsIMP);
  LKUConfirm(r,LKUTraits,local_systemkeyboardunifier_traitsIMP!=NULL);
 }
 if(!(r->ready&LKUTraits))LKUReport(LKUFactoryMissing);
 if(LKUReserve(r,LKURenderer,render&&(r->ready&LKUTraits)&&(r->ready&LKUBaseLayout))){
 MSHookMessageEx(renderer,sel_registerName("renderKeyContents:withTraits:"),(IMP)local_systemkeyboardunifier_render,(IMP *)&local_systemkeyboardunifier_renderIMP);
  LKUConfirm(r,LKURenderer,local_systemkeyboardunifier_renderIMP!=NULL);
 }
 BOOL draw=LKURoutePlan(r->ready).draw;
 LKUReport(draw?LKURenderReady:LKURenderMissing);
 if(LKUProbeFinish(&drawing,!draw))LKUReport(LKURetryLimit);
 }
 if(LKUProbeBegin(&touching,true)){
 SEL down4=sel_registerName("touchDownWithKey:withTouchInfo:atPoint:executionContext:");
 SEL down3=sel_registerName("touchDownWithKey:atPoint:executionContext:");
 BOOL four=local_systemkeyboardunifier_methodMatches(c,down4,NO,"v",@[@"@",@"@",@(@encode(CGPoint)),@"@"]);
 BOOL three=local_systemkeyboardunifier_methodMatches(c,down3,NO,"v",@[@"@",@(@encode(CGPoint)),@"@"]);
 BOOL touch=c&&[c isSubclassOfClass:UIView.class]&&(four||three)&&local_systemkeyboardunifier_methodMatches(c,sel_registerName("touchDragged:"),NO,"v",@[@"@"])&&
   local_systemkeyboardunifier_methodMatches(c,sel_registerName("touchUp:executionContext:"),NO,"v",@[@"@",@"@"])&&
   local_systemkeyboardunifier_methodMatches(c,sel_registerName("setActiveKey:"),NO,"v",@[@"@"]);
 for(NSString *name in @[@"touchesBegan:withEvent:",@"touchesCancelled:withEvent:",@"touchesEnded:withEvent:"])
   if(!local_systemkeyboardunifier_methodMatches(c,NSSelectorFromString(name),NO,"v",@[@"@",@"@"]))touch=NO;
 if(LKUReserve(r,LKUTouches,touch)){
  local_systemkeyboardunifier_observeLayout();
 MSHookMessageEx(c,sel_registerName("touchesBegan:withEvent:"),(IMP)local_systemkeyboardunifier_touchesBegan,(IMP *)&local_systemkeyboardunifier_oldBegan);
 MSHookMessageEx(c,sel_registerName("touchesCancelled:withEvent:"),(IMP)local_systemkeyboardunifier_touchesCancelled,(IMP *)&local_systemkeyboardunifier_oldCancelled);
 MSHookMessageEx(c,sel_registerName("touchesEnded:withEvent:"),(IMP)local_systemkeyboardunifier_touchesEnded,(IMP *)&local_systemkeyboardunifier_oldEnded);
 MSHookMessageEx(c,sel_registerName("setActiveKey:"),(IMP)local_systemkeyboardunifier_setActive,(IMP *)&local_systemkeyboardunifier_oldSetActive);
 if(four)MSHookMessageEx(c,down4,(IMP)local_systemkeyboardunifier_down4,(IMP *)&local_systemkeyboardunifier_oldDown4);
 if(three)MSHookMessageEx(c,down3,(IMP)local_systemkeyboardunifier_down3,(IMP *)&local_systemkeyboardunifier_oldDown3);
 MSHookMessageEx(c,sel_registerName("touchDragged:"),(IMP)local_systemkeyboardunifier_drag,(IMP *)&local_systemkeyboardunifier_oldDrag);
 MSHookMessageEx(c,sel_registerName("touchUp:executionContext:"),(IMP)local_systemkeyboardunifier_up,(IMP *)&local_systemkeyboardunifier_oldUp);
  LKUConfirm(r,LKUTouches,local_systemkeyboardunifier_oldBegan&&local_systemkeyboardunifier_oldCancelled&&local_systemkeyboardunifier_oldEnded&&local_systemkeyboardunifier_oldSetActive&&
   (!four||local_systemkeyboardunifier_oldDown4)&&(!three||local_systemkeyboardunifier_oldDown3)&&local_systemkeyboardunifier_oldDrag&&local_systemkeyboardunifier_oldUp);
 }
 BOOL active=(r->ready&LKUTouches)!=0;
 LKUReport(active?LKUTouchReady:LKUTouchMissing);
 SEL makeEvent=sel_registerName("createKeyEventForStringAction:forKey:inputFlags:");
 BOOL wide=local_systemkeyboardunifier_methodMatches(c,makeEvent,NO,"@",@[@"@",@"@",@"Q"]);
 BOOL narrow=local_systemkeyboardunifier_methodMatches(c,makeEvent,NO,"@",@[@"@",@"@",@"I"]);
 if(LKUReserve(r,LKUEvents,active&&(wide||narrow))){
  if(wide){
   MSHookMessageEx(c,makeEvent,(IMP)local_systemkeyboardunifier_factoryQ,(IMP *)&local_systemkeyboardunifier_oldFactoryQ);
  }else if(narrow){
   MSHookMessageEx(c,makeEvent,(IMP)local_systemkeyboardunifier_factoryI,(IMP *)&local_systemkeyboardunifier_oldFactoryI);
  }
  LKUConfirm(r,LKUEvents,local_systemkeyboardunifier_factoryAvailable());
 }
 BOOL hold=local_systemkeyboardunifier_methodMatches(c,sel_registerName("longPressAction"),NO,"v",@[]);
 if(LKUReserve(r,LKUHoldAction,active&&hold)){
 MSHookMessageEx(c,sel_registerName("longPressAction"),(IMP)local_systemkeyboardunifier_hold,(IMP *)&local_systemkeyboardunifier_oldHold);
  LKUConfirm(r,LKUHoldAction,local_systemkeyboardunifier_oldHold!=NULL);
 }
 local_systemkeyboardunifier_routes=LKURoutePlan(r->ready);
 LKUReport(local_systemkeyboardunifier_routes.swipe?LKUEventReady:LKUEventMissing);
 LKUReport(local_systemkeyboardunifier_routes.hold?LKUHoldReady:LKUHoldMissing);
 LKUReport(local_systemkeyboardunifier_routes.gestures?LKUGestureReady:LKUGestureOff);
 LKUReport(local_systemkeyboardunifier_routes.feedback?LKUHapticReady:LKUHapticOff);
 if(LKUProbeFinish(&touching,!local_systemkeyboardunifier_routes.swipe||!local_systemkeyboardunifier_routes.hold))LKUReport(LKURetryLimit);
 }
 local_systemkeyboardunifier_routes=LKURoutePlan(r->ready);
 return drawing.complete&&touching.complete;
}
