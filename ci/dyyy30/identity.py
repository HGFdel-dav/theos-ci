"""Exact 41.1.30 source pin and reversible projection to shipped 41.1.29."""
import hashlib,json,pathlib,subprocess,os,tempfile,shutil
HERE=pathlib.Path(__file__).resolve().parent
BIND=json.loads((HERE/'BINDING.json').read_bytes())
PIN=json.loads((HERE/'SOURCE-TREE.json').read_bytes())
MAP=json.loads((HERE/'instrumentation-map.json').read_bytes())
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
def verify_projection(root):
 proj={}
 for fn,expected_count in [('DYYY.xm',8),('DYYYFullscreenCoordinator.m',6)]:
  p='debs/DYYY/'+fn;text=(root/p).read_text();removed=[]
  for item in reversed(MAP):
   if item['new'] in text:
    need(text.count(item['new'])==1,'nonunique inverse block '+item['label']);text=text.replace(item['new'],item['old'],1);removed.append(item['label'])
  need(len(removed)==expected_count,'inverse block count '+fn)
  base=git(root,'show',BIND['source_parent']+':'+p)
  need(text.encode()==base,'layout projection does not equal shipped 41.1.29 '+fn)
  proj[fn]=dict(exact_baseline=True,reversed_blocks=len(removed),baseline_sha256=sha(base))
 return proj
def verify(root):
 root=pathlib.Path(root).resolve();c=BIND['source_commit'];parent=BIND['source_parent']
 need(git(root,'rev-parse','HEAD').decode().strip()==c,'source commit')
 need(git(root,'rev-parse','HEAD^{tree}').decode().strip()==BIND['source_tree'],'source tree')
 need(git(root,'rev-list','--parents','-n','1','HEAD').decode().split()==[c,parent],'source parent')
 need(not git(root,'status','--porcelain'),'dirty source')
 names=sorted(n for n in git(root,'ls-files','-z').decode().split('\0') if n)
 need(len(names)==1400 and set(names)==set(PIN['files']),'source inventory')
 tree={}
 for raw in git(root,'ls-tree','-r','-z','HEAD').split(b'\0'):
  if raw:
   a,n=raw.split(b'\t',1);mode,kind,oid=a.decode().split();name=n.decode();tree[name]=(mode,kind,oid)
 for n in names:
  pin=PIN['files'][n];mode,kind,oid=tree[n]
  need(pin['mode']==(int(mode,8)&0o777) and pin['type']==kind and pin['oid']==oid,'source tree pin mismatch '+n)
  if kind=='blob':need(row(root/n)=={'bytes':pin['bytes'],'sha256':pin['sha256'],'mode':pin['mode']},'source bytes/mode mismatch '+n)
  else:need(kind=='commit' and mode=='160000','unsupported source tree entry '+n)
 changes=set(git(root,'diff-tree','--no-renames','--name-only','-r',parent,c).decode().splitlines())
 need(changes==set(BIND['approved_paths']) and len(changes)==8,'source scope')
 proj=verify_projection(root)
 control=(root/'debs/DYYY/control').read_text();constants=(root/'debs/DYYY/DYYYConstants.h').read_text();mk=(root/'debs/DYYY/Makefile').read_text()
 need('Version: 41.1.30' in control and '#define DYYY_VERSION @"41.1.30"' in constants,'version binding')
 need(mk.count('DYYYPlaybackLayoutDiagnostic.m')==1,'diagnostic implementation absent/duplicate in Makefile')
 need(BIND['history_base']!=parent and git(root,'merge-base','--is-ancestor',BIND['history_base'],parent)==b'','history base ancestry')
 return dict(status='EXACT_41_1_30_SOURCE_AND_LAYOUT_PROJECTION_PASS',commit=c,tree=BIND['source_tree'],parent=parent,files=len(names),changed=sorted(changes),projection=proj,source_manifest_sha256=sha((HERE/'SOURCE-TREE.json').read_bytes()))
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
