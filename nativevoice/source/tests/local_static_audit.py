#!/usr/bin/env python3
"""Static source-scope checks only; never builds or contacts a service."""
from pathlib import Path
import hashlib, json, plistlib, re, shutil, sys, tomllib
ROOT = Path(__file__).resolve().parents[1]
errors=[]; notes=[]
def need(ok,msg):
    if not ok: errors.append(msg)
meta=json.loads((ROOT/'tweak.json').read_text())
pl=plistlib.loads((ROOT/'LocalNativeVoice.plist').read_bytes())
need(pl['Filter']['Bundles']==['com.apple.mobilenotes'],'injection filter must remain Notes-only')
hook=(ROOT/'Hooks/LocalNativeVoiceMain.xm').read_text()
need('%hook UIApplication' in hook and '- (void)sendEvent:' in hook,'expected scoped UIApplication event hook')
need('SpringBoard' not in hook and 'com.apple.mobilenotes' in hook,'no SpringBoard or broad target hook')
mk=(ROOT/'Makefile').read_text()
for f in ['Hooks/LocalNativeVoiceMain.xm','Sources/NVCapture.m','Sources/NVInputScope.m','Sources/NVController.m']:
    need(f in mk,'missing intended Theos source '+f)
for f in ['Sources/LocalNativeVoiceConfig.m','Sources/LocalNativeVoicePreferences.h','Sources/LocalNativeVoicePaths.h']:
    need(not (ROOT/f).exists(),'unused preference/migration template remains: '+f)
cap=(ROOT/'Sources/NVCapture.m').read_text(); ctrl=(ROOT/'Sources/NVController.m').read_text(); scope=(ROOT/'Sources/NVInputScope.m').read_text()
need('session.recordPermission' in cap and 'AVAudioSessionRecordPermissionGranted' in cap,'capture must require granted permission')
need('requestRecordPermission' in ctrl and 'NSMicrophoneUsageDescription' in ctrl,'permission + host usage declaration gate missing')
need('nv_transport_push(session, samples, count)' in ctrl and 'accepted == 0' in ctrl,'push C ABI success convention must be checked')
need('nv_transport_finish(session) != 0' in ctrl,'finish C ABI success convention must be checked')
need('endIfEpoch:' in ctrl and '_gate.epoch != epoch' in ctrl,'async cleanup must be epoch-scoped')
need('dispatch_group_enter(owner->_inflight)' in cap and 'dispatch_group_notify(_inflight' in cap,'accepted tap buffers must drain before EOS')
need('UITextViewTextDidChangeSelectionNotification' not in scope,'do not use non-declared iOS 15.5 notification')
need('NSTextStorageDidProcessEditingNotification' in scope,'text-storage edits must invalidate the captured target')
need('objc_setAssociatedObject' in scope and 'objc_getAssociatedObject' in scope,'target association must reach captured scope invalidation')
need('isSecureTextEntry' in scope and 'insertText:text' in scope,'secure field exclusion and public text insertion required')
# Verify edit hooks against the fixed iOS 15.5 public headers, not a guessed selector list.
reference=ROOT.parent/'reference'
text_view_api=(reference/'UITextView-15.5.h').read_text()
text_input_api=(reference/'UITextInput-15.5.h').read_text()
text_field_api=(reference/'UITextField-15.5.h').read_text()
need('NSString *text;' in text_view_api and 'NSAttributedString *attributedText' in text_view_api and 'selectedRange' in text_view_api,'UITextView edit properties must exist in fixed 15.5 headers')
need('selectedTextRange' in text_input_api and 'insertText:' in text_input_api and 'deleteBackward' in text_input_api and 'replaceRange:' in text_input_api and 'setMarkedText:' in text_input_api and 'unmarkText' in text_input_api,'UITextInput mutators must exist in fixed 15.5 header')
need('NSString               *text' in text_field_api and 'NSAttributedString     *attributedText' in text_field_api,'UITextField edit properties must exist in fixed 15.5 header')
edit_hook=(ROOT/'Hooks/LocalNativeVoiceMain.xm').read_text()
for selector in ['setText:', 'setAttributedText:', 'setSelectedTextRange:', 'setSelectedRange:', 'insertText:', 'deleteBackward', 'replaceRange:', 'setMarkedText:', 'unmarkText']:
    need(selector in edit_hook,'missing sticky invalidation hook '+selector)
