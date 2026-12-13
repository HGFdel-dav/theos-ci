#pragma once
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
/* This is a local candidate. Turn on only after ABI checks and Apple native regression gate pass. */
#ifndef LOCAL_SYSTEMKEYBOARDUNIFIER_RUNTIME_VALIDATED
#define LOCAL_SYSTEMKEYBOARDUNIFIER_RUNTIME_VALIDATED 0
#endif
FOUNDATION_EXPORT void local_systemkeyboardunifier_installAppearance(void);
FOUNDATION_EXPORT void local_systemkeyboardunifier_installViewAppearance(void);
FOUNDATION_EXPORT BOOL local_systemkeyboardunifier_hasSharedTraits(void);
FOUNDATION_EXPORT id local_systemkeyboardunifier_shadowTraits(id,SEL,id,id,IMP);
FOUNDATION_EXPORT void local_systemkeyboardunifier_installTraitAppearance(void);
FOUNDATION_EXPORT BOOL local_systemkeyboardunifier_appearanceInputAllowed(void);
