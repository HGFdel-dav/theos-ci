#import <UIKit/UIKit.h>
#import <spawn.h>
#import <unistd.h>
#import <sys/wait.h>
extern char **environ;
#import <Preferences/PSSpecifier.h>
#import "KeyboardPrewarmRootListController.h"
#import "KeyboardPrewarmConfig.h"
#import "KeyboardPrewarmPaths.h"
#import "KeyboardPrewarmHostProtocol.h"

@interface KeyboardPrewarmRootListController ()
@property(nonatomic,copy) NSArray *keyboards;
@property(nonatomic,copy) NSString *notice;
@property(nonatomic) int receiptToken,hostToken;
@property(nonatomic) BOOL registered,hostRegistered,discovering;
@end
@implementation KeyboardPrewarmRootListController
- (void)kpw_two_copy:(PSSpecifier *)row {
    (void)row;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        NSString *text=kpw_two_diagnose(kpw_two_config(),kpw_two_status(),YES);
        dispatch_async(dispatch_get_main_queue(),^{
            if (!self.isViewLoaded || !self.view.window) return;
            [UIPasteboard.generalPasteboard setItems:@[@{@"public.utf8-plain-text":text}] options:@{UIPasteboardOptionLocalOnly:@YES,UIPasteboardOptionExpirationDate:[NSDate dateWithTimeIntervalSinceNow:300]}];
            self.notice=@"诊断报告已复制，请在 5 分钟内粘贴。";
            [self kpw_two_refresh];
        });
    });
}
- (void)kpw_two_refresh {
    _specifiers=nil;[self reloadSpecifiers];
}
- (void)kpw_two_discover {
    if (self.discovering) return;
    self.discovering=YES;
    __weak typeof(self) weak=self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        NSArray *items=kpw_two_list(nil);
        dispatch_async(dispatch_get_main_queue(),^{
            weak.keyboards=items;weak.discovering=NO;[weak kpw_two_refresh];
        });
    });
}
- (void)kpw_two_confirm {
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"要注销并重载桌面吗？" message:@"会中断当前操作。桌面恢复后，已启用的键盘会尝试弹出预热。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"注销" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a){
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
            NSString *path=kpw_two_resourcePath(@"/usr/bin/sbreload");
            pid_t pid=0;char *args[]={(char *)"sbreload",NULL};int status=-1;
            if (path.length && !access(path.fileSystemRepresentation,X_OK) && !posix_spawn(&pid,path.fileSystemRepresentation,NULL,NULL,args,environ) && pid>0 && waitpid(pid,&status,0)==pid && WIFEXITED(status) && WEXITSTATUS(status)==0) return;
            dispatch_async(dispatch_get_main_queue(),^{self.notice=@"无法调用桌面重载，请使用已有的注销工具。";[self kpw_two_refresh];});
        });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"注销" style:UIBarButtonItemStylePlain target:self action:@selector(kpw_two_confirm)];
    self.title=@"键盘预热";
    if (!self.registered) {
        __weak typeof(self) weak=self;
        int token=0;
        if (notify_register_dispatch(KPW_ACK,&token,dispatch_get_main_queue(),^(int t){
            if (weak.isViewLoaded && weak.view.window) [weak kpw_two_refresh];
        })==NOTIFY_STATUS_OK) {self.receiptToken=token;self.registered=YES;}
    }
    if (!self.hostRegistered) {
        __weak typeof(self) weak=self;int token=0;
        if (notify_register_dispatch(KPWH_STATE,&token,dispatch_get_main_queue(),^(int t){
            (void)t;if (weak.isViewLoaded && weak.view.window) [weak kpw_two_refresh];
        })==NOTIFY_STATUS_OK) {self.hostToken=token;self.hostRegistered=YES;}
    }
    [self kpw_two_discover];
}
- (void)dealloc { if (_registered) notify_cancel(_receiptToken);if (_hostRegistered) notify_cancel(_hostToken); }
- (NSMutableArray *)specifiers {
    if (!_specifiers) {
        _specifiers=[[self loadSpecifiersFromPlistName:@"Root" target:self] mutableCopy] ?: [NSMutableArray array];
        NSDictionary *v=kpw_two_config();NSString *target=v[@"KeyboardBundleID"];
        PSSpecifier *title=[PSSpecifier groupSpecifierWithName:@"预热输入法 · 选一个"];
        NSString *description=self.keyboards ? (self.keyboards.count ? @"请先在系统键盘列表启用所选输入法。" : @"没有找到第三方键盘。") : @"正在读取键盘列表…";
        if (target.length) description=[NSString stringWithFormat:@"当前：%@\n%@",target,description];
        [title setProperty:description forKey:@"footerText"];[_specifiers addObject:title];
        for (NSDictionary *item in self.keyboards) {
            NSString *label=[item[@"ID"] isEqual:target]?[NSString stringWithFormat:@"✓  %@",item[@"Name"]]:item[@"Name"];
            PSSpecifier *row=[PSSpecifier preferenceSpecifierNamed:label target:self set:NULL get:NULL detail:Nil cell:PSButtonCell edit:Nil];
            [row setProperty:item[@"ID"] forKey:@"KeyboardBundleID"];
            row.buttonAction=@selector(kpw_two_pick:);row->action=@selector(kpw_two_pick:);
            [_specifiers addObject:row];
        }
        NSDictionary *s=kpw_two_status();
        BOOL match=kpw_two_matched(v,s);
        NSString *msg=match ? kpw_two_summary(s) : @"尚未收到桌面对当前设置的确认。";
        if (self.notice.length) msg=[NSString stringWithFormat:@"%@\n%@",self.notice,msg];
        PSSpecifier *result=[PSSpecifier groupSpecifierWithName:@"实际预热状态 · " KPW_VERSION];
        [result setProperty:msg forKey:@"footerText"];[_specifiers addObject:result];
        PSSpecifier *hostGroup=[PSSpecifier groupSpecifierWithName:@"Minis 提前准备（本地试点）"];
        NSString *hostText=[@"默认关闭，仅作用于 Minis 主程序；原桌面与日常预读功能不变。总开关开启且当前选中微信键盘时，在前台稳定约 1.5 秒后尝试一次真实键盘准备。触摸、已开始输入、后台、窗口或资源条件变化即放弃，本进程不重试；若主队列等待偏长则跳过。不是常驻或每次秒开保证，可能影响焦点、闪现或增加启动等待，需真机对照。关闭开关不能打断已经进入的 UIKit 同步调用。新增宿主库即使关闭仍会随 Minis 加载；不记录输入内容，只在本机通知里报有限 PID/状态。\n" stringByAppendingString:kpw_two_host_statusText()];
        [hostGroup setProperty:hostText forKey:@"footerText"];[_specifiers addObject:hostGroup];
        PSSpecifier *hostToggle=[PSSpecifier preferenceSpecifierNamed:@"Minis 内一次提前准备" target:self set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:) detail:Nil cell:PSSwitchCell edit:Nil];
        [hostToggle setProperty:@"HostPreload" forKey:@"key"];[_specifiers addObject:hostToggle];
        PSSpecifier *group=[PSSpecifier groupSpecifierWithName:@"排查卡顿"];
        [group setProperty:@"旧版日志只保存桌面预热步骤、键盘标识和进程状态。新增的微信键盘记录由单独开关控制，默认关闭；复制报告时才读取有限时点，不记录输入内容。" forKey:@"footerText"];
        [_specifiers addObject:group];
        PSSpecifier *toggle=[PSSpecifier preferenceSpecifierNamed:@"记录诊断日志" target:self set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:) detail:Nil cell:PSSwitchCell edit:Nil];
        [toggle setProperty:@"Diagnostics" forKey:@"key"];[_specifiers addObject:toggle];
        PSSpecifier *traceGroup=[PSSpecifier groupSpecifierWithName:@"微信键盘瞬间记录（实验）"];
        [traceGroup setProperty:@"只在 wxkb_plugin 里记录诊断库构造点、UIViewController 四个父类回调和粗略整机 CPU；若键盘子类重写回调却不调父类会漏记。不是点按到首帧计时，不能识别哪个 App 占 CPU。默认关闭，但每次键盘启动仍会加载本库；开启后才 Hook/采样。系统通知槽不是私有存储，本机其他进程理论上可读取其中的 PID/粗略时点；不含输入内容。还会漏掉系统排队与进程未运行阶段。" forKey:@"footerText"];
        [_specifiers addObject:traceGroup];
        PSSpecifier *trace=[PSSpecifier preferenceSpecifierNamed:@"记录微信键盘显示过程" target:self set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:) detail:Nil cell:PSSwitchCell edit:Nil];
        [trace setProperty:@"KeyboardTrace" forKey:@"key"];[_specifiers addObject:trace];
        PSSpecifier *copyRow=[PSSpecifier preferenceSpecifierNamed:@"复制诊断报告" target:self set:NULL get:NULL detail:Nil cell:PSButtonCell edit:Nil];
        copyRow.buttonAction=@selector(kpw_two_copy:);copyRow->action=@selector(kpw_two_copy:);[_specifiers addObject:copyRow];
    }
    return _specifiers;
}
- (id)readPreferenceValue:(PSSpecifier *)row { return kpw_two_config()[[row propertyForKey:@"key"]] ?: @NO; }
- (void)kpw_two_write:(NSString *)key value:(id)value {
    if (!key || !value) return;
    NSDictionary *old=kpw_two_config();
    NSError *error=nil;
    BOOL ok=kpw_two_migratePreferences(&error);
    if (ok) {
        NSMutableDictionary *d=[kpw_two_config() mutableCopy];
        if (![d[@"KeyboardBundleID"] length] && [old[@"KeyboardBundleID"] length]) [d addEntriesFromDictionary:old];
        d[key]=value;d[@"Revision"]=NSUUID.UUID.UUIDString;
        ok=kpw_two_save(d);
    }
    self.notice=ok ? nil : (error.localizedDescription ?: @"未能完整保存，请检查开关及路径。");
    dispatch_async(dispatch_get_main_queue(),^{[self kpw_two_refresh];});
}
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)row {
    NSString *key=[row propertyForKey:@"key"];
    if ([key isEqual:@"Enabled"] || [key isEqual:@"Silent"] || [key isEqual:@"Diagnostics"] || [key isEqual:@"KeyboardTrace"] || [key isEqual:@"HostPreload"]) [self kpw_two_write:key value:@([value boolValue])];
}
- (void)kpw_two_pick:(PSSpecifier *)row {
    [self kpw_two_write:@"KeyboardBundleID" value:[row propertyForKey:@"KeyboardBundleID"]];
}
@end
