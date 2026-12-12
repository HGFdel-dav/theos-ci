#import "NVController.h"
#import "NVCapture.h"
#import "NVInputScope.h"
#import "NVTransport.h"
#import "NVGate.h"
#import <AVFoundation/AVFoundation.h>
#import <string.h>

@class NVController;
@interface NVCallbackContext : NSObject
@property(nonatomic, weak) NVController *owner;
@property(nonatomic) uint64_t epoch;
@end
@implementation NVCallbackContext
@end

@interface NVController () {
    NVGate _gate;
    NSLock *_lock;
    uint64_t _session, _resourceEpoch;
    NVInputScope *_scope;
    NVCapture *_capture;
    UIView *_panel;
    UIButton *_action, *_cancel;
    UILabel *_status;
    NSTimer *_timer;
    BOOL _keyboardVisible, _stopping, _requestingPermission, _confirming, _consented, _startingCapture;
    NSUInteger _cleanupDepth;
}
- (uint64_t)epoch;
- (uint64_t)resourceEpoch;
- (NVGatePhase)phase;
- (BOOL)isCleanupEpoch:(uint64_t)epoch;
- (UIWindow *)window;
- (void)buildPanel;
- (void)keyboard:(NSNotification *)notification;
- (void)hidden:(NSNotification *)notification;
- (void)tapped;
- (void)cancelTapped;
- (void)end:(NSString *)message;
- (void)beginGranted:(BOOL)granted epoch:(uint64_t)epoch;
- (void)finish;
- (void)transportEvent:(int)kind text:(NSString *)text epoch:(uint64_t)epoch;
- (void)endIfEpoch:(uint64_t)epoch message:(NSString *)message;
- (void)applicationResigned:(NSNotification *)notification;
- (void)audioInterruption:(NSNotification *)notification;
- (void)audioRouteChanged:(NSNotification *)notification;
@end

static uint64_t NVNow(void) { return (uint64_t)(NSProcessInfo.processInfo.systemUptime * 1000); }
static void NVReceive(void *opaque, int kind, const char *text) {
    @autoreleasepool {
        NVCallbackContext *context = (__bridge NVCallbackContext *)opaque;
        // Partials are not sent into the document, and no unbounded UI callback queue.
        if (kind == 0) return;
        NSString *result = nil;
        if (kind == 1 && text && strnlen(text, 16385) <= 16384) result = [NSString stringWithUTF8String:text];
        uint64_t epoch = context.epoch;
        __weak NVController *owner = context.owner;
        dispatch_async(dispatch_get_main_queue(), ^{ [owner transportEvent:kind text:result epoch:epoch]; });
        if (kind == 3) { id released = (__bridge_transfer id)opaque; (void)released; }
    }
}

