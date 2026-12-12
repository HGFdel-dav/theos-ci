#!/usr/bin/env python3
"""Exact diagnostic-only inverse; this is a preservation proof, not a UIKit proof."""
import argparse, difflib, hashlib, json, os, pathlib, re, subprocess, sys, tempfile
sys.dont_write_bytecode = True
ROOT = pathlib.Path(__file__).resolve().parents[2]
BASE = 'db92c41a123921bbd6ec9dbcf7462fa66e98dfa4'
VERSION = '41.1.21'
META = 'ci/dyyy-four-work/INPUTS.json'
REGISTRY = 'ci/dyyy-rotation-diagnostic/projection.json'
MODIFIED = {'DYYY.xm', 'DYYYFullscreenCoordinator.m', 'DYYYConstants.h', 'control', 'Makefile'}
ADDED = {'DYYYRotationTrace.h', 'DYYYRotationTrace.m', 'DYYYRotationTracePolicy.h', 'DYYYRotationTraceStore.h', 'DYYYRotationTraceStore.c'}
class Refused(ValueError): pass
def require(ok, message):
    if not ok: raise Refused(message)
def sha(data): return hashlib.sha256(data).hexdigest()
def blob(data): return hashlib.sha1(b'blob '+str(len(data)).encode()+b'\0'+data).hexdigest()
def row(data, mode): return {'bytes': len(data), 'mode': mode, 'git_blob': blob(data), 'sha256': sha(data)}
def git(root, *args):
    env = dict(os.environ, GIT_NO_LAZY_FETCH='1', GIT_TERMINAL_PROMPT='0')
    return subprocess.check_output(['git', '-c', 'protocol.allow=never', '-C', str(root), *args], env=env, stderr=subprocess.PIPE, timeout=60)
def baseline(root):
    raw = git(root, 'show', BASE+':'+META); manifest = json.loads(raw)
    require(manifest['version']=='41.1.20' and len(manifest['files'])+1==160, 'baseline160 identity differs')
    result = dict(manifest['files']); result[META] = row(raw, 0o644)
    return result

def baseline_blobs(root, rows):
    """One local Git process, file-backed output; each object hash/length/mode stays exact."""
    names=sorted(rows);env=dict(os.environ,GIT_NO_LAZY_FETCH='1',GIT_TERMINAL_PROMPT='0')
    with tempfile.TemporaryFile() as request, tempfile.TemporaryFile() as output:
        request.write(('\n'.join(rows[n]['git_blob'] for n in names)+'\n').encode());request.seek(0)
        subprocess.run(['git','-c','protocol.allow=never','-C',str(root),'cat-file','--batch'],env=env,stdin=request,stdout=output,stderr=subprocess.PIPE,check=True,timeout=120)
        output.seek(0)
        for name in names:
            expected=rows[name];header=output.readline().split()
            require(header==[expected['git_blob'].encode(),b'blob',str(expected['bytes']).encode()],'baseline batch header differs: '+name)
            data=output.read(expected['bytes']);require(output.read(1)==b'\n' and row(data,expected['mode'])==expected,'baseline batch bytes differ: '+name)
            yield name,data
        require(not output.read(1),'extra baseline object bytes')

def once(text, new, old, label):
    require(text.count(new)==1, 'approved observation marker absent/duplicate: '+label)
    return text.replace(new, old, 1)

PUBLIC = '''// DYYYRotationTrace-BEGIN: observe only this already-verified live controller.
- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    uint64_t epoch=DYYYRotationTraceBegin(self,size,coordinator);
    if (epoch) {
        @try {
            __weak UIViewController *weakController=self;
            BOOL accepted=[coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
                @try { DYYYRotationTraceEnd(weakController,epoch,context.isCancelled); } @catch (__unused NSException *e) {}
            }];
            DYYYRotationTraceBound(self,epoch,accepted);
        } @catch (__unused NSException *e) { DYYYRotationTraceBound(self,epoch,NO); }
    }
    %orig(size,coordinator);
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig(animated);
    DYYYRotationTraceLeave(self);
}
// DYYYRotationTrace-END
'''
PLAYER_COMMENT = '// DYYYRotationTrace-BEGIN: scoped to the player; no global per-view ticket allocation.\n'
def player_methods():
    result = PLAYER_COMMENT
    for suffix, typ, arg, proposal in [('Frame','CGRect','frame','frame'), ('Bounds','CGRect','bounds','bounds'), ('Center','CGPoint','center','(CGRect){center,CGSizeZero}')]:
        result += f'''- (void)set{suffix}:({typ}){arg} {{
    uint64_t ticket=DYYYRotationTraceBefore((UIView *)self,@"{arg}",{proposal});
    if (!ticket) {{ %orig({arg}); return; }}
    BOOL returned=NO;
    @try {{ %orig({arg}); returned=YES; }}
    @finally {{ DYYYRotationTraceAfter((UIView *)self,ticket,returned); }}
}}
'''
    return result+'// DYYYRotationTrace-END\n'

