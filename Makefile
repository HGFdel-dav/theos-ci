DEBUG = 0
FINALPACKAGE = 1
THEOS_PACKAGE_SCHEME = roothide
ARCHS = arm64e
TARGET = iphone:clang:15.5:15.0
include $(THEOS)/makefiles/common.mk

# Plain page class only. No replacement controller or runtime menu edits.
TWEAK_NAME = CLXPlainPrefs CLXRuntimeUIKit CLXRuntimePaste
# Theos stages the page dylib under its exact same-name filter.
CLXPlainPrefs_FILES = source/CLXIBackupController.m source/CLXIPaths.m source/CLXIStore.m source/CLXIPackageGate.m source/CLXPackageGate.x
CLXPlainPrefs_FRAMEWORKS = Foundation CoreFoundation UIKit UniformTypeIdentifiers
CLXPlainPrefs_PRIVATE_FRAMEWORKS = Preferences
CLXPlainPrefs_CFLAGS = -fobjc-arc -fvisibility=hidden -DCLXI_STRIP_LOGS=1 -Isource
CLXPlainPrefs_LDFLAGS = -Wl,-x -Wl,-dead_strip -Wl,-S

CLXRuntimeUIKit_FILES = source/CLXRuntimeCompat.x
CLXRuntimeUIKit_FRAMEWORKS = Foundation
CLXRuntimeUIKit_CFLAGS = -fobjc-arc -fvisibility=hidden -DCLXI_STRIP_LOGS=1 -Isource
CLXRuntimeUIKit_LDFLAGS = -Wl,-x -Wl,-dead_strip -Wl,-S
CLXRuntimePaste_FILES = source/CLXRuntimeCompat.x
CLXRuntimePaste_FRAMEWORKS = Foundation
CLXRuntimePaste_CFLAGS = -fobjc-arc -fvisibility=hidden -DCLXI_STRIP_LOGS=1 -Isource
CLXRuntimePaste_LDFLAGS = -Wl,-x -Wl,-dead_strip -Wl,-S
include $(THEOS_MAKE_PATH)/tweak.mk

# Use stage only. Never produce a page-only .deb with the original package id.
before-package::
	@echo 'Package only from the full, verified iOS distribution.' >&2; exit 1
