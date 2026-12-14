#import "LocalSystemKeyboardUnifierJournal.h"
#import "LocalSystemKeyboardUnifierPreferences.h"
static void LKURecordSave(void){
 uint64_t revision=LKULastWrittenRevision;
 dispatch_async(LKUJournalQueue(),^{ (void)LKUJournal(@[@[@(LKUConfigSaved),@(revision)]],NO); });
}
static NSString *LKUSummary(NSArray *rows,BOOL share){
 NSArray *labels=@[@"备忘录内插件已启动",
@"运行端已读回配置",
@"设置路径未通过检查",
@"配置读取失败或读取时发生变化",
@"配置格式不合法",
@"运行端总开关：开",
@"运行端总开关：关",
@"运行端副字符：开",
@"运行端副字符：关",
@"收到设置通知",
@"备忘录回到前台",
@"收到键盘显示通知",
@"布局入口未就绪",
@"布局入口就绪",
@"已收到布局回调",
@"绘制链路未就绪",
@"绘制入口就绪",
@"已收到绘制回调",
@"触摸链路未就绪",
@"触摸入口就绪",
@"上滑提交链路未就绪",
@"上滑提交入口就绪",
@"长按链路未就绪",
@"长按入口就绪",
@"外观入口未确认",
@"至少一项外观入口就绪",
@"本进程检查次数已用完，部分接口未就绪",
@"输入环境不适用",
@"键位身份校验未通过",
@"已识别 26 键",
@"键位坐标未收齐或不适用",
@"副字符图层已挂载",
@"手势入口就绪",
@"反馈入口就绪",
@"手势入口未就绪",
@"反馈入口未就绪",
@"绘制特征入口未就绪",
@"已收到绘制特征",
@"外观视图未就绪",
@"已有外观视图入口",
@"设置端保存、读回并发出通知",
@"运行端已采用有效配置（或与现有配置一致）",@"配置文件不存在"];
 NSString *path=local_systemkeyboardunifier_preferencesPath();
 uint64_t current=0;
 NSDictionary *settings=LKUCheckedFile(path,NO)?LKUStableRead(path,&current):nil;
 if(!local_systemkeyboardunifier_validPreferences(settings))current=0;
 LKUHistory h={0};
 for(NSArray *pair in rows)LKUFold(&h,[pair[1] unsignedIntValue],[pair[2] unsignedLongLongValue],current);
 BOOL ok=LKUMatched(h,current);
 uint64_t bits=ok?h.flags:0;
 BOOL (^hit)(unsigned)=^BOOL(unsigned flag){return (bits & (UINT64_C(1)<<flag))!=0;};
 NSString *unknown=@"暂无证据";
 NSString *ack=h.error?labels[h.error]:!current?@"设置端暂无法核对":ok?@"曾采用本版配置":h.revision?@"回执版本不同":@"尚未确认";
 NSMutableString *report=[NSMutableString stringWithString:@"统一键盘增强 0.1.9 · 最近记录\n不是实时状态，就绪不代表实际生效。\n\n"];
 [report appendFormat:@"本版设置：%@\n备忘录运行端：%@\n配置回执：%@\n总开关回执：%@\n键盘显示通知：%@\n\n",
  h.saved?@"已保存并读回":current?@"可读，未见对应保存记录":unknown,h.runtime?@"曾收到记录":@"无法确认",ack,
  hit(LKUEnabled)?@"开启":hit(LKUDisabled)?@"关闭":unknown,h.keyboard?@"曾收到":unknown];
 [report appendFormat:@"副字符：%@\n上滑：%@\n触感：%@\n基础外观：%@\n外观视图：%@\n",
  hit(LKUSymbolsOff)?@"已关闭":hit(LKUOverlayAttached)?@"曾添加显示层":hit(LKURenderReady)?@"绘制入口就绪":unknown,
  hit(LKUSymbolsOff)?@"已关闭":hit(LKUGestureReady)&&hit(LKUEventReady)?@"相关入口就绪":unknown,
  hit(LKUHapticReady)?@"入口就绪":unknown,hit(LKUAppearanceReady)?@"入口就绪":unknown,hit(LKUViewReady)?@"曾发现入口":unknown];
 if(!rows)[report appendString:@"\n历史暂不可读。"];
 if(!h.runtime)[report appendString:@"\n无记录不能证明未启动。请以备忘录顶部短提示辅助判断。"];
 if(share){
  [report appendString:@"\n\n最近记录在前；版本仅与导出时比较\n"];
  NSDateFormatter *fmt=[NSDateFormatter new];fmt.dateFormat=@"MM-dd HH:mm";
  for(NSArray *pair in rows.reverseObjectEnumerator){
   unsigned code=[pair[1] unsignedIntValue];
   uint64_t rev=[pair[2] unsignedLongLongValue];
   NSDate *date=[NSDate dateWithTimeIntervalSince1970:[pair[0] doubleValue]*60];
   [report appendFormat:@"%@  %@%@\n",[fmt stringFromDate:date],labels[code],!rev||!current?@"":current==rev?@" · 同版":@" · 异版"];
  }
 }
 return report;
}
#import "LocalSystemKeyboardUnifierRootListController.h"
#import "LocalSystemKeyboardUnifierPreferences.h"
#import "LocalSystemKeyboardUnifierBindings.h"
#import "LocalSystemKeyboardUnifierAppearancePreferences.h"
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>

