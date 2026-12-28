#define main PXWMLegacyStoreHostMain
#include "window_memory_store_host.m"
#undef main
#import "../Common/PXWindowDiagnosticHistory.h"
#import "../Common/PXCloneTraceIO.h"

@interface PXWindowMemoryStore (DiagnosticTestBoundary)
- (int)lockDocument:(NSError **)error;
- (id)readDocument:(const char *)name absent:(BOOL *)absent error:(NSError **)error;
- (BOOL)writeEncodedDocument:(NSData *)data name:(const char *)name error:(NSError **)error;
- (void)receiveDiagnosticStatus:(uint64_t)value;
@end
@interface PXWMDiagnosticTestStore : PXWindowMemoryStore
@property(nonatomic) unsigned fault;
@property(atomic) unsigned archiveWrites;
@property(atomic) uint64_t observedHealth;
@property(atomic,strong) NSData *lastArchiveData;
@end
@implementation PXWMDiagnosticTestStore
- (int)lockDocument:(NSError **)error {
 if (self.fault==1) { if(error)*error=[NSError errorWithDomain:@"fixture" code:EACCES userInfo:nil];return -1; }
 return [super lockDocument:error];
}
- (id)readDocument:(const char *)name absent:(BOOL *)absent error:(NSError **)error {
 BOOL recent=strstr(name,"diagnostics")!=NULL,archive=strstr(name,"incidents")!=NULL;
 if ((self.fault==2 && recent)||(self.fault==3 && archive)) {
  if(absent)*absent=NO;if(error)*error=[NSError errorWithDomain:@"fixture" code:EIO userInfo:nil];return nil;
 }
 return [super readDocument:name absent:absent error:error];
}
- (BOOL)writeEncodedDocument:(NSData *)data name:(const char *)name error:(NSError **)error {
 BOOL recent=strstr(name,"diagnostics")!=NULL,archive=strstr(name,"incidents")!=NULL;
 if (archive) { self.archiveWrites++; self.lastArchiveData=data; }
 if ((recent && (self.fault==4||self.fault==6)) || (archive && (self.fault==5||self.fault==7))) {
  if(error)*error=[NSError errorWithDomain:@"fixture" code:EIO userInfo:@{@"traceIOResult":@(self.fault>=6?PXCloneTraceIOReadbackFailed:PXCloneTraceIOWriteFailed)}];return NO;
 }
 return [super writeEncodedDocument:data name:name error:error];
}
- (void)receiveDiagnosticStatus:(uint64_t)value {
 if ((value>>48)==(uint64_t)(getpid()&65535)) self.observedHealth=value;
 [super receiveDiagnosticStatus:value];
}
@end
static unsigned checks;
#define CHECK(x) do { checks++;if(!(x)){fprintf(stderr,"FAIL line %d %s\n",__LINE__,#x);return 1;} } while(0)
static BOOL barrier(PXWindowMemoryStore *store) {
 // The settings transaction runs on the serial writer after queued work.
 // It also logs its own settings verification/notification; not a read-only fence.
 return drain(store);
}
static NSDictionary *event(unsigned sequence,unsigned serial,BOOL fault,NSString *session) {
 return @{@"event":@"fixture",@"build":@"clone0.117",@"pid":@7,@"session":session,@"sequence":@(sequence),
  @"time":@(1000+sequence*.1),@"state":@{@"appHash":@10,@"openSerial":@(serial),@"diagIncident":@(fault)}};
}
static NSDictionary *quitEvent(unsigned sequence,NSString *name,NSDictionary *details) {
 NSMutableDictionary *e=[event(sequence,1,NO,@"00000000-0000-0000-0000-000000000001") mutableCopy];
 NSMutableDictionary *state=[e[@"state"] mutableCopy];[state addEntriesFromDictionary:details];
 e[@"event"]=name;e[@"state"]=state;return [e copy];
}
static int quitHistory(void) {
 NSString *session=@"00000000-0000-0000-0000-000000000001";
 NSDictionary *empty=@{@"schema":@1,@"incidents":@[]}, *control=empty, *archive=empty;
 NSDictionary *h1=quitEvent(9000,@"switcher_hook_status",@{@"hookID":@1,@"status":@1});
 NSDictionary *h2=quitEvent(9001,@"switcher_hook_status",@{@"hookID":@2,@"status":@5});
 archive=PXWMDiagnosticMerge(archive,@[],h1);archive=PXWMDiagnosticMerge(archive,@[],h2);
 CHECK(PXWMDiagnosticValidArchive(archive));CHECK(!archive[@"quitEvents"]);
 CHECK([PXWMDiagnosticMerge(archive,@[],h2) isEqual:archive]);
 NSMutableArray *recent=[NSMutableArray arrayWithObjects:h1,h2,nil], *clean=[NSMutableArray array];
 for(unsigned i=0;i<350;i++) {
  NSString *name=@[@"switcher_observe_skipped",@"exit_requested",@"host_process_exit"][i%3];
  NSDictionary *q=quitEvent(10000+i,name,@{@"diagIncident":@YES});
  archive=PXWMDiagnosticMerge(archive,recent,q);
  CHECK([archive[@"incidents"] isEqual:control[@"incidents"]]);
  CHECK([PXWMDiagnosticMerge(archive,recent,q) isEqual:archive]);
  [recent addObject:q];while(recent.count>256)[recent removeObjectAtIndex:0];
  NSMutableDictionary *e=[event(i,i>=51 && i<=60 ? i : 1,
      i==20 || i==43 || i==45 || i==46 || i==50 || (i>=51 && i<=60),session) mutableCopy];
  if(i==40)e[@"event"]=@"restore_postlayout_geometry_verified";
  if(i==41 || i==42 || i==47) {
   e[@"event"]=@"content_geometry_probe";
   e[@"state"]=@{@"appHash":@10,@"openSerial":@1,@"diagIncident":@NO,@"measured":@YES,
       @"bundleMatch":@(i!=41),@"canvasMatch":@YES,@"cardMatch":@YES};
  }
  if(i==44)e[@"event"]=@"native_close_no_transient_save";
  if(i==46 || i==48 || i==49 || i==50) {
   e[@"event"]=i==48 ? @"input_host_dispatch" : (i==49 ? @"input_closed" : @"input_host_arrived");
   NSMutableDictionary *state=[e[@"state"] mutableCopy];state[@"inputSchema"]=@1;e[@"state"]=state;
  }
  control=PXWMDiagnosticMerge(control,clean,e);archive=PXWMDiagnosticMerge(archive,recent,e);
  CHECK([archive[@"incidents"] isEqual:control[@"incidents"]]);
  if(i==41)CHECK(![archive[@"incidents"][0][@"recovered"] boolValue]);
  if(i==42)CHECK([archive[@"incidents"][0][@"recovered"] boolValue]);
  if(i==43)CHECK([archive[@"incidents"] count]==2);
  if(i==49) {
   CHECK([archive[@"incidents"] count]==4);
   CHECK([[archive[@"incidents"] lastObject][@"closed"] boolValue]);
   CHECK(![[archive[@"incidents"] lastObject][@"recovered"] boolValue]);
  }
  [recent addObject:e];while(recent.count>256)[recent removeObjectAtIndex:0];
  [clean addObject:e];while(clean.count>256)[clean removeObjectAtIndex:0];
 }
 CHECK(recent.count==256);CHECK(![recent containsObject:h1] && ![recent containsObject:h2]);
 CHECK([archive[@"quitEvents"] count]==32);CHECK([archive[@"quitHooks"] count]==2);
 CHECK([archive[@"quitEvents"][0][@"sequence"] unsignedIntValue]==10318);
 CHECK([[archive[@"quitEvents"] lastObject][@"sequence"] unsignedIntValue]==10349);
 CHECK([archive[@"quitHooks"][@"1"] isEqual:h1]);CHECK([archive[@"quitHooks"][@"2"] isEqual:h2]);
 CHECK([archive[@"incidents"] count]==4);CHECK(PXWMDiagnosticValidArchive(archive));
 NSDictionary *frozen=archive;
 for(unsigned i=350;i<650;i++) archive=PXWMDiagnosticMerge(archive,recent,event(i,99,NO,session));
 CHECK([archive isEqual:frozen]);
 for(unsigned status=0;status<=5;status++) {
  NSDictionary *h=quitEvent(11000+status,@"switcher_hook_status",@{@"hookID":@1,@"status":@(status)});
  archive=PXWMDiagnosticMerge(archive,recent,h);CHECK(PXWMDiagnosticValidArchive(archive));
  CHECK([archive[@"quitHooks"][@"1"] isEqual:h]);CHECK([archive[@"quitHooks"][@"2"] isEqual:h2]);
  CHECK([archive[@"quitEvents"] isEqual:frozen[@"quitEvents"]]);
 }
 NSMutableDictionary *restart=[h1 mutableCopy];restart[@"session"]=@"00000000-0000-0000-0000-000000000002";
 restart[@"sequence"]=@1;archive=PXWMDiagnosticMerge(archive,@[],restart);
 CHECK([archive[@"quitHooks"][@"1"] isEqual:restart]);CHECK([archive[@"quitHooks"][@"2"] isEqual:h2]);
 NSData *encoded=[NSPropertyListSerialization dataWithPropertyList:archive format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
 CHECK(encoded && encoded.length<=PXWMDiagnosticArchiveBytes);
 id decoded=[NSPropertyListSerialization propertyListWithData:encoded options:0 format:NULL error:NULL];
 CHECK(PXWMDiagnosticValidArchive(decoded));CHECK([decoded isEqual:archive]);
 printf("PASS quitHistory checks=%u\n",checks);return 0;
}
static int quitValidation(void) {
 NSDictionary *empty=@{@"schema":@1,@"incidents":@[]};CHECK(PXWMDiagnosticValidArchive(empty));
 NSDictionary *q=quitEvent(1,@"switcher_observe_skipped",@{@"reason":@1});
 NSDictionary *hook=quitEvent(2,@"switcher_hook_status",@{@"hookID":@1,@"status":@5});
 CHECK(PXWMDiagnosticValidQuitEvent(q));CHECK(PXWMDiagnosticValidQuitEvent(hook));
 CHECK(PXWMDiagnosticValidArchive(@{@"schema":@1,@"incidents":@[],@"quitEvents":@[],@"quitHooks":@{}}));
 NSMutableArray *full=[NSMutableArray array];
 for(unsigned i=0;i<32;i++)[full addObject:quitEvent(i,@"exit_requested",@{})];
 CHECK(PXWMDiagnosticValidArchive(@{@"schema":@1,@"incidents":@[],@"quitEvents":full}));
 [full addObject:q];
 for(id bad in @[@42,@{},NSNull.null,full,@[@42],@[hook]]) {
  CHECK(!PXWMDiagnosticValidArchive(@{@"schema":@1,@"incidents":@[],@"quitEvents":bad}));
 }
 for(NSDictionary *change in @[@{@"event":@"fixture"},@{@"event":@"exit"},@{@"event":@"host_process_exited"},
      @{@"event":@42},@{@"build":@42},@{@"time":@(NAN)},@{@"pid":@(INFINITY)},
      @{@"sequence":@(NAN)},@{@"sequence":@"1"},@{@"session":@"short"},
      @{@"state":@{@"bundle":@"private.bundle"}},@{@"state":@{@"reason":@(INFINITY)}},
      @{@"state":@[@1]},@{@"privateBundle":@"private.bundle"}]) {
  NSMutableDictionary *bad=[q mutableCopy];[bad addEntriesFromDictionary:change];
  CHECK(!PXWMDiagnosticValidQuitEvent(bad));
  CHECK(!PXWMDiagnosticValidArchive(@{@"schema":@1,@"incidents":@[],@"quitEvents":@[bad]}));
  if(PXWMDiagnosticQuitName(bad[@"event"]))CHECK([PXWMDiagnosticMerge(empty,@[],bad) isEqual:empty]);
 }
 NSMutableDictionary *state=[NSMutableDictionary dictionary];
 for(unsigned i=0;i<129;i++)state[[NSString stringWithFormat:@"n%u",i]]=@1;
 NSMutableDictionary *bad=[q mutableCopy];bad[@"state"]=state;CHECK(!PXWMDiagnosticValidQuitEvent(bad));
 bad[@"state"]=@{[@"x" stringByPaddingToLength:65 withString:@"x" startingAtIndex:0]:@1};
 CHECK(!PXWMDiagnosticValidQuitEvent(bad));
 bad=[q mutableCopy];bad[@"event"]=[@"exit_" stringByPaddingToLength:97 withString:@"x" startingAtIndex:0];
 CHECK(!PXWMDiagnosticValidQuitEvent(bad));
 bad=[q mutableCopy];bad[@"build"]=[@"x" stringByPaddingToLength:65 withString:@"x" startingAtIndex:0];
 CHECK(!PXWMDiagnosticValidQuitEvent(bad));
 for(id hooks in @[@42,@[],NSNull.null,@{@"3":hook},@{@"1":q},@{@"2":hook},@{@"1":@42},
      @{@"1":hook,@"2":hook,@"3":hook},@{@1:hook}]) {
  CHECK(!PXWMDiagnosticValidArchive(@{@"schema":@1,@"incidents":@[],@"quitHooks":hooks}));
 }
 for(NSDictionary *details in @[@{@"hookID":@0,@"status":@5},@{@"hookID":@3,@"status":@5},
      @{@"hookID":@1.5,@"status":@5},@{@"hookID":@"1",@"status":@5},@{@"status":@5},
      @{@"hookID":@1},@{@"hookID":@1,@"status":@"ready"},@{@"hookID":@1,@"status":@(-1)},
      @{@"hookID":@1,@"status":@6},@{@"hookID":@1,@"status":@1.5},@{@"hookID":@1,@"status":@(NAN)}]) {
  bad=[hook mutableCopy];bad[@"state"]=details;CHECK(!PXWMDiagnosticValidQuitEvent(bad));
  CHECK(!PXWMDiagnosticValidArchive(@{@"schema":@1,@"incidents":@[],@"quitHooks":@{@"1":bad}}));
  CHECK([PXWMDiagnosticMerge(empty,@[],bad) isEqual:empty]);
 }
 // Newly created archives always carry finite metadata and numeric-only details.
 printf("PASS quitValidation checks=%u\n",checks);return 0;
}
static NSDictionary *inputSchema3Geometry(void) {
    NSDictionary *rect=@{ @"valid":@YES,@"xywh":@[@0,@0,@390,@844] };
    NSDictionary *point=@{ @"valid":@YES,@"xy":@[@100,@200] };
    NSDictionary *touch=@{ @"phase":@0,@"pointWindow":point,@"viewClass":@"PXIFakeView",@"viewCategory":@1,
      @"viewChain":@[@"PXIFakeView",@"PXHostCard"],@"viewInHost":@YES,@"viewInCanvas":@YES,
      @"pointInCard":@YES,@"pointInCanvas":@YES,@"pointInHost":@YES };
    return @{ @"touchGeometrySchema":@1,@"touchGeometryAfter":@NO,@"windowClass":@"UIWindow",
      @"windowBounds":rect,@"cardRectInWindow":rect,@"canvasRectInWindow":rect,@"hostRectInWindow":rect,@"touches":@[touch] };
}
static NSDictionary *inputSchema3State(void) {
    NSMutableDictionary *state=[@{ @"inputSchema":@3,@"appHash":@88,@"openSerial":@19,
      @"launchToken":@0,@"appPID":@420,@"phaseMask":@1,@"receiverMask":@2,
      @"scenePresent":@1,@"hostPresent":@1,@"ignoredAncestors":@0,@"ancestorDepth":@3,
      @"hostInteractive":@1,@"canvasInteractive":@1 } mutableCopy];
    NSDictionary *geometry=inputSchema3Geometry();
    state[@"windowClass"]=@"UIWindow";state[@"windowBounds"]=geometry[@"windowBounds"];
    state[@"cardRectInWindow"]=geometry[@"cardRectInWindow"];state[@"canvasRectInWindow"]=geometry[@"canvasRectInWindow"];
    state[@"hostRectInWindow"]=geometry[@"hostRectInWindow"];state[@"touches"]=geometry[@"touches"];state[@"touchGeometryAfter"]=geometry;return state;
}
static int inputSchema3(void) {
    NSDictionary *e=@{ @"event":@"input_host_dispatch",@"build":@"clone0.136",@"pid":@7,
      @"session":@"00000000-0000-0000-0000-000000000001",@"sequence":@1,@"time":@1,
      @"state":inputSchema3State() };
    CHECK(PXWMDiagnosticValidEvent(e));
    NSData *encoded=[NSPropertyListSerialization dataWithPropertyList:@[e] format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    CHECK(encoded!=nil);id decoded=[NSPropertyListSerialization propertyListWithData:encoded options:0 format:NULL error:NULL];CHECK(PXWMDiagnosticValidRecent(decoded));
    NSMutableDictionary *bad=[e mutableCopy];NSMutableDictionary *state=[e[@"state"] mutableCopy];state[@"touchGeometryAfter"]=@{ @"private":@"text" };bad[@"state"]=state;CHECK(!PXWMDiagnosticValidEvent(bad));
    printf("PASS inputSchema3 checks=%u\n",checks);return 0;
}
static int history(void) {
 NSString *session=@"00000000-0000-0000-0000-000000000001";
 NSMutableArray *recent=[NSMutableArray array];NSDictionary *archive=@{@"schema":@1,@"incidents":@[]};
 for(unsigned i=0;i<300;i++) {
  NSDictionary *e=event(i,1,i==20,session);archive=PXWMDiagnosticMerge(archive,recent,e);
  [recent addObject:e];while(recent.count>256)[recent removeObjectAtIndex:0];
 }
 CHECK(PXWMDiagnosticValidArchive(archive));CHECK([archive[@"incidents"] count]==1);
 NSDictionary *item=[archive[@"incidents"] firstObject];
 CHECK([item[@"before"] count]==12 && [item[@"after"] count]==12);
 CHECK([item[@"trigger"][@"sequence"] unsignedIntValue]==20);
 CHECK([recent[0][@"sequence"] unsignedIntValue]>20);
 NSDictionary *frozen=archive;
 for(unsigned i=301;i<900;i++) archive=PXWMDiagnosticMerge(archive,recent,event(i,99,NO,session));
 CHECK([archive isEqual:frozen]); // Other apps/openings cannot fill or evict a fragment.
 NSMutableDictionary *recovery=[event(300,1,NO,session) mutableCopy];recovery[@"event"]=@"restore_postlayout_geometry_verified";
 archive=PXWMDiagnosticMerge(archive,recent,[recovery copy]);
 CHECK([archive[@"incidents"][0][@"lastOutcome"] isEqual:recovery]);
 CHECK(![archive[@"incidents"][0][@"recovered"] boolValue]);
 recovery[@"event"]=@"content_geometry_probe";
 recovery[@"sequence"]=@301;
 recovery[@"state"]=@{@"appHash":@10,@"openSerial":@1,@"diagIncident":@NO,@"measured":@YES};
 archive=PXWMDiagnosticMerge(archive,recent,[recovery copy]);
 CHECK(![archive[@"incidents"][0][@"recovered"] boolValue]);
 recovery[@"sequence"]=@302;
 recovery[@"state"]=@{@"appHash":@10,@"openSerial":@1,@"diagIncident":@NO,@"measured":@YES,
     @"bundleMatch":@YES,@"canvasMatch":@YES,@"cardMatch":@YES};
 archive=PXWMDiagnosticMerge(archive,recent,[recovery copy]);
 CHECK([archive[@"incidents"][0][@"recovered"] boolValue]);
 archive=PXWMDiagnosticMerge(archive,recent,event(310,1,YES,session));
 CHECK([archive[@"incidents"] count]==2);
 for(unsigned i=2;i<10;i++) archive=PXWMDiagnosticMerge(archive,recent,event(320+i,i,YES,session));
 CHECK([archive[@"incidents"] count]==4);CHECK(PXWMDiagnosticValidArchive(archive));
 NSDictionary *other=event(400,1,YES,@"00000000-0000-0000-0000-000000000002");
 CHECK(!PXWMDiagnosticSameWindow(other,event(400,1,YES,session)));
 CHECK(!PXWMDiagnosticValidArchive(@{@"schema":@1,@"incidents":@[@42]}));
 CHECK(!PXWMDiagnosticValidRecent(@[@42]));
 CHECK(!PXWMDiagnosticValidEvent(@{@"event":@"bad",@"state":@{@"token":@"secret"}}));
 NSMutableDictionary *input=[event(500,100,YES,session) mutableCopy];
 input[@"event"]=@"input_host_arrived";
 input[@"state"]=@{@"appHash":@10,@"openSerial":@100,@"diagIncident":@YES,@"inputSchema":@1,@"observationOnly":@YES};
 NSDictionary *inputArchive=PXWMDiagnosticMerge(@{@"schema":@1,@"incidents":@[]},@[],input);
 NSMutableDictionary *healthy=[event(501,100,NO,session) mutableCopy];healthy[@"event"]=@"content_geometry_probe";
 healthy[@"state"]=@{@"appHash":@10,@"openSerial":@100,@"diagIncident":@NO,@"measured":@YES,@"bundleMatch":@YES,@"canvasMatch":@YES,@"cardMatch":@YES};
 inputArchive=PXWMDiagnosticMerge(inputArchive,@[],healthy);
 CHECK(![inputArchive[@"incidents"][0][@"recovered"] boolValue]);
 input[@"event"]=@"input_host_dispatch";input[@"sequence"]=@502;
 inputArchive=PXWMDiagnosticMerge(inputArchive,@[],[input copy]);
 CHECK([inputArchive[@"incidents"][0][@"lastOutcome"][@"event"] isEqual:@"input_host_dispatch"]);
 CHECK(![inputArchive[@"incidents"][0][@"recovered"] boolValue]);
  NSMutableDictionary *capture=[event(910,1,NO,session) mutableCopy];
  capture[@"event"]=@"edge_window_trace_summary";
  capture[@"state"]=@{@"appHash":@10,@"openSerial":@1,@"phase":@3,@"traceID":@77,
      @"traceCapture":@YES,@"diagIncident":@NO};
  archive=PXWMDiagnosticMerge(archive,recent,capture);
  CHECK(PXWMDiagnosticValidArchive(archive));CHECK([archive[@"incidents"] count]==4);
  NSArray *traceIncidents=archive[@"incidents"];
  NSDictionary *lastTrace=traceIncidents.lastObject;
  CHECK([lastTrace[@"trigger"][@"event"] isEqual:@"edge_window_trace_summary"]);
  CHECK([lastTrace[@"trigger"][@"state"][@"traceID"] unsignedIntValue]==77);
  NSMutableDictionary *nextCapture=[capture mutableCopy];nextCapture[@"sequence"]=@911;
  NSMutableDictionary *captureState=[capture[@"state"] mutableCopy];captureState[@"traceID"]=@78;
  nextCapture[@"state"]=captureState;
  archive=PXWMDiagnosticMerge(archive,recent,nextCapture);
  CHECK(PXWMDiagnosticValidArchive(archive));CHECK([archive[@"incidents"] count]==4);
  traceIncidents=archive[@"incidents"];
  lastTrace=traceIncidents.lastObject;
  CHECK([lastTrace[@"trigger"][@"state"][@"traceID"] unsignedIntValue]==78);
 printf("PASS history checks=%u\n",checks);return 0;
}
static int archiveEncoding(PXWMDiagnosticTestStore *store,NSString *log,NSString *inc) {
 [store diagnostic:@"exit_requested" details:@{@"reason":@1}];
 spin(^BOOL{return (store.observedHealth&255)==PXWMDiagnosticVerified;});
 CHECK((store.observedHealth&255)==PXWMDiagnosticVerified);CHECK(store.archiveWrites==1);
 NSData *written=[NSData dataWithContentsOfFile:inc];
 CHECK(written && [written isEqual:store.lastArchiveData]);
 NSDictionary *archive=[NSDictionary dictionaryWithContentsOfFile:inc];
 CHECK(PXWMDiagnosticValidArchive(archive));CHECK([archive[@"quitEvents"] count]==1);
 NSArray *recent=[NSArray arrayWithContentsOfFile:log];CHECK(recent.count==1);
 NSDictionary *first=recent.firstObject;CHECK([first isEqual:archive[@"quitEvents"][0]]);

 // A valid archive can retain extra plist metadata. Seed it just below the cap;
 // an otherwise valid new quit event must overflow the cap, not overwrite it.
 CHECK(written.length<PXWMDiagnosticArchiveBytes-512);
 NSMutableDictionary *padded=[archive mutableCopy];
 padded[@"fixturePadding"]=[NSMutableData dataWithLength:PXWMDiagnosticArchiveBytes-written.length-512];
 NSData *old=[NSPropertyListSerialization dataWithPropertyList:padded
     format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
 CHECK(old.length>PXWMDiagnosticArchiveBytes-1024 && old.length<=PXWMDiagnosticArchiveBytes);
 CHECK([old writeToFile:inc atomically:YES]);
 NSMutableDictionary *details=[NSMutableDictionary dictionary];
 for(unsigned i=0;i<64;i++)
  details[[NSString stringWithFormat:@"fixture_numeric_detail_for_size_limit_%02u",i]]=@(i);
 [store diagnostic:@"exit_requested" details:details];
 spin(^BOOL{return (store.observedHealth&255)==PXWMDiagnosticArchiveSizeFailed;});
 CHECK((store.observedHealth&255)==PXWMDiagnosticArchiveSizeFailed);CHECK(store.archiveWrites==1);
 CHECK([[NSData dataWithContentsOfFile:inc] isEqual:old]);
 recent=[NSArray arrayWithContentsOfFile:log];CHECK(recent.count==2);
 NSDictionary *second=recent.lastObject;
 CHECK([recent.firstObject isEqual:first]);CHECK([second[@"event"] isEqual:@"exit_requested"]);
 CHECK([second[@"session"] isEqual:first[@"session"]]);CHECK([second[@"state"] isEqual:details]);
 CHECK([second[@"sequence"] unsignedLongLongValue]==[first[@"sequence"] unsignedLongLongValue]+1);
 CHECK(store.isLoaded && [store.snapshot[@"diagnostics"] boolValue]);
 printf("PASS archiveEncoding checks=%u\n",checks);return 0;
}
int main(int argc,const char **argv) { @autoreleasepool {
 if(argc!=2)return 2;
 if(!strcmp(argv[1],"history"))return history();
 if(!strcmp(argv[1],"quitHistory"))return quitHistory();
 if(!strcmp(argv[1],"quitValidation"))return quitValidation();
 if(!strcmp(argv[1],"inputSchema3"))return inputSchema3();
 PXWMDiagnosticTestStore *store=[PXWMDiagnosticTestStore new];
 spin(^BOOL{return store.isLoaded || store.errorText.length>0;});CHECK(store.isLoaded);
 NSString *action=[NSString stringWithUTF8String:argv[1]];
 NSString *root=[PXCloneCurrentPrefsPath(NULL) stringByDeletingLastPathComponent];
 NSString *log=[root stringByAppendingPathComponent:@"com.niubiprass.clonex.window-memory-diagnostics.plist"];
 NSString *inc=[root stringByAppendingPathComponent:@"com.niubiprass.clonex.window-memory-incidents.plist"];
 if([action isEqual:@"archiveEncoding"])return archiveEncoding(store,log,inc);
 if([action isEqual:@"hostCheckpoint"]) {
  uint64_t epoch=store.hostDiagnosticEpoch;CHECK(epoch!=0);
  NSDictionary *base=@{@"hostSchema":@1,@"hostEpoch":@(epoch),@"hostReason":@1,@"hostFlags":@17,
      @"elapsedMs":@3198992,@"generation":@21,@"openSerial":@19,@"appHash":@101,
      @"remoteRenderReceiptKnown":@NO,@"displayedPixelsObserved":@NO,@"proxyOnlyNotRenderProof":@YES};
  NSMutableDictionary *other=[base mutableCopy];other[@"openSerial"]=@20;
  NSMutableDictionary *lost=[base mutableCopy];lost[@"hostReason"]=@2;lost[@"hostFlags"]=@1;
  lost[@"hostLost"]=@YES;lost[@"hostLossConfirmed"]=@YES;lost[@"diagIncident"]=@YES;
  NSString *checkpoint=@"window_host_checkpoint";
  [store diagnostic:checkpoint details:base];[store diagnostic:checkpoint details:other];
  [store diagnostic:checkpoint details:lost];
  [store diagnostic:@"content_geometry_probe" details:@{@"openSerial":@19,@"appHash":@101,
      @"measured":@YES,@"canvasMatch":@YES,@"bundleMatch":@YES,@"cardMatch":@YES}];
  NSMutableDictionary *closed=[base mutableCopy];closed[@"hostReason"]=@(PXWHClose);
  [store diagnostic:checkpoint details:closed];CHECK(barrier(store));
  CHECK(store.hostDiagnosticEpoch==epoch);
  NSDictionary *doc=[NSDictionary dictionaryWithContentsOfFile:inc];CHECK(PXWMDiagnosticValidArchive(doc));
  CHECK([doc[@"incidents"] count]==1);NSDictionary *item=doc[@"incidents"][0];
  CHECK([item[@"trigger"][@"state"] isEqual:lost]);CHECK([item[@"before"] count]==1);
  CHECK([item[@"before"][0][@"state"] isEqual:base]);CHECK([item[@"closed"] boolValue]);
  CHECK(![item[@"recovered"] boolValue]);CHECK([item[@"lastOutcome"][@"state"] isEqual:closed]);
  NSMutableDictionary *wide=[base mutableCopy];wide[@"phase"]=@4;wide[@"traceCapture"]=@NO;
  while(wide.count<128)wide[[NSString stringWithFormat:@"key%lu",(unsigned long)wide.count]]=@1;
  NSDictionary *exact=[wide copy];[store diagnostic:@"edge_window_trace_summary" details:exact];
  wide[@"extra"]=@1;[store diagnostic:@"edge_window_trace_summary" details:wide];CHECK(barrier(store));
  NSArray *saved=[NSArray arrayWithContentsOfFile:log];CHECK(PXWMDiagnosticValidRecent(saved));
  unsigned found=0;
  for(NSDictionary *entry in saved)if([entry[@"event"] isEqual:@"edge_window_trace_summary"]) {
   NSDictionary *state=entry[@"state"];
   if(!found)CHECK([state isEqual:exact]);
   else {CHECK([state[@"droppedFieldCount"] unsignedIntegerValue]==[wide count]-5);
         CHECK([state[@"openSerial"] isEqual:@19]);}
   found++;
  }
  CHECK(found==2);
  __block BOOL off=NO;[store setDiagnosticsEnabled:NO completion:^(BOOL ok){off=ok;}];
  spin(^BOOL{return off;});CHECK(off && !store.hostDiagnosticEpoch);
  [store diagnostic:@"unexpected_off" details:base];CHECK(barrier(store));
  CHECK(store.hostDiagnosticEpoch!=epoch && store.hostDiagnosticEpoch!=0);
  [store diagnostic:@"unexpected_stale" details:base];CHECK(barrier(store));
  for(NSDictionary *e in [NSArray arrayWithContentsOfFile:log])CHECK(![e[@"event"] hasPrefix:@"unexpected_"]);
  for(unsigned i=0;i<260;i++) {
   [store diagnostic:@"fixture" details:@{@"appHash":@101,@"openSerial":@20,@"index":@(i)}];
   if(i%32==31)CHECK(barrier(store));
  }
  CHECK(barrier(store));NSArray *recent=[NSArray arrayWithContentsOfFile:log];CHECK(recent.count==256);
  for(NSDictionary *e in recent)CHECK(![e[@"event"] isEqual:checkpoint]);
  CHECK([[NSDictionary dictionaryWithContentsOfFile:inc][@"incidents"][0] isEqual:item]);
  CHECK((store.observedHealth&255)==PXWMDiagnosticVerified);
 } else if([action isEqual:@"rollover"]) {
  for(unsigned i=0;i<350;i++) [store diagnostic:@"fixture" details:@{@"appHash":@10,@"openSerial":@1,@"index":@(i),@"diagIncident":@(i==20)}];
  CHECK(barrier(store));
  NSArray *recent=[NSArray arrayWithContentsOfFile:log];NSDictionary *archive=[NSDictionary dictionaryWithContentsOfFile:inc];
  CHECK(recent.count==256);CHECK([archive[@"incidents"] count]==1);
  CHECK([archive[@"incidents"][0][@"trigger"][@"state"][@"index"] unsignedIntValue]==20);
  CHECK([archive[@"incidents"][0][@"after"] count]==12);CHECK((store.observedHealth&255)==PXWMDiagnosticVerified);
 } else if([action isEqual:@"quitRollover"]) {
  [store diagnostic:@"switcher_hook_status" details:@{@"hookID":@1,@"status":@1}];
  [store diagnostic:@"switcher_hook_status" details:@{@"hookID":@2,@"status":@5}];CHECK(barrier(store));
  NSDictionary *startup=[NSDictionary dictionaryWithContentsOfFile:inc][@"quitHooks"];
  CHECK(startup.count==2);CHECK(store.archiveWrites==2);
  [store diagnostic:@"fixture" details:@{@"appHash":@10,@"openSerial":@1,@"diagIncident":@YES}];CHECK(barrier(store));
  NSArray *legacy=[NSDictionary dictionaryWithContentsOfFile:inc][@"incidents"];
  for(unsigned i=0;i<40;i++) {
   [store diagnostic:@[@"switcher_observe_skipped",@"exit_requested",@"host_process_exit"][i%3]
       details:@{@"appHash":@10,@"openSerial":@1,@"diagIncident":@YES,@"index":@(i)}];
   if(i%25==24)CHECK(barrier(store));
  }
  CHECK(barrier(store));
  NSDictionary *archive=[NSDictionary dictionaryWithContentsOfFile:inc];
  CHECK(PXWMDiagnosticValidArchive(archive));CHECK([archive[@"quitEvents"] count]==32);
  CHECK([archive[@"quitEvents"][0][@"state"][@"index"] unsignedIntValue]==8);
  CHECK([archive[@"quitHooks"] isEqual:startup]);CHECK([archive[@"incidents"] isEqual:legacy]);
  unsigned writes=store.archiveWrites;
  for(unsigned i=0;i<257;i++) {
   [store diagnostic:@"fixture" details:@{@"appHash":@10,@"openSerial":@99,@"index":@(i)}];
   if(i%25==24 || i==256) {
    // Wait on the actual last persisted row. A settings write here would itself
    // insert non-fixture records into the 256 entries this test is measuring.
    __block BOOL persisted=NO;
    spin(^BOOL { @autoreleasepool {
     NSDictionary *last=[NSArray arrayWithContentsOfFile:log].lastObject;
     persisted=[last[@"event"] isEqual:@"fixture"] && [last[@"state"][@"openSerial"] isEqual:@99] &&
               [last[@"state"][@"index"] isEqual:@(i)]; return persisted;
    }}); CHECK(persisted);
   }
  }
  CHECK(store.archiveWrites==writes);
  CHECK([[NSDictionary dictionaryWithContentsOfFile:inc] isEqual:archive]);
  NSArray *recent=[NSArray arrayWithContentsOfFile:log];CHECK(recent.count==256);
  unsigned expectedIndex=1;
  for(NSDictionary *e in recent) {
   CHECK([e[@"event"] isEqual:@"fixture"]);CHECK([e[@"state"][@"openSerial"] isEqual:@99]);
   CHECK([e[@"state"][@"index"] isEqual:@(expectedIndex)]);++expectedIndex;
  }
  CHECK((store.observedHealth&255)==PXWMDiagnosticVerified);
  CHECK([NSData dataWithContentsOfFile:inc].length<=PXWMDiagnosticArchiveBytes);
  PXWMDiagnosticTestStore *reopened=[PXWMDiagnosticTestStore new];
  spin(^BOOL{return reopened.isLoaded || reopened.errorText.length>0;});CHECK(reopened.isLoaded);
  [reopened diagnostic:@"switcher_hook_status" details:@{@"hookID":@1,@"status":@5}];CHECK(barrier(reopened));
  NSDictionary *updated=[NSDictionary dictionaryWithContentsOfFile:inc];CHECK(PXWMDiagnosticValidArchive(updated));
  CHECK([updated[@"quitHooks"][@"1"][@"state"][@"status"] unsignedIntValue]==5);
  CHECK([updated[@"quitHooks"][@"2"] isEqual:startup[@"2"]]);
  CHECK(![updated[@"quitHooks"][@"1"][@"session"] isEqual:startup[@"1"][@"session"]]);
  CHECK([updated[@"quitEvents"] isEqual:archive[@"quitEvents"]]);
  CHECK([updated[@"incidents"] isEqual:legacy]);
 } else if([action isEqual:@"quitLegacy"]) {
  NSDictionary *e=event(10,1,YES,@"00000000-0000-0000-0000-000000000001");
  NSDictionary *legacy=PXWMDiagnosticMerge(@{@"schema":@1,@"incidents":@[]},@[],e);
  CHECK(!legacy[@"quitHooks"] && !legacy[@"quitEvents"]);CHECK(PXWMDiagnosticValidArchive(legacy));
  CHECK([legacy writeToFile:inc atomically:YES]);
  [store diagnostic:@"fixture" details:@{}];CHECK(barrier(store));CHECK(store.archiveWrites==0);
  CHECK([[NSDictionary dictionaryWithContentsOfFile:inc] isEqual:legacy]);
  [store diagnostic:@"exit_requested" details:@{@"reason":@1}];
  [store diagnostic:@"switcher_hook_status" details:@{@"hookID":@2,@"status":@3}];CHECK(barrier(store));
  NSDictionary *upgraded=[NSDictionary dictionaryWithContentsOfFile:inc];CHECK(PXWMDiagnosticValidArchive(upgraded));
  CHECK([upgraded[@"schema"] isEqual:@1]);CHECK([upgraded[@"incidents"] isEqual:legacy[@"incidents"]]);
  CHECK([upgraded[@"quitEvents"] count]==1);CHECK([upgraded[@"quitHooks"] count]==1);
  CHECK((store.observedHealth&255)==PXWMDiagnosticVerified);
 } else if([action isEqual:@"quitCorrupt"]) {
  NSDictionary *q=quitEvent(1,@"exit_requested",@{});
  NSDictionary *hook=quitEvent(2,@"switcher_hook_status",@{@"hookID":@1,@"status":@5});
  NSMutableArray *over=[NSMutableArray array];for(unsigned i=0;i<33;i++)[over addObject:q];
  for(NSDictionary *bad in @[@{@"schema":@1,@"incidents":@[],@"quitEvents":@"wrong"},
       @{@"schema":@1,@"incidents":@[],@"quitEvents":over},
       @{@"schema":@1,@"incidents":@[],@"quitEvents":@[hook]},
       @{@"schema":@1,@"incidents":@[],@"quitHooks":@{@"2":hook}},
       @{@"schema":@1,@"incidents":@[],@"quitHooks":@{@"1":@42}}]) {
   CHECK([bad writeToFile:inc atomically:YES]);NSData *bytes=[NSData dataWithContentsOfFile:inc];
   unsigned writes=store.archiveWrites;
   [store diagnostic:@"exit_requested" details:@{@"reason":@1}];CHECK(barrier(store));
   CHECK((store.observedHealth&255)==PXWMDiagnosticArchiveReadFailed);CHECK(store.archiveWrites==writes);
   CHECK([[NSData dataWithContentsOfFile:inc] isEqual:bytes]);CHECK(store.isLoaded);
   CHECK([NSArray arrayWithContentsOfFile:log].count>0);
  }
 } else if([action hasPrefix:@"fault"]) {
  unsigned mode=(unsigned)[[action substringFromIndex:5] intValue];CHECK(mode>=1 && mode<=7);
  NSDictionary *snapshot=store.snapshot;store.fault=mode;
  [store diagnostic:@"fixture" details:@{@"appHash":@10,@"openSerial":@1,@"diagIncident":@YES}];
  spin(^BOOL{return (store.observedHealth&255)>1;});
  unsigned expected[]={0,2,3,4,5,6,8,9};CHECK((store.observedHealth&255)==expected[mode]);
  CHECK(store.isLoaded);CHECK([store.snapshot isEqual:snapshot]);CHECK(store.errorText.length==0);
  store.fault=0;[store diagnostic:@"fixture_recovered" details:@{@"appHash":@10,@"openSerial":@1}];CHECK(barrier(store));
  CHECK((store.observedHealth&255)==1);CHECK(((store.observedHealth>>8)&255)==expected[mode]);
 } else if([action isEqual:@"corrupt"]) {
  NSData *bad=[@"not-plist" dataUsingEncoding:NSUTF8StringEncoding];CHECK([bad writeToFile:inc atomically:YES]);
  [store diagnostic:@"fixture" details:@{@"appHash":@10,@"openSerial":@1,@"diagIncident":@YES}];CHECK(barrier(store));
  CHECK((store.observedHealth&255)==PXWMDiagnosticArchiveReadFailed);
  CHECK([[NSData dataWithContentsOfFile:inc] isEqual:bad]);CHECK(store.isLoaded);
  CHECK([NSArray arrayWithContentsOfFile:log].count>0);
 } else if([action isEqual:@"fifo"]) {
  CHECK(mkfifo(inc.fileSystemRepresentation,0600)==0);
  [store diagnostic:@"fixture" details:@{@"appHash":@10,@"openSerial":@1,@"diagIncident":@YES}];CHECK(barrier(store));
  CHECK((store.observedHealth&255)==PXWMDiagnosticArchiveReadFailed);CHECK(store.isLoaded);
 } else if([action isEqual:@"symlink"]) {
  NSString *outside=[root stringByAppendingPathComponent:@"outside.fixture"];
  NSData *original=[@"keep" dataUsingEncoding:NSUTF8StringEncoding];CHECK([original writeToFile:outside atomically:YES]);
  CHECK(symlink(outside.fileSystemRepresentation,inc.fileSystemRepresentation)==0);
  [store diagnostic:@"fixture" details:@{@"appHash":@10,@"openSerial":@1,@"diagIncident":@YES}];CHECK(barrier(store));
  CHECK((store.observedHealth&255)==PXWMDiagnosticArchiveReadFailed);
  CHECK([[NSData dataWithContentsOfFile:outside] isEqual:original]);
 } else return 2;
 printf("PASS %s checks=%u\n",argv[1],checks);return 0;
} }
