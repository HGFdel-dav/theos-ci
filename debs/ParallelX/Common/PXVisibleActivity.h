#pragma once
#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
/* Optional hook. Unsupported OS/image/backend leaves native behavior intact. */
FOUNDATION_EXPORT BOOL PXVisibleActivityInstall(void);
#ifdef __cplusplus
}
#endif
