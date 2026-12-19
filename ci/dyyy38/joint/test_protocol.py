import argparse,ast,json,pathlib,subprocess,sys,tempfile,unittest,os
import contextlib,importlib.util,io,resource
from unittest.mock import patch
HERE=pathlib.Path(__file__).resolve().parent
SOURCE=None
class Protocol(unittest.TestCase):
 def test_syntax(self):
  for p in HERE.rglob('*.py'):ast.parse(p.read_text(),filename=str(p))
 def test_required_gate_and_counts(self):
  t=(HERE/'run.py').read_text();self.assertIn('sys.platform!=\'darwin\'',t);self.assertIn('APPLE_JOINT38_REQUIRED_PASS',t);self.assertIn("lay['baseline_passed']==1713",t);self.assertIn("lay['runtime_rejected']==21",t);self.assertIn("st['source_mutants_rejected']==13",t);self.assertIn("res['structural_mutants_rejected']==10",t)
 def test_no_gnu_promotion(self):
  t=(HERE/'run.py').read_text();self.assertNotIn("'--mode','gnu'",t);self.assertIn("'--mode','native'",t);self.assertIn("'--require-native'",t)
 def test_layout_native_plan(self):
  t=(HERE/'layout/run.py').read_text();self.assertIn("if args.mode != 'native': plan",t);self.assertIn('native_extra.inc',t);self.assertIn("'skip-native-receipt'",t);self.assertIn("'allow-native-transition'",t);self.assertIn("'no-nested-scan'",t);self.assertIn("'skip-outer-leave-cleanup'",t)
 def test_release_opaque_exact_and_zero_evaluation(self):
  t=(HERE/'release/run.py').read_text();self.assertIn('range',t) if False else None
  self.assertIn('i<10000',t);self.assertIn('args_evaluated=0',t);self.assertIn('xcrun',t);self.assertIn('-fobjc-arc',t);self.assertIn('SOURCE',t)
 def test_resource_native_true_framework(self):
  t=(HERE/'resources/run.py').read_text();h=(HERE/'resources/host-native.h').read_text();self.assertIn('host-native.h',t);self.assertIn('Foundation',t);self.assertIn('-fobjc-arc',t);self.assertIn('weak',h);self.assertIn('Darwin',t);self.assertIn("r['checks']==25",t)
 def test_layout_cases_portable_foundation(self):
  for name in ('layout_cases.m','preview_cases.m','guard_cases.m'):
   text=(HERE/'layout'/name).read_text()
   for token in ('->_items','->_count','->_mutation','cString'):
    with self.subTest(file=name,token=token):
     self.assertNotIn(token,text)
 def test_preflight_missing_apple(self):
  if sys.platform=='darwin':self.skipTest('This protocol case is Linux-only, real native suite still required separately')
  with tempfile.TemporaryDirectory() as td:
   out=pathlib.Path(td)/'out';p=subprocess.run([sys.executable,'-B','-S',str(HERE/'run.py'),'--source',str(SOURCE),'--output',str(out),'--require-native'],capture_output=True,text=True,timeout=60)
   self.assertEqual(p.returncode,3);r=json.loads((out/'RESULT.json').read_text());self.assertEqual(r['status'],'NOTRUN_APPLE_REQUIRED');self.assertFalse(r['native_executed']);self.assertEqual(r['steps'],[])
def stack_driver():
 spec=importlib.util.spec_from_file_location('stack_layout_under_test',HERE/'layout/run.py')
 module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module);return module

