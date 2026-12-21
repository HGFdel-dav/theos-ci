#!/usr/bin/env python3
"""Read-only real-source extraction, overlaying the frozen GNU/UIKit host only.
No product, frozen harness, git, CI, or device mutation. Python bytecode disabled.
"""
import argparse, contextlib, datetime, hashlib, importlib.util, io, json, os
from pathlib import Path
import re, resource, shutil, subprocess, sys, traceback
sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
DEFAULT_SOURCE = HERE.parents[1] / 'source/debs/DYYY'
EXTRA_SIGS = ['+ (CGFloat)fallbackInteractionHeightForController:',
              '+ (CGFloat)bottomOccupiedHeightForView:',
              '+ (BOOL)layoutNativeInteraction:(UIViewController *)controller transitionChecked:']

def sha(data):
    return hashlib.sha256(data).hexdigest()

def replace_once(text, old, new):
    if text.count(old) != 1:
        raise ValueError('adapter anchor count != 1: ' + old[:90])
    return text.replace(old, new, 1)

class HostSubprocess:
    """Keep frozen logic; only allow slower shared-host compile/replay deadlines."""
    def __getattr__(self, name):
        return getattr(subprocess, name)
    def run(self, cmd, *args, **kwargs):
        if 'timeout' in kwargs:
            kwargs['timeout'] = max(kwargs['timeout'], 480)
        # Keep raw output on disk; fake negative cases must not OOM the parent reader.
        import tempfile
        want_err = kwargs.get('stderr') == subprocess.PIPE
        with tempfile.TemporaryFile() as output, tempfile.TemporaryFile() as error:
            kwargs['stdout'] = output
            kwargs['stderr'] = error if want_err else subprocess.STDOUT
            try:
                p = subprocess.run(cmd, *args, **kwargs)
            except subprocess.TimeoutExpired:
                return subprocess.CompletedProcess(cmd, 124, 'HOST_TIMEOUT\n', '')
            output.seek(0); stdout = output.read(512*1024).decode(errors='replace')
            error.seek(0); stderr = error.read(512*1024).decode(errors='replace') if want_err else ''
            return subprocess.CompletedProcess(cmd, p.returncode, stdout, stderr)

class ReadOverlay:
    """Intercept only frozen input reads, never product method bodies."""
    def __init__(self, path, replacements):
        self.path, self.replacements = Path(path), replacements
    def __truediv__(self, part):
        return ReadOverlay(self.path / part, self.replacements)
    def read_text(self):
        key = str(self.path.resolve())
        return self.replacements[key] if key in self.replacements else self.path.read_text()