@interface LocalSystemKeyboardUnifierRootListController ()
@end

@implementation LocalSystemKeyboardUnifierRootListController
- (void)local_systemkeyboardunifier_alert:(NSString *)message {
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"统一键盘增强" message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (BOOL)local_systemkeyboardunifier_save:(id)value key:(NSString *)key {
    NSError *error=nil;
    BOOL ok=local_systemkeyboardunifier_writePreference(key,value,&error);
    if(ok)LKURecordSave();
    if(!ok)[self local_systemkeyboardunifier_alert:error.localizedDescription ?: @"未保存"];
    [self reloadSpecifiers];return ok;
}
- (BOOL)local_systemkeyboardunifier_storeBinding:(NSString *)binding action:(NSNumber *)action text:(NSString *)text {
    NSDictionary *current=local_systemkeyboardunifier_readPreferences();
    NSDictionary *changes=local_systemkeyboardunifier_bindingChanges(current,binding,action,text);
    if(!changes){[self local_systemkeyboardunifier_alert:@"动作或文字不合法，未保存"];return NO;}
    NSError *error=nil;
    BOOL ok=local_systemkeyboardunifier_writePreferences(changes,@[],&error);
    if(ok)LKURecordSave();
    if(!ok)[self local_systemkeyboardunifier_alert:error.localizedDescription ?: @"未保存"];
    [self reloadSpecifiers];return ok;
}
- (void)local_systemkeyboardunifier_showChoices:(NSArray<NSString *> *)titles selected:(void(^)(NSUInteger))selected {
    UIAlertController *sheet=[UIAlertController alertControllerWithTitle:@"按键动作" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for(NSUInteger i=0;i<titles.count;i++)[sheet addAction:[UIAlertAction actionWithTitle:titles[i] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){selected(i);}]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView=self.view;
    sheet.popoverPresentationController.sourceRect=CGRectMake(CGRectGetMidX(self.view.bounds),CGRectGetMidY(self.view.bounds),1,1);
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)local_systemkeyboardunifier_editGestures {
    UIAlertController *input=[UIAlertController alertControllerWithTitle:@"选择字母键" message:@"输入 A–Z 中的一个字母；取消不会改设置。" preferredStyle:UIAlertControllerStyleAlert];
    [input addTextFieldWithConfigurationHandler:^(UITextField *t){t.placeholder=@"Q";t.autocapitalizationType=UITextAutocapitalizationTypeAllCharacters;t.autocorrectionType=UITextAutocorrectionTypeNo;}];
    [input addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [input addAction:[UIAlertAction actionWithTitle:@"下一步" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
        NSString *letter=input.textFields.firstObject.text.uppercaseString;
        if(letter.length!=1||[letter characterAtIndex:0]<'A'||[letter characterAtIndex:0]>'Z'){[self local_systemkeyboardunifier_alert:@"仅接受单个英文字母"];return;}
        [self local_systemkeyboardunifier_showChoices:@[@"上滑",@"下滑",@"左滑",@"右滑",@"长按"] selected:^(NSUInteger direction){
            NSString *binding=[NSString stringWithFormat:@"%@.%@",letter,@[@"up",@"down",@"left",@"right",@"hold"][direction]];
            NSArray *names=@[@"恢复此方向默认",@"输入自定义文字",@"选择词语",@"全选",@"剪切",@"复制",@"粘贴",@"撤销",@"重做",@"向前删除",@"删除前一个词",@"收起键盘",@"动作菜单",@"光标到开头",@"光标到结尾",@"输入日期",@"换行",@"上一个词",@"下一个词",@"光标左移",@"光标右移"];
            NSArray *values=@[@0,@2,@3,@4,@5,@6,@7,@8,@9,@10,@11,@13,@14,@15,@16,@20,@23,@24,@25,@26,@27];
            [self local_systemkeyboardunifier_showChoices:names selected:^(NSUInteger index){
                NSNumber *action=values[index];
                void (^store)(void)=^{[self local_systemkeyboardunifier_storeBinding:binding action:action text:nil];};
                if(action.intValue==2){
                    UIAlertController *text=[UIAlertController alertControllerWithTitle:@"上屏文字" message:(direction==0?@"最多 256 字；保存后将替代此键上滑副字符。":@"最多 256 字；保存后才生效。") preferredStyle:UIAlertControllerStyleAlert];
                    [text addTextFieldWithConfigurationHandler:^(UITextField *field){
                        field.text=local_systemkeyboardunifier_readPreferences()[@"gestureText"][binding];
                        field.autocorrectionType=UITextAutocorrectionTypeNo;
                    }];
                    [text addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
                    [text addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
                        NSString *value=text.textFields.firstObject.text;
                        if(!value.length||value.length>256){[self local_systemkeyboardunifier_alert:@"文字为空或过长，未保存"];return;}
                        [self local_systemkeyboardunifier_storeBinding:binding action:action text:value];
                    }]];[self presentViewController:text animated:YES completion:nil];
                }else if(direction==0&&action.intValue!=0){
                    UIAlertController *warning=[UIAlertController alertControllerWithTitle:@"替换此键的上滑符号" message:@"此键上滑将执行所选动作，而不再输入副字符。其他键不变。" preferredStyle:UIAlertControllerStyleAlert];
                    [warning addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
                    [warning addAction:[UIAlertAction actionWithTitle:@"替换" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){store();}]];
                    [self presentViewController:warning animated:YES completion:nil];
                }else store();
            }];
        }];
    }]];[self presentViewController:input animated:YES completion:nil];
}
- (void)local_systemkeyboardunifier_editColor:(PSSpecifier *)specifier {
    NSString *key=[specifier propertyForKey:@"colorKey"];
    if(!local_systemkeyboardunifier_appearanceColorKey(key))return;
    NSDictionary *values=local_systemkeyboardunifier_readPreferences();
    NSString *value=values[key] ?: [specifier propertyForKey:@"colorDefault"];
    UIAlertController *input=[UIAlertController alertControllerWithTitle:[specifier propertyForKey:@"label"]
        message:@"输入 #RRGGBB 或 #RRGGBBAA；末两位为不透明度。确认后才保存，恢复默认只移除此颜色。" preferredStyle:UIAlertControllerStyleAlert];
    [input addTextFieldWithConfigurationHandler:^(UITextField *field){
        field.text=value;field.placeholder=@"#0A84FFFF";
        field.autocorrectionType=UITextAutocorrectionTypeNo;field.spellCheckingType=UITextSpellCheckingTypeNo;
        field.autocapitalizationType=UITextAutocapitalizationTypeAllCharacters;
    }];
    [input addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [input addAction:[UIAlertAction actionWithTitle:@"恢复默认" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action){
        [self local_systemkeyboardunifier_save:nil key:key];
    }]];
    [input addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
        NSString *text=[input.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if(!local_systemkeyboardunifier_validAppearanceColor(key,text)){
            [self local_systemkeyboardunifier_alert:@"颜色格式不合法，未保存"];return;
        }
        [self local_systemkeyboardunifier_save:text key:key];
    }]];
    [self presentViewController:input animated:YES completion:nil];
}
- (NSMutableArray *)specifiers {
    if (!_specifiers) {
        NSMutableArray *items=[[self loadSpecifiersFromPlistName:@"LocalSystemKeyboardUnifierRoot" target:self] mutableCopy];
        _specifiers=items ?: [NSMutableArray array];
    }
    return _specifiers;
}
- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key=[specifier propertyForKey:@"key"];
    if (!key.length) return nil;
    return local_systemkeyboardunifier_readPreferences()[key] ?: [specifier propertyForKey:@"default"];
}
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key=[specifier propertyForKey:@"key"];
    if (!key.length) return;
    id normalized=local_systemkeyboardunifier_panelValue(key,value);
    if(!normalized){[self local_systemkeyboardunifier_alert:@"请输入允许范围内的数值；未保存"];[self reloadSpecifiers];return;}
    NSError *error=nil;
    if (!local_systemkeyboardunifier_writePreference(key,normalized,&error)) {
        UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"设置未保存"
            message:error.localizedDescription ?: @"配置未写入当前 RootHide 隐根。"
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        [self reloadSpecifiers];
    } else LKURecordSave();
}