class DiagnosticAdapter(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  cls.driver=stack_driver()
  cls.product=(SOURCE/'debs/DYYY/DYYYFullscreenCoordinator.m').read_text()
 def test_ordinary_source_needs_no_diagnostic_adapter(self):
  self.assertEqual(self.driver.disabled_diagnostic_preamble('ordinary source'), '')
 def test_exact_product_disabled_macros_and_enabled_refusal(self):
  got=self.driver.disabled_diagnostic_preamble(self.product)
  disabled=self.product.split('static void DYYYLP38Mark(',1)[1].split('#else\n',1)[1].split('#endif',1)[0]
  self.assertTrue(got.endswith(disabled));self.assertEqual(got.count('#define'),3)
  self.assertIn('#error Real diagnostic helper requires',got)
  self.assertNotIn('static void DYYYLP38Mark',got)
 def test_missing_duplicate_or_changed_diagnostic_definitions_refused(self):
  mutations=[self.product.replace('static void DYYYLP38Mark(', 'static void MissingMark(',1),
             self.product+'\nstatic void DYYYLP38Mark(',
             self.product.replace('#define DYYYLP38Mark(...) do {} while (0)', '#define DYYYLP38Mark(...) (void)0',1),
             self.product.replace('#define DYYYLP38End() do {} while (0)\n','',1)]
  for text in mutations:
   with self.subTest(text_bytes=len(text)),self.assertRaises(ValueError):
    self.driver.disabled_diagnostic_preamble(text)
 def test_overlay_does_not_replace_product_or_frozen_generator_reads(self):
  source=SOURCE/'debs/DYYY';mod,root=self.driver.load_harness(source)
  frozen=root/'ci/dyyy-rotation-fix/ui/run.py';before=frozen.read_bytes()
  self.driver.adapted_inputs(mod,root)
  self.assertEqual(mod.ROOT.__class__.__name__,'ReadOverlay')
  self.assertEqual((mod.ROOT/'debs/DYYY/DYYYFullscreenCoordinator.m').read_text(),self.product)
  self.assertEqual((mod.HERE/'run.py').read_text(),before.decode())
  self.assertEqual(frozen.read_bytes(),before)
  base=(mod.ROOT/'ci/dyyy-four-work/tests/rotation_host_support.h').read_text()
  self.assertTrue(base.startswith(self.driver.disabled_diagnostic_preamble(self.product)))

 def test_exact_measurement_method_checks_enabled_diagnostic_arguments(self):
  mod,_=self.driver.load_harness(SOURCE/'debs/DYYY')
  method=mod.method(self.product,'+ (CGRect)previewContentBounds:')
  old='for (NSUInteger depth=0;p && p!=page && depth<24;depth++,p=p.superview) {'
  new='NSUInteger depth=0;\n        for (;p && p!=page && depth<24;depth++,p=p.superview) {'
  self.assertEqual(method.count(new),1)
  prefix='''
#include <math.h>
#include <stddef.h>
typedef unsigned long NSUInteger;
typedef double CGFloat;
typedef signed char BOOL;
typedef struct { CGFloat x,y; } CGPoint;
typedef struct { CGFloat width,height; } CGSize;
typedef struct { CGPoint origin; CGSize size; } CGRect;
#define nil ((id)0)
#define YES ((BOOL)1)
#define MIN(a,b) ((a)<(b)?(a):(b))
#define MAX(a,b) ((a)>(b)?(a):(b))
static const CGRect CGRectNull={{INFINITY,INFINITY},{0,0}};
static const CGRect CGRectZero={{0,0},{0,0}};
static CGRect CGRectMake(CGFloat x,CGFloat y,CGFloat w,CGFloat h){return (CGRect){{x,y},{w,h}};}
static CGFloat CGRectGetMaxX(CGRect r){return r.origin.x+r.size.width;}
static CGFloat CGRectGetMaxY(CGRect r){return r.origin.y+r.size.height;}
static BOOL CGPointEqualToPoint(CGPoint a,CGPoint b){return a.x==b.x&&a.y==b.y;}
@class NSString,UIWindow;
__attribute__((objc_root_class))
@interface NSObject
+ (Class)class;
- (BOOL)isKindOfClass:(Class)c;
@end
@interface UIView:NSObject
@property(assign) UIView *superview;
@property(assign) UIWindow *window;
@property CGPoint center;
@property CGRect bounds;
@property BOOL hidden;
@property CGFloat alpha;
@property BOOL isAccessibilityElement;
@property(assign) id subviews;
- (CGPoint)convertPoint:(CGPoint)p toView:(UIView *)view;
- (CGRect)convertRect:(CGRect)r toView:(UIView *)view;
@end
@interface UIWindow:UIView @end
@interface UIScrollView:UIView @end
@interface UILabel:UIView @end
@interface UIControl:UIView @end
@interface DYYYFullscreenPlayerState:NSObject
@property BOOL previewShifted;
@property(assign) UIView *previewPage,*previewParent;
@property CGPoint previewAppliedCenter,previewNativeCenter;
@end
extern Class NSClassFromString(NSString *name);
extern id objc_getAssociatedObject(id object,const void *key);
static void DYYYLP38Mark(const char *,UIView *,UIView *,CGRect,double,double);
@interface DYYYFullscreenGeometry:NSObject
+ (BOOL)isFiniteLayoutRect:(CGRect)rect;
@end
@interface DYYYFullscreenCoordinator:NSObject @end
@implementation DYYYFullscreenCoordinator
'''
  with tempfile.TemporaryDirectory(prefix='dyyy38-enabled-scope-') as td:
   for name,body,want in [('fixed',method,0),('old-scope',method.replace(new,old,1),1)]:
    with self.subTest(case=name):
     unit=pathlib.Path(td)/(name+'.m');unit.write_text(prefix+body+'\n@end\n')
     p=subprocess.run(['clang','-x','objective-c','-fsyntax-only',str(unit)],capture_output=True,text=True,timeout=180)
     if want==0:self.assertEqual(p.returncode,0,p.stderr)
     else:
      self.assertNotEqual(p.returncode,0)
      self.assertIn("undeclared identifier 'depth'",p.stderr)
 def test_host_preamble_really_refuses_enabled_diagnostics(self):
  code=self.driver.disabled_diagnostic_preamble(self.product)
  enabled=subprocess.run(['clang','-x','c','-fsyntax-only','-DDYYY_LIVE_PREVIEW_DIAGNOSTICS=1','-'],input=code,capture_output=True,text=True,timeout=60)
  self.assertNotEqual(enabled.returncode,0)
  self.assertIn('Real diagnostic helper requires',enabled.stderr)
  # No-op macros must discard arguments rather than evaluating getters or writes.
  disabled=subprocess.run(['clang','-x','c','-fsyntax-only','-'],input=code+'\nvoid probe(void){DYYYLP38Begin(unknown);DYYYLP38Mark(unknown);DYYYLP38End();}\n',capture_output=True,text=True,timeout=60)
  self.assertEqual(disabled.returncode,0,disabled.stderr)

class StackPolicy(unittest.TestCase):
 @classmethod
 def setUpClass(cls):cls.driver=stack_driver()
 def invoke(self,platform,mode,soft,hard,infinity=-1,set_error=None,read_error=None,after=None):
  state=[soft,hard];calls=[];reads=[]
  def get(which):
   self.assertEqual(which,resource.RLIMIT_STACK);reads.append(which)
   if read_error is not None:raise read_error
   if len(reads)>1 and after is not None:return after
   return tuple(state)
  def put(which,pair):
   self.assertEqual(which,resource.RLIMIT_STACK);calls.append(pair)
   if set_error is not None:raise set_error
   self.assertEqual(pair[1],hard)
   if hard!=infinity and (pair[0]==infinity or pair[0]>hard):raise ValueError('soft exceeds hard')
   state[:]=pair
  with contextlib.ExitStack() as ctx:
   ctx.enter_context(patch.object(self.driver.sys,'platform',platform));ctx.enter_context(patch.object(self.driver.resource,'RLIM_INFINITY',infinity))
   ctx.enter_context(patch.object(self.driver.resource,'getrlimit',get));ctx.enter_context(patch.object(self.driver.resource,'setrlimit',put))
   report=self.driver.configure_stack(mode)
  return report,calls,reads
 def test_original_cloud_expression_rejected_under_contract(self):
  old_call='resource.setrlimit(resource.RLIMIT_STACK,(8192*1024,resource.getrlimit(resource.RLIMIT_STACK)[1]))'
  def reject(which,pair):
   self.assertEqual(which,resource.RLIMIT_STACK)
   if pair[0]>pair[1]:raise ValueError('current limit exceeds maximum limit')
  with patch.object(resource,'getrlimit',return_value=(524288,1048576)),patch.object(resource,'setrlimit',side_effect=reject):
   with self.assertRaisesRegex(ValueError,'current limit exceeds maximum limit'):exec(old_call,{'resource':resource})
  report,calls,_=self.invoke('darwin','native',524288,1048576)
  self.assertEqual(calls,[]);self.assertEqual(report['after'],[524288,1048576])
 def test_darwin_inherits_low_limit_for_all_modes(self):
  for mode in ('native','gnu','gnu-host'):
   with self.subTest(mode=mode):
    report,calls,reads=self.invoke('darwin',mode,524288,1048576)
    self.assertEqual(report['after'],[524288,1048576]);self.assertEqual(calls,[]);self.assertEqual(len(reads),2);self.assertEqual(report['policy'],'inherit')
 def test_linux_native_also_inherits(self):
  report,calls,_=self.invoke('linux','native',1024,4096);self.assertEqual(calls,[]);self.assertFalse(report['changed'])
 def test_other_hosts_inherit(self):
  for host in ('freebsd','unknown'):
   report,calls,_=self.invoke(host,'gnu',1024,4096);self.assertEqual(calls,[]);self.assertEqual(report['after'],[1024,4096])
 def test_linux_gnu_respects_hard_limit(self):
  for mode in ('gnu','gnu-host'):
   for hard in (0,1024,1048576,4194304,8388608,16777216):
    soft=0 if hard==0 else hard//2
    with self.subTest(mode=mode,hard=hard):
     report,calls,_=self.invoke('linux',mode,soft,hard)
     target=min(8388608,hard);self.assertEqual(report['after'],[target,hard]);self.assertEqual(calls,[] if target==soft else [(target,hard)])
 def test_equal_limits_do_not_set(self):
  report,calls,_=self.invoke('linux','gnu',8388608,8388608);self.assertEqual(calls,[]);self.assertFalse(report['changed'])
 def test_linux_large_soft_is_bounded_without_lowering_hard(self):
  report,calls,_=self.invoke('linux','gnu',33554432,67108864);self.assertEqual(calls,[(8388608,67108864)]);self.assertTrue(report['changed'])
 def test_unlimited_constants_are_compared_not_assumed_negative(self):
  for infinity in (-1,-3,(1<<63)-1):
   for mode,platform in [('gnu','linux'),('native','darwin')]:
    with self.subTest(infinity=infinity,platform=platform):
     report,calls,_=self.invoke(platform,mode,infinity,infinity,infinity)
     target=8388608 if platform=='linux' else infinity
     self.assertEqual(report['after'],[target,infinity]);self.assertEqual(calls,[(target,infinity)] if platform=='linux' else [])
 def test_finite_soft_unlimited_hard(self):
  report,calls,_=self.invoke('linux','gnu',4096,-1);self.assertEqual(calls,[(8388608,-1)]);self.assertEqual(report['before'],[4096,-1])
 def test_invalid_or_inconsistent_limits_fail_closed(self):
  for soft,hard in [(-2,4096),(4096,-2),(-1,4096),(8192,4096),(True,4096),(4096.0,8192)]:
   with self.subTest(soft=soft,hard=hard):
    with self.assertRaises(ValueError):self.invoke('darwin','native',soft,hard)
 def test_get_and_set_errors_propagate(self):
  for error in [OSError('read denied'),ValueError('invalid resource')]:
   with self.subTest(error=type(error).__name__):
    with self.assertRaises(type(error)):self.invoke('linux','gnu',1024,4096,read_error=error)
  for error in [PermissionError('set denied'),ValueError('set refused')]:
   with self.subTest(error=type(error).__name__):
    with self.assertRaises(type(error)):self.invoke('linux','gnu',1024,4096,set_error=error)
 def test_readback_mismatch_is_not_success(self):
  with self.assertRaisesRegex(ValueError,'readback'):self.invoke('linux','gnu',1024,4096,after=(1024,4096))
 def test_keyboard_cancel_is_not_swallowed(self):
  with self.assertRaises(KeyboardInterrupt):self.invoke('linux','gnu',1024,4096,read_error=KeyboardInterrupt())
 def test_main_reports_limits_before_real_entry_and_failures_stop(self):
  with tempfile.TemporaryDirectory() as td:
   out=pathlib.Path(td)/'new';args=['run.py','--source',str(SOURCE/'debs/DYYY'),'--output',str(out),'--mode','native']
   for error in (None,OSError('denied'),ValueError('bad')):
    with self.subTest(error=error),contextlib.ExitStack() as ctx:
     calls=[];stream=io.StringIO()
     ctx.enter_context(patch.object(sys,'argv',args));ctx.enter_context(contextlib.redirect_stderr(stream))
     configure=ctx.enter_context(patch.object(self.driver,'configure_stack',side_effect=error,return_value={'policy':'inherit','before':[1,2],'after':[1,2]}))
     ctx.enter_context(patch.object(self.driver,'single',side_effect=lambda a:calls.append(a.mode) or 3))
     code=self.driver.main();configure.assert_called_once_with('native')
     self.assertEqual(code,3 if error is None else 2);self.assertEqual(calls,['native'] if error is None else [])
     self.assertIn('STACK_POLICY ' if error is None else 'STACK_POLICY_FAILED:',stream.getvalue());self.assertFalse(out.exists())
 def test_argument_errors_happen_before_resource_changes(self):
  with patch.object(sys,'argv',['run.py','--output','relative']),patch.object(self.driver,'configure_stack') as configure,contextlib.redirect_stderr(io.StringIO()):
   with self.assertRaises(SystemExit):self.driver.main()
   configure.assert_not_called()

if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--source',required=True);a,rest=p.parse_known_args();SOURCE=pathlib.Path(a.source).resolve();unittest.main(argv=[sys.argv[0]]+rest,verbosity=2)
