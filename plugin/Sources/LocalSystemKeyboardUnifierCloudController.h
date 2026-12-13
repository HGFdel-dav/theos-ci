#pragma once
#import <Foundation/Foundation.h>
#import "LocalSystemKeyboardUnifierCloudLifecycle.h"
/* Immutable read of the CURRENT input session. Never provide document text.
 * Unknown secure state rejects before pinyin is normalized. Candidate strings
 * are native surfaces, not native candidate objects (private ABI is separate). */
@interface LocalSystemKeyboardUnifierCloudSnapshot : NSObject
@property(nonatomic,readonly) LKUCloudContext context;
@property(nonatomic,copy,readonly) NSString *query;
@property(nonatomic,copy,readonly) NSArray<NSString *> *candidateSurfaces;
- (instancetype)initWithContext:(LKUCloudContext)context markedPinyin:(NSString *)pinyin candidateSurfaces:(NSArray<NSString *> *)surfaces;
@end
@protocol LocalSystemKeyboardUnifierCloudCancellation <NSObject>
- (void)cancel;
@end
typedef void (^LKUCloudTransportCompletion)(NSData *data, NSHTTPURLResponse *response, NSError *error);
@protocol LocalSystemKeyboardUnifierCloudTransport <NSObject>
/* Must return promptly. Completion can run on any queue; only once is needed.
 * Production transport rejects redirects and bounds response size to 64 KiB. */
- (id<LocalSystemKeyboardUnifierCloudCancellation>)startRequest:(NSURLRequest *)request completion:(LKUCloudTransportCompletion)completion;
@end
/* All public controller methods are MAIN-THREAD only; wrong-queue calls fail
 * closed. The supplier is re-read before sending and before delivery; it must
 * read real, current state, not return a captured request snapshot.
 * Successful delivery proposes a surface; it does NOT insert into TI or text. */
typedef LocalSystemKeyboardUnifierCloudSnapshot *(^LKUCloudSnapshotProvider)(void);
typedef void (^LKUCloudCandidateDelivery)(NSString *word, LocalSystemKeyboardUnifierCloudSnapshot *current);
@interface LocalSystemKeyboardUnifierCloudController : NSObject
- (instancetype)init; /* lazy ephemeral NSURLSession transport; no automatic request */
- (instancetype)initWithTransport:(id<LocalSystemKeyboardUnifierCloudTransport>)transport;
- (BOOL)beginWithSnapshot:(LocalSystemKeyboardUnifierCloudSnapshot *)snapshot currentSnapshot:(LKUCloudSnapshotProvider)current delivery:(LKUCloudCandidateDelivery)delivery;
/* Call synchronously at composition end, secure entry, focus/layout/config
 * change, keyboard dismissal and teardown. No callback follows cancellation. */
- (void)invalidate;
@end
