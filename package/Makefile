# SwapTune 0.6.23 local repair candidate: build only on an approved GitHub macOS runner.
ifneq ($(GITHUB_ACTIONS),true)
$(error Local iOS builds are prohibited; run python3 Tools/st_package.py source instead)
endif
ifneq ($(shell uname -s),Darwin)
$(error Apple arm64e builds require a GitHub macOS runner, not iSH/Linux)
endif
THEOS_PACKAGE_SCHEME ?= roothide
ifneq ($(THEOS_PACKAGE_SCHEME),roothide)
$(error Only the approved RootHide arm64e scheme is supported)
endif
ifneq ($(strip $(THEOS_PACKAGE_INSTALL_PREFIX)),)
$(error RootHide payloads use logical paths with an empty package prefix)
endif

override ARCHS := arm64e
override TARGET := iphone:clang:15.5:15.5
override SDKVERSION := 15.5
override DEBUG := 0
override FINALPACKAGE := 1
PACKAGE_FORMAT = deb

include $(THEOS)/makefiles/common.mk

ST_BUILD_ID := $(shell git rev-parse --short=12 HEAD 2>/dev/null || echo source-only)
ST_COMMON_CFLAGS = -fobjc-arc -fblocks -fvisibility=hidden -Os -ISources \
	-DTHEOS_PACKAGE_SCHEME_ROOTHIDE=1 -DAPELIN_BOOTSTRAP_ROOTHIDE=1 \
	-DAPELIN_VERSION='"0.6.23"' -DAPELIN_BUILD_ID='"$(ST_BUILD_ID)"' \
	-DST_STRIP_NSLOG=1 -include $(THEOS_PROJECT_DIR)/Tools/STBuildGuard.h
ST_COMMON_LDFLAGS = -Wl,-x -Wl,-dead_strip

TOOL_NAME = swaptune
swaptune_FILES = $(wildcard Sources/*.m)
swaptune_CFLAGS = $(ST_COMMON_CFLAGS)
swaptune_LDFLAGS = $(ST_COMMON_LDFLAGS)
swaptune_FRAMEWORKS = Foundation
# RootHide jbroot API only. libjailbreak remains dlopen/dlsym, never -ljailbreak.
swaptune_LIBRARIES = roothide
swaptune_CODESIGN_FLAGS = -SPackaging/Tool.entitlements
swaptune_INSTALL_PATH = /usr/bin
include $(THEOS_MAKE_PATH)/tool.mk

BUNDLE_NAME = SwapTunePrefs
# STPaths.h is a shared header with one implementation per product.
SwapTunePrefs_FILES = $(wildcard Sources/Prefs/*.m)
SwapTunePrefs_CFLAGS = $(ST_COMMON_CFLAGS) -include $(THEOS_PROJECT_DIR)/Tools/STPrefsSDK.h
SwapTunePrefs_LDFLAGS = $(ST_COMMON_LDFLAGS)
SwapTunePrefs_FRAMEWORKS = Foundation UIKit
SwapTunePrefs_PRIVATE_FRAMEWORKS = Preferences
SwapTunePrefs_LIBRARIES = roothide
SwapTunePrefs_INSTALL_PATH = /Library/PreferenceBundles
SwapTunePrefs_RESOURCE_DIRS = Resources
include $(THEOS_MAKE_PATH)/bundle.mk

# Verified against roothide/theos stage.mk + package/deb.mk at 958fea4f.
# Products are staged first; generate only into that stage, never source layout.
before-all::
	@PYTHONDONTWRITEBYTECODE=1 python3 Tools/st_package.py source
	@PYTHONDONTWRITEBYTECODE=1 python3 Tools/st_package.py environment --theos "$(THEOS)"

after-stage::
	@PYTHONDONTWRITEBYTECODE=1 python3 Tools/st_package.py stage --scheme "$(THEOS_PACKAGE_SCHEME)" --prefix "$(THEOS_PACKAGE_INSTALL_PREFIX)" --stage "$(THEOS_STAGING_DIR)"

before-package::
	@PYTHONDONTWRITEBYTECODE=1 python3 Tools/st_package.py verify-stage --stage "$(THEOS_STAGING_DIR)" --control

after-package::
	@PYTHONDONTWRITEBYTECODE=1 python3 Tools/st_package.py verify-deb --deb "$(THEOS_PACKAGE_DIR)/$(THEOS_PACKAGE_NAME)_$(_THEOS_INTERNAL_PACKAGE_VERSION)_$(THEOS_PACKAGE_ARCH).deb"
