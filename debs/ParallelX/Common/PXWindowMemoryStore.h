#pragma once
#import <Foundation/Foundation.h>
#import "PXWindowMemoryPolicy.h"

/* Each shipped target defines one role; standalone/native fixtures define
 * neither and keep both APIs. These defines must match all target callers. */
#if defined(PXWM_STORE_RUNTIME_ONLY) && defined(PXWM_STORE_SETTINGS_ONLY)
#error PXWindowMemoryStore build roles are mutually exclusive
#endif

NS_ASSUME_NONNULL_BEGIN
FOUNDATION_EXPORT NSString *const PXWindowMemoryNotification;
FOUNDATION_EXPORT NSString *const PXWindowMemoryDidLoadNotification;
FOUNDATION_EXPORT NSString *const PXWindowDiagnosticStatusNotification;

/* Uses the existing cached RootHide path resolver and verified atomic I/O.
 * The document is isolated from CXStore: account/UI writers cannot overwrite it.
 * All disk work, locking, serialization and diagnostics run off the main queue. */
@interface PXWindowMemoryStore : NSObject
+ (instancetype)shared;
- (NSDictionary *)snapshot;
- (BOOL)isLoaded;
/* Zero until an enabled snapshot has been loaded. Never persisted as a preference. */
- (uint64_t)hostDiagnosticEpoch;
#if !defined(PXWM_STORE_RUNTIME_ONLY)
- (NSString *)errorText;
/* Diagnostic health is independent: a logging failure never invalidates the
 * geometry snapshot or toggles the memory feature. */
- (uint64_t)diagnosticStatus;
- (NSString *)diagnosticStatusText;
#endif
- (void)reload;
#if !defined(PXWM_STORE_SETTINGS_ONLY)
/* Only the real completed resize calls saveGeometry. Position updates merge
 * with the latest same-direction record under the existing file lock, creating
 * a record from the observed geometry if no remembered size exists. */
- (void)saveGeometry:(PXWMGeometry)geometry bundle:(NSString *)bundle
        orientation:(unsigned)orientation observedEpoch:(uint64_t)epoch;
- (void)savePosition:(PXWMGeometry)geometry bundle:(NSString *)bundle
        orientation:(unsigned)orientation observedEpoch:(uint64_t)epoch;
#endif
#if !defined(PXWM_STORE_RUNTIME_ONLY)
- (void)setMemoryEnabled:(BOOL)enabled completion:(void (^)(BOOL ok))completion;
- (void)setDiagnosticsEnabled:(BOOL)enabled completion:(void (^)(BOOL ok))completion;
- (void)clearMemoryWithCompletion:(void (^)(BOOL ok))completion;
#endif
- (void)diagnostic:(NSString *)event details:(NSDictionary *)details;
/* Low-volume input trace: separate bounded ring from geometry diagnostics. */
- (void)inputDiagnostic:(NSString *)event details:(NSDictionary *)details;
@end

#if !defined(PXWM_STORE_SETTINGS_ONLY)
FOUNDATION_EXPORT BOOL PXWindowMemoryGeometry(NSDictionary *snapshot, NSString *bundle,
                                            unsigned orientation, PXWMGeometry *result);
#endif
NS_ASSUME_NONNULL_END
