DEBUG = 0
FINALPACKAGE = 1
THEOS_PACKAGE_SCHEME = roothide
ARCHS = arm64e
TARGET = iphone:clang:15.5:15.5

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = SystemBoxBackupPrefs
SystemBoxBackupPrefs_FILES = source/SXBEntryController.m source/SXBBackupController.m source/SXBPaths.m source/SXBStore.m
# Theos copies the CONTENTS of this directory to the iOS bundle root.
# Keep a single authoritative Info.plist; never stage bundle/Resources/Info.plist.
SystemBoxBackupPrefs_RESOURCE_DIRS = Resources
SystemBoxBackupPrefs_CFLAGS = -fobjc-arc -fvisibility=hidden -DSXB_STRIP_LOGS=1 -Isource
SystemBoxBackupPrefs_LDFLAGS = -Wl,-x -Wl,-dead_strip
SystemBoxBackupPrefs_FRAMEWORKS = Foundation UIKit CoreFoundation UniformTypeIdentifiers
SystemBoxBackupPrefs_PRIVATE_FRAMEWORKS = Preferences
SystemBoxBackupPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