def load_harness(source):
    root = source.parent.parent
    path = root / 'ci/dyyy-rotation-fix/ui/run.py'
    spec = importlib.util.spec_from_file_location('frozen_layout_host', path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    mod.subprocess = HostSubprocess()
    return mod, root

def disabled_diagnostic_preamble(source):
    """Copy only release no-ops; the real diagnostic helper is not replay-tested."""
    if source.count('DYYYLP43Mark') == 0:
        return ''
    if source.count('static void DYYYLP43Mark(') != 1:
        raise ValueError('diagnostic helper definition missing or duplicated')
    disabled = ('#define DYYYLP43Begin(update) do {} while (0)\n'
                '#define DYYYLP43End() do {} while (0)\n'
                '#define DYYYLP43Mark(...) do {} while (0)\n')
    if source.count('#else\n' + disabled + '#endif\n') != 1:
        raise ValueError('diagnostic disabled adapter changed')
    return ('// Host replay only: diagnostic I/O and arguments are not exercised.\n'
            '#if defined(DYYY_LIVE_PREVIEW_DIAGNOSTICS) && DYYY_LIVE_PREVIEW_DIAGNOSTICS\n'
            '#error Real diagnostic helper requires the separate enabled-branch check\n'
            '#endif\n' + disabled)


def adapted_inputs(mod, root, frozen_only=False):
    base_path = root / 'ci/dyyy-four-work/tests/rotation_host_support.h'
    base = base_path.read_text()
    # Keep the historical generator and extracted product methods byte-exact.
    # Only the host support input receives the product's exact disabled macros.
    base = disabled_diagnostic_preamble(
        (root / 'debs/DYYY/DYYYFullscreenCoordinator.m').read_text()) + base
    base = replace_once(base, '@implementation UIViewController\n',
                        'static NSUInteger gTransitionQueries,gTransitionWalks;\n@implementation UIViewController\n')
    base = replace_once(base, 'parentViewController=_parent,transitionCoordinator=_transition,',
                        'parentViewController=_parent,')
    # Simulate the documented UIKit getter ancestor lookup without recursively
    # dispatching getters. Count external product calls separately from traversal.
    getter = '''- (id<UIViewControllerTransitionCoordinator>)transitionCoordinator {
 gTransitionQueries++;
 UIViewController *owner=self;
 for (NSUInteger n=0;owner && n<64;n++,owner=owner->_parent) {
  gTransitionWalks++;
  if(owner->_transition)return owner->_transition;
 }
 return nil;
}
- (void)setTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)value {_transition=value;}
'''
    base = replace_once(base, '@synthesize viewIfLoaded=', getter+'@synthesize viewIfLoaded=')
    # Frozen alpha was hardcoded to one. Test-only storage permits hidden/alpha cases.
    base = replace_once(base, 'BOOL _reenter,_throwWrite,_hidden;',
                        'CGFloat _testAlpha; BOOL _testAlphaSet; BOOL _reenter,_throwWrite,_hidden;')
    paging_path = root / 'ci/dyyy-rotation-fix/ui/paging.inc'
    paging = paging_path.read_text()
    paging = replace_once(paging, '- (CGFloat)alpha{return 1;}',
                          '- (CGFloat)alpha{return _testAlphaSet?_testAlpha:1;}')
    case_path = root / 'ci/dyyy-rotation-fix/ui/cases.m'
    cases = case_path.read_text()
    if not frozen_only:
        cases = replace_once(cases, 'int main(void){', 'static int RunFrozenCases(void){')
        extra_cases = (HERE / 'layout_cases.m').read_text().replace('#include "../native_extra.inc"', (HERE / 'native_extra.inc').read_text())
        preview_extra = (HERE / 'preview_cases.m').read_text() + '\n' + (HERE / 'guard_cases.m').read_text()
        extra_cases = replace_once(extra_cases, '#define PHASE33(fn)', preview_extra + '\n#define PHASE33(fn)')
        extra_cases = replace_once(extra_cases, 'PHASE33(NativeReceipt33);', 'PHASE33(NativeReceipt33);\n PHASE33(LPPhotos);PHASE33(LPGuards);PHASE33(LPZeroAncestor);')
        cases += '\n' + extra_cases
    overlay = {str(base_path.resolve()): base,
               str(paging_path.resolve()): paging,
               str(case_path.resolve()): cases}
    mod.ROOT = ReadOverlay(root, overlay)
    mod.HERE = ReadOverlay(root / 'ci/dyyy-rotation-fix/ui', overlay)
    mod.SIGS = list(mod.SIGS) + ([] if frozen_only else EXTRA_SIGS)
    return [base_path, paging_path, case_path,
            root / 'ci/dyyy-rotation-fix/ui/support.inc',
            root / 'ci/dyyy-rotation-fix/ui/run.py']

# Mutations apply only to an isolated input copy below --output; extraction still
# reads real methods. A rejected mutant must compile then exit 1 with FAIL output.
MUTATIONS = {
 'legacy-double-subtract': ('+ (CGFloat)fallbackInteractionHeightForController:',
    'return viewport.size.height;',
    'return MAX(0, height - [self bottomOccupiedHeightForView:view]);'),
 'skip-parent-conversion': ('+ (CGFloat)fallbackInteractionHeightForController:',
    'rect = [parent convertRect:rect fromView:view.window];', '/* mutant: keep window coordinates */'),
 'ignore-comment-snapshot': ('+ (CGFloat)fallbackInteractionHeightForController:',
    'if (activeComment && [self hasCurrentClosedInteractionForView:view state:state])', 'if (NO)'),
 'overwrite-comment-snapshot': ('+ (CGFloat)fallbackInteractionHeightForController:',
    'if (!activeComment) {', 'if (YES) {'),
 'skip-visible-bar': ('+ (CGFloat)fallbackInteractionHeightForController:',
    'bar.window == view.window && [self visible:bar]', 'bar.window == view.window'),
 'skip-tab-visibility': ('+ (CGFloat)fallbackInteractionHeightForController:',
    'if (bar.window != view.window || ![self visible:bar]) continue;',
    'if (bar.window != view.window) continue;'),
 'remove-detail-chain-guard': ('+ (CGFloat)fallbackInteractionHeightForController:',
    'if (owner && !activeBar) return frame.size.height;', 'if (NO) return frame.size.height;'),
 'feed-identity-not-yield': ('+ (BOOL)shouldYieldNativeGeometryForView:',
    'if (transition && (feed || !CGAffineTransformIsIdentity(transition.targetTransform))) return YES;',
    'if (transition && !CGAffineTransformIsIdentity(transition.targetTransform)) return YES;'),
 'nonfeed-identity-yields': ('+ (BOOL)shouldYieldNativeGeometryForView:',
    'if (transition && (feed || !CGAffineTransformIsIdentity(transition.targetTransform))) return YES;',
    'if (transition) return YES;'),
 'double-transition-query': ('+ (BOOL)shouldYieldNativeGeometryForView:',
    'id<UIViewControllerTransitionCoordinator> transition = controller.transitionCoordinator;',
    '(void)controller.transitionCoordinator;\n    id<UIViewControllerTransitionCoordinator> transition = controller.transitionCoordinator;'),
 'remove-transition-chain-guard': ('+ (BOOL)shouldYieldNativeGeometryForView:',
    'if (ancestorController) return YES;', 'if (NO) return YES;'),
 'remove-horizontal-intersection': ('GEOMETRY',
    'if (!CGRectIsNull(panel) && CGRectIntersectsRect(viewport, panel))',
    'if (!CGRectIsNull(panel))'),
 'skip-native-receipt': ('+ (BOOL)layoutNativeInteraction:(UIViewController *)controller transitionChecked:',
    'if (checked) *checked = YES;', 'if (checked) *checked = NO;'),
 'allow-native-transition': ('+ (BOOL)layoutNativeInteraction:(UIViewController *)controller transitionChecked:',
    'if ([self shouldYieldNativeGeometryForView:view controller:controller]) return YES;', 'if (NO) return YES;'),
 'skip-cell-follow': ('+ (CGRect)rect:',
    'rect.origin.y += CGRectGetMinY(cellRect) - CGRectGetMinY(viewport);',
    '/* mutant: drop cell displacement */'),
 'no-nested-scan': ('+ (void)layoutFeedPreview:',
    '[batch.previewRoots addObject:node];',
    'if(NO)[batch.previewRoots addObject:node];'),
 'no-guide-sync': ('+ (void)updatePreviewContent:',
    'if (rowMoved && !guideMoved) return;',
    'if (NO) return;'),
 'restore-children-early': ('+ (void)updatePreviewContent:',
    'if (hasChild) {',
    'if (NO) {'),
 'no-child-recover': ('+ (CGRect)previewContentBounds:',
    'r.origin.y+=dy;',
    '/* mutant: ignore shifted child offset */'),
 'skip-outer-handoff-restore': ('+ (void)updatePreviewContent:',
    'if (child!=root) [self restorePreviewContent:child state:objc_getAssociatedObject(child,@selector(state:))];',
    '/* mutant: double lift */'),
 'skip-outer-leave-cleanup': ('+ (void)leaveFeedPreview:',
    'if (cs.previewPage==page) { [batch.previewRoots removeObject:child]; cs.previewPage=nil; }',
    '/* mutant: orphan child */'),
 'forbid-collapsed-layout': ('+ (void)updatePreviewContent:',
    'if (!finite || host.size.width<=0 || (host.size.height==0 && !collapsed))',
    'if (!finite || host.size.width<=0 || host.size.height==0)'),
 'allow-clipped-zero-layout': ('+ (void)updatePreviewContent:',
    '!v.clipsToBounds && v!=page && collapsedLayout && [v isKindOfClass:collapsedLayout];',
    'v!=page && collapsedLayout && [v isKindOfClass:collapsedLayout];'),
 'allow-other-zero-class': ('+ (void)updatePreviewContent:',
    '!v.clipsToBounds && v!=page && collapsedLayout && [v isKindOfClass:collapsedLayout];',
    '!v.clipsToBounds && v!=page;'),
}

def source_files(source):
    return {name: sha((source / name).read_bytes()) for name in
            ('DYYYFullscreenCoordinator.m','DYYYFullscreenGeometry.m')}

def prepare_mutant(mod, source, out, name):
    candidate = out / 'mutant-source'
    candidate.mkdir()
    for file in ('DYYYFullscreenCoordinator.m', 'DYYYFullscreenGeometry.m'):
        shutil.copy2(source / file, candidate / file)
    sig, old, new = MUTATIONS[name]
    target = candidate / ('DYYYFullscreenGeometry.m' if sig == 'GEOMETRY'
                          else 'DYYYFullscreenCoordinator.m')
    raw = target.read_text()
    if sig == 'GEOMETRY':
        changed = replace_once(raw, old, new)
    else:
        body = mod.method(raw, sig)
        if old not in body:
            raise ValueError('mutation anchor missing: ' + name)
        # Some methods contain the same conversion twice (active and tab paths).
        changed = replace_once(raw, body, body.replace(old, new))
    target.write_text(changed)
    return candidate

def single(args):
    source = args.source.resolve()
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=False)
    mod, root = load_harness(source)
    frozen = adapted_inputs(mod, root, args.frozen_only)
    inputs = {'origin_source': str(source), 'source_sha256': source_files(source),
              'harness_sha256': {str(p):sha(p.read_bytes()) for p in frozen},
              'test_sha256': {p.name:sha(p.read_bytes()) for p in
                             (HERE/'run.py', HERE/'layout_cases.m', HERE/'preview_cases.m', HERE/'guard_cases.m') if p.exists()},
              'mutation': args.mutant,
              'boundary': 'usesDetailLayoutForController is frozen eligible adapter, not real controller matching; transition getter is ancestor-aware fake; deterministic affine/UIView/event queue; not UIKit or device proof',
              'notrun': ['real UIKit', 'real iOS transitions/display', 'ARC/Apple Foundation/true weak on GNU'],
              'started_utc': datetime.datetime.now(datetime.timezone.utc).isoformat()}
    inputs['git_head'] = subprocess.check_output(['git','-C',str(root),'rev-parse','HEAD'],text=True).strip()
    actual = prepare_mutant(mod, source, out, args.mutant) if args.mutant else source
    inputs['effective_sha256'] = source_files(actual)
    (out / 'INPUTS.json').write_text(json.dumps(inputs,indent=2)+'\n')
    buf = io.StringIO()
    try:
        with contextlib.redirect_stdout(buf):
            rc = mod.run(out / 'host', actual, 'native' if args.mode=='native' else 'gnu-host')
    except Exception:
        rc = 2
        (out / 'exception.log').write_text(traceback.format_exc())
    (out / 'driver.log').write_text(buf.getvalue())
    host_result = out/'host/RESULT.json'
    raw = json.loads(host_result.read_text()) if host_result.exists() else {}
    output = raw.get('output','')
    match = re.search(r'LAYOUT33 checks=(\d+) failures=(\d+) added=(\d+) added_failures=(\d+)', output)
    result = {'mode':args.mode,'mutation':args.mutant,'exit':rc,
              'compile_exit':raw.get('compile_exit'),'run_exit':raw.get('run_exit'),
              'status':'NOTRUN' if rc==3 else 'PASS' if rc==0 else 'FAIL',
              'checks':int(match[1]) if match else None,
              'failures':int(match[2]) if match else None,
              'added_checks':int(match[3]) if match else None,
              'added_failures':int(match[4]) if match else None,
              'output':output,'source_unchanged':source_files(source)==inputs['source_sha256'],
              'boundary':inputs['boundary']}
    result['runtime_mutant_rejected'] = bool(args.mutant and raw.get('compile_exit')==0
                                             and raw.get('run_exit')==1 and 'FAIL ' in output)
    (out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps(result,indent=2))
    return rc

