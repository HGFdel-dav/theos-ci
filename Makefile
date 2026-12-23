DEBUG = 0
FINALPACKAGE = 1
THEOS_PACKAGE_SCHEME = roothide
ARCHS = arm64e
TARGET = iphone:clang:15.5:15.0
include $(THEOS)/makefiles/common.mk
# Theos locates target.plist beside the Makefile, before falling back to Filter.plist.
LOCAL_INSTALL_PATH = /Library/MobileSubstrate/DynamicLibraries

# Original runtime images and top-level entry stay unchanged; only the inner menu gains the backup row.
# Every target runs through its same-named exact per-process filter plist.
TWEAK_NAME = CLXPlainPrefs CLXDiagPrefs CLXDiagSpringBoard CLXDiagUIKit CLXDiagPaste
# Stage rules look for $(target).plist or project-local Filter.plist; supply exact per-target files.
CLXPlainPrefs_FILES = source/CLXIBackupController.m source/CLXIPaths.m source/CLXIStore.m
CLXPlainPrefs_FRAMEWORKS = Foundation CoreFoundation UIKit UniformTypeIdentifiers
CLXPlainPrefs_PRIVATE_FRAMEWORKS = Preferences
CLXPlainPrefs_CFLAGS = -fobjc-arc -fvisibility=hidden -DCLXI_STRIP_LOGS=1 -Isource
CLXPlainPrefs_LDFLAGS = -Wl,-x -Wl,-dead_strip -Wl,-S

CLXDiagPrefs_FILES = source/CLXDiagCommon.m source/CLXIPaths.m source/CLXDiagPrefs.xm
CLXDiagSpringBoard_FILES = source/CLXDiagCommon.m source/CLXIPaths.m source/CLXDiagSpringBoard.xm
CLXDiagUIKit_FILES = source/CLXDiagCommon.m source/CLXIPaths.m source/CLXDiagUIKit.xm
CLXDiagPaste_FILES = source/CLXDiagCommon.m source/CLXIPaths.m source/CLXDiagPaste.xm
CLXDiagPrefs_FRAMEWORKS = Foundation CoreFoundation UIKit
CLXDiagSpringBoard_FRAMEWORKS = Foundation CoreFoundation UIKit
CLXDiagUIKit_FRAMEWORKS = Foundation CoreFoundation UIKit
CLXDiagPaste_FRAMEWORKS = Foundation CoreFoundation UIKit
CLXDiagPrefs_PRIVATE_FRAMEWORKS = Preferences
CLXDiagPrefs_CFLAGS = -fobjc-arc -fvisibility=hidden -DCLX_DIAG_ONLY=1 -Isource
CLXDiagSpringBoard_CFLAGS = -fobjc-arc -fvisibility=hidden -DCLX_DIAG_ONLY=1 -Isource
CLXDiagUIKit_CFLAGS = -fobjc-arc -fvisibility=hidden -DCLX_DIAG_ONLY=1 -Isource
CLXDiagPaste_CFLAGS = -fobjc-arc -fvisibility=hidden -DCLX_DIAG_ONLY=1 -Isource
CLXDiagPrefs_LDFLAGS = -Wl,-x -Wl,-dead_strip -Wl,-S
CLXDiagSpringBoard_LDFLAGS = -Wl,-x -Wl,-dead_strip -Wl,-S
CLXDiagUIKit_LDFLAGS = -Wl,-x -Wl,-dead_strip -Wl,-S
CLXDiagPaste_LDFLAGS = -Wl,-x -Wl,-dead_strip -Wl,-S
include $(THEOS_MAKE_PATH)/tweak.mk

# Never produce a page-only package from an unverified original distribution.
before-package::
	@echo 'Package only from the full, verified iOS distribution.' >&2; exit 1
