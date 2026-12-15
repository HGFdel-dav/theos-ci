"""No iOS build: host-only replay of the actual bounded decision code."""
from pathlib import Path
import subprocess, tempfile, unittest, shutil, sys

root = Path(__file__).resolve().parents[1]
source = (root/'Prefs/PXClonePickerRefresh.m').read_text()
# Include the exact no-net-change confirmation from the production observer.
confirmation = source[source.index('    if (edited && !receipt && PXPickerNeedsConfirmation'):source.index('    if (action.dock)')]
code = r'''
#include "PXPickerReconcile.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#define NO false
static bool PXPickerNeedsConfirmation;
static PXPickerDecision pass_at(unsigned pass, bool valid, bool changed, bool drift, bool missing) {
    bool edited=true, receipt=false;
    PXPickerDecision action=PXPickerDecide(3,3,pass,valid,changed,drift,missing,receipt);
    /*CONFIRM*/
    return action;
}
int main(void) {
    unsigned budget=0, n=0;
    for (unsigned pass=0;pass<8;++pass) {
        budget+=PXPickerWaitMS(pass);
        for (unsigned v=0;v<64;++v) {
            bool stale=v&1, valid=v&2, members=v&4, defs=v&8, missing=v&16, receipt=v&32;
            PXPickerDecision d=PXPickerDecide(43, stale?42:43, pass, valid,members,defs,missing,receipt);
            if (stale || pass>5) assert(!d.next && !d.repaint && !d.request && !d.dock);
            else if (receipt) assert(!d.next && !d.request && !d.dock && d.repaint==valid);
            else {
                assert(d.next==(pass<5));
                assert(d.dock==(valid && members));
                assert(d.repaint==(valid && (members || defs)));
                assert(d.request==(!pass || ((pass==2 || pass==4) && (!valid || missing)) ||
                                   (valid && (members || (defs && missing)))));
            }
            ++n;
        }
    }
    assert(n==512 && budget==2150);
    // Simulated original picker; model save visibility and lost signals.
    // Two chat items remain selected in their original relative order.
    unsigned histories=0;
    for(unsigned when=0;when<=3;when++) for(unsigned loss=0;loss<=1;loss++)
    for(unsigned saved=0;saved<=1;saved++) for(unsigned enabled=0;enabled<=1;enabled++) {
        bool drop=loss, selected=true, def=true, visible=false, retry=false;
        const char *rows="WwB"; PXPickerNeedsConfirmation=true;
        for(unsigned i=0;i<=5;i++) {
            bool before=def;
            if(retry) {def=enabled;retry=false;}
            if(i==when) { selected=false;rows="Ww"; if(!saved) def=false; }
            PXPickerDecision d=pass_at(i,true,i==when,def!=before,!def);
            if(d.repaint) visible=def && !selected;
            if(d.request && i>=when) {
                if(drop) { drop=0; } else retry=true;
            }
            if(!enabled && i>=when && saved) {def=false; visible=false;}
        }
        assert(!selected && !strcmp(rows,"Ww"));
        assert(visible==enabled);
        ++histories;
    }
    PXPickerNeedsConfirmation=true;
    assert(!pass_at(0,true,false,false,false).repaint);
    assert(!pass_at(1,false,false,false,false).repaint);
    PXPickerDecision confirm=pass_at(2,true,false,false,false);
    assert(confirm.request && confirm.repaint && !confirm.dock);
    assert(!pass_at(3,true,false,false,false).repaint);
    assert(!PXPickerNeedsConfirmation);
    printf("states=%u simulated_histories=%u quick_plus_minus=ok\n",n,histories);
    return 0;
}
'''.replace('/*CONFIRM*/',confirmation)

