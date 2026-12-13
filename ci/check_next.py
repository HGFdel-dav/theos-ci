#!/usr/bin/env python3
"""Verify local input bytes/AST/plists/ABI-adapter wiring. Never compiles UIKit."""
from pathlib import Path
import ast,hashlib,json,plistlib,re,subprocess,sys
r=Path(__file__).resolve().parents[1];out=Path(sys.argv[1]);out.mkdir(parents=True,exist_ok=True)
source=r/'plugin/Sources';name='LocalSystemKeyboardUnifier';s=(source/(name+'Runtime.m')).read_text();g=(source/(name+'Gesture.c')).read_text();b=(source/(name+'Bindings.h')).read_text();prefs=(r/'plugin'/ (name+'Prefs')/(name+'RootListController.m')).read_text()
checks={}
def check(k,v):
 checks[k]=bool(v);assert v,k
for p in r.rglob('*.py'):ast.parse(p.read_text())
for p in (r/'ci').glob('*.sh'):subprocess.run(['bash','-n',str(p)],check=True)
check('runtime_install_gate_off','#define LOCAL_SYSTEMKEYBOARDUNIFIER_RUNTIME_VALIDATED 0' in (source/(name+'Appearance.h')).read_text())
check('no_build_stage_gate_change',hashlib.sha256((r/'plugin/LocalSystemKeyboardUnifierBuild.mk').read_bytes()).hexdigest()=='9371dcef06ac2f36c4b7057e0a0343cdaef476b4040cab02c7f522dacc8980ab')
check('native_render_once',s.count('local_systemkeyboardunifier_renderIMP(self,cmd,contents,traits);')==1)
check('no_retained_renderer_context','CGContextRef' not in s and 'UIGraphicsPushContext' not in s)
check('actual_step_routes_same_context','local_systemkeyboardunifier_routeMove(&s->tracker,now,r,p.x,p.y,ms)' in s)
check('custom_deadline_does_not_call_native','local_systemkeyboardunifier_processHold(view,sel_registerName("longPressAction"),NO);' in s)
check('true_native_entry_preserved','local_systemkeyboardunifier_processHold(self,cmd,YES);' in s)
check('guarded_fallback','if(local_systemkeyboardunifier_holdFallback(&s->tracker,nativeCallback))local_systemkeyboardunifier_oldHold(self,cmd);' in s)
check('old_hold_decl_once',s.count('static void (*local_systemkeyboardunifier_oldHold)(id,SEL);')==1)
check('timer_identity_scope',all(x in s for x in ['__weak LocalSystemKeyboardUnifierTouchSession *weakSession=s;','objc_getAssociatedObject(view,&local_systemkeyboardunifier_sessionKey)!=live','!local_systemkeyboardunifier_current(live)','if(live->tracker.owner||live.touch.window!=view.window']))
hold=s[s.index('static void local_systemkeyboardunifier_processHold(id self,SEL cmd,BOOL nativeCallback) {'):s.index('static id local_systemkeyboardunifier_oldTraits')]
check('hold_uses_live_point','[s.touch locationInView:s.layout]' in hold and 's->tracker.x,s->tracker.y' not in hold)
check('claimed_hold_returns_before_mutation',hold.index('if(s->tracker.owner==2)return;')<hold.index('local_systemkeyboardunifier_step'))
check('native_up_blocker_not_hidden','setActiveKey:nil is NOT proof' in s and 'local_systemkeyboardunifier_oldUp(self,cmd,object,execution);' in s)
check('config_drives_numeric_behaviour',all(x in s for x in ['p[@"swipeThreshold"]','p[@"holdDelayMS"]','config[@"symbolFontSize"]','config[@"symbolOpacity"]']))
check('full_plane_and_identity_gate','local_systemkeyboardunifier_validPlane(&p->snapshot,local_systemkeyboardunifier_rect(layout.bounds))' in s and 'mask==LKU_LETTERS_MASK' in s)
check('noninteractive_layer_only','CATextLayer' in s and 'addGestureRecognizer' not in s and 'addSubview' not in s)
check('display_cleanup_and_show',all(x in s for x in ['UIKeyboardWillHideNotification','UIKeyboardWillShowNotification','UIApplicationWillResignActiveNotification','UIApplicationDidBecomeActiveNotification','UITextInputCurrentInputModeDidChangeNotification','[layer removeFromSuperlayer]']))
check('header_only_prefs_capabilities','local_systemkeyboardunifier_builtinAction' not in b)
check('panel_atomic_binding_delta','local_systemkeyboardunifier_bindingChanges(current,binding,action,text)' in prefs and 'local_systemkeyboardunifier_writePreferences(changes,@[],&error)' in prefs)
check('panel_numeric_normalization','local_systemkeyboardunifier_panelValue(key,value)' in prefs)
check('panel_pslist_cache','if (!_specifiers)' in prefs and '_specifiers=items' in prefs and 'PSListController' in (r/'plugin'/(name+'Prefs')/(name+'RootListController.h')).read_text())
for p in (r/'plugin').rglob('*.plist'):plistlib.loads(p.read_bytes())
info=plistlib.loads((r/'plugin'/(name+'Prefs')/'Resources/Info.plist').read_bytes());panel=plistlib.loads((r/'plugin'/(name+'Prefs')/('Resources/'+name+'Root.plist')).read_bytes())
check('version_unified',info['CFBundleVersion']==info['CFBundleShortVersionString']=='0.1.3' and 'Version: 0.1.3\n' in (r/'plugin/control').read_text())
sliders={x.get('key') for x in panel['items'] if x['cell']=='PSSliderCell'}
check('four_numeric_controls',sliders=={'swipeThreshold','holdDelayMS','symbolFontSize','symbolOpacity'})
check('unimplemented_features_stay_disabled',all(not x.get('enabled',True)for x in panel['items'] if '待接入' in x.get('label','')))
check('cloud_no_network_in_tests','URLSession' not in (r/'ci/bindings_foundation.m').read_text())
make=(r/'plugin/Makefile').read_text()
units=[str(p.relative_to(r/'plugin'))for directory in ['Sources','Hooks']for p in (r/'plugin'/directory).rglob('*')if p.suffix in ['.m','.c','.xm','.mm']]
check('all_product_units_listed',all(p in make for p in units))
sh=(r/'ci/native.sh').read_text()
check('old_tests_and_new_in_ci',all(x in sh for x in ['run_cloud run_gesture cloud_run_lifecycle run_next','ci/schema_foundation.m','ci/cloud_foundation.m','ci/bindings_foundation.m','plugin/tests/rime_limits.c']))
v=(source/(name+'AppearanceViews.m')).read_text();tr=(source/(name+'AppearanceTraits.m')).read_text();core=(source/(name+'AppearanceCore.c')).read_text()
buttons=[x for x in panel['items'] if x.get('colorKey')]
colors={x['colorKey']:x['colorDefault']for x in buttons}
check('all_four_color_editors',len(buttons)==4 and colors=={'darkBackgroundColor':'#1C1C1E','lightBackgroundColor':'#F2F2F7','nativeCandidateGradientStartHex':'#0A84FF','nativeCandidateGradientEndHex':'#BF5AF2'} and all(x['action']=='local_systemkeyboardunifier_editColor:' for x in buttons))
check('defaults_wired',all(k in v and val in (core if 'Background' in k else v) for k,val in colors.items()) and 'styleColor(p[key] ?: fallback)' in v)
check('appearance_opt_in',all(sum(x.get('key')==k and x.get('default') is False and x.get('enabled',True) for x in panel['items'])==1 and k in v+tr for k in ('customBackgroundEnabled','nativeCandidateGradientEnabled','hideNativeTapShadowEnabled')))
check('editor_cancel_save_remove',all(x in prefs.split('editColor:')[1] for x in ['UIAlertActionStyleCancel handler:nil','validAppearanceColor(key,text)','save:nil key:key','save:text key:key']))
check('view_readbacks',v.count('local_systemkeyboardunifier_styleConfirm(')==3 and 'colorWithPatternImage:image' in v and 'backgroundDefault(target)' in v)
check('view_cleanup',all(x in v for x in ['didMoveToWindow','UIKeyboardWillHideNotification','LocalSystemKeyboardUnifierPreferencesChanged','styleResizeBudget','weakObjectsHashTable','styleTarget(master','isSecureTextEntry','UIInputSetHostView']))
check('shared_traits', 'if(!local_systemkeyboardunifier_hasSharedTraits()&&' in tr and 'shadowTraits(self,cmd,key,plane,(IMP)local_systemkeyboardunifier_traitsIMP)' in s and 'styleLeaveKey(' in tr)
check('appearance_regression_in_ci','run_next run_appearance; do' in sh and 'ci/appearance_foundation.m' in sh and '"$out/appearance-$opt"' in sh)
# Return NOT_RUN explicitly, never make the strict Apple gate green locally.
record={'scope':'local AST/plist/structure and textual adapter wiring; not Objective-C compilation or UI execution','checks':checks,'native_apple':'NOT_RUN','ios_compile':'NOT_RUN','units':units,'inputs':{str(p.relative_to(r)):hashlib.sha256(p.read_bytes()).hexdigest()for p in [source/(name+'Runtime.m'),source/(name+'Bindings.h'),source/(name+'Gesture.c'),r/'ci/native.sh']}}
(out/'RESULT.json').write_text(json.dumps(record,ensure_ascii=False,indent=2)+'\n');print('PASS',len(checks),'local source checks; Apple UIKit/Foundation NOT_RUN')
