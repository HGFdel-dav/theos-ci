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
for tag in ['ctor','begin','mode','window','keyboard','evidence','attempt','result','daily','pause','exit','skip','probe']:
    check('stage:'+tag,('@"'+tag+'"') in C+V+J)
check('snapshot only for visible',V.count('kpw_two_snapshot(')==1 and 'kpw_two_snapshot' not in C)
check('read old',all(t in J for t in ['kpw_two_legacyFiles(target)','kpw_two_prior(target)','[data[@"bundle"] isEqual:target]','@"kpw.log"','@"last-result.txt"']))
check('privacy',not re.search(r'field\.text\b|textDocumentProxy|documentContext|pasteboard\.string|NSURLSession|NSURLConnection',C+V+J+U+D,re.I))
check('bounded',all(t in J for t in ('lines.count>40','kpw.log.1','>65536','O_NOFOLLOW','st.st_nlink!=1')))
check('log off',J.count('atomic_load(&enabledLog)')>=4 and 'if (!detailed || !logging) return out;' in J)
check('diagnostic parity',all('kpw_two_diagnose(' in s for s in [D,U]) and 'UIPasteboardOptionLocalOnly:@YES' in U and 'UIPasteboardOptionExpirationDate' in U)
check('matching receipts',all('s[@"'+k+'"]' in J for k in ['Target','Revision','Enabled','Silent','Diagnostics']))
check('log targets',all('KeyboardPrewarmJournal.m' in P(p+'/Makefile').read_text() for p in ['KeyboardPrewarmPrefs','Diagnostic']))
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
