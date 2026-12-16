"""Actual MoreView/helper replay: Apple ARC gate, GNU preparation check only."""
import argparse,hashlib,importlib.util,json,pathlib,platform,re,shutil,subprocess,sys,time
sys.dont_write_bytecode=True
HERE=pathlib.Path(__file__).resolve().parent
def sha(b):return hashlib.sha256(b).hexdigest()
def need(c,m):
 if not c:raise ValueError(m)
MUTANTS={
 'remove-collection-guard':('hook',' && ![DYYYFullscreenCoordinator isMixVideoCollectionView:self]',''),
 'shift-no-ordinary-owner':('helper','if (!view) return NO;','return YES;\n    if (!view) return NO;'),
 'ignore-parent-owner':('helper','depth<32','depth<1'),
 'missing-class-matches':('helper','if (!mixPanel) return NO;','if (!mixPanel) return YES;'),
 'subclass-not-collection':('helper','[owner isKindOfClass:mixPanel]','object_getClass(owner)==mixPanel'),
 'unmatched-chain-matches':('helper','return NO;\n}','return YES;\n}')}
DECLS='''
@interface AWEMixVideoPanelDetailTableViewController:UIViewController @end
@implementation AWEMixVideoPanelDetailTableViewController @end
@interface CollectionChild:AWEMixVideoPanelDetailTableViewController @end
@implementation CollectionChild @end
@interface AWELiveNewPreStreamViewController:UIViewController @end
@implementation AWELiveNewPreStreamViewController @end
@interface AWEMixVideoPanelMoreView:UIView @end
@interface DYYYFullscreenCoordinator:NSObject
+ (BOOL)isMixVideoCollectionView:(UIView *)view;
+ (CGFloat)bottomOccupiedHeightForView:(UIView *)view;
+ (NSArray *)tabBars;
@end
'''
def generate(root,base,candidate,mode,mutant=None):
 spec=importlib.util.spec_from_file_location('actual_ui_reader',base/'ci/dyyy-rotation-fix/ui/run.py');u=importlib.util.module_from_spec(spec);spec.loader.exec_module(u)
 raw=(base/'ci/dyyy-four-work/tests/rotation_host_support.h').read_text()
 support=raw.split('static NSUInteger checks,failures;',1)[0]
 a='r=[DYYYFullscreenCoordinator frameForInteractionView:self proposed:r];';need(support.count(a)==1,'interceptor adapter')
 support=support.replace(a,'/* Record native superclass setter only. */',1)
 a='if(_reenter&&!_reentry){_reentry++;_origCalls++;[DYYYFullscreenCoordinator layoutFeedTable:self bottomBarHeight:83];_reentry--;}';need(support.count(a)==1,'reentry adapter');support=support.replace(a,'',1)
 a='static Class NSClassFromString(NSString *s){return objc_getClass([s cString]);}';need(support.count(a)==1,'class adapter')
 support=support.replace(a,'static BOOL gMissingMixClass;\nstatic Class NSClassFromString(NSString *s){if(gMissingMixClass&&!strcmp([s cString],"AWEMixVideoPanelDetailTableViewController"))return Nil;return objc_getClass([s cString]);}',1)
 native_lookup=''
 if mode=='native':
  support=support.replace('[s cString]','[s UTF8String]')
  for t in ('UIView','UIWindow','UIViewController','NSString','id<'):
   support=support.replace('@property(assign) '+t,'@property(strong) '+t)
  native_lookup='''\n#ifdef __APPLE__
static BOOL gMissingMixClass;
static Class D29ClassLookup(NSString *s){if(gMissingMixClass&&[s isEqualToString:@"AWEMixVideoPanelDetailTableViewController"])return Nil;return NSClassFromString(s);}
#define NSClassFromString D29ClassLookup
#endif
'''
 fixture='static UIView *MakeView('+raw.split('static UIView *MakeView(',1)[1].split('static void SeedClosed(',1)[0]
 c=(root/'debs/DYYY/DYYYFullscreenCoordinator.m').read_text();xm=(root/'debs/DYYY/DYYY.xm').read_text()
 block=xm.split('%hook AWEMixVideoPanelMoreView\n',1)[1].split('\n%end',1)[0]
 methods=dict(hook=u.method(block,'- (void)setFrame:'),helper=u.method(c,'+ (BOOL)isMixVideoCollectionView:') if candidate else '+ (BOOL)isMixVideoCollectionView:(UIView *)view { return NO; }',bottom=u.method(c,'+ (CGFloat)bottomOccupiedHeightForView:'))
 if mutant:
  key,a,b=MUTANTS[mutant];need(methods[key].count(a)==1,'mutation anchor '+mutant);methods[key]=methods[key].replace(a,b,1)
 hook=methods['hook'];need(hook.count('%orig(frame);')==1,'original setter count');hook=hook.replace('%orig(frame);','[super setFrame:frame];',1)
 coord='@implementation DYYYFullscreenCoordinator\n'+methods['helper']+'\n'+methods['bottom']+'\n+ (NSArray *)tabBars { return gTabBars; }\n@end\n'
 more='@implementation AWEMixVideoPanelMoreView\n'+hook+'\n@end\n'
 cases=(HERE/'moreview-cases.inc').read_text()
 if mode=='native':
  anchor='[(NSArray *)gTabBars addObject:f.bar];'
  need(cases.count(anchor)==1,'native mutable collection adapter')
  cases=cases.replace(anchor,'[(NSMutableArray *)gTabBars addObject:f.bar];',1)
  cases=cases.replace('int main(void){','static int RunCases(void){',1)+'\nint main(void){@autoreleasepool{return RunCases();}}\n'
 text='#define IS_CANDIDATE '+str(int(candidate))+'\n'+support.replace('/* PRODUCTION_CLASSES */',native_lookup+DECLS).replace('/* PRODUCTION_METHODS */',coord)+more+fixture+cases
 meta=dict(mode=mode,candidate=candidate,mutant=mutant,files={n:sha((root/'debs/DYYY'/n).read_bytes()) for n in ('DYYY.xm','DYYYFullscreenCoordinator.m')},methods={k:sha(v.encode()) for k,v in methods.items()},cases_sha256=sha((HERE/'moreview-cases.inc').read_bytes()),generated_sha256=sha(text.encode()),adapter_boundary='Real extracted hook/helper; synthetic UIKit/responder ownership; native Foundation ARC is not real app geometry/PAC execution.')
 return text,meta

