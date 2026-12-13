#import "LocalSystemKeyboardUnifierRuntime.h"
#import "LocalSystemKeyboardUnifierABI.h"
#import <objc/message.h>

static id local_systemkeyboardunifier_textQueue(id keyboard,UIView *layout,id key,NSString *text) {
 if(!key||![text isKindOfClass:NSString.class]||!text.length||text.length>256)return nil;
 SEL create=sel_registerName("createKeyEventForStringAction:forKey:inputFlags:");
 if((!local_systemkeyboardunifier_canCall(layout,create,"@",@[@"@",@"@",@"Q"])&&
     !local_systemkeyboardunifier_canCall(layout,create,"@",@[@"@",@"@",@"I"]))||
    !local_systemkeyboardunifier_canCall(keyboard,sel_registerName("handleKeyEvent:executionContext:"),"v",@[@"@",@"@"])||
    !local_systemkeyboardunifier_canCall(keyboard,sel_registerName("taskQueue"),"@",@[]))return nil;
 id queue=((id(*)(id,SEL))objc_msgSend)(keyboard,sel_registerName("taskQueue"));
 return local_systemkeyboardunifier_canCall(queue,sel_registerName("addTask:"),"v",@[@"@?"])?queue:nil;
}
static BOOL local_systemkeyboardunifier_textAction(id keyboard,UIView *layout,id key,id execution,NSString *text,BOOL (^current)(void)) {
 (void)execution; /* Never retain/reuse the touch-up execution context. */
 id queue=local_systemkeyboardunifier_textQueue(keyboard,layout,key,text);
 if(!queue||!current||!current())return NO;
 NSString *stableText=[text copy];
 SEL create=sel_registerName("createKeyEventForStringAction:forKey:inputFlags:");
 SEL handle=sel_registerName("handleKeyEvent:executionContext:");
 BOOL flags64=local_systemkeyboardunifier_canCall(layout,create,"@",@[@"@",@"@",@"Q"]);
 __weak UIView *weakLayout=layout;
 NSObject *gate=[NSObject new];__block BOOL executed=NO;
 void (^task)(id)=^(id queueContext){
  /* Even a stale/off-main first invocation retires this task permanently. */
  @synchronized(gate){if(executed)return;executed=YES;}
  if(!NSThread.isMainThread)return;
  UIView *view=weakLayout;if(!view||!queueContext||!current())return;
  id event=flags64?((id(*)(id,SEL,id,id,unsigned long long))objc_msgSend)(view,create,stableText,key,0):
                  ((id(*)(id,SEL,id,id,unsigned int))objc_msgSend)(view,create,stableText,key,0);
  if(event&&current())((void(*)(id,SEL,id,id))objc_msgSend)(keyboard,handle,event,queueContext);
 };
 ((void(*)(id,SEL,id))objc_msgSend)(queue,sel_registerName("addTask:"),[task copy]);
 return YES; /* Accepted, not proof of native queue completion or actual insertion. */
}
static BOOL local_systemkeyboardunifier_edit(id field,NSString *name,UIView *sender,BOOL (^current)(void),BOOL execute) {
 SEL action=NSSelectorFromString(name);
 if(!local_systemkeyboardunifier_canCall(field,action,"v",@[@"@"])||
 !local_systemkeyboardunifier_canCall(field,@selector(canPerformAction:withSender:),"B",@[@":",@"@"]))return NO;
 if(!((BOOL(*)(id,SEL,SEL,id))objc_msgSend)(field,@selector(canPerformAction:withSender:),action,sender)||!current())return NO;
 if(execute)((void(*)(id,SEL,id))objc_msgSend)(field,action,sender);return YES;
}
static UIViewController *local_systemkeyboardunifier_controller(UIView *layout) {
 UIResponder *r=layout;for(NSUInteger i=0;r&&i<24;i++,r=r.nextResponder)if([r isKindOfClass:UIViewController.class])return (id)r;
 return nil;
}
static BOOL local_systemkeyboardunifier_textSelection(LKUAction action,id object,BOOL (^current)(void),BOOL execute) {
 if(![object conformsToProtocol:@protocol(UITextInput)])return NO;
 id<UITextInput> input=object;
 UITextRange *range=input.selectedTextRange;
 if(!range||input.markedTextRange)return NO;
 UITextPosition *position=nil;
 switch(action) {
  case LKU_CURSOR_START:position=input.beginningOfDocument;break;
  case LKU_CURSOR_END:position=input.endOfDocument;break;
  case LKU_CURSOR_LEFT:position=[input positionFromPosition:range.start offset:-1];break;
  case LKU_CURSOR_RIGHT:position=[input positionFromPosition:range.end offset:1];break;
  case LKU_PREVIOUS_WORD:position=[input.tokenizer positionFromPosition:range.start toBoundary:UITextGranularityWord inDirection:UITextStorageDirectionBackward];break;
  case LKU_NEXT_WORD:position=[input.tokenizer positionFromPosition:range.end toBoundary:UITextGranularityWord inDirection:UITextStorageDirectionForward];break;
  case LKU_DELETE_FORWARD:case LKU_DELETE_WORD:{
   UITextRange *deletion=range;
   if(range.empty){
    UITextPosition *end=action==LKU_DELETE_WORD?[input.tokenizer positionFromPosition:range.start toBoundary:UITextGranularityWord inDirection:UITextStorageDirectionBackward]:[input positionFromPosition:range.end offset:1];
    if(!end)return NO;
    deletion=action==LKU_DELETE_WORD?[input textRangeFromPosition:end toPosition:range.end]:[input textRangeFromPosition:range.start toPosition:end];
   }
   if(!deletion||deletion.empty||!current())return NO;if(execute)[input replaceRange:deletion withText:@""];return YES;
  }
  default:return NO;
 }
 if(!position||!current())return NO;
 UITextRange *cursor=[input textRangeFromPosition:position toPosition:position];if(!cursor)return NO;
 if(!current())return NO;if(execute)input.selectedTextRange=cursor;return YES;
}
BOOL local_systemkeyboardunifier_canPerformAction(LKUAction action,id keyboard,id field,UIView *layout,id key,NSString *text,BOOL (^current)(void)) {
 if(!NSThread.isMainThread||!field||!layout.window||!current||!current()||!local_systemkeyboardunifier_builtinAction(action))return NO;
 if([field conformsToProtocol:@protocol(UITextInput)]&&[(id<UITextInput>)field markedTextRange])return NO;
 switch(action) {
  case LKU_SYMBOL:return NO; /* Only native release can substitute a symbol. */
  case LKU_TEXT:return local_systemkeyboardunifier_textQueue(keyboard,layout,key,text)!=nil&&current();
  case LKU_NEWLINE:case LKU_DATE:return local_systemkeyboardunifier_textQueue(keyboard,layout,key,@"x")!=nil&&current();
  case LKU_SELECT_WORD:return local_systemkeyboardunifier_edit(field,@"select:",layout,current,NO);
  case LKU_SELECT_ALL:return local_systemkeyboardunifier_edit(field,@"selectAll:",layout,current,NO);
  case LKU_CUT:return local_systemkeyboardunifier_edit(field,@"cut:",layout,current,NO);
  case LKU_COPY:return local_systemkeyboardunifier_edit(field,@"copy:",layout,current,NO);
  case LKU_PASTE:return local_systemkeyboardunifier_edit(field,@"paste:",layout,current,NO);
  case LKU_UNDO:case LKU_REDO:{
   if(!local_systemkeyboardunifier_canCall(field,@selector(undoManager),"@",@[]))return NO;
   NSUndoManager *u=((id(*)(id,SEL))objc_msgSend)(field,@selector(undoManager));
   return [u isKindOfClass:NSUndoManager.class]&&(action==LKU_UNDO?u.canUndo:u.canRedo)&&current();
  }
  case LKU_CURSOR_START:case LKU_CURSOR_END:case LKU_CURSOR_LEFT:case LKU_CURSOR_RIGHT:
  case LKU_PREVIOUS_WORD:case LKU_NEXT_WORD:case LKU_DELETE_FORWARD:case LKU_DELETE_WORD:
   return local_systemkeyboardunifier_textSelection(action,field,current,NO);
  case LKU_DISMISS_KEYBOARD:
   return local_systemkeyboardunifier_canCall(field,@selector(canResignFirstResponder),"B",@[])&&
    local_systemkeyboardunifier_canCall(field,@selector(resignFirstResponder),"B",@[])&&
    ((BOOL(*)(id,SEL))objc_msgSend)(field,@selector(canResignFirstResponder))&&current();
  case LKU_DISMISS_AUTOCORRECT:
   /* A selector alone does not prove that there is a prompt to dismiss. */
   return NO;
  case LKU_MENU:{UIViewController *vc=local_systemkeyboardunifier_controller(layout);return vc&&!vc.presentedViewController&&current();}
  default:return NO;
 }
}
BOOL local_systemkeyboardunifier_sendAction(LKUAction action,id keyboard,id field,UIView *layout,id key,id execution,NSString *text,BOOL (^current)(void)) {
 if(!local_systemkeyboardunifier_canPerformAction(action,keyboard,field,layout,key,text,current))return NO;
 switch(action) {
  case LKU_SYMBOL:return NO; /* Only native release can substitute a symbol. */
  case LKU_TEXT:return local_systemkeyboardunifier_textAction(keyboard,layout,key,execution,text,current);
  case LKU_NEWLINE:return local_systemkeyboardunifier_textAction(keyboard,layout,key,execution,@"\n",current);
  case LKU_DATE:{NSDateFormatter *f=[NSDateFormatter new];f.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];f.dateFormat=@"yyyy-MM-dd";return local_systemkeyboardunifier_textAction(keyboard,layout,key,execution,[f stringFromDate:NSDate.date],current);}
  case LKU_SELECT_WORD:return local_systemkeyboardunifier_edit(field,@"select:",layout,current,YES);
  case LKU_SELECT_ALL:return local_systemkeyboardunifier_edit(field,@"selectAll:",layout,current,YES);
  case LKU_CUT:return local_systemkeyboardunifier_edit(field,@"cut:",layout,current,YES);
  case LKU_COPY:return local_systemkeyboardunifier_edit(field,@"copy:",layout,current,YES);
  case LKU_PASTE:return local_systemkeyboardunifier_edit(field,@"paste:",layout,current,YES);
  case LKU_DISMISS_KEYBOARD:
   if(local_systemkeyboardunifier_canCall(field,@selector(resignFirstResponder),"B",@[]))return ((BOOL(*)(id,SEL))objc_msgSend)(field,@selector(resignFirstResponder));
   return NO;
  case LKU_UNDO:case LKU_REDO:{
   if(!local_systemkeyboardunifier_canCall(field,@selector(undoManager),"@",@[]))return NO;
   NSUndoManager *u=((id(*)(id,SEL))objc_msgSend)(field,@selector(undoManager));
   if(![u isKindOfClass:NSUndoManager.class]||!current())return NO;
   if(action==LKU_UNDO&&u.canUndo){[u undo];return YES;}if(action==LKU_REDO&&u.canRedo){[u redo];return YES;}return NO;
  }
  case LKU_CURSOR_START:case LKU_CURSOR_END:case LKU_CURSOR_LEFT:case LKU_CURSOR_RIGHT:
  case LKU_PREVIOUS_WORD:case LKU_NEXT_WORD:case LKU_DELETE_FORWARD:case LKU_DELETE_WORD:
   return local_systemkeyboardunifier_textSelection(action,field,current,YES);
  case LKU_DISMISS_AUTOCORRECT:{
   SEL sel=sel_registerName("fadeAutocorrectPrompt");
   if(!local_systemkeyboardunifier_canCall(keyboard,sel,"v",@[]))return NO;
   ((void(*)(id,SEL))objc_msgSend)(keyboard,sel);return YES;
  }
  case LKU_MENU:{
   UIViewController *vc=local_systemkeyboardunifier_controller(layout);if(!vc||vc.presentedViewController)return NO;
   UIAlertController *menu=[UIAlertController alertControllerWithTitle:@"键盘操作" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
   NSArray *names=@[@"全选",@"复制",@"粘贴",@"撤销",@"收起键盘"];
   NSArray *actions=@[@(LKU_SELECT_ALL),@(LKU_COPY),@(LKU_PASTE),@(LKU_UNDO),@(LKU_DISMISS_KEYBOARD)];
   for(NSUInteger i=0;i<names.count;i++)[menu addAction:[UIAlertAction actionWithTitle:names[i] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
    if(current())local_systemkeyboardunifier_sendAction([actions[i] intValue],keyboard,field,layout,key,nil,nil,current);
   }]];
   [menu addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
   menu.popoverPresentationController.sourceView=layout;menu.popoverPresentationController.sourceRect=layout.bounds;
   [vc presentViewController:menu animated:YES completion:nil];return YES;
  }
  default:return NO; /* Not implemented actions must not consume native input. */
 }
}
