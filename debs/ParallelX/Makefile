# Apple clang already implements the arm64e ABI, including return-address PAC.
# Generic pac-ret plus the arm64e ABI produced two PAC instructions in clone0.4.
# Do not restore Linux linker/header workarounds here.
ifneq ($(shell uname -s),Darwin)
$(error Build on a GitHub macOS runner; iSH/Linux builds are not supported)
endif

# A single user-supplied RootHide/arm64e vendor baseline cannot be repackaged as
# a verified rootless engine. Keep old versions' builds in their own commits.
ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
$(error alpha511 requires its original RootHide arm64e runtime)
endif
ARCHS = arm64e
PACKAGE_FORMAT = deb

TARGET = iphone:15.5:15.0
SDKVERSION = 15.5
FINALPACKAGE = 1

# Generate scheme-specific control and the in-page Root.plist before Theos
# parses package metadata. This keeps rootless/roothide filenames correct.
$(shell ./tools/generate_maintainer_scripts.sh "$(THEOS_PACKAGE_SCHEME)" >/dev/null 2>&1)
$(shell python3 ./tools/make_parallelx_root_overlay.py >/dev/null 2>&1)

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ParallelXClone
ParallelXClone_FILES = Tweak.xm \
	Common/PXCloneCrane.m \
	Common/PXCloneMenu.m \
	Common/PXCloneLaunch.m \
	Common/PXCloneURLRouter.m \
	Common/PXClonePaths.m \
	Common/PXCloneProbe.m \
	Common/PXClonePolicy.m \
	Common/PXClonePrefs.m \
	Common/PXCloneTrace.m \
	Common/PXCloneRuntime.m \
	Common/PXWindowMemory.m \
	Common/PXVisibleActivity.m \
	Common/PXQuitInventory.swift \
	Common/PXWindowInputDiagnostics.m \
	Common/PXWindowMemoryStore.m
ParallelXClone_CFLAGS = -fobjc-arc -I$(THEOS_PROJECT_DIR) -Wno-unused-parameter -fvisibility=hidden -DPXCLONE_STRIP_LOGS=1 -DPXWM_STORE_RUNTIME_ONLY=1
# The Swift inventory runs on explicit quit; favor size on that cold path.
ParallelXClone_SWIFTFLAGS = -Osize
ParallelXClone_LDFLAGS = -Wl,-x -Wl,-dead_strip
ParallelXClone_FRAMEWORKS = Foundation UIKit QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk

LIBRARY_NAME = ParallelXPrefsUI
ParallelXPrefsUI_FILES = Prefs/PXCloneAccountsController.m \
	Prefs/PXClonePickerRefresh.m \
	Prefs/PXWindowMemoryController.m \
	Common/PXWindowMemoryStore.m \
	Common/PXCloneCrane.m \
	Common/PXClonePaths.m \
	Common/PXCloneProbe.m \
	Common/PXClonePrefs.m \
	Common/PXCloneTrace.m \
	Common/PXCloneRuntime.m
ParallelXPrefsUI_CFLAGS = -fobjc-arc -I$(THEOS_PROJECT_DIR) -Wno-unused-parameter -fvisibility=hidden -Oz -DPXWM_STORE_SETTINGS_ONLY=1
ParallelXPrefsUI_LDFLAGS = -Wl,-x -Wl,-dead_strip
ParallelXPrefsUI_FRAMEWORKS = Foundation UIKit
ParallelXPrefsUI_PRIVATE_FRAMEWORKS = Preferences
ParallelXPrefsUI_INSTALL_PATH = /Library/MobileSubstrate/DynamicLibraries

include $(THEOS_MAKE_PATH)/library.mk

# Reject corrupted arm64e return-address signing in the actual staged images.
# This runs on the CI runner after both injected dylibs are staged.
PX_EXPECTED_ARCH = $(if $(filter rootless,$(THEOS_PACKAGE_SCHEME)),arm64,arm64e)
after-stage::
	@python3 tools/check_pac.py --expect-arch $(PX_EXPECTED_ARCH) \
		"$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/ParallelXClone.dylib" \
		"$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/ParallelXPrefsUI.dylib"

# One merged ParallelX package: preserve the alpha511 vendor payload, then
# overlay only the original Root.plist with the new in-page account row.
before-package::
	@mkdir -p "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries"
	@cp vendor/alpha511/Library/MobileSubstrate/DynamicLibraries/ParallelX.dylib "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/ParallelX.dylib"
	@chmod 755 "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/ParallelX.dylib"
	@cp vendor/alpha511/Library/MobileSubstrate/DynamicLibraries/ParallelX.plist "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/ParallelX.plist"
	@chmod 644 "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/ParallelX.plist"
	@cp vendor/alpha511/Library/MobileSubstrate/DynamicLibraries/ParallelXCameraSupport.dylib "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/ParallelXCameraSupport.dylib"
	@chmod 755 "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/ParallelXCameraSupport.dylib"
	@cp vendor/alpha511/Library/MobileSubstrate/DynamicLibraries/ParallelXCameraSupport.plist "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/ParallelXCameraSupport.plist"
	@chmod 644 "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/ParallelXCameraSupport.plist"
	@mkdir -p "$(THEOS_STAGING_DIR)/Library/PreferenceBundles/ParallelXPrefs.bundle"
	@cp -a vendor/alpha511/Library/PreferenceBundles/ParallelXPrefs.bundle/. "$(THEOS_STAGING_DIR)/Library/PreferenceBundles/ParallelXPrefs.bundle/"
	@cp layout/Library/PreferenceBundles/ParallelXPrefs.bundle/Root.plist "$(THEOS_STAGING_DIR)/Library/PreferenceBundles/ParallelXPrefs.bundle/Root.plist"
	@chmod 644 "$(THEOS_STAGING_DIR)/Library/PreferenceBundles/ParallelXPrefs.bundle/Root.plist"
	@mkdir -p "$(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences"
	@cp vendor/alpha511/Library/PreferenceLoader/Preferences/ParallelX.plist "$(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/ParallelX.plist"
	@chmod 644 "$(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/ParallelX.plist"
	@cp ParallelXPrefsUI.plist "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/ParallelXPrefsUI.plist"
	@chmod 644 "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/ParallelXPrefsUI.plist"
	@python3 tools/stage_vendor_main.py --image main --destination "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/ParallelX.dylib"
	@python3 tools/stage_vendor_main.py --image prefs --destination "$(THEOS_STAGING_DIR)/Library/PreferenceBundles/ParallelXPrefs.bundle/ParallelXPrefs"

before-all::
	@./tools/generate_maintainer_scripts.sh "$(THEOS_PACKAGE_SCHEME)"
	@python3 ./tools/make_parallelx_root_overlay.py
