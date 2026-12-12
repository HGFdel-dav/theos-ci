#!/usr/bin/env python3
"""Source contracts + rejected source mutants, NOT Objective-C execution.
Run directly with PYTHONDONTWRITEBYTECODE=1; stdlib only, no build/network/audio.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
CAP = (ROOT / 'Sources/NVCapture.m').read_text()
CTRL = (ROOT / 'Sources/NVController.m').read_text()
HEADER = (ROOT / 'Sources/NVCapture.h').read_text()


def body(source, signature):
    """Extract a definition, balancing braces while ignoring literals/comments."""
    start = source.index(signature + ' {') + len(signature) + 1
    masked = re.sub(r'@?"(?:\\.|[^"\\])*"|//[^\n]*|/\*.*?\*/',
                    lambda m: ' ' * len(m[0]), source, flags=re.S)
    depth = 0
    for i in range(start, len(source)):
        if masked[i] == '{':
            depth += 1
        elif masked[i] == '}':
            depth -= 1
            if not depth:
                return source[start:i + 1]
    raise AssertionError('unbalanced definition: ' + signature)


def contracts(cap=CAP, ctrl=CTRL):
    errors = []

    def need(ok, code):
        if not ok:
            errors.append(code)

    def ordered(text, *tokens):
        cursor = 0
        for token in tokens:
            position = text.find(token, cursor)
            if position < 0:
                return False
            cursor = position + len(token)
        return True

    setup = body(cap, '- (BOOL)startPCM:(BOOL (^)(const int16_t *, NSUInteger))pcm error:(void (^)(NSString *))failure')
    stop = body(cap, '- (void)stopHardware')
    drain = body(cap, '- (void)finish:(void (^)(BOOL drained))completion')
    capture_header = HEADER
    cancel = body(cap, '- (void)cancel')
    tap = setup.split('[node installTapOnBus:', 1)[1].split('_tapInstalled = YES;', 1)[0]
    tapped = body(ctrl, '- (void)tapped')
    begin = body(ctrl, '- (void)beginGranted:(BOOL)granted epoch:(uint64_t)epoch')
    end = body(ctrl, '- (void)endIfEpoch:(uint64_t)expectedEpoch message:(NSString *)message')
    finish = body(ctrl, '- (void)finish')
    event = body(ctrl, '- (void)transportEvent:(int)kind text:(NSString *)text epoch:(uint64_t)epoch')
    pcm = begin.split('startPCM:^BOOL', 1)[1].split('} error:', 1)[0]
    timer = begin.split('scheduledTimerWithTimeInterval:', 1)[1]
    need('finish:(void (^)(BOOL drained))completion' in capture_header and
         'completion(NO)' in drain and 'completion(drained)' in drain and
         'drained = ![self isAborted]' in drain, 'capture_finish_reports_drain_result')
    need(ordered(finish, 'if (!drained)', 'nv_gate_finish', 'nv_transport_finish(session) != 0') and
         '未发送结束请求' in finish, 'capture_failure_never_finishes_transport')
    need('accepted == 0' in pcm and ': -1' in pcm and
         'nv_transport_finish(session) != 0' in finish, 'ffi_zero_success')
    need('!nv_gate_due(NVNow(), owner->_gate.record_deadline_ms)' in pcm and
         all(t not in pcm for t in ['nv_gate_tick(', 'nv_gate_invalidate(', 'endIfEpoch:']),
         'pcm_never_revokes_epoch')
    need('owner->_resourceEpoch == epoch' in pcm and 'owner->_session == session' in pcm,
         'pcm_epoch_session')
    need('@finally { [owner->_lock unlock]; }' in pcm, 'pcm_exception_unlock')
    need('nv_gate_tick(' in timer and
         'if (s != NV_GATE_OK) [owner endIfEpoch:epoch' in timer and
         '[owner end:' not in timer, 'timeout_scoped_cleanup')
    need('expectedEpoch == 0 || _resourceEpoch != expectedEpoch' in end and
         '_gate.epoch != expectedEpoch' not in end and
         '_gate.phase == NV_GATE_IDLE' not in end, 'resource_epoch_cleanup')
    need(ordered(end, '_capture = nil', '_scope = nil', '_timer = nil', '[timer invalidate]', '[capture cancel]', 'nv_transport_cancel(session)') and
         '[_capture cancel]' not in end and '[_timer invalidate]' not in end,
         'detach_before_reentry')
    need('isCleanupEpoch:cleanupEpoch' in end and '_cleanupDepth++' in end and
         '@finally { _cleanupDepth--; }' in end and
         'if (_cleanupDepth || _startingCapture) return;' in tapped,
         'cleanup_new_round_guard')
    need('[capture cancel]' in end and 'nv_transport_cancel(session)' in end and
         'nv_transport_finish' not in end and 'end:YES' not in cancel and
         '[self stopHardware]' in cancel, 'cancel_never_finishes')
    need(all(t in finish for t in ['NVCapture *capture = _capture', 'NVInputScope *scope = _scope',
         '[owner resourceEpoch] != epoch', 'owner->_capture != capture']) and
         '[owner end:' not in finish, 'finish_old_round')
    need('NVInputScope *scope = _scope' in event and '[scope insertFinalText:text]' in event and
         'endIfEpoch:epoch message:inserted' in event and '[self end:' not in event,
         'commit_reentry_old_round')
    need(ordered(stop, '_engine = nil', '_tapInstalled = NO', '_activated = NO',
                 '_categoryChanged = NO', '[engine stop]'), 'hardware_detach_first')
    need('if (restoreCategory && category && mode)' in stop and
         'if (activated) [session setActive:NO' in stop and
         'if (activated) {' not in stop, 'inactive_category_restore')
    need('if (_settingUp) return;' in stop and
         ordered(setup, '_settingUp = YES', '_categoryChanged = YES', 'setCategory:',
                 '[self isAborted]) break;', 'setActive:YES') and
         ordered(setup, '_tapInstalled = YES', 'if ([self isAborted]) break;', '[_engine prepare]',
                 'if ([self isAborted]) break;', 'startAndReturnError:') and
         '@finally' in setup and '_settingUp = NO' in setup and
         'if (!started || [self isAborted])' in setup, 'setup_cancel_checkpoints')
    need('_startingCapture = YES;' in begin and '@finally { _startingCapture = NO; }' in begin,
         'setup_stack_blocks_new_round')
    need('_started || [self isAborted]' in setup and
         'recordPermission != AVAudioSessionRecordPermissionGranted' in setup, 'capture_granted_single_use')
    need('dispatch_group_enter(owner->_inflight)' in tap and
         '@finally { [owner leaveFrame]; }' in tap and
         '@finally { if (!handedOff) [owner leaveFrame]; }' in tap and
         tap.count('[owner leaveFrame]') == 2 and
         cap.count('dispatch_group_leave(') == 1, 'exact_group_leave')
    need('@catch (NSException *exception) { [owner fail:@"音频转换异常，已取消"]; }' in tap and
         '@catch (NSException *exception) { [owner fail:@"录音缓冲区异常，已取消"]; }' in tap,
         'exceptions_fail_closed')
    need(ordered(tap, 'frameLength = buffer.frameLength;', '[owner->_lock lock]') and
         'buffer.frameLength <= 8192' not in tap, 'no_throwing_getter_under_tap_lock')
    need('dispatch_group_wait' not in cap and 'dispatch_sync' not in cap and
         ordered(drain, '[self stopHardware]', 'dispatch_group_notify(_inflight', 'dispatch_async(self->_queue', 'end:YES', 'drained = ![self isAborted]') and
         'completion(NO)' in drain and 'dispatch_async(dispatch_get_main_queue(), ^{ completion(drained); });' in drain,
         'async_drain_no_deadlock')
    auth = tapped.split('if (audio.recordPermission == AVAudioSessionRecordPermissionUndetermined)', 1)[1].split('if (audio.recordPermission !=', 1)[0]
    consent = tapped.split('if (!_consented)', 1)[1].split('_consented = NO; // One consent', 1)[0]
    consent_message = 'message:@"会通过非官方协议连接腾讯微信语音识别服务；会发送本次录音及协议所需的临时设备/会话标识和客户端兼容字段，不读取或发送输入框历史。接口可能变化或失效；识别结果仅回填本次普通文本光标。是否同意下一次手动开始？"'
    need(consent_message in tapped, 'consent_data_scope_disclosure')
    for text, code in [(auth, 'first_permission_no_autostart'), (consent, 'consent_no_autostart')]:
        need(all(t not in text for t in ['beginGranted:', 'nv_transport_', 'startPCM:', 'nv_gate_begin(', 'NVInputScope capture']) and
             'return;' in text, code)
    need('_requestingPermission || _confirming' in tapped and
         ordered(tapped, 'AVAudioSessionRecordPermissionGranted', 'if (!_consented)',
                 '_consented = NO; // One consent', 'NVInputScope capture', 'nv_gate_begin(') and
         'AVAudioSession.sharedInstance.recordPermission == AVAudioSessionRecordPermissionGranted' in begin,
         'manual_granted_start_only')
    for selector in ['applicationResigned:', 'audioInterruption:', 'audioRouteChanged:']:
        notify = body(ctrl, '- (void)' + selector + '(NSNotification *)notification')
        need('dispatch_async(dispatch_get_main_queue()' in notify and
             'uint64_t epoch = [self resourceEpoch]' in notify and
             '[self resourceEpoch] == epoch' in notify and 'endIfEpoch:epoch' in notify,
             'notification_main_epoch_' + selector)
    route = body(ctrl, '- (void)audioRouteChanged:(NSNotification *)notification')
    interrupt = body(ctrl, '- (void)audioInterruption:(NSNotification *)notification')
    need('AVAudioSessionRouteChangeReasonCategoryChange' in route and
         'AVAudioSessionInterruptionTypeBegan' in interrupt and
         '音频设备变化，已取消' in route, 'external_audio_not_blanket_suppressed')
    private = ctrl.split('@interface NVController ()', 1)[1].split('@end', 1)[0]
    for name in ['epoch', 'resourceEpoch', 'phase', 'isCleanupEpoch:', 'window', 'buildPanel',
                 'keyboard:', 'hidden:', 'tapped', 'cancelTapped', 'end:', 'beginGranted:',
                 'finish', 'transportEvent:', 'endIfEpoch:', 'applicationResigned:',
                 'audioInterruption:', 'audioRouteChanged:']:
        need(re.search(r'- \([^\n]+\)' + re.escape(name), private) is not None,
             'private_declaration_' + name)
    return errors


class SourceContracts(unittest.TestCase):
    def test_current_sources(self):
        self.assertEqual(contracts(), [])
        self.assertIn('single-use', HEADER)

    def reject(self, code, old, new, capture=False):
        source = CAP if capture else CTRL
        self.assertIn(old, source, 'mutation anchor must exist')
        mutant = source.replace(old, new, 1)
        failures = contracts(cap=mutant) if capture else contracts(ctrl=mutant)
        self.assertIn(code, failures)

    def test_reject_reversed_ffi(self):
        self.reject('ffi_zero_success', 'accepted == 0', 'accepted != 0')

    def test_reject_pcm_epoch_invalidation(self):
        self.reject('pcm_never_revokes_epoch',
                    '!nv_gate_due(NVNow(), owner->_gate.record_deadline_ms)',
                    'nv_gate_tick(&owner->_gate, epoch, NVNow()) == NV_GATE_OK')

    def test_reject_pcm_exception_deadlock(self):
        self.reject('pcm_exception_unlock', '@finally { [owner->_lock unlock]; }',
                    '@finally { }')

    def test_reject_timeout_no_cleanup(self):
        self.reject('timeout_scoped_cleanup',
                    'if (s != NV_GATE_OK) [owner endIfEpoch:epoch',
                    'if (s != NV_GATE_OK) [owner endIfEpoch:0')

    def test_reject_gate_only_cleanup(self):
        self.reject('resource_epoch_cleanup', '_resourceEpoch != expectedEpoch',
                    '_gate.epoch != expectedEpoch')

    def test_reject_old_capture_ivar_cleanup(self):
        self.reject('detach_before_reentry', '[capture cancel];\n        if (session)',
                    '[_capture cancel];\n        if (session)')

    def test_reject_new_round_during_cleanup(self):
        self.reject('cleanup_new_round_guard',
                    'if (_cleanupDepth || _startingCapture) return;',
                    'if (_startingCapture) return;')

    def test_reject_cancel_to_finish(self):
        self.reject('cancel_never_finishes',
                    'if (session) nv_transport_cancel(session);',
                    'if (session) nv_transport_finish(session);')

    def test_reject_finish_old_round(self):
        self.reject('finish_old_round', 'owner->_capture != capture',
                    'owner->_capture == nil')

    def test_reject_commit_reentry_unconditional_end(self):
        self.reject('commit_reentry_old_round',
                    '[self endIfEpoch:epoch message:inserted', '[self end:inserted')

    def test_reject_capture_failure_must_not_finish_transport(self):
        self.reject('capture_failure_never_finishes_transport',
                    'if (!drained) { [owner endIfEpoch:epoch',
                    'if (drained) { [owner endIfEpoch:epoch')

    def test_reject_finish_success_checked(self):
        self.reject('ffi_zero_success', 'nv_transport_finish(session) != 0',
                    'nv_transport_finish(session) == 0')

    def test_reject_late_hardware_flag(self):
        self.reject('hardware_detach_first',
                    'BOOL activated = _activated; _activated = NO;',
                    'BOOL activated = _activated;', capture=True)

    def test_reject_inactive_restore_lost(self):
        self.reject('inactive_category_restore',
                    'if (restoreCategory && category && mode)',
                    'if (activated && restoreCategory && category && mode)', capture=True)

    def test_reject_start_after_cancel(self):
        self.reject('setup_cancel_checkpoints',
                    '[_engine prepare];\n            if ([self isAborted]) break;',
                    '[_engine prepare];', capture=True)

    def test_reject_new_round_before_setup_unwinds(self):
        self.reject('setup_stack_blocks_new_round',
                    '@finally { _startingCapture = NO; }',
                    '@finally { /* no release */ }')

    def test_reject_missing_converter_leave(self):
        self.reject('exact_group_leave', '@finally { [owner leaveFrame]; }',
                    '@finally { }', capture=True)

    def test_reject_double_copy_leave(self):
        self.reject('exact_group_leave',
                    '@finally { if (!handedOff) [owner leaveFrame]; }',
                    '@finally { [owner leaveFrame]; }', capture=True)

    def test_reject_swallowed_conversion_exception(self):
        self.reject('exceptions_fail_closed',
                    '@catch (NSException *exception) { [owner fail:@"音频转换异常，已取消"]; }',
                    '@catch (NSException *exception) { }', capture=True)

    def test_reject_sync_group_wait(self):
        self.reject('async_drain_no_deadlock',
                    'dispatch_group_notify(_inflight, dispatch_get_main_queue(), ^{',
                    'dispatch_group_wait(_inflight, DISPATCH_TIME_FOREVER);\n'
                    '    dispatch_group_notify(_inflight, dispatch_get_main_queue(), ^{', capture=True)

    def test_reject_first_authorization_auto_start(self):
        self.reject('first_permission_no_autostart',
                    'owner->_requestingPermission = NO;',
                    'owner->_requestingPermission = NO; [owner beginGranted:granted epoch:1];')

    def test_reject_consent_alert_auto_start(self):
        self.reject('consent_no_autostart',
                    'owner->_confirming = NO; owner->_consented = YES;',
                    'owner->_confirming = NO; owner->_consented = YES; [owner tapped]; nv_transport_start(0, 0);')

    def test_reject_permission_bypass(self):
        self.reject('capture_granted_single_use',
                    'session.recordPermission != AVAudioSessionRecordPermissionGranted',
                    'NO', capture=True)

    def test_reject_old_notification(self):
        self.reject('notification_main_epoch_audioInterruption:',
                    'if (epoch && [self resourceEpoch] == epoch)\n            [self endIfEpoch:epoch message:@"录音被系统中断',
                    'if (epoch)\n            [self endIfEpoch:epoch message:@"录音被系统中断')

    def test_reject_missing_private_declaration(self):
        self.reject('private_declaration_beginGranted:',
                    '- (void)beginGranted:(BOOL)granted epoch:(uint64_t)epoch;\n', '')


if __name__ == '__main__':
    unittest.main(verbosity=2)