@implementation NVController
+ (instancetype)shared {
    static NVController *instance; static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [self new]; }); return instance;
}
- (instancetype)init {
    if ((self = [super init])) {
        _lock = [NSLock new]; nv_gate_init(&_gate);
        NSNotificationCenter *c = NSNotificationCenter.defaultCenter;
        [c addObserver:self selector:@selector(keyboard:) name:UIKeyboardWillShowNotification object:nil];
        [c addObserver:self selector:@selector(keyboard:) name:UIKeyboardWillChangeFrameNotification object:nil];
        [c addObserver:self selector:@selector(hidden:) name:UIKeyboardWillHideNotification object:nil];
        [c addObserver:self selector:@selector(applicationResigned:) name:UIApplicationWillResignActiveNotification object:nil];
        [c addObserver:self selector:@selector(audioInterruption:) name:AVAudioSessionInterruptionNotification object:nil];
        [c addObserver:self selector:@selector(audioRouteChanged:) name:AVAudioSessionRouteChangeNotification object:nil];
    } return self;
}
- (uint64_t)epoch { [_lock lock]; uint64_t value = _gate.epoch; [_lock unlock]; return value; }
- (uint64_t)resourceEpoch { [_lock lock]; uint64_t value = _resourceEpoch; [_lock unlock]; return value; }
- (BOOL)isCleanupEpoch:(uint64_t)epoch {
    [_lock lock]; BOOL current = !_resourceEpoch && _gate.epoch == epoch; [_lock unlock]; return current;
}
- (NVGatePhase)phase { [_lock lock]; NVGatePhase phase = _gate.phase; [_lock unlock]; return phase; }
- (UIWindow *)window {
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (s.activationState != UISceneActivationStateForegroundActive || ![s isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows) if (w.isKeyWindow) return w;
    } return nil;
}
- (void)buildPanel {
    if (_panel) return;
    _panel = [[UIView alloc] initWithFrame:CGRectMake(12, 0, 250, 44)];
    _panel.backgroundColor = UIColor.secondarySystemBackgroundColor; _panel.layer.cornerRadius = 12;
    _action = [UIButton buttonWithType:UIButtonTypeSystem]; _action.frame = CGRectMake(2, 2, 78, 40);
    [_action setTitle:@"语音" forState:UIControlStateNormal]; [_action addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    _status = [[UILabel alloc] initWithFrame:CGRectMake(80, 2, 112, 40)]; _status.font = [UIFont systemFontOfSize:11]; _status.numberOfLines = 2; _status.text = @"微信识别候选";
    _cancel = [UIButton buttonWithType:UIButtonTypeSystem]; _cancel.frame = CGRectMake(192, 2, 56, 40);
    [_cancel setTitle:@"取消" forState:UIControlStateNormal]; [_cancel addTarget:self action:@selector(cancelTapped) forControlEvents:UIControlEventTouchUpInside];
    [_panel addSubview:_action]; [_panel addSubview:_status]; [_panel addSubview:_cancel];
}
- (void)keyboard:(NSNotification *)n {
    UIWindow *w = [self window]; if (!w) return;
    CGRect screen = [n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGRect rect = [w convertRect:screen fromWindow:nil];
    _keyboardVisible = CGRectIntersectsRect(w.bounds, rect) && rect.size.height > 100;
    if (!_keyboardVisible) { [self hidden:n]; return; }
    [self buildPanel]; if (_panel.superview != w) [w addSubview:_panel];
    _panel.frame = CGRectMake(MAX(8, w.safeAreaInsets.left + 8), MAX(w.safeAreaInsets.top, rect.origin.y - 46), 250, 44);
    _panel.hidden = NO; [w bringSubviewToFront:_panel];
}
- (void)hidden:(NSNotification *)n { _keyboardVisible = NO; [self end:@"已取消"]; _panel.hidden = YES; }
- (void)applicationResigned:(NSNotification *)notification {
    uint64_t epoch = [self resourceEpoch];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (epoch && [self resourceEpoch] == epoch)
            [self endIfEpoch:epoch message:@"切出当前 App，已取消"];
    });
}
- (void)audioInterruption:(NSNotification *)notification {
    NSNumber *type = notification.userInfo[AVAudioSessionInterruptionTypeKey];
    if (![type isKindOfClass:NSNumber.class] || type.unsignedIntegerValue != AVAudioSessionInterruptionTypeBegan) return;
    uint64_t epoch = [self resourceEpoch];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (epoch && [self resourceEpoch] == epoch)
            [self endIfEpoch:epoch message:@"录音被系统中断，已取消"];
    });
}
- (void)audioRouteChanged:(NSNotification *)notification {
    NSNumber *reason = notification.userInfo[AVAudioSessionRouteChangeReasonKey];
    // The plugin changes/restores category itself; that route notification is not
    // an external device loss. Other route changes conservatively stop the round.
    if (reason.unsignedIntegerValue == AVAudioSessionRouteChangeReasonCategoryChange) return;
    uint64_t epoch = [self resourceEpoch];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (epoch && [self resourceEpoch] == epoch)
            [self endIfEpoch:epoch message:@"音频设备变化，已取消"];
    });
}
- (void)handleEvent:(UIEvent *)event {
    if ([self phase] == NV_GATE_IDLE || [self phase] == NV_GATE_PERMISSION) return;
    if (event.type == UIEventTypePresses) { [self end:@"输入改变，已取消"]; return; }
    for (UITouch *touch in event.allTouches) {
        if (touch.phase == UITouchPhaseBegan && ![touch.view isDescendantOfView:_panel]) {
            [self end:@"输入目标改变，已取消"]; return;
        }
    }
}
- (void)cancelTapped { _consented = NO; [self end:@"已取消"]; }
- (void)end:(NSString *)message {
    [self endIfEpoch:[self resourceEpoch] message:message];
}
- (void)endIfEpoch:(uint64_t)expectedEpoch message:(NSString *)message {
    NSAssert(NSThread.isMainThread, @"UI cleanup on main");
    [_lock lock];
    if (expectedEpoch == 0 || _resourceEpoch != expectedEpoch) { [_lock unlock]; return; }
    uint64_t session = _session;
    NVCapture *capture = _capture;
    __attribute__((objc_precise_lifetime)) NVInputScope *scope = _scope;
    NSTimer *timer = _timer;
    _session = 0; _resourceEpoch = 0; _capture = nil; _scope = nil; _timer = nil; _stopping = NO;
    if (_gate.epoch == expectedEpoch && _gate.phase != NV_GATE_IDLE) (void)nv_gate_invalidate(&_gate);
    uint64_t cleanupEpoch = _gate.epoch;
    [_lock unlock];
    // Detach ALL owned state before timer/transport/audio/UIKit can reenter.
    _cleanupDepth++;
    @try {
        [timer invalidate];
        [capture cancel];
        if (session) nv_transport_cancel(session);
        (void)scope; // Keep the detached observer alive until cleanup has returned.
        if (![self isCleanupEpoch:cleanupEpoch]) return;
        [_action setTitle:@"语音" forState:UIControlStateNormal];
        if (![self isCleanupEpoch:cleanupEpoch]) return;
        _action.enabled = YES;
        if ([self isCleanupEpoch:cleanupEpoch]) _status.text = message;
    } @finally { _cleanupDepth--; }
}
- (void)tapped {
    if (_cleanupDepth || _startingCapture) return;
    NVGatePhase phase = [self phase];
    if (phase == NV_GATE_RECORDING) { [self finish]; return; }
    if (phase != NV_GATE_IDLE || !_keyboardVisible || _requestingPermission || _confirming) return;
    // Prompts own NO scope, gate, capture or transport. Dismissal may hide the
    // keyboard/resign active; neither prompt is permitted to auto-start recording.
    NSString *usage = [NSBundle.mainBundle objectForInfoDictionaryKey:@"NSMicrophoneUsageDescription"];
    if (![usage isKindOfClass:NSString.class] || !usage.length) { _status.text = @"此 App 没有麦克风用途声明，未开麦"; return; }
    AVAudioSession *audio = AVAudioSession.sharedInstance;
    __weak NVController *weak = self;
    if (audio.recordPermission == AVAudioSessionRecordPermissionUndetermined) {
        _requestingPermission = YES; _consented = NO;
        [audio requestRecordPermission:^(BOOL granted) {
            dispatch_async(dispatch_get_main_queue(), ^{
                NVController *owner = weak; if (!owner) return;
                owner->_requestingPermission = NO;
                owner->_status.text = granted ? @"已授权；回到输入框再点语音" : @"未获得麦克风授权，未录音";
            });
        }];
        return;
    }
    if (audio.recordPermission != AVAudioSessionRecordPermissionGranted) { _status.text = @"请先在系统设置授予麦克风权限"; return; }
    if (!_consented) {
        UIViewController *presenter = [self window].rootViewController;
        while (presenter.presentedViewController) presenter = presenter.presentedViewController;
        if (!presenter || presenter.isBeingDismissed) { _status.text = @"当前无法显示说明，未录音"; return; }
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"微信语音识别（实验）"
            message:@"会通过非官方协议连接腾讯微信语音识别服务；会发送本次录音及协议所需的临时设备/会话标识和客户端兼容字段，不读取或发送输入框历史。接口可能变化或失效；识别结果仅回填本次普通文本光标。是否同意下一次手动开始？"
            preferredStyle:UIAlertControllerStyleAlert];
        _confirming = YES;
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
            NVController *owner = weak; if (!owner) return;
            owner->_confirming = NO; owner->_consented = NO; owner->_status.text = @"未录音";
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"同意，下次手动开始" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            NVController *owner = weak; if (!owner) return;
            owner->_confirming = NO; owner->_consented = YES; owner->_status.text = @"已同意；回到输入框再点语音";
        }]];
        [presenter presentViewController:alert animated:YES completion:nil];
        return;
    }
    _consented = NO; // One consent is consumed by at most one explicit start tap.
    NVInputScope *scope = [NVInputScope capture];
    if (!scope) { _status.text = @"请用普通文本光标；此输入框暂不支持"; return; }
    [_lock lock];
    NVGateStatus status = nv_gate_begin(&_gate, NVNow(), true);
    uint64_t epoch = _gate.epoch;
    if (status == NV_GATE_OK) { _resourceEpoch = epoch; _scope = scope; }
    [_lock unlock];
    if (status == NV_GATE_OK) [self beginGranted:YES epoch:epoch];
}
- (void)beginGranted:(BOOL)granted epoch:(uint64_t)epoch {
    NSAssert(NSThread.isMainThread, @"recording starts on main");
    if ([self resourceEpoch] != epoch) return;
    NVInputScope *scope = _scope;
    BOOL scopeValid = _keyboardVisible && [scope isCurrent] && !_requestingPermission && !_confirming &&
        AVAudioSession.sharedInstance.recordPermission == AVAudioSessionRecordPermissionGranted;
    [_lock lock];
    if (_resourceEpoch != epoch || _gate.epoch != epoch || _gate.phase != NV_GATE_PERMISSION) { [_lock unlock]; return; }
    NVGateStatus status = nv_gate_permission(&_gate, epoch, NVNow(), granted, scopeValid);
    [_lock unlock];
    if (status != NV_GATE_OK) {
        [self endIfEpoch:epoch message:scopeValid ? @"未获得麦克风授权，未录音" : @"输入位置已改变，未录音"];
        return;
    }
    NVCallbackContext *context = [NVCallbackContext new]; context.owner = self; context.epoch = epoch;
    void *opaque = (__bridge_retained void *)context;
    uint64_t session = nv_transport_start(NVReceive, opaque);
    if (!session) { id released = (__bridge_transfer id)opaque; (void)released; [self endIfEpoch:epoch message:@"识别组件忙或尚未就绪"]; return; }
    [_lock lock];
    BOOL current = _resourceEpoch == epoch && _gate.epoch == epoch && _gate.phase == NV_GATE_RECORDING;
    if (current) _session = session;
    [_lock unlock];
    if (!current) { nv_transport_cancel(session); return; }
    NVCapture *capture = [NVCapture new]; _capture = capture;
    __weak NVController *weak = self;
    _startingCapture = YES;
    BOOL started = NO;
    @try { started = [capture startPCM:^BOOL(const int16_t *samples, NSUInteger count) {
        NVController *owner = weak; if (!owner || count > UINT32_MAX) return NO;
        [owner->_lock lock];
        BOOL accept = NO; int accepted = -1;
        @try {
            // PCM may reject a deadline, but only main/controller revokes the epoch.
            accept = owner->_resourceEpoch == epoch && owner->_session == session &&
                owner->_gate.epoch == epoch && owner->_gate.phase == NV_GATE_RECORDING &&
                !nv_gate_due(NVNow(), owner->_gate.record_deadline_ms) &&
                nv_gate_push(&owner->_gate, epoch, samples, (uint32_t)count) == NV_GATE_OK;
            accepted = accept ? nv_transport_push(session, samples, count) : -1;
        } @finally { [owner->_lock unlock]; }
        return accept && accepted == 0;
    } error:^(NSString *reason) { [weak endIfEpoch:epoch message:reason]; }];
    } @finally { _startingCapture = NO; }
    if (!started || [self resourceEpoch] != epoch || _capture != capture || ![scope isCurrent]) {
        [capture cancel]; [self endIfEpoch:epoch message:@"当前 App 无法原地录音，已停止"]; return;
    }
    [_action setTitle:@"结束" forState:UIControlStateNormal];
    if ([self resourceEpoch] != epoch) return;
    _status.text = @"正在录音\n仅发送本次声音";
    if ([self resourceEpoch] != epoch) return;
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *timer) {
        NVController *owner = weak; if (!owner || [owner resourceEpoch] != epoch) { [timer invalidate]; return; }
        if (![owner->_scope isCurrent]) { [owner endIfEpoch:epoch message:@"输入目标改变，已取消"]; return; }
        [owner->_lock lock];
        NVGateStatus s = nv_gate_tick(&owner->_gate, epoch, NVNow());
        [owner->_lock unlock];
        if (s != NV_GATE_OK) [owner endIfEpoch:epoch message:@"等待超时，已取消"];
    }];
}
- (void)finish {
    if (_stopping || [self phase] != NV_GATE_RECORDING) return;
    uint64_t epoch = [self resourceEpoch];
    NVCapture *capture = _capture; NVInputScope *scope = _scope;
    _stopping = YES; _action.enabled = NO;
    if ([self resourceEpoch] != epoch) return;
    _status.text = @"正在结束录音";
    if ([self resourceEpoch] != epoch) return;
    __weak NVController *weak = self;
    [capture finish:^(BOOL drained) {
        NVController *owner = weak;
        if (!owner || [owner resourceEpoch] != epoch || owner->_capture != capture) return;
        if (!drained) { [owner endIfEpoch:epoch message:@"录音处理失败，未发送结束请求"]; return; }
        BOOL valid = [scope isCurrent];
        [owner->_lock lock];
        if (owner->_resourceEpoch != epoch) { [owner->_lock unlock]; return; }
        NVGateStatus status = nv_gate_finish(&owner->_gate, epoch, NVNow(), valid);
        uint64_t session = owner->_session;
        [owner->_lock unlock];
        if (status != NV_GATE_OK) {
            [owner endIfEpoch:epoch message:@"输入已改变或录音超时，已取消"]; return;
        }
        if (!session || nv_transport_finish(session) != 0) {
            [owner endIfEpoch:epoch message:@"语音结束失败，已取消"]; return;
        }
        if ([owner resourceEpoch] == epoch) owner->_status.text = @"等待最终结果";
    }];
}
- (void)transportEvent:(int)kind text:(NSString *)text epoch:(uint64_t)epoch {
    NSAssert(NSThread.isMainThread, @"transport UI on main");
    if ([self resourceEpoch] != epoch || [self epoch] != epoch) return;
    NVInputScope *scope = _scope;
    if (kind == 1) {
        BOOL valid = [scope isCurrent] && text.length > 0 && text.length <= 8192;
        [_lock lock];
        if (_resourceEpoch != epoch) { [_lock unlock]; return; }
        NVGateStatus status = nv_gate_commit(&_gate, epoch, NVNow(), valid, NV_GATE_COMMIT_FINAL);
        [_lock unlock];
        BOOL inserted = status == NV_GATE_OK && [scope insertFinalText:text];
        [self endIfEpoch:epoch message:inserted ? @"已提交本次文字" : @"输入已改变或结果无效，未填入"];
    } else if (kind == 2) { [self endIfEpoch:epoch message:@"语音识别失败，未填入文字"]; }
    else if (kind == 3) { [self endIfEpoch:epoch message:@"识别连接已结束"]; }
}
@end
