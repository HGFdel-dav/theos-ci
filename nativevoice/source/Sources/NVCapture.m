#import "NVCapture.h"
#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#import <math.h>
#import <string.h>

@interface NVCapture () {
    AVAudioEngine *_engine;
    AVAudioConverter *_converter;
    AVAudioFormat *_destination;
    dispatch_queue_t _queue;
    NSLock *_lock;
    BOOL _accepting, _aborted, _activated, _tapInstalled, _finishing;
    BOOL _started, _settingUp, _categoryChanged;
    dispatch_group_t _inflight;
    NSUInteger _queued;
    uint64_t _samples;
    BOOL (^_pcm)(const int16_t *, NSUInteger);
    void (^_failure)(NSString *);
    NSString *_oldCategory, *_oldMode;
    AVAudioSessionCategoryOptions _oldOptions;
}
- (BOOL)isAborted;
- (void)fail:(NSString *)reason;
- (BOOL)emit:(AVAudioPCMBuffer *)buffer;
- (void)convert:(AVAudioPCMBuffer *)source end:(BOOL)end;
- (void)leaveFrame;
- (void)stopHardware;
@end

@implementation NVCapture
- (instancetype)init {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("com.local.nativevoice.pcm", DISPATCH_QUEUE_SERIAL);
        _lock = [NSLock new];
        _inflight = dispatch_group_create();
    }
    return self;
}
- (BOOL)isAborted {
    [_lock lock]; BOOL aborted = _aborted; [_lock unlock]; return aborted;
}
- (void)fail:(NSString *)reason {
    [_lock lock];
    BOOL first = !_aborted;
    _aborted = YES; _accepting = NO;
    void (^callback)(NSString *) = _failure;
    [_lock unlock];
    if (first && callback) dispatch_async(dispatch_get_main_queue(), ^{ callback(reason); });
}
- (BOOL)emit:(AVAudioPCMBuffer *)buffer {
    NSUInteger count = buffer.frameLength;
    if (!count) return YES;
    [_lock lock];
    BOOL valid = !_aborted && _samples + count <= 16000ULL * 60;
    if (valid) _samples += count;
    BOOL (^sink)(const int16_t *, NSUInteger) = _pcm;
    [_lock unlock];
    if (!valid || !buffer.int16ChannelData || !sink || !sink(buffer.int16ChannelData[0], count)) {
        [self fail:@"录音已达上限或识别发送繁忙，已取消"]; return NO;
    }
    return YES;
}
- (void)convert:(AVAudioPCMBuffer *)source end:(BOOL)end {
    __block BOOL supplied = NO;
    // Drain every output and the EOS tail, but never spin on a broken converter.
    for (NSUInteger step = 0; step < 8; step++) {
        [_lock lock]; BOOL cancelled = _aborted; [_lock unlock];
        if (cancelled) return;
        double ratio = end ? 1 : 16000.0 / source.format.sampleRate;
        AVAudioFrameCount capacity = end ? 1024 : (AVAudioFrameCount)ceil(source.frameLength * ratio) + 64;
        AVAudioPCMBuffer *output = [[AVAudioPCMBuffer alloc] initWithPCMFormat:_destination frameCapacity:capacity];
        if (!output) { [self fail:@"音频转换缓冲区分配失败"]; return; }
        NSError *error = nil;
        AVAudioConverterOutputStatus status = [_converter convertToBuffer:output error:&error
            withInputFromBlock:^AVAudioBuffer *(AVAudioPacketCount count, AVAudioConverterInputStatus *state) {
                if (end) { *state = AVAudioConverterInputStatus_EndOfStream; return nil; }
                if (!supplied) { supplied = YES; *state = AVAudioConverterInputStatus_HaveData; return source; }
                *state = AVAudioConverterInputStatus_NoDataNow; return nil;
            }];
        if (error || status == AVAudioConverterOutputStatus_Error) { [self fail:@"音频格式转换失败，已取消"]; return; }
        if (![self emit:output]) return;
        if (status == AVAudioConverterOutputStatus_EndOfStream || (!end && status == AVAudioConverterOutputStatus_InputRanDry)) return;
        if (!output.frameLength && status == AVAudioConverterOutputStatus_HaveData) break;
    }
    [self fail:@"音频转换未正常结束，已取消"];
}
- (void)leaveFrame {
    [_lock lock]; _queued--; [_lock unlock];
    dispatch_group_leave(_inflight);
}
- (BOOL)startPCM:(BOOL (^)(const int16_t *, NSUInteger))pcm error:(void (^)(NSString *))failure {
    NSAssert(NSThread.isMainThread, @"capture setup requires main thread");
    AVAudioSession *session = AVAudioSession.sharedInstance;
    if (_started || [self isAborted] || UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        session.recordPermission != AVAudioSessionRecordPermissionGranted) return NO;
    _started = YES; _settingUp = YES;
    _pcm = [pcm copy]; _failure = [failure copy];
    BOOL started = NO;
    @try {
        _oldCategory = session.category; _oldMode = session.mode; _oldOptions = session.categoryOptions;
        do {
            if ([self isAborted]) break;
            NSError *error = nil;
            // A synchronous cancel during an AV call is deferred until setup unwinds.
            // Mark restoration before setCategory: even a failed/inactive setup restores it.
            _categoryChanged = YES;
            if (![session setCategory:AVAudioSessionCategoryPlayAndRecord mode:AVAudioSessionModeDefault options:0 error:&error] || [self isAborted]) break;
            BOOL active = [session setActive:YES error:&error];
            _activated = active;
            if (!active || [self isAborted]) break;
            _engine = [AVAudioEngine new];
            if ([self isAborted] || !_engine) break;
            AVAudioInputNode *node = _engine.inputNode;
            if ([self isAborted]) break;
            AVAudioFormat *format = [node outputFormatForBus:0];
            if ([self isAborted] || !format.channelCount || format.sampleRate < 8000 || format.sampleRate > 192000) break;
            _destination = [[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatInt16 sampleRate:16000 channels:1 interleaved:NO];
            _converter = [[AVAudioConverter alloc] initFromFormat:format toFormat:_destination];
            if ([self isAborted] || !_converter) break;
            [_lock lock]; _accepting = !_aborted; [_lock unlock];
            __weak NVCapture *weakSelf = self;
            [node installTapOnBus:0 bufferSize:1024 format:format block:^(AVAudioPCMBuffer *buffer, AVAudioTime *time) {
                NVCapture *owner = weakSelf; if (!owner) return;
                AVAudioFrameCount frameLength = 0;
                @try { frameLength = buffer.frameLength; }
                @catch (NSException *exception) { [owner fail:@"录音帧异常，已取消"]; return; }
                [owner->_lock lock];
                BOOL accept = owner->_accepting && !owner->_aborted && owner->_queued < 8 && frameLength <= 8192;
                BOOL overloaded = owner->_accepting && !owner->_aborted && !accept;
                if (accept) { owner->_queued++; dispatch_group_enter(owner->_inflight); }
                [owner->_lock unlock];
                if (!accept) { if (overloaded) [owner fail:@"录音处理繁忙，已取消"]; return; }
                BOOL handedOff = NO;
                @try {
                    AVAudioPCMBuffer *copy = [[AVAudioPCMBuffer alloc] initWithPCMFormat:buffer.format frameCapacity:buffer.frameLength];
                    if (!copy) { [owner fail:@"录音缓冲区分配失败，已取消"]; return; }
                    copy.frameLength = buffer.frameLength;
                    const AudioBufferList *src = buffer.audioBufferList;
                    AudioBufferList *dst = copy.mutableAudioBufferList;
                    if (!src || !dst || src->mNumberBuffers != dst->mNumberBuffers) {
                        [owner fail:@"录音缓冲区格式异常，已取消"]; return;
                    }
                    for (UInt32 i = 0; i < src->mNumberBuffers; i++) {
                        if (src->mBuffers[i].mDataByteSize > dst->mBuffers[i].mDataByteSize ||
                            (src->mBuffers[i].mDataByteSize && (!src->mBuffers[i].mData || !dst->mBuffers[i].mData))) {
                            [owner fail:@"录音缓冲区超限或缺失，已取消"]; return;
                        }
                        if (src->mBuffers[i].mDataByteSize)
                            memcpy(dst->mBuffers[i].mData, src->mBuffers[i].mData, src->mBuffers[i].mDataByteSize);
                    }
                    dispatch_async(owner->_queue, ^{
                        @try { [owner convert:copy end:NO]; }
                        @catch (NSException *exception) { [owner fail:@"音频转换异常，已取消"]; }
                        @finally { [owner leaveFrame]; }
                    });
                    handedOff = YES;
                } @catch (NSException *exception) { [owner fail:@"录音缓冲区异常，已取消"]; }
                @finally { if (!handedOff) [owner leaveFrame]; }
            }];
            _tapInstalled = YES;
            if ([self isAborted]) break;
            [_engine prepare];
            if ([self isAborted]) break;
            started = [_engine startAndReturnError:&error];
        } while (NO);
    } @catch (NSException *exception) { [self fail:@"录音设置异常，已取消"]; }
    @finally {
        _settingUp = NO;
        if (!started || [self isAborted]) { started = NO; [self cancel]; }
    }
    return started;
}
- (void)stopHardware {
    NSAssert(NSThread.isMainThread, @"capture cleanup requires main thread");
    [_lock lock]; _accepting = NO; [_lock unlock];
    if (_settingUp) return; // startPCM's finally performs the deferred cleanup.
    AVAudioEngine *engine = _engine; _engine = nil;
    BOOL tapInstalled = _tapInstalled; _tapInstalled = NO;
    BOOL activated = _activated; _activated = NO;
    BOOL restoreCategory = _categoryChanged; _categoryChanged = NO;
    NSString *category = _oldCategory, *mode = _oldMode;
    AVAudioSessionCategoryOptions options = _oldOptions;
    if (!engine && !tapInstalled && !activated && !restoreCategory) return;
    // All owned hardware flags are detached BEFORE any reentrant AV operation.
    @try {
        @try { [engine stop]; }
        @finally {
            @try { if (tapInstalled) [engine.inputNode removeTapOnBus:0]; }
            @finally {
                AVAudioSession *session = AVAudioSession.sharedInstance;
                @try {
                    if (activated) [session setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
                } @finally {
                    if (restoreCategory && category && mode) [session setCategory:category mode:mode options:options error:nil];
                }
            }
        }
    } @catch (NSException *exception) { [self fail:@"录音硬件清理异常，已取消"]; }
}
- (void)finish:(void (^)(BOOL drained))completion {
    NSAssert(NSThread.isMainThread, @"capture finish requires main thread");
    if (_settingUp) { [self cancel]; dispatch_async(dispatch_get_main_queue(), ^{ completion(NO); }); return; }
    [_lock lock];
    if (_finishing || _aborted) { [_lock unlock]; dispatch_async(dispatch_get_main_queue(), ^{ completion(NO); }); return; }
    _finishing = YES;
    [_lock unlock];
    [self stopHardware];
    dispatch_group_notify(_inflight, dispatch_get_main_queue(), ^{
        if ([self isAborted]) { completion(NO); return; }
        dispatch_async(self->_queue, ^{
            BOOL drained = NO;
            @try {
                if (![self isAborted]) {
                    AVAudioPCMBuffer *empty = [[AVAudioPCMBuffer alloc] initWithPCMFormat:self->_destination frameCapacity:1];
                    if (!empty) [self fail:@"录音结束缓冲区分配失败"];
                    else [self convert:empty end:YES];
                }
                drained = ![self isAborted];
            } @catch (NSException *exception) { [self fail:@"录音结束转换异常，已取消"]; }
            @finally { drained = drained && ![self isAborted]; }
            dispatch_async(dispatch_get_main_queue(), ^{ completion(drained); });
        });
    });
}
- (void)cancel {
    [_lock lock]; _aborted = YES; _accepting = NO; [_lock unlock];
    [self stopHardware];
}
@end
