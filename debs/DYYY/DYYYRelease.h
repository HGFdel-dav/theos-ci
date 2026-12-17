#ifndef DYYYRelease_h
#define DYYYRelease_h
/* Injected by the release flags; never changes UIKit hooks or preference logic. */
#if defined(__OBJC__) && defined(DYYY_STRIP_LOGS) && DYYY_STRIP_LOGS
#import <Foundation/Foundation.h>
#include <syslog.h>
#define DYYY_KEEP_SYSTEM_NSLOG 1
#define NSLog(...) do {} while (0)
#define syslog(...) do {} while (0)
#endif
#endif