need(edit_hook.count('%orig;') == 18,'every scoped keyboard/editor hook must forward the original call')
need(edit_hook.count('[NVInputScope invalidateTarget:self]') == 17,'all 17 public editor mutators must invalidate only the active scope')
need(edit_hook.index('if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.mobilenotes"]) return;') < edit_hook.index('%init(NVNotesOnly);'),'Notes allowlist must precede all hook activation')
need('NSMicrophoneUsageDescription' not in (ROOT/'LocalNativeVoice.plist').read_text(),'must not rewrite host app permissions')
for p in [ROOT/'Sources/NVCapture.m',ROOT/'Sources/NVInputScope.m',ROOT/'Sources/NVController.m']:
    text=p.read_text()
    for token in ['NSUserDefaults','writeToFile','CFPreferencesSetAppValue','task_for_pid','/var/mobile/Library/Preferences']:
        need(token not in text,f'forbidden persistence/privilege token in {p.name}: {token}')
cargo=tomllib.loads((ROOT/'Transport/Cargo.toml').read_text())
rustls=cargo['dependencies'].get('rustls', {})
need(rustls.get('version') == '=0.23.45' and rustls.get('default-features') is False and
     set(rustls.get('features', [])) == {'std','ring'},
     'TLS provider candidate must explicitly select the pinned rustls ring provider')
need(cargo['lib']['crate-type']==['staticlib','rlib'],'transport must export staticlib')
rust='\n'.join(p.read_text() for p in (ROOT/'Transport/src').glob('*.rs'))
for symbol in ['nv_transport_start','nv_transport_push','nv_transport_finish','nv_transport_cancel']:
    need(symbol in rust,'missing transport ABI '+symbol)
need('audiopus_sys' in (ROOT/'Transport/Cargo.toml').read_text(),'Opus encoder dependency missing')
need('cancelled' in rust and 'AbortHandle' in rust and 'CloseGuard' in rust,'transport cancellation/lifetime guards missing')
for token in ['std::fs','File::create','write_all','println!','eprintln!']:
    need(token not in rust,'transport runtime includes local write/log path: '+token)
for manifest in ['SOURCES.json','API-SOURCES.json']:
    doc=json.loads((ROOT/'Transport'/manifest).read_text())
    entries=doc if isinstance(doc,list) else doc['sources']
    for item in entries:
        path=ROOT/'Transport'/item['path']
        need(path.is_file(),'missing provenance input '+item['path'])
        if path.is_file(): need(hashlib.sha256(path.read_bytes()).hexdigest()==item['sha256'],'provenance SHA mismatch '+item['path'])
need(not (ROOT/'.theos').exists() and not (ROOT/'packages').exists(),'build output directory exists')
build_script=(ROOT/'build.sh').read_text()
need('BLOCKED:' in build_script and 'exit 3' in build_script and 'make package' not in build_script and 'THEOS:?Set' not in build_script, 'build entry must hard-stop before invoking Theos')
if 'aarch64-apple-ios/release/libnv_transport.a' in mk:
    notes.append('Makefile currently points at ordinary aarch64 iOS; incompatible with arm64e until a verified Rust ABI bridge exists')
if not (ROOT/'Transport/Cargo.lock').is_file(): notes.append('Rust Cargo.lock absent; reproducible transport dependency resolution BLOCKED')
if not shutil.which('cargo') or not shutil.which('rustc'): notes.append('cargo/rustc unavailable; Rust and iOS static-library compilation NOT RUN')
if 'Transport/target/aarch64-apple-ios/release/libnv_transport.a' in mk and not (ROOT/'Transport/target/aarch64-apple-ios/release/libnv_transport.a').is_file():
    notes.append('Makefile references a Rust static archive not generated in this no-build pass')
print('static_errors='+str(len(errors)))
for e in errors: print('ERROR '+e)
for n in notes: print('BLOCKED '+n)
print('device_calls=0; microphone=0; service_requests=0; CI/push/install=0')
if errors: raise SystemExit(1)
print('source-only contracts: PASS; not a compile/runtime result')
