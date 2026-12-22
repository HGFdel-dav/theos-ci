"""Native login; retain preview layout, pin exact product inputs."""
import hashlib,json,pathlib,subprocess,os,tempfile,shutil
HERE=pathlib.Path(__file__).resolve().parent
BIND=json.loads((HERE/'BINDING.json').read_bytes())
PIN=json.loads((HERE/'SOURCE-TREE.json').read_bytes())
BASE=BIND['history_base']

def sha(b):return hashlib.sha256(b).hexdigest()
def need(ok,msg):
 if not ok:raise ValueError(msg)
def git(root,*args):
 env={k:v for k,v in os.environ.items() if not k.startswith('GIT_')}
 env.update(GIT_NO_LAZY_FETCH='1',GIT_TERMINAL_PROMPT='0',GIT_CONFIG_NOSYSTEM='1',GIT_CONFIG_GLOBAL=os.devnull)
 return subprocess.check_output(['git','--no-replace-objects','-c','protocol.allow=never','-c','core.hooksPath='+os.devnull,*args],cwd=root,stderr=subprocess.PIPE,timeout=240,env=env)
def row(p):
 p=pathlib.Path(p);need(p.is_file() and not p.is_symlink(),'missing/nonregular source '+str(p));b=p.read_bytes();return dict(bytes=len(b),sha256=sha(b),mode=p.stat().st_mode&511)
def verify(root):
 root=pathlib.Path(root).resolve();c=BIND['source_commit'];parent=BIND['source_parent']
 need(git(root,'rev-parse','HEAD').decode().strip()==c,'source commit')
 need(git(root,'rev-parse','HEAD^{tree}').decode().strip()==BIND['source_tree'],'source tree')
 need(git(root,'rev-list','--parents','-n','1','HEAD').decode().split()==[c,parent],'source parent')
 need(not git(root,'status','--porcelain'),'dirty source')
 names=sorted(n for n in git(root,'ls-files','-z').decode().split('\0') if n)
 need(len(names)==1408 and set(names)==set(PIN['files']),'source inventory')
 tree={}
 for raw in git(root,'ls-tree','-r','-z','HEAD').split(b'\0'):
  if raw:
   a,n=raw.split(b'\t',1);mode,kind,oid=a.decode().split();name=n.decode();tree[name]=(mode,kind,oid)
 for n in names:
  pin=PIN['files'][n];mode,kind,oid=tree[n]
  need(pin['mode']==(int(mode,8)&0o777) and pin['type']==kind and pin['oid']==oid,'source tree pin mismatch '+n)
  if kind=='blob':need(row(root/n)=={'bytes':pin['bytes'],'sha256':pin['sha256'],'mode':pin['mode']},'source bytes/mode mismatch '+n)
  else:need(kind=='commit' and mode=='160000','unsupported source tree entry '+n)
 import sys
 sys.path.insert(0,str(HERE))
 try:
  import verify_deb
  need(pathlib.Path(verify_deb.__file__).resolve()==HERE/'verify_deb.py','unexpected package verifier')
  binding,_=verify_deb.verify_source(root/'debs/DYYY')
  need(binding['source_files']==92,'wrong product file count')
 finally:sys.path.pop(0)
 changes=set(git(root,'diff-tree','--no-renames','--name-only','-r',parent,c).decode().splitlines())
 need(BIND['approved_paths']==['debs/DYYY/AGENTS.md', 'debs/DYYY/AwemeHeaders.h', 'debs/DYYY/DYYYConstants.h', 'debs/DYYY/DYYYLoginBypassHooks.xm', 'debs/DYYY/DYYYLoginBypassManager.h', 'debs/DYYY/DYYYLoginBypassManager.m', 'debs/DYYY/DYYYLoginRepairHooks.h', 'debs/DYYY/DYYYLoginRepairHooks.m', 'debs/DYYY/DYYYSettingViewController.m', 'debs/DYYY/DYYYSettings.xm', 'debs/DYYY/Makefile', 'debs/DYYY/README.md', 'debs/DYYY/control'] and changes==set(BIND['approved_paths']),'source scope')
 xm=(root/'debs/DYYY/DYYY.xm').read_text();co=(root/'debs/DYYY/DYYYFullscreenCoordinator.m').read_text()
 need('DYYYPlaybackDiag' not in xm and 'DYYYPlaybackDiag' not in co,'temporary playback diagnostics remain')
 need(xm.count('fallbackInteractionHeightForController:self frame:frame')==1,'detail viewport fallback missing')
 need(xm.count('layoutNativeInteraction:self transitionChecked:&transitionChecked')==1 and '!transitionChecked && [DYYYFullscreenCoordinator shouldYieldNativeGeometryForView:' in xm,'one callback transition receipt missing')
 settings=(root/'debs/DYYY/DYYYSettings.xm').read_text();helper=(root/'debs/DYYY/DYYYSettingsHelper.m').read_text()
 need('viewModel.colorStyle' not in settings and 'viewModel.colorStyle' not in helper,'unsafe settings page style')
 need('return self.originalSections;' in settings.split('@catch (__unused NSException *exception)',1)[1] if '@catch (__unused NSException *exception)' in settings else False,'search exception isolation absent')
 control=(root/'debs/DYYY/control').read_text();constants=(root/'debs/DYYY/DYYYConstants.h').read_text();mk=(root/'debs/DYYY/Makefile').read_text()
 need('Version: 41.1.45' in control and '#define DYYY_VERSION @"41.1.45"' in constants,'version binding')
 need('DYYYPlaybackLayoutDiagnostic.m' not in mk and '-DDYYY_DISABLE_DIAGNOSTICS=1' in mk and '-DDYYY_STRIP_LOGS=1' in mk and '-include DYYYRelease.h' in mk,'release diagnostics/hardening binding')
 need('DYYY_KEEP_SYSTEM_NSLOG 1' in (root/'debs/DYYY/DYYYRelease.h').read_text(),'release log override binding')
 need(BIND['history_base']!=parent and git(root,'merge-base','--is-ancestor',BIND['history_base'],parent)==b'','history base ancestry')
 need('registerPreviewStacksBelow' not in co and 'previewOuter' in co and 'previewChildren' in co,'live preview nested fallback missing')
 need('if (rowMoved && !guideMoved) return;' in co,'live preview guide sync check missing')
 return dict(status='EXACT_41_1_45_SOURCE_PIN_PASS',commit=c,tree=BIND['source_tree'],parent=parent,files=len(names),changed=sorted(changes),source_manifest_sha256=sha((HERE/'SOURCE-TREE.json').read_bytes()))