class Reconcile(unittest.TestCase):
    def test_no_change_and_membership_guards(self):
        self.assertIn('PXPickerNeedsConfirmation = deleted;',source)
        self.assertIn('pass >= 2',confirmation)
        self.assertIn('PXPickerOutstanding minusSet:definitions',source)
        self.assertIn('PXPickerOutstanding unionSet:PXPickerDefinitions',source)
        self.assertNotIn('CFPreferencesSet',source)
        self.assertNotIn('setPersistentDomain',source)
        self.assertNotIn('CXHiddenItems',source)
        self.assertIn('if (ticket != PXPickerTicket) return;',source)
        self.assertIn('table.isTracking',source)
        self.assertLess(source.index('PXPickerOriginalAppear(controller,'),source.index('objc_setAssociatedObject(controller,'))

    def test_portable_decision(self):
        with tempfile.TemporaryDirectory() as tmp:
            f=Path(tmp)/'decision.c'; f.write_text(code)
            cc=shutil.which('cc') or shutil.which('clang');self.assertTrue(cc)
            for opt in ('-O0','-O2'):
                exe=Path(tmp)/'decision'
                subprocess.run([cc,'-std=c11','-Wall','-Wextra','-Werror',opt,'-I'+str(root/'Prefs'),str(f),'-o',str(exe)],check=True,timeout=120)
                got=subprocess.check_output([str(exe)],text=True,timeout=15)
                print(opt,got.strip(),flush=True)
                self.assertIn('states=512 simulated_histories=32 quick_plus_minus=ok',got)

# Exercise the exact Objective-C read-side observer and the runtime's actual
# menu writer together. Only the queues, notices, catalog and platform IO are
# simulated. Manual clock: the delayed blocks are advanced by one pass per tick.
def bridge_source():
    from test_picker_sync import insert_real_menu
    model = insert_real_menu().split('int main(void)')[0]
    reader = source[source.index('static NSArray *PXPickerLastSelection;'):source.index('static void PXPickerRequest(')]
    return model + r'''
#import "PXPickerReconcile.h"
#undef notify_post
static unsigned requests, paints, docks;
static int Post(const char *name) {
    if (!strcmp(name, PXClonePickerEdited)) ++requests;
    else { REQUIRE(!strcmp(name,"com.moxuan.parallelx.dock-updated")); ++docks; }
    return 0;
}
#define notify_post Post
static CFPropertyListRef CopyValue(CFStringRef k, CFStringRef dom) CF_RETURNS_RETAINED;
static CFPropertyListRef CopyValue(CFStringRef k, CFStringRef dom) {
    REQUIRE([(__bridge NSString *)dom isEqual:PXPXDomain]);
    return CFBridgingRetain(domain[(__bridge NSString *)k]);
}
#define CFPreferencesCopyAppValue CopyValue
@interface PXWindowMemoryStore : NSObject
+ (instancetype)shared;
- (void)diagnostic:(NSString *)event details:(NSDictionary *)values;
@end
@implementation PXWindowMemoryStore
+ (instancetype)shared { return nil; }
- (void)diagnostic:(NSString *)event details:(NSDictionary *)values { (void)event; (void)values; }
@end
static void PXPickerChanged(void) { ++paints; }
static void (^later)(void);
static void Tick(void) { void (^task)(void)=later; later=nil; REQUIRE(task!=nil); task(); }
#define dispatch_after(when,q,fn) do { (void)(when); later=[(fn) copy]; } while(0)
#define dispatch_async(q,fn) do { (fn)(); } while(0)
''' + reader + r'''
int main(void) { @autoreleasepool {
    writes=[NSMutableArray array]; events=[NSMutableArray array]; input=@{};
    catalogInput=@[App(@"books"), App(@"chat")];
    NSString *mine=PXVirtualIdentifier(@"books",@"x");
    NSArray *keep=@[PXVirtualIdentifier(@"chat",@"x"),@"normal",PXVirtualIdentifier(@"chat",@"d")];
    NSArray *plus=[keep arrayByAddingObject:mine];
    domain=[@{@"applications":plus,@"searchFavorites":@[@"saved"]} mutableCopy];
    Run(); REQUIRE(Defined(mine) && !Candidate(mine));
    PXPickerOutstanding=[NSMutableSet set];
    PXPickerObserve(++PXPickerTicket,0,NO,NO);
    for (unsigned i=0;i<12;i++) {
        requests=paints=docks=0;
        PXPickerNeedsConfirmation=YES;
        PXPickerObserve(++PXPickerTicket,0,YES,NO); // first read: still selected
        REQUIRE(requests==1 && !paints && !docks);
        domain[@"applications"]=keep; if(i%2==0) Drop(mine);
        PXPickerObserve(PXPickerTicket,0,NO,YES); // old reply before first fresh read
        REQUIRE(requests==1 && paints==1 && !docks);
        Tick(); REQUIRE(requests==2 && docks==1 && paints==2);
        if(i%2==0) {
            REQUIRE(!Candidate(mine)); Tick(); REQUIRE(requests==3);
        }
        Run(); REQUIRE(Candidate(mine) && [domain[@"applications"] isEqual:keep]);
        REQUIRE(![writes containsObject:@"applications"]);
        unsigned last=paints;
        while(later) Tick(); // no repair acknowledgment delivered
        REQUIRE((i%2!=0 || paints>last) && PXPickerOutstanding.count==0);
        REQUIRE([domain[@"searchFavorites"] isEqual:@[@"saved"]]);
        domain[@"applications"]=plus;
        PXPickerObserve(++PXPickerTicket,0,YES,NO);
        REQUIRE(docks==2 && !Candidate(mine));
        void (^old)(void)=later; later=nil;
        PXPickerObserve(++PXPickerTicket,0,NO,NO);
        last=requests; old(); REQUIRE(!later && requests==last);
    }
    // Corrupt data never advances the snapshot or fabricates a row.
    NSArray *valid=domain[@"customActions"]; domain[@"customActions"]=@[@42];
    paints=docks=0; PXPickerObserve(++PXPickerTicket,0,YES,NO);
    while(later) Tick(); REQUIRE(!paints && !docks && [PXPickerLastSelection isEqual:plus]);
    domain[@"customActions"]=valid;
    domain[@"applications"]=keep; Drop(mine);
    input=@{@"CXHiddenItems":@[@"books#x"]};
    PXPickerObserve(++PXPickerTicket,0,YES,NO);
    while(later) { Run(); Tick(); }
    REQUIRE(!Defined(mine) && [domain[@"applications"] isEqual:keep]);
    puts("PICKER_BRIDGE_OK repeated=12 stale_receipt lost_ack corrupt off");
    return 0;
} }
'''

