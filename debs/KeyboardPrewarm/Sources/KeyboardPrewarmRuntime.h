#pragma once
#import "KeyboardPrewarmRules.h"
#import "KeyboardPrewarmConfig.h"
#import <UIKit/UIKit.h>

pid_t kpw_two_pid(NSString *path);
NSInteger kpw_two_readAhead(NSString *path, BOOL (^cancelled)(void));
NSString *kpw_two_desktopBlocker(void);
BOOL kpw_two_desktop(void);
BOOL kpw_two_foregroundHost(void);
BOOL kpw_two_expectsKeyboard(void);
void kpw_two_cancelVisible(NSString *reason);
void kpw_two_launch(NSString *bid,NSString *path,NSString *(^blocked)(void),void (^finish)(NSString *,int,pid_t));
