#!/usr/bin/env python3
"""Source checks shared by local preflight and both clean cloud checkouts."""
from pathlib import Path
import hashlib, json, os, re, stat, subprocess, sys

BASE='0e17c4a5708e9e7b06e32b83d25a3b6f7f6bd9f6'
BRANCH='test/keyboard-unifier-package-018-independent-20261215'
WORKFLOW='.github/workflows/keyboard-compile.yml'

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def git(*args):
    return subprocess.check_output(['git',*args],text=True).strip()

def validate(root, files):
    if not __debug__: raise RuntimeError('optimized Python is not supported')
    assert files==sorted(set(files))==(root/'PUBLIC-FILES.txt').read_text().splitlines()
    assert [x for x in files if x.startswith('.github/')] == [WORKFLOW]
    assert all(re.fullmatch(r'[A-Za-z0-9_@./-]+',x) and not x.startswith('/') and
               all(k not in ('','.','..','.git','__pycache__','packages','debs','.theos') for k in x.split('/'))
               and not x.lower().endswith(('.pyc','.dylib','.deb','.ipa','.p12','.mobileprovision','.pem','.key','.env','.zip','.o')) for x in files)
    for name in files:
        p=root/name
        assert not p.is_symlink() and p.is_file() and p.resolve().is_relative_to(root.resolve()), name
        assert stat.S_IMODE(p.stat().st_mode) in (0o644,0o755),name
    protected=set(files)-{'PUBLIC-FILES.txt','SOURCE-INPUTS.sha256'}
    assert (root/'SOURCE-INPUTS.sha256').read_text()==''.join(sha(root/x)+'  '+x+'\n' for x in sorted(protected))
    assert json.loads((root/'CANDIDATE-INPUTS.json').read_text())=={n[7:]:sha(root/n) for n in files if n.startswith('plugin/')}
    units=sorted(x[7:] for x in files if x.startswith(('plugin/Sources/','plugin/Hooks/')) and x.endswith(('.c','.m','.mm','.xm')))
    make=(root/'plugin/Makefile').read_text()
    lines=[l.split('=',1)[1].split() for l in make.splitlines() if l.startswith('LocalSystemKeyboardUnifier_FILES = ')]
    assert len(lines)==1 and sorted(lines[0])==units and len(units)==18
    assert 'Sources/LocalSystemKeyboardUnifierDiagnostics.m' in units
    assert 'SUBPROJECTS += LocalSystemKeyboardUnifierPrefs' in make
    assert [n for n in files if n.startswith('plugin/LocalSystemKeyboardUnifierPrefs/') and n.endswith('.m')]==['plugin/LocalSystemKeyboardUnifierPrefs/LocalSystemKeyboardUnifierRootListController.m']
    for n in (WORKFLOW,'ci/compile.sh','ci/setup.sh','ci/check_deb.sh','plugin/LocalSystemKeyboardUnifierBuild.mk'):
        assert BRANCH in (root/n).read_text(),n
    return units

if __name__=='__main__':
    root=Path.cwd()
    if not __debug__: raise SystemExit('assertions required')
    local=len(sys.argv)==3 and sys.argv[1]=='--local'
    if local:
        assert os.getenv('GITHUB_ACTIONS')!='true' and git('rev-parse','HEAD')==BASE
        out=Path(sys.argv[2]).resolve()
        assert not out.is_relative_to(root)
        files=sorted(git('ls-files','--cached','--others','--exclude-standard').splitlines())
        identity={'scope':'working copy only','base':BASE,'commit':None}
    else:
        assert len(sys.argv)==1 and os.environ['GITHUB_ACTIONS']=='true'
        assert os.environ['GITHUB_REPOSITORY']=='HGFdel-dav/theos-ci' and os.environ['GITHUB_REF']=='refs/heads/'+BRANCH
        assert os.environ['GITHUB_EVENT_NAME']=='push' and os.environ['GITHUB_RUN_ATTEMPT']=='1'
        head=git('rev-parse','HEAD')
        assert head==os.environ['GITHUB_SHA'] and git('rev-list','--parents','-1','HEAD').split()==[head,BASE]
        assert not git('status','--porcelain','--untracked-files=no')
        assert not any(x for x in git('ls-files','--others','--exclude-standard').splitlines() if not x.startswith('ci-out/'))
        files=git('ls-files').splitlines()
        identity={'scope':'clean cloud checkout','commit':head,'base':BASE,'tree':git('rev-parse','HEAD^{tree}'),'plugin_tree':git('rev-parse','HEAD:plugin')}
        out=root/'ci-out'
    units=validate(root,files)
    out.mkdir(exist_ok=True,parents=True)
    subprocess.run([sys.executable,'-B','ci/check_next.py',str(out/'next-structure')],check=True)
    identity.update(files=len(files),manifest_sha256=sha(root/'SOURCE-INPUTS.sha256'),runtime_build_requested=True,device_tested=False,user_default_enabled=False)
    (out/'SOURCE.json').write_text(json.dumps(identity,indent=2,sort_keys=True)+'\n')
    (out/'COMPILE-COVERAGE.json').write_text(json.dumps({'units':units,'missing_from_makefile':[]},indent=2)+'\n')
    print('PASS',identity['scope'],len(files),'files; test package requested, not an installation receipt')
