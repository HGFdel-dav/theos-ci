from pathlib import Path as P
import ast,re
J=P('Sources/KeyboardPrewarmJournal.m').read_text()
C=P('Sources/KeyboardPrewarmCoordinator.m').read_text()
V=P('Sources/KeyboardPrewarmVisible.m').read_text()
D=P('Diagnostic/KeyboardPrewarmDiagnostic.m').read_text()
U=P('KeyboardPrewarmPrefs/KeyboardPrewarmRootListController.m').read_text()
checks=[]
def check(name,test):
    assert test,name;checks.append(name)
for key in ['time','bundle','inputMode','modeSwitched','keyboardShown','extensionRunning','success','note']:
    check('legacy-field:'+key,('\\n'+key+'=') in J)
for tag in ['ctor','begin','mode','window','keyboard','evidence','attempt','result','daily','pause','exit','skip','probe','preflight','preflight-plan','preflight-gate','preflight-cancel']:
    check('stage:'+tag,('@"'+tag+'"') in C+V+J)
check('snapshot only for visible',V.count('kpw_two_snapshot(')==1 and 'kpw_two_snapshot' not in C)
check('read old',all(t in J for t in ['kpw_two_legacyFiles(target)','kpw_two_prior(target)','[data[@"bundle"] isEqual:target]','@"kpw.log"','@"last-result.txt"']))
check('privacy',not re.search(r'field\.text\b|textDocumentProxy|documentContext|pasteboard\.string|NSURLSession|NSURLConnection',C+V+J+U+D,re.I))
check('bounded',all(t in J for t in ('lines.count>40','kpw.log.1','>65536','O_NOFOLLOW','st.st_nlink!=1')))
check('log off',J.count('atomic_load(&enabledLog)')>=4 and 'if (!detailed) return out;' in J)
check('trace off independent', 'kpw_two_keyboardTraceSummary([v[@"KeyboardTrace"] boolValue])' in J)
check('matching receipts',all('s[@"'+k+'"]' in J for k in ['Target','Revision','Enabled','Silent','Diagnostics','KeyboardTrace']))
Q=P('Sources/KeyboardPrewarmQuiet.m').read_text()
check('preflight reads executable text only within cap',all(x in Q for x in ['off_t offsets[5]','BOOL text=!strncmp(s.segname,"__TEXT",6)','offsets[ranges++]=(off_t)first','192*1024','total+count>1048576','O_RDONLY','O_NOFOLLOW']))
check('preflight remains read-only',not re.search(r'posix_spawn|fork\(|dlopen|mmap\(',Q,re.I) and 'kpw_two_readAhead(path,stop)' in C)
check('preflight rechecks PID before and after cache I/O',all(x in C for x in ['pid=kpw_two_pid(path)','pid_t before=stop() ? -1 : kpw_two_pid(path)','kpw_two_readAhead(path,stop)','pid_t after=before>0 ? before : (stop() ? -1 : kpw_two_pid(path))','atomic_load(&stopToken)!=token']))
check('cross-host typing visibility documented',all(x in P('KeyboardPrewarmPrefs/Resources/Root.plist').read_text() for x in ['无法从 SpringBoard 可靠获知宿主 App 已开始输入','有限的缓存读取可能与很快开始的输入重叠']))
check('preflight is opt-in and cache-only',all(x in C for x in ['kpw_two_dailyEnabled()','kpw_two_foregroundHost()','kpw_two_preflightDelay','kpw_two_allowPreflight']))
check('trace protocol scope',all(x in P('KeyboardPrewarmKeyboardTrace/KeyboardPrewarmKeyboardTrace.plist').read_text() for x in ['com.tencent.wetype.keyboard','<key>Bundles</key>']))
T=P('KeyboardPrewarmKeyboardTrace/KeyboardPrewarmKeyboardTrace.xm').read_text()
check('trace only UIInputViewController base','class_getInstanceMethod(view,sels[i])' in T and 'objc_getClass("UIInputViewController")' in T and 'objc_getClassList' not in T)
H=P('Sources/KeyboardPrewarmTraceProtocol.h').read_text()
report=J.split('NSString *kpw_two_keyboardTraceSummary(BOOL enabled) {',1)[1].split('[events sortUsingComparator:',1)[0]
check('trace event and marker match ACK',all(x in H for x in ('kpw_two_trace_session(raw)!=session','kpw_two_trace_session(load)!=session','kpw_two_trace_ack_session(ack)')))
check('all slots before expiry',report.index('traceSlots[i]=raw;')<report.index('uint32_t now=kpw_two_traceNowTicks();')<report.index('kpw_two_trace_report_item(now,hasAck?ackState:0,traceSlots,i)')<report.index('if(decision!=KPWTraceShow)continue;')<report.index('[events addObject:'))
check('one filter only','kpw_two_trace_recent(' not in report and 'removeObject' not in report and report.count('[events addObject:')==1)
check('load as fixed reference','kpw_two_traceWrite(0,kpw_two_traceSession,KPWTraceExtensionLoad,kpw_two_traceConstructorTicks,KPWTraceNoCPU,KPW_TRACE_CPU_UNKNOWN)' in T and 'kpw_two_trace_slot(0,KPWTraceExtensionLoad)' in H)
check('trace sensitive reads absent',not re.search(r'writeToFile|open[(]|sqlite|UIPasteboard|textDocumentProxy|documentContext',T,re.I))
check('diagnostic parity',all('kpw_two_diagnose(' in s for s in [D,U]) and 'UIPasteboardOptionLocalOnly:@YES' in U and 'UIPasteboardOptionExpirationDate' in U)
check('log targets',all('KeyboardPrewarmJournal.m' in P(p+'/Makefile').read_text() for p in ['KeyboardPrewarmPrefs','Diagnostic']))
# These settings have to come from the project, not from a syntax-check command.
def active_lines(path):
    return [s for line in P(path).read_text().splitlines() if (s:=line.split('#',1)[0].strip())]
