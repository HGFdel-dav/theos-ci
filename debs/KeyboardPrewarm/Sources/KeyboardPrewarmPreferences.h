#pragma once
#import <Foundation/Foundation.h>
#import <syslog.h>
#import <stdbool.h>
#import <string.h>
#define KPW_VERSION @"2.0.5"
#define KPW_CHANGE "com.stobhk.keyboardprewarm/changed"
#define KPW_ACK "com.stobhk.keyboardprewarm/receipt"
#define KPW_DOMAIN @"com.stobhk.keyboardprewarm"
#ifdef KeyboardPrewarm_STRIP_LOGS
#define NSLog(...) ((void)0)
#define syslog(...) ((void)0)
#endif
