/* Assertions describe required behavior; never conditional on implementation version. */
static unsigned checks,failures;
#define CHECK(c,label) do{checks++;if(!(c)){failures++;fprintf(stderr,"FAIL %s line=%d\n",label,__LINE__);}}while(0)
static id Get(id d,NSString *k){return [d objectForKeyedSubscript:k];}
static unsigned Count(NSString *name){unsigned n=0;for(unsigned i=0;i<gRowCount;i++)if([Get(gRows[i],@"event") isEqualToString:name])n++;return n;}
static id Last(NSString *name){for(unsigned i=gRowCount;i>0;i--)if([Get(gRows[i-1],@"event") isEqualToString:name])return gRows[i-1];return nil;}
static unsigned long long Num(id row,NSString *key){return [Get(row,key) unsignedLongLongValue];}
static UIWindow *win;static UIView *root,*parent;static TTPlayerView2 *player;static UIViewController *controller;
static UIView *View(Class cls,UIWindow *w){UIView *v=class_createInstance(cls,0);v->_frame=CGRectMake(0,0,390,844);v->_bounds=v->_frame;v->_center=(CGPoint){195,422};v->_transform=CGAffineTransformIdentity;v->_window=w;return v;}
static void Setup(void){
 win=(id)View([UIWindow class],nil);win->_window=win;win.windowScene=[UIWindowScene new];win.windowScene.interfaceOrientation=3;
 root=View([UIView class],win);parent=View([UIView class],win);parent->_superview=root;player=(id)View([TTPlayerView2 class],win);player->_superview=parent;
 controller=[UIViewController new];controller.viewIfLoaded=root;
}
static uint64_t Begin(void){return DYYYRotationTraceBegin(controller,(CGSize){844,390},nil);}
static CGRect proposal={{3,5},{300,200}};
static void OrigRect(UIView *v,NSString *op,CGRect r){
 gOrigCalls++;if(gOrigDecision)r=DYYYRotationTraceRect(v,op,r,@"host-coordinator");
 if(gOrigForward)DYYYRotationTraceForward(v,op,r,@"host-orig");
 if(gOrigThrow)@throw [NSException new];
 if([op isEqualToString:@"frame"])[v setFrame:r];else [v setBounds:r];
}
static void OrigPoint(UIView *v,CGPoint p){gOrigCalls++;if(gOrigDecision)p=DYYYRotationTracePoint(v,p,@"host-coordinator");if(gOrigForward)DYYYRotationTraceForward(v,@"center",(CGRect){p,CGSizeZero},@"host-orig");if(gOrigThrow)@throw [NSException new];[v setCenter:p];}
static void complete(void){
 uint64_t e=Begin();CHECK(e>0,"begin");DYYYRotationTraceBound(controller,e,YES);DYYYRotationTraceEnd(controller,e,NO);DYYYRotationTraceEnd(controller,e,YES);
 CHECK(Count(@"completion")==1,"completion deduplicated");CHECK(!Num(Last(@"completion"),@"cancelled"),"completion false");CHECK(!DYYYRotationTraceActive(),"completion stops sampling");
 e=Begin();DYYYRotationTraceEnd(controller,e,YES);CHECK(Count(@"completion")==2,"second epoch completion");CHECK(Num(Last(@"completion"),@"cancelled"),"cancelled true");
}
static void old_completion(void){uint64_t a=Begin(),b=Begin();DYYYRotationTraceEnd(controller,a,NO);CHECK(gTraceEpoch.epoch==b&&DYYYRotationTraceActive(),"old completion cannot close new epoch");CHECK(Count(@"completion")==0,"no false completion");DYYYRotationTraceEnd(controller,b,NO);CHECK(Count(@"completion")==1,"current completion");}
static void gates(void){
 gFS=NO;CHECK(!Begin(),"fullscreen disabled");gFS=YES;gAgreement=NO;CHECK(!Begin(),"agreement gate");gAgreement=YES;
 gDiagPresent=YES;gDiag=NO;CHECK(!Begin(),"diagnostic explicit off");CHECK(gFS,"diagnostic off preserves fullscreen config");gDiagPresent=NO;CHECK(Begin(),"missing diagnostic option allows tracing");
 gMain=NO;unsigned rows=gRowCount,reads=player->_reads;CHECK(!DYYYRotationTraceEnabled()&&!DYYYRotationTraceActive()&&!Begin(),"non-main public rejection");CHECK(!DYYYRotationTraceBefore(player,@"frame",proposal),"non-main before rejection");CHECK(rows==gRowCount&&reads==player->_reads,"non-main has no geometry or records");gMain=YES;
 gDiagPresent=YES;gDiag=NO;CHECK(!DYYYRotationTraceActive(),"disable stops active epoch");CHECK([Get(Last(@"observation-ended"),@"reason") isEqualToString:@"disabled"],"disable reason");
}
static void budget(void){CHECK(Begin(),"begin budget");for(unsigned i=0;i<12;i++)Hook_setFrame(player,proposal);CHECK(gTraceEpoch.geometry==48,"48 reservation budget");CHECK(Count(@"setter-entry")==12&&Count(@"setter-return")==12,"12 complete setter traces");CHECK(!DYYYRotationTraceBefore(player,@"frame",proposal),"49th reservation rejected");CHECK(Begin()&&gTraceEpoch.geometry==0,"new epoch resets geometry");CHECK(DYYYRotationTraceBefore(player,@"frame",proposal),"new epoch observes setters again");CHECK(player->_layouts==0&&root->_writes==0&&win->_writes==0,"observer no layout writes");}
static void fallback(void){DYYYRotationTraceContainer(root,player,@"orient-before",3);uint64_t a=gTraceEpoch.epoch;CHECK(a&&gTraceFallback,"first landscape opens fallback");DYYYRotationTraceContainer(root,player,@"orient-before",3);CHECK(gTraceEpoch.epoch==a,"same direction no new epoch");DYYYRotationTraceContainer(root,player,@"orient-before",4);CHECK(gTraceEpoch.epoch==a+1,"changed direction starts distinct active fallback epoch");CHECK(gTraceEpoch.geometry==1,"new fallback geometry reset");CHECK(Count(@"begin")==2,"two fallback begins");}
static void throw_before(void){Begin();player->_throwGetter=YES;CHECK(!DYYYRotationTraceBefore(player,@"frame",proposal),"throwing before returns zero");CHECK(gTraceScopeDepth==0&&!gTraceReading,"no TLS or read guard leak");unsigned before=gRowCount;DYYYRotationTraceRect(player,@"frame",proposal,@"stray");CHECK(gRowCount==before,"failed before cannot lend ticket");Hook_setFrame(player,proposal);CHECK(gOrigCalls==1&&Count(@"setter-return")==1,"later original remains usable");}
static void ticket(void){Begin();Hook_setFrame(player,proposal);uint64_t t=Num(Last(@"setter-entry"),@"ticket");CHECK(t&&t==Num(Last(@"dyyy-decision"),@"ticket")&&t==Num(Last(@"dyyy-forward"),@"ticket")&&t==Num(Last(@"setter-return"),@"ticket"),"all four events share ticket");CHECK(Num(Last(@"setter-return"),@"decisionObserved")&&Num(Last(@"setter-return"),@"forwardObserved"),"after reports observation");CHECK(gOrigCalls==1&&RectEqual(player->_frame,proposal),"original once exact frame");CHECK(gTraceScopeDepth==0,"normal hook popped");unsigned n=gRowCount;CHECK(RectEqual(DYYYRotationTraceRect(player,@"bounds",proposal,@"outside"),proposal),"outside rect transparent");CHECK(n==gRowCount,"outside decision no log");Hook_setBounds(player,proposal);CGPoint p={11,19};Hook_setCenter(player,p);CHECK(gOrigCalls==3&&RectEqual(player->_bounds,proposal)&&PointEqual(player->_center,p),"three wrappers preserve arguments");
 CHECK(!Num(Last(@"dyyy-decision"),@"rewritten")&&!Num(Last(@"dyyy-forward"),@"rewritten"),"unchanged proposal reports no rewrite");
 uint64_t z=DYYYRotationTraceBefore(player,@"frame",proposal);CGRect changed=proposal;changed.size.width+=5;
 CHECK(RectEqual(DYYYRotationTraceRect(player,@"frame",changed,@"changed"),changed),"rewritten geometry remains exact outgoing");DYYYRotationTraceForward(player,@"frame",changed,@"changed");
 CHECK(Num(Last(@"dyyy-decision"),@"rewritten")&&Num(Last(@"dyyy-forward"),@"rewritten"),"changed outgoing reports rewritten");DYYYRotationTraceAfter(player,z,YES);
 CGRect nan=proposal;nan.origin.x=NAN;z=DYYYRotationTraceBefore(player,@"frame",nan);CGRect out=DYYYRotationTraceRect(player,@"frame",nan,@"nan");
 CHECK(isnan(out.origin.x)&&!Num(Last(@"dyyy-decision"),@"rewritten"),"NaN proposal equality and return preserved");DYYYRotationTraceAfter(player,z,YES);
}
static void nested(void){Begin();uint64_t t[5];for(unsigned i=0;i<5;i++)t[i]=DYYYRotationTraceBefore(player,@"frame",proposal);CHECK(t[0]&&t[1]&&t[2]&&t[3]&&!t[4]&&gTraceScopeDepth==4,"TLS depth bounded at four");DYYYRotationTraceAfter(player,t[0],YES);CHECK(gTraceScopeDepth==4,"out-of-order after does not pop");for(int i=3;i>=0;i--)DYYYRotationTraceAfter(player,t[i],YES);CHECK(gTraceScopeDepth==0&&Count(@"setter-return")==4,"nested LIFO all popped");}
static void disable_pop(void){Begin();uint64_t t=DYYYRotationTraceBefore(player,@"frame",proposal);CHECK(t&&gTraceScopeDepth==1,"enabled before establishes ticket");gDiagPresent=YES;gDiag=NO;DYYYRotationTraceAfter(player,t,YES);CHECK(!gTraceScopeDepth,"disabled after still pops");CHECK(!Count(@"setter-return"),"disabled after no record");unsigned n=gOrigCalls;Hook_setFrame(player,proposal);CHECK(gOrigCalls==n+1&&RectEqual(player->_frame,proposal),"diagnostic off preserves original operation");}
static void stop_paths(void){Begin();gNow+=16;CHECK(!DYYYRotationTraceActive(),"expired");CHECK([Get(Last(@"observation-ended"),@"reason") isEqualToString:@"expired"],"expiry record");Begin();gTraceController=nil;CHECK(!DYYYRotationTraceActive(),"manual owner nil stops");CHECK([Get(Last(@"observation-ended"),@"reason") isEqualToString:@"owner-gone"],"owner reason");Begin();gStoreStats.accepting=false;gStoreStats.worker_done=true;gStoreStats.last_errno=5;CHECK(!DYYYRotationTraceActive(),"writer failure stops");CHECK(!DYYYRotationTraceBefore(player,@"frame",proposal),"writer stopped no before");}
static void only_tt(void){Begin();UIView *ordinary=View([UIView class],win);UIView *other=(id)View([TTPlayerView2 class],(id)View([UIWindow class],nil));CHECK(!DYYYRotationTraceBefore(ordinary,@"frame",proposal)&&ordinary->_reads==0,"ordinary same-window no geometry");CHECK(!DYYYRotationTraceBefore(other,@"frame",proposal)&&other->_reads==0,"other window no geometry");UIView *unrelated=View([TTPlayerView2 class],win);CHECK(!DYYYRotationTraceBefore(unrelated,@"frame",proposal)&&unrelated->_reads==0,"same window unrelated TT2 no geometry");CHECK(!gTraceEpoch.geometry,"rejected views consume no budget");}
static void unwind(void){Begin();gOrigThrow=YES;BOOL caught=NO;@try{Hook_setFrame(player,proposal);}@catch(id e){caught=YES;}CHECK(caught&&gOrigCalls==1,"original exception preserved once");CHECK(Count(@"setter-unwound")==1&&!Count(@"setter-return"),"unwound exact event");CHECK(!gTraceScopeDepth,"unwind pops");gOrigThrow=NO;player->_throwGetter=YES;Hook_setFrame(player,proposal);CHECK(gOrigCalls==2&&RectEqual(player->_frame,proposal),"diagnostic getter failure still original once");}
static uint64_t nestedEpoch;
static void NestedBegin(void){nestedEpoch=Begin();}
static void NestedCoreBegin(void){nestedEpoch=DYYYTraceBeginCore(controller,(CGSize){844,390},nil);}
static void NestedOrig(void){Hook_setFrame(player,proposal);}
static void getter_reentry(void){
 Begin();uint64_t old=gTraceEpoch.epoch;gGetterCallback=NestedBegin;Hook_setFrame(player,proposal);
 CHECK(gCallbacks==1&&nestedEpoch==0&&gTraceEpoch.epoch==old,"getter public begin guarded");
 CHECK(gOrigCalls==1&&gTraceScopeDepth==0&&!gTraceReading,"getter reentry preserves original and guards");
 unsigned calls=gOrigCalls,entries=Count(@"setter-entry");gGetterCallback=NestedOrig;Hook_setFrame(player,proposal);
 CHECK(gOrigCalls==calls+2&&Count(@"setter-entry")==entries+1,"getter nested setter still original once each, diagnostic skipped");
 CHECK(!gTraceScopeDepth&&!gTraceReading,"nested original no TLS leak");
 root->_throwGetter=YES;CHECK(!Begin()&&!gTraceOpening&&!gTraceReading,"begin getter exception no guard leak");CHECK(Begin(),"begin recovers after throw");
}
static void core_reentry(void){
 Begin();uint64_t old=gTraceEpoch.epoch;gGetterCallback=NestedCoreBegin;
 CHECK(!DYYYTraceBeforeCore(player,@"frame",proposal),"core stale snapshot rejects ticket");
 CHECK(nestedEpoch==old+1&&gTraceEpoch.epoch==nestedEpoch&&gTraceEpoch.active&&!gTraceScopeDepth,"core before preserves new epoch without stale scope");
 old=gTraceEpoch.epoch;gGetterCallback=NestedCoreBegin;DYYYTraceEndCore(controller,old,NO);
 CHECK(nestedEpoch==old+1&&gTraceEpoch.active&&!Count(@"completion"),"completion snapshot cannot close or label nested epoch");
 uint64_t t=DYYYRotationTraceBefore(player,@"frame",proposal);old=gTraceEpoch.epoch;gGetterCallback=NestedCoreBegin;DYYYTraceAfterCore(player,t,YES);
 CHECK(nestedEpoch==old+1&&!gTraceScopeDepth&&!Count(@"setter-return"),"after pops first and rejects old epoch snapshot");
 t=DYYYRotationTraceBefore(player,@"frame",proposal);player->_throwGetter=YES;DYYYRotationTraceAfter(player,t,YES);
 CHECK(!gTraceScopeDepth&&!gTraceReading,"after throwing getter no scope or guard leak");
}
static void late_completion(void){
 uint64_t e=Begin();DYYYRotationTraceBound(controller,e,NO);
 CHECK(!Count(@"completion")&&DYYYRotationTraceActive(),"registration rejection is not completion");
 DYYYRotationTraceLeave(controller);CHECK(!DYYYRotationTraceActive()&&!gTraceEpoch.completion_seen,"leave ends only sampling");
 DYYYRotationTraceEnd(controller,e,YES);DYYYRotationTraceEnd(controller,e,NO);
 CHECK(Count(@"completion")==1&&Num(Last(@"completion"),@"cancelled")&&!Num(Last(@"completion"),@"samplingActive"),"late cancelled completion retained once after leave");
 ReplayCoordinator *c=[ReplayCoordinator new];c->_throw=YES;
 CHECK(!DYYYRotationTraceBegin(controller,(CGSize){844,390},c)&&!gTraceEpoch.active&&!gTraceWindow,"context getter exception closes own published epoch");
 CHECK(!gTraceReading&&!gTraceOpening&&Begin(),"begin context exception recovery");
}
static void epoch_cap(void){
 for(unsigned i=0;i<DYYY_TRACE_EPOCH_MAX;i++) CHECK(Begin(),"per-process allowed epochs");
 unsigned reads=root->_reads,rows=gRowCount,calls=gOrigCalls;
 CHECK(!Begin()&&!gTraceEpoch.active,"ninth epoch refuses and stops old sampling");
 CHECK(root->_reads==reads&&gRowCount==rows,"process cap refuses before geometry or formatting");
 Hook_setFrame(player,proposal);CHECK(gOrigCalls==calls+1&&RectEqual(player->_frame,proposal),"process cap preserves original setter");
}
static void no_effect(void){Begin();unsigned r=root->_writes,p=parent->_writes,w=win->_writes;DYYYRotationTraceContainer(root,player,@"refresh-after",3);uint64_t t=DYYYRotationTraceBefore(player,@"frame",proposal);CGRect x=DYYYRotationTraceRect(player,@"frame",proposal,@"x");DYYYRotationTraceForward(player,@"frame",x,@"x");DYYYRotationTraceAfter(player,t,YES);CHECK(root->_writes==r&&parent->_writes==p&&win->_writes==w&&!player->_writes,"all observers no setters");CHECK(!root->_layouts&&!player->_layouts&&!parent->_layouts&&!win->_layouts,"all observers no layout");errno=ERANGE;DYYYRotationTraceBefore(player,@"frame",proposal);CHECK(errno==ERANGE,"public errno preserved");}
typedef void (*CaseFn)(void);
int main(int argc,char **argv){if(argc!=2)return 2;Setup();const char *name=argv[1];CaseFn fn=NULL;
#define CASE(n,f) if(!strcmp(name,n))fn=f;
 CASE("completion_cancel_dedupe",complete)
 CASE("old_completion_new_epoch",old_completion)
 CASE("config_and_main_gates",gates)
 CASE("geometry_48_and_reset",budget)
 CASE("fallback_direction_epoch",fallback)
 CASE("throwing_before_no_tls",throw_before)
 CASE("setter_ticket_and_orig",ticket)
 CASE("nested_stack_four",nested)
 CASE("disabled_after_pop",disable_pop)
 CASE("expiry_owner_writer",stop_paths)
 CASE("before_only_same_window_tt2",only_tt)
 CASE("orig_exception_unwind",unwind)
 CASE("getter_public_reentry",getter_reentry)
 CASE("core_epoch_reentry",core_reentry)
 CASE("late_completion_and_begin_context_throw",late_completion)
 CASE("process_epoch_cap",epoch_cap)
 CASE("observer_no_effect_errno",no_effect)
 if(!fn)return 2;@try{fn();}@catch(id e){failures++;fprintf(stderr,"FAIL uncaught Objective-C exception\n");}
 printf("{\"case\":\"%s\",\"checks\":%u,\"failures\":%u,\"events\":%u}\n",name,checks,failures,gRowCount);return failures?1:0;
}
