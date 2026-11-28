"""Execute production exit event-handler statements on a host C fake.
Only ObjC property/literal syntax is lowered. Dispatch, bindings, scene and
logger are boundaries. Unknown production calls fail the host compile.
"""
import pathlib, re, subprocess, tempfile, unittest

COMMON = pathlib.Path(__file__).resolve().parents[1] / 'Common'


def unit():
    watcher = (COMMON / 'PXWindowExitWatch.inc').read_text()
    start = 'dispatch_source_set_event_handler(source, ^{'
    assert watcher.count(start) == 1
    body = watcher.split(start)[1].split('\n    });', 1)[0]
    for old, new in [('ticket.exitSource', 'ticket->exitSource'), ('ticket.bridge', 'ticket->bridge'), ('@"', '"')]:
        body = body.replace(old, new)
    return '''#include <assert.h>
#include <string.h>
#include <sys/types.h>
typedef int BOOL;
typedef struct { int pid; } Scene, *id;
typedef struct { int bits, cancels; } Source, *dispatch_source_t;
typedef struct { Source *exitSource; Scene *bridge; int active; } PXWMContext;
#define nil 0
#define DISPATCH_PROC_EXIT 8
#define dispatch_source_get_data(s) ((s)->bits)
#define dispatch_source_cancel(s) (++(s)->cancels)
#define PXWMExitBindingMatches(c) ((c)->active)
#define PXWMObject(b,k) (b)
#define PXWMScenePID(s) ((s)?(s)->pid:0)
static const char *logs[8]; static int n;
/* No cleanup stub: adding a cleanup call back must fail -Werror. */
#define PXWMLog(c,k,d) (logs[n++]=(k))
static void fire(Source *weakSource, PXWMContext *weak, Scene *weakScene, int pid){
''' + body + '''\n}
static void observed(const char *outcome){assert(n==2 && !strcmp(logs[0],"host_process_exit") && !strcmp(logs[1],outcome));n=0;}
int main(int argc,char **argv){assert(argc==2); const char *k=argv[1];
Source a={8,0},b={8,0};Scene app={11},other={22};PXWMContext A={&a,&app,1},B={&b,&other,1};
const char *stale="exit_stale_or_unmatched_no_teardown",*unknown="exit_without_user_quit_no_close_request";
if(!strcmp(k,"background")){for(int bit=0;bit<8;++bit){a.bits=bit;fire(&a,&A,&app,11);assert(!n && !a.cancels && A.exitSource==&a);}return 0;}
if(!strcmp(k,"reopen")){A.exitSource=&b;fire(&a,&A,&app,11);observed(stale);assert(A.exitSource==&b && !b.cancels);return 0;}
if(!strcmp(k,"stale")){for(int i=0;i<4;i++){A=(PXWMContext){&a,&app,1};if(i==0)A.active=0;if(i==1)A.bridge=0;if(i==2)A.bridge=&other;if(i==3)app.pid=22;fire(&a,&A,&app,11);observed(stale);}return 0;}
fire(&a,&A,&app,11);observed(unknown);assert(!A.exitSource && a.cancels==1 && B.exitSource==&b && !b.cancels);
if(!strcmp(k,"batch")){fire(&b,&B,&other,22);observed(unknown);assert(!B.exitSource && b.cancels==1);}
else if(!strcmp(k,"duplicate")){fire(&a,&A,&app,11);observed(stale);}else {assert(!strcmp(k,"single"));}
return 0;}
'''


class ExitWatcher(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = tempfile.TemporaryDirectory(); cls.addClassCleanup(tmp.cleanup)
        path = pathlib.Path(tmp.name); src = path/'host.c'; cls.exe = path/'host'
        src.write_text(unit()); subprocess.run(['cc','-std=c11','-Wall','-Wextra','-Werror',str(src),'-o',str(cls.exe)],check=True)

    def case(self, name): subprocess.run([str(self.exe),name],check=True)
    def test_background(self): self.case('background')
    def test_single(self): self.case('single')
    def test_batch(self): self.case('batch')
    def test_reopen(self): self.case('reopen')
    def test_duplicate(self): self.case('duplicate')
    def test_stale(self): self.case('stale')

    def test_watcher_payload_schema(self):
        # Source audit of the watcher emitter only; not a storage execution.
        watcher=(COMMON/'PXWindowExitWatch.inc').read_text()
        self.assertEqual(re.findall(r'@"(\w+)"\s*:',watcher),['appPID','openSerial'])
        self.assertIn('@"appPID":@(pid), @"openSerial":@(c->native.serial)',watcher)
        for args in re.findall(r'PXWMLog\((.*?)\);',watcher,re.S):
            self.assertRegex(args,r'^\w+, @"[a-z_]+", (?:details|@\{\})$')