class Bridge(unittest.TestCase):
    def test_combined_sources(self):
        joined=bridge_source()
        self.assertIn(source[source.index('static NSArray *PXPickerLastSelection;'):source.index('static void PXPickerRequest(')],joined)
        menu=(root/'Common/PXCloneMenu.m').read_text()
        self.assertIn(menu[menu.index('void PXCloneSyncMenu(void) {'):],joined)
        self.assertEqual(joined.count('int main(void)'),1)

    @unittest.skipUnless(sys.platform=='darwin','Apple Foundation bridge needs macOS')
    def test_apple_bridge(self):
        with tempfile.TemporaryDirectory() as tmp:
            path=Path(tmp)/'bridge.m';path.write_text(bridge_source());exe=Path(tmp)/'bridge'
            for opt in ('-O0','-O2'):
                subprocess.run(['xcrun','--sdk','macosx','clang',opt,'-fobjc-arc','-fblocks','-Wall','-Wextra','-Werror',
                                '-I'+str(root/'Common'),'-I'+str(root/'Prefs'),str(path),'-framework','Foundation','-o',str(exe)],check=True,timeout=90)
                out=subprocess.check_output([str(exe)],text=True,timeout=30)
                self.assertIn('PICKER_BRIDGE_OK repeated=12',out)
                print(opt,out.strip(),flush=True)