def inverse_xm(text):
    text = once(text, '#import "DYYYRotationTrace.h"\n', '', 'xm import')
    text = once(text, '%hook IESLiveAudienceViewController\n'+PUBLIC, '%hook IESLiveAudienceViewController\n', 'public transition original and cancellation')
    text = once(text, '%hook TTPlayerView2\n'+player_methods(), '%hook TTPlayerView2\n', 'player original and unwind')
    for kind, typ, name, value in [('bounds','CGRect','bounds','outgoing'), ('center','CGPoint','center','(CGRect){outgoing,CGSizeZero}')]:
        old = f'    %orig([DYYYFullscreenCoordinator {kind}ForMediaHost:self proposed:{name}]);'
        new = f'    {typ} outgoing=[DYYYFullscreenCoordinator {kind}ForMediaHost:self proposed:{name}];\n    DYYYRotationTraceForward(self,@"{kind}",{value},@"orig-call");\n    %orig(outgoing);'
        text = once(text, new, old, kind+' forwarding exactly once')
    for condition in ['!enableFS && (!enableBlur || frame.origin.x == 0)', '!enableBlur || frame.origin.x == 0']:
        old = f'    if ({condition}) {{\n        %orig(frame);'
        new = f'    if ({condition}) {{\n        DYYYRotationTraceForward(self,@"frame",frame,@"orig-call");\n        %orig(frame);'
        text = once(text, new, old, condition)
    old = '    if (isPlayVC && ![DYYYFullscreenCoordinator shouldYieldNativeGeometryForView:self controller:vc]) return;\n    %orig(frame);'
    new = '    if (isPlayVC && ![DYYYFullscreenCoordinator shouldYieldNativeGeometryForView:self controller:vc]) {\n        DYYYRotationTraceForward(self,@"frame",frame,@"suppressed-original");return;\n    }\n    DYYYRotationTraceForward(self,@"frame",frame,@"orig-call");\n    %orig(frame);'
    text = once(text, new, old, 'unchanged suppressed original')
    for phase in ['orient-before','orient-after','refresh-before','refresh-after']:
        gate = 'Enabled' if phase.endswith('before') else 'Active'
        new = f'    if (DYYYRotationTrace{gate}()) {{ @try {{ DYYYRotationTraceContainer((UIView *)self,self.mediaContainer,@"{phase}",orientation); }} @catch (__unused NSException *e) {{}} }}\n'
        text = once(text, new, '', phase+' observation')
    return text

def inverse_coordinator(text):
    text = once(text, '#import "DYYYRotationTrace.h"\n', '', 'coordinator import')
    specs = [
        ('boundsForMediaHost', 'centerForMediaHost', 'bounds', [
            ('bounds', '@"unregistered-or-applying"'), ('bounds', '@"yield-or-invalid"'),
            ('bounds', '@"native-host"'), ('(CGRect){CGPointZero, state.fullscreenHostFrame.size}', '@"fullscreen-host"')]),
        ('centerForMediaHost', 'frameForInteractionView', 'center', [
            ('center', '@"unregistered-or-applying"'), ('center', '@"yield-or-invalid"'),
            ('center', '@"native-host"'), ('CGPointMake(CGRectGetMidX(state.fullscreenHostFrame), CGRectGetMidY(state.fullscreenHostFrame))', '@"fullscreen-host"')]),
        ('frameForInteractionView', 'comments', 'frame', [
            ('frame', '@"unregistered-or-applying"'), ('frame', '@"yield-or-invalid"'),
            ('state.fullscreenHostFrame', '@"fullscreen-host"'), ('frame', 'closedSnapshotValid ? @"closed-snapshot-eligible" : @"native-host"')])]
    for method, following, kind, choices in specs:
        start = re.search(r'^\+ \([^\n]+\)'+method+r':', text, re.M)
        end = re.search(r'^\+ \([^\n]+\)'+following+r'(?::|\s*\{)', text, re.M)
        require(start is not None and end is not None and start.start()<end.start(), 'coordinator method boundary differs')
        section = text[start.start():end.start()]
        for expr, reason in choices:
            if kind=='center': new=f'DYYYRotationTracePoint(view,{expr},{reason})'
            else: new=f'DYYYRotationTraceRect(view,@"{kind}",{expr if not expr.startswith("(CGRect)") else "("+expr+")"},{reason})'
            section = once(section, 'return '+new+';', 'return '+expr+';', method+' '+reason)
        text = text[:start.start()]+section+text[end.start():]
    return text

