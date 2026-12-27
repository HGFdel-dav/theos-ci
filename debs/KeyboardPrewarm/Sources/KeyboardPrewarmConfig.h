#pragma once
#import "KeyboardPrewarmPreferences.h"
#import <notify.h>
void kpw_two_logging(BOOL on);
BOOL kpw_two_ioFailed(void);
NSString *kpw_two_cleanID(NSString *s);
void kpw_two_log(NSString *tag,NSString *format,...) NS_FORMAT_FUNCTION(2,3);
void kpw_two_snapshot(NSString *bid,BOOL matches,BOOL shown,BOOL own,int pid,int attempt,NSString *reason);
BOOL kpw_two_matched(NSDictionary *v,NSDictionary *s);
NSString *kpw_two_diagnose(NSDictionary *v,NSDictionary *s,BOOL detailed);
NSDictionary *kpw_two_config(void);
BOOL kpw_two_save(NSDictionary *d);
NSDictionary *kpw_two_status(void);
BOOL kpw_two_report(NSDictionary *d);
NSArray<NSDictionary *> *kpw_two_list(NSString *only);
NSString *kpw_two_summary(NSDictionary *d);
BOOL kpw_two_traceSettings(BOOL enabled);
NSString *kpw_two_keyboardTraceSummary(BOOL enabled);
id kpw_two_get(id object, NSString *name);
BOOL kpw_two_supports(id object, SEL sel, char result, const char *args);
