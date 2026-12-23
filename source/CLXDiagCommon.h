#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <os/log.h>

FOUNDATION_EXPORT os_log_t _Nonnull CLXDiagLogger(void);
FOUNDATION_EXPORT void CLXDiagInstallObservers(void);
FOUNDATION_EXPORT void CLXDiagLoaded(void);
FOUNDATION_EXPORT void CLXDiagRootState(id _Nonnull controller);
FOUNDATION_EXPORT void CLXDiagEvent(const char * _Nonnull event);
FOUNDATION_EXPORT void CLXDiagManagerState(id _Nullable values);
