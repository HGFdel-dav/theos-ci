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
    if(!ok)[self local_systemkeyboardunifier_alert:error.localizedDescription ?: @"未保存"];
    [self reloadSpecifiers];return ok;
}
- (BOOL)local_systemkeyboardunifier_storeBinding:(NSString *)binding action:(NSNumber *)action text:(NSString *)text {
    NSDictionary *current=local_systemkeyboardunifier_readPreferences();
    NSDictionary *changes=local_systemkeyboardunifier_bindingChanges(current,binding,action,text);
    if(!changes){[self local_systemkeyboardunifier_alert:@"动作或文字不合法，未保存"];return NO;}
    NSError *error=nil;
    BOOL ok=local_systemkeyboardunifier_writePreferences(changes,@[],&error);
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
    }
}
@end
