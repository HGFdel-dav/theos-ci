# SwapTune 0.6.34 — only an approved GitHub macOS runner builds Apple code.
ifneq ($(GITHUB_ACTIONS),true)
$(error Local iOS builds are prohibited; use the local syntax checks)
endif
ifneq ($(shell uname -s),Darwin)
$(error Apple arm64e builds require the GitHub macOS runner)
endif
THEOS_PACKAGE_SCHEME ?= roothide
ifneq ($(THEOS_PACKAGE_SCHEME),roothide)
$(error Only the RootHide arm64e scheme is supported)
endif
ifneq ($(strip $(THEOS_PACKAGE_INSTALL_PREFIX)),)
$(error RootHide payload uses logical paths with an empty prefix)
endif

override ARCHS := arm64e
override TARGET := iphone:clang:15.5:15.5
override SDKVERSION := 15.5
override DEBUG := 0
override FINALPACKAGE := 1
PACKAGE_VERSION = 0.6.34

include $(THEOS)/makefiles/common.mk

ST_BUILD_ID := $(shell git rev-parse --short=12 HEAD 2>/dev/null || echo source-only)
ST_COMMON_CFLAGS = -fobjc-arc -fblocks -fvisibility=hidden -Os -ISources \
	-Wall -Wextra -Werror -Wno-unused-parameter \
	-DAPELIN_BOOTSTRAP_ROOTHIDE=1 -DAPELIN_PACKAGE_ID='"dev.pear.swaptune"' -DAPELIN_VERSION='"0.6.34"' \
	-DAPELIN_BUILD_ID='"$(ST_BUILD_ID)"' \
	-DST_STRIP_NSLOG=1 -include $(THEOS_PROJECT_DIR)/Tools/STBuildGuard.h
ST_COMMON_LDFLAGS = -Wl,-x -Wl,-dead_strip
ST_FRAMEWORKS = Foundation
ST_LIBRARIES = roothide

TOOL_NAME = swaptune
swaptune_FILES = $(wildcard Sources/*.m)
swaptune_CFLAGS = $(ST_COMMON_CFLAGS)
swaptune_LDFLAGS = $(ST_COMMON_LDFLAGS)
swaptune_FRAMEWORKS = $(ST_FRAMEWORKS)
swaptune_LIBRARIES = $(ST_LIBRARIES)
swaptune_CODESIGN_FLAGS = -SPackaging/Tool.entitlements
swaptune_INSTALL_PATH = /usr/bin
include $(THEOS_MAKE_PATH)/tool.mk

BUNDLE_NAME = SwapTunePrefs
SwapTunePrefs_FILES = $(wildcard Sources/Prefs/*.m)
SwapTunePrefs_CFLAGS = $(ST_COMMON_CFLAGS) -include $(THEOS_PROJECT_DIR)/Tools/STPrefsSDK.h
SwapTunePrefs_LDFLAGS = $(ST_COMMON_LDFLAGS)
SwapTunePrefs_FRAMEWORKS = Foundation UIKit
SwapTunePrefs_PRIVATE_FRAMEWORKS = Preferences
SwapTunePrefs_LIBRARIES = $(ST_LIBRARIES)
SwapTunePrefs_INSTALL_PATH = /Library/PreferenceBundles
SwapTunePrefs_RESOURCE_DIRS = Resources
include $(THEOS_MAKE_PATH)/bundle.mk