- (void)local_systemkeyboardunifier_readJournal:(BOOL)share {
 dispatch_async(LKUJournalQueue(),^{
  NSArray *rows=LKUJournal(nil,NO);
  NSString *text=LKUSummary(rows,share);
  dispatch_async(dispatch_get_main_queue(),^{
   if(!self.view.window||self.presentedViewController)return;
   if(share){
    UIActivityViewController *vc=[[UIActivityViewController alloc] initWithActivityItems:@[text] applicationActivities:nil];
    vc.popoverPresentationController.sourceView=self.view;
    vc.popoverPresentationController.sourceRect=CGRectMake(CGRectGetMidX(self.view.bounds),CGRectGetMidY(self.view.bounds),1,1);
    [self presentViewController:vc animated:YES completion:nil];
   }else{
    UIViewController *page=[UIViewController new];page.title=@"运行诊断";
    UITextView *body=[UITextView new];body.editable=NO;body.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    body.adjustsFontForContentSizeCategory=YES;body.textContainerInset=UIEdgeInsetsMake(16,14,20,14);
    body.text=text;page.view=body;[self.navigationController pushViewController:page animated:YES];
   }
  });
 });
}
- (void)local_systemkeyboardunifier_showJournal { [self local_systemkeyboardunifier_readJournal:NO]; }
- (void)local_systemkeyboardunifier_exportJournal { [self local_systemkeyboardunifier_readJournal:YES]; }
- (void)local_systemkeyboardunifier_clearJournal {
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"清空已保存的诊断日志？" message:@"保留所有键盘设置。新的运行状态仍会记录。" preferredStyle:UIAlertControllerStyleAlert];
 [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
 [a addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action){
  dispatch_async(LKUJournalQueue(),^{
   BOOL ok=LKUJournal(nil,YES)!=nil;
   dispatch_async(dispatch_get_main_queue(),^{[self local_systemkeyboardunifier_alert:ok?@"已清空已保存的日志":@"未清空，日志暂不可写"];});
  });
 }]];
 [self presentViewController:a animated:YES completion:nil];
}
@end