def inverse(name, data):
    text = data.decode('utf-8')
    if name=='DYYY.xm': text=inverse_xm(text)
    elif name=='DYYYFullscreenCoordinator.m': text=inverse_coordinator(text)
    elif name=='DYYYConstants.h': text=once(text, '#define DYYY_VERSION @"41.1.21"', '#define DYYY_VERSION @"41.1.20"', 'runtime version only')
    elif name=='control': text=once(text, 'Version: 41.1.21\n', 'Version: 41.1.20\n', 'package version only')
    elif name=='Makefile': text=once(text, 'DYYY_FILES += DYYYRotationTrace.m DYYYRotationTraceStore.c\n', '', 'two compile units only')
    else: raise Refused('unapproved modified product: '+name)
    return text.encode('utf-8')

def semantic_new(source):
    """Conservative independent bans; finite owner ancestry is allowed, descendant scanning is not."""
    trace=(source/'DYYYRotationTrace.m').read_text()
    # Erase comments/strings before detecting executable UI geometry writes.
    clean=re.sub(r'//[^\n]*|/\*[\s\S]*?\*/|@?"(?:\\.|[^"\\])*"', ' ', trace)
    require(not re.search(r'\.(?:frame|bounds|center|transform)\s*(?:=(?!=)|\+=|-=)|\bset(?:Frame|Bounds|Center|Transform|NeedsLayout)\s*:|\blayoutIfNeeded\b',clean), 'diagnostic geometry write refused')
    require(not re.search(r'\bsubviews\b|\brecursiveDescription\b|\bdispatch_sync\b|\bdispatch_async\b|\bNSTimer\b|\bCADisplayLink\b',clean), 'diagnostic traversal/scheduling refused')
    # These exact core bodies make outgoing values transparent even when observations fail.
    for typ, name in [('CGRect','Rect'),('CGPoint','Point')]:
        pattern=r'static '+typ+r' DYYYTrace'+name+r'Core\([^\n]+\)\s*\{([\s\S]*?)^\}'
        match=re.search(pattern,trace,re.M)
        require(match is not None, 'transparent '+name+' core absent')
        require(len(re.findall(r'\breturn\s+outgoing\s*;',match[1]))==1 and not re.search(r'\boutgoing\s*=(?!=)',match[1]), 'observer changes outgoing '+name)
    require('errno=savedErrno' in trace or 'errno = savedErrno' in trace, 'observer errno restoration absent')
    return {'no_geometry_writes':True,'no_descendant_scan_or_dispatch':True,'transparent_outgoing_core':True,
            'boundary':'Finite owner-ancestry reads allowed; static bans do not prove UIKit behavior or exception timing.'}

def hunks(before, candidate):
    old=before.decode().splitlines(keepends=True);new=candidate.decode().splitlines(keepends=True)
    result=[];old_offsets=[0];new_offsets=[0]
    for line in old:old_offsets.append(old_offsets[-1]+len(line.encode()))
    for line in new:new_offsets.append(new_offsets[-1]+len(line.encode()))
    for tag,a,b,c,d in difflib.SequenceMatcher(None,old,new,autojunk=True).get_opcodes():
        if tag=='equal':continue
        o=''.join(old[a:b]);n=''.join(new[c:d])
        result.append({'before_offset':old_offsets[a],'candidate_offset':new_offsets[c],
                       'old':o,'new':n,'old_sha256':sha(o.encode()),'new_sha256':sha(n.encode())})
    return result