def suite(args):
    out=args.output.resolve();out.mkdir(parents=True,exist_ok=False)
    results=[]
    plan = [('baseline',args.mode)] + [(n,args.mode) for n in MUTATIONS]
    if args.mode != 'native': plan += [('apple-notrun','native')]
    for name, mode in plan:
        cmd=[sys.executable,str(HERE/'run.py'),'--source',str(args.source.resolve()),
             '--output',str(out/name),'--mode',mode]
        if name in MUTATIONS:cmd += ['--mutant',name]
        p=subprocess.run(cmd,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,timeout=1020)
        (out/(name+'.driver.log')).write_text(p.stdout+p.stderr)
        rpath=out/name/'RESULT.json'
        result=json.loads(rpath.read_text()) if rpath.exists() else {'status':'ERROR','exit':p.returncode}
        results.append({'name':name,**result})
    baseline=results[0]
    rejected=sum(r.get('runtime_mutant_rejected',False) for r in results)
    passed=baseline.get('checks',0)-baseline.get('failures',0) if baseline.get('checks') is not None else 0
    summary={'baseline_passed':passed,'baseline_failed':baseline.get('failures'),
             'added_checks':baseline.get('added_checks'),'mutants':len(MUTATIONS),
             'runtime_rejected':rejected,'native_exit':baseline['exit'] if args.mode=='native' else results[-1]['exit'],
             'all_expected':baseline['exit']==0 and rejected==len(MUTATIONS) and
                            (True if args.mode=='native' else results[-1]['exit']==3),
             'results':results}
    (out/'RESULT.json').write_text(json.dumps(summary,indent=2)+'\n')
    print(json.dumps({k:v for k,v in summary.items() if k!='results'},indent=2))
    return 0 if summary['all_expected'] else 1

