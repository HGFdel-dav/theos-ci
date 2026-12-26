#pragma once
#import "KeyboardPrewarmRules.h"
#import "KeyboardPrewarmConfig.h"
#import <UIKit/UIKit.h>

pid_t kpw_two_pid(NSString *path);
NSInteger kpw_two_readAhead(NSString *path, BOOL (^cancelled)(void));
BOOL kpw_two_desktop(void);
void kpw_two_cancelVisible(void);
void kpw_two_launch(NSString *bid,NSString *path,BOOL (^safe)(void),void (^finish)(NSString *,int,pid_t));
