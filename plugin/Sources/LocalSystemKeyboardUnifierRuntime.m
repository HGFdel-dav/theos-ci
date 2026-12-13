#import "LocalSystemKeyboardUnifierRuntime.h"
#import "LocalSystemKeyboardUnifierAppearance.h"
#import "LocalSystemKeyboardUnifierABI.h"
#import "LocalSystemKeyboardUnifierConfig.h"
#import "LocalSystemKeyboardUnifierConstants.h"
#import <objc/message.h>
#import <substrate.h>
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
static BOOL local_systemkeyboardunifier_epochsExhausted;
static int local_systemkeyboardunifier_keyIndex(id key);
@interface LocalSystemKeyboardUnifierPlane : NSObject {
@public CGRect frames[26]; uint32_t mask; uint64_t epoch,sessionEpoch;
}
@property(nonatomic,strong) NSMutableDictionary *keys;
@end
@implementation LocalSystemKeyboardUnifierPlane
@end
static LocalSystemKeyboardUnifierPlane *local_systemkeyboardunifier_plane(id root) {
 if(!root)return nil;
 LocalSystemKeyboardUnifierPlane *p=objc_getAssociatedObject(root,&local_systemkeyboardunifier_planeKey);
 if(!p){p=[LocalSystemKeyboardUnifierPlane new];p.keys=[NSMutableDictionary dictionary];p->epoch=1;objc_setAssociatedObject(root,&local_systemkeyboardunifier_planeKey,p,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
 return p;
}
static void local_systemkeyboardunifier_recordFrame(id root,id key,CGRect frame) {
 int k=local_systemkeyboardunifier_keyIndex(key);if(!root||k<0)return;
 LocalSystemKeyboardUnifierPlane *p=local_systemkeyboardunifier_plane(root);
 if(p->sessionEpoch!=local_systemkeyboardunifier_sessionEpoch){p->mask=0;p->sessionEpoch=local_systemkeyboardunifier_sessionEpoch;}
 if(p->epoch==UINT64_MAX)return;
 if(!(p->mask&(1u<<k))||p.keys[@(k)]!=key||!CGRectEqualToRect(p->frames[k],frame))p->epoch++;
 p->frames[k]=frame;p.keys[@(k)]=key;p->mask|=1u<<k;
}

@interface LocalSystemKeyboardUnifierTouchSession : NSObject {
@public LKUTracker tracker; LKUSettings options;
}
@property(nonatomic,weak) UIView *layout;
@property(nonatomic,weak) id field;
@property(nonatomic,strong) id keyboard;
@property(nonatomic,strong) id key;
@property(nonatomic,strong) id plane;
@property(nonatomic,strong) NSDictionary *configuration;
@property(nonatomic,weak) UITouch *touch;
@property(nonatomic) uint64_t planeEpoch;
@property(nonatomic) BOOL suppressing;
@property(nonatomic) BOOL invalid;
@end
@implementation LocalSystemKeyboardUnifierTouchSession
@end
static NSHashTable *local_systemkeyboardunifier_sessions;
static BOOL local_systemkeyboardunifier_isQwerty(id root) {
 LocalSystemKeyboardUnifierPlane *p=local_systemkeyboardunifier_plane(root);
 if(!p||p->epoch==UINT64_MAX||p->sessionEpoch!=local_systemkeyboardunifier_sessionEpoch||p->mask!=((1u<<26)-1))return NO;
 /* Tree order is not layout order. Require exactly these 26 distinct keys,
    then validate rows using geometry observed on the real render path. */
 NSMutableArray *stack=[NSMutableArray arrayWithObject:@[root,@0]];NSUInteger visits=0;uint32_t mask=0;
 NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
 while(stack.count && ++visits<=384) {
  NSArray *entry=stack.lastObject;[stack removeLastObject];id node=entry[0];NSUInteger depth=[entry[1] unsignedIntegerValue];
  if([seen containsObject:node])continue;[seen addObject:node];
  int k=local_systemkeyboardunifier_keyIndex(node);
  if(k>=0){if((mask&(1u<<k))||p.keys[@(k)]!=node)return NO;mask|=1u<<k;continue;}
  if(depth>=6)return NO;
  id children=local_systemkeyboardunifier_get(node,@"subtrees");
  if(!children)continue;
  if(![children isKindOfClass:NSArray.class]||[children count]>64)return NO;
  for(id child in children)[stack addObject:@[child,@(depth+1)]];
 }
 if(stack.count||mask!=((1u<<26)-1))return NO;
 const char *rows[]={"qwertyuiop","asdfghjkl","zxcvbnm"};double previousBottom=-INFINITY;
 for(int row=0;row<3;row++) {
  double left=-INFINITY,top=0,height=0,bottom=0;
  for(const char *c=rows[row];*c;c++) {
   CGRect r=p->frames[*c-'a'];
   if(!isfinite(r.origin.x)||!isfinite(r.origin.y)||!isfinite(r.size.width)||!isfinite(r.size.height)||r.size.width<16||r.size.height<20)return NO;
   if(c==rows[row]){top=r.origin.y;height=r.size.height;if(top<previousBottom-1)return NO;}
   if(fabs(r.origin.y-top)>height*0.2||fabs(r.size.height-height)>height*0.2||r.origin.x<left-1)return NO;
   left=r.origin.x+r.size.width;bottom=MAX(bottom,r.origin.y+r.size.height);
  }
  previousBottom=bottom;
 }
 return YES;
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
 return [name isEqual:@"en_US"]||[name isEqual:@"en-US"]||[name isEqual:@"zh_Hans-Pinyin"];
}
static BOOL local_systemkeyboardunifier_current(LocalSystemKeyboardUnifierTouchSession *s);
static void local_systemkeyboardunifier_advanceSession(void);
static BOOL local_systemkeyboardunifier_trackResponder(id field);
static LKUContext local_systemkeyboardunifier_context(LocalSystemKeyboardUnifierTouchSession *s) {
 id field=local_systemkeyboardunifier_get(s.keyboard,@"delegateAsResponder");
 if(field!=local_systemkeyboardunifier_observedField){local_systemkeyboardunifier_observedField=field;local_systemkeyboardunifier_advanceSession();}
 id plane=local_systemkeyboardunifier_get(s.layout,@"keyplane");
 LocalSystemKeyboardUnifierPlane *geometry=local_systemkeyboardunifier_plane(plane);
 NSDictionary *now=[[LocalSystemKeyboardUnifierConfig local_systemkeyboardunifier_shared] local_systemkeyboardunifier_snapshot];
 BOOL good=!s.invalid && !local_systemkeyboardunifier_epochsExhausted && s.layout.window && now==s.configuration && field==s.field && plane==s.plane && geometry && geometry->epoch==s.planeEpoch && local_systemkeyboardunifier_isQwerty(plane) && local_systemkeyboardunifier_allowedInput(s.keyboard,field);
 return (LKUContext){(uint64_t)(uintptr_t)(__bridge void *)field,(uint64_t)(uintptr_t)(__bridge void *)plane,local_systemkeyboardunifier_epoch,local_systemkeyboardunifier_sessionEpoch,good,good,!good,good};
}
static BOOL local_systemkeyboardunifier_current(LocalSystemKeyboardUnifierTouchSession *s) {
 if(!NSThread.isMainThread||s.invalid)return NO;
 LKUContext c=local_systemkeyboardunifier_context(s),saved=s->tracker.context;
 BOOL good=c.focus&&c.field==saved.field&&c.layout==saved.layout&&c.settings_epoch==saved.settings_epoch&&c.session_epoch==saved.session_epoch;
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
 if(!s)return;s.invalid=YES;
 local_systemkeyboardunifier_step(&s->tracker,&s->options,s->tracker.context,LKU_CANCEL_EVENT,s->tracker.gesture_id,s->tracker.key,0,0,0);
 /* No layout mutation here: delayed invalidation can run after a new down. */
}
static void local_systemkeyboardunifier_advanceSession(void) {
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
   if(NSThread.isMainThread)local_systemkeyboardunifier_advanceSession();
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
static void local_systemkeyboardunifier_begin(UIView *layout,id key,CGPoint point) {
 UITouch *touch=objc_getAssociatedObject(layout,&local_systemkeyboardunifier_beganTouchKey);
 if(!NSThread.isMainThread||!layout.window||!touch||touch.phase!=UITouchPhaseBegan||touch.window!=layout.window||!isfinite(point.x)||!isfinite(point.y))return;
 NSDictionary *p=[[LocalSystemKeyboardUnifierConfig local_systemkeyboardunifier_shared] local_systemkeyboardunifier_snapshot];
 LKUSettings options=local_systemkeyboardunifier_options(p);
 if(!options.enabled||(!options.symbols_enabled&&!options.optional_enabled&&!options.dismiss_down))return;
 int index=local_systemkeyboardunifier_keyIndex(key);id keyboard=local_systemkeyboardunifier_keyboard();
 id field=local_systemkeyboardunifier_get(keyboard,@"delegateAsResponder"),plane=local_systemkeyboardunifier_get(layout,@"keyplane");
 if(field!=local_systemkeyboardunifier_observedField){local_systemkeyboardunifier_observedField=field;local_systemkeyboardunifier_advanceSession();}
 if(index<0||!local_systemkeyboardunifier_trackResponder(field)||!local_systemkeyboardunifier_allowedInput(keyboard,field)||!local_systemkeyboardunifier_isQwerty(plane)||local_systemkeyboardunifier_serial==UINT64_MAX||local_systemkeyboardunifier_epochsExhausted)return;
 LocalSystemKeyboardUnifierTouchSession *s=[LocalSystemKeyboardUnifierTouchSession new];
 s.layout=layout;s.key=key;s.keyboard=keyboard;s.field=field;s.plane=plane;s.configuration=p;s->options=options;s.touch=touch;s.planeEpoch=local_systemkeyboardunifier_plane(plane)->epoch;
 local_systemkeyboardunifier_initTracker(&s->tracker);
 CGPoint start=[touch locationInView:layout];
 LKUResult r=local_systemkeyboardunifier_step(&s->tracker,&s->options,local_systemkeyboardunifier_context(s),LKU_DOWN_EVENT,++local_systemkeyboardunifier_serial,index,start.x,start.y,CACurrentMediaTime()*1000);
 if(r.decision!=LKU_TRACK)return;
 objc_setAssociatedObject(layout,&local_systemkeyboardunifier_sessionKey,s,OBJC_ASSOCIATION_RETAIN_NONATOMIC);[local_systemkeyboardunifier_sessions addObject:s];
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
 if(NSThread.isMainThread){local_systemkeyboardunifier_retire(self);local_systemkeyboardunifier_advanceSession();}
 local_systemkeyboardunifier_oldMoveWindow(self,cmd,window);
}
static void local_systemkeyboardunifier_setActive(id self,SEL cmd,id key) {
 LocalSystemKeyboardUnifierTouchSession *s=objc_getAssociatedObject(self,&local_systemkeyboardunifier_sessionKey);
 if(NSThread.isMainThread&&s&&!s.suppressing&&key!=s.key){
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
static BOOL local_systemkeyboardunifier_canClaim(LocalSystemKeyboardUnifierTouchSession *s,LKUResult r) {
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
 LKUResult r=local_systemkeyboardunifier_step(&s->tracker,&s->options,local_systemkeyboardunifier_context(s),LKU_MOVE_EVENT,s->tracker.gesture_id,s->tracker.key,p.x,p.y,CACurrentMediaTime()*1000);
 if(r.decision==LKU_PREVIEW&&local_systemkeyboardunifier_canClaim(s,r)&&local_systemkeyboardunifier_claim(&s->tracker,local_systemkeyboardunifier_context(s),r.gesture_id))return;
 if(r.decision==LKU_ABORT)local_systemkeyboardunifier_invalidate(s);
 if(s->tracker.owner==2)return; /* A claimed retreat is cancel, not native replay. */
 /* Any forwarded drag may start native glide. It can never be reclaimed. */
 local_systemkeyboardunifier_giveToNative(&s->tracker);
 local_systemkeyboardunifier_oldDrag(self,cmd,object);
}
static void (*local_systemkeyboardunifier_oldUp)(id,SEL,id,id);
static void local_systemkeyboardunifier_up(id self,SEL cmd,id object,id execution) {
 LocalSystemKeyboardUnifierTouchSession *s=objc_getAssociatedObject(self,&local_systemkeyboardunifier_sessionKey);
 if(!s||!NSThread.isMainThread||![object isKindOfClass:UITouch.class]||s.touch!=object){local_systemkeyboardunifier_oldUp(self,cmd,object,execution);return;}
 UITouch *touch=object;
 if(touch.phase==UITouchPhaseCancelled||touch.window!=s.layout.window||!local_systemkeyboardunifier_current(s))local_systemkeyboardunifier_invalidate(s);
 if(!s.invalid){
  if(s->tracker.owner!=2&&local_systemkeyboardunifier_get(self,@"activeKey")!=s.key)local_systemkeyboardunifier_giveToNative(&s->tracker);
  CGPoint p=[touch locationInView:s.layout];
  LKUResult r=local_systemkeyboardunifier_step(&s->tracker,&s->options,local_systemkeyboardunifier_context(s),LKU_UP_EVENT,s->tracker.gesture_id,s->tracker.key,p.x,p.y,CACurrentMediaTime()*1000);
  if(r.decision==LKU_PROPOSE&&local_systemkeyboardunifier_canClaim(s,r)&&local_systemkeyboardunifier_claim(&s->tracker,local_systemkeyboardunifier_context(s),r.gesture_id)){
   LKUAction action=local_systemkeyboardunifier_commit(&s->tracker,local_systemkeyboardunifier_context(s),r.gesture_id);
   local_systemkeyboardunifier_suppress(s);
   BOOL (^current)(void)=^BOOL{return local_systemkeyboardunifier_current(s);};
   if(action==LKU_NATIVE||!local_systemkeyboardunifier_sendAction(action,s.keyboard,s.field,s.layout,s.key,execution,local_systemkeyboardunifier_text(s,r),current))local_systemkeyboardunifier_invalidate(s);
  }else if(s->tracker.owner==2||r.decision==LKU_ABORT)local_systemkeyboardunifier_invalidate(s);
  else local_systemkeyboardunifier_giveToNative(&s->tracker);
 }
 local_systemkeyboardunifier_suppress(s);
 if(objc_getAssociatedObject(self,&local_systemkeyboardunifier_sessionKey)==s)objc_setAssociatedObject(self,&local_systemkeyboardunifier_sessionKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 /* Existing native completion is retained; setActiveKey:nil is NOT proof of
    consuming touchInfo/retest. Runtime/release gates remain hard-blocked. */
 local_systemkeyboardunifier_oldUp(self,cmd,object,execution);
}
static void (*local_systemkeyboardunifier_oldHold)(id,SEL);
static void local_systemkeyboardunifier_hold(id self,SEL cmd) {
 LocalSystemKeyboardUnifierTouchSession *s=objc_getAssociatedObject(self,&local_systemkeyboardunifier_sessionKey);
 if(!s||!NSThread.isMainThread){local_systemkeyboardunifier_oldHold(self,cmd);return;}
 if(!local_systemkeyboardunifier_current(s))local_systemkeyboardunifier_invalidate(s);
 if(!s.invalid){
  LKUResult r=local_systemkeyboardunifier_step(&s->tracker,&s->options,local_systemkeyboardunifier_context(s),LKU_MOVE_EVENT,s->tracker.gesture_id,s->tracker.key,s->tracker.x,s->tracker.y,CACurrentMediaTime()*1000);
  if(r.decision==LKU_PREVIEW&&r.direction==LKU_HOLD&&local_systemkeyboardunifier_canClaim(s,r)&&local_systemkeyboardunifier_claim(&s->tracker,local_systemkeyboardunifier_context(s),r.gesture_id))return;
 }
 if(s->tracker.owner==2){local_systemkeyboardunifier_invalidate(s);return;}
 local_systemkeyboardunifier_giveToNative(&s->tracker); /* Original hold owns this touch permanently. */
 local_systemkeyboardunifier_oldHold(self,cmd);
}
static id local_systemkeyboardunifier_oldTraits(id,SEL,id,id);
static id (*local_systemkeyboardunifier_traitsIMP)(id,SEL,id,id);
static char local_systemkeyboardunifier_traitKey;
static id local_systemkeyboardunifier_oldTraits(id self,SEL cmd,id key,id plane) {
 id traits=local_systemkeyboardunifier_traitsIMP(self,cmd,key,plane);
 if(traits){
  objc_setAssociatedObject(traits,&local_systemkeyboardunifier_traitKey,key,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  objc_setAssociatedObject(traits,&local_systemkeyboardunifier_traitPlaneKey,plane,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 }
 return traits;
}
static void (*local_systemkeyboardunifier_renderIMP)(id,SEL,id,id);
static void local_systemkeyboardunifier_render(id self,SEL cmd,id contents,id traits) {
 local_systemkeyboardunifier_renderIMP(self,cmd,contents,traits);
 if(!NSThread.isMainThread)return;
 NSDictionary *p=[[LocalSystemKeyboardUnifierConfig local_systemkeyboardunifier_shared] local_systemkeyboardunifier_snapshot];
 if(!local_systemkeyboardunifier_pref(p,@"enabled")||!local_systemkeyboardunifier_pref(p,@"symbolSwipeEnabled"))return;
 id keyboard=local_systemkeyboardunifier_keyboard(),field=local_systemkeyboardunifier_get(keyboard,@"delegateAsResponder");
 if(!local_systemkeyboardunifier_allowedInput(keyboard,field))return;
 id key=objc_getAssociatedObject(traits,&local_systemkeyboardunifier_traitKey);
 id plane=objc_getAssociatedObject(traits,&local_systemkeyboardunifier_traitPlaneKey);
 if(field!=local_systemkeyboardunifier_observedField){local_systemkeyboardunifier_observedField=field;local_systemkeyboardunifier_advanceSession();}
 if(!local_systemkeyboardunifier_trackResponder(field))return;
 int index=local_systemkeyboardunifier_keyIndex(key);if(index<0)return;
 id geometry=local_systemkeyboardunifier_get(traits,@"geometry");
 SEL frameSEL=sel_registerName("paddedFrame"),contextSEL=sel_registerName("context");
 if(!local_systemkeyboardunifier_canCall(geometry,frameSEL,@encode(CGRect),@[])||
    !local_systemkeyboardunifier_canCall(self,contextSEL,@encode(CGContextRef),@[]))return;
 CGRect frame=((CGRect(*)(id,SEL))objc_msgSend)(geometry,frameSEL);
 CGContextRef context=((CGContextRef(*)(id,SEL))objc_msgSend)(self,contextSEL);
 if(!context||!isfinite(frame.origin.x)||!isfinite(frame.origin.y)||!isfinite(frame.size.width)||!isfinite(frame.size.height)||frame.size.width<16||frame.size.height<20)return;
 local_systemkeyboardunifier_recordFrame(plane,key,frame);
 if(!local_systemkeyboardunifier_isQwerty(plane))return;
 NSString *symbol=[NSString stringWithUTF8String:local_systemkeyboardunifier_symbol(index)];
 NSDictionary *attributes=@{NSFontAttributeName:[UIFont systemFontOfSize:9],NSForegroundColorAttributeName:[UIColor.grayColor colorWithAlphaComponent:0.8]};
 CGSize size=[symbol sizeWithAttributes:attributes];
 CGRect r=CGRectMake(CGRectGetMidX(frame)-size.width/2,CGRectGetMinY(frame)+1,size.width,size.height);
 UIGraphicsPushContext(context);[symbol drawInRect:r withAttributes:attributes];UIGraphicsPopContext();
}
void local_systemkeyboardunifier_installKeyboardHooks(void) {
 if(!LOCAL_SYSTEMKEYBOARDUNIFIER_RUNTIME_VALIDATED)return;
 /* Product remains locally blocked from packaging until native ABI/behavior review.
    Installation is all-or-nothing for the touch family; absent selector => no hook. */
 Class c=objc_getClass("UIKeyboardLayoutStar");if(!c)return;
 SEL down4=sel_registerName("touchDownWithKey:withTouchInfo:atPoint:executionContext:");
 SEL down3=sel_registerName("touchDownWithKey:atPoint:executionContext:");
 BOOL four=local_systemkeyboardunifier_methodMatches(c,down4,NO,"v",@[@"@",@"@",@(@encode(CGPoint)),@"@"]);
 BOOL three=local_systemkeyboardunifier_methodMatches(c,down3,NO,"v",@[@"@",@(@encode(CGPoint)),@"@"]);
 if((!four&&!three)||!local_systemkeyboardunifier_methodMatches(c,sel_registerName("touchDragged:"),NO,"v",@[@"@"])||
 !local_systemkeyboardunifier_methodMatches(c,sel_registerName("touchUp:executionContext:"),NO,"v",@[@"@",@"@"])||
 !local_systemkeyboardunifier_methodMatches(c,sel_registerName("setActiveKey:"),NO,"v",@[@"@"]))return;
 for(NSString *name in @[@"touchesBegan:withEvent:",@"touchesCancelled:withEvent:",@"touchesEnded:withEvent:"])
  if(!local_systemkeyboardunifier_methodMatches(c,NSSelectorFromString(name),NO,"v",@[@"@",@"@"]))return;
 if(!local_systemkeyboardunifier_methodMatches(c,@selector(willMoveToWindow:),NO,"v",@[@"@"]))return;
 local_systemkeyboardunifier_sessions=[NSHashTable weakObjectsHashTable];
 [[NSNotificationCenter defaultCenter] addObserverForName:LocalSystemKeyboardUnifierPreferencesChanged object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
  if(local_systemkeyboardunifier_epoch<UINT64_MAX)local_systemkeyboardunifier_epoch++;
  for(LocalSystemKeyboardUnifierTouchSession *s in local_systemkeyboardunifier_sessions.allObjects)local_systemkeyboardunifier_invalidate(s);
 }];
 for(NSString *name in @[UIApplicationWillResignActiveNotification,UIKeyboardWillHideNotification])
 [[NSNotificationCenter defaultCenter] addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
  for(LocalSystemKeyboardUnifierTouchSession *s in local_systemkeyboardunifier_sessions.allObjects)local_systemkeyboardunifier_invalidate(s);
 }];
 MSHookMessageEx(c,sel_registerName("touchesBegan:withEvent:"),(IMP)local_systemkeyboardunifier_touchesBegan,(IMP *)&local_systemkeyboardunifier_oldBegan);
 MSHookMessageEx(c,sel_registerName("touchesCancelled:withEvent:"),(IMP)local_systemkeyboardunifier_touchesCancelled,(IMP *)&local_systemkeyboardunifier_oldCancelled);
 MSHookMessageEx(c,sel_registerName("touchesEnded:withEvent:"),(IMP)local_systemkeyboardunifier_touchesEnded,(IMP *)&local_systemkeyboardunifier_oldEnded);
 MSHookMessageEx(c,@selector(willMoveToWindow:),(IMP)local_systemkeyboardunifier_willMoveWindow,(IMP *)&local_systemkeyboardunifier_oldMoveWindow);
 MSHookMessageEx(c,sel_registerName("setActiveKey:"),(IMP)local_systemkeyboardunifier_setActive,(IMP *)&local_systemkeyboardunifier_oldSetActive);
 if(four)MSHookMessageEx(c,down4,(IMP)local_systemkeyboardunifier_down4,(IMP *)&local_systemkeyboardunifier_oldDown4);
 if(three)MSHookMessageEx(c,down3,(IMP)local_systemkeyboardunifier_down3,(IMP *)&local_systemkeyboardunifier_oldDown3);
 MSHookMessageEx(c,sel_registerName("touchDragged:"),(IMP)local_systemkeyboardunifier_drag,(IMP *)&local_systemkeyboardunifier_oldDrag);
 MSHookMessageEx(c,sel_registerName("touchUp:executionContext:"),(IMP)local_systemkeyboardunifier_up,(IMP *)&local_systemkeyboardunifier_oldUp);
 if(local_systemkeyboardunifier_methodMatches(c,sel_registerName("longPressAction"),NO,"v",@[]))
 MSHookMessageEx(c,sel_registerName("longPressAction"),(IMP)local_systemkeyboardunifier_hold,(IMP *)&local_systemkeyboardunifier_oldHold);
 Class factory=objc_getClass("UIKBRenderFactory"),renderer=objc_getClass("UIKBRenderer");
 if(local_systemkeyboardunifier_methodMatches(factory,sel_registerName("traitsForKey:onKeyplane:"),NO,"@",@[@"@",@"@"])&&
    local_systemkeyboardunifier_methodMatches(renderer,sel_registerName("renderKeyContents:withTraits:"),NO,"v",@[@"@",@"@"])) {
  MSHookMessageEx(factory,sel_registerName("traitsForKey:onKeyplane:"),(IMP)local_systemkeyboardunifier_oldTraits,(IMP *)&local_systemkeyboardunifier_traitsIMP);
  MSHookMessageEx(renderer,sel_registerName("renderKeyContents:withTraits:"),(IMP)local_systemkeyboardunifier_render,(IMP *)&local_systemkeyboardunifier_renderIMP);
 }
}
