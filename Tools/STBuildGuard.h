// Forced include for both ObjC products. Keep CLI printf diagnostics intact.
#pragma once
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#import <Availability.h>
#if !__has_feature(objc_arc)
#error SwapTune requires ARC
#endif
#if !defined(__arm64e__)
#error SwapTune requires the Apple arm64e ABI
#endif
#if __IPHONE_OS_VERSION_MAX_ALLOWED != 150500
#error SwapTune must compile with iPhoneOS15.5.sdk
#endif
#if __IPHONE_OS_VERSION_MIN_REQUIRED != 150500
#error SwapTune deployment target must remain iOS 15.5
#endif
#if defined(ST_STRIP_NSLOG) && ST_STRIP_NSLOG
#include <syslog.h>
#define NSLog(...) do { } while (0)
#define syslog(...) do { } while (0)
#endif
#endif