def run(args):
 src=pathlib.Path(args.source).resolve();base=pathlib.Path(args.baseline).resolve();out=pathlib.Path(args.output).resolve()
 if args.mode=='native':need(platform.system()=='Darwin' and shutil.which('xcrun'),'Apple Foundation/ARC host required; no fallback')
 out.mkdir(parents=True,exist_ok=False);records=[]
 try:
  matrix=[('baseline-O'+str(o),base,False,o,None) for o in (0,2)]+[('candidate-O'+str(o),src,True,o,None) for o in (0,2)]+[('mutant-'+n,src,True,2,n) for n in MUTANTS]
  for label,root,candidate,opt,mutant in matrix:
   d=out/label;d.mkdir();text,meta=generate(root,base,candidate,args.mode,mutant);p=d/'replay.m';p.write_text(text);(d/'INPUTS.json').write_text(json.dumps(meta,indent=2)+'\n')
   if args.mode=='native':cmd=['xcrun','clang','-fobjc-arc','-fobjc-exceptions','-fexceptions','-O'+str(opt),'-framework','Foundation','-framework','CoreGraphics',str(p),'-o',str(d/'replay')]
   else:
    inc=subprocess.check_output(['gcc','-print-file-name=include'],text=True).strip();cmd=['clang','-x','objective-c','-fobjc-runtime=gcc','-fconstant-string-class=NXConstantString','-fobjc-exceptions','-fexceptions','-Wno-objc-property-no-attribute','-Wno-incompatible-pointer-types','-I'+inc,'-O'+str(opt),str(p),'-lobjc','-lm','-o',str(d/'replay')]
   r=subprocess.run(cmd,capture_output=True,text=True,timeout=120);(d/'compile.log').write_text(r.stdout+r.stderr)
   rec=dict(label=label,command=cmd,compile_exit=r.returncode,run_exit=None,mutant=mutant,mode=args.mode)
   need(r.returncode==0,'compile failed; not behavioral rejection '+label)
   r=subprocess.run([str(d/'replay')],capture_output=True,text=True,timeout=60);(d/'run.log').write_text(r.stdout+r.stderr);rec.update(run_exit=r.returncode,output=r.stdout+r.stderr)
   (d/'RESULT.json').write_text(json.dumps(rec,indent=2)+'\n');records.append(rec)
   if mutant:need(r.returncode==1 and 'FAIL ' in r.stderr,'mutant survived '+label)
   else:need(r.returncode==0 and re.fullmatch(r'MOREVIEW_REPLAY candidate=[01] checks=418 failures=0\n',r.stdout),'target checks failed '+label)
   print(label,r.returncode,flush=True)
  result=dict(status='APPLE_ARC_MOREVIEW_PASS' if args.mode=='native' else 'GNU_CONFIG_TARGET_PASS',mode=args.mode,records=records,normal_runs=4,mutants_killed=6,not_device_acceptance=True)
 except BaseException as e:
  (out/'RESULT.json').write_text(json.dumps(dict(status='FAILED_OR_INTERRUPTED',reason=repr(e),records=records),indent=2)+'\n');raise
 (out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n');print(result['status'],flush=True)
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--source',required=True);p.add_argument('--baseline',required=True);p.add_argument('--output',required=True);p.add_argument('--mode',choices=('native','gnu-host'),default='native');run(p.parse_args())
