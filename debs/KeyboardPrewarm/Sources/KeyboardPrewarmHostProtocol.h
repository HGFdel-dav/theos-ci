#pragma once
#import <Foundation/Foundation.h>
#import <notify.h>
#import <stdint.h>
#define KPWH_STATE "com.stobhk.keyboardprewarm/minis-host-state"
#define KPWH_ID @"com.openminis.app"
#define KPWH_KEYBOARD @"com.tencent.wetype.keyboard"
enum { KPWH_OFF, KPWH_READING, KPWH_WAITING, KPWH_INPUT, KPWH_ENVIRONMENT,
       KPWH_WINDOW, KPWH_MODE, KPWH_BUSY, KPWH_CONFIG, KPWH_ATTEMPTED,
       KPWH_DECLINED, KPWH_CLEANED, KPWH_EXCEPTION, KPWH_CLEANUP_FAILED };
static inline uint64_t kpw_two_host_pack(uint32_t second,uint32_t pid,unsigned phase) {
    return ((uint64_t)0x27 << 56) | ((uint64_t)second << 24) | ((uint64_t)(pid & 0x7ffff) << 5) | (phase & 31);
}
static inline NSString *kpw_two_host_statusText(void) {
    int token=0;uint64_t value=0;
    if (notify_register_check(KPWH_STATE,&token)!=NOTIFY_STATUS_OK) return @"未取得 Minis 回报（不是提速验收）。";
    uint32_t result=notify_get_state(token,&value);notify_cancel(token);
    uint32_t now=(uint32_t)NSProcessInfo.processInfo.systemUptime;
    if (result!=NOTIFY_STATUS_OK || (value>>56)!=0x27 || now-(uint32_t)(value>>24)>600)
        return @"没有十分钟内的 Minis 回报；未加载、未运行、通知不可用或记录过期均可能。";
    NSArray *labels=@[@"开关未启用或配置不可用",@"正在只读核对配置",@"等待一次前台稳定机会",@"正常交互优先，本进程不再预加载",@"资源或前后台条件变化，已放弃",@"窗口条件不满足，已放弃",@"未确认当前选中微信键盘，已放弃",@"主队列等待偏长，已放弃",@"配置变化或读回不一致，已放弃",@"已消耗本进程唯一一次尝试",@"UIKit 未接受临时输入框获焦",@"临时输入框调用及清理已返回",@"UIKit 抛出异常，停止本进程尝试",@"临时输入框清理未确认，停止尝试"];
    unsigned phase=value&31;
    return [NSString stringWithFormat:@"最近回报：%@（PID %u，约 %u 秒前）。这只是本机通知记录，可能陈旧或被其他进程写入；不证明微信键盘就绪或唤醒已提速。",phase<labels.count?labels[phase]:@"未知状态",(unsigned)((value>>5)&0x7ffff),now-(uint32_t)(value>>24)];
}
