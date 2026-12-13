#import "LocalSystemKeyboardUnifierCloudController.h"
#import "LocalSystemKeyboardUnifierCloudCodec.h"
#import <dispatch/dispatch.h>
#include <stdatomic.h>

@implementation LocalSystemKeyboardUnifierCloudSnapshot
- (instancetype)initWithContext:(LKUCloudContext)c markedPinyin:(NSString *)pinyin candidateSurfaces:(NSArray<NSString *> *)surfaces {
 if((self=[super init])) {
  _context=c;
  /* Test privacy eligibility BEFORE even examining caller's text. */
  if(local_systemkeyboardunifier_cloudEligible(&c,"a"))
   _query=[[LocalSystemKeyboardUnifierCloudCodec local_systemkeyboardunifier_query:pinyin] copy];
  NSMutableArray *safe=[NSMutableArray array];
  if(_query&&[surfaces isKindOfClass:NSArray.class]&&surfaces.count<=512) {
   for(id value in surfaces) {
    if(![value isKindOfClass:NSString.class]||[value length]>128) {_query=nil;break;}
    [safe addObject:[value precomposedStringWithCanonicalMapping]];
   }
  } else {_query=nil;}
  _candidateSurfaces=_query?[safe copy]:@[];
 }
 return self;
}
@end

/* One short-lived, nonpersistent session per request; NSURLSession keeps its
 * delegate alive until invalidation. Never retain an input manager/document. */
@interface LocalSystemKeyboardUnifierCloudTransfer : NSObject <LocalSystemKeyboardUnifierCloudCancellation, NSURLSessionDataDelegate>
@property(nonatomic,strong) NSURLSession *session;
@property(nonatomic,strong) NSURLSessionDataTask *task;
@property(nonatomic,strong) NSMutableData *buffer;
@property(nonatomic,strong) NSHTTPURLResponse *response;
@property(nonatomic,copy) LKUCloudTransportCompletion completion;
- (instancetype)initWithRequest:(NSURLRequest *)request completion:(LKUCloudTransportCompletion)completion;
@end
@implementation LocalSystemKeyboardUnifierCloudTransfer
- (instancetype)initWithRequest:(NSURLRequest *)request completion:(LKUCloudTransportCompletion)completion {
 if((self=[super init])) {
  _buffer=[NSMutableData data];_completion=[completion copy];
  NSURLSessionConfiguration *config=[NSURLSessionConfiguration ephemeralSessionConfiguration];
  config.URLCache=nil;config.HTTPCookieStorage=nil;config.URLCredentialStorage=nil;
  config.HTTPShouldSetCookies=NO;config.requestCachePolicy=NSURLRequestReloadIgnoringLocalCacheData;
  config.timeoutIntervalForRequest=4;config.timeoutIntervalForResource=5;
  config.HTTPMaximumConnectionsPerHost=1;
  NSOperationQueue *queue=[[NSOperationQueue alloc] init];queue.maxConcurrentOperationCount=1;
  _session=[NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:queue];
  _task=[_session dataTaskWithRequest:request];[_task resume];
 }
 return self;
}
- (void)cancel { @synchronized(self) {
 self.completion=nil;[self.task cancel];[self.session invalidateAndCancel];
 self.task=nil;self.session=nil;self.buffer=nil;self.response=nil;
} }
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition disposition))completionHandler {
 (void)session;(void)task;
 @synchronized(self) {
  BOOL ok=self.completion&&[response isKindOfClass:NSHTTPURLResponse.class]&&
   [(NSHTTPURLResponse *)response statusCode]==200&&response.expectedContentLength<=65536;
  if(ok)self.response=(NSHTTPURLResponse *)response;
  completionHandler(ok?NSURLSessionResponseAllow:NSURLSessionResponseCancel);
 }
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
 (void)session;
 @synchronized(self) {
  if(!self.completion||data.length>65536-self.buffer.length) {
   self.buffer=nil;self.response=nil;[task cancel];return;
  }
  [self.buffer appendData:data];
 }
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *request))completionHandler {
 (void)session;(void)task;(void)response;(void)request;completionHandler(nil);
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
 (void)task;
 LKUCloudTransportCompletion done=nil;NSData *data=nil;NSHTTPURLResponse *response=nil;
 @synchronized(self) {
  done=self.completion;self.completion=nil;
  if(!error&&self.response&&self.buffer.length) {data=[self.buffer copy];response=self.response;}
  self.buffer=nil;self.response=nil;self.task=nil;self.session=nil;
 }
 [session finishTasksAndInvalidate];if(done)done(data,response,error);
}
@end
@interface LocalSystemKeyboardUnifierCloudHTTPTransport : NSObject <LocalSystemKeyboardUnifierCloudTransport>
@end
@implementation LocalSystemKeyboardUnifierCloudHTTPTransport
- (id<LocalSystemKeyboardUnifierCloudCancellation>)startRequest:(NSURLRequest *)request completion:(LKUCloudTransportCompletion)completion {
 return [[LocalSystemKeyboardUnifierCloudTransfer alloc] initWithRequest:request completion:completion];
}
@end

