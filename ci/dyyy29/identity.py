"""Exact 29 source identity and reversible projection to immutable 27 inputs."""
import hashlib,json,pathlib,subprocess,os,sys,tempfile
sys.dont_write_bytecode=True
HERE=pathlib.Path(__file__).resolve().parent
BIND=json.loads((HERE/'BINDING.json').read_bytes())
PIN=json.loads((HERE/'SOURCE-INPUTS.json').read_bytes())
BASE=BIND['source_parent']
def sha(b):return hashlib.sha256(b).hexdigest()
def need(ok,msg):
 if not ok:raise ValueError(msg)
def git(root,*args):
 return subprocess.check_output(['git','--no-replace-objects','-c','protocol.allow=never',*args],cwd=root,stderr=subprocess.PIPE,timeout=180,env=dict(os.environ,GIT_NO_LAZY_FETCH='1',GIT_TERMINAL_PROMPT='0'))
def row(p):
 need(p.is_file() and not p.is_symlink(),'missing/linked '+str(p));b=p.read_bytes()
 return dict(bytes=len(b),sha256=sha(b),mode=p.stat().st_mode&511)
def read(root,n):return (root/n).read_text()
def baseline(root,n):return git(root,'cat-file','blob',BASE+':'+n).decode()
HELPER='''+ (BOOL)isMixVideoCollectionView:(UIView *)view {
    if (!view) return NO;
    Class mixPanel=NSClassFromString(@"AWEMixVideoPanelDetailTableViewController");
    if (!mixPanel) return NO;
    UIViewController *owner=[DYYYUtils firstAvailableViewControllerFromView:view];
    for (NSUInteger depth=0;owner&&depth<32;depth++,owner=owner.parentViewController)
        if ([owner isKindOfClass:mixPanel]) return YES;
    // Only a confirmed collection owner matches; unknown chains keep old behavior.
    return NO;
}'''
DECL='+ (BOOL)isMixVideoCollectionView:(UIView *)view;\n'
OLD='%hook AWEMixVideoPanelMoreView\n\n- (void)setFrame:(CGRect)frame {\n    if (DYYYGetBool(@"DYYYEnableFullScreen")) {'
NEW='%hook AWEMixVideoPanelMoreView\n\n- (void)setFrame:(CGRect)frame {\n    // The collection drawer owns its bottom spacing; do not shift it by a tab bar again.\n    if (DYYYGetBool(@"DYYYEnableFullScreen") && ![DYYYFullscreenCoordinator isMixVideoCollectionView:self]) {'
def scope(root):
 p='debs/DYYY/';c=read(root,p+'DYYYFullscreenCoordinator.m')
 need(c.count(HELPER+'\n')==c.count(DECL)==1,'nonunique helper')
 c=c.replace(HELPER+'\n','',1).replace(DECL,'',1)
 need(c.count('fullscreen-native-rotation-41.1.29')==1,'version')
 need(c.replace('fullscreen-native-rotation-41.1.29','fullscreen-native-rotation-41.1.27',1)==baseline(root,p+'DYYYFullscreenCoordinator.m'),'other coordinator edits')
 c=read(root,p+'DYYY.xm');need(c.count(NEW)==1 and c.replace(NEW,OLD,1)==baseline(root,p+'DYYY.xm'),'other hook edits')
 c=read(root,p+'DYYYFullscreenCoordinator.h');need(c.count(DECL)==1 and c.replace(DECL,'',1)==baseline(root,p+'DYYYFullscreenCoordinator.h'),'other declaration edits')
 for n,a,b in [('control','Version: 41.1.27','Version: 41.1.29'),('DYYYConstants.h','#define DYYY_VERSION @"41.1.27"','#define DYYY_VERSION @"41.1.29"')]:
  old=baseline(root,p+n);need(old.count(a)==1 and read(root,p+n)==old.replace(a,b,1),'metadata edits')
def verify(root):
 root=pathlib.Path(root).resolve()
 need(git(root,'rev-parse','HEAD').decode().strip()==BIND['source_commit'],'source commit')
 need(git(root,'rev-parse','HEAD^{tree}').decode().strip()==BIND['source_tree'],'source tree')
 need(git(root,'rev-list','--parents','-n','1','HEAD').decode().split()==[BIND['source_commit'],BASE],'source parents')
 need(not git(root,'status','--porcelain'),'dirty source')
 names=sorted(n for n in git(root,'ls-files','-z').decode().split('\0') if n)
 need(set(names)==set(PIN['files']) and len(names)==1397,'source inventory')
 for n in names:need(row(root/n)==PIN['files'][n],'source changed: '+n)
 changes=set(git(root,'diff-tree','--no-commit-id','--name-only','-r',BASE,'HEAD').decode().splitlines())
 need(changes==set(PIN['approved_paths']) and len(changes)==5,'source scope')
 need(sha(git(root,'diff','--binary',BASE,'HEAD'))==BIND['source_patch_sha256'],'source patch')
 scope(root)
 return dict(status='EXACT_29_SOURCE_AND_27_PROJECTION_PASS',commit=BIND['source_commit'],tree=BIND['source_tree'],parent=BASE,files=len(names),changed=sorted(changes),frozen_sha256=sha((HERE/'SOURCE-INPUTS.json').read_bytes()))
def materialize(root,dest):
 root=pathlib.Path(root).resolve();dest=pathlib.Path(dest).resolve()
 need(not dest.exists(),'fixture exists')
 entries={}
 for raw in git(root,'ls-tree','-rz',BASE).split(b'\0'):
  if raw:
   attrs,n=raw.split(b'\t',1);mode,kind,blob=attrs.decode().split();need(kind=='blob' and mode in ('100644','100755'),'nonregular baseline');entries[n.decode()]=(mode,blob)
 need(len(entries)==1397,'wrong baseline inventory')
 names=sorted(entries);input_data=''.join(entries[n][1]+'\n' for n in names).encode()
 data=subprocess.check_output(['git','--no-replace-objects','-c','protocol.allow=never','cat-file','--batch'],input=input_data,cwd=root,stderr=subprocess.PIPE,timeout=180,env=dict(os.environ,GIT_NO_LAZY_FETCH='1'));pos=0
 dest.mkdir(parents=True)
 for n in names:
  end=data.index(b'\n',pos);h,k,size=data[pos:end].decode().split();size=int(size);pos=end+1;b=data[pos:pos+size];pos+=size
  need(h==entries[n][1] and k=='blob' and data[pos:pos+1]==b'\n','blob framing');pos+=1
  need(hashlib.sha1(b'blob '+str(len(b)).encode()+b'\0'+b).hexdigest()==h,'blob SHA')
  p=dest/n;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(b);p.chmod(int(entries[n][0],8)&511)
 need(pos==len(data),'trailing blob')
 db=dest/'.git';(db/'objects/info').mkdir(parents=True);(db/'refs').mkdir();(db/'HEAD').write_text(BASE+'\n');(db/'config').write_text('[core]\n\tbare=false\n')
 objects=pathlib.Path(git(root,'rev-parse','--git-path','objects').decode().strip());objects=objects if objects.is_absolute() else root/objects
 (db/'objects/info/alternates').write_text(str(objects.resolve())+'\n')
 git(dest,'read-tree',BASE)
 need(git(dest,'rev-parse','HEAD').decode().strip()==BASE and not git(dest,'status','--porcelain'),'baseline fixture identity')
 return dict(commit=BASE,files=len(names))
if __name__=='__main__':
 print(json.dumps(verify(sys.argv[1]),indent=2))