def materialize(root,dest,commit=None,expected=1397):
 root=pathlib.Path(root).resolve();dest=pathlib.Path(dest).resolve();need(not dest.exists(),'history fixture exists')
 commit=commit or BIND['history_base']; entries={}
 for raw in git(root,'ls-tree','-rz',commit).split(b'\0'):
  if raw:
   a,n=raw.split(b'\t',1);mode,kind,blob=a.decode().split();need(kind=='blob' and mode in ('100644','100755'),'history tree nonregular');entries[n.decode()]=(mode,blob)
 need(len(entries)==expected,'wrong historical inventory')
 names=sorted(entries);data=b''.join(entries[n][1].encode()+b'\n' for n in names)
 batch=subprocess.check_output(['git','--no-replace-objects','-c','protocol.allow=never','cat-file','--batch'],input=data,cwd=root,stderr=subprocess.PIPE,timeout=240)
 pos=0;dest.mkdir(parents=True)
 for n in names:
  end=batch.index(b'\n',pos);h,k,size=batch[pos:end].decode().split();size=int(size);pos=end+1;b=batch[pos:pos+size];pos+=size
  need(h==entries[n][1] and k=='blob' and batch[pos:pos+1]==b'\n','history blob framing');pos+=1
  need(hashlib.sha1(b'blob '+str(len(b)).encode()+b'\0'+b).hexdigest()==h,'history blob identity')
  p=dest/n;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(b);p.chmod(int(entries[n][0],8)&511)
 need(pos==len(batch),'history trailing blob')
 db=dest/'.git';(db/'objects/info').mkdir(parents=True);(db/'refs').mkdir();(db/'HEAD').write_text(commit+'\n');(db/'config').write_text('[core]\n\tbare=false\n')
 obj=pathlib.Path(git(root,'rev-parse','--git-path','objects').decode().strip());obj=obj if obj.is_absolute() else root/obj
 (db/'objects/info/alternates').write_text(str(obj.resolve())+'\n');git(dest,'read-tree',commit)
 need(git(dest,'rev-parse','HEAD').decode().strip()==commit and not git(dest,'status','--porcelain'),'history fixture identity')
 return dict(commit=commit,files=len(names))
if __name__=='__main__':
 import sys;print(json.dumps(verify(sys.argv[1]),indent=2))
