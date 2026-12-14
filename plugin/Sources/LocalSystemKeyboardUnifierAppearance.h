#pragma once
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
/* Source defaults off. Only the pinned Apple package-candidate build may enable this path. */
#ifndef LOCAL_SYSTEMKEYBOARDUNIFIER_RUNTIME_ENABLED
#define LOCAL_SYSTEMKEYBOARDUNIFIER_RUNTIME_ENABLED 0
#endif
FOUNDATION_EXPORT BOOL local_systemkeyboardunifier_installAppearance(void);
FOUNDATION_EXPORT BOOL local_systemkeyboardunifier_installViewAppearance(BOOL candidates);
FOUNDATION_EXPORT BOOL local_systemkeyboardunifier_hasSharedTraits(void);
FOUNDATION_EXPORT id local_systemkeyboardunifier_shadowTraits(id,SEL,id,id,IMP);
FOUNDATION_EXPORT BOOL local_systemkeyboardunifier_installTraitAppearance(void);
FOUNDATION_EXPORT BOOL local_systemkeyboardunifier_appearanceInputAllowed(void);
