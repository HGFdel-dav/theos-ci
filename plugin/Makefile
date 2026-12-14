DEBUG = 0
FINALPACKAGE = 1

# Share architecture, SDK and deployment target with the PreferenceBundle.
include LocalSystemKeyboardUnifierBuild.mk
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = LocalSystemKeyboardUnifier
LocalSystemKeyboardUnifier_FILES = Hooks/LocalSystemKeyboardUnifierMain.xm Sources/LocalSystemKeyboardUnifierConfig.m Sources/LocalSystemKeyboardUnifierABI.m Sources/LocalSystemKeyboardUnifierRuntime.m Sources/LocalSystemKeyboardUnifierActions.m Sources/LocalSystemKeyboardUnifierGesture.c Sources/LocalSystemKeyboardUnifierRelease.c Sources/LocalSystemKeyboardUnifierPlane.c Sources/LocalSystemKeyboardUnifierRime.c Sources/LocalSystemKeyboardUnifierCloudCore.c Sources/LocalSystemKeyboardUnifierAppearance.m Sources/LocalSystemKeyboardUnifierAppearanceViews.m Sources/LocalSystemKeyboardUnifierAppearanceTraits.m Sources/LocalSystemKeyboardUnifierAppearanceCore.c Sources/LocalSystemKeyboardUnifierCloudCodec.m Sources/LocalSystemKeyboardUnifierCloudLifecycle.c Sources/LocalSystemKeyboardUnifierCloudController.m Sources/LocalSystemKeyboardUnifierDiagnostics.m
LocalSystemKeyboardUnifier_CFLAGS = -DLOCAL_SYSTEMKEYBOARDUNIFIER_RUNTIME_ENABLED=1 -Werror=macro-redefined -DTHEOS_PACKAGE_SCHEME_ROOTHIDE=1 -I./Headers -I./Sources -fvisibility=hidden -DLocalSystemKeyboardUnifier_STRIP_LOGS=1
LocalSystemKeyboardUnifier_OBJCFLAGS = -fobjc-arc
LocalSystemKeyboardUnifier_CCFLAGS = -fobjc-arc
LocalSystemKeyboardUnifier_LDFLAGS = -Wl,-x -Wl,-dead_strip -Wl,-map,$(GITHUB_WORKSPACE)/ci-out/tweak.map
LocalSystemKeyboardUnifier_FRAMEWORKS = UIKit Foundation CoreFoundation QuartzCore
# Link the injection ABI required by the selected Theos/ElleKit environment.
# Confirm the library name in the active toolchain before building.
LocalSystemKeyboardUnifier_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += LocalSystemKeyboardUnifierPrefs
include $(THEOS_MAKE_PATH)/aggregate.mk
