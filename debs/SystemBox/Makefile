# Build ONLY on the approved GitHub macOS runner. Local checks are syntax-only.
THEOS_PACKAGE_SCHEME = roothide
ARCHS = arm64e
TARGET = iphone:clang:15.5:15.5
DEBUG = 0
FINALPACKAGE = 1
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = SystemBoxBackup
SystemBoxBackup_FILES = source/SXBEntry.m source/SXBBackupController.m source/SXBPaths.m source/SXBStore.m
SystemBoxBackup_CFLAGS = -fobjc-arc -fvisibility=hidden -DSXB_STRIP_LOGS=1 -Isource
SystemBoxBackup_LDFLAGS = -Wl,-x -Wl,-dead_strip
SystemBoxBackup_FRAMEWORKS = Foundation UIKit CoreFoundation UniformTypeIdentifiers
SystemBoxBackup_PRIVATE_FRAMEWORKS = Preferences
SystemBoxBackup_LIBRARIES = substrate
include $(THEOS_MAKE_PATH)/tweak.mk
# prepare_vendor.py is a separate, explicit CI-only prepack step; no maintainer
# script runs installation, killall, sbreload, uicache or migration automatically.

# roothide only
