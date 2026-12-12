#!/usr/bin/env python3
"""Compile actual extracted methods for the GNU host only, never an iOS target."""
from pathlib import Path
import argparse,hashlib,json,os,re,subprocess,sys,platform
HERE=Path(__file__).resolve().parent;ROOT=HERE.parents[2]
SIGNATURES=['+ (BOOL)shouldYieldNativeGeometryForView:', '+ (void)layoutFeedTable:', '+ (BOOL)keepsMediaHostFullscreen:', '+ (BOOL)hasCurrentNativeHostForView:', '+ (CGRect)boundsForMediaHost:', '+ (CGPoint)centerForMediaHost:', '+ (CGRect)frameForInteractionView:', '+ (DYYYFullscreenPlayerState *)state:', '+ (BOOL)hasCurrentClosedInteractionForView:', '+ (void)layoutPlayerContainer:', '+ (BOOL)layoutNativeInteraction:', '+ (void)layoutInteraction:', '+ (void)rememberInteractionGuide:']
STUB_DECLS='''
+ (BOOL)view:(UIView *)v spansWidthOf:(UIView *)p;
+ (NSArray *)interactions; + (NSArray *)tabBars; + (NSArray *)players;
+ (BOOL)isImageContentController:(UIViewController *)c;
+ (BOOL)visible:(UIView *)v;
+ (NSString *)contentSourceForController:(UIViewController *)c;
+ (void)layoutBottomBar:(UIView *)v controller:(UIViewController *)c enabled:(BOOL)b;
+ (void)layoutRootTabBar:(UIView *)v;
+ (CGRect)bottomBarRect:(UIView *)bar followingView:(UIView *)v controller:(UIViewController *)c;
'''
STUB_BODIES='''
+ (BOOL)view:(UIView *)v spansWidthOf:(UIView *)p{return v&&p&&p.bounds.size.width>0&&fabs(v.bounds.size.width-p.bounds.size.width)<=1;}
+ (NSArray *)interactions{if(!gInteractions)gInteractions=ReplayCollection();return gInteractions;}
+ (NSArray *)tabBars{if(!gTabBars)gTabBars=ReplayCollection();return gTabBars;}
+ (NSArray *)players{if(!gPlayers)gPlayers=ReplayCollection();return gPlayers;}
+ (BOOL)isImageContentController:(UIViewController *)c{return c.image;}
+ (BOOL)visible:(UIView *)v{return v.window&&!v.hidden;}
+ (NSString *)contentSourceForController:(UIViewController *)c{return c.referString;}
+ (void)layoutBottomBar:(UIView *)v controller:(UIViewController *)c enabled:(BOOL)b{}
+ (void)layoutRootTabBar:(UIView *)v{}
+ (CGRect)bottomBarRect:(UIView *)bar followingView:(UIView *)v controller:(UIViewController *)c{return [bar convertRect:bar.bounds toView:v.window];}
'''
def digest(b):return hashlib.sha256(b).hexdigest()
def method(text,sig):
 starts=[m.start() for m in re.finditer(re.escape(sig),text)]
 starts=[i for i in starts if text.find('{',i)>=0 and (text.find(';',i)<0 or text.find('{',i)<text.find(';',i))]
 assert len(starts)==1,(sig,len(starts))
 start=starts[0];opening=text.index('{',start);level=0
 # Balance code braces, ignoring strings and comments.
 token=re.compile(r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|[{}]')
 for m in token.finditer(text,opening):
  if m[0]=='{':level+=1
  elif m[0]=='}':
   level-=1
   if not level:return text[start:m.end()]
 raise ValueError('unbalanced '+sig)
def run(source,out):
 source=Path(source);out=Path(out);out.mkdir(parents=True,exist_ok=False)
 c=(source/'DYYYFullscreenCoordinator.m').read_text();geom=(source/'DYYYFullscreenGeometry.m').read_text()
 props=c.split('@interface DYYYFullscreenPlayerState : NSObject',1)[1].split('@end',1)[0]
 fields=[]
 for line in props.splitlines():
  m=re.fullmatch(r'@property\([^)]*\) (.+?)(\w+);',line)
  if not m:continue
  typ,name=m.groups();typ=typ.strip()
  if '*' in typ and not typ.startswith(('UIView *','UIWindow *','UIViewController *')):typ='id'
  fields.append((typ,name))
 decl='@interface DYYYFullscreenPlayerState:NSObject {\n'+''.join(f'{t} _{n};\n' for t,n in fields)+'}\n'+''.join(f'@property(assign) {t} {n};\n' for t,n in fields)+'@end\n@implementation DYYYFullscreenPlayerState\n'+''.join(f'@synthesize {n}=_{n};\n' for _,n in fields)+'@end\n'
 declarations=[];bodies=[];metadata=[]
 for sig in SIGNATURES:
  if sig not in c:continue
  b=method(c,sig);declarations.append(b.split('{',1)[0].rstrip()+';');bodies.append(b)
  metadata.append({'signature':sig,'sha256':digest(b.encode()),'source':'DYYYFullscreenCoordinator.m'})
 # The old binary has no dedicated Feed method or transform guard; use its real Logos body.
 xm=(source/'DYYY.xm').read_text();table=xm.split('%hook AWEFeedTableView\n',1)[1].split('%end',1)[0];hook=method(table,'- (void)layoutSubviews')
 if '+ (void)layoutFeedTable:' not in c:
  old=hook.replace('- (void)layoutSubviews','+ (void)layoutFeedTable:(UIView *)table bottomBarHeight:(CGFloat)gCurrentTabBarHeight',1).replace('%orig;','/* original UIKit layout called by harness */',1).replace('self.frame','table.frame').replace('self.superview','table.superview')
  bodies.append(old);declarations.append(old.split('{',1)[0].rstrip()+';')
  metadata.append({'signature':'AWEFeedTableView.layoutSubviews','sha256':digest(hook.encode()),'source':'DYYY.xm','adapter':'method wrapper plus self receiver and %orig removal only'})
 if '+ (BOOL)shouldYieldNativeGeometryForView:' not in c:bodies.append('+ (BOOL)shouldYieldNativeGeometryForView:(UIView *)view controller:(UIViewController *)controller {return NO;}');declarations.append('+ (BOOL)shouldYieldNativeGeometryForView:(UIView *)view controller:(UIViewController *)controller;')
 body=method(geom,'+ (CGRect)feedFrame:') if '+ (CGRect)feedFrame:' in geom else '+ (CGRect)feedFrame:(CGRect)frame inParentBounds:(CGRect)b bottomInset:(CGFloat)i {return frame;}'
 body+='\n'+method(geom,'+ (CGRect)unoccludedViewport:')
 if '+ (BOOL)isFiniteLayoutRect:' in geom:body+='\n'+method(geom,'+ (BOOL)isFiniteLayoutRect:')
 cls=decl+'@interface DYYYFullscreenGeometry:NSObject\n+ (BOOL)isFiniteLayoutRect:(CGRect)rect;\n+ (CGRect)feedFrame:(CGRect)frame inParentBounds:(CGRect)bounds bottomInset:(CGFloat)bottomInset;\n+ (CGRect)unoccludedViewport:(CGRect)viewport top:(CGFloat)top panel:(CGRect)panel gap:(CGFloat)gap;\n@end\n@implementation DYYYFullscreenGeometry\n'+body+'\n@end\n'
 cls+='@interface DYYYFullscreenCoordinator:NSObject\n'+'\n'.join(declarations)+STUB_DECLS+'\n+ (BOOL)usesFullscreenLayoutForController:(UIViewController *)c;\n+ (BOOL)usesRecommendedLayoutForController:(UIViewController *)c;\n+ (BOOL)hasCommentInWindow:(UIWindow *)w;\n@end\n'
 implementation='@implementation DYYYFullscreenCoordinator\n'+'\n'.join(bodies)+STUB_BODIES+'\n+ (BOOL)usesFullscreenLayoutForController:(UIViewController *)c{return c.eligible;}\n+ (BOOL)usesRecommendedLayoutForController:(UIViewController *)c{return c.recommended;}\n+ (BOOL)hasCommentInWindow:(UIWindow *)w{return gComment;}\n@end\n'
 support=(HERE/'rotation_host_support.h').read_text().replace('/* PRODUCTION_CLASSES */',cls).replace('/* PRODUCTION_METHODS */',implementation)
 # Baseline state lacks new fields; adding storage only lets common input seeds compile, not change its algorithm.
 if 'closedInteractionParent' not in props:
  marker='@interface DYYYFullscreenPlayerState:NSObject {\n';extras=[('UIView *','closedInteractionParent'),('CGRect','closedInteractionParentBounds'),('UIWindow *','layoutWindow'),('BOOL','mediaHostSuspended')]
  support=support.replace(marker,marker+''.join(f'{t} _{n};\n' for t,n in extras),1)
  marker='@end\n@implementation DYYYFullscreenPlayerState';support=support.replace(marker,''.join(f'@property(assign) {t} {n};\n' for t,n in extras)+marker,1)
  marker='@implementation DYYYFullscreenPlayerState\n';support=support.replace(marker,marker+''.join(f'@synthesize {n}=_{n};\n' for _,n in extras),1)
 code=('#define REPLAY_HAS_FINITE 1\n' if '+ (BOOL)isFiniteLayoutRect:' in geom else '')+support+'\n'+(HERE/'rotation_cases.m.part').read_text();p=out/'rotation-host.m';p.write_text(code)
 info={'source_files':{n:digest((source/n).read_bytes()) for n in ['DYYYFullscreenCoordinator.m','DYYYFullscreenGeometry.m','DYYY.xm']},'extracted_methods':metadata,'generated_sha256':digest(p.read_bytes()),'boundary':'GNU host with fake UIKit objects/geometry; no Apple ARC/PAC/scheduling or real display validation.'}
 (out/'INPUTS.json').write_text(json.dumps(info,indent=2)+'\n')
 inc=subprocess.check_output(['gcc','-print-file-name=include'],text=True).strip() if platform.system()!='Darwin' else ''
 cmd=['clang','-x','objective-c','-fobjc-runtime=gcc','-fconstant-string-class=NXConstantString','-fobjc-exceptions','-fexceptions','-Wno-objc-property-no-attribute','-Wno-incompatible-pointer-types','-I'+inc,str(p),'-lobjc','-lm','-o',str(out/'rotation-host')]
 if platform.system()=='Darwin':cmd=['xcrun','clang','-x','objective-c','-fobjc-exceptions','-fexceptions','-O1','-framework','Foundation','-framework','CoreGraphics',str(p),'-o',str(out/'rotation-host')]
 r=subprocess.run(cmd,capture_output=True,text=True,timeout=60);(out/'compile.log').write_text(r.stdout+r.stderr)
 result={'compile_exit':r.returncode,'command':cmd,'run_exit':None,'boundary':info['boundary']}
 if r.returncode==0:
  r=subprocess.run([str(out/'rotation-host')],capture_output=True,text=True,timeout=20);(out/'run.log').write_text(r.stdout+r.stderr);result['run_exit']=r.returncode;result['output']=r.stdout+r.stderr
 (out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n');print(json.dumps(result,indent=2));return result['compile_exit'] or result['run_exit']
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--source',required=True);p.add_argument('--output',required=True);a=p.parse_args();raise SystemExit(run(a.source,a.output))
