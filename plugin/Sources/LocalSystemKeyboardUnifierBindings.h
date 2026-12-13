#pragma once
#import "LocalSystemKeyboardUnifierSchema.h"
#import "LocalSystemKeyboardUnifierGesture.h"

/* Decimal text fields return strings. Coerce only explicit numeric keys,
   then use the same schema as the writer; never turn a string into a switch. */
static inline id local_systemkeyboardunifier_panelValue(NSString *key,id value) {
    NSSet *keys=[NSSet setWithArray:@[@"nativeKeycapDelta",@"systemKeyCornerRadius",@"outerCornerRadius",
        @"lowerKeyboardBottomHeight",@"symbolFontSize",@"symbolOpacity",@"swipeThreshold",@"holdDelayMS",
        @"cloudDelayMS",@"cloudPosition"]];
    if([value isKindOfClass:NSString.class]&&[keys containsObject:key]) {
        NSString *text=[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if(!text.length||text.length>32)return nil;
        NSCharacterSet *chars=[NSCharacterSet characterSetWithCharactersInString:@"0123456789.+-"];
        if([text rangeOfCharacterFromSet:chars.invertedSet].location!=NSNotFound)return nil;
        NSScanner *scanner=[NSScanner scannerWithString:text];
        scanner.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        scanner.charactersToBeSkipped=nil;double number=0;
        if(![scanner scanDouble:&number]||!scanner.isAtEnd)return nil;
        value=@(number);
    }
    return local_systemkeyboardunifier_validPreference(key,value)?value:nil;
}
static inline BOOL local_systemkeyboardunifier_bindingAction(NSInteger action) {
    /* PreferenceBundle does not link the tweak's C implementation. Keep this
       switch local and verify it against production action capability tests. */
    switch(action) {
        case LKU_NATIVE:case LKU_SYMBOL:case LKU_TEXT:case LKU_SELECT_WORD:case LKU_SELECT_ALL:
        case LKU_CUT:case LKU_COPY:case LKU_PASTE:case LKU_UNDO:case LKU_REDO:
        case LKU_DELETE_FORWARD:case LKU_DELETE_WORD:case LKU_DISMISS_KEYBOARD:case LKU_MENU:
        case LKU_CURSOR_START:case LKU_CURSOR_END:case LKU_DATE:case LKU_NEWLINE:
        case LKU_PREVIOUS_WORD:case LKU_NEXT_WORD:case LKU_CURSOR_LEFT:case LKU_CURSOR_RIGHT:return YES;
        default:return NO;
    }
}
/* Returns only changed maps, preserving every neighboring binding. A default
   removes both entries. No file writes, logging or notifications happen here. */
static inline NSDictionary *local_systemkeyboardunifier_bindingChanges(NSDictionary *current,NSString *binding,NSNumber *action,NSString *text) {
    if(!local_systemkeyboardunifier_validPreferences(current)||!local_systemkeyboardunifier_validBinding(binding)||
       !local_systemkeyboardunifier_numeric(action,0,LKU_ACTION_COUNT-1,YES)||
       !local_systemkeyboardunifier_bindingAction(action.integerValue)||
       (action.integerValue==LKU_SYMBOL&&![binding hasSuffix:@".up"]))return nil;
    if(action.integerValue==LKU_TEXT) {
        if(![text isKindOfClass:NSString.class]||!text.length||
           !local_systemkeyboardunifier_validPreference(@"gestureText",@{binding:text}))return nil;
    }else if(text)return nil;
    NSMutableDictionary *actions=[current[@"gestureActions"] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableDictionary *texts=[current[@"gestureText"] mutableCopy] ?: [NSMutableDictionary dictionary];
    if(action.integerValue==LKU_NATIVE)[actions removeObjectForKey:binding];else actions[binding]=action;
    if(action.integerValue==LKU_TEXT)texts[binding]=[text copy];else [texts removeObjectForKey:binding];
    NSDictionary *delta=@{@"gestureActions":actions,@"gestureText":texts};
    return local_systemkeyboardunifier_validPreferences(delta)?delta:nil;
}
