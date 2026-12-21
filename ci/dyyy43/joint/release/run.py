from pathlib import Path
import sys,os,json,subprocess,shutil,argparse
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from common import body,SOURCE,sha
ap=argparse.ArgumentParser();ap.add_argument('--output',type=Path,required=True);ap.add_argument('--require-native',action='store_true');a=ap.parse_args();out=a.output.resolve();out.mkdir(parents=True,exist_ok=False)
if sys.platform!='darwin' or not shutil.which('xcrun'):
 (out/'RESULT.json').write_text(json.dumps({'status':'NOTRUN_APPLE_REQUIRED','compile_exit':None,'run_exit':None,'native_executed':False})+'\n');sys.exit(3)
trace=(SOURCE/'DYYYRotationTrace.m').read_text();release=trace.split('#if defined(DYYY_DISABLE_DIAGNOSTICS)',1)[1].split('#else',1)[0];release=release[release.index('/* Release:'):]
utils=(SOURCE/'DYYYUtils.m').read_text();log=utils.split('#if defined(DYYY_STRIP_LOGS)',1)[1].split('#else',1)[0];log=log[log.index('void DYYYNSLog'):]
s=(SOURCE/'DYYYFullscreenCoordinator.m').read_text();sigs=['+ (void)captureLiveLayoutDiagnosticForController:', '+ (void)captureLivePlayerGeometryEvent:', '+ (void)captureLiveContainerGeometry:', '+ (void)capturePlayerFrameProposal:', '+ (void)capturePlayerBoundsProposal:', '+ (void)capturePlayerCenterProposal:', '+ (void)captureLiveControllerCapability:'];methods=[body(s,x) for x in sigs]
text='''#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <syslog.h>
typedef NSInteger UIInterfaceOrientation;
@class UIView,UIViewController;
@protocol UIViewControllerTransitionCoordinator @end
@interface HostProbe:NSObject @end
@implementation HostProbe
- (id)valueForUndefinedKey:(NSString *)key{[NSException raise:@"UnexpectedGetter" format:@"%@",key];return nil;}
@end
@interface DYYYFullscreenCoordinator:NSObject
'''+ '\n'.join(m.split('{',1)[0]+';' for m in methods)+'\n@end\n'+release+log+'\n@implementation DYYYFullscreenCoordinator\n'+'\n'.join(methods)+'\n@end\n'
text+='''int main(void){@autoreleasepool {unsigned checks=0;int args=0;NSLog(@"%d",++args);syslog(0,"%d",++args);if(args)return 1;HostProbe *probe=[HostProbe new];id opaque=probe;
for(int i=0;i<10000;i++){CGRect r={{i,-i},{i+3,i+9}};CGPoint p={i,i+4};errno=E2BIG;
CGRect t=DYYYRotationTraceRect(opaque,opaque,r,opaque);CGPoint q=DYYYRotationTracePoint(opaque,p,opaque);
if(!CGRectEqualToRect(t,r)||!CGPointEqualToPoint(q,p)||errno!=E2BIG)return 1;
if(DYYYRotationTraceBegin(opaque,CGSizeZero,opaque)||DYYYRotationTraceBefore(opaque,opaque,r)||DYYYRotationTraceEnabled()||DYYYRotationTraceActive())return 1;
DYYYRotationTraceBound(opaque,1,YES);DYYYRotationTraceEnd(opaque,1,YES);DYYYRotationTraceLeave(opaque);DYYYRotationTraceContainer(opaque,opaque,opaque,0);DYYYRotationTraceAfter(opaque,1,YES);DYYYRotationTraceForward(opaque,opaque,r,opaque);DYYYNSLog(opaque);
[DYYYFullscreenCoordinator capturePlayerFrameProposal:opaque proposed:r];[DYYYFullscreenCoordinator capturePlayerBoundsProposal:opaque proposed:r];[DYYYFullscreenCoordinator capturePlayerCenterProposal:opaque proposed:p];[DYYYFullscreenCoordinator captureLivePlayerGeometryEvent:opaque view:opaque];[DYYYFullscreenCoordinator captureLiveContainerGeometry:opaque media:opaque phase:opaque orientation:0];[DYYYFullscreenCoordinator captureLiveControllerCapability:opaque];[DYYYFullscreenCoordinator captureLiveLayoutDiagnosticForController:opaque source:opaque phase:opaque];checks++;}
printf("RELEASE38 checks=%u failures=0 args_evaluated=%d\\n",checks,args);return 0;}}
'''
(out/'release.m').write_text(text)
cmd=['xcrun','clang','-fobjc-arc','-fblocks','-framework','Foundation','-framework','CoreGraphics','-include',str(SOURCE/'DYYYRelease.h'),'-DDYYY_STRIP_LOGS=1','-DDYYY_DISABLE_DIAGNOSTICS=1',str(out/'release.m'),'-o',str(out/'release')]
with (out/'compile.log').open('wb') as f:p=subprocess.run(cmd,stdout=f,stderr=subprocess.STDOUT,timeout=180)
r={'status':'FAIL','compile_exit':p.returncode,'native_executed':True,'source_sha256':{n:sha((SOURCE/n).read_bytes()) for n in ['DYYYRotationTrace.m','DYYYFullscreenCoordinator.m','DYYYUtils.m','DYYYRelease.h']},'generated_sha256':sha(text.encode()),'boundary':'Apple Foundation/ARC and CoreGraphics with synthetic opaque objects; exact release bodies, not UIKit or iOS display.'}
if not p.returncode:
 with (out/'run.log').open('wb') as f:q=subprocess.run([str(out/'release')],stdout=f,stderr=subprocess.STDOUT,timeout=60)
 result=(out/'run.log').read_text();r.update(run_exit=q.returncode,output=result)
 if q.returncode==0 and result=='RELEASE38 checks=10000 failures=0 args_evaluated=0\n':r['status']='APPLE_RELEASE43_PASS'
(out/'RESULT.json').write_text(json.dumps(r,indent=2)+'\n');print(json.dumps(r,indent=2));sys.exit(0 if r['status']=='APPLE_RELEASE43_PASS' else 1)