def check(root=ROOT, registry=None, require_registry=True):
    root=pathlib.Path(root).resolve();source=root/'debs/DYYY';base=baseline(root)
    originals={n.removeprefix('debs/DYYY/'):r for n,r in base.items() if n.startswith('debs/DYYY/')}
    require(len(originals)==83, 'baseline83 product count differs')
    require({p.name for p in source.iterdir()}==set(originals)|ADDED, 'exact88 product filesystem paths differ')
    require(all(p.is_file() and not p.is_symlink() for p in source.iterdir()), 'nonregular product refused')
    references=dict(baseline_blobs(root,{'debs/DYYY/'+n:originals[n] for n in MODIFIED}))
    expected={};changed=set()
    for name, before_row in originals.items():
        p=source/name;data=p.read_bytes();mode=p.stat().st_mode&0o777;candidate=row(data,mode)
        if candidate==before_row:continue
        changed.add(name);require(name in MODIFIED, 'protected product changed: '+name)
        before=references['debs/DYYY/'+name]
        restored=inverse(name,data)
        require(restored==before and row(before,mode)==before_row, 'ordinary logic did not invert exactly: '+name)
        expected[name]={'before':before_row,'candidate':candidate,'hunks':hunks(before,data)}
    require(changed==MODIFIED, 'approved five modified paths differ')
    added={name:row((source/name).read_bytes(),(source/name).stat().st_mode&0o777) for name in sorted(ADDED)}
    semantic=semantic_new(source)
    result={'baseline':BASE,'version':VERSION,'product_files':88,'modified':expected,'added':added,
            'baseline_inputs':base,
            'review_boundary':{'approved_paths':sorted(MODIFIED|ADDED),
              'parent_manual_review_required':True,
              'semantic_approval':'Only the explicit observation templates in check_scope.py may be inverted. A registry refresh cannot authorize arbitrary diffs.',
              'static':semantic,
              'not_proven':['UIKit layout','iOS execution','watchdog improvement','native Apple replay until executed']}}
    if require_registry:
        approved=json.loads((root/REGISTRY).read_bytes()) if registry is None else registry
        require(approved==result, 'registry hunk/hash/baseline drift; explicit refresh/review required')
    return result

def restore(root, dest):
    """Inverse actual products first, then copy every exact baseline CI/input blob."""
    root=pathlib.Path(root);dest=pathlib.Path(dest);registration=check(root)
    dest.mkdir(parents=True,exist_ok=False)
    for name,reference in baseline_blobs(root,registration['baseline_inputs']):
        r=registration['baseline_inputs'][name]
        if name.startswith('debs/DYYY/'):
            short=name.rsplit('/',1)[1];data=(root/name).read_bytes()
            if short in MODIFIED:data=inverse(short,data)
            require(data==reference,'product inverse differs from fixed Git blob: '+name)
        else:data=reference
        require(row(data,r['mode'])==r,'baseline restore identity differs: '+name)
        p=dest/name;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(data);p.chmod(r['mode'])
    actual={str(p.relative_to(dest)) for p in dest.rglob('*') if p.is_file()}
    require(actual==set(registration['baseline_inputs']),'baseline160 restoration file set differs')
    require((dest/'ci/dyyy-four-work/run_ci.py').read_bytes()==git(root,'show',BASE+':ci/dyyy-four-work/run_ci.py'),'prior runner changed')
    return {'baseline':BASE,'files':len(actual),'product_files':83,'prior_driver_unchanged':True,
            'prior_driver_sha256':sha((dest/'ci/dyyy-four-work/run_ci.py').read_bytes()),
            'all_original_ci_restored':True,'fixture_git_head':BASE}

def fixture_git(root, fixture):
    """Read-only object sharing; no init/commit/update-ref. HEAD is fixture-local text."""
    root=pathlib.Path(root);fixture=pathlib.Path(fixture)
    common=pathlib.Path(git(root,'rev-parse','--git-common-dir').decode().strip())
    if not common.is_absolute():common=root/common
    common=common.resolve();g=fixture/'.git';(g/'objects/info').mkdir(parents=True);(g/'refs').mkdir()
    (g/'HEAD').write_text(BASE+'\n');(g/'config').write_text('[core]\n\trepositoryformatversion = 0\n\tbare = false\n')
    (g/'objects/info/alternates').write_text(str(common/'objects')+'\n')
    if (common/'shallow').exists():(g/'shallow').write_bytes((common/'shallow').read_bytes())
    env={k:v for k,v in os.environ.items() if not k.startswith('GIT_')}
    env.update(PYTHONDONTWRITEBYTECODE='1',GIT_NO_LAZY_FETCH='1',GIT_TERMINAL_PROMPT='0')
    got=subprocess.check_output(['git','-c','protocol.allow=never','-C',str(fixture),'rev-parse','HEAD'],env=env,timeout=30).decode().strip()
    require(got==BASE,'fixture HEAD differs')
    return env

def main():
    parser=argparse.ArgumentParser();parser.add_argument('--source',type=pathlib.Path,default=ROOT);args=parser.parse_args()
    result=check(args.source)
    print(json.dumps({'status':'DIAGNOSTIC_SCOPE_EXACT_INVERSE_PASS','products':88,'modified':len(result['modified']),'added':len(result['added']),'baseline_inputs':len(result['baseline_inputs'])},sort_keys=True))
if __name__=='__main__':
    try:main()
    except (OSError,ValueError,subprocess.SubprocessError) as error:print('DIAGNOSTIC_SCOPE_REFUSED: '+str(error),file=sys.stderr);sys.exit(1)