def configure_stack(mode):
    """Use inherited limits on Apple/native; cap only the Linux GNU host safely."""
    soft, hard = resource.getrlimit(resource.RLIMIT_STACK)
    infinity = resource.RLIM_INFINITY
    for limit in (soft, hard):
        if type(limit) is not int or (limit != infinity and limit < 0):
            raise ValueError('invalid inherited stack limit')
    if hard != infinity and (soft == infinity or soft > hard):
        raise ValueError('inherited soft stack limit exceeds hard limit')
    target = soft
    policy = 'inherit'
    if sys.platform == 'linux' and mode in ('gnu', 'gnu-host'):
        target = 8192 * 1024 if hard == infinity else min(8192 * 1024, hard)
        policy = 'linux-gnu-bounded'
    if target != soft:
        resource.setrlimit(resource.RLIMIT_STACK, (target, hard))
    after = resource.getrlimit(resource.RLIMIT_STACK)
    if after != (target, hard):
        raise ValueError('stack limits did not match policy readback')
    return {'platform': sys.platform, 'mode': mode, 'policy': policy,
            'infinity': infinity, 'before': [soft, hard], 'after': list(after),
            'changed': target != soft}

def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--source',type=Path,default=DEFAULT_SOURCE)
    ap.add_argument('--output',type=Path,required=True)
    ap.add_argument('--mode',choices=('gnu','gnu-host','native'),default='native')
    ap.add_argument('--mutant',choices=tuple(MUTATIONS))
    ap.add_argument('--suite',action='store_true')
    ap.add_argument('--frozen-only',action='store_true')
    args=ap.parse_args()
    if not args.output.is_absolute():ap.error('--output must be absolute')
    try:
        stack = configure_stack(args.mode)
    except (OSError, ValueError) as error:
        print('STACK_POLICY_FAILED: ' + str(error), file=sys.stderr)
        return 2
    print('STACK_POLICY ' + json.dumps(stack, sort_keys=True), file=sys.stderr)
    return suite(args) if args.suite else single(args)

if __name__=='__main__':
    sys.exit(main())
