// Extension of unchanged ci/dyyy-four-work/tests/rotation_host_support.h.
// GNU-only ABI boundary: fake objects live until process exit; no weak zeroing/lifetime proof.
typedef void(^ReplayBlock)(void);
static double gAnimation;
static void (*gAfterFrameWrite)(UIView *view);
#ifndef __unused
#define __unused __attribute__((unused))
#endif
#ifdef __APPLE__
static ReplayBlock gQueue[256];static NSUInteger gQueueCount,gQueueHead;
static void EnqueueReplay(ReplayBlock block){if(gQueueCount>=256)abort();gQueue[gQueueCount++]=[block copy];}
#ifdef dispatch_async
#undef dispatch_async
#endif
#define dispatch_async(queue,...) EnqueueReplay(__VA_ARGS__)
static NSUInteger Pending(void){return gQueueCount-gQueueHead;}
static BOOL RunNext(void){if(!Pending())return NO;ReplayBlock b=gQueue[gQueueHead];gQueue[gQueueHead++]=nil;b();return YES;}
#else
@interface NSException:NSObject @end
@implementation NSException @end
struct ReplayBlockDescriptor {uintptr_t reserved,size;void(*copy)(void *,const void *);void(*dispose)(const void *);};
struct ReplayBlockLayout {void *isa;int flags,reserved;void(*invoke)(void *);struct ReplayBlockDescriptor *descriptor;};
void *_NSConcreteStackBlock[32];void *_NSConcreteGlobalBlock[32];
void _Block_object_assign(void *dst,const void *src,int flags){(void)flags;*(const void**)dst=src;}
void _Block_object_dispose(const void *obj,int flags){(void)obj;(void)flags;}
static void *ReplayBlockCopy(const void *value){
 const struct ReplayBlockLayout *b=value;
 if(b->flags&(1<<28))return (void*)value;
 void *copy=malloc(b->descriptor->size);if(!copy)abort();memcpy(copy,value,b->descriptor->size);
 if(b->flags&(1<<25))b->descriptor->copy(copy,value);
 return copy;
}
static void *gQueue[256];static NSUInteger gQueueCount,gQueueHead;
static id dispatch_get_main_queue(void){return nil;}
static void dispatch_async(id queue,ReplayBlock block){(void)queue;if(gQueueCount>=256)abort();gQueue[gQueueCount++]=ReplayBlockCopy((const void *)block);}
static NSUInteger Pending(void){return gQueueCount-gQueueHead;}
static BOOL RunNext(void){if(!Pending())return NO;struct ReplayBlockLayout *b=gQueue[gQueueHead++];b->invoke(b);return YES;}
#endif
static void Drain(void){NSUInteger steps=0;while(Pending()){if(++steps>200)abort();RunNext();}}
static void Reset(void){gQueueCount=gQueueHead=0;gAnimation=0;gMain=YES;gFS=YES;gAgreement=YES;gAfterFrameWrite=NULL;}
@protocol DYYYLiveMediaAccess
- (UIView *)mediaContainer;
@end
@interface HTSLive4LayerContainerView:UIView<DYYYLiveMediaAccess> {UIView *_media;}
@property(assign) UIView *mediaContainer;
@end
@implementation HTSLive4LayerContainerView
@synthesize mediaContainer=_media;
@end
@interface TTPlayerView2:UIView @end
@implementation TTPlayerView2 @end
@interface TTPlayerSubclass:TTPlayerView2 @end
@implementation TTPlayerSubclass @end
@interface LiveSubclass:HTSLive4LayerContainerView @end
@implementation LiveSubclass @end