@interface LocalSystemKeyboardUnifierCloudController () {
 LKUCloudLifecycle _state;
 _Atomic(uint64_t) _epoch;
}
@property(nonatomic,strong) id<LocalSystemKeyboardUnifierCloudTransport> transport;
@property(nonatomic,strong) id<LocalSystemKeyboardUnifierCloudCancellation> task;
@property(nonatomic,copy) LKUCloudSnapshotProvider current;
@property(nonatomic,copy) LKUCloudCandidateDelivery delivery;
- (void)clearPending;
@end
@implementation LocalSystemKeyboardUnifierCloudController
- (instancetype)init {return [self initWithTransport:[[LocalSystemKeyboardUnifierCloudHTTPTransport alloc] init]];}
- (instancetype)initWithTransport:(id<LocalSystemKeyboardUnifierCloudTransport>)transport {
 if(!transport)return nil;
 if((self=[super init])) {_transport=transport;atomic_init(&_epoch,0);}
 return self;
}
- (void)clearPending {
 local_systemkeyboardunifier_cloudInvalidate(&_state);
 [self.task cancel];self.task=nil;self.current=nil;self.delivery=nil;
}
- (void)invalidate {
 uint64_t old=atomic_load(&_epoch);
 while(old!=UINT64_MAX&&!atomic_compare_exchange_weak(&_epoch,&old,old+1)){}
 uint64_t epoch=old==UINT64_MAX?old:old+1;
 if(NSThread.isMainThread){[self clearPending];return;}
 __weak typeof(self) weakSelf=self;
 dispatch_async(dispatch_get_main_queue(),^{
  typeof(self) strongSelf=weakSelf;
  if(strongSelf&&atomic_load(&strongSelf->_epoch)==epoch)[strongSelf clearPending];
 });
}
- (void)dealloc {[_task cancel];}
- (BOOL)beginWithSnapshot:(LocalSystemKeyboardUnifierCloudSnapshot *)snapshot currentSnapshot:(LKUCloudSnapshotProvider)current delivery:(LKUCloudCandidateDelivery)delivery {
 [self invalidate];
 if(!NSThread.isMainThread||!snapshot||!current||!delivery)return NO;
 uint64_t epoch=atomic_load(&_epoch);if(epoch==UINT64_MAX)return NO;
 LKUCloudContext c=snapshot.context;
 uint64_t token=local_systemkeyboardunifier_cloudStart(&_state,&c,snapshot.query.UTF8String);
 if(!token)return NO;
 self.current=current;self.delivery=delivery;
 NSString *provider=c.provider==LKUCloudProviderBaidu?@"baidu":@"sogou";
 __weak typeof(self) weakSelf=self;
 /* One request at most for the latest composition; no cache or query logs. */
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.12*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  typeof(self) owner=weakSelf;
  if(!owner||atomic_load(&owner->_epoch)!=epoch||owner->_state.pending!=token)return;
  LocalSystemKeyboardUnifierCloudSnapshot *now=owner.current?owner.current():nil;
  LKUCloudContext active=now.context;
  if(!now||atomic_load(&owner->_epoch)!=epoch||
   !local_systemkeyboardunifier_cloudMatches(&owner->_state,token,&active,now.query.UTF8String)) {
   if(owner->_state.pending==token)[owner clearPending];return;
  }
  NSURLRequest *request=[LocalSystemKeyboardUnifierCloudCodec local_systemkeyboardunifier_requestForProvider:provider query:now.query];
  if(!request){[owner clearPending];return;}
  id<LocalSystemKeyboardUnifierCloudCancellation> task=[owner.transport startRequest:request completion:^(NSData *data,NSHTTPURLResponse *response,NSError *error){
   NSString *word=nil;
   if(!error&&[response isKindOfClass:NSHTTPURLResponse.class]&&response.statusCode==200)
    word=[LocalSystemKeyboardUnifierCloudCodec local_systemkeyboardunifier_wordForProvider:provider data:data];
   word=[word precomposedStringWithCanonicalMapping];
   dispatch_async(dispatch_get_main_queue(),^{
    typeof(self) strongSelf=weakSelf;
    if(!strongSelf||atomic_load(&strongSelf->_epoch)!=epoch||strongSelf->_state.pending!=token)return;
    LocalSystemKeyboardUnifierCloudSnapshot *live=strongSelf.current?strongSelf.current():nil;
    LKUCloudContext liveContext=live.context;
    /* A supplier may itself trigger cancellation; check epoch again. */
    if(atomic_load(&strongSelf->_epoch)!=epoch||strongSelf->_state.pending!=token)return;
    BOOL accepted=live&&local_systemkeyboardunifier_cloudTake(&strongSelf->_state,token,&liveContext,live.query.UTF8String);
    LKUCloudCandidateDelivery deliver=strongSelf.delivery;
    [strongSelf clearPending];
    if(accepted&&word.length&&![live.candidateSurfaces containsObject:word]&&deliver)
     deliver(word,live);
   });
  }];
  if(atomic_load(&owner->_epoch)!=epoch||owner->_state.pending!=token){[task cancel];return;}
  if(!task){[owner clearPending];return;}owner.task=task;
 });
 return YES;
}
@end
