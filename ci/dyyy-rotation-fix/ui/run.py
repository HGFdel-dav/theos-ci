#!/usr/bin/env python3
"""Extract and replay real 41.1.24 fullscreen coordinator methods under GNU ObjC."""
from pathlib import Path
import argparse, hashlib, json, re, subprocess, tempfile, datetime, os, shutil, sys
HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[2]
SOURCE=ROOT/'debs/DYYY'
SIGS=['+ (BOOL)isLiveTransitionActiveForController:', '+ (NSUInteger)beginLiveTransition:', '+ (void)endLiveTransition:', '+ (void)leaveLiveTransition:', '+ (BOOL)shouldYieldNativeGeometryForView:', '+ (void)layoutFeedTable:', '+ (void)applyFeedTable:', '+ (BOOL)liveMediaIsStable:', '+ (void)observeLivePlayer:', '+ (void)refreshLiveMedia:', '+ (DYYYFullscreenPlayerState *)state:']
SIGS+=['+ (CGFloat)heightForDetailRow:', '+ (void)reconcileDetailPaging:']
SIGS+=['+ (NSString *)contentSourceForController:', '+ (BOOL)isHomeFeed:', '+ (void)resizeHomeFeed:', '+ (void)queueHomeFeed:', '+ (void)requestHomeFeed:']
SIGS+=['+ (void)layoutFeedPreview:', '+ (BOOL)hasPreviewInFeed:', '+ (CGRect)feedViewport:', '+ (CGRect)homeTarget:', '+ (void)restoreFeedClip:', '+ (void)updateFeedClip:']
GEOM=['+ (BOOL)isFiniteLayoutRect:', '+ (CGRect)feedFrame:', '+ (CGRect)aspectFit:']
def digest(b): return hashlib.sha256(b).hexdigest()
def method(text,sig):
    hits=[m.start() for m in re.finditer(re.escape(sig),text)]
    hits=[i for i in hits if text.find('{',i)>=0 and (text.find(';',i)<0 or text.find('{',i)<text.find(';',i))]
    if len(hits)!=1: raise ValueError(f'{sig}: expected one definition, saw {len(hits)}')
    start=hits[0]; opening=text.index('{',start); level=0
    tok=re.compile(r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|[{}]')
    for m in tok.finditer(text,opening):
        if m[0]=='{': level+=1
        elif m[0]=='}':
            level-=1
            if not level:return text[start:m.end()]
    raise ValueError(f'unbalanced {sig}')
def extract():
    c=(SOURCE/'DYYYFullscreenCoordinator.m').read_text(); g=(SOURCE/'DYYYFullscreenGeometry.m').read_text()
    state=c.split('@interface DYYYFullscreenPlayerState : NSObject',1)[1].split('@end',1)[0]
    props=[]
    for line in state.splitlines():
        m=re.fullmatch(r'@property\([^)]*\) (.+?)(\w+);',line.strip())
        if m:
            typ,name=m.groups();typ=typ.strip()
            if '*' in typ and typ not in ('UIView *','UIWindow *','UIViewController *'): typ='id'
            props.append((typ,name))
    methods=[method(c,s) for s in SIGS]; geoms=[method(g,s) for s in GEOM]
    return c,g,props,methods,geoms

def run(outdir, source=SOURCE, mode='native', mutant=None):
    global SOURCE
    SOURCE=Path(source)
    outdir=Path(outdir)
    if not outdir.is_absolute(): raise ValueError('--output must be ABS_DIR')
    if mode=='native' and (sys.platform!='darwin' or not shutil.which('xcrun')):
        outdir.mkdir(parents=True,exist_ok=False)
        result={'status':'BLOCKED_NATIVE_APPLE_REQUIRED','pass':False,'detail':'No Apple Foundation/ARC host in this environment. GNU fake-UIKit replay is not the native CI gate; Use an Apple host with xcrun for Foundation and CoreGraphics.'}
        (outdir/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n')
        print(json.dumps(result,indent=2));return 3
    if mutant:
        csrc=SOURCE/'DYYYFullscreenCoordinator.m';raw=csrc.read_text()
        edits={
          'feed-edge':'bounds.size.height+=gap;',
          'home-resume':'if (s.homeWaits>0 &&',
          'feed-snapshot':'!CGRectEqualToRect(currentTable.frame,current) ||',
          'identity-transition':'if (transition && (feed || !CGAffineTransformIsIdentity(transition.targetTransform))) return YES;',
          'live-media-map':'[(id<DYYYLiveMediaAccess>)container mediaContainer]!=media'
        }
        if mutant not in edits: raise ValueError('unknown mutation '+mutant)
        token=edits[mutant]
        if mutant=='home-resume': changed=raw.replace(token,'if (NO &&',1)
        elif mutant=='feed-edge': changed=raw.replace(token,'',1)
        elif mutant=='feed-snapshot': changed=raw.replace(token,'',1)
        elif mutant=='identity-transition': changed=raw.replace(token,'if (transition && !CGAffineTransformIsIdentity(transition.targetTransform)) return YES;',1)
        else: changed=raw.replace(token,'NO')
        if changed==raw: raise ValueError('mutation anchor not found: '+mutant)
        raw=changed
        if mutant=='live-media-map':
            # Remove observe's early identity rejection too, leaving downstream stability gate as the target.
            raw=raw.replace('[(id<DYYYLiveMediaAccess>)container mediaContainer]!=media) return;','NO) return;',1)
        with tempfile.TemporaryDirectory(prefix='dyyy-ui-mutant-') as td:
            cand=Path(td);shutil.copy2(SOURCE/'DYYYFullscreenGeometry.m',cand/'DYYYFullscreenGeometry.m');(cand/'DYYYFullscreenCoordinator.m').write_text(raw)
            return run(outdir,cand,mode,None)
    outdir.mkdir(parents=True,exist_ok=False)
    c,g,props,methods,geoms=extract()
    files={p.name:digest(p.read_bytes()) for p in [SOURCE/'DYYYFullscreenCoordinator.m',SOURCE/'DYYYFullscreenGeometry.m']}
    decl='@interface DYYYFullscreenPlayerState:NSObject {\n'+''.join(f'{t} _{n};\n' for t,n in props)+'}\n'+''.join(f'@property(assign) {t} {n};\n' for t,n in props)+'@end\n@implementation DYYYFullscreenPlayerState\n'+''.join(f'@synthesize {n}=_{n};\n' for _,n in props)+'@end\n'
    method_decls='\n'.join(m.split('{',1)[0].rstrip()+';' for m in methods)
    geom_decls='\n'.join(m.split('{',1)[0].rstrip()+';' for m in geoms)
    wrappers='\n'.join(methods).replace('__weak','/* GNU alias, weak semantics untested */')
    geom_bodies='\n'.join(geoms)
    base=(ROOT/'ci/dyyy-four-work/tests/rotation_host_support.h').read_text()
    ext=(HERE/'support.inc').read_text()+'\n'+(HERE/'paging.inc').read_text()
    geom_class='@interface DYYYFullscreenGeometry:NSObject\n'+geom_decls+'\n@end\n@implementation DYYYFullscreenGeometry\n'+geom_bodies+'\n@end\n'
    coord_decl='@interface DYYYFullscreenCoordinator:NSObject\n'+method_decls+'\n+ (BOOL)hasCommentInWindow:(UIWindow *)v;\n+ (BOOL)usesDetailLayoutForController:(UIViewController *)c;\n+ (CGRect)frameForInteractionView:(UIView *)v proposed:(CGRect)r;\n@end\n'
    coord_impl='@implementation DYYYFullscreenCoordinator\n'+wrappers+'\n+ (BOOL)hasCommentInWindow:(UIWindow *)v{return gComment;}\n+ (BOOL)usesDetailLayoutForController:(UIViewController *)c{return c.eligible;}\n+ (CGRect)frameForInteractionView:(UIView *)v proposed:(CGRect)r{return r;}\n@end\n'
    text=base.replace('/* PRODUCTION_CLASSES */',ext+'\n'+decl+geom_class+coord_decl).replace('/* PRODUCTION_METHODS */',coord_impl)
    text='#include <stdint.h>\n'+text+'\n'+(HERE/'cases.m').read_text()
    text=text.replace('+ (id)new; + (Class)class;','+ (id)new; + (Class)class; - (Class)class;').replace('+ (Class)class{return self;}','+ (Class)class{return self;} - (Class)class{return object_getClass(self);}')
    text=text.replace('@property CGRect frame;', '+ (CGFloat)inheritedAnimationDuration;\n@property CGRect frame;')
    text=text.replace('@implementation UIView\n','@implementation UIView\n+ (CGFloat)inheritedAnimationDuration{return gAnimation;}\n')
    text=text.replace('static BOOL gMain=YES,gFS=YES,gComment=NO,gBlur=NO;', 'static BOOL gMain=YES,gFS=YES,gComment=NO,gBlur=NO,gAgreement=YES;')
    text=text.replace('return strstr(c,"CommentBlur")?gBlur:gFS;', 'return strstr(c,"UserAgreement")?gAgreement:(strstr(c,"CommentBlur")?gBlur:gFS);')
    text=text.replace('@throw [NSObject new];','@throw [NSException new];')
    text=text.replace('_frame=r;_bounds.size=r.size;_center=CGPointMake(CGRectGetMidX(r),CGRectGetMidY(r));','_frame=r;_bounds.size=r.size;_center=CGPointMake(CGRectGetMidX(r),CGRectGetMidY(r));if(gAfterFrameWrite)gAfterFrameWrite(self);')
    text=text.replace(' BOOL _reenter,',' BOOL _clip; NSUInteger _subcount; BOOL _reenter,').replace('@property BOOL hidden;', '@property BOOL hidden; @property BOOL clipsToBounds; @property(readonly) UIView *subviews; @property(readonly) NSUInteger count;',1)
    text=text.replace('@implementation UIView\n','@implementation UIView\n@synthesize clipsToBounds=_clip; -(UIView *)subviews{return self;} -(NSUInteger)count{return _subcount;}\n')
    if mode=='native':
        # Native Objective-C runtime, real copied blocks, same deterministic fake event loop.
        text=text.replace('/* GNU alias, weak semantics untested */','__weak')
        text=text.replace('[s cString]', '[s UTF8String]')
        text=text.replace('@throw [NSException new];','@throw [NSException exceptionWithName:@"ReplayError" reason:@"setter failed" userInfo:nil];')
        text=text.replace('@property(assign) id ', '@property(strong) id ')
        text=text.replace('@property(assign) UIView','@property(strong) UIView').replace('@property(assign) UIWindow','@property(strong) UIWindow').replace('@property(assign) NSString','@property(strong) NSString').replace('@property(assign) id<','@property(strong) id<')
        text=text.replace('int main(void){','static int RunCases(void){')+'\nint main(void){@autoreleasepool{return RunCases();}}\n'
    (outdir/'replay.m').write_text(text)
    manifest={'source_sha256':files,'extracted_methods':[{'signature':s,'sha256':digest(method(c,s).encode())} for s in SIGS], 'extracted_geometry':[{'signature':s,'sha256':digest(method(g,s).encode())} for s in GEOM], 'state_properties':[n for _,n in props], 'boundary':'GNU libobjc + fake UIKit/layout/dispatch; fake block ABI; weak references are strong aliases and are not validated; no Apple Foundation/ARC, true weak, UIKit or device proof.'}
    if mode=='native':manifest['boundary']='Apple Foundation/ARC and CoreGraphics; deterministic fake UIKit and queue, not an iOS build, real display or app scheduling.'
    manifest.update(mode=mode,generated_sha256=digest(text.encode()))
    (outdir/'INPUTS.json').write_text(json.dumps(manifest,indent=2)+'\n')
    cc=shutil.which('clang')
    if not cc: raise RuntimeError('clang missing; source extraction produced, native compile unavailable')
    if mode=='native':
        cmd=['xcrun','clang','-fblocks','-fobjc-arc','-fobjc-exceptions','-fexceptions','-framework','Foundation','-framework','CoreGraphics',str(outdir/'replay.m'),'-o',str(outdir/'replay')]
    else:
        inc=subprocess.check_output(['gcc','-print-file-name=include'],text=True).strip()
        cmd=[cc,'-x','objective-c','-fblocks','-fobjc-runtime=gcc','-fconstant-string-class=NXConstantString','-fobjc-exceptions','-fexceptions','-Wno-objc-property-no-attribute','-Wno-incompatible-pointer-types','-Wno-objc-root-class','-I'+inc,str(outdir/'replay.m'),'-lobjc','-lm','-o',str(outdir/'replay')]
    try: p=subprocess.run(cmd,text=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=90)
    except subprocess.TimeoutExpired as e:
        (outdir/'compile.log').write_text((e.stdout or '')+'TIMEOUT\n');raise RuntimeError('host compile timeout')
    (outdir/'compile.log').write_text(p.stdout)
    if p.returncode: raise RuntimeError(f'host compile failed ({p.returncode})')
    try:r=subprocess.run([str(outdir/'replay')],text=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=30)
    except subprocess.TimeoutExpired as e:
        (outdir/'run.log').write_text((e.stdout or '')+'TIMEOUT\n');raise RuntimeError('host replay timeout')
    (outdir/'run.log').write_text(r.stdout)
    result={'mode':mode,'command':cmd,'compile_exit':p.returncode,'run_exit':r.returncode,'output':r.stdout,'extracted_methods':[s for s in SIGS],'geometry_methods':GEOM,'boundary':manifest['boundary']}
    (outdir/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps(result,indent=2));return r.returncode
if __name__=='__main__':
    ap=argparse.ArgumentParser();ap.add_argument('--output',required=True);ap.add_argument('--mode',choices=('native','gnu-host'),default='native');ap.add_argument('--mutant',choices=('feed-snapshot','identity-transition','live-media-map','home-resume','feed-edge'));a=ap.parse_args()
    try:sys.exit(run(a.output,mode=a.mode,mutant=a.mutant))
    except Exception as e: print(f'ERROR: {e}',file=sys.stderr);sys.exit(2)