shared=active_lines('KeyboardPrewarmBuild.mk')
check('target and release',all(shared.count(x)==1 for x in ('ARCHS = arm64e','SDKVERSION = 15.5','TARGET = iphone:clang:15.5:15.0','FINALPACKAGE = 1')))
check('ARC from shared flags',len([x for x in shared if x.startswith('KPW_FLAGS = ') and '-fobjc-arc' in x.split()])==1 and '-fno-objc-arc' not in ' '.join(shared))
for folder,kind,unit in [('.','TWEAK','KeyboardPrewarm'),('Diagnostic','TOOL','kpw-diagnose'),('KeyboardPrewarmPrefs','BUNDLE','KeyboardPrewarmPrefs'),('KeyboardPrewarmKeyboardTrace','TWEAK','KeyboardPrewarmKeyboardTrace')]:
    mk=active_lines(P(folder)/'Makefile')
    prefix='' if folder=='.' else '../'
    check(unit+' shared settings first',mk[:2]==['include '+prefix+'KeyboardPrewarmBuild.mk','include $(THEOS)/makefiles/common.mk'])
    check(unit+' consumes flags',kind+'_NAME = '+unit in mk and [x.split()[:3] for x in mk if x.startswith(unit+'_CFLAGS ')]==[[unit+'_CFLAGS','=','$(KPW_FLAGS)']] and unit+'_LDFLAGS = $(KPW_LINK)' in mk)
    check(unit+' no local override',not any(re.match(r'(ARCHS|SDKVERSION|TARGET|KPW_FLAGS|KPW_LINK)\b',x) or '-fno-objc-arc' in x for x in mk))
check('subprojects participating','SUBPROJECTS += KeyboardPrewarmPrefs Diagnostic KeyboardPrewarmKeyboardTrace' in active_lines('Makefile'))
for f in P('.').rglob('*.py'):ast.parse(f.read_text())
for f in P('.').rglob('*'):
    if f.suffix not in ('.h','.m','.xm','.c'):continue
    body=re.sub(r'//[^\n]*|/\*.*?\*/|"(?:[^"\\]|\\.)*"|\'(?:[^\'\\]|\\.)*\'','',f.read_text(),flags=re.S)
    stack=[]
    for ch in body:
        if ch in '([{':stack.append(ch)
        if ch in ')]}':assert stack.pop()=='([{'[')]}'.index(ch)],f
    assert not stack,f
print('PASS',len(checks),'diagnostic wiring checks, Python parsing and balanced source delimiters')
